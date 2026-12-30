import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2420: Shofukuji in Fukuoka, Flagstaff House in Hong Kong Park and
/// the Tianhou Temple of Lukang, from the studio's models: where they were
/// surveyed, on one ground wherever the game began and after the real lines
/// by them are laid; the map's ground over none of their floors and under
/// none of their footings; the pond under the temple's stone bridge and the
/// paving of the other's courts; of the real buildings only their own not
/// drawn again; no street, tree or lamp in them; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2420LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    /// The studio's origins: a surveyed point on each, and the middle of each
    /// model's box east and north of it.
    private static let zen = Sites.Site(landmark: Map3DHakataShofukuji.registration, origin: (33.5956, 130.4139), middle: [7.11, 147.88],
                                        triangles: (5_494, 2_414), floor: 0)
    private static let house = Sites.Site(landmark: Map3DHKFlagstaffHouse.registration, origin: (22.2784, 114.1626), middle: [-9.96, -7.20],
                                          triangles: (3_932, 1_712), floor: 0)
    private static let tianhou = Sites.Site(landmark: Map3DLukangTianhouTemple.registration, origin: (24.0595, 120.4316), middle: [-21.38, -18.35],
                                            triangles: (5_494, 2_414), floor: 0)
    private static let sites = [zen, house, tianhou]
    /// Their feet over the sea, wherever the game began.
    private static let feet: [String: Float] = [zen.landmark.id: 1.95, house.landmark.id: 21.8, tianhou.landmark.id: 2.45]

    /// Every triangle kept, near and far in one box, where the studio's
    /// origin puts it (the maps' metres are up to a hundredth longer than the
    /// survey's).
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            let (builder, frame) = try Sites.scene(site)
            let at = frame.worldPosition(latitude: site.origin.latitude, longitude: site.origin.longitude)
            let origin = builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(origin.x, -site.middle.x, accuracy: 0.06 + abs(site.middle.x) * 0.01, "\(id): east")
            XCTAssertEqual(-origin.z, -site.middle.y, accuracy: 0.06 + abs(site.middle.y) * 0.01, "\(id): north")
            for (full, triangles) in [(true, site.triangles.near), (false, site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, triangles, id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    XCTAssertEqual(try XCTUnwrap(values.min()), -size / 2, accuracy: 0.02, "\(id) \(full)")
                    XCTAssertEqual(try XCTUnwrap(values.max()), size / 2, accuracy: 0.02, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// From each of Fukuoka's beginnings, Hong Kong's one, and from 64
    /// round Lukang's (its map's 64 m squares every 8 m): the surveyed ground
    /// held, the foot at one height, every footing in the ground and the
    /// ground over no floor.
    func testOneGroundWhereverTheGameBegan() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id, surveyed = Map3DSurveyedGrounds.grounds.first { $0.id == id }
            XCTAssertEqual(surveyed == nil, id == Self.tianhou.landmark.id, id)
            let beginnings = try Self.beginnings(site)
            for (built, frame) in beginnings {
                guard let surveyed else { break }
                var builder = built
                let corners = builder.surveyedCorners(of: surveyed, frame: frame)
                if surveyed.level == nil { XCTAssertEqual(corners.count, surveyed.corners.count, "\(id): every corner listed is one of the grid's") }
                XCTAssertGreaterThan(corners.count, 3, id)
                for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001, id) }
            }
            XCTAssertEqual(beginnings.count, [Self.zen.landmark.id: 8, Self.house.landmark.id: 1, Self.tianhou.landmark.id: 64][id], id)
            try check(site, beginnings.map(\.builder), "\(beginnings.count) beginnings")
        }
    }

    /// With the real lines round the Flagstaff House laid, the Island, the
    /// Tsuen Wan and the South Island lines in their tunnels, its ground and
    /// foot are where they were, and it stands.
    func testBesideTheLinesLaid() async throws {
        let landmark = Self.house.landmark, ground = try Self.map(landmark)
        var world = GameWorld.newOverseasGame(ground)
        world.setUnlimitedFunds(true)
        try world.mapGround()
        let session = GameSession(world: world, language: .traditionalChinese)
        session.news.isDemo = true
        session.railways = try HongKongRailwaysTests.railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        let started = try XCTUnwrap(RealWorldFrame(world: session.world)), reach = 1_800 * Double(WorldCoordinate.unitsPerMetre)
        let middle = started.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let view = WorldRegion(minX: middle.x - reach, minY: middle.y - reach, maxX: middle.x + reach, maxY: middle.y + reach)
        let outcome = await session.layDemoRealLines(in: view, routes: .max, anyWidth: true, only: nil)
        XCTAssertGreaterThanOrEqual(outcome?.lines ?? 0, 3, session.message?.text ?? "")
        var (builder, frame) = try Self.builder(landmark, session.world, ground)
        builder.populateTrackLinesForClearance(session.world.railwaySnapshot())
        let nearest = builder.state.track.trackLines.flatMap { zip($0.points, $0.points.dropFirst()) }
            .map { Map3DScene.Builder.distance(.zero, Map3DPoint($0.x, 0, $0.z), Map3DPoint($1.x, 0, $1.z)) }.min() ?? .infinity
        print("DECISION-2420 \(landmark.id): \(outcome?.lines ?? 0) lines laid, the nearest track \(nearest) m from its middle")
        XCTAssertLessThan(nearest, 250, "no line laid by it")
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), "gone with the lines laid")
        try check(Self.house, [builder], "lines laid")
    }

    private func check(_ site: Sites.Site, _ builders: [Map3DScene.Builder], _ what: String) throws {
        let landmark = site.landmark, id = landmark.id, spots = Self.spots(landmark), foot = try XCTUnwrap(Self.feet[id])
        // Shallower than the Flagstaff House's main base, its wing's
        // footings are the studio's 3 m deep.
        let deep = max(0.1, landmark.sink - 2.8)
        var low = Float.infinity, over = -Float.infinity
        for builder in builders {
            XCTAssertEqual(max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink, foot, accuracy: 0.001, id)
            for spot in spots {
                let ground = builder.steadyGround(x: spot.x, z: -spot.y) - foot
                if spot.bottom < deep { low = min(low, ground - spot.bottom) }
                if let floor = spot.floor { over = max(over, ground - floor) }
            }
        }
        print("DECISION-2420 \(id), \(what): \(spots.count) spots; footings \(low) m or more in the ground, the ground \(over) m over a floor")
        XCTAssertGreaterThan(spots.filter { $0.bottom < deep }.count, 200, id)
        XCTAssertGreaterThan(low, 0.3, "\(id): a footing in the air")
        XCTAssertLessThan(over, -0.05, "\(id): the ground over a floor")
    }

    /// The temple's stone bridge stands over its pond, the arch open from
    /// the water up, near and far; the pond is inside the temple's grounds
    /// and under nothing else of it.
    func testThePondIsUnderTheBridge() throws {
        let landmark = Self.zen.landmark, foot = try XCTUnwrap(Self.feet[landmark.id]), scene = try Self.drawn(Self.zen)
        let water = Tops(scene.chunks.flatMap { chunk in Self.corners(of: chunk.mesh, coloured: Map3DPalette.water) + Self.corners(of: chunk.close, coloured: Map3DPalette.water) })
        for full in [true, false] {
            let body = Solid(landmark.model(full: full))
            var wet = 0, bridge = 0, room = Float.infinity
            for x in stride(from: Float(-39), through: -11, by: 0.5) {
                for y in stride(from: Float(-55), through: -32, by: 0.5) {
                    guard let surface = water.heights(x, -y).max() else { continue }
                    wet += 1
                    XCTAssertEqual(surface - foot, 2.65, accuracy: 0.03, "\(x) \(y)")
                    guard let bottom = body.crossings(x, y).map(\.height).min(), bottom > 0.1 else { continue }
                    bridge += 1
                    room = min(room, bottom - (surface - foot))
                }
            }
            print("DECISION-2420 the pond \(full ? "near" : "far"): \(wet) spots, \(bridge) of them under the bridge, \(room) m or more under it")
            XCTAssertGreaterThan(wet, 1_000)
            XCTAssertGreaterThan(bridge, 40)
            XCTAssertGreaterThan(room, 0.3)
        }
    }

    /// The two courts of Lukang's temple are paved a finger under the halls'
    /// plinths.
    func testTheCourtsArePaved() throws {
        let landmark = Self.tianhou.landmark, foot = try XCTUnwrap(Self.feet[landmark.id]), scene = try Self.drawn(Self.tianhou)
        let laid = Tops(scene.chunks.flatMap { Self.corners(of: $0.mesh) + Self.corners(of: $0.close) })
        XCTAssertEqual(landmark.terraces.count, 2)
        for court in landmark.terraces {
            let middle = court.ring.reduce(SIMD2<Float>.zero) { $0 + [$1.x, $1.y] } / Float(court.ring.count)
            for corner in court.ring {
                let spot = middle + (SIMD2(corner.x, corner.y) - middle) * 0.8
                XCTAssertTrue(laid.heights(spot.x, -spot.y).contains { abs($0 - foot - 0.63) < 0.02 }, "\(spot): \(laid.heights(spot.x, -spot.y).map { $0 - foot })")
            }
        }
    }

    /// In the scene as the game builds it nothing of the map's, its park's
    /// grass among it, is drawn over a step, a court or a floor; and there is
    /// ground all round.
    func testNothingIsDrawnOverTheirFloors() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id, foot = try XCTUnwrap(Self.feet[id]), scene = try Self.drawn(site)
            let laid = Tops(scene.chunks.flatMap { Self.corners(of: $0.mesh) + Self.corners(of: $0.close) })
            var floors = 0, over: [String] = [], holes = 0
            // The model in the scene is the near one.
            let body = Solid(landmark.model(full: true))
            for spot in Self.spots(landmark, full: [true]) {
                guard let floor = spot.floor else { continue }
                floors += 1
                let heights = laid.heights(spot.x, -spot.y).map { $0 - foot }, own = body.crossings(spot.x, spot.y).map(\.height)
                if heights.isEmpty { holes += 1 }
                // What is not the model's own, over the floor and under a head.
                for height in heights where height > floor + 0.005 && height < floor + 1.5 && !own.contains(where: { abs($0 - height) < 0.01 }) {
                    over.append("\(spot.x) \(spot.y): \(height - floor)")
                }
            }
            print("DECISION-2420 \(id): \(floors) spots of its floors, \(over.count) covered \(over.prefix(5))")
            XCTAssertGreaterThan(floors, 100, id)
            XCTAssertEqual(over, [], id)
            XCTAssertEqual(holes, 0, id)
        }
    }

    /// Of the real buildings only their own, and what stands where the
    /// Flagstaff House's wing is, are not drawn again.
    func testTheirNeighboursAreDrawn() throws {
        // Metres east and north: the houses among Shofukuji's halls, those by
        // the Flagstaff House and the K.S. Lo Gallery beside its wing, and the
        // houses by Lukang's temple.
        let kept: [String: [SIMD2<Float>]] = [
            Self.zen.landmark.id: [[36.6, 7.7], [19.4, 20.5], [-52.8, -47.8], [-43, -41.1], [61.2, 26.2]],
            Self.house.landmark.id: [[25.3, 24.6], [20.2, 17.7], [17.8, -42.2]],
            Self.tianhou.landmark.id: [[-23.9, 35.8], [-30.3, 31.7], [-36.2, -1.1], [-9.3, 31.7]],
        ]
        let own: [String: Int] = [Self.zen.landmark.id: 6, Self.house.landmark.id: 5, Self.tianhou.landmark.id: 8]
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            var (builder, frame) = try Sites.scene(site)
            var bare = builder
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            builder.target = .near
            bare.target = .near
            let placed = Sites.triangles(builder), empty = Sites.triangles(bare), body = Solid(landmark.model(full: true))
            var gone: [SIMD2<Float>] = [], stays: [SIMD2<Float>] = [], within: [SIMD2<Float>] = []
            for building in Map3DFootprints(tiles: try Self.footprints(landmark), frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, -$0.z) }
                let middle = ring.reduce(.zero, +) / Float(ring.count)
                guard hypot(middle.x, middle.y) < 110 else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Sites.triangles(before) > empty else { continue }
                guard Sites.triangles(alone) > placed else { gone.append(middle); continue }
                stays.append(middle)
                if ring.contains(where: { !body.crossings($0.x, $0.y).isEmpty }) { within.append(middle) }
            }
            print("DECISION-2420 \(id): not drawn \(gone), \(stays.count) drawn")
            XCTAssertEqual(gone.count, own[id], "\(id): \(gone)")
            XCTAssertEqual(within, [], "\(id): a neighbour in it")
            for spot in try XCTUnwrap(kept[id]) { XCTAssertTrue(stays.contains { hypot($0.x - spot.x, $0.y - spot.y) < 3 }, "\(id): \(spot) not drawn; \(stays)") }
        }
    }

    /// No street for cars under or through any, across the whole of the
    /// width it is drawn.
    func testTheStreetsAreClear() throws {
        for site in Self.sites {
            let landmark = site.landmark, (builder, frame) = try Sites.scene(site), bodies = [true, false].map { Solid(landmark.model(full: $0)) }
            let map = Map3DBaseMap(tiles: try Sites.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0, touching = Set<String>()
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < 110 else { continue }
                    streets += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                    for step in 0...steps {
                        for across in -5...5 {
                            let p = from + (to - from) * (Float(step) / Float(steps)) + side * (Float(across) / 5)
                            if bodies.contains(where: { !$0.crossings(p.x, -p.z).isEmpty }) { touching.insert("\(road.kind) near \(Int(p.x)) \(Int(-p.z))") }
                        }
                    }
                }
            }
            print("DECISION-2420 \(landmark.id): \(streets) stretches of street near it, in it \(touching.sorted())")
            XCTAssertGreaterThan(streets, 3, landmark.id)
            XCTAssertEqual(touching, [], landmark.id)
        }
    }

    /// No tree or lamp of the map's stands in any; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let id = site.landmark.id, props = try Self.drawn(site).chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(site.landmark.model(full: true)), standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2420 \(id): \(props.count) props round it, \(standing.count) in it")
            XCTAssertTrue(standing.isEmpty, "\(id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(id): nothing round it")
        }
    }

    /// A line through one leaves it out, a tunnel under it does not; and the
    /// nearest real lines for sale keep a hundred metres off.
    func testTheTrackKeepsClear() throws {
        for site in Self.sites {
            let id = site.landmark.id, (builder, frame) = try Sites.scene(site)
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var crossed = builder
                crossed.state.track.trackLines = [(stride(from: -110, through: 110, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(id), stands, "\(id) \(kind)")
            }
            let railways = switch site.landmark.map {
            case "taiwan": try TRADemoTests.railways()
            case "hongkong": try HongKongRailwaysTests.railways()
            default: try FukuokaRailwaysTests.railways()
            }
            var nearest: [String: Float] = [:]
            for line in railways.lines {
                let laid = line.points.map { point in
                    let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                    return builder.point(x: at.x, y: at.y, height: 0)
                }
                for (a, b) in zip(laid, laid.dropFirst()) { nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, Map3DScene.Builder.distance(.zero, a, b)) }
            }
            print("DECISION-2420 \(id): the nearest real lines, metres from its middle: \(nearest.sorted { $0.value < $1.value }.prefix(3).map { "\($0.key) \($0.value)" })")
            XCTAssertGreaterThan(try XCTUnwrap(nearest.values.min()), 100, id)
        }
    }

    /// After dark: Shofukuji's plaster and slatted fronts, the Flagstaff
    /// House's white walls and its windows, the red columns and pale ridges
    /// of Lukang's temple; nothing else.
    func testTheirLights() {
        for site in Self.sites {
            let landmark = site.landmark
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                func colours(_ layer: Float) -> Set<UInt32> { Set(model.vertices.filter { $0.layer == layer }.map(\.color)) }
                func painted(_ slots: Set<Int>) -> Set<UInt32> { Set(slots.map { landmark.palette[$0] }) }
                XCTAssertEqual(colours(Map3DVertex.floodlit), painted(landmark.floodlit), name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), painted(landmark.glass), name)
                XCTAssertEqual(colours(Map3DVertex.glowing), [], name)
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2420 \(name): lit \(share) of it")
                XCTAssertGreaterThan(share, 0.02, name)
                XCTAssertLessThan(share, 0.3, name)
            }
        }
    }

    // MARK: -

    /// Spots of a model every 0.7 m: the lowest of it there, metres over its
    /// foot, and the first level step, court or floor over the ground, under
    /// a roof too.
    private static func spots(_ landmark: Map3DLandmarkRegistration, full: [Bool] = [true, false]) -> [(x: Float, y: Float, bottom: Float, floor: Float?)] {
        full.flatMap { full in
            let body = Solid(landmark.model(full: full)), half = landmark.size
            return stride(from: -half.x / 2 + 0.13, to: half.x / 2, by: 0.7).flatMap { x in
                stride(from: -half.y / 2 + 0.17, to: half.y / 2, by: 0.7).compactMap { y -> (x: Float, y: Float, bottom: Float, floor: Float?)? in
                    let crossings = body.crossings(x, y)
                    guard let bottom = crossings.map(\.height).min() else { return nil }
                    let first = crossings.filter { $0.up && $0.height > landmark.sink + 0.1 && $0.height < landmark.sink + 2.2 }.map(\.height).min()
                    let floor = first.flatMap { height in
                        [(Float(0.04), Float(0)), (0, 0.04)].allSatisfy { east, north in
                            body.crossings(x + east, y + north).contains { $0.up && abs($0.height - height) < 0.001 }
                        } ? height : nil
                    }
                    return (x, y, bottom, floor)
                }
            }
        }
    }

    private static func map(_ landmark: Map3DLandmarkRegistration) throws -> OverseasGround {
        try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[landmark.map]).get()
    }

    /// The scene round one from each of its map's beginnings.
    private static func beginnings(_ site: Sites.Site) throws -> [(builder: Map3DScene.Builder, frame: RealWorldFrame)] {
        let landmark = site.landmark
        if landmark.map == "taiwan" { return try (0..<64).map { try Sites.scene(site, east: Double($0 % 8) * 8, north: Double($0 / 8) * 8) } }
        let ground = try map(landmark)
        let starts = ground.layout.starts.indices
        return try (starts.isEmpty ? [GameWorld.newOverseasGame(ground)] : starts.map { GameWorld.newOverseasGame(ground, start: $0) }).map { begun in
            var world = begun
            try world.mapGround()
            return try builder(landmark, world, ground)
        }
    }

    private static func builder(_ landmark: Map3DLandmarkRegistration, _ world: GameWorld,
                                _ ground: OverseasGround) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 300 * Double(WorldCoordinate.unitsPerMetre), snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        return (builder, frame)
    }

    /// The scene round one as the game builds it, with its base map.
    private static func drawn(_ site: Sites.Site) throws -> Map3DScene {
        let (builder, _) = try Sites.scene(site), half = 130 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
        let heights = site.landmark.map == "taiwan" ? try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
            : try map(site.landmark).heights
        return Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                          baseMap: try Sites.baseMap(site), cityTiles: [], heights: heights,
                          landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
    }

    private static func footprints(_ landmark: Map3DLandmarkRegistration) throws -> FootprintTiles {
        guard landmark.map != "taiwan" else { return try LandmarkAlignmentDumpTests.tiles.get() }
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(try XCTUnwrap(OverseasMap.allCases.first { $0.packFolder == landmark.map }))).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        return try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
    }

    private static func corners(of mesh: Map3DMesh, coloured color: UInt32? = nil) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).compactMap { at in
            let face = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }
            guard color == nil || face[0].color == color else { return nil }
            return face.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
