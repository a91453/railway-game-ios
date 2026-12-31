import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2080: Kobe Station's west front of 1930, the studio's model: as
/// it was passed, where it was surveyed, its doorsills over the ground; the
/// one outline the map has for the whole station not drawn again and no
/// neighbour taken with it; and once the JR Kobe Line is bought, still
/// standing in its place before the viaduct, whose platforms and the
/// building under it are the game's, whether or not that station grows.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DKobeStationTests: XCTestCase {
    private static let landmark = Map3DKobeStation.registration
    /// The studio's origin, the ground under the great clock.
    private static let origin = (latitude: 34.6797613, longitude: 135.1779792)
    /// The studio's 0 over the model's foot: how deep its bases go.
    private static let datum: Float = 2.6
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the clock's face, the mint canopy
    /// over the doors and the blue band of the shelter. It is registered at
    /// the middle of its footprint and stands where it would at the clock.
    func testItStandsAsSurveyed() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground)))
        let from = frame.worldPosition(latitude: Self.origin.latitude, longitude: Self.origin.longitude)
        let to = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        let shift = SIMD3(Float((to.x - from.x) / Self.metre), Float(-(to.y - from.y) / Self.metre), -Self.datum)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 3_992), (false, 1_660)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            func check(_ color: UInt32?, _ low: SIMD3<Float>, _ high: SIMD3<Float>, line: UInt = #line) throws {
                let points = model.vertices.filter { color == nil || $0.color == color }.map { SIMD3($0.x, $0.y, $0.z) + shift }
                let first = try XCTUnwrap(points.first, line: line)
                let least = points.reduce(first) { pointwiseMin($0, $1) }, most = points.reduce(first) { pointwiseMax($0, $1) }
                for axis in 0..<3 {
                    XCTAssertEqual(least[axis], low[axis], accuracy: 0.02, "\(full) \(axis)", line: line)
                    XCTAssertEqual(most[axis], high[axis], accuracy: 0.02, "\(full) \(axis)", line: line)
                }
            }
            try check(nil, SIMD3(-14.87, -43.76, -2.60), SIMD3(14.79, 28.91, 12.62))
            try check(Map3DPalette.patinaGreen, SIMD3(-0.17, -0.74, full ? 6.23 : 6.25), SIMD3(0.90, 0.66, full ? 7.61 : 7.59))
            try check(Map3DPalette.forestFloor, SIMD3(-5.54, -12.01, 3.64), SIMD3(1.52, 12.27, 4.33))
            try check(Map3DPalette.canopy, SIMD3(-12.42, -43.76, 2.97), SIMD3(-3.42, -4.07, 3.46))
            // Its windows are glass, near and far, all of them upright.
            XCTAssertTrue(model.vertices.allSatisfy { ($0.layer != LandmarkMesh.plain) == ($0.color == Map3DPalette.paneSky) })
            XCTAssertTrue(model.vertices.allSatisfy { $0.color != Map3DPalette.paneSky || abs($0.nz) < 0.02 })
            XCTAssertTrue(model.vertices.contains { $0.color == Map3DPalette.paneSky })
        }
    }

    /// From each of Kansai's beginnings the ground under it is as good as
    /// level: under the doorsills and the top of the stairs down, and
    /// nowhere so low that a foot of it (the studio's shallowest 2.02 m
    /// down) would show. No lawn or street of the base map reaches it.
    func testItsDoorsillsShowWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let model = Self.landmark.model(full: true)
        let corners = Set(model.vertices.map { SIMD2($0.x, $0.y) })
        // The three doorsills (0.03 m up) and the stairs' top (0.12 m).
        let floors = model.vertices.filter { $0.nz > 0.9 && $0.z > Self.datum + 0.02 && $0.z < Self.datum + 0.13 }
        XCTAssertEqual(Set(floors.map { Int((($0.z - Self.datum) * 100).rounded()) }), [3, 12])
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            func over(_ x: Float, _ y: Float) -> Float { builder.steadyGround(x: x, z: -y) - foot }
            let clear = try XCTUnwrap(floors.map { $0.z - over($0.x, $0.y) }.min())
            let heights = corners.map { over($0.x, $0.y) - Self.datum }
            let low = try XCTUnwrap(heights.min()), high = try XCTUnwrap(heights.max())
            print("DECISION-2080 start \(start): the ground under it \(low) to \(high) m over the studio's 0, its sills \(clear) m clear")
            XCTAssertGreaterThan(clear, 0.05, "a doorsill under the ground")
            XCTAssertGreaterThan(low, -0.5, "a foot of it in the air")

            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            for area in map.areas where area.bounds.minX < 40 && area.bounds.maxX > -40 && area.bounds.minZ < 60 && area.bounds.maxZ > -60 {
                let ring = (area.rings.first ?? []).map { Map3DPoint(Float($0.x), 0, Float($0.z)) }
                XCTAssertFalse(corners.contains { Map3DScene.Builder.inside(Map3DPoint($0.x, 0, -$0.y), [ring]) }, "\(area.cover) in it")
            }
            var street = Float.infinity
            for road in map.roads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2) + Map3DScene.Builder.sidewalk(of: road.kind)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    for corner in corners { street = min(street, Map3DScene.Builder.distance(Map3DPoint(corner.x, 0, -corner.y), from, to) - half) }
                }
            }
            XCTAssertGreaterThan(street, 10, "a street in it")
            XCTAssertLessThan(street, 30, "Kobe's own base map")
        }
    }

    /// The map's one outline of the whole station (OpenStreetMap's way
    /// 387182413, 13,500 m², platforms and all) is not drawn again: the
    /// model would stand inside it. Every other building round it is.
    func testOnlyTheWholeStationsOutlineIsLeftOut() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        // Exclude outlines hidden by other landmarks in the same scene (e.g.
        // Minatogawa Shrine, 275 m NW of Kobe Station, decision 2053), so this
        // test still asserts only Kobe Station's own 13,461 m² outline is hidden.
        let otherPlans: [LandmarkPlan] = Map3DLandmarkRegistry.landmarks.compactMap { other in
            guard other.id != Self.landmark.id, other.map == Self.landmark.map, !other.drapes else { return nil }
            let place = frame.worldPosition(latitude: other.latitude, longitude: other.longitude)
            guard builder.contains(x: place.x, y: place.y) else { return nil }
            let centre = builder.point(x: place.x, y: place.y, height: 0)
            return LandmarkPlan(other.model(full: false).placed(origin: centre, ground: 0, rotation: 0))
        }
        var gone: [Float] = [], stays = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            guard ring.contains(where: { hypot($0.x, $0.z) < 250 }) else { continue }
            let middle = (x: outline.reduce(0) { $0 + $1.x } / Double(outline.count),
                          y: outline.reduce(0) { $0 + $1.y } / Double(outline.count))
            let midPoint = builder.point(x: middle.x, y: middle.y, height: 0)
            if otherPlans.contains(where: { plan in plan.covers(midPoint) || ring.filter(plan.covers).count * 3 >= ring.count }) {
                continue
            }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            if triangles(alone) > placed {
                stays += 1
            } else {
                gone.append(abs(zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.z - $1.1.x * $1.0.z }) / 2)
            }
        }
        print("DECISION-2080 not drawn: \(gone) m²; \(stays) drawn within 250 m")
        XCTAssertEqual(gone.count, 1)
        XCTAssertEqual(try XCTUnwrap(gone.first), 13_461, accuracy: 100)
        XCTAssertGreaterThan(stays, 50)
    }

    /// The JR Kyoto and Kobe Lines bought: it stands, whole and where it
    /// was, before the viaduct. It stands over none of the station's
    /// platforms, so they, their canopies and the station's building under
    /// the viaduct are the game's, that building clear of the model, also
    /// once the station has its hall and its mall.
    func testItStandsBeforeTheBoughtViaduct() throws {
        for rules in [NewGameRules.simple, .realistic] {
            let session = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine, rules: rules)
            _ = try SharedStationLayoutTests.buy([KansaiShinOsakaTests.jr], on: session)
            var world = session.world
            let index = try XCTUnwrap(world.stations.firstIndex { $0.name == "神戶" }), stop = world.stations[index].id
            for grown in [false, true] {
                if grown {
                    world.setStationExpansion(.hall, at: index)
                    world.setStationCommerce(.mall, at: index)
                }
                let (builder, built) = try Map3DStationLandmarksTests.built(round: Self.landmark, world: world, heights: session.heights,
                                                                            railways: session.railways)
                XCTAssertTrue(built.contains(Self.landmark.id))
                var probe = builder
                let frame = try XCTUnwrap(RealWorldFrame(world: world))
                let place = probe.stationLandmarkPlace(Self.landmark, snapshot: world.railwaySnapshot(), frame: frame)
                XCTAssertEqual(place.intrusion, 0, "cut for the trains' room")
                XCTAssertNil(place.rails, "raised onto the viaduct")
                XCTAssertLessThan(hypot(place.centre.x, place.centre.z), 0.01, "moved")

                let corners = Set(Self.landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) })
                    .map { Map3DPoint(place.centre.x + $0.x, 0, place.centre.z - $0.y) }
                func apart(_ line: [Map3DPoint]) -> Float {
                    zip(line, line.dropFirst()).flatMap { a, b in
                        corners.map { Map3DScene.Builder.distance($0, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }
                    }.min() ?? .infinity
                }
                let track = builder.state.track.trackLines.filter { $0.kind != .tunnel }.map { apart($0.points) }.min() ?? .infinity
                let platforms = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
                print("DECISION-2080 \(rules) \(grown ? "with its hall and mall" : ""): track \(track) m away, \(platforms.count) platforms, "
                      + "houses \(builder.state.stations.houseFootprints)")
                XCTAssertGreaterThan(track, 4.5, "under the viaduct's deck")
                XCTAssertLessThan(track, 15, "Kobe's own viaduct")
                XCTAssertFalse(platforms.isEmpty)
                XCTAssertFalse(builder.state.stations.underStationLandmarks.contains(stop), "the platforms' canopies are the game's")
                XCTAssertFalse(builder.state.stations.houseFootprints.isEmpty, "no building under the viaduct")
                for house in builder.state.stations.houseFootprints {
                    let outline = StationOutline(house, margin: 1).corners
                    XCTAssertFalse(corners.contains { Map3DScene.Builder.inside($0, [outline]) },
                                   "the game's own building in it")
                }
            }
        }
    }

    // MARK: -

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it.
    private static func scene(_ ground: OverseasGround, start: Int) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), half = 400 * metre
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        builder.levelGround(under: world.railwaySnapshot())
        return builder
    }
}
