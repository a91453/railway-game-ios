import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2317: Rovaniemi's church and Lumberjack's Candle Bridge made
/// anew, the Museum of Archaeology by the High Speed Rail in Tainan and the
/// Ruisan coal washery with its bridge at Houtong: each where it was
/// surveyed, on the ground wherever the game began; the Keelung River's
/// gorge under Houtong's arch, with no hole beside it; clear of the streets
/// and the houses round them, of the real buildings only their own not drawn
/// again; standing with the real line beside them bought; their light after
/// dark. (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets,
/// `Map3DLandmarkBridgeDeckTests` the bridge's road.)
@MainActor
final class Map3DDecision2317LandmarksTests: XCTestCase {
    private typealias Sites = Map3DFerryTerminalsAndHuisTenBoschTests

    private static let church = Sites.Site(landmark: Map3DRovaniemiChurch.registration, origin: (66.4946115, 25.7287903), middle: [0.20, 3.03],
                                           triangles: (5_980, 2_688), floor: 0)
    private static let bridge = Sites.Site(landmark: Map3DRovaniemiCandleBridge.registration, origin: (66.5029052, 25.7422479), middle: .zero,
                                           triangles: (5_368, 2_208), floor: 0)
    private static let museum = Sites.Site(landmark: Map3DNankeArchaeologyMuseum.registration, origin: (23.1009336, 120.2837116), middle: [-0.81, 0],
                                           triangles: (3_336, 1_328), floor: 0.46)
    private static let washery = Sites.Site(landmark: Map3DHoutongRuisanCoalPlant.registration, origin: (25.086193220324876, 121.82769243355244),
                                            middle: [0.11, 0.70], triangles: (5_450, 2_374), floor: 9.75)
    private static let sites = [church, bridge, museum, washery]

