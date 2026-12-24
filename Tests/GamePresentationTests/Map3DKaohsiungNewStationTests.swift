import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2003: the studio's canopy of Kaohsiung Main Station: as it was
/// passed, its plazas on the ground and every foot down into it wherever
/// the game began, the streets under it with room for their traffic, beside
/// its two towers, the real outlines it is made from not drawn again and
/// their neighbours kept, over the station before and after it is
/// bought.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets;
/// `Map3DKaohsiungOldStationTests` its distance from the 1941 station.)
@MainActor
final class Map3DKaohsiungNewStationTests: XCTestCase {
    private static let landmark = Map3DKaohsiungNewStation.registration
    private static let towers = Map3DTaipeiLandmark.kaohsiungMainStation
    /// Its floor over the lowest foot of its model.
    private static let floor: Float = 1.5

    func testTheModelIsTheStudios() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
        XCTAssertEqual(Set(landmark.palette).count, 11, "the studio's eleven materials keep apart")
        XCTAssertEqual(landmark.station?.maxShift, 0)
        for (full, triangles) in [(true, 5_580), (false, 2_152)] {
            let model = landmark.model(full: full), name = "\(full)"
            XCTAssertEqual(model.indices.count / 3, triangles, name)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), name)
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.x).min()), -326.63, accuracy: 0.011, name)
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.x).max()), 326.82, accuracy: 0.011, name)
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()) - Self.floor, 13.30, accuracy: 0.011, name)
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).min()), 0, accuracy: 0.001, name)
            // Only its upright panes are glass, lit after dark.
            let glass = model.vertices.filter { $0.layer != Map3DVertex.plain }
            XCTAssertFalse(glass.isEmpty, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.02 }, name)
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under it in each
    /// game: at every one of 16 beginnings, as the map draws it, levelled
    /// (decision 737), every column, wall and arm goes on down into it, and
    /// it covers none of the plazas.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.landmark
        let models = [landmark.model(full: true), landmark.model(full: false)]
        let feet = models.flatMap { $0.vertices.filter { $0.z < 0.01 } }
        XCTAssertGreaterThan(feet.count, 800)
        let paving = models.flatMap(Self.paving)
        XCTAssertGreaterThan(paving.count, 2_000)
        var least = Float.infinity, over = -Float.infinity
        for step in 0..<16 {
            var (builder, frame) = try Self.scene(east: Double(step % 4) * 16, north: Double(step / 4) * 16)
            let place = builder.stationLandmarkPlace(landmark, snapshot: nil, frame: frame)
            XCTAssertTrue(place.stands)
            XCTAssertTrue(place.plinths.isEmpty, "a base under its arms would be a slab 653 m long")
            for foot in feet {
                least = min(least, builder.drawnGround(x: place.centre.x + foot.x, z: place.centre.z - foot.y) - place.ground)
            }
            for spot in paving {
                over = max(over, builder.drawnGround(x: place.centre.x + spot.x, z: place.centre.z - spot.y) - place.ground - spot.z)
            }
        }
        print("DECISION-2003 its feet at least \(least) m in the ground, the ground at most \(over) m over its plazas")
        XCTAssertGreaterThan(least, 0.1, "in the air")
        XCTAssertLessThan(over, -0.02, "the ground over its plazas")
    }

    /// The streets the map draws under its arms keep 4.2 m, the height the
    /// real ones are signed for, over their whole width, no column in them.
    func testTheStreetsRunUnderIt() throws {
        let landmark = Self.landmark
        var (builder, frame) = try Self.scene(east: 0, north: 0)
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let place = builder.stationLandmarkPlace(landmark, snapshot: nil, frame: frame)
        for full in [true, false] {
            let model = landmark.model(full: full)
            var under = 0, room = Float.infinity
            for road in map.groundRoads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = SIMD2(Float(a.x), Float(a.z)), along = SIMD2(Float(b.x), Float(b.z)) - from
                    let length = (along * along).sum().squareRoot()
                    guard length > 0.1 else { continue }
                    let across = SIMD2(-along.y, along.x) / length
                    for step in 0...Int(length.rounded(.up)) {
                        for side in -2...2 {
                            let spot = from + along * min(Float(step) / length, 1) + across * (half * Float(side) / 2)
                            guard abs(spot.x - place.centre.x) < 330, abs(spot.y - place.centre.z) < 170,
                                  let low = Self.lowest(of: model, over: spot.x - place.centre.x, place.centre.z - spot.y) else { continue }
                            under += 1
                            room = min(room, place.ground + low - builder.drawnGround(x: spot.x, z: spot.y))
                        }
                    }
                }
            }
            print("DECISION-2003 \(full): \(under) points of the streets under it, \(room) m of room at the least")
            XCTAssertGreaterThan(under, 200, "the streets under it")
            XCTAssertGreaterThan(room, 4.2, "\(full)")
        }
    }

    /// It stands round the two towers, half a metre or more from each.
    func testItStandsBesideTheTowers() throws {
        let landmark = Self.landmark
        XCTAssertEqual(landmark.latitude, Self.towers.latitude, accuracy: 0.000001)
        XCTAssertEqual(landmark.longitude, Self.towers.longitude, accuracy: 0.000001)
        XCTAssertEqual(Self.towers.canopy?.id, landmark.id)
        for full in [true, false] {
            let model = landmark.model(full: full)
            for (name, plan) in [("offices", LandmarkMesh.kaohsiungOffices), ("hotel", LandmarkMesh.kaohsiungHotel)] {
                var clear = Float.infinity
                for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                    let ring = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint($0.x, 0, -$0.y) }
                    for corner in 0..<3 {
                        XCTAssertFalse(LandmarkMesh.contains(plan, (x: ring[corner].x, y: -ring[corner].z)), "\(name) \(full)")
                        for k in plan.indices {
                            let a = Map3DPoint(plan[k].x, 0, -plan[k].y), next = plan[(k + 1) % plan.count]
                            let b = Map3DPoint(next.x, 0, -next.y)
                            clear = min(clear, Map3DScene.Builder.distance(ring[corner], a, b),
                                        Map3DScene.Builder.distance(a, ring[corner], ring[(corner + 1) % 3]))
                        }
                    }
                }
                print("DECISION-2003 \(full): \(clear) m from the \(name)")
                XCTAssertGreaterThan(clear, 0.5, "\(name) \(full)")
                XCTAssertLessThan(clear, 2, "\(name) \(full): still round it")
            }
        }
    }

    /// Of the real outlines round it, its own canopy and lift, the two
    /// towers', the old station's and one the map's file still has against
    /// its north plaza, gone from OpenStreetMap, are not drawn; every other
    /// is, and none of them reaches into it.
    func testOnTheMap() throws {
        let landmark = Self.landmark
        var (builder, frame) = try Self.scene(east: 0, north: 0)
        XCTAssertNotNil(builder.addTaipeiLandmarks(frame: frame)[Self.towers])
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
        let place = builder.stationLandmarkPlace(landmark, snapshot: nil, frame: frame)
        let points = Set(landmark.model(full: true).vertices.map { SIMD2($0.x + place.centre.x, place.centre.z - $0.y) })
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        var gone: [Map3DPoint] = [], kept = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x - place.centre.x) < 400, abs(middle.z - place.centre.z) < 250 else { continue }
            if builder.underLandmark(middle) || builder.underLandmark(outline: ring) {
                gone.append(middle - place.centre)
            } else {
                kept += 1
                let plan = ring.map { (x: $0.x, y: $0.z) }
                XCTAssertFalse(points.contains { LandmarkMesh.contains(plan, (x: $0.x, y: $0.y)) }, "in the building at \(middle)")
            }
        }
        print("DECISION-2003 not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(kept) drawn")
        XCTAssertEqual(gone.count, 6)
        XCTAssertGreaterThan(kept, 200)
    }

    /// The Taiwan Railway's Kaohsiung, bought by itself, is laid on the
    /// ground: the canopy stays over it, whole but for what stands on the
    /// tracks and platforms, where it was, and the game draws no station
    /// building of its own there.
    func testItStandsOverTheBoughtStation() throws {
        let landmark = Self.landmark
        let real = try BundledRealData.station("高雄", in: "tra_sched")
        var world = GameWorld.newGame(anchor: try XCTUnwrap(real.anchor))
        try world.mapGround()
        world.setUnlimitedFunds(true)
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        session.heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        XCTAssertTrue(try Map3DStationLandmarksTests.built(round: landmark, world: session.world, heights: session.heights).built.contains(landmark.id))
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "tra_sched")), session.message?.text ?? "")
        let station = try XCTUnwrap(session.world.stations.first { $0.name == "高雄" }?.id)
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: session.world, heights: session.heights)
        XCTAssertTrue(built.contains(landmark.id))
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station))
        XCTAssertFalse(builder.state.stations.studiedStations.contains(station))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: try XCTUnwrap(RealWorldFrame(world: session.world)))
        XCTAssertGreaterThan(place.intrusion, 0)
        XCTAssertLessThan(place.share, 0.02, "what is cut away")
        XCTAssertNil(place.rails, "not lifted onto them")
    }

    /// The metro's Red Line, bought, runs deep under it: nothing of the
    /// canopy is cut, the towers stand with it, and the metro's station
    /// draws no entrances of its own through it.
    func testItStandsOverTheBoughtRedLine() throws {
        let landmark = Self.landmark
        let session = try RealLineAcquisitionTests.game(round: "krtc:KR", side: 1 << 21, heights: true)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "krtc:KR" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let station = try XCTUnwrap(session.world.stations.first { $0.name == "高雄車站" }?.id)
        var (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: session.world, heights: session.heights)
        XCTAssertTrue(built.contains(landmark.id))
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station))
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let place = builder.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame)
        XCTAssertEqual(place.intrusion, 0, "nothing of it cut away")
        XCTAssertNotNil(builder.addTaipeiLandmarks(frame: frame)[Self.towers])
    }

    /// The scene round it in a game begun `east` and `north` metres from
    /// it; its ground as the map draws it, levelled and let down to its
    /// water.
    private static func scene(east: Double, north: Double) throws -> (Map3DScene.Builder, RealWorldFrame) {
        let degree = 111_319.49
        let latitude = landmark.latitude + north / degree
        let longitude = landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))
        var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: latitude, longitude: longitude, half: 500)
        let water = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")
        let grid = try WaterGrid(data: Data(contentsOf: water))
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
        let start = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
        var world = GameWorld.newGame(anchor: anchor, land: [], water: grid.cells(frame: start, bounds: GameWorld.newGameBounds))
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        builder = Map3DScene.Builder(originX: builder.originX, originY: builder.originY, region: builder.region, world: world,
                                     heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
        builder.state.water.grid = grid
        builder.levelGround(under: world.railwaySnapshot())
        return (builder, frame)
    }

    /// The plazas of `model`, a point every metre or so of them.
    private static func paving(of model: LandmarkMesh) -> [SIMD3<Float>] {
        var spots: [SIMD3<Float>] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            guard corners.allSatisfy({ $0.nz > 0.9 && $0.z > floor && $0.z < floor + 0.2 }) else { continue }
            let (a, b, c) = (SIMD3(corners[0].x, corners[0].y, corners[0].z), SIMD3(corners[1].x, corners[1].y, corners[1].z),
                             SIMD3(corners[2].x, corners[2].y, corners[2].z))
            let steps = max(1, Int(max(hypot(b.x - a.x, b.y - a.y), hypot(c.x - a.x, c.y - a.y)).rounded(.up)))
            for i in 0...steps {
                for j in 0...(steps - i) {
                    spots.append(a + (b - a) * (Float(i) / Float(steps)) + (c - a) * (Float(j) / Float(steps)))
                }
            }
        }
        return spots
    }

    /// The height of the lowest triangle of `model` over the point `x`
    /// metres east and `y` north of its middle; `nil` where it has none.
    private static func lowest(of model: LandmarkMesh, over x: Float, _ y: Float) -> Float? {
        var low: Float?
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let a = model.vertices[Int(model.indices[at])], b = model.vertices[Int(model.indices[at + 1])], c = model.vertices[Int(model.indices[at + 2])]
            guard min(a.x, b.x, c.x) <= x, max(a.x, b.x, c.x) >= x, min(a.y, b.y, c.y) <= y, max(a.y, b.y, c.y) >= y else { continue }
            let whole = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
            guard abs(whole) > 1e-4 else { continue }
            let u = ((x - a.x) * (c.y - a.y) - (c.x - a.x) * (y - a.y)) / whole
            let v = ((b.x - a.x) * (y - a.y) - (x - a.x) * (b.y - a.y)) / whole
            guard u >= 0, v >= 0, u + v <= 1 else { continue }
            let z = a.z + (b.z - a.z) * u + (c.z - a.z) * v
            low = min(low ?? z, z)
        }
        return low
    }
}
