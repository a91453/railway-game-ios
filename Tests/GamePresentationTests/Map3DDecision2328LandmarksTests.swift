import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2328: the Kyoto Railway Museum's main hall, the Mizuki earthwork
/// where the JR Kagoshima Main Line cuts it and Tsuno Shrine, from the
/// studio's models: where they were surveyed, at one height over the sea from
/// each of their maps' beginnings, before the lines beside them are bought
/// and after; clear of the track and the streets, the museum of the
/// roundhouse in its bend and over the tracks its exhibits come in by; the
/// ground over none of the shrine's courts and no hole beside it; of the real
/// buildings only their own not drawn again, no tree or lamp of the map's in
/// them; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2328LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let museum = Checks.Site(landmark: Map3DKyotoRailwayMuseum.registration, origin: (34.9865151090, 135.7421916903), shift: (-0.075, 1.69),
                                            faces: (5_946, 2_646), box: [-85.09, 85.09, -116.02, 116.02], foot: 20.56, covered: 0, bare: 0, own: 3, neighbours: 20)
    private static let mizuki = Checks.Site(landmark: Map3DMizukiRuins.registration, origin: (33.517040998195, 130.491072191044), shift: (0, 0),
                                            faces: (5_116, 2_208), box: [-149.90, 149.90, -117.30, 117.30], foot: 19, covered: 0, bare: 0, own: 0, neighbours: 20)
    private static let tsuno = Checks.Site(landmark: Map3DTsunoShrine.registration, origin: (32.2624711822, 131.5586150112), shift: (0, 0),
                                           faces: (5_982, 2_588), box: [-36, 35, -108, 109], foot: 18, covered: 0, bare: 0, own: 2, neighbours: 10)
    private static let sites = [museum, mizuki, tsuno]

    /// Every triangle kept, near and far in one box, where the studio's
    /// origin puts it.
    func testTheyStandAsSurveyed() throws { try Checks.checkModels(Self.sites) }

    /// From each of their maps' beginnings the same ground, and their feet
    /// where they were surveyed.
    func testOneGroundWhereverTheGameBegan() throws {
        for site in Self.sites {
            let landmark = site.landmark, ground = try Self.ground(landmark)
            XCTAssertEqual(ground.layout.starts.count, landmark.map == "fukuoka" ? 8 : 6)
            var seen = Set<[Float]>()
            for start in ground.layout.starts.indices {
                let (builder, _) = try Self.scene(landmark, start: start)
                XCTAssertEqual(max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink, site.foot, accuracy: 0.05, landmark.id)
                seen.insert(stride(from: site.box[0] - 30, through: site.box[1] + 30, by: 4).flatMap { x in
                    stride(from: site.box[2] - 30, through: site.box[3] + 30, by: 4).map { builder.steadyGround(x: x, z: -$0) }
                })
            }
            XCTAssertEqual(seen.count, 1, landmark.id)
            print("DECISION-2328 \(landmark.id): the ground \(seen.first?.min() ?? 0) to \(seen.first?.max() ?? 0) m from every beginning")
        }
    }

    /// Of the three buildings not drawn again one is the roundhouse's.
    func testTheMuseumOnTheMap() throws { try Checks.checkMap(Self.museum) }
    func testMizukiOnTheMap() throws { try Checks.checkMap(Self.mizuki) }
    func testTsunoShrineOnTheMap() throws { try Checks.checkMap(Self.tsuno) }

    /// The ground as the map lays it: none over a floor or a court, no hole
    /// beside them, nothing cut away with nothing over it.
    func testTheLaidGround() async throws {
        let kansai = try await Self.kansai.value.world, kyushu = try await Self.kyushu.value.world
        for site in Self.sites {
            for (name, world) in [("before", nil), ("bought", site.landmark.map == "fukuoka" ? kyushu : kansai)] {
                try checkLaid(site, name, world)
            }
        }
    }

    private func checkLaid(_ site: Checks.Site, _ name: String, _ world: GameWorld?) throws {
        let landmark = site.landmark
        var (builder, frame) = try Self.scene(landmark, world)
        XCTAssertEqual(builder.state.terraces.stands[landmark.id], landmark.terraces.isEmpty ? nil : true)
        let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
        XCTAssertEqual(foot, site.foot, accuracy: 0.01, "\(landmark.id) \(name)")
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id) \(name)")
        builder.nearMeshes = [:]
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners))
        // Mizuki's banks rise from paths at their feet, 23 m to 30 m over the
        // sea, which the map's 64 m corners cannot follow everywhere.
        let banksFoot: Float = landmark.id == Self.mizuki.landmark.id ? 30 : 0
        for full in [true, false] {
            let body = Solid(landmark.model(full: full))
            let panes = landmark.model(full: full).vertices.filter { $0.layer == LandmarkMesh.curtain }
                .map { $0.z + foot - builder.steadyGround(x: $0.x, z: -$0.y) }.min()
            if let panes {
                print("DECISION-2328 \(landmark.id) \(name): its lowest pane \(panes) m over the ground")
                XCTAssertGreaterThan(panes, 0, "\(landmark.id) \(name): a window in the ground")
            }
            // The highest of it over a point; and whether it is level there, no
            // batter or the toe of a bank, which go down into the ground.
            func top(_ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).max() }
            func level(_ x: Float, _ y: Float, _ height: Float) -> Bool {
                [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)].allSatisfy { (east: Float, north: Float) in
                    top(x + east, y + north).map { abs($0 - height) < 0.12 } ?? false
                }
            }
            var spots = 0, over = -Float.infinity, bare = 0, holes: [(Float, Float)] = [], worst: (Float, Float) = (0, 0), toes = 0, buried = Float.zero
            for x in stride(from: site.box[0] - 1.77, to: site.box[1] + 2, by: 1.5) {
                for y in stride(from: site.box[2] - 1.77, to: site.box[3] + 2, by: 1.5) {
                    let ground = laid.heights(x, -y).max().map { $0 - foot }, terrace = landmark.terraces.first { $0.holds(x: x, y: y) }
                    if let highest = top(x, y) {
                        spots += 1
                        if let ground {
                            let rise = ground - highest
                            if rise > -0.02, !level(x, y, highest) || foot + highest < banksFoot { toes += 1; buried = max(buried, rise) } else if rise > over { (over, worst) = (rise, (x, y)) }
                        }
                        // A millimetre for rounding: a court and the model's paving are one plane.
                        if let terrace, terrace.surface == nil, highest < terrace.floor(x: x, y: y) - 0.001 { bare += 1 }
                    } else if terrace?.surface != nil {
                        continue
                    } else if terrace != nil {
                        bare += 1
                    } else if ground == nil {
                        holes.append((x, y))
                    }
                }
            }
            print("DECISION-2328 \(landmark.id) \(name) \(full ? "near" : "far"): \(spots) spots, the laid ground \(over) m over their floors at \(worst), over \(toes) spots of their banks' toes, \(buried) m at most; \(bare) bare, \(holes.count) holes \(holes.prefix(6))")
            XCTAssertGreaterThan(spots, 3_000, name)
            XCTAssertLessThan(over, 0, "\(landmark.id) \(name): the laid ground at \(worst)")
            XCTAssertLessThan(buried, 2.2, "\(landmark.id) \(name): a bank's toe")
            XCTAssertLessThan(toes, spots * 7 / 100, "\(landmark.id) \(name): the banks' toes")
            XCTAssertEqual(bare, 0, "\(landmark.id) \(name): cut with nothing over it")
            XCTAssertEqual(holes.count, 0, "\(landmark.id) \(name): no ground")
        }
    }

    /// The two tracks the museum's exhibits come in by (OpenStreetMap's ways
    /// 290403093 and 555314118) run under its gallery: 2.05 m either side of
    /// each there is nothing of it from half a metre over the drawn ground to
    /// 7.5 m, under its floor above.
    func testTheMuseumOverItsTracks() async throws {
        let landmark = Self.museum.landmark
        let tracks: [[SIMD2<Float>]] = [
            [[-52.10, -94.48], [-0.47, -77.90], [1.46, -77.24], [13.36, -73.22], [15.57, -72.56], [17.64, -72.10]],
            [[18.97, -76.42], [16.86, -76.92], [14.79, -77.58], [2.85, -81.52], [0.92, -82.15], [-50.86, -98.76]],
        ]
        for (name, world) in [("before", nil), ("bought", try await Self.kansai.value.world)] {
            let (builder, _) = try Self.scene(landmark, world)
            let foot = builder.steadyGround(x: 0, z: 0) - landmark.sink
            for full in [true, false] {
                let body = Solid(landmark.model(full: full))
                for (index, track) in tracks.enumerated() {
                    var spots = 0, under = 0, least = Float.infinity
                    for (a, b) in zip(track, track.dropFirst()) {
                        let span = b - a, length = (span * span).sum().squareRoot(), side = SIMD2(-span.y, span.x) / length
                        for step in 0...Int(length * 4) {
                            for off in stride(from: Float(-2.05), through: 2.05, by: 0.41) {
                                let p = a + span * (Float(step) / Float(Int(length * 4))) + side * off
                                let ground = builder.steadyGround(x: p.x, z: -p.y) - foot
                                spots += 1
                                let over = body.crossings(p.x, p.y).map(\.height).filter { $0 > ground }.min()
                                if let over { under += 1; least = min(least, over - ground) }
                                XCTAssertFalse(body.holds(p.x, p.y, ground + 0.1), "\(name) \(full): in its walls at \(p)")
                            }
                        }
                    }
                    print("DECISION-2328 the museum's track \(index) \(name) \(full ? "near" : "far"): \(under) of \(spots) spots under it, at least \(least) m clear")
                    XCTAssertGreaterThan(under, spots / 2, "\(name): it runs under the hall")
                    XCTAssertGreaterThanOrEqual(least, 7.5, "\(name) \(full)")
                }
            }
        }
    }

    /// The roundhouse in the museum's bend stands beside it, no part of either
    /// over the other, and none of the museum within 0.4 m of the rectangle
    /// the roundhouse keeps clear.
    func testTheRoundhouseInItsBend() async throws {
        let museum = Self.museum.landmark, roundhouse = Map3DUmekojiRoundhouse.registration
        for world in [nil, try await Self.kansai.value.world] {
            var (builder, frame) = try Self.scene(museum, world)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).isSuperset(of: [museum.id, roundhouse.id]))
            let at = frame.worldPosition(latitude: roundhouse.latitude, longitude: roundhouse.longitude), place = builder.point(x: at.x, y: at.y, height: 0)
            // Both where they were surveyed: the museum moved to its middle and
            // back by as much, to a centimetre.
            let studio = frame.worldPosition(latitude: Self.museum.origin.latitude, longitude: Self.museum.origin.longitude), from = builder.point(x: studio.x, y: studio.y, height: 0)
            XCTAssertEqual(from.x, -Self.museum.shift.east, accuracy: 0.01)
            XCTAssertEqual(-from.z, -Self.museum.shift.north, accuracy: 0.01)
            XCTAssertEqual(place.x - from.x, 60.89, accuracy: 0.02, "the roundhouse's place from the studio's")
            XCTAssertEqual(from.z - place.z, 24.01, accuracy: 0.02)
            let kept = try XCTUnwrap(roundhouse.body).map { Map3DPoint(place.x + $0.x, 0, place.z - $0.y) }
            for full in [true, false] {
                let mine = museum.model(full: full), its = roundhouse.model(full: full), body = Solid(mine), shed = Solid(its)
                XCTAssertFalse(its.vertices.contains { !body.crossings(place.x + $0.x, $0.y - place.z).isEmpty }, "\(full): the roundhouse in the museum")
                XCTAssertFalse(mine.vertices.contains { !shed.crossings($0.x - place.x, $0.y + place.z).isEmpty }, "\(full): the museum in the roundhouse")
                let points = mine.vertices.map { Map3DPoint($0.x, 0, -$0.y) }
                XCTAssertFalse(points.contains { Map3DScene.Builder.comes($0, within: 0.4, of: kept) }, "\(full): the museum on the roundhouse's ground")
            }
        }
    }

    /// With the lines beside them laid each still stands, on the same foot, no
    /// train through it: the Kagoshima Main Line runs through the cut between
    /// Mizuki's two banks.
    func testBesideTheirLines() async throws {
        for site in Self.sites {
            let landmark = site.landmark, session = try await (landmark.map == "fukuoka" ? Self.kyushu : Self.kansai).value
            let (before, _) = try Self.scene(landmark)
            var (after, frame) = try Self.scene(landmark, session.world)
            var moved = Float.zero, at: (Float, Float) = (0, 0)
            for x in stride(from: site.box[0] - 30, through: site.box[1] + 30, by: 4) {
                for y in stride(from: site.box[2] - 30, through: site.box[3] + 30, by: 4) {
                    let by = abs(after.steadyGround(x: x, z: -y) - before.steadyGround(x: x, z: -y))
                    if by > moved { (moved, at) = (by, (x, y)) }
                }
            }
            let snapshot = session.world.railwaySnapshot(), body = Solid(landmark.model(full: true))
            let points = Set(landmark.model(full: true).vertices.map { SIMD2($0.x.rounded(), $0.y.rounded()) })
            let lines = snapshot.edges.map { $0.geometry.points(from: 0, to: $0.edge.length).map { after.point($0) } }
            let near = lines.flatMap { line in zip(line, line.dropFirst()).filter { min(hypot($0.x, $0.z), hypot($1.x, $1.z)) < 500 } }
            let nearest = near.flatMap { a, b in
                points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }
            }.min() ?? .infinity
            print("DECISION-2328 \(landmark.id) bought: the ground moved \(moved) m at \(at), the nearest track \(nearest) m")
            XCTAssertEqual(max(after.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink, site.foot, accuracy: 0.05, landmark.id)
            XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id): gone with the line bought")
            XCTAssertFalse(near.contains { a, _ in !body.crossings(a.x, -a.z).isEmpty }, "\(landmark.id): a track in it")
            if landmark.id == Self.mizuki.landmark.id {
                XCTAssertLessThan(nearest, 20, "the line runs through the cut")
                XCTAssertGreaterThan(nearest, 5)
            } else {
                XCTAssertGreaterThan(nearest, 20, landmark.id)
            }
        }
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        for site in Self.sites {
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var (crossed, frame) = try Self.scene(site.landmark)
                crossed.state.track.trackLines = [(stride(from: -300, through: 300, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(site.landmark.id), stands, "\(site.landmark.id) \(kind)")
            }
        }
    }

    /// No street for cars runs into anything that stands: every spot of a
    /// road that crosses either is free from half a metre over the ground to
    /// five metres, as the shrine's three parts keep the two streets between them.
    func testTheStreets() throws {
        for site in Self.sites {
            let landmark = site.landmark, checks = Sites.Site(landmark: landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0)
            let (builder, frame) = try Self.scene(landmark)
            let foot = site.foot, body = Solid(landmark.model(full: true))
            let map = Map3DBaseMap(tiles: try Sites.baseMap(checks), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
                .cuttingServiceRoads(at: builder.surveyedPaths(frame: frame))
            var through: [String: (steps: Int, blocked: Int)] = [:]
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01 else { continue }
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int(length.rounded(.up)))
                    for step in 0...steps {
                        let p = from + (to - from) * (Float(step) / Float(steps))
                        let across = stride(from: Float(-1), through: 1, by: 0.25).map { p + side * $0 }
                        guard across.contains(where: { !body.crossings($0.x, -$0.z).isEmpty }) else { continue }
                        let blocked = across.contains { q in
                            let ground = max(builder.steadyGround(x: q.x, z: q.z) - foot, 0)
                            return [0.5, 1.5, 2.5, 3.5, 4.5, 5].contains { body.holds(q.x, -q.z, ground + $0) }
                        }
                        let key = "\(road.kind) \(Int(p.x / 20) * 20) \(Int(-p.z / 20) * 20)"
                        through[key, default: (0, 0)].steps += 1
                        if blocked { through[key, default: (0, 0)].blocked += 1 }
                    }
                }
            }
            print("DECISION-2328 \(landmark.id) streets in it: \(through.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.steps), \($0.value.blocked) blocked" })")
            XCTAssertEqual(through.values.reduce(0) { $0 + $1.blocked }, 0, landmark.id)
        }
    }

    /// The service roads are cut at the sides of the shrine's approach, and
    /// at nothing else; a line across two boxes keeps what is between them.
    func testTheApproachIsNoServiceRoad() throws {
        typealias Point = Map3DBaseMap.Point
        let bounds = Map3DBaseMap.Bounds(minX: -100, minZ: -100, maxX: 100, maxZ: 100)
        func road(_ kind: Map3DBaseMap.RoadKind, _ points: [(Double, Double)]) -> Map3DBaseMap.Road {
            Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Point(x: $0.0, z: $0.1) }, bounds: bounds)
        }
        let boxes = [Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 10, maxZ: 10), Map3DBaseMap.Bounds(minX: 0, minZ: 20, maxX: 10, maxZ: 30)]
        let map = Map3DBaseMap(roads: [road(.service, [(5, -20), (5, 5), (5, 40)]), road(.minor, [(5, -20), (5, 40)]), road(.service, [(-5, 0), (-5, 40)]),
                                       road(.service, [(2, 2), (8, 8)])]).cuttingServiceRoads(at: boxes)
        let left = [[(5.0, -20.0), (5, 0)], [(5, 10), (5, 20)], [(5, 30), (5, 40)], [(5, -20), (5, 40)], [(-5, 0), (-5, 40)]].map { $0.map { Point(x: $0.0, z: $0.1) } }
        XCTAssertEqual(map.roads.map(\.points), left)
        XCTAssertEqual(map.groundRoads.map(\.points), left)

        let site = Self.tsuno, checks = Sites.Site(landmark: site.landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0)
        let (builder, frame) = try Self.scene(site.landmark)
        let whole = Map3DBaseMap(tiles: try Sites.baseMap(checks), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        func length(_ map: Map3DBaseMap) -> Double {
            (map.groundRoads.filter { $0.kind == .service }.map(\.points) + map.bridges.filter { $0.kind == .service }.map(\.points))
                .flatMap { zip($0, $0.dropFirst()) }.reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.z - $1.0.z) }
        }
        let cut = whole.cuttingServiceRoads(at: builder.surveyedPaths(frame: frame))
        print("DECISION-2328 the shrine's service roads: \(length(whole)) m, \(length(cut)) m left")
        XCTAssertEqual(length(whole) - length(cut), 142, accuracy: 6, "the approach's three parts")
        XCTAssertEqual(whole.groundRoads.filter { $0.kind != .service }.map(\.points), cut.groundRoads.filter { $0.kind != .service }.map(\.points))
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in either; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let landmark = site.landmark, checks = Sites.Site(landmark: landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0)
            let (builder, _) = try Self.scene(landmark)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(checks), cityTiles: [], heights: try Self.ground(landmark).heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(landmark.model(full: true)), standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2328 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
            XCTAssertTrue(standing.isEmpty, "\(landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(landmark.id): nothing round it")
        }
    }

    /// After dark: what is lit and what stays dark, near and far.
    func testTheirLights() {
        for site in Self.sites {
            let landmark = site.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), Set(landmark.floodlit.map { landmark.palette[$0] }), name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), Set(landmark.glass.map { landmark.palette[$0] }), name)
                XCTAssertTrue(colours(LandmarkMesh.plain).isSuperset(of: [Map3DPalette.slateRoofTile, Map3DPalette.ballast]), "\(name): its roofs and paths")
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2328 \(name): floodlit \(share) of it")
                XCTAssertGreaterThan(share, 0, name)
                XCTAssertLessThan(share, 0.2, name)
            }
        }
    }

    // MARK: -

    /// A game on Kansai's map with the JR Kyoto Line past the museum bought.
    private static let kansai = Task { @MainActor () throws -> GameSession in
        try buy("jrwest:A", in: KansaiRailwaysTests.kansai(balance: Money(10_000_000_000_000)))
    }

    /// One on Kyushu's with the Kagoshima Main Line through Mizuki's cut, as
    /// the Relay Kamome runs on it.
    private static let kyushu = Task { @MainActor () throws -> GameSession in
        try buy("jrkyushu:RK", in: FukuokaRailwaysTests.fukuoka(balance: Money(10_000_000_000_000)))
    }

    private static func buy(_ id: String, in session: GameSession) throws -> GameSession {
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        return session
    }

    private static func ground(_ landmark: Map3DLandmarkRegistration) throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[landmark.map]).get()
    }

    /// The scene round one, its middle at the scene's, the ground as the map
    /// draws it and its cuts planned.
    private static func scene(_ landmark: Map3DLandmarkRegistration, _ played: GameWorld? = nil,
                              start: Int = 0) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let ground = try ground(landmark)
        var world = played ?? GameWorld.newOverseasGame(ground, start: start)
        if played == nil { try world.mapGround() }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return (builder, frame)
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
