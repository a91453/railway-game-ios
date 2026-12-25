import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1925: the Kaohsiung Exhibition Center, the Taipei Fine Arts
/// Museum and the National Palace Museum, the studio's models: as they
/// were passed, where the real ones stand, on the ground, clear of the
/// roads and the light rail, with the real buildings they are made from
/// not drawn again in them. (`Map3DLandmarkRegistryTests` holds their
/// hashes, sizes and budgets.)
@MainActor
final class Map3DKaohsiungExhibitionCenterTests: XCTestCase {
    private static let exhibition = Map3DKaohsiungExhibitionCenter.registration
    private static let fineArts = Map3DTaipeiFineArtsMuseum.registration
    private static let palace = Map3DNationalPalaceMuseum.registration
    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    func testTheModelsAreTheStudios() throws {
        for (landmark, near, far) in [(Self.exhibition, 4_530, 1_994), (Self.fineArts, 3_830, 1_546), (Self.palace, 4_188, 1_796)] {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
            for (full, triangles) in [(true, near), (false, far)] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, triangles, landmark.id)
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()), landmark.size.z, accuracy: 0.011, landmark.id)
                // Its windows are glass, all upright.
                let glass = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
                XCTAssertFalse(glass.isEmpty, landmark.id)
                XCTAssertTrue(glass.allSatisfy { abs($0.nz) < 0.05 }, landmark.id)
            }
        }
    }

    /// The hall the game's exhibitions are held in, and the museum its
    /// visitors go to.
    func testTheyAreTheGamesOwnPlaces() throws {
        let venue = try XCTUnwrap(EventVenueCatalog.venue("tw23"))
        XCTAssertEqual(venue.englishName, "Kaohsiung Exhibition Center")
        XCTAssertEqual(venue.latitude, Self.exhibition.latitude, accuracy: 0.000_01)
        XCTAssertEqual(venue.longitude, Self.exhibition.longitude, accuracy: 0.000_01)
        let museum = try XCTUnwrap(AttractionCatalog.spots.first { $0.id == "t003" })
        XCTAssertEqual(museum.englishName, "National Palace Museum")
        XCTAssertEqual(museum.latitude, Self.palace.latitude, accuracy: 0.000_6)
        XCTAssertEqual(museum.longitude, Self.palace.longitude, accuracy: 0.000_6)
    }

    /// Nothing stands under the ends of the Fine Arts Museum's tubes.
    func testTheFineArtsMuseumsTubesReachOverOpenAir() throws {
        for full in [true, false] {
            let model = Self.fineArts.model(full: full)
            for end in Self.tubeEnds {
                let lowest = try XCTUnwrap(Self.lowest(over: end, in: model), "\(full): a tube over \(end)")
                XCTAssertGreaterThan(lowest, 5, "\(full): open air under the tube at \(end)")
            }
        }
    }

    private static let tubeEnds: [(x: Float, y: Float)] = [(-32, 1), (-26, -25), (-14, -26), (-9, 38), (38, 54), (42, -18), (45, -29), (48, 24), (49, 1)]

    /// How each stands on the map's ground: none in the air, none under it.
    func testTheyStandOnTheGround() throws {
        for landmark in [Self.exhibition, Self.fineArts, Self.palace] {
            let id = landmark.id
            var (builder, frame) = try Self.scene(landmark)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
            let ring = try XCTUnwrap(landmark.model(full: true).footOutline()).ring
            let heights = LandmarkMesh.plinthSamples(ring, step: 2).map { builder.drawnGround(x: $0.x, z: -$0.y) }
            let high = try XCTUnwrap(heights.max()), low = try XCTUnwrap(heights.min())
            let foot = try XCTUnwrap(builder.state.landmarks.placedGround[id])
            if landmark.sink == 0 {
                // On the highest ground under it, its base down to the
                // lowest (`Map3DLandmarkPlinthTests` holds how far).
                XCTAssertEqual(landmark.plinth, Map3DPalette.concrete, id)
                XCTAssertEqual(foot, high, accuracy: 0.05, id)
                XCTAssertLessThan(high - low, 2, "\(id): a terrace, no tower")
            } else {
                // Set into Waishuangxi's hillside: its foot in the ground
                // all round, the hill behind it still under its eaves
                // (13.75 m over the plaza, 3 m over its foot).
                XCTAssertLessThanOrEqual(foot, low, "\(id): none of it in the air")
                XCTAssertGreaterThan(foot, low - 1, "\(id): no deeper than it needs")
                XCTAssertLessThan(high, foot + 3 + 13.75, "\(id): its eaves over the hill")
            }
        }
    }

    /// No street is drawn through any, and the real buildings each stands
    /// on are not drawn again, while their neighbours stay.
    func testNoStreetOrBuildingIsDrawnInThem() throws {
        for (landmark, gone) in [(Self.exhibition, 1), (Self.fineArts, 3), (Self.palace, 3)] {
            let id = landmark.id, model = landmark.model(full: false)
            var (builder, frame) = try Self.scene(landmark)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
            let tiles = try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            XCTAssertFalse(map.roads.isEmpty)
            for road in map.roads where road.bridgeLevel == 0 {
                for (a, b) in zip(road.points, road.points.dropFirst()) where min(hypot(a.x, a.z), hypot(b.x, b.z)) < 150 {
                    for step in 0...20 {
                        let share = Double(step) / 20
                        let at = (x: Float(a.x + (b.x - a.x) * share), y: Float(-(a.z + (b.z - a.z) * share)))
                        XCTAssertGreaterThan(Self.lowest(over: at, in: model) ?? .infinity, 5, "\(id): a street through it at \(at)")
                    }
                }
            }
            let footprints = try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
            var hidden = 0, kept = 0
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, !outline.isEmpty else { continue }
                let points = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = points.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(points.count))
                guard hypot(middle.x, middle.z) < 170 else { continue }
                let off = builder.underLandmark(middle) || builder.underLandmark(outline: points)
                if off { hidden += 1 } else { kept += 1 }
                let inside = Self.lowest(over: (middle.x, -middle.z), in: model) != nil
                XCTAssertTrue(off || !inside, "\(id): a real building drawn in it at \(middle.x), \(-middle.z)")
            }
            // Its own outline, and those that stand against it, which the
            // map's 4 m cells take with it (the Fine Arts Museum's store
            // and garden hall, the Palace Museum's two back halls).
            XCTAssertEqual(hidden, gone, id)
            if landmark.id != Self.exhibition.id { XCTAssertGreaterThan(kept, 5, "\(id): its neighbours stay") }
        }
    }

    private static func scene(_ landmark: Map3DLandmarkRegistration) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
    }

    /// The Exhibition Center stands before the light rail is bought and
    /// after, beside the game's own track and its stop of that name.
    func testTheExhibitionCenterStandsBesideTheBoughtLightRail() throws {
        let landmark = Self.exhibition
        let session = try RealLineAcquisitionTests.game(round: "krtc:C", side: 1 << 21, heights: true)
        let (_, before) = try Map3DStationLandmarksTests.built(round: landmark, world: session.world, heights: session.heights)
        XCTAssertTrue(before.contains(landmark.id), "before the line is bought")
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "krtc:C" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        XCTAssertTrue(session.world.stations.contains { $0.name == "高雄展覽館" })
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: session.world, heights: session.heights)
        XCTAssertFalse(builder.state.track.trackLines.isEmpty)
        XCTAssertTrue(built.contains(landmark.id), "beside the line bought")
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
}
