import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2247: five models of the studio, Chi Lin Nunnery with Nan Lian
/// Garden and Fukuoka Dome in place of plainer ones, Oka Castle's ruins, the
/// Hong Kong Museum of Coastal Defence and Kemijärvi's station new: each as it
/// was passed, where it was surveyed; the ground at its surveyed heights
/// wherever the game began, over none of its floors and up to the foot of its
/// walls; its own outlines not drawn again and its neighbours left; and the
/// station beside the line once it is bought. (`Map3DLandmarkRegistryTests`
/// holds their hashes, sizes and budgets.)
@MainActor
final class Map3DDecision2247LandmarksTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// (Decision 2300's are checked as these are.)
    struct Site {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, and from there to where it is registered.
        let origin: (latitude: Double, longitude: Double)
        let shift: (east: Float, north: Float)
        /// Its near and far triangles, and its box round where it is
        /// registered, west, east, south and north.
        let faces: (near: Int, far: Int)
        let box: [Float]
        /// Its foot over the sea on the map's ground.
        let foot: Float
        /// The most spots, a metre and a half apart, of its floors the ground
        /// may lie over, or less than a quarter metre under, as high as the
        /// map's land is drawn: steps' ends and gates' sills in a slope.
        let covered: Int
        /// The most spots of its walls whose foot may show: an eave's or a
        /// porch's, which stands over its own floor.
        let bare: Int
        /// The real buildings' outlines it stands for, and at least how many
        /// others beside it stay.
        let own: Int, neighbours: Int
    }

    private static let chiLin = Site(landmark: Map3DChiLinNunnery.registration, origin: (22.3400245, 114.2047979), shift: (0, 0),
                                     faces: (8_498, 3_400), box: [-72.80, 72.84, -109.06, 109.08], foot: 13.00, covered: 9, bare: 0, own: 9, neighbours: 26)
    private static let museum = Site(landmark: Map3DHKCoastalDefence.registration, origin: (22.282250, 114.235150), shift: (22.38, -24.96),
                                     faces: (7_964, 3_544), box: [-93.18, 93.18, -92.89, 92.90], foot: 8.00, covered: 4, bare: 2, own: 7, neighbours: 9)
    private static let oka = Site(landmark: Map3DOkaCastle.registration, origin: (32.9682934, 131.4059384), shift: (0.48, 0.69),
                                  faces: (8_428, 3_782), box: [-246.92, 246.93, -183.71, 183.71], foot: 275.50, covered: 6, bare: 0, own: 2, neighbours: 8)
    private static let dome = Site(landmark: Map3DFukuokaDome.registration, origin: (33.5952487, 130.3621835), shift: (-4.61, -16.67),
                                   faces: (7_436, 3_304), box: [-132.55, 132.56, -154.68, 154.69], foot: 0.32, covered: 0, bare: 1, own: 1, neighbours: 12)
    private static let kemijarvi = Site(landmark: Map3DKemijarviStation.registration, origin: (66.7242227, 27.4031826), shift: (0, 0),
                                        faces: (3_420, 1_472), box: [-10.10, 7.92, -20.63, 21.22], foot: 155.37, covered: 0, bare: 0, own: 1, neighbours: 0)
    private static let sites = [chiLin, museum, oka, dome, kemijarvi]

    /// Every triangle kept, near and far in one box, and where the studio's
    /// origin puts it, to two centimetres; only its upright panes are glass.
    func testTheyAreTheStudiosWhereItSurveyedThem() throws { try Self.checkModels(Self.sites) }

    static func checkModels(_ sites: [Site]) throws {
        for site in sites {
            let landmark = site.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[landmark.map]).get()
            let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground)))
            let from = frame.worldPosition(latitude: site.origin.latitude, longitude: site.origin.longitude)
            let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            XCTAssertEqual(Float((to.x - from.x) / Self.metre), site.shift.east, accuracy: 0.02, id)
            XCTAssertEqual(Float((from.y - to.y) / Self.metre), site.shift.north, accuracy: 0.02, id)
            for (full, faces) in [(true, site.faces.near), (false, site.faces.far)] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, faces, id)
                XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(landmark.palette)), id)
                let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
                for (found, wanted) in zip([xs.min(), xs.max(), ys.min(), ys.max(), zs.min()], site.box + [0]) {
                    XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.25, "\(id) \(full)")
                }
                let glass = model.vertices.filter { $0.isWindow }
                print("DECISION-2247 \(id) \(full ? "near" : "far"): \(faces) triangles, \(glass.count / 3) of glass, \(xs.min()!) \(xs.max()!) \(ys.min()!) \(ys.max()!) \(zs.max()!)")
                XCTAssertEqual(glass.isEmpty, landmark.glass.isEmpty, id)
                XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && $0.color == Map3DPalette.paneSky }, id)
            }
        }
    }

    func testChiLinNunnerysGround() throws { try Self.checkGround(Self.chiLin, of: Map3DChiLinNunnery.ground) }
    func testTheCoastalDefenceMuseumsGround() throws { try Self.checkGround(Self.museum, of: Map3DHKCoastalDefence.ground) }
    func testOkaCastlesGround() throws { try Self.checkGround(Self.oka, of: Map3DOkaCastle.ground) }
    func testFukuokaDomesGround() throws { try Self.checkGround(Self.dome, of: nil) }
    func testKemijarviStationsGround() throws { try Self.checkGround(Self.kemijarvi, of: nil) }

    /// From each of the map's beginnings the same ground: the surveyed one,
    /// its foot where the survey has it, over none of its floors, and
    /// over the foot of every wall that goes down into it.
    static func checkGround(_ site: Site, of surveyed: Map3DSurveyedGround?) throws {
        let landmark = site.landmark, id = landmark.id
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[landmark.map]).get()
        let models = [true, false].map { full in Columns(landmark.model(full: full), box: site.box) }
        var seen = Set<[Float]>()
        for start in ground.layout.starts.isEmpty ? [0] : Array(ground.layout.starts.indices) {
            var builder = try scene(site, ground, start: start, half: 350)
            if let surveyed {
                let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
                let corners = builder.surveyedCorners(of: surveyed, frame: frame)
                if surveyed.level == nil {
                    XCTAssertEqual(corners.count, surveyed.corners.count, "\(id): every corner listed is one of the grid's")
                } else {
                    XCTAssertGreaterThan(corners.count, 3, id)
                }
                for corner in corners { XCTAssertEqual(builder.groundCorner(row: corner.row, column: corner.column), corner.height, accuracy: 0.001, id) }
            }
            let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
            XCTAssertEqual(foot, site.foot, accuracy: 0.05, id)
            for (model, name) in zip(models, ["near", "far"]) {
                var covered: [SIMD4<Float>] = [], bare: [SIMD4<Float>] = [], heights: [Float] = []
                for column in model.columns {
                    var laid = builder.steadyGround(x: column.x, z: -column.y) - foot
                    if let cut = landmark.terraces.first(where: { $0.holds(x: column.x, y: column.y) }) { laid = min(laid, cut.floor(x: column.x, y: column.y)) }
                    heights.append(laid)
                    if column.floor, laid > column.top - 0.25 { covered.append(SIMD4(column.x, column.y, column.top, laid - column.top)) }
                    // A wall's foot, not a deck, an eave or a tree's crown.
                    if column.bottom < column.top - 3, column.bottom < landmark.sink + 1, laid < column.bottom { bare.append(SIMD4(column.x, column.y, column.bottom, column.bottom - laid)) }
                }
                if name == "near" { seen.insert(heights) }
                if start == 0 {
                    print("DECISION-2247 \(id) \(name): foot \(foot) m, \(model.columns.count) spots, \(model.columns.filter(\.floor).count) of floors;",
                          "covered \(covered.count) \(covered.prefix(60)); bare \(bare.count) \(bare.prefix(12))")
                }
                XCTAssertGreaterThan(model.columns.count, 150, id)
                XCTAssertLessThanOrEqual(covered.count, site.covered, "\(id) \(name) from \(start)")
                XCTAssertLessThanOrEqual(bare.count, site.bare, "\(id) \(name) from \(start)")
            }
        }
        XCTAssertEqual(seen.count, 1, "\(id): one ground whichever the beginning")
    }

    func testChiLinNunneryOnTheMap() throws { try Self.checkMap(Self.chiLin) }
    func testTheCoastalDefenceMuseumOnTheMap() throws { try Self.checkMap(Self.museum) }
    func testOkaCastleOnTheMap() throws { try Self.checkMap(Self.oka) }
    func testFukuokaDomeOnTheMap() throws { try Self.checkMap(Self.dome) }
    func testKemijarviStationOnTheMap() throws { try Self.checkMap(Self.kemijarvi) }

    /// Of the real buildings round it only its own are not drawn again.
    static func checkMap(_ site: Site) throws {
        let landmark = site.landmark, id = landmark.id
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[landmark.map]).get()
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(try XCTUnwrap(OverseasMap.allCases.first { $0.packFolder == landmark.map })))
        let files = try pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        var builder = try scene(site, ground, start: 0, half: 350)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
        builder.target = .near
        let placed = Self.triangles(builder), plan = Columns(landmark.model(full: true), box: site.box)
        var gone: [(middle: SIMD2<Float>, area: Float, under: Bool)] = [], stays = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { SIMD2($0.x, -$0.z) }
            let middle = ring.reduce(.zero, +) / Float(ring.count)
            guard abs(middle.x) < max(site.box[1], -site.box[0]) + 60, abs(middle.y) < max(site.box[3], -site.box[2]) + 60 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            if Self.triangles(alone) > placed {
                stays += 1
                XCTAssertFalse(plan.columns.contains { Self.inside(SIMD2($0.x, $0.y), ring) }, "\(id): the building at \(middle) drawn in it")
                continue
            }
            let area = abs(zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(Float(0)) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
            gone.append((middle, area, plan.columns.contains { hypot($0.x - middle.x, $0.y - middle.y) < 1.6 }))
        }
        print("DECISION-2247 \(id): not drawn \(gone.map { "(\($0.middle.x), \($0.middle.y)) \($0.area) m² \($0.under)" }), \(stays) drawn")
        XCTAssertEqual(gone.count, site.own, id)
        XCTAssertGreaterThanOrEqual(stays, site.neighbours, id)
    }

    // MARK: -

    /// The scene round a site, its middle at the scene's, its ground as the
    /// map draws it and its cuts planned.
    private static func scene(_ site: Site, _ ground: OverseasGround, start: Int, half metres: Double) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: site.landmark.latitude, longitude: site.landmark.longitude), half = metres * metre
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return builder
    }

    private static func inside(_ p: SIMD2<Float>, _ ring: [SIMD2<Float>]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
            if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { odd.toggle() }
        }
        return odd
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    /// What stands on the ground at spots a metre and a half apart: the
    /// lowest solid there, from its bottom to its top, metres over the foot.
    private struct Columns {
        var columns: [(x: Float, y: Float, bottom: Float, top: Float, floor: Bool)] = []
        /// What is laid level as earth, a wall's rubble or a part under the
        /// ground, not to be walked on.
        private static let earth: Set<UInt32> = [Map3DPalette.embankment, Map3DPalette.ballast, Map3DPalette.arcade]

        init(_ model: LandmarkMesh, box: [Float], step: Float = 1.5) {
            var crossings: [SIMD2<Int32>: [(z: Float, up: Bool, level: Bool)]] = [:]
            for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                let (a, b, c) = (model.vertices[Int(model.indices[at])], model.vertices[Int(model.indices[at + 1])], model.vertices[Int(model.indices[at + 2])])
                let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                guard abs(area) > 1e-5 else { continue }
                func range(_ values: [Float], _ from: Float) -> ClosedRange<Int32>? {
                    let low = Int32(((values.min()! - from) / step).rounded(.up)), high = Int32(((values.max()! - from) / step).rounded(.down))
                    return low <= high ? low...high : nil
                }
                guard let columns = range([a.x, b.x, c.x], box[0] + 0.37), let rows = range([a.y, b.y, c.y], box[2] + 0.41) else { continue }
                for i in columns {
                    for j in rows {
                        let x = box[0] + 0.37 + Float(i) * step, y = box[2] + 0.41 + Float(j) * step
                        let v = ((x - a.x) * (c.y - a.y) - (y - a.y) * (c.x - a.x)) / area, w = ((b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)) / area
                        guard v >= 0, w >= 0, v + w <= 1 else { continue }
                        crossings[SIMD2(i, j), default: []].append((a.z + (b.z - a.z) * v + (c.z - a.z) * w, area > 0, abs(a.nz) > 0.95 && !Self.earth.contains(a.color)))
                    }
                }
            }
            for (key, found) in crossings.sorted(by: { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }) {
                var depth = 0, bottom: Float?, last: (z: Float, level: Bool)?
                for crossing in found.sorted(by: { ($0.z, $0.up ? 1 : 0) < ($1.z, $1.up ? 1 : 0) }) {
                    if !crossing.up {
                        if depth == 0 {
                            if let last, crossing.z - last.z > 0.03 { break }
                            if bottom == nil { bottom = crossing.z }
                        }
                        depth += 1
                    } else {
                        depth = max(0, depth - 1)
                        if depth == 0, bottom != nil { last = (crossing.z, crossing.level) }
                    }
                }
                guard let bottom, let last else { continue }
                columns.append((box[0] + 0.37 + Float(key.x) * step, box[2] + 0.41 + Float(key.y) * step, bottom, last.z, last.level))
            }
        }
    }
}

