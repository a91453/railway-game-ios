import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1910: the Kaohsiung Port Cruise Terminal, the studio's model:
/// as surveyed, on the drives that run under its east end and beside the
/// light rail, before and after the line is bought; and the ground and the
/// roads at the Sun Yat-sen Memorial Hall's steps and the Shin Kong Life
/// Tower's garage. (`Map3DLandmarkRegistryTests` holds the terminal's
/// hashes, size and budgets.)
@MainActor
final class Map3DKaohsiungCruiseTerminalTests: XCTestCase {
    private static let landmark = Map3DKaohsiungCruiseTerminal.registration
    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    func testTheModelIsTheStudios() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
        for (full, triangles) in [(true, 5_198), (false, 2_098)] {
            let model = landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            for (measured, surveyed) in [(xs.min(), Float(-130.80)), (xs.max(), 130.78), (ys.min(), -55.93), (ys.max(), 55.93), (zs.min(), 0), (zs.max(), 70)] {
                XCTAssertEqual(try XCTUnwrap(measured), surveyed, accuracy: 0.02)
            }
            // Its curtain walls and the slots between its fins are glass,
            // upright, from the ground to the top of the tower.
            let glass = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertFalse(glass.isEmpty)
            XCTAssertTrue(glass.allSatisfy { $0.color == Map3DPalette.tymetroDark && abs($0.nz) < 0.7 })
            XCTAssertGreaterThan(glass.map(\.z).max() ?? 0, 60, "the tower is lit too")
            // All of it stands in the rectangle the track is kept clear of.
            let body = try XCTUnwrap(landmark.body)
            for (a, b) in zip(body, body.dropFirst() + body.prefix(1)) {
                let length = hypot(b.x - a.x, b.y - a.y)
                XCTAssertTrue(model.vertices.allSatisfy { ((b.x - a.x) * ($0.y - a.y) - (b.y - a.y) * ($0.x - a.x)) / length > -0.05 })
            }
        }
    }

    /// The real drives under the east end (OSM ways 1151968658, 1151968660
    /// and 1151968661), metres east and north of its middle: where each
    /// runs under the building.
    private static let drives: [(x: Float, y: Float)] = [(98.864, -36.686), (98.761, -32.099), (98.484, -23.550), (97.939, -16.392), (97.107, -9.768)]

    /// Nothing of the building is lower than 5.2 m over the drives under
    /// its east end, 3 m either side of their middle. The map draws way
    /// 1151968660 up to the building's south side and 1151968658 up to its
    /// north side; the passage between them (1151968661, a
    /// `building_passage`) it leaves out as it does every tunnel, so the
    /// terminal's base, level with it and in its grey, is the road there.
    func testTheDrivesRunUnderItsEastEnd() throws {
        let landmark = Self.landmark
        for full in [true, false] {
            let model = landmark.model(full: full)
            var over = Float.infinity
            for (a, b) in zip(Self.drives, Self.drives.dropFirst()) {
                let length = hypot(b.x - a.x, b.y - a.y), side = (x: -(b.y - a.y) / length, y: (b.x - a.x) / length)
                for along in stride(from: Float(0), through: 1, by: 0.25) {
                    for across: Float in [-3, -1.5, 0, 1.5, 3] {
                        let p = (x: a.x + (b.x - a.x) * along + side.x * across, y: a.y + (b.y - a.y) * along + side.y * across)
                        over = min(over, Self.lowest(over: p, in: model) ?? .infinity)
                    }
                }
            }
            XCTAssertEqual(over, 5.2, accuracy: 0.05, "\(full)")
        }
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
        let body = try XCTUnwrap(landmark.body).map { Map3DPoint($0.x, 0, -$0.y) }
        let footing = builder.landmarkFooting(of: landmark.model(full: true), body: body, centre: .zero, baseHeight: 0, sink: 0, deck: nil, registration: landmark)
        let plinth = try XCTUnwrap(footing.plinth)
        XCTAssertEqual(plinth.colour, Map3DPalette.road(.service))
        XCTAssertEqual(plinth.top, 0, accuracy: 0.01)
        for p in Self.drives {
            XCTAssertEqual(builder.drawnGround(x: p.x, z: -p.y), footing.ground, accuracy: 0.15, "the base level with the drive at \(p)")
        }
        let tiles = try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        for end in [(x: Float(98.9), y: Float(-36.7)), (x: 93.4, y: -0.9)] {
            let at = Map3DPoint(end.x, 0, -end.y)
            let near = map.roads.flatMap { road in zip(road.points, road.points.dropFirst()).map { a, b in
                Map3DScene.Builder.distance(at, Map3DPoint(Float(a.x), 0, Float(a.z)), Map3DPoint(Float(b.x), 0, Float(b.z)))
            } }.min()
            XCTAssertLessThan(try XCTUnwrap(near), 0.5, "a drive is drawn to \(end)")
        }
    }

    /// How high over its foot the lowest face of `model` over `p` is.
    private static func lowest(over p: (x: Float, y: Float), in model: LandmarkMesh) -> Float? {
        var least: Float?
        for at in stride(from: 0, to: model.vertices.count, by: 3) {
            let a = model.vertices[at], b = model.vertices[at + 1], c = model.vertices[at + 2]
            let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            guard abs(area) > 1e-4 else { continue }
            let u = ((b.x - p.x) * (c.y - p.y) - (b.y - p.y) * (c.x - p.x)) / area
            let v = ((c.x - p.x) * (a.y - p.y) - (c.y - p.y) * (a.x - p.x)) / area
            guard u >= 0, v >= 0, u + v <= 1 else { continue }
            let z = u * a.z + v * b.z + (1 - u - v) * c.z
            least = min(least ?? z, z)
        }
        return least
    }

    /// It stands before the light rail is bought and after, beside the
    /// game's own track and its Cruise Terminal stop, and the real
    /// terminal's outline is not drawn again in it.
    func testItStandsBesideTheBoughtLightRail() throws {
        let landmark = Self.landmark
        let session = try RealLineAcquisitionTests.game(round: "krtc:C", side: 1 << 21, heights: true)
        let (_, before) = try Map3DStationLandmarksTests.built(round: landmark, world: session.world, heights: session.heights)
        XCTAssertTrue(before.contains(landmark.id), "before the line is bought")
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "krtc:C" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let world = session.world
        XCTAssertTrue(world.stations.contains { $0.name == "旅運中心" })
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights)
        XCTAssertTrue(built.contains(landmark.id), "beside the line bought")
        XCTAssertTrue(built.contains(landmark.id) && !builder.state.track.trackLines.isEmpty)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let middle = builder.point(x: at.x, y: at.y, height: 0)
        let footprints = try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let outlines = Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings.compactMap(\.rings.first)
            .map { $0.map { builder.point(x: $0.x, y: $0.y, height: 0) } }
        let plan = LandmarkPlan(landmark.model(full: false).placed(origin: middle, ground: 0, rotation: 0))
        for outline in outlines {
            let own = outline.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(outline.count))
            guard plan.covers(own) || outline.contains(where: plan.covers) else { continue }
            XCTAssertTrue(builder.underLandmark(own) || builder.underLandmark(outline: outline), "a real building drawn in it")
        }
    }

    /// The Sun Yat-sen Memorial Hall's five flights come down to the plaza:
    /// the drawn ground is not over their lowest step anywhere along their
    /// feet, nor far under it. The Shin Kong Life Tower stands on ground
    /// as level, and the drive to its garage (way 916913285) ends at the
    /// open door, 5.2 m high.
    func testTheStepsAndTheGarageMeetTheGround() throws {
        for landmark in [Map3DTaipeiLandmark.sunYatSenMemorialHall, .shinKongLifeTower] {
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
            let ground = builder.taipeiFooting(landmark, centre: .zero).ground
            let r = landmark.rotation * .pi / 180, c = cos(r), s = sin(r)
            let feet = landmark.model(full: true).vertices.filter { $0.z < 0.01 }
            let over = feet.map { builder.drawnGround(x: $0.x * c - $0.y * s, z: -($0.x * s + $0.y * c)) - ground }
            XCTAssertLessThan(over.max() ?? 1, 0.15, "\(landmark) not in the ground")
            XCTAssertGreaterThan(over.min() ?? -1, -0.3, "\(landmark) not over it")
        }
    }
}