    /// Every triangle kept, near and far in one box; registered where the
    /// middle of its footprint is from the studio's origin.
    func testTheyStandAsSurveyed() throws {
        for site in Self.sites {
            let landmark = site.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id == id }.count, 1, id)
            let (builder, frame) = try Sites.scene(site)
            let at = frame.worldPosition(latitude: site.origin.latitude, longitude: site.origin.longitude), origin = builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(origin.x, -site.middle.x, accuracy: 0.05, "\(id): east")
            XCTAssertEqual(-origin.z, -site.middle.y, accuracy: 0.05, "\(id): north")
            for (full, triangles) in [(true, site.triangles.near), (false, site.triangles.far)] {
                let model = landmark.model(full: full), vertices = model.vertices
                XCTAssertEqual(model.indices.count / 3, triangles, id)
                for (values, size) in [(vertices.map(\.x), landmark.size.x), (vertices.map(\.y), landmark.size.y)] {
                    XCTAssertEqual(try XCTUnwrap(values.min()), -size / 2, accuracy: 0.13, "\(id) \(full)")
                    XCTAssertEqual(try XCTUnwrap(values.max()), size / 2, accuracy: 0.13, "\(id) \(full)")
                }
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(vertices.map(\.z).max()), landmark.size.z, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// Wherever the game began, and for the washery whether the Yilan Line is
    /// bought or not, no foot of theirs is in the air, and the ground, once
    /// cut, is over none of their paving.
    func testTheyStandOnTheGround() throws {
        for site in [Self.museum, Self.washery, Self.church] {
            let landmark = site.landmark, half = landmark.size
            let bodies = [true, false].map { Solid(landmark.model(full: $0)) }
            var spots: [(x: Float, y: Float, top: Float, foot: Float?, terrace: Float?)] = []
            for x in stride(from: -half.x / 2 + 0.3, to: half.x / 2, by: 2) {
                for y in stride(from: -half.y / 2 + 0.3, to: half.y / 2, by: 2) {
                    let floor = landmark.terraces.filter { $0.surface != .stream && $0.holds(x: x, y: y) }.map { $0.floor(x: x, y: y) }.min()
                    for body in bodies {
                        let heights = body.crossings(x, y).map(\.height)
                        guard let top = heights.max(), let low = heights.min() else { continue }
                        spots.append((x, y, top, low < 0.1 ? low : nil, floor))
                    }
                }
            }
            XCTAssertGreaterThan(spots.count, 500, landmark.id)
            var feet = Set<Float>(), middle = [Float](), buried = Float.infinity, over = -Float.infinity, worst: (Float, Float) = (0, 0)
            for step in 0..<(landmark.id == Self.washery.landmark.id ? 128 : landmark.map == "taiwan" ? 64 : 1) {
                let (builder, _) = try Self.scene(site, east: Double(step % 8) * 8, north: Double(step / 8 % 8) * 8, bought: step >= 64)
                let own = builder.steadyGround(x: 0, z: 0), foot = max(own, landmark.baseHeight) - landmark.sink
                middle.append(own)
                feet.insert(foot)
                for spot in spots {
                    let drawn = builder.steadyGround(x: spot.x, z: -spot.y) - foot, ground = spot.terrace.map { min($0, drawn) } ?? drawn
                    if let low = spot.foot { buried = min(buried, ground - low) }
                    if ground - spot.top > over { (over, worst) = (ground - spot.top, (spot.x, spot.y)) }
                }
            }
            print("DECISION-2317 \(landmark.id): \(spots.count) spots; the ground at its middle \(middle.min()!) to \(middle.max()!) m, its foot at \(feet.min()!) to \(feet.max()!) m, \(buried) m or more in the ground, which is \(over) m over it at most, at \(worst)")
            // The museum's set by the survey; the washery's yard on the ground
            // at its middle.
            if landmark.id == Self.museum.landmark.id { XCTAssertEqual(feet, [landmark.baseHeight - landmark.sink], landmark.id) }
            XCTAssertLessThan(feet.max()! - feet.min()!, 5.5, landmark.id)
            XCTAssertGreaterThan(buried, 1, "\(landmark.id): a footing in the air")
            XCTAssertLessThan(over, landmark.id == Self.church.landmark.id ? 0.3 : -0.04, "\(landmark.id): the ground over it at \(worst)")
        }
    }

    /// The ground as the map lays it round the washery: none of it over the
    /// yard, no hole beside it nor along the gorge; under the arch the river,
    /// the whole opening clear over it; no house over the cut.
    func testTheRiverRunsUnderTheArch() throws {
        let landmark = Self.washery.landmark, near = Solid(landmark.model(full: true))
        for (east, north, bought) in [(0.0, 0.0, false), (32, 0, false), (48, 16, false), (0, 0, true), (16, 48, true), (32, 32, true)] {
            var (builder, frame) = try Self.scene(Self.washery, east: east, north: north, bought: bought)
            builder.planLandmarkTerraces(builder.world.railwaySnapshot(), frame: frame)
            XCTAssertEqual(builder.state.terraces.stands[landmark.id], true)
            let foot = max(builder.steadyGround(x: 0, z: 0), landmark.baseHeight) - landmark.sink
            builder.target = .near
            builder.addGround(water: false)
            builder.addTerraceBeds()
            let laid = Map3DWenwuTempleTests.Tops(builder.nearMeshes.values.flatMap(Self.corners).filter { $0.contains { abs($0.x) < 180 && abs($0.z) < 210 } })
            let name = "from \(east) \(north)\(bought ? ", bought" : "")"
            var holes: [SIMD2<Float>] = [], over = -Float.infinity, worst = SIMD2<Float>.zero, water = 0, open = Float.infinity
            for x in stride(from: Float(-109.3), to: 118, by: 1) {
                for y in stride(from: Float(-149.3), to: 101, by: 1) {
                    let top = laid.heights(x, -y).max().map { $0 - foot }, faces = near.crossings(x, y).map(\.height)
                    guard let top else {
                        if faces.isEmpty { holes.append([x, y]) }
                        continue
                    }
                    // How far along the bridge from its head, and beside it.
                    let along = 0.6 * x - 0.8 * y, beside = 0.8 * x + 0.6 * y
                    let isUnderArch = along > 17 && along < 38 && beside > -6.2 && beside < 0.5
                    if let least = faces.min(), least < 0.1 || along < 5 || along > 55, let highest = faces.max(), top - highest > over { (over, worst) = (top - highest, [x, y]) }
                    if isUnderArch {
                        water += 1
                        XCTAssertEqual(top, 4.1, accuracy: 0.05, "\(name): not the river at \(x) \(y)")
                        if let soffit = faces.min() { open = min(open, soffit - top) }
                    }
                }
            }
            print("DECISION-2317 gorge \(name): \(holes.count) holes \(holes.prefix(4)); the ground \(over) m over the washery at \(worst); \(water) m² of river under the arch, \(open) m clear")
            XCTAssertTrue(holes.isEmpty, "\(name): \(holes.count) holes, \(holes.prefix(9))")
            XCTAssertLessThan(over, 0, "\(name): the ground over it at \(worst)")
            XCTAssertGreaterThan(water, 100, name)
            XCTAssertGreaterThan(open, 7, "\(name): the arch over the river")
            // Every house round it on the ground as the map has it.
            for building in Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: builder.region).buildings {
                let ring = (building.rings.first ?? []).map { builder.point(x: $0.x, y: $0.y, height: 0) }
                guard let first = ring.first, hypot(first.x, first.z) < 250, !ring.contains(where: { !near.crossings($0.x, -$0.z).isEmpty }) else { continue }
                for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                    for step in 0..<8 {
                        let p = a + (b - a) * (Float(step) / 8), ground = builder.steadyGround(x: p.x, z: p.z)
                        for cut in builder.state.terraces.beds where Map3DScene.Builder.comes(Map3DPoint(p.x, 0, p.z), within: 0, of: cut.ring.map { Map3DPoint($0.x, 0, $0.z) }) {
                            let bed = Map3DLandmarkTerrace(cut.ring.map { ($0.x, -$0.z, $0.y) }).floor(x: p.x, y: -p.z)
                            XCTAssertLessThan(ground - bed, 0.3, "\(name): a house over the cut at \(p.x) \(-p.z)")
                        }
                    }
                }
            }
        }
    }

    /// No street for cars runs through any of them (the bridge's banks' roads
    /// go under it); of the real buildings only their own are not drawn.
    func testOnTheMap() throws {
        let own = [Self.church.landmark.id: 1, Self.bridge.landmark.id: 0, Self.museum.landmark.id: 1, Self.washery.landmark.id: 1]
        for site in Self.sites {
            let id = site.landmark.id, reach = hypot(site.landmark.size.x, site.landmark.size.y) / 2 + 40
            var (builder, frame) = try Sites.scene(site)
            var bare = builder
            bare.target = .near
            builder.planLandmarkTerraces(builder.world.railwaySnapshot(), frame: frame)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id))
            let body = Solid(site.landmark.model(full: true)), foot = try XCTUnwrap(builder.state.landmarks.placedGround[id])
            var map = Map3DBaseMap(tiles: try Sites.baseMap(site), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            map = map.leavingOut(builder.landmarkDecks(frame: frame))
            var streets = 0, touching: [String: Float] = [:]
            for road in map.groundRoads {
                let half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                    guard length > 0.01, Map3DScene.Builder.distance(.zero, from, to) < reach else { continue }
                    streets += 1
                    let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int(length.rounded(.up)))
                    for step in 0...steps {
                        for way: Float in [-1, -0.5, 0, 0.5, 1] {
                            let p = from + (to - from) * (Float(step) / Float(steps)) + side * way, ground = builder.steadyGround(x: p.x, z: p.z) - foot
                            guard let least = [0.5, 1.5, 2.5, 3.5, 4.5].first(where: { body.holds(p.x, -p.z, ground + $0) }) else { continue }
                            let key = "\(road.kind) near \(Int(p.x / 10) * 10) \(Int(-p.z / 10) * 10)"
                            touching[key] = min(touching[key] ?? .infinity, Float(least))
                        }
                    }
                }
            }
            builder.target = .near
            let placed = Sites.triangles(builder)
            var gone: [String] = [], rings: [[Map3DPoint]] = [], within: [String] = []
            for building in try Self.buildings(site, frame: frame, region: builder.region) {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < reach else { continue }
                var alone = builder, before = bare
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                before.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Sites.triangles(before) > Sites.triangles(bare) else { continue }
                guard Sites.triangles(alone) > placed else { gone.append("(\(middle.x), \(-middle.z))"); continue }
                rings.append(ring)
                if ring.contains(where: { !body.crossings($0.x, -$0.z).isEmpty }) { within.append("(\(middle.x), \(-middle.z))") }
            }
            let lost = site.landmark.keeps.filter { spot in !rings.contains { Map3DScene.Builder.comes(Map3DPoint(spot.east, 0, -spot.north), within: 0.05, of: $0) } }
            print("DECISION-2317 \(id): of \(streets) stretches of street, in it \(touching); not drawn \(gone); \(rings.count) drawn within \(reach) m, with a corner in it \(within); keeps not there \(lost)")
            XCTAssertGreaterThan(streets, 1, id)
            XCTAssertEqual(touching, [:], "\(id): a street in it")
            XCTAssertEqual(gone.count, own[id], "\(id): \(gone)")
            if id == Self.washery.landmark.id { XCTAssertGreaterThanOrEqual(rings.count, 7, id) }
            XCTAssertEqual(within, [], "\(id): a neighbour in it")
            XCTAssertEqual(lost.count, 0, "\(id): \(lost)")
        }
    }

    /// The washery stands with the Yilan Line bought, the station's tracks
    /// clear of its outline and of the gorge.
    func testTheWasheryStandsBesideTheBoughtYilanLine() throws {
        let landmark = Self.washery.landmark, session = try YilanLineSaleTests.game(at: landmark.latitude, landmark.longitude)
        try check(landmark, in: session, buying: RealBranchLine.yilanLine, within: 60)
    }

    /// So it does with Houtong's station bought by itself.
    func testTheWasheryStandsBesideTheBoughtStation() throws {
        let landmark = Self.washery.landmark, session = try YilanLineSaleTests.game(at: landmark.latitude, landmark.longitude)
        try check(landmark, in: session, buying: nil, within: 60)
    }

    /// Buys `line`, or without one Houtong's station.
    private func check(_ landmark: Map3DLandmarkRegistration, in session: GameSession, buying line: String?, within most: Float) throws {
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        if let line {
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == line })
            XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        } else {
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let houtong = try BundledRealData.station("猴硐", in: "tra_sched")
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(houtong.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin)), session.message?.text ?? "")
        }
        let bought = line ?? "the station"
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), snapshot = session.world.railwaySnapshot()
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), reach = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: place.x, originY: place.y,
                                         region: WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach),
                                         world: session.world, heights: session.heights)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        _ = builder.addTrack(snapshot)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame, snapshot: snapshot).contains(landmark.id), "not drawn once \(bought) is bought")
        let ground = builder.steadyGround(x: 0, z: 0), tracks = builder.state.track.trackLines.flatMap(\.0).filter { hypot($0.x, $0.z) < 350 }
        let outline = Set(landmark.model(full: false).vertices.map { SIMD2($0.x.rounded(), $0.y.rounded()) })
        let nearest = tracks.flatMap { p in outline.map { hypot(p.x - $0.x, -p.z - $0.y) } }.min() ?? .infinity
        let cut = tracks.filter { p in landmark.terraces.contains { $0.holds(x: p.x, y: -p.z) } }.count
        print("DECISION-2317 \(landmark.id) with \(bought): the ground at its middle \(ground) m, \(tracks.count) points of track, the nearest \(nearest) m from it, \(cut) over its cut")
        XCTAssertLessThan(nearest, most)
        XCTAssertGreaterThan(nearest, 5)
        XCTAssertEqual(cut, 0)
        XCTAssertEqual(ground, 93, accuracy: 0.01, "as `scene(_:east:north:bought:)` has it")
    }

    /// A line through one leaves it out, a tunnel under it does not.
    func testTheTrackKeepsClear() throws {
        for site in Self.sites {
            for (kind, stands) in [(TrackSectionKind.surface, false), (.tunnel, true)] {
                var (crossed, frame) = try Sites.scene(site)
                crossed.state.track.trackLines = [(stride(from: -240, through: 240, by: 2).map { Map3DPoint(Float($0), 0, 0) }, kind)]
                XCTAssertEqual(crossed.addHongKongLandmarks(frame: frame).contains(site.landmark.id), stands, "\(site.landmark.id) \(kind)")
            }
        }
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in Taiwan's two; those round them stay.
    func testNoTreeOrLampOfTheMapsStandsInThem() throws {
        for site in [Self.museum, Self.washery] {
            let (builder, _) = try Sites.scene(site)
            let half = Double(max(site.landmark.size.x, site.landmark.size.y) / 2 + 60) * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
            let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                                   baseMap: try Sites.baseMap(site), cityTiles: [], heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(),
                                   landCover: nil, lineBands: nil, railways: nil, temples: nil, water: builder.state.water.grid)
            let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
            let body = Solid(site.landmark.model(full: true)), standing = props.filter { !body.crossings($0.x, -$0.z).isEmpty }
            print("DECISION-2317 \(site.landmark.id): \(props.count) props round it, \(standing.count) in it")
            XCTAssertTrue(standing.isEmpty, "\(site.landmark.id): \(standing)")
            XCTAssertFalse(props.isEmpty, "\(site.landmark.id): nothing round it")
        }
    }

    /// After dark: what is lit and what stays dark, near and far.
    func testTheirLights() {
        for landmark in Self.sites.map(\.landmark) {
            for full in [true, false] {
                let model = landmark.model(full: full), name = "\(landmark.id) \(full ? "near" : "far")"
                for (layer, slots) in [(Map3DVertex.floodlit, landmark.floodlit), (Map3DVertex.glowing, landmark.glowing), (LandmarkMesh.curtain, landmark.glass)] {
                    XCTAssertEqual(Set(model.vertices.filter { $0.layer == layer }.map(\.color)), Set(slots.map { landmark.palette[$0] }), "\(name) \(layer)")
                }
                print("DECISION-2317 \(name): floodlit \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit)), glowing \(Map3DLandmarkNightLightingTests.share(model, Map3DVertex.glowing)), glass \(Map3DLandmarkNightLightingTests.share(model, LandmarkMesh.curtain)) of it")
            }
        }
    }

    // MARK: -

    /// The scene round `site` in a game begun `east` and `north` metres from
    /// it; for the washery, `bought`, the ground as it is once the Yilan Line
    /// is: the cells its tracks run through hold the world's own heights, up
    /// to 3 m under the levelled ones (decision 737).
    private static func scene(_ site: Sites.Site, east: Double, north: Double, bought: Bool) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        var (builder, frame) = try Sites.scene(site, east: east, north: north)
        guard bought, let free = builder.levelling else { return (builder, frame) }
        let cell = Double(Land.cellLength), metre = Double(WorldCoordinate.unitsPerMetre)
        var held = Set<Map3DScene.ChunkKey>()
        for (from, to) in tracks {
            for step in 0...200 {
                let p = from + (to - from) * (Double(step) / 200)
                held.insert(Map3DScene.ChunkKey(column: Int(((builder.originX + p.x * metre) / cell).rounded(.down)), row: Int(((builder.originY - p.y * metre) / cell).rounded(.down))))
            }
        }
        let r = Map3DLevelledGround.radius
        var laid = Map3DLevelledGround(held: held, terraced: free.terraced, rows: (free.firstRow + r)...(free.firstRow + free.rows - 1 - r),
                                       columns: (free.firstColumn + r)...(free.firstColumn + free.columns - 1 - r),
                                       lastRow: free.lastRow, lastColumn: free.lastColumn, raw: free.raw, water: free.water)
        laid.fixed = free.fixed
        laid.waterLevels = free.waterLevels
        laid.waterSource = free.waterSource
        builder.levelling = laid
        builder.corners = Map3DScene.Builder.CornerHeights(region: builder.region)
        return (builder, frame)
    }

    /// The Yilan Line's outer tracks at Houtong as the game lays them, metres
    /// east and north of the washery
    /// (``testTheWasheryStandsBesideTheBoughtYilanLine()``).
    private static let tracks: [(SIMD2<Double>, SIMD2<Double>)] = [([-190, -141], [60, 265]), ([-180, -136], [70, 270])]

    /// The real buildings of the map the landmark is on.
    private static func buildings(_ site: Sites.Site, frame: RealWorldFrame, region: WorldRegion) throws -> [Map3DFootprints.Building] {
        guard site.landmark.map != "taiwan" else {
            return Map3DFootprints(tiles: try LandmarkAlignmentDumpTests.tiles.get(), frame: frame, region: region).buildings
        }
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(try XCTUnwrap(OverseasMap.allCases.first { $0.packFolder == site.landmark.map })))
        let files = try pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        return Map3DFootprints(tiles: try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst())), frame: frame, region: region).buildings
    }

    /// A model's closed shells by the lines up through them.
    private struct Solid {
        private var cells: [SIMD2<Int32>: [(a: SIMD3<Float>, b: SIMD3<Float>, c: SIMD3<Float>)]] = [:]

        init(_ model: LandmarkMesh) {
            for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { SIMD3($0.x, $0.y, $0.z) }
                let xs = t.map(\.x), ys = t.map(\.y)
                for column in Self.cell(xs.min()!)...Self.cell(xs.max()!) {
                    for row in Self.cell(ys.min()!)...Self.cell(ys.max()!) { cells[SIMD2(column, row), default: []].append((t[0], t[1], t[2])) }
                }
            }
        }

        private static func cell(_ x: Float) -> Int32 { Int32((x / 8).rounded(.down)) }

        func crossings(_ x: Float, _ y: Float) -> [(height: Float, up: Bool)] {
            (cells[SIMD2(Self.cell(x), Self.cell(y))] ?? []).compactMap { a, b, c in
                let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                guard abs(area) > 1e-4 else { return nil }
                let v = ((x - a.x) * (c.y - a.y) - (y - a.y) * (c.x - a.x)) / area, w = ((b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)) / area
                guard v >= 0, w >= 0, v + w <= 1 else { return nil }
                return (a.z + (b.z - a.z) * v + (c.z - a.z) * w, area > 0)
            }
        }

        /// Whether the point is in one of them.
        func holds(_ x: Float, _ y: Float, _ height: Float) -> Bool {
            crossings(x, y).reduce(0) { $1.height > height ? $0 + ($1.up ? 1 : -1) : $0 } > 0
        }
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }
}