extension Map3DDecision2247LandmarksTests {
    /// Kemijärvi's station with nothing bought and with the line from
    /// Rovaniemi bought: it stands where it was surveyed, on the ground, no
    /// piece of it cut away for a train; the game's platform is beside it,
    /// clear of it, and the game's own station building is left out.
    func testKemijarviStationBesideItsLine() throws {
        let session = try RovaniemiRailwaysTests.rovaniemi()
        try check(session, "before", bought: false)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == "vr:KJA" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        try check(session, "bought", bought: true)
    }

    private func check(_ session: GameSession, _ name: String, bought: Bool) throws {
        let landmark = Self.kemijarvi.landmark, world = session.world, snapshot = world.railwaySnapshot()
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(built.contains(landmark.id), name)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        XCTAssertTrue(place.stands, name)
        XCTAssertNil(place.rails, "\(name): not lifted onto them")
        XCTAssertLessThan(hypot(place.centre.x, place.centre.z), 0.05, "\(name): moved")
        XCTAssertEqual(place.intrusion, 0, "\(name): in the trains' room")
        let points = Set(landmark.model(full: true).vertices.map { SIMD2($0.x.rounded(), $0.y.rounded()) })
        // How far the tracks' middles and the platforms' run from it.
        func nearest(_ line: [Map3DPoint]) -> Float {
            zip(line, line.dropFirst()).filter { hypot($0.x, $0.z) < 400 || hypot($1.x, $1.z) < 400 }.flatMap { a, b in points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) } }.min() ?? .infinity
        }
        let tracks = snapshot.edges.map { nearest($0.geometry.points(from: 0, to: $0.edge.length).map { builder.point($0) }) }.min() ?? .infinity
        let stop = world.stations.first { $0.name == "凱米耶爾維" }?.id
        let laid = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        let platforms = laid.map { nearest($0.line) - abs($0.offset) - $0.width / 2 }
        let middles = snapshot.platforms.filter { $0.platform.station == stop }.compactMap { Map3DStreetLife.Path($0.points.map { builder.point($0) }) }.map { path -> SIMD2<Float> in
            let at = path.at(path.length / 2).point
            return SIMD2(at.x - place.centre.x, place.centre.z - at.z)
        }
        print("DECISION-2247 station \(name): ground \(place.ground) m, the nearest track \(tracks) m, platforms \(platforms), middles \(middles),",
              "houses \(builder.state.stations.houseFootprints.map { $0.map { SIMD2($0.x - place.centre.x, place.centre.z - $0.z) } }), under \(builder.state.stations.underStationLandmarks.count)")
        guard bought else { return }
        XCTAssertGreaterThan(tracks, Map3DScene.Builder.stationCarHalf + 8, name)
        XCTAssertFalse(platforms.isEmpty, name)
        XCTAssertGreaterThan(try XCTUnwrap(platforms.min()), 5, "\(name): the platform in it")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(try XCTUnwrap(stop)), name)
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "\(name): the game's station building in it")
        }
    }
}
