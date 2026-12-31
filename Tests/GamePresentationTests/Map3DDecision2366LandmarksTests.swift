import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2366: the Taichung MRT's Taichung City Hall Station (G9), the
/// City Hall and the City Council, the studio's three models within 600 m of
/// each other: as they were passed; their feet in the ground and their floors
/// out of it wherever the game began; the station on its line's rails,
/// whichever way it is bought, with nothing in the trains' room, none of the
/// game's own buildings and platforms in it and its platforms as near the
/// trains as was agreed; no street through any of them; of the real buildings
/// only their own not drawn again; and their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2366LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid

    private static let station = Map3DTaichungCityHallMRTStation.registration
    private static let hall = Map3DTaichungCityHall.registration
    private static let council = Map3DTaichungCityCouncil.registration
    private static let towers = [hall, council]

    /// Every triangle the studio passed, near and far in one box, a
    /// centimetre from where it was measured; only the upright panes are
    /// glass.
    func testTheModelsAreTheStudios() throws {
        for (landmark, counts, box) in [
            (Self.station, (8_960, 3_996), [-88.66, 88.63, -86.53, 86.52, 0, 26.8]),
            (Self.hall, (5_870, 2_584), [-121.82, 121.93, -88.57, 88.61, 0, 51.3]),
            (Self.council, (5_074, 2_262), [-55.05, 55.05, -42.1, 42.1, 0, 73.5]),
        ] as [(Map3DLandmarkRegistration, (Int, Int), [Float])] {
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == landmark.id }.count, 1)
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                XCTAssertEqual(model.indices.count / 3, full ? counts.0 : counts.1, name)
                let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map(\.z)
                for (found, wanted) in zip([east.min(), east.max(), north.min(), north.max(), up.min(), up.max()], box) {
                    XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
                }
                let glass = model.vertices.filter { $0.layer != Map3DVertex.plain && $0.layer != Map3DVertex.floodlit }
                XCTAssertFalse(glass.isEmpty, name)
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky && abs($0.nz) < 0.5 }, name)
                // Lit after dark: the one stone each is registered with.
                let lit = Set(model.vertices.filter { $0.layer == Map3DVertex.floodlit }.map(\.color))
                XCTAssertEqual(lit, Set(landmark.floodlit.map { landmark.palette[$0] }), name)
                print("DECISION-2366 \(name): floodlit \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)), glass \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.curtainGlass)) of it")
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At 64 beginnings, 8 m apart, with nothing
    /// bought: every foot goes on down into the ground, no floor is under it,
    /// and the station stands on its line's rails, whole.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        var least: [String: Float] = [:], covered: [String: Float] = [:], blind: [String: Float] = [:], cut: Float = 0, rails: [Float] = []
        let models = [Self.station, Self.hall, Self.council].map { landmark in
            let all = [true, false].map { landmark.model(full: $0).vertices }
            return (landmark, feet: all.flatMap { $0.filter { $0.z < 0.01 } },
                    floors: all[0].filter { $0.nz > 0.9 && $0.z > landmark.sink + 0.05 && $0.z < landmark.sink + 2 },
                    panes: all[0].filter { $0.layer == Map3DVertex.curtainGlass && $0.z < landmark.sink + 4 })
        }
        for step in 0..<64 {
            let world = try Self.world(east: Double(step % 8) * 8, north: Double(step / 8) * 8)
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
            var (builder, built) = try Self.built(world: world, heights: heights, railways: railways)
            for (landmark, feet, floors, panes) in models {
                XCTAssertTrue(built.contains(landmark.id), landmark.id)
                let centre: Map3DPoint, foot: Float
                if landmark.id == Self.station.id {
                    let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
                    (centre, foot) = (place.centre, place.ground)
                    rails.append(try XCTUnwrap(place.rails, "beginning \(step)").drawn)
                    cut = max(cut, place.share)
                } else {
                    let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
                    centre = builder.point(x: at.x, y: at.y, height: 0)
                    foot = builder.drawnGround(x: centre.x, z: centre.z) - landmark.sink
                }
                func ground(_ vertex: Map3DVertex) -> Float { builder.drawnGround(x: centre.x + vertex.x, z: centre.z - vertex.y) - foot }
                least[landmark.id] = min(least[landmark.id] ?? .infinity, feet.map(ground).min()!)
                covered[landmark.id] = max(covered[landmark.id] ?? -.infinity, floors.map { ground($0) - $0.z }.max() ?? -.infinity)
                blind[landmark.id] = max(blind[landmark.id] ?? -.infinity, panes.map { ground($0) - $0.z }.max() ?? -.infinity)
            }
        }
        print("DECISION-2366: feet \(least) m in the ground, the ground \(covered) m over a floor and \(blind) m up a pane, \(cut) of the station cut away, rails \(rails.min()!)–\(rails.max()!)")
        for (id, depth) in [(Self.station.id, 0.5), (Self.hall.id, 0.85), (Self.council.id, 1.25)] as [(String, Float)] {
            XCTAssertGreaterThan(try XCTUnwrap(least[id]), depth, "\(id): a foot in the air")
            // The lowest step of the station's stairs may lie in the street.
            XCTAssertLessThan(try XCTUnwrap(covered[id]), id == Self.station.id ? 0.15 : 0, "\(id): the ground over a floor")
            XCTAssertLessThan(try XCTUnwrap(blind[id]), 0.2, "\(id): the ground up a pane")
        }
        // A sliver of the eastern platform, a centimetre wide.
        XCTAssertLessThan(cut, 0.0001, "cut away for the trains")
    }

    func testBeforeAnythingIsBought() throws {
        let world = try Self.world(east: 0, north: 0)
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        session.heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        try check(session, "nothing", bought: false)
    }

    /// The station by itself, as its pin's card sells it.
    func testBoughtByItself() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let real = try BundledRealData.station("市政府", in: "tmrt")
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "tmrt")), session.message?.text ?? "")
        try check(session, "the station alone", bought: true, cut: 0.001, eastern: false)
    }

    func testWithTheGreenLine() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: session)
        try check(session, "the Green Line", bought: true)
        let near = try RealLineAcquisitionTests.game(round: "tmrt:TG", side: 1 << 21, heights: true)
        _ = try SharedStationLayoutTests.buy(["tmrt:TG"], on: near)
        try check(near, "the Green Line, in a game begun on it", bought: true)
    }

    func testInTheDemo() async throws {
        try check(try await Map3DStudioStationPlacementTests.demo(at: "水安宮", in: "tmrt", laid: true), "the demo", bought: true, cut: 0.01)
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any of them; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for landmark in [Self.station, Self.hall, Self.council] {
            let site = Sites.Site(landmark: landmark, origin: (0, 0), middle: .zero, triangles: (0, 0), floor: 0)
            let (builder, _) = try Sites.scene(site)
            let half = Double(max(landmark.size.x, landmark.size.y) / 2 + 60) * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(site), cityTiles: [], heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            // Standing in something of it that is on the ground, not on the
            // street under its deck.
            let body = Solid(landmark.model(full: true))
            let standing = props.filter { spot in [0.5, 2, 4].contains { body.holds(spot.x, -spot.z, landmark.sink + $0) } }
            print("DECISION-2366 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(landmark.id): nothing round it")
        }
    }

    // MARK: -

    /// `cut`: the most of the station that may be cut away for the trains
    /// (a hundredth for the demo's line, which falls steeper to the south);
    /// `eastern`: whether a track is laid beside the eastern platform (the
    /// station by itself has only the other).
    private func check(_ session: GameSession, _ name: String, bought: Bool, cut: Float = 0.0001, eastern: Bool = true) throws {
        let world = session.world, snapshot = world.railwaySnapshot(), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let landmark = Self.station
        var (builder, built) = try Self.built(world: world, heights: session.heights, railways: session.railways)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        XCTAssertTrue(built.contains(landmark.id), name)
        XCTAssertLessThanOrEqual(place.share, cut, "\(name): cut away for the trains")
        let rails = try XCTUnwrap(place.rails?.drawn, name)
        for full in [true, false] {
            XCTAssertEqual(place.room.intrusion(of: place.mesh(landmark.model(full: full))), 0, accuracy: 0.05, "\(name): m² in the trains' room")
        }
        let feet = [true, false].flatMap { landmark.model(full: $0).vertices.filter { $0.z < 0.01 } }
        let depth = feet.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground }.min()!
        XCTAssertGreaterThan(depth, 0.5, "\(name): a foot in the air")

        // From each platform's edge to the middle of its track. The eastern
        // one is on the real track, which the line as it is bought lays up to
        // 1.6 m nearer the western: agreed for this station alone.
        let gaps = [Self.westernEdge, Self.easternEdge].map { edge in Self.gaps(from: edge, to: place) }
        print("DECISION-2366 \(name): rails \(rails - landmark.sink) m over the street, feet \(depth) m in it, the western platform \(gaps[0]) m from its track's middle, the eastern \(gaps[1])")
        for (gap, most) in zip(eastern ? gaps : [gaps[0]], [3.2, bought ? 3.55 : 3.2] as [Float]) {
            // The centimetres of a platform in its trains' way are cut: four
            // where the station bought by itself has a straight track.
            XCTAssertGreaterThan(gap.lowerBound, Map3DScene.Builder.stationCarHalf - 0.05, "\(name): a train against the platform")
            XCTAssertLessThan(gap.upperBound, most, "\(name): a platform too far from its train")
        }

        // The game's station it stands for: its own, and none beside it.
        let games = world.stations.filter { station in
            !station.isDepot && snapshot.platforms.contains { platform in
                guard platform.platform.station == station.id, let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
                return place.plan.covers(path.at(path.length / 2).point)
            }
        }
        XCTAssertEqual(games.map(\.name), bought ? ["市政府"] : [], name)
        for station in games {
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(station.id), name)
            XCTAssertFalse(builder.state.platforms.laidPlatforms.contains { $0.station == station.id }, "\(name): the game's platforms")
        }
        XCTAssertFalse(builder.state.stations.houseFootprints.contains { $0.contains(where: place.plan.covers) }, "\(name): a station house in it")
        XCTAssertFalse(builder.state.underground.exits.values.joined().contains { place.plan.covers($0.point) }, "\(name): an entrance in it")
        try Map3DDaqingStationsTests.checkStreets(landmark, &builder, place, frame, "DECISION-2366 \(name)", reach: (100, 100))

        // The three of them, all in one scene.
        var pieces = [(landmark, place.centre, [true, false].map { place.stood(landmark.model(full: $0)) })]
        for tower in Self.towers {
            XCTAssertTrue(built.contains(tower.id), "\(name): \(tower.id)")
            let at = frame.worldPosition(latitude: tower.latitude, longitude: tower.longitude), centre = builder.point(x: at.x, y: at.y, height: 0)
            let foot = builder.drawnGround(x: centre.x, z: centre.z) - tower.sink
            let feet = [true, false].flatMap { tower.model(full: $0).vertices.filter { $0.z < 0.01 } }
            let depth = feet.map { builder.drawnGround(x: centre.x + $0.x, z: centre.z - $0.y) - foot }.min()!
            print("DECISION-2366 \(name): \(tower.id): feet \(depth) m in the ground")
            XCTAssertGreaterThan(depth, 0.85, "\(name): \(tower.id): a foot in the air")
            pieces.append((tower, centre, [true, false].map { tower.model(full: $0).placed(origin: centre, ground: foot, rotation: 0) }))
            try checkStreets(tower, builder, centre, foot, frame, name)
        }
        try checkBuildings(pieces, &builder, frame, name)
    }

    /// The streets for cars: none under a tower or through its walls, across
    /// the whole of their width.
    private func checkStreets(_ landmark: Map3DLandmarkRegistration, _ builder: Map3DScene.Builder, _ centre: Map3DPoint, _ foot: Float,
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
        print("DECISION-2366 \(name): \(landmark.id): of \(streets) stretches of street beside it, under it \(under)")
        XCTAssertGreaterThan(streets, 3, landmark.id)
        XCTAssertEqual(under, [], "\(name): \(landmark.id): a street through it")
    }

    /// Of the map's buildings only their own are not drawn, none of the
    /// others is in any of them, and the four the station names stay.
    private func checkBuildings(_ pieces: [(landmark: Map3DLandmarkRegistration, centre: Map3DPoint, meshes: [Map3DMesh])],
                                _ builder: inout Map3DScene.Builder, _ frame: RealWorldFrame, _ name: String) throws {
        builder.target = .near
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        let points = pieces.map { piece in Set(piece.meshes.flatMap(\.vertices).map { SIMD2($0.x, $0.z) }) }
        var gone: [String: [SIMD2<Float>]] = [:], drawn: [String: Int] = [:], kept = Set<Int>()
        for building in Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let points3 = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let ring = points3.map { SIMD2($0.x, $0.z) }, middle = ring.reduce(.zero, +) / Float(ring.count)
            var alone: Bool?
            for (piece, points) in zip(pieces, points) {
                guard hypot(middle.x - piece.centre.x, middle.y - piece.centre.z) < hypot(piece.landmark.size.x, piece.landmark.size.y) / 2 + 40 else { continue }
                if alone == nil {
                    var one = builder
                    one.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                    alone = triangles(one) > placed
                }
                let local = SIMD2(middle.x - piece.centre.x, piece.centre.z - middle.y)
                if alone == true {
                    drawn[piece.landmark.id, default: 0] += 1
                    XCTAssertFalse(points.contains { Map3DWuriStationsTests.inside($0, ring) }, "\(name): the building round \(local) stands in \(piece.landmark.id)")
                    for (index, spot) in piece.landmark.keeps.enumerated()
                    where Map3DWuriStationsTests.inside(SIMD2(piece.centre.x + spot.east, piece.centre.z - spot.north), ring) { kept.insert(index) }
                } else {
                    gone[piece.landmark.id, default: []].append(local)
                }
            }
        }
        for (landmark, _, _) in pieces {
            print("DECISION-2366 \(name): \(landmark.id): buildings gone \(gone[landmark.id] ?? []), drawn \(drawn[landmark.id] ?? 0)")
            XCTAssertGreaterThan(drawn[landmark.id] ?? 0, 10, "\(name): \(landmark.id)")
        }
        XCTAssertEqual(kept, Set(Self.station.keeps.indices), "\(name): a neighbour it names is not drawn")
    }

    // MARK: -

    private static let baseMap = Result {
        try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
    }

    /// The two platforms' edges beside the tracks on the model, south to
    /// north, metres east and north.
    private static let westernEdge: [SIMD2<Float>] = [.init(-36.81, -55.86), .init(-21.40, -30.47), .init(14.40, 28.29)]
    private static let easternEdge: [SIMD2<Float>] = [.init(-28.35, -60.93), .init(19.84, 17.10), .init(23.37, 22.91)]

    /// How far, least and most, every metre of `edge` is from the middle of
    /// the nearest track drawn there.
    private static func gaps(from edge: [SIMD2<Float>], to place: Map3DScene.Builder.StationLandmarkPlace) -> ClosedRange<Float> {
        var least = Float.infinity, most: Float = 0
        for (a, b) in zip(edge, edge.dropFirst()) {
            for step in 0...Int(hypot(b.x - a.x, b.y - a.y)) {
                let p = a + (b - a) * (Float(step) / hypot(b.x - a.x, b.y - a.y)), at = Map3DPoint(place.centre.x + p.x, 0, place.centre.z - p.y)
                let gap = place.room.stretches.map { Map3DScene.Builder.distance(at, Map3DPoint($0.a.x, 0, $0.a.z), Map3DPoint($0.b.x, 0, $0.b.z)) }.min() ?? .infinity
                (least, most) = (min(least, gap), max(most, gap))
            }
        }
        return least...max(least, most)
    }

    /// The scene of all three, its ground levelled as the game's is.
    private static func built(world: GameWorld, heights: HeightGrid?, railways: RealRailways?) throws -> (Map3DScene.Builder, Set<String>) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let at = frame.worldPosition(latitude: station.latitude, longitude: station.longitude), reach = 800 * Double(WorldCoordinate.unitsPerMetre)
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

    /// A new game begun `east` and `north` metres from the station.
    private static func world(east: Double, north: Double) throws -> GameWorld {
        let degree = 111_319.49
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: station.latitude + north / degree,
                                             longitudeDegrees: station.longitude + east / (degree * cos(station.latitude * .pi / 180))))
        var world = GameWorld.newGame(anchor: anchor, land: [])
        try world.mapGround()
        return world
    }
}
