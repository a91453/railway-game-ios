import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1926: the National Palace Museum's Southern Branch, Dream Mall
/// and Kaohsiung Arena, the studio's models: as they were passed, where
/// the real ones stand, neither in the ground nor over it, clear of the
/// roads and of the light rail, with the real buildings they are made from
/// not drawn again in them and their neighbours kept.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DKaohsiungArenaTests: XCTestCase {
    private static let museum = Map3DNPMSouthernBranch.registration
    private static let mall = Map3DDreamMallKaohsiung.registration
    private static let arena = Map3DKaohsiungArena.registration
    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    func testTheModelsAreTheStudios() throws {
        for (landmark, near, far, glass) in [(Self.museum, 4_870, 2_190, [Map3DPalette.paneSky]),
                                             (Self.mall, 4_780, 1_954, [Map3DPalette.water, Map3DPalette.paneSky]),
                                             (Self.arena, 3_954, 1_774, [Map3DPalette.slateRoofTile, Map3DPalette.paneSky])] {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
            for (full, triangles) in [(true, near), (false, far)] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, triangles, landmark.id)
                XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()), landmark.size.z, accuracy: 0.011, landmark.id)
                // Its windows are glass, all upright.
                let panes = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
                XCTAssertEqual(Set(panes.map(\.color)), Set(glass), landmark.id)
                XCTAssertTrue(panes.allSatisfy { abs($0.nz) < 0.05 }, landmark.id)
            }
        }
    }

    /// The arena is the hall the game's concerts and matches are held in,
    /// set on the survey's own middle.
    func testTheArenaIsTheEventVenue() throws {
        let venue = try XCTUnwrap(EventVenueCatalog.venue("tw19"))
        XCTAssertEqual(venue.latitude, Self.arena.latitude, accuracy: 0.000_01)
        XCTAssertEqual(venue.longitude, Self.arena.longitude, accuracy: 0.000_01)
    }

    /// The studio's ground is on the highest ground under each, so no
    /// floor is in the ground, and every wall goes down into the ground
    /// under it, so none is in the air.
    func testTheyStandOnTheGround() throws {
        for landmark in [Self.museum, Self.mall] {
            let id = landmark.id
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
            let floor = builder.drawnGround(x: 0, z: 0)
            for full in [true, false] {
                let model = landmark.model(full: full)
                let feet = model.vertices.filter { $0.z < 0.11 }
                XCTAssertGreaterThan(feet.count, 50, id)
                // Nothing between its feet and its floor but the walls.
                XCTAssertGreaterThan(try XCTUnwrap(model.vertices.map(\.z).filter { $0 >= 0.11 }.min()), landmark.sink, id)
                let ground = feet.map { builder.drawnGround(x: $0.x, z: -$0.y) }
                for (foot, ground) in zip(feet, ground) {
                    XCTAssertGreaterThan(ground - (floor - landmark.sink + foot.z), 0.2, "\(id) \(full): in the air at \(foot.x), \(foot.y)")
                }
                XCTAssertLessThanOrEqual(try XCTUnwrap(ground.max()), floor + 0.05, "\(id): its floor on the highest ground")
            }
        }
        // The arena, round, on a base (`Map3DLandmarkPlinthTests`).
        XCTAssertEqual(Self.arena.plinth, Map3DPalette.concrete)
    }

    /// No street through any of them (the museum's service drive goes into
    /// a tunnel under its ramp, and is drawn as far as the ramp's side);
    /// the real buildings they are made from not drawn again, the arena's
    /// east wing (OpenStreetMap relation 5663919, an office without a
    /// name) with it, nor the two small ones against the museum's ramp,
    /// which the map's 4 m cells take with it; the shopping centre against
    /// the arena's north side (relation 5663920) and the building between
    /// them (way 610818181) kept.
    func testOnTheMap() throws {
        for (landmark, gone) in [(Self.museum, 3), (Self.mall, 1), (Self.arena, 2)] {
            let id = landmark.id
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
            let shadow = Shadow(landmark.model(full: true))

            let tiles = try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            XCTAssertFalse(map.roads.isEmpty)
            for road in map.roads where road.bridgeLevel == 0 {
                var under: Double = 0
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let length = hypot(b.x - a.x, b.z - a.z), steps = max(1, Int((length * 4).rounded(.up)))
                    for step in 0..<steps {
                        let share = Double(step) / Double(steps)
                        let at = (x: Float(a.x + (b.x - a.x) * share), y: Float(-(a.z + (b.z - a.z) * share)))
                        if shadow.covers(at) { under += length / Double(steps) }
                    }
                }
                XCTAssertLessThan(under, id == Self.museum.id ? 2.5 : 0.01, "\(id): a road through it, \(road.points)")
            }
            if id == Self.museum.id {
                XCTAssertTrue(map.tunnelEnds.contains { shadow.covers((x: Float($0.point.x), y: Float(-$0.point.z))) }, "the drive's tunnel")
            }

            let footprints = try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
            var hidden = 0, kept: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let ring = building.rings.first, !ring.isEmpty else { continue }
                let points = ring.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = points.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(points.count))
                let off = builder.underLandmark(middle) || builder.underLandmark(outline: points)
                if off { hidden += 1 } else { kept.append(points) }
                XCTAssertTrue(off || !points.contains { shadow.covers((x: $0.x, y: -$0.z)) }, "\(id): a real building drawn in it at \(middle.x), \(-middle.z)")
            }
            XCTAssertEqual(hidden, gone, id)
            if id == Self.arena.id {
                for corner in [(x: Float(41.0), y: Float(191.4)), (x: 94.4, y: 16.1)] {
                    XCTAssertTrue(kept.contains { $0.contains { hypot($0.x - corner.x, -$0.z - corner.y) < 1.5 } }, "the neighbour with a corner at \(corner)")
                }
            }
        }
    }

    /// Dream Mall stands before the light rail beside it is bought and
    /// after, clear of the game's own track and platforms.
    func testTheMallStandsBesideTheBoughtLightRail() throws {
        let session = try RealLineAcquisitionTests.game(round: "krtc:C", side: 1 << 21, heights: true)
        XCTAssertTrue(try Map3DStationLandmarksTests.built(round: Self.mall, world: session.world, heights: session.heights).built.contains(Self.mall.id))
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "krtc:C" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        XCTAssertTrue(session.world.stations.contains { $0.name == "夢時代" }, "\(session.world.stations.map(\.name))")
        let (builder, built) = try Map3DStationLandmarksTests.built(round: Self.mall, world: session.world, heights: session.heights)
        XCTAssertTrue(built.contains(Self.mall.id), "beside the line bought")
        XCTAssertFalse(builder.state.track.trackLines.isEmpty)
    }

    /// A model's faces seen from above, kept by 8 m cells so that asking
    /// about a street's every step stays quick.
    private struct Shadow {
        private typealias Point = (x: Float, y: Float)
        private var cells: [SIMD2<Int32>: [(Point, Point, Point)]] = [:]

        init(_ model: LandmarkMesh) {
            for at in stride(from: 0, to: model.indices.count, by: 3) {
                let face = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
                let (a, b, c) = ((x: face[0].x, y: face[0].y), (x: face[1].x, y: face[1].y), (x: face[2].x, y: face[2].y))
                // Upright faces have no shadow.
                guard abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) > 1e-4 else { continue }
                let low = Self.cell((x: min(a.x, b.x, c.x), y: min(a.y, b.y, c.y))), high = Self.cell((x: max(a.x, b.x, c.x), y: max(a.y, b.y, c.y)))
                for x in low.x...high.x {
                    for y in low.y...high.y { cells[SIMD2(x, y), default: []].append((a, b, c)) }
                }
            }
        }

        private static func cell(_ p: (x: Float, y: Float)) -> SIMD2<Int32> {
            SIMD2(Int32((p.x / 8).rounded(.down)), Int32((p.y / 8).rounded(.down)))
        }

        /// Whether any face is over (or under) `p`.
        func covers(_ p: (x: Float, y: Float)) -> Bool {
            (cells[Self.cell(p)] ?? []).contains { a, b, c in
                let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                let u = ((b.x - p.x) * (c.y - p.y) - (b.y - p.y) * (c.x - p.x)) / area
                let v = ((c.x - p.x) * (a.y - p.y) - (c.y - p.y) * (a.x - p.x)) / area
                return u >= 0 && v >= 0 && u + v <= 1
            }
        }
    }
}
