import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2385: Taitung Station and exit 1 of the Kaohsiung Metro's
/// Central Park Station, the studio's two models: as they were passed; their
/// feet in the ground and their floors out of it wherever the game began;
/// Taitung on its lines' rails, whichever of the two is bought first, with
/// nothing in the trains' room, none of the game's own building and platforms
/// in it and its platforms beside the trains; the exit without the old green
/// roof, the underground station's other entrances clear of it; no street
/// through either; of the real buildings only their own not drawn again; and
/// their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2385StationsTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid

    private static let taitung = Map3DTaitungTRAStation.registration
    private static let exit = Map3DCentralParkEntrance.registration
    private static let both = [taitung, exit]

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured (the exit's from the middle of
    /// its plan); only the upright panes are windows, the exit's railings not.
    func testTheModelsAreTheStudios() throws {
        for (landmark, counts, box, pane) in [
            (Self.taitung, (7_852, 3_316), [-71.05, 73.69, -135.60, 163.34, 0, 23.6], Map3DPalette.paneSky),
            (Self.exit, (5_588, 2_428), [-29.63, 29.63, -27.36, 27.36, 0, 16.3], Map3DPalette.tunnelLining),
        ] as [(Map3DLandmarkRegistration, (Int, Int), [Float], UInt32)] {
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == landmark.id }.count, 1)
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                XCTAssertEqual(model.indices.count / 3, full ? counts.0 : counts.1, name)
                let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
                for (found, wanted) in zip([east.min(), east.max(), north.min(), north.max(), up.min(), up.max()], box) {
                    XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
                }
                let windows = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
                XCTAssertFalse(windows.isEmpty, name)
                XCTAssertTrue(windows.allSatisfy { $0.color == pane && abs($0.nz) < 0.5 }, name)
                let lit = Set(model.vertices.filter { $0.layer == Map3DVertex.floodlit }.map(\.color))
                XCTAssertEqual(lit, Set(landmark.floodlit.map { landmark.palette[$0] }), name)
                print("DECISION-2385 \(name): floodlit \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)), glowing \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.glowing)), glass \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.curtainGlass)) of it")
            }
        }
        // The exit's railings, a metre of glass: the windows' colour, unlit.
        let near = Self.exit.model(full: true)
        XCTAssertTrue(near.vertices.contains { $0.layer == Map3DVertex.plain && $0.color == Map3DPalette.tunnelLining && abs($0.nz) < 0.1 })
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 64 beginnings, 8 m apart, with nothing
    /// bought: every foot goes on down into the ground, no floor is under it,
    /// and Taitung stands on its lines' rails, whole.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        for landmark in Self.both {
            let all = [true, false].map { landmark.model(full: $0).vertices }
            let feet = all.flatMap { $0.filter { $0.z < 0.01 } }
            let floors = all[0].filter { $0.nz > 0.9 && $0.z > landmark.sink + 0.05 && $0.z < landmark.sink + 2 }
            var least = Float.infinity, covered = -Float.infinity, shown = -Float.infinity, cut: Float = 0, rails: [Float] = []
            for step in 0..<64 {
                let world = try Self.world(landmark, east: Double(step % 8) * 8, north: Double(step / 8) * 8)
                let frame = try XCTUnwrap(RealWorldFrame(world: world))
                var (builder, built) = try Self.built(landmark, world: world, heights: heights, railways: railways)
                XCTAssertTrue(built.contains(landmark.id), landmark.id)
                let stood = Self.stood(landmark, &builder, world.railwaySnapshot(), frame)
                if landmark.station != nil {
                    let place = builder.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
                    rails.append(try XCTUnwrap(place.rails, "beginning \(step)").drawn)
                    cut = max(cut, place.share)
                }
                func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: stood.centre.x + vertex.x, z: stood.centre.z - vertex.y) - stood.foot }
                func up(_ z: Float) -> Float { z > landmark.sink - 0.01 ? z - landmark.sink + (rails.last ?? landmark.sink) : z }
                least = min(least, feet.map(ground).min()!)
                covered = max(covered, floors.map { ground($0) - up($0.z) }.max()!)
                shown = max(shown, floors.map { up($0.z) - ground($0) }.max()!)
            }
            print("DECISION-2385 \(landmark.id): feet \(least) m in the ground, the ground \(covered) m over a floor, a floor \(shown) m over the ground, \(cut) cut away, rails \(rails.min() ?? 0)–\(rails.max() ?? 0)")
            XCTAssertGreaterThan(least, 0.3, "\(landmark.id): a foot in the air")
            XCTAssertLessThan(covered, 0, "\(landmark.id): the ground over a floor")
            XCTAssertLessThan(cut, 0.0001, "\(landmark.id): cut away for the trains")
        }
    }

    // MARK: - Taitung

    func testTaitungBeforeAnythingIsBought() throws {
        let session = GameSession(world: try Self.world(Self.taitung, east: 0, north: 0), language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        session.heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        try checkTaitung(session, "nothing", bought: false, cut: 0.0001)
    }

    /// The station by itself, as its pin's card sells it.
    func testTaitungBoughtByItself() throws {
        try checkTaitung(try Self.alone("臺東", in: "tra_sched"), "the station alone", bought: true, cut: 0.03)
    }

    /// The Taitung Line and the South-Link Line, each by itself and the two
    /// in either order. The game lays the station's four tracks 6 m apart,
    /// the real ones have the platforms between them: the third runs through
    /// the middle platform, which is cut away beside it (a tenth of the model
    /// at most; the hall is whole).
    func testTaitungWithItsLines() throws {
        for lines in [[RealBranchLine.taitungLine], [RealBranchLine.southLinkLine],
                      [RealBranchLine.taitungLine, RealBranchLine.southLinkLine], [RealBranchLine.southLinkLine, RealBranchLine.taitungLine]] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            _ = try SharedStationLayoutTests.buy(lines, on: session)
            try checkTaitung(session, lines.joined(separator: " then "), bought: true, cut: 0.10)
        }
    }

    func testTaitungInTheDemo() async throws {
        try checkTaitung(try await Map3DStudioStationPlacementTests.demo(at: "臺東", in: "tra_sched", laid: true), "the demo", bought: true, cut: 0.0001)
    }

    // MARK: - Central Park's exit

    /// The Red Line runs under the ground here; the station bought by itself
    /// stands on it, with no entrance to go down.
    func testTheExitBeforeAndAfterItsLineIsBought() async throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        try checkExit(session, "nothing", others: 0)
        _ = try SharedStationLayoutTests.buy(["krtc:KR"], on: session)
        try checkExit(session, "the Red Line", others: 1)
        try checkExit(try Self.alone("中央公園", in: "krtc"), "the station alone", others: 0)
        try checkExit(try await Map3DStudioStationPlacementTests.demo(at: "中央公園", in: "krtc", laid: true), "the demo", others: 1)
    }

    // MARK: - Both

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in either; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for landmark in Self.both {
            let site = Sites.Site(landmark: landmark, origin: (0, 0), middle: .zero, triangles: (0, 0), floor: 0)
            let (builder, _) = try Sites.scene(site)
            let half = Double(max(landmark.size.x, landmark.size.y) / 2 + 60) * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(site), cityTiles: [], heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(landmark.model(full: true))
            let standing = props.filter { spot in [0.5, 2, 4].contains { body.holds(spot.x, -spot.z, landmark.sink + $0) } }
            print("DECISION-2385 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(landmark.id): nothing round it")
        }
    }

    // MARK: -

    private func checkTaitung(_ session: GameSession, _ name: String, bought: Bool, cut: Float) throws {
        let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let landmark = Self.taitung
        var (builder, built) = try Self.built(landmark, world: world, heights: session.heights, railways: session.railways)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        XCTAssertTrue(built.contains(landmark.id), name)
        let gaps = Self.edges.map { u in Self.gaps(from: u, to: place) }
        let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
        let depth = feet.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min()!
        print("DECISION-2385 \(name): rails \(place.rails?.drawn ?? -1) m over its foot, \(place.share) cut away, feet \(depth) m in the ground, platform edges to tracks \(gaps)")
        XCTAssertLessThanOrEqual(place.share, cut, "\(name): cut away for the trains")
        for full in [true, false] {
            XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.05, "\(name): m² in the trains' room")
        }
        XCTAssertGreaterThan(depth, 0.3, "\(name): a foot in the air")

        // The game's station it stands for: its own, and none beside it.
        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                guard platform.platform.station == station.id, let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
                return place.plan.covers(path.at(path.length / 2).point)
            }
        }
        XCTAssertEqual(games.map(\.name), bought ? ["臺東"] : [], name)
        for station in games {
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), name)
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): the game's platforms")
        }
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(name): an entrance in it")
        try checkStreets(landmark, builder, place.centre, frame, name)
        try checkBuildings(landmark, place.centre, [true, false].map { place.stood(landmark.model(full: $0)) }, &builder, frame, name)
    }

    /// The exit stands as it was surveyed whatever is bought, once; the
    /// station's other entrances are the game's own, none of them in it, and
    /// the green wave roof that stood over the platforms' middle is gone.
    private func checkExit(_ session: GameSession, _ name: String, others: Int) throws {
        let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let landmark = Self.exit
        var (builder, built) = try Self.built(landmark, world: world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(built.contains(landmark.id), name)
        let (centre, foot) = Self.stood(landmark, &builder, snapshot, frame)
        let meshes = [true, false].map { landmark.model(full: $0).placed(origin: centre, ground: foot, rotation: 0) }
        let plan = LandmarkPlan(meshes[1])
        let entrances = builder.state.underground.exits.filter { id, _ in world.station(id: id)?.name == "中央公園" }.values.flatMap { $0 }
        let near = entrances.map { hypot($0.point.x - centre.x, $0.point.z - centre.z) }.sorted()
        print("DECISION-2385 \(name): the exit's foot at \(foot), the station's other entrances \(near) m from its middle")
        // Of the two plain ones the station under the ground has, the one
        // that would stand where Exit 1 does is not drawn.
        XCTAssertEqual(entrances.count, others, "\(name): the station's other entrances")
        // Bought by itself the station stands on the ground, and its house
        // reaches some 9 m into Exit 1's east end (decision 2385 §5, left
        // for later); no other house does.
        let houses = builder.state.stations.houseFootprints.filter { $0.contains(where: plan.covers) }
        XCTAssertEqual(houses.count, name == "the station alone" ? 1 : 0, "\(name): a station house in it")
        let body = Solid(landmark.model(full: true))
        for entrance in entrances {
            // Its canopy, some 6 m long.
            for along in stride(from: Float(-6), through: 6, by: 1) {
                let at = entrance.point + entrance.forward * along
                XCTAssertTrue(body.crossings(at.x - centre.x, centre.z - at.z).isEmpty, "\(name): an entrance in it")
            }
            XCTAssertFalse(plan.covers(entrance.point), "\(name): an entrance in it")
        }
        let roofs = builder.nearMeshes.values.flatMap(\.vertices).filter {
            $0.color == Map3DPalette.gymGreen && hypot($0.x - centre.x - 44, $0.z - centre.z) < 40
        }
        XCTAssertTrue(roofs.isEmpty, "\(name): the green roof")
        try checkStreets(landmark, builder, centre, frame, name)
        try checkBuildings(landmark, centre, meshes, &builder, frame, name)
    }

    /// The streets for cars: none through it, across the whole of their width.
    private func checkStreets(_ landmark: Map3DLandmarkRegistration, _ builder: Map3DScene.Builder, _ centre: Map3DPoint,
                              _ frame: RealWorldFrame, _ name: String) throws {
        let body = Solid(landmark.model(full: true)), reach = hypot(landmark.size.x, landmark.size.y) / 2 + 40
        var streets = 0, under = Set<String>()
        for road in Map3DBaseMap(tiles: try Self.baseMap.get(), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).groundRoads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                guard length > 0.01, Map3DScene.Builder.distance(Map3DPoint(centre.x, 0, centre.z), from, to) < reach else { continue }
                streets += 1
                let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int(length.rounded(.up)))
                for step in 0...steps {
                    for across in -4...4 {
                        let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 4)
                        if !body.crossings(p.x - centre.x, centre.z - p.z).isEmpty { under.insert("\(road.kind) at \(Int(p.x - centre.x)) \(Int(centre.z - p.z))") }
                    }
                }
            }
        }
        print("DECISION-2385 \(name): \(landmark.id): of \(streets) stretches of street beside it, under it \(under.sorted())")
        XCTAssertGreaterThan(streets, 2, landmark.id)
        XCTAssertEqual(under, [], "\(name): \(landmark.id): a street through it")
    }

    /// Of the map's buildings only its own are not drawn, and none of the
    /// others is in it.
    private func checkBuildings(_ landmark: Map3DLandmarkRegistration, _ centre: Map3DPoint, _ meshes: [Map3DMesh],
                                _ builder: inout Map3DScene.Builder, _ frame: RealWorldFrame, _ name: String) throws {
        builder.target = .near
        let placed = Sites.triangles(builder), points = Set(meshes.flatMap(\.vertices).map { SIMD2($0.x, $0.z) })
        var gone: [SIMD2<Float>] = [], drawn = 0
        for building in Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, $0.z) }, middle = ring.reduce(.zero, +) / Float(ring.count)
            guard hypot(middle.x - centre.x, middle.y - centre.z) < hypot(landmark.size.x, landmark.size.y) / 2 + 40 else { continue }
            var one = builder
            one.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            let local = SIMD2(middle.x - centre.x, centre.z - middle.y)
            if Sites.triangles(one) > placed {
                drawn += 1
                XCTAssertFalse(points.contains { Map3DWuriStationsTests.inside($0, ring) }, "\(name): the building round \(local) stands in \(landmark.id)")
            } else {
                gone.append(local)
            }
        }
        print("DECISION-2385 \(name): \(landmark.id): buildings gone \(gone), drawn \(drawn)")
        // Round Taitung the town and the station's own annexes stay; the
        // exit is in a park, with no other building by it.
        if landmark.station != nil { XCTAssertGreaterThan(drawn, 20, "\(name): \(landmark.id)") }
        for spot in landmark.keeps {
            XCTAssertFalse(gone.contains { hypot($0.x - spot.east, $0.y - spot.north) < 6 }, "\(name): the building at \(spot)")
        }
    }

    // MARK: -

    private static let baseMap = Result {
        try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
    }

    /// Taitung's six platform edges beside the tracks, west to east: metres
    /// across the line that runs 6.818° east of north through its origin.
    private static let edges: [Float] = [-55.30, -46.50, -37.70, -28.70, -21.51, -12.80]

    /// How far, least and most, every metre of the edge is from the middle
    /// of the nearest track drawn there, along the platforms' common length.
    private static func gaps(from u: Float, to place: Map3DScene.Builder.StationLandmarkPlace) -> ClosedRange<Float> {
        let angle: Float = 6.818 * .pi / 180
        var least = Float.infinity, most: Float = 0
        for v in stride(from: Float(-134), through: 138, by: 2) {
            let at = Map3DPoint(place.centre.x + u * cos(angle) + v * sin(angle), 0, place.centre.z - (v * cos(angle) - u * sin(angle)))
            let gap = place.room.stretches.map { Map3DScene.Builder.distance(at, Map3DPoint($0.a.x, 0, $0.a.z), Map3DPoint($0.b.x, 0, $0.b.z)) }.min() ?? .infinity
            (least, most) = (min(least, gap), max(most, gap))
        }
        return least...max(least, most)
    }

    /// Where a landmark stands: its middle, and its foot over the datum.
    private static func stood(_ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder, _ snapshot: RailwaySnapshot,
                              _ frame: RealWorldFrame) -> (centre: Map3DPoint, foot: Float) {
        if landmark.station != nil {
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            return (place.centre, place.ground)
        }
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), centre = builder.point(x: at.x, y: at.y, height: 0)
        return (centre, builder.drawnGround(x: centre.x, z: centre.z) - landmark.sink)
    }

    /// The scene round a landmark, its ground levelled as the game's is.
    private static func built(_ landmark: Map3DLandmarkRegistration, world: GameWorld, heights: HeightGrid?,
                              railways: RealRailways?) throws -> (Map3DScene.Builder, Set<String>) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), reach = 500 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(),
                                         region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: heights)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planUndergroundExits(snapshot, frame: frame)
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

    /// A game with the one station bought from its pin's card.
    private static func alone(_ station: String, in system: String) throws -> GameSession {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let real = try BundledRealData.station(station, in: system)
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), session.message?.text ?? "")
        return session
    }

    /// A new game begun `east` and `north` metres from the landmark.
    private static func world(_ landmark: Map3DLandmarkRegistration, east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                             longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }
}
