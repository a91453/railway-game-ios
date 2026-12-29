import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2377: the high-speed Changhua, Yunlin and Chiayi, the studio's
/// models: as they were passed; their feet in the ground and their floors out
/// of it wherever the game began; each on the line's rails, nothing bought,
/// the station by itself, the whole line and the demo's, with nothing in the
/// trains' room, its platforms beside the trains and none of the game's own
/// buildings and platforms in it; no street through any of them; and of the
/// real buildings only their own not drawn again.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2377StationsTests: XCTestCase {
    private typealias Place = Map3DScene.Builder.StationLandmarkPlace

    private enum Laid { case nothing, alone, line }

    private struct Site {
        let name: String
        let landmark: Map3DLandmarkRegistration
        /// Its two platforms' edges beside the tracks on the model, south to
        /// north, metres east and north.
        let edges: [[SIMD2<Float>]]
        /// The box round its model.
        let box: [Float]
        let triangles: (near: Int, far: Int)
        let glass: UInt32
    }

    private static let changhua = Site(name: "彰化", landmark: Map3DChanghuaHSRStation.registration,
                                       edges: [[.init(-122.31, -116.52), .init(150.43, 65.31)], [.init(-109.38, -135.92), .init(163.37, 45.91)]],
                                       box: [-126.97, 168.01, -142.83, 72.25, 0, 24.62], triangles: (8_668, 2_916), glass: Map3DPalette.paneSky)
    private static let yunlin = Site(name: "雲林", landmark: Map3DYunlinHSRStation.registration,
                                     edges: [[.init(-91.42, -162.42), .init(22.39, 162.74)], [.init(-70.42, -169.13), .init(42.93, 154.71)]],
                                     box: [-98.53, 66.17, -171.67, 165.27, 0, 23.06], triangles: (8_276, 3_604), glass: Map3DPalette.patinaGreen)
    private static let chiayi = Site(name: "嘉義", landmark: Map3DChiayiHSRStation.registration,
                                     edges: [[.init(35.84, -165.12), .init(51.12, 164.43)], [.init(57.94, -166.14), .init(73.21, 163.41)]],
                                     box: [23.67, 80.76, -166.5, 164.95, 0, 23.9], triangles: (5_416, 2_304), glass: Map3DPalette.paneSky)
    private static let sites = [changhua, yunlin, chiayi]
    private static let hall = Map3DChiayiHSRStation.hall

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured; only the upright panes are
    /// glass; and no other model of the stations.
    func testTheModelsAreTheStudios() throws {
        let models: [(Map3DLandmarkRegistration, [Float], (near: Int, far: Int), UInt32)] = Self.sites.map { ($0.landmark, $0.box, $0.triangles, $0.glass) }
            + [(Self.hall, [-48.91, 48.91, -71.02, 71.02, 0, 15.76], (4_356, 1_816), Map3DPalette.paneSky)]
        for (landmark, box, triangles, pane) in models {
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == landmark.id }.count, 1)
            XCTAssertNil(Map3DExteriorStudy.allCases.first { hypot($0.origin.latitude - landmark.latitude, $0.origin.longitude - landmark.longitude) < 0.005 },
                         "the study it replaces")
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                XCTAssertEqual(model.indices.count / 3, full ? triangles.near : triangles.far, name)
                let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
                for (found, wanted) in zip([east.min(), east.max(), north.min(), north.max(), up.min(), up.max()], box) {
                    XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
                }
                let glass = model.vertices.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit }
                XCTAssertFalse(glass.isEmpty, name)
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == pane && abs($0.nz) < 0.7 }, name)
                let lit = Set(model.vertices.filter { $0.layer == Map3DVertex.floodlit }.map(\.color))
                XCTAssertEqual(lit, Set(landmark.floodlit.map { landmark.palette[$0] }), name)
                print("DECISION-2377 \(name): floodlit \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)), glass \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.curtainGlass)) of it")
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 16 beginnings, 16 m apart, with nothing
    /// bought: every foot goes on down into the ground, and the station
    /// stands on its line's rails, whole.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        for site in Self.sites {
            var least: [String: Float] = [:], covered: [String: Float] = [:], bare: [String: Float] = [:], cut: Float = 0, rails: [Float] = []
            for step in 0..<16 {
                let world = try Self.world(at: site.landmark, east: Double(step % 4) * 16, north: Double(step / 4) * 16)
                var (builder, built) = try Self.built(site, world: world, heights: heights, railways: railways)
                let place = try builder.stationLandmarkPlace(site.landmark, snapshot: world.railwaySnapshot(), frame: XCTUnwrap(RealWorldFrame(world: world)))
                rails.append(try XCTUnwrap(place.rails, "\(site.name) beginning \(step)").drawn)
                cut = max(cut, place.share)
                for (landmark, centre, foot) in try Self.pieces(site, place, &builder, world) {
                    XCTAssertTrue(built.contains(landmark.id), "\(landmark.id) beginning \(step)")
                    let found = Self.ground(landmark, centre, foot, &builder)
                    least[landmark.id] = min(least[landmark.id] ?? .infinity, found.feet)
                    covered[landmark.id] = max(covered[landmark.id] ?? -.infinity, found.floors.max)
                    bare[landmark.id] = max(bare[landmark.id] ?? -.infinity, -found.floors.min)
                }
            }
            print("DECISION-2377 \(site.name): feet \(least) m in the ground, the ground \(covered) m over a floor and \(bare) m under one, \(cut) cut away, rails \(rails.min()!)–\(rails.max()!)")
            for (id, depth) in least { XCTAssertGreaterThan(depth, 0.3, "\(id): a foot in the air") }
            XCTAssertLessThan(cut, 0.015, "\(site.name): cut away for the trains")
        }
    }

    func testBeforeAnythingIsBought() throws {
        for site in Self.sites {
            let session = GameSession(world: try Self.world(at: site.landmark, east: 0, north: 0), language: .traditionalChinese)
            session.railways = try BundledRealData.railways()
            session.heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
            try check(site, session, "nothing", .nothing)
        }
    }

    /// Each station by itself, as its pin's card sells it.
    func testBoughtByThemselves() throws {
        for site in Self.sites {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(site.name, in: "thsr_sched")
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "thsr_sched")), session.message?.text ?? "")
            try check(site, session, "the station alone", .alone)
        }
    }

    func testWithTheLineBought() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        _ = try SharedStationLayoutTests.buy([RealBranchLine.taiwanHighSpeedRail], on: session)
        for site in Self.sites { try check(site, session, "the line", .line) }
    }

    func testInTheDemo() throws {
        let session = GameSession(world: try HighSpeedDemoTests.opened.get(), language: .english)
        session.railways = try HighSpeedDemoTests.railways()
        session.heights = HighSpeedDemoTests.heights
        for site in Self.sites { try check(site, session, "the demo", .line) }
    }

    // MARK: -

    private func check(_ site: Site, _ session: GameSession, _ name: String, _ laid: Laid) throws {
        let name = "\(site.name), \(name)", landmark = site.landmark
        let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        var (builder, built) = try Self.built(site, world: world, heights: session.heights, railways: session.railways)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        XCTAssertTrue(built.contains(landmark.id), name)
        let spot = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), origin = builder.point(x: spot.x, y: spot.y, height: 0)
        let moved = hypot(place.centre.x - origin.x, place.centre.z - origin.z)
        let rails = try XCTUnwrap(place.rails?.drawn, name)
        for full in [true, false] {
            XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.05, "\(name): m² in the trains' room")
        }
        let gaps = site.edges.map { Self.gaps(from: $0, to: place) }
        print("DECISION-2377 \(name): rails \(rails) m over the foot (\(landmark.station!.railHeight!)), \(place.share) cut away, moved \(moved) m,",
              "the platforms \(gaps) m from their tracks' middles")
        // Nothing bought, the line follows its drawing past the platforms; the
        // station by itself has two tracks between them, no loops.
        XCTAssertLessThan(place.share, [.line: 0.0001, .alone: 0.006, .nothing: 0.015][laid]!, "\(name): cut away for the trains")
        XCTAssertEqual(rails, landmark.station!.railHeight!, accuracy: laid == .nothing ? 0.95 : 0.3, "\(name): stretched")
        if laid == .line {
            for gap in gaps {
                XCTAssertGreaterThan(gap.lowerBound, 1.9, "\(name): a train scrapes its platform")
                XCTAssertLessThan(gap.upperBound, 3.2, "\(name): too far from the platform")
            }
            // Yunlin's stands where the line passes, as any station's model may.
            XCTAssertLessThan(moved, site.name == "雲林" ? 5 : 0.02, "\(name): off its place")
        }

        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                platform.platform.station == station.id && platform.points.contains { let p = builder.point($0); return hypot(p.x, p.z) < 150 }
            }
        }
        print("DECISION-2377 \(name): the game's \(games.map(\.name))")
        XCTAssertEqual(games.count, laid == .nothing ? 0 : 1, name)
        for station in games {
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), name)
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): the game's platforms")
        }
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(name): an entrance in it")

        var meshes: [(Map3DLandmarkRegistration, [Map3DMesh])] = []
        for (piece, centre, foot) in try Self.pieces(site, place, &builder, world) {
            XCTAssertTrue(built.contains(piece.id), "\(name): \(piece.id)")
            let found = Self.ground(piece, centre, foot, &builder)
            print("DECISION-2377 \(name): \(piece.id): feet \(found.feet) m in the ground, its floors \(-found.floors.max)–\(-found.floors.min) m over it")
            XCTAssertGreaterThan(found.feet, 0.3, "\(name): \(piece.id): a foot in the air")
            meshes.append((piece, piece.id == landmark.id ? [true, false].map { place.stood(piece.model(full: $0)) }
                                                          : [true, false].map { piece.model(full: $0).placed(origin: centre, ground: foot, rotation: 0) }))
        }
        if meshes.count > 1 {
            // The hall where it was modelled beside the viaduct, its bridge's
            // end in it, and out of the trains' room too.
            let hall = try Self.pieces(site, place, &builder, world)[1].1
            XCTAssertEqual(hall.x - origin.x, -16.41, accuracy: 0.05, name)
            XCTAssertEqual(hall.z - origin.z, 0.88, accuracy: 0.05, name)
            for mesh in meshes[1].1 { XCTAssertEqual(place.room.intrusion(of: mesh), 0, accuracy: 0.05, "\(name): the hall in the trains' room") }
        }
        try checkStreets(meshes, &builder, frame, name)
        try checkBuildings(meshes, &builder, frame, name)
    }

    /// The streets that run under them: how much room they leave.
    private func checkStreets(_ meshes: [(landmark: Map3DLandmarkRegistration, meshes: [Map3DMesh])], _ builder: inout Map3DScene.Builder,
                              _ frame: RealWorldFrame, _ name: String) throws {
        let roads = Map3DBaseMap(tiles: try Self.baseMap.get(), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads
        for (landmark, meshes) in meshes {
            var under = 0, least = Float.infinity, low: [String] = []
            for road in roads {
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z) / 2))
                    for step in 0..<steps {
                        let t = Float(step) / Float(steps)
                        let at = Map3DPoint(Float(a.x) + Float(b.x - a.x) * t, 0, Float(a.z) + Float(b.z - a.z) * t)
                        guard hypot(at.x, at.z) < 200, let lowest = meshes.compactMap({ Map3DWuriStationsTests.lowest(of: $0, over: at) }).min() else { continue }
                        let room = lowest - builder.drawnGround(x: at.x, z: at.z)
                        under += 1
                        least = min(least, room)
                        if room < 4.5 { low.append("\(road.kind) \(Int(at.x)) \(Int(-at.z)) \(room)") }
                    }
                }
            }
            print("DECISION-2377 \(name): \(landmark.id): streets under it: \(under) places, \(least) m; low \(low.count) \(low.prefix(6))")
            XCTAssertTrue(low.isEmpty, "\(name): \(landmark.id): a street through it")
        }
    }

    private func checkBuildings(_ meshes: [(landmark: Map3DLandmarkRegistration, meshes: [Map3DMesh])], _ builder: inout Map3DScene.Builder,
                                _ frame: RealWorldFrame, _ name: String) throws {
        builder.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        let points = Set(meshes.flatMap(\.meshes).flatMap(\.vertices).map { SIMD2($0.x, -$0.z) })
        var gone: [SIMD2<Float>] = [], drawn = 0
        for building in Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, -$0.z) }, middle = ring.reduce(.zero, +) / Float(ring.count)
            guard hypot(middle.x, middle.y) < 260 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            let inside = points.filter { Map3DWuriStationsTests.inside($0, ring) }.count
            if triangles(alone) == placed {
                gone.append(middle)
                print("DECISION-2377 \(name): gone \(middle), \(inside) of its corners in it")
            } else {
                drawn += 1
                XCTAssertEqual(inside, 0, "\(name): the building round \(middle) stands in it")
            }
        }
        print("DECISION-2377 \(name): buildings gone \(gone), drawn \(drawn)")
    }

    // MARK: -

    /// The station and what stands with it (Chiayi's hall): where the middle
    /// and the foot of each are.
    private static func pieces(_ site: Site, _ place: Place, _ builder: inout Map3DScene.Builder,
                               _ world: GameWorld) throws -> [(Map3DLandmarkRegistration, Map3DPoint, Float)] {
        var pieces = [(site.landmark, place.centre, place.ground)]
        if site.landmark.id == chiayi.landmark.id {
            let at = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: hall.latitude, longitude: hall.longitude)
            let centre = builder.point(x: at.x, y: at.y, height: 0)
            pieces.append((hall, centre, max(builder.drawnGround(x: centre.x, z: centre.z), hall.baseHeight) - hall.sink))
        }
        return pieces
    }

    /// How deep its shallowest foot is in the ground, and how far the ground
    /// is over its floors and paving near the street.
    private static func ground(_ landmark: Map3DLandmarkRegistration, _ centre: Map3DPoint, _ foot: Float,
                               _ builder: inout Map3DScene.Builder) -> (feet: Float, floors: (min: Float, max: Float)) {
        func over(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: centre.x + vertex.x, z: centre.z - vertex.y) - foot }
        let near = landmark.model(full: true).vertices
        let feet = (near + landmark.model(full: false).vertices).filter { $0.z < 0.01 }.map(over).min()!
        let floors = near.filter { $0.nz > 0.9 && $0.z > landmark.sink - 0.6 && $0.z < landmark.sink + 1.2 }.map { over($0) - $0.z }
        return (feet, (floors.min() ?? 0, floors.max() ?? 0))
    }

    /// How far, least and most, every metre of `edge` is from the middle of
    /// the nearest track drawn there.
    private static func gaps(from edge: [SIMD2<Float>], to place: Place) -> ClosedRange<Float> {
        var least = Float.infinity, most: Float = 0
        let a = edge[0], b = edge[1], length = hypot(b.x - a.x, b.y - a.y)
        for step in 0...Int(length) {
            let p = a + (b - a) * (Float(step) / length), at = Map3DPoint(place.centre.x + p.x, 0, place.centre.z - p.y)
            let gap = place.room.stretches.map { Map3DScene.Builder.distance(at, Map3DPoint($0.a.x, 0, $0.a.z), Map3DPoint($0.b.x, 0, $0.b.z)) }.min() ?? .infinity
            (least, most) = (min(least, gap), max(most, gap))
        }
        return least...max(least, most)
    }

    private static let baseMap = Result {
        try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
    }

    /// The scene round the station, its ground levelled as the game's is.
    private static func built(_ site: Site, world: GameWorld, heights: HeightGrid?, railways: RealRailways?) throws -> (Map3DScene.Builder, Set<String>) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let at = frame.worldPosition(latitude: site.landmark.latitude, longitude: site.landmark.longitude), reach = 600 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(),
                                         region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: heights)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        _ = builder.addTrack(snapshot)
        builder.state.realTrains.realTrackLines = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)?.shownLanes ?? []
        builder.addPlatforms(snapshot, frame: frame)
        builder.addViaducts()
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        return (builder, built)
    }

    /// A new game begun `east` and `north` metres from it.
    private static func world(at landmark: Map3DLandmarkRegistration, east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }
}
