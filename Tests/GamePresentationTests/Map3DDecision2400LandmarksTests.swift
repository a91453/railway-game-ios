import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2400: Kongobuji on Koyasan and Ishiyamadera in Otsu, the two
/// temples on their hillsides, from the studio's models: where they were
/// surveyed, on ground fitted to a survey, at one height over the sea from
/// each of Kansai's beginnings; the ground over none of their courts and no
/// hole beside them; Ishiyamadera's main hall out over its valley on its
/// posts; of the real buildings only their own not drawn again, no street, no
/// tree and no lamp of the map's in them; no line on sale within 900 m; their
/// light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2400LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let kongobuji = Checks.Site(landmark: Map3DKongobuji.registration, origin: (34.213938048675935, 135.58367172616136), shift: (0, 0),
                                               faces: (5_998, 2_638), box: [-111.71, 111.71, -73.93, 73.93], foot: 815, covered: 0, bare: 0, own: 12, neighbours: 20)
    private static let ishiyamadera = Checks.Site(landmark: Map3DIshiyamadera.registration, origin: (34.960667726250, 135.905875392419), shift: (0, 0),
                                                  faces: (6_000, 2_616), box: [-45.03, 45.03, -47.06, 47.06], foot: 90.4, covered: 0, bare: 0, own: 6, neighbours: 5)
    private static let sites = [kongobuji, ishiyamadera]

    /// Every triangle kept, near and far in one box, where the studio's
    /// origin puts it.
    func testTheyStandAsSurveyed() throws { try Checks.checkModels(Self.sites) }

    /// Every corner listed is one of the ground's, at its height, and the
    /// ground is the same from each of the map's six beginnings.
    func testOneGroundWhereverTheGameBegan() throws {
        let ground = try Self.kansai()
        XCTAssertEqual(ground.layout.starts.count, 6)
        for (site, surveyed) in zip(Self.sites, [Map3DKongobuji.ground, Map3DIshiyamadera.ground]) {
            var seen = Set<[Float]>()
            for start in ground.layout.starts.indices {
                var world = GameWorld.newOverseasGame(ground, start: start)
                try world.mapGround()
                var (builder, frame) = try Self.scene(site.landmark, world)
                let corners = builder.surveyedCorners(of: surveyed, frame: frame)
                XCTAssertEqual(corners.count, surveyed.corners.count, site.landmark.id)
                for corner in corners {
                    XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001, "\(site.landmark.id) from \(start)")
                }
                seen.insert(stride(from: site.box[0] - 30, through: site.box[1] + 30, by: 4).flatMap { x in
                    stride(from: site.box[2] - 30, through: site.box[3] + 30, by: 4).map { builder.steadyGround(x: x, z: -$0) }
                })
            }
            XCTAssertEqual(seen.count, 1, site.landmark.id)
            print("DECISION-2400 \(site.landmark.id): the ground \(seen.first?.min() ?? 0) to \(seen.first?.max() ?? 0) m from every beginning")
        }
    }

    func testKongobujiOnTheMap() throws { try Checks.checkMap(Self.kongobuji) }
    func testIshiyamaderaOnTheMap() throws { try Checks.checkMap(Self.ishiyamadera) }

    /// The ground as the map lays it: none over a floor or a court, no hole
    /// beside them, nothing cut away with nothing over it.
    func testTheLaidGround() throws { for site in Self.sites { try checkLaid(site) } }

    private func checkLaid(_ site: Checks.Site) throws {
        let landmark = site.landmark
        var (builder, frame) = try Self.scene(landmark)
        XCTAssertEqual(builder.state.terraces.stands[landmark.id], true)
        let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
        XCTAssertEqual(foot, site.foot, accuracy: 0.01, "\(landmark.id)")
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id)")
        builder.nearMeshes = [:]
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners))
        for full in [true, false] {
            let body = Solid(landmark.model(full: full))
            // The highest of it over a point; and whether it is level there, no
            // batter or the toe of a bank, which go down into the ground.
            func top(_ x: Float, _ y: Float) -> Float? { body.crossings(x, y).map(\.height).max() }
            func level(_ x: Float, _ y: Float, _ height: Float) -> Bool {
                [(0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)].allSatisfy { (east: Float, north: Float) in
                    top(x + east, y + north).map { abs($0 - height) < 0.12 } ?? false
                }
            }
            var spots = 0, over = -Float.infinity, bare = 0, holes: [(Float, Float)] = [], worst: (Float, Float) = (0, 0), toes = 0
            for x in stride(from: site.box[0] - 1.77, to: site.box[1] + 2, by: 1.5) {
                for y in stride(from: site.box[2] - 1.77, to: site.box[3] + 2, by: 1.5) {
                    let ground = laid.heights(x, -y).max().map { $0 - foot }, terrace = landmark.terraces.first { $0.holds(x: x, y: y) }
                    if let highest = top(x, y) {
                        spots += 1
                        if let ground {
                            let rise = ground - highest
                            if rise > -0.02, !level(x, y, highest) { toes += 1 } else if rise > over { (over, worst) = (rise, (x, y)) }
                        }
                        if let terrace, terrace.surface == nil, highest < terrace.floor(x: x, y: y) { bare += 1 }
                    } else if terrace?.surface != nil {
                        continue
                    } else if terrace != nil {
                        bare += 1
                    } else if ground == nil {
                        holes.append((x, y))
                    }
                }
            }
            print("DECISION-2400 \(landmark.id) \(full ? "near" : "far"): \(spots) spots, the laid ground \(over) m over their floors at \(worst), over \(toes) spots of their banks' toes; \(bare) bare, \(holes.count) holes \(holes.prefix(6))")
            XCTAssertGreaterThan(spots, 2_000, landmark.id)
            XCTAssertLessThan(over, 0, "\(landmark.id): the laid ground at \(worst)")
            XCTAssertEqual(bare, 0, "\(landmark.id): cut with nothing over it")
            XCTAssertEqual(holes.count, 0, "\(landmark.id): no ground")
        }
    }

    /// Ishiyamadera's main hall stands out over its valley (懸造): the posts
    /// under its floor's front come down into the ground, every one of them,
    /// and the tallest shows metres of itself.
    func testTheMainHallStandsOnItsPosts() throws {
        let landmark = Self.ishiyamadera.landmark, (builder, _) = try Self.scene(landmark)
        let foot = landmark.baseHeight - landmark.sink, head: Float = 18.63, toe: Float = 12
        for full in [true, false] {
            // Each corner of a post's head: how far down to the ground there,
            // the map's or, where it is cut away, the model's own.
            let shown = landmark.model(full: full).vertices.filter { $0.color == Map3DPalette.trunk && abs($0.z - head) < 0.02 }.map { corner in
                var ground = builder.steadyGround(x: corner.x, z: -corner.y) - foot
                if let cut = landmark.terraces.first(where: { $0.holds(x: corner.x, y: corner.y) }) { ground = min(ground, cut.floor(x: corner.x, y: corner.y)) }
                return head - ground
            }
            print("DECISION-2400 posts \(full ? "near" : "far"): \(shown.count) corners of their heads, \(shown.min() ?? 0) to \(shown.max() ?? 0) m over the ground")
            XCTAssertGreaterThanOrEqual(shown.count, full ? 80 : 40)
            XCTAssertLessThan(try XCTUnwrap(shown.max()), head - toe, "a post that ends in the air")
            XCTAssertGreaterThan(try XCTUnwrap(shown.max()), 3, "its posts are buried")
        }
    }

    /// No street for cars runs into anything that stands: every spot of a
    /// road that crosses either is free from half a metre over the ground to
    /// five metres, so the castle's north gate keeps its five metres.
    func testTheStreets() throws {
        for site in Self.sites {
            let landmark = site.landmark, checks = Sites.Site(landmark: landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0)
            let (builder, frame) = try Self.scene(landmark)
            let foot = landmark.baseHeight - landmark.sink, body = Solid(landmark.model(full: true))
            let map = Map3DBaseMap(tiles: try Sites.baseMap(checks), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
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
            print("DECISION-2400 \(landmark.id) streets in it: \(through.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.steps), \($0.value.blocked) blocked" })")
            XCTAssertEqual(through.values.reduce(0) { $0 + $1.blocked }, 0, landmark.id)
        }
    }

    /// None of the lines on sale comes within 900 m of either, so that no
    /// purchase touches the ground they stand on.
    func testNoLineOnSaleComesNearThem() throws {
        let railways = try KansaiRailwaysTests.railways()
        for site in Self.sites {
            let (_, frame) = try Self.scene(site.landmark)
            let at = frame.worldPosition(latitude: site.landmark.latitude, longitude: site.landmark.longitude)
            let nearest = railways.lines.flatMap(\.points).map { point in
                let to = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                return hypot(Double(to.x - at.x), Double(to.y - at.y)) / Double(WorldCoordinate.unitsPerMetre)
            }.min() ?? 0
            print("DECISION-2400 \(site.landmark.id): the nearest line \(nearest) m away")
            XCTAssertGreaterThan(nearest, 900, site.landmark.id)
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

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in either; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let landmark = site.landmark, checks = Sites.Site(landmark: landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0)
            let (builder, _) = try Self.scene(landmark)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(checks), cityTiles: [], heights: try Self.kansai().heights,
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(landmark.model(full: true)), standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2400 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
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
                XCTAssertEqual(colours(LandmarkMesh.curtain), [], name)
                XCTAssertTrue(colours(LandmarkMesh.plain).contains(Map3DPalette.slateRoofTile), "\(name): its roofs")
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2400 \(name): floodlit \(share) of it")
                XCTAssertGreaterThan(share, 0, name)
                XCTAssertLessThan(share, 0.2, name)
            }
        }
    }

    // MARK: -

    private static func kansai() throws -> OverseasGround { try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get() }

    /// The scene round one, its middle at the scene's, the ground as the map
    /// draws it and its cuts planned.
    private static func scene(_ landmark: Map3DLandmarkRegistration, _ played: GameWorld? = nil) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let ground = try kansai()
        var world = played ?? GameWorld.newOverseasGame(ground)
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
