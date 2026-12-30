import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2394: the Kyushu Railway History Museum at Mojiko, Kushida Shrine
/// in Hakata and Kitsuki Castle on Fukuoka's map; Ginkaku-ji, Heian Shrine and
/// Nanzen-ji's aqueduct on Kansai's, from the studio's models: where they were
/// surveyed, at one height over the sea from each of their maps' beginnings,
/// before the lines nearest them are bought and after; the ground over none of
/// their floors and courts and under none of their footings; the castle on its
/// hill; the way free under the aqueduct's arches, with no second canal there;
/// of the real buildings only their own not drawn again, no street, tree or
/// lamp of the map's in them; their light after dark.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2394LandmarksTests: XCTestCase {
    private typealias Checks = Map3DDecision2247LandmarksTests
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests
    private typealias Solid = Map3DLevel1Batch4LandmarksTests.Solid
    private typealias Tops = Map3DWenwuTempleTests.Tops

    private static let museum = Checks.Site(landmark: Map3DKyushuRailwayMuseum.registration, origin: (33.94378, 130.9634), shift: (-126.99, -37.33),
                                          faces: (5_498, 2_416), box: [-99.19, 99.19, -53.14, 53.14], foot: 4.0, covered: 0, bare: 0, own: 8, neighbours: 40)
    private static let kushida = Checks.Site(landmark: Map3DKushidaShrine.registration, origin: (33.593, 130.4105), shift: (18.38, 8.58),
                                          faces: (5_954, 2_618), box: [-62.55, 62.55, -60.67, 60.67], foot: 1.9, covered: 0, bare: 0, own: 22, neighbours: 60)
    private static let kitsuki = Checks.Site(landmark: Map3DKitsukiCastle.registration, origin: (33.41474225, 131.6276818), shift: (0, -1.67),
                                          faces: (4_448, 1_944), box: [-10.33, 10.33, -13.86, 13.86], foot: 19.7, covered: 0, bare: 0, own: 1, neighbours: 8)
    private static let ginkakuji = Checks.Site(landmark: Map3DGinkakuji.registration, origin: (35.02702, 135.79821), shift: (1.55, -13.11),
                                          faces: (6_494, 2_850), box: [-67.45, 67.45, -92.14, 92.14], foot: 84.9, covered: 0, bare: 0, own: 20, neighbours: 40)
    private static let heian = Checks.Site(landmark: Map3DHeianShrine.registration, origin: (35.0160, 135.7824), shift: (4.20, 9.80),
                                          faces: (5_998, 2_634), box: [-67.32, 67.32, -106.60, 106.60], foot: 48.2, covered: 0, bare: 0, own: 28, neighbours: 30)
    private static let aqueduct = Checks.Site(landmark: Map3DNanzenjiAqueduct.registration, origin: (35.0112, 135.7941), shift: (-2.08, -67.21),
                                          faces: (4_000, 1_644), box: [-46.64, 46.64, -3.54, 3.54], foot: 67.4, covered: 0, bare: 0, own: 0, neighbours: 4)
    private static let sites = [museum, kushida, kitsuki, ginkakuji, heian, aqueduct]

    /// Every triangle kept, near and far in one box, where the studio's
    /// origin puts it.
    func testTheyStandAsSurveyed() throws { try Checks.checkModels(Self.sites) }

    func testTheRailwayMuseumOnTheMap() throws { try Checks.checkMap(Self.museum) }
    func testKushidaShrineOnTheMap() throws { try Checks.checkMap(Self.kushida) }
    func testKitsukiCastleOnTheMap() throws { try Checks.checkMap(Self.kitsuki) }
    func testGinkakujiOnTheMap() throws { try Checks.checkMap(Self.ginkakuji) }
    func testHeianShrineOnTheMap() throws { try Checks.checkMap(Self.heian) }
    func testTheAqueductOnTheMap() throws { try Checks.checkMap(Self.aqueduct) }

    /// From each of their maps' beginnings the same ground, every listed
    /// corner one of its own, and their feet where they were surveyed.
    func testOneGroundWhereverTheGameBegan() throws {
        for site in Self.sites {
            let landmark = site.landmark, ground = try Self.ground(landmark)
            let surveyed = try XCTUnwrap(Map3DSurveyedGrounds.grounds.first { $0.id == landmark.id })
            XCTAssertEqual(ground.layout.starts.count, landmark.map == "fukuoka" ? 8 : 6)
            var seen = Set<[Float]>()
            for start in ground.layout.starts.indices {
                var (builder, frame) = try Self.scene(landmark, start: start)
                let corners = builder.surveyedCorners(of: surveyed, frame: frame)
                XCTAssertEqual(corners.count, surveyed.corners.count, landmark.id)
                for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001, landmark.id) }
                XCTAssertEqual(max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink, site.foot, accuracy: 0.05, landmark.id)
                seen.insert(Self.grounds(builder, round: site))
            }
            XCTAssertEqual(seen.count, 1, landmark.id)
            print("DECISION-2394 \(landmark.id): the ground \(seen.first?.min() ?? 0) to \(seen.first?.max() ?? 0) m from every beginning")
        }
    }

    /// The ground as the map lays it: every footing in it, none of it over a
    /// floor, a court or a step, near or far, no hole beside them.
    func testTheLaidGround() async throws {
        for site in Self.sites {
            try checkLaid(site, "before")
            try checkLaid(site, "bought", try await Self.bought(site.landmark))
        }
    }

    private func checkLaid(_ site: Checks.Site, _ when: String, _ world: GameWorld? = nil) throws {
        let landmark = site.landmark, box = site.box, pitch: Float = box[1] < 20 ? 0.37 : box[3] < 20 ? 0.57 : 1.5
        var (builder, frame) = try Self.scene(landmark, world)
        XCTAssertEqual(builder.state.terraces.stands[landmark.id], landmark.terraces.isEmpty ? nil : true, landmark.id)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))
        builder.nearMeshes = [:]
        builder.target = .near
        builder.addGround(water: false)
        let laid = Tops(builder.nearMeshes.values.flatMap(Self.corners))
        for full in [true, false] {
            let body = Solid(landmark.model(full: full)), name = "\(landmark.id) \(when) \(full ? "near" : "far")"
            var spots = 0, holes = 0, over = -Float.infinity, worst: (Float, Float) = (0, 0), feet = 0, low = Float.infinity, bare: (Float, Float) = (0, 0)
            for x in stride(from: box[0] - 1.77, to: box[1] + 2, by: pitch) {
                for y in stride(from: box[2] - 1.77, to: box[3] + 2, by: pitch) {
                    // Over the aqueduct's canal the ground is its terraces'.
                    guard let ground = laid.heights(x, -y).max().map({ $0 - site.foot })
                        ?? landmark.terraces.first(where: { $0.holds(x: x, y: y) })?.floor(x: x, y: y) else { holes += 1; continue }
                    let crossings = body.crossings(x, y).map(\.height)
                    guard let top = crossings.max(), let bottom = crossings.min() else { continue }
                    spots += 1
                    // Not the aqueduct's arches, which stand clear.
                    if bottom < landmark.sink + 0.5, ground - top > over { (over, worst) = (ground - top, (x, y)) }
                    if bottom < 1 {
                        feet += 1
                        if ground - bottom < low { (low, bare) = (ground - bottom, (x, y)) }
                    }
                }
            }
            print("DECISION-2394 \(name): \(spots) spots, the laid ground \(over) m over their floors at \(worst); \(feet) footings \(low) m or more in it (at \(bare)); \(holes) holes")
            XCTAssertGreaterThan(spots, 1_000, name)
            XCTAssertGreaterThan(feet, 100, name)
            XCTAssertLessThan(over, -0.02, "\(name): the laid ground at \(worst)")
            XCTAssertGreaterThan(low, 0.2, "\(name): a footing in the air at \(bare)")
            XCTAssertEqual(holes, 0, "\(name): no ground")
        }
    }

    /// Kitsuki Castle is on its hill, 25 m over the sea and the river's mouth
    /// beside it, where the map had it at 8 m.
    func testTheCastleIsOnItsHill() throws {
        let (builder, _) = try Self.scene(Self.kitsuki.landmark)
        for x in stride(from: Float(-10), through: 10, by: 2) {
            for y in stride(from: Float(-13), through: 13, by: 2) where !(x > 6 && y > 7) {
                XCTAssertEqual(builder.steadyGround(x: x, z: -y), 25.2, accuracy: 0.5, "\(x) \(y)")
            }
        }
        XCTAssertLessThan(builder.steadyGround(x: 0, z: 80), 1)
        XCTAssertLessThan(builder.steadyGround(x: 98, z: 16), 7)
    }

    /// Under the aqueduct's western and middle arches one walks through: from
    /// the ground to 4 m over it nothing between the piers; its two paved
    /// paths over the ground. At its eastern end the hill comes up to it, under
    /// its channel.
    func testTheWayUnderTheArches() throws {
        let landmark = Self.aqueduct.landmark, (builder, _) = try Self.scene(landmark)
        for full in [true, false] {
            let body = Solid(landmark.model(full: full))
            var free = 0, width = 0
            for x in stride(from: Float(-46), through: 46, by: 0.2) {
                let y = x * 0.03247, ground = builder.steadyGround(x: x, z: -y) - Self.aqueduct.foot
                XCTAssertLessThan(ground, 9, "the hill over the channel at \(x)")
                if body.crossings(x, y).allSatisfy({ $0.height < ground + 0.5 || $0.height > ground + 4 }), !body.holds(x, y, ground + 1.5) { width += 1 } else {
                    if width >= 12 { free += 1 }
                    width = 0
                }
            }
            print("DECISION-2394 the aqueduct \(full ? "near" : "far"): \(free) arches to walk through")
            XCTAssertGreaterThanOrEqual(free, 9)
        }
    }

    /// The real map's canal, which the aqueduct carries, is not drawn on the
    /// ground under its arches as well; the brook that runs under them is.
    func testNoSecondCanalUnderTheAqueduct() throws {
        let site = Self.aqueduct, scene = try Self.drawn(site)
        var wet = 0, brook = 0
        for chunk in scene.chunks {
            for face in Self.corners(of: chunk.mesh, coloured: Map3DPalette.water) {
                let middle = (face[0] + face[1] + face[2]) * (1 / 3)
                guard middle.y < site.foot + 8.5 else { continue }
                for x in stride(from: Float(-46), through: 46, by: 0.5) {
                    for side in [Float(-3), 0, 3] where Self.covers(face, x, -(x * 0.03247 + side)) {
                        if (15.4...18.8).contains(x) { brook += 1 } else { wet += 1 }
                    }
                }
            }
        }
        print("DECISION-2394 water on the ground under the aqueduct: \(wet) spots, \(brook) of the brook")
        XCTAssertEqual(wet, 0)
        XCTAssertGreaterThan(brook, 0)
    }

    /// With the line nearest them bought (the Nanakuma Line's tunnel by
    /// Kushida Shrine, the Keihan Main Line across the Kamo from Heian Shrine)
    /// each still stands on the same ground.
    func testBesideTheLinesOfTheirMaps() async throws {
        for site in Self.sites {
            let landmark = site.landmark, world = try await Self.bought(landmark)
            let (before, _) = try Self.scene(landmark)
            var (after, frame) = try Self.scene(landmark, world)
            // The tunnel moves the street and the empty corner of Kushida
            // Shrine's box; `testTheLaidGround` measures under its floors.
            let (moved, beside) = (Self.moved(after, before, round: site, by: 0), Self.moved(after, before, round: site, by: 30))
            XCTAssertLessThan(beside, 1, "\(landmark.id): the ground beside it moved")
            // The scene has no track to keep clear of until it is told.
            after.populateTrackLinesForClearance(world.railwaySnapshot())
            XCTAssertTrue(after.addHongKongLandmarks(frame: frame).contains(landmark.id), "\(landmark.id): gone with the line bought")
            let near = world.railwaySnapshot().edges.flatMap { $0.geometry.points(from: 0, to: $0.edge.length).map { after.point($0) } }.map { hypot($0.x, $0.z) }.min()
            print("DECISION-2394 \(landmark.id) bought: the ground moved \(moved) m, \(beside) m within 30 m of it, the nearest track \(near ?? .infinity) m from its middle")
            XCTAssertGreaterThan(try XCTUnwrap(near), 100, landmark.id)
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
    /// road that crosses one is free from half a metre over the ground to
    /// five metres.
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
            print("DECISION-2394 \(landmark.id) streets in it: \(through.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.steps), \($0.value.blocked) blocked" })")
            XCTAssertEqual(through.values.reduce(0) { $0 + $1.blocked }, 0, landmark.id)
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in any; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in Self.sites {
            let landmark = site.landmark, scene = try Self.drawn(site)
            // What is under its paving is not seen: two ducks of the base
            // map's pond under Ginkaku-ji's own.
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], $0.transform[13], $0.transform[14]) }
            let body = Solid(landmark.model(full: true)), standing = props.filter { prop in
                let crossings = body.crossings(prop.x, -prop.z).map(\.height)
                guard let paving = crossings.filter({ $0 > landmark.sink - 0.5 }).min() else { return !crossings.isEmpty }
                return prop.y + 0.25 > site.foot + paving
            }
            print("DECISION-2394 \(landmark.id): \(props.count) props round it, \(standing.count) in it \(standing.prefix(5))")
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
                let lit = Set(landmark.floodlit.map { landmark.palette[$0] })
                XCTAssertTrue(colours(Map3DVertex.floodlit).isSubset(of: lit), name)
                if full { XCTAssertEqual(colours(Map3DVertex.floodlit), lit, name) }
                XCTAssertTrue(landmark.glowing.isEmpty, name)
                XCTAssertEqual(colours(LandmarkMesh.curtain), Set(landmark.glass.map { landmark.palette[$0] }), name)
                let share = Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)
                print("DECISION-2394 \(name): lit \(share) of it")
                XCTAssertGreaterThan(share, 0.005, name)
                XCTAssertLessThan(share, 0.6, name)
            }
        }
        // The brick of the museum's walls is lit, the same red of the trains
        // under its roof is not.
        let museum = Map3DKyushuRailwayMuseum.registration.model(full: true).vertices.filter { $0.color == Map3DPalette.heritageBrick }
        XCTAssertEqual(Set(museum.map(\.layer)), [Map3DVertex.floodlit, LandmarkMesh.plain])
    }

    // MARK: -

    /// Games on the two maps with the line nearest one of them.
    private static let fukuoka = Task { @MainActor () throws -> GameWorld in
        try bought("fksubway:N", in: FukuokaRailwaysTests.fukuoka(balance: Money(10_000_000_000_000)))
    }
    private static let kansai = Task { @MainActor () throws -> GameWorld in
        try bought("keihan:KH", in: KansaiRailwaysTests.kansai(balance: Money(10_000_000_000_000), rules: .realistic))
    }
    private static func bought(_ id: String, in session: GameSession) throws -> GameWorld {
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(session.buyableRealLines.map(\.id))")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        return session.world
    }

    private static func bought(_ landmark: Map3DLandmarkRegistration) async throws -> GameWorld {
        try await (landmark.map == "fukuoka" ? fukuoka : kansai).value
    }

    /// The ground within `by` metres of one's box, every 4 m; and how far it
    /// is from another's at most.
    private static func grounds(_ builder: Map3DScene.Builder, round site: Checks.Site, by: Float = 30) -> [Float] {
        stride(from: site.box[0] - by, through: site.box[1] + by, by: 4).flatMap { x in
            stride(from: site.box[2] - by, through: site.box[3] + by, by: 4).map { builder.steadyGround(x: x, z: -$0) }
        }
    }
    private static func moved(_ one: Map3DScene.Builder, _ other: Map3DScene.Builder, round site: Checks.Site, by: Float) -> Float {
        zip(grounds(one, round: site, by: by), grounds(other, round: site, by: by)).map { abs($0 - $1) }.max() ?? .infinity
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

    /// The scene round one as the game builds it.
    private static func drawn(_ site: Checks.Site) throws -> Map3DScene {
        let checks = Sites.Site(landmark: site.landmark, origin: site.origin, middle: .zero, triangles: site.faces, floor: 0)
        let (builder, _) = try scene(site.landmark)
        return Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (builder.region, builder.originX, builder.originY),
                          baseMap: try Sites.baseMap(checks), cityTiles: [], heights: try ground(site.landmark).heights,
                          landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
    }

    /// Whether the point is under a triangle, seen from above.
    private static func covers(_ face: [Map3DPoint], _ x: Float, _ z: Float) -> Bool {
        let turns = [(0, 1), (1, 2), (2, 0)].map { (face[$1].x - face[$0].x) * (z - face[$0].z) - (face[$1].z - face[$0].z) * (x - face[$0].x) }
        return turns.allSatisfy { $0 > 0 } || turns.allSatisfy { $0 < 0 }
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] { corners(of: mesh, coloured: nil) }

    private static func corners(of mesh: Map3DMesh, coloured color: UInt32?) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).compactMap { at in
            let face = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }
            guard color == nil || face[0].color == color else { return nil }
            return face.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
