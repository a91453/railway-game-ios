import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2231: the Hong Kong Cultural Centre, the studio's model: where
/// it was surveyed, level on the promenade though the harbour is beside it,
/// its three slits of glass lit at night; of the real buildings only its own
/// outline not drawn again, clear of the clock tower that stands inside the
/// box round it, no tree in its walk; and the track kept clear of its
/// outline as it bends, not of a rectangle.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DHKCulturalCentreTests: XCTestCase {
    private static let landmark = Map3DHKCulturalCentre.registration
    /// The studio's 0, the paving of the promenade, over the model's foot.
    private static let paving: Float = 3.2

    /// Every triangle kept, near and far in the same box, its middle where
    /// the shell it replaces was surveyed.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.hongKong.packFolder)
        let world = GameWorld.newOverseasGame(try HongKongMapTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let surveyed = frame.worldPosition(latitude: 22.2937068, longitude: 114.1702111)
        let middle = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        XCTAssertLessThan(hypot(surveyed.x - middle.x, surveyed.y - middle.y) / metre, 0.5)
        for (full, triangles) in [(true, 4_466), (false, 1_974)] {
            let model = Self.landmark.model(full: full), vertices = model.vertices
            XCTAssertEqual(model.indices.count / 3, triangles)
            for (found, wanted) in try [(XCTUnwrap(vertices.map(\.x).min()), Float(-72.60)), (XCTUnwrap(vertices.map(\.x).max()), 72.59),
                                        (XCTUnwrap(vertices.map(\.y).min()), -62.27), (XCTUnwrap(vertices.map(\.y).max()), 62.27),
                                        (XCTUnwrap(vertices.map(\.z).min()), 0), (XCTUnwrap(vertices.map(\.z).max()), 59.50)] {
                XCTAssertEqual(found, wanted, accuracy: 0.02, "\(full)")
            }
            // Its highest wing the southern one, the western next.
            let highest = try XCTUnwrap(vertices.max { $0.z < $1.z }), west = vertices.filter { $0.x < -40 }.map(\.z).max() ?? 0
            XCTAssertLessThan(highest.y, 0, "\(full)")
            XCTAssertEqual(west, 40.4 + Self.paving, accuracy: 1, "\(full)")
        }
    }

    /// Its outline holds all of its foot and none of the clock tower's, which
    /// is inside the box round it.
    func testItsOutlineAndTheClockTower() throws {
        let world = GameWorld.newOverseasGame(try HongKongMapTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let tower = Map3DHKTSTClockTower.registration
        let own = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let other = frame.worldPosition(latitude: tower.latitude, longitude: tower.longitude)
        let off = SIMD2(Float((other.x - own.x) / metre), Float((own.y - other.y) / metre))
        let outline = try XCTUnwrap(Self.landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
        for full in [true, false] {
            let feet = Self.landmark.model(full: full).vertices.filter { $0.z < 0.011 }
            XCTAssertFalse(feet.isEmpty)
            XCTAssertTrue(feet.allSatisfy { Map3DScene.Builder.comes(Map3DPoint($0.x, 0, -$0.y), within: 0.05, of: outline) }, "\(full): its foot past its outline")
            let clear = tower.model(full: full).vertices.map { vertex in
                let p = Map3DPoint(vertex.x + off.x, 0, -(vertex.y + off.y))
                return zip(outline, outline.dropFirst() + outline.prefix(1)).map { Map3DScene.Builder.distance(p, $0, $1) }.min() ?? 0
            }
            XCTAssertFalse(tower.model(full: full).vertices.contains {
                Map3DScene.Builder.comes(Map3DPoint($0.x + off.x, 0, -($0.y + off.y)), within: 5, of: outline)
            }, "\(full): on the clock tower or its pool")
            print("DECISION-2231 \(full ? "near" : "far"): the clock tower and its pool \(clear.min() ?? 0) m clear")
        }
        // The tower's middle, in the box round this one.
        let middle = SIMD2(off.x - 12.77, off.y + 11.13)
        XCTAssertTrue(abs(middle.x) < Self.landmark.size.x / 2 && abs(middle.y) < Self.landmark.size.y / 2)
    }

    /// Its three slits of glass, each lit at night, near and far.
    func testItsGlass() throws {
        for full in [true, false] {
            let glass = Self.landmark.model(full: full).vertices.filter { $0.color == Map3DPalette.paneSky }
            XCTAssertFalse(glass.isEmpty)
            XCTAssertTrue(glass.allSatisfy { $0.layer != LandmarkMesh.plain }, "\(full): not drawn as glass")
            // The saddle's, the western wing's and the eastern wall's, their
            // tops 23.25, 29.6 and 39.4 m over the paving.
            for top in [Float(23.25), 29.6, 39.4] {
                XCTAssertTrue(glass.contains { abs($0.z - Self.paving - top) < 0.3 }, "\(full): no slit to \(top) m")
            }
        }
    }

    /// On the promenade's paving, though the harbour is 40 m away: all its
    /// foot in the ground, its lower step 0.35 m over the paving clear of it
    /// all round, near and far.
    func testItStandsOnTheGround() throws {
        let (builder, frame) = try Self.scene()
        XCTAssertEqual(builder.surveyedCorners(of: Map3DHKCulturalCentre.ground, frame: frame).count, Map3DHKCulturalCentre.ground.corners.count,
                       "the grid is laid out otherwise")
        let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
        for full in [true, false] {
            let vertices = Self.landmark.model(full: full).vertices
            let ground = vertices.map { builder.steadyGround(x: $0.x, z: -$0.y) }
            let low = try XCTUnwrap(ground.min()), high = try XCTUnwrap(ground.max())
            let feet = vertices.filter { $0.z < 0.011 }.map { builder.steadyGround(x: $0.x, z: -$0.y) - foot }
            let step = vertices.filter { $0.color == Map3DPalette.concrete && $0.nz > 0.9 && $0.z < Self.paving + 0.4 }
                .map { $0.z + foot - builder.steadyGround(x: $0.x, z: -$0.y) }
            let least = try XCTUnwrap(feet.min()), lowest = try XCTUnwrap(step.min()), highest = try XCTUnwrap(step.max())
            print("DECISION-2231 \(full ? "near" : "far"): the ground \(low) to \(high) m, \(foot + Self.paving) m at its middle; its foot at least \(least) m in it; its lower step \(lowest) to \(highest) m over it")
            XCTAssertGreaterThan(least, 2.9, "\(full): in the air")
            XCTAssertEqual(low, 4.32, accuracy: 0.05)
            XCTAssertGreaterThan(lowest, 0.05, "\(full): the ground over its paving")
            XCTAssertLessThan(highest, 0.4, "\(full): its foundation out of the ground")
        }
    }

    /// No street runs through it; of the real buildings round it only its
    /// own outline (way 37664345) is not drawn again: the glass hall at its
    /// east (way 37664418) and the block at its north (way 699026403) are.
    func testOnTheMap() throws {
        let ground = try HongKongMapTests.ground()
        var (builder, frame) = try Self.scene()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let outline = try XCTUnwrap(Self.landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
        func clear(of p: Map3DPoint) -> Float {
            Map3DScene.Builder.comes(p, within: 0, of: outline) ? 0
                : zip(outline, outline.dropFirst() + outline.prefix(1)).map { Map3DScene.Builder.distance(p, $0, $1) }.min() ?? 0
        }
        func clear(_ a: Map3DPoint, _ b: Map3DPoint) -> Float {
            let steps = max(1, Int((b - a).length.rounded(.up)))
            return (0...steps).map { clear(of: a + (b - a) * (Float($0) / Float(steps))) }.min() ?? .infinity
        }
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets: [(kind: String, clear: Float)] = []
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            let least = zip(road.points, road.points.dropFirst()).map { a, b in
                clear(Map3DPoint(Float(a.x), 0, Float(a.z)), Map3DPoint(Float(b.x), 0, Float(b.z)))
            }.min() ?? .infinity
            if least - half < 15 { streets.append(("\(road.kind)", least - half)) }
        }
        print("DECISION-2231 streets within 15 m: \(streets)")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        let footprints = try FootprintTiles(data: Data(contentsOf: try XCTUnwrap(XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)).buildingsFile), options: .alwaysMapped), cities: [])
        // The same with only the other landmarks' ground taken.
        let plan = LandmarkPlan(Self.landmark.model(full: false).placed(origin: .zero, ground: 0, rotation: 0))
        var others = builder
        others.state.landmarks.landmarkPlans.removeAll { $0 == plan }
        XCTAssertEqual(others.state.landmarks.landmarkPlans.count, builder.state.landmarks.landmarkPlans.count - 1)
        var gone: [SIMD2<Float>] = [], own: [SIMD2<Float>] = [], stays: [(middle: SIMD2<Float>, clear: Float)] = []
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let corners = building.rings.first, corners.count >= 3 else { continue }
            let ring = corners.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard ring.contains(where: { hypot($0.x, $0.z) < 130 }) else { continue }
            func isDrawn(_ builder: Map3DScene.Builder) -> Bool {
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                return Self.triangles(alone) > placed
            }
            guard isDrawn(builder) else {
                gone.append(SIMD2(middle.x, -middle.z))
                if isDrawn(others) { own.append(SIMD2(middle.x, -middle.z)) }
                continue
            }
            let least = zip(ring, ring.dropFirst() + ring.prefix(1)).map { clear($0, $1) }.min() ?? .infinity
            stays.append((SIMD2(middle.x, -middle.z), least))
        }
        print("DECISION-2231 not drawn \(gone), \(own) of them for it; drawn within 130 m \(stays)")
        XCTAssertFalse(streets.isEmpty, "no street round it to ask about")
        for street in streets { XCTAssertGreaterThan(street.clear, 2, "on a \(street.kind)") }
        // Its outline is drawn as the building and six strips of its roof.
        XCTAssertEqual(own.count, 7, "\(own)")
        XCTAssertTrue(own.allSatisfy { clear(of: Map3DPoint($0.x, 0, -$0.y)) < 5 }, "\(own)")
        for (name, middle) in [("the glass hall at its east", SIMD2<Float>(82.9, -0.5)), ("the block at its north", SIMD2<Float>(31.6, 69.1))] {
            XCTAssertTrue(stays.contains { hypot($0.middle.x - middle.x, $0.middle.y - middle.y) < 1 }, "\(name) is not drawn: \(stays)")
        }
    }

    /// In a scene as the game builds it, no tree or lamp of the map's stands
    /// in it or in the walk behind its buttresses; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInIt() throws {
        let ground = try HongKongMapTests.ground(), (builder, _) = try Self.scene()
        let half = 130 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                               baseMap: try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst())),
                               cityTiles: [], heights: ground.heights, landCover: ground.landCover, lineBands: nil, railways: nil, temples: nil,
                               water: ground.water)
        let outline = try XCTUnwrap(Self.landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
        let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
        let standing = props.filter { Map3DScene.Builder.comes($0, within: 0, of: outline) }
        print("DECISION-2231 props \(props.count) within 130 m, in it \(standing)")
        XCTAssertTrue(standing.isEmpty)
        XCTAssertFalse(props.isEmpty, "nothing round it")
    }

    /// The track keeps clear of its outline as it bends: a line through
    /// either wing, or 3 m from its wall, leaves it out; one past the clock
    /// tower, inside the box round it, does not, nor a tunnel.
    /// (`Map3DLandmarkTerraceGuardTests` asks the same of the network.)
    func testTheTrackKeepsClearOfItsOutline() throws {
        let (builder, frame) = try Self.scene()
        func stands(_ from: SIMD2<Float>, _ to: SIMD2<Float>, _ kind: TrackSectionKind = .surface) -> Bool {
            var crossed = builder
            let a = Map3DPoint(from.x, 0, -from.y), b = Map3DPoint(to.x, 0, -to.y), steps = Int((b - a).length / 2)
            crossed.state.track.trackLines = [((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, kind)]
            return crossed.addHongKongLandmarks(frame: frame).contains(Self.landmark.id)
        }
        XCTAssertFalse(stands(SIMD2(-50, 90), SIMD2(-50, -20)), "through the western wing")
        XCTAssertFalse(stands(SIMD2(120, -40), SIMD2(0, -40)), "through the southern wing")
        XCTAssertFalse(stands(SIMD2(75, 90), SIMD2(75, -90)), "against the eastern wall")
        XCTAssertTrue(stands(SIMD2(-50, 90), SIMD2(-50, -20), .tunnel), "a tunnel under it")
        XCTAssertTrue(stands(SIMD2(-72, 5), SIMD2(-15, -62)), "past the clock tower")
        XCTAssertTrue(stands(SIMD2(90, 90), SIMD2(90, -90)), "beyond its eastern wall")
    }

    // MARK: -

    /// The scene round it, its middle at the scene's, on the ground as the
    /// map draws it.
    private static func scene() throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let ground = try HongKongMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return (builder, frame)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }
}
