import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 625: the eleven exterior studies of #1904 stood on the 3D map
/// where OpenStreetMap has the real stations, as the landmarks are
/// (decision 370), in the demo's real lines laid round each (decision
/// 351) or the high-speed demo's line, cut clear of the track and the
/// platforms; the kit's building of the station they stand for, and the
/// real buildings under them, left out.
@MainActor
final class Map3DStationExteriorsTests: XCTestCase {
    typealias Study = Map3DStationExteriorBatch1.Station

    /// The real station each study's demo is laid round: its system and
    /// name in the bundled data. The high-speed ones are on the
    /// high-speed demo's map.
    static let laidAt: [Study: (system: String, name: String)] = [
        .taichungTRA: ("tra_sched", "臺中"), .hsinchuTRA: ("tra_sched", "新竹"), .hualienTRA: ("tra_sched", "花蓮"),
        .taitungTRA: ("tra_sched", "臺東"), .banqiaoTRA: ("tra_sched", "板橋"), .nangangTRA: ("tra_sched", "南港"),
        .taoyuanHSR: ("thsr_sched", "桃園"), .hsinchuHSR: ("thsr_sched", "新竹"), .taichungHSR: ("thsr_sched", "台中"),
        .tainanHSR: ("thsr_sched", "台南"), .zuoyingHSR: ("thsr_sched", "左營"),
    ]

    /// Building gauge the tests hold the studies to, smaller than the room
    /// cut (``Map3DTrainRoom``, 3.2 m and 6.5 m) by what the cut's 1.5 m
    /// sampling may leave: no part of a study within 2.2 m of a track's
    /// middle from 0.2 m under its rails to 5.5 m over them (a car 3.4 m
    /// wide, its pantograph and wire); none over a platform to 2.4 m
    /// (people on it).
    static let gaugeHalf: Float = 2.2, gaugeAbove: Float = 5.5, platformAbove: Float = 2.4

    /// The world each study is tried in: the demo's real lines laid 4 km
    /// each way round the TRA ones, the high-speed demo for the others.
    static func world(round study: Study) async throws -> (world: GameWorld, heights: HeightGrid?, railways: RealRailways?) {
        let at = try XCTUnwrap(laidAt[study])
        if at.system == "thsr_sched" {
            return (try HighSpeedDemoTests.opened.get(), HighSpeedDemoTests.heights, try HighSpeedDemoTests.railways())
        }
        let (session, view) = try DemoRealLinesTrackReportTests.game(at: at.name, in: at.system, half: 4_000)
        _ = await session.layDemoRealLines(in: view)
        return (session.world, session.heights, session.railways)
    }

    /// The scene's region 900 m each way round `study`'s origin.
    static func region(round study: Study, frame: RealWorldFrame) -> (region: WorldRegion, x: Double, y: Double) {
        let origin = Map3DStationExteriorBatch1.origin(of: study)
        let middle = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let reach = 900 * Double(WorldCoordinate.unitsPerMetre)
        return (WorldRegion(minX: middle.x - reach, minY: middle.y - reach, maxX: middle.x + reach, maxY: middle.y + reach),
                middle.x.rounded(), middle.y.rounded())
    }

    /// The 3D scene of `world` 900 m each way round `study`'s origin.
    static func scene(round study: Study, in world: GameWorld, heights: HeightGrid?, railways: RealRailways?) throws -> Map3DScene {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let (region, x, y) = region(round: study, frame: frame)
        return Map3DScene(world: world, snapshot: world.railwaySnapshot(), skyline: nil, frame: (region, x, y),
                          baseMap: nil, cityTiles: [], heights: heights, lineBands: nil, railways: railways, temples: nil)
    }

    /// What the scene does round a study up to its stations, in its
    /// order: the track, the platforms, the real lines and the viaducts,
    /// the studies, the kit's stations.
    struct Built {
        var builder: Map3DScene.Builder
        let frame: RealWorldFrame
        let exteriors: [Map3DExteriorStudy: Set<Map3DScene.ChunkKey>]
        let stations: Set<Map3DScene.ChunkKey>
    }

    static func built(round study: Study, in world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
                      studies: WorldRegion? = nil) throws -> Built {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let (region, x, y) = region(round: study, frame: frame)
        var builder = Map3DScene.Builder(originX: x, originY: y, region: region, world: world, heights: heights)
        builder.studyRegion = studies
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        let cleared = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        let realTrains = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)
        builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
        builder.addViaducts()
        let exteriors = builder.addStationExteriors(snapshot, frame: frame)
        let stations = cleared.union(builder.addStations(snapshot, frame: frame, shops: false))
        return Built(builder: builder, frame: frame, exteriors: exteriors, stations: stations)
    }

    /// Each study's world and what was built round it, once a run.
    static var cache: [Study: (world: GameWorld, built: Built)] = [:]

    static func built(round study: Study) async throws -> (world: GameWorld, built: Built) {
        if let held = cache[study] { return held }
        let (world, heights, railways) = try await world(round: study)
        let made = (world, try built(round: study, in: world, heights: heights, railways: railways))
        cache[study] = made
        return made
    }

    // MARK: - Without the real data

    /// Each study is the station kit's recipe of the same station, and no
    /// other recipe has one.
    func testEachRecipeHasItsStudy() {
        let expected: [Map3DStationKit.Profile: Study] = [
            .taichung: .taichungTRA, .hsinchu: .hsinchuTRA, .hualien: .hualienTRA, .taitung: .taitungTRA,
            .banqiao: .banqiaoTRA, .nangang: .nangangTRA, .hsrTaoyuan: .taoyuanHSR, .hsrHsinchu: .hsinchuHSR,
            .hsrTaichung: .taichungHSR, .hsrTainan: .tainanHSR, .zuoying: .zuoyingHSR,
        ]
        for profile in Map3DStationKit.Profile.allCases {
            XCTAssertEqual(Map3DStationExteriorBatch1.study(for: profile), expected[profile], "\(profile)")
        }
        XCTAssertEqual(Set(expected.values), Set(Study.allCases))
    }

    /// The study's model (x east, z north) turned into the scene's (z
    /// south): each outline's corners where its slab is, its faces still
    /// turned out.
    func testTheSceneMeshIsTheStudyNorthToSouth() {
        for study in Study.allCases {
            for detail in [Map3DStationExteriorBatch1.LevelOfDetail.near, .far] {
                let mesh = Map3DStationExteriorBatch1.sceneMesh(for: study, detail: detail)
                XCTAssertEqual(mesh.triangleCount, Map3DStationExteriorBatch1.mesh(for: study, detail: detail).triangleCount)
                // Each outline corner (east e, north n) at (e, z = −n).
                let corners = Map3DStationExteriorBatch1.outlines(of: study).flatMap { $0 }
                let found = corners.filter { corner in
                    mesh.vertices.contains { abs($0.x - corner.0) < 0.05 && abs($0.z + corner.1) < 0.05 }
                }
                XCTAssertGreaterThanOrEqual(Float(found.count), Float(corners.count) * 0.9, "\(study) \(detail)")
                // The winding agrees with the normals.
                var agree = 0
                for t in 0..<mesh.triangleCount {
                    let v = (0..<3).map { mesh.vertices[Int(mesh.indices[t * 3 + $0])] }
                    let face = (v[1].position - v[0].position).cross(v[2].position - v[0].position)
                    if face.dot(Map3DPoint(v[0].nx, v[0].ny, v[0].nz)) >= 0 { agree += 1 }
                }
                XCTAssertGreaterThan(Float(agree), Float(mesh.triangleCount) * 0.95, "\(study) \(detail)")
            }
        }
    }

    /// A building cut through by a track: the walls stop either side of
    /// it, a roof high over it stays.
    func testTheCutLeavesTheTrackRoomAndWhatStands() {
        // A 20 m box 4 m high on the ground, a slab roof 10 m up on four
        // posts, a track along its middle.
        var kit = StationKitBuilder()
        kit.box(0, 0, 0, 20, 20, 4, Map3DPalette.concrete)
        kit.box(0, 10, 0, 20, 20, 0.4, Map3DPalette.concrete)
        for (x, z): (Float, Float) in [(-9, -9), (9, -9), (-9, 9), (9, 9)] { kit.box(x, 0, z, 0.5, 0.5, 10, Map3DPalette.concrete) }
        var room = Map3DTrainRoom()
        room.add(line: [Map3DPoint(-40, 0.3, 0), Map3DPoint(40, 0.3, 0)], half: Map3DTrainRoom.trackHalf, above: Map3DTrainRoom.trackAbove, ground: 0)
        let cut = Map3DStationExterior.carved(kit.mesh, clearOf: room, ground: 0)
        XCTAssertGreaterThan(cut.kept, 0.5)
        XCTAssertLessThan(cut.kept, 1)
        let left = cut.mesh.vertices.map(\.position)
        XCTAssertFalse(left.contains { abs($0.z) < Self.gaugeHalf && $0.y > 0.1 && $0.y < 0.3 + Self.gaugeAbove }, "nothing in the room")
        let over = (0..<cut.mesh.triangleCount).contains { t in
            let v = (0..<3).map { cut.mesh.vertices[Int(cut.mesh.indices[t * 3 + $0])].position }
            return v.allSatisfy { $0.y > 10 } && v.contains { $0.z < 0 } && v.contains { $0.z > 0 }
        }
        XCTAssertTrue(over, "the roof over the track")
        XCTAssertTrue(left.contains { $0.y > 3.9 && $0.y < 4.1 && abs($0.z) > 4 }, "the box's top either side")
        // Nothing in the way: all of it.
        let clear = Map3DStationExterior.carved(kit.mesh, clearOf: Map3DTrainRoom(), ground: 0)
        XCTAssertEqual(clear.kept, 1)
        // (Decision 1060: but the slab's underside where it lies on the
        // posts' tops, cut round them.)
        XCTAssertEqual(clear.mesh.triangleCount, Map3DStationExterior.withoutCoveredUndersides(kit.mesh).triangleCount)
        XCTAssertGreaterThanOrEqual(clear.mesh.triangleCount, kit.mesh.triangleCount)
    }

    /// The level faces of `mesh` looking down whose middle lies on a level
    /// face looking up at the same height: two faces at one depth, which
    /// flicker against each other where a cut shows them.
    static func floorsOnRoofs(_ mesh: Map3DMesh) -> [Map3DPoint] {
        func corners(_ t: Int) -> [Map3DVertex] { (0..<3).map { mesh.vertices[Int(mesh.indices[t * 3 + $0])] } }
        func level(_ v: [Map3DVertex]) -> Int32? {
            let y = Int32((v[0].y * 100).rounded())
            return v.allSatisfy { Int32(($0.y * 100).rounded()) == y } ? y : nil
        }
        var tops: [Int32: [[Map3DVertex]]] = [:], floors: [(Int32, [Map3DVertex])] = []
        for t in 0..<mesh.triangleCount {
            let v = corners(t)
            guard let y = level(v) else { continue }
            if v[0].ny > 0.9 { tops[y, default: []].append(v) } else if v[0].ny < -0.9 { floors.append((y, v)) }
        }
        var found: [Map3DPoint] = []
        for (y, v) in floors {
            let area = abs((v[1].x - v[0].x) * (v[2].z - v[0].z) - (v[1].z - v[0].z) * (v[2].x - v[0].x)) / 2
            guard area > 0.05, let over = tops[y] else { continue }
            let (x, z) = ((v[0].x + v[1].x + v[2].x) / 3, (v[0].z + v[1].z + v[2].z) / 3)
            let covered = over.contains { top in
                let signs = (0..<3).map { k -> Float in
                    let (p, q) = (top[k], top[(k + 1) % 3])
                    let length = max(hypotf(q.x - p.x, q.z - p.z), 1e-6)
                    return ((x - p.x) * (q.z - p.z) - (z - p.z) * (q.x - p.x)) / length
                }
                // A centimetre and more inside every side.
                return signs.allSatisfy { $0 > 0.01 } || signs.allSatisfy { $0 < -0.01 }
            }
            if covered { found.append(Map3DPoint(x, v[0].y, z)) }
        }
        return found
    }

    /// Decision 1060 (THSR-TAICHUNG): a storey's floor on the roof of the
    /// box it stands on is left out where the roof is, so a study cut
    /// clear of the track shows no two faces at one depth (they flickered
    /// at the Taichung High Speed Rail station, the author's 0.6.0 (155)
    /// recording); what of the floor overhangs the roof stays.
    func testAStoreysFloorOnARoofIsLeftOut() {
        // Walls 40 m by 20 m, a glass storey 40 m by 24 m on them.
        var kit = StationKitBuilder()
        kit.box(0, 0, 0, 40, 20, 4, Map3DPalette.concrete)
        kit.box(0, 4, 0, 40, 24, 3, Map3DPalette.glazing)
        XCTAssertFalse(Self.floorsOnRoofs(kit.mesh).isEmpty, "as built: the storey's floor on the walls' roof")
        func floorArea(_ mesh: Map3DMesh, at y: Float) -> Float {
            (0..<mesh.triangleCount).reduce(Float(0)) { total, t in
                let v = (0..<3).map { mesh.vertices[Int(mesh.indices[t * 3 + $0])] }
                guard v.allSatisfy({ abs($0.y - y) < 0.005 }), v[0].ny < -0.9 else { return total }
                return total + (v[1].position - v[0].position).cross(v[2].position - v[0].position).length / 2
            }
        }
        XCTAssertEqual(floorArea(kit.mesh, at: 4), 40 * 24, accuracy: 0.5)
        let without = Map3DStationExterior.withoutCoveredUndersides(kit.mesh)
        XCTAssertTrue(Self.floorsOnRoofs(without).isEmpty)
        XCTAssertEqual(floorArea(without, at: 4), 40 * 24 - 40 * 20, accuracy: 0.5, "the overhang either side stays")
        XCTAssertEqual(floorArea(without, at: 0), 40 * 20, accuracy: 0.5, "the walls' own floor, on nothing, stays")
        // Cut clear of a track across it: none in what is left either.
        var room = Map3DTrainRoom()
        room.add(line: [Map3DPoint(0, 0.3, -40), Map3DPoint(0, 0.3, 40)], half: Map3DTrainRoom.trackHalf, above: Map3DTrainRoom.trackAbove, ground: 0)
        let cut = Map3DStationExterior.carved(kit.mesh, clearOf: room, ground: 0)
        XCTAssertTrue(Self.floorsOnRoofs(cut.mesh).isEmpty)
        XCTAssertGreaterThan(cut.kept, 0.5)
        // Nothing on a roof: the mesh as it was.
        var plain = StationKitBuilder()
        plain.box(0, 0, 0, 40, 20, 4, Map3DPalette.concrete)
        let same = Map3DStationExterior.withoutCoveredUndersides(plain.mesh)
        XCTAssertEqual(same.vertices, plain.mesh.vertices)
        XCTAssertEqual(same.indices, plain.mesh.indices)
    }

    /// Decision 1060: no study, near or far, keeps a floor on a roof once
    /// it is cut; the Taichung High Speed Rail station's did as modelled.
    func testNoStudyCutKeepsAFloorOnARoof() {
        for study in Map3DExteriorStudy.allCases {
            for detail in [Map3DExteriorStudy.LevelOfDetail.near, .far] {
                var placed = Map3DMesh()
                placed.append(study.sceneMesh(detail: detail), at: Map3DPoint(0, 0, 0), forward: Map3DPoint(1, 0, 0))
                let cut = Map3DStationExterior.carved(placed, clearOf: Map3DTrainRoom(), ground: 0)
                let left = Self.floorsOnRoofs(cut.mesh)
                XCTAssertTrue(left.isEmpty, "\(study.rawValue) \(detail): \(left.count) floors on roofs, the first at \(left.first.map { "\($0)" } ?? "")")
            }
        }
        var taichung = Map3DMesh()
        taichung.append(Map3DExteriorStudy.batch1(.taichungHSR).sceneMesh(detail: .near), at: Map3DPoint(0, 0, 0), forward: Map3DPoint(1, 0, 0))
        XCTAssertFalse(Self.floorsOnRoofs(taichung).isEmpty, "as modelled: the glass storey's floor on the walls' roof")
    }

    /// Decision 625 續: a roof mostly over the track stands as its frame,
    /// ribs across the track every ``Map3DTrainRoom/frameSpacing`` metres,
    /// so the trains under it show; its area counts as left.
    func testARoofOverTheTrackIsItsFrame() {
        // A 60 m roof 12 m up, 20 m across, the track along its middle.
        var kit = StationKitBuilder()
        kit.box(0, 12, 0, 60, 20, 0.4, Map3DPalette.concrete)
        for (x, z): (Float, Float) in [(-29, -9), (29, -9), (-29, 9), (29, 9)] { kit.box(x, 0, z, 0.5, 0.5, 12, Map3DPalette.concrete) }
        var room = Map3DTrainRoom()
        room.add(line: [Map3DPoint(-80, 0.3, 0), Map3DPoint(80, 0.3, 0)], half: Map3DTrainRoom.trackHalf, above: Map3DTrainRoom.trackAbove, ground: 0)
        let cut = Map3DStationExterior.carved(kit.mesh, clearOf: room, ground: 0)
        XCTAssertEqual(cut.kept, 1, accuracy: 0.001, "a frame counts as the roof")
        // From above, the roof's top is ribs 1 m wide a spacing apart
        // (x = -16, 0, 16).
        var top: [Float: Float] = [:]
        for t in 0..<cut.mesh.triangleCount {
            let v = (0..<3).map { cut.mesh.vertices[Int(cut.mesh.indices[t * 3 + $0])].position }
            guard v.allSatisfy({ $0.y > 12.3 }) else { continue }
            let middle = ((v[0].x + v[1].x + v[2].x) / 3 / Map3DTrainRoom.frameSpacing).rounded() * Map3DTrainRoom.frameSpacing
            top[middle, default: 0] += (v[1] - v[0]).cross(v[2] - v[0]).length / 2
        }
        XCTAssertEqual(Set(top.keys), Set([-1, 0, 1].map { $0 * Map3DTrainRoom.frameSpacing }))
        for (_, area) in top { XCTAssertEqual(area, Map3DTrainRoom.frameWidth * 20, accuracy: 0.5) }
        // Decision 625, later (ZUOYING-ROOF): the ribs in the palette's
        // steel, not the roof's own colour.
        XCTAssertTrue(cut.mesh.vertices.filter { $0.y > 12.3 }.allSatisfy { $0.color == Map3DStationExterior.ribColour })
        XCTAssertEqual(Map3DStationExterior.ribColour, Map3DPalette.steel)
        // The ribs cross the track.
        XCTAssertTrue(cut.mesh.vertices.contains { $0.y > 12 && $0.z < -Map3DTrainRoom.trackHalf }
                      && cut.mesh.vertices.contains { $0.y > 12 && $0.z > Map3DTrainRoom.trackHalf })
        // Every other rib from afar.
        let far = Map3DStationExterior.carved(kit.mesh, clearOf: room, ground: 0, frameSpacing: Map3DTrainRoom.farFrameSpacing)
        XCTAssertLessThan(far.mesh.triangleCount, cut.mesh.triangleCount)
    }

    /// Decision 625 續: a building whose edge only reaches over the track
    /// (less than ``Map3DStationExterior/framedShare`` of it) is cut back
    /// to the room's side, high as it is: nothing hangs over the trains.
    func testAnEdgeOverTheTrackIsCutBack() {
        // A 30 m hall 20 m high, its edge 2 m past the track's middle.
        var kit = StationKitBuilder()
        kit.box(0, 0, -13, 30, 30, 20, Map3DPalette.concrete)
        var room = Map3DTrainRoom()
        room.add(line: [Map3DPoint(-60, 0.3, 0), Map3DPoint(60, 0.3, 0)], half: Map3DTrainRoom.trackHalf, above: Map3DTrainRoom.trackAbove, ground: 0)
        let cut = Map3DStationExterior.carved(kit.mesh, clearOf: room, ground: 0)
        XCTAssertGreaterThan(cut.kept, 0.7)
        for t in 0..<cut.mesh.triangleCount {
            let v = (0..<3).map { cut.mesh.vertices[Int(cut.mesh.indices[t * 3 + $0])].position }
            let middle = (v[0] + v[1] + v[2]) * (1 / 3)
            // Its floor under the rails may stay (the gauge's foot).
            guard middle.y > 0.1 else { continue }
            XCTAssertLessThanOrEqual(middle.z, -Map3DTrainRoom.trackHalf + 0.01, "nothing over the track")
        }
    }

    /// Decision 625 續: the cuts leave no sliver (a stray fin).
    func testASliverIsNone() {
        XCTAssertTrue(Map3DStationExterior.isSliver(Map3DPoint(0, 0, 0), Map3DPoint(10, 0, 0), Map3DPoint(5, 0.005, 0)))
        XCTAssertTrue(Map3DStationExterior.isSliver(Map3DPoint(0, 0, 0), Map3DPoint(10, 0, 0), Map3DPoint(20, 0, 0)))
        XCTAssertFalse(Map3DStationExterior.isSliver(Map3DPoint(0, 0, 0), Map3DPoint(10, 0, 0), Map3DPoint(5, 0.05, 0)))
    }

    /// On a map of nowhere, and on a real map far from them, none stands.
    func testNoneOffTheRealStations() throws {
        XCTAssertTrue(Map3DScene(world: GameWorld.newGame()).stationExteriors.isEmpty)
        // Kenting, far from all of them.
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 21.95, longitudeDegrees: 120.78)))
        XCTAssertTrue(Map3DScene(world: world).stationExteriors.isEmpty)
    }

    // MARK: - With the real data

    /// Each study stands once, where OpenStreetMap has it, with most of it
    /// left and within the triangles a landmark may have, on its ground.
    func testEachStandsWhereOpenStreetMapHasIt() async throws {
        for study in Study.allCases {
            let (_, built) = try await Self.built(round: study)
            let stood = built.builder.state.exteriors.stationExteriors.filter { $0.station == .batch1(study) }
            XCTAssertEqual(stood.count, 1, "\(study) stands once")
            guard let exterior = stood.first else { continue }
            XCTAssertNotNil(built.exteriors[.batch1(study)])
            // Its origin where the frame puts OSM's, to the centimetre;
            // the study's own corners are OSM's metres round it.
            let origin = Map3DStationExteriorBatch1.origin(of: study)
            let place = built.frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
            let expected = built.builder.point(x: place.x, y: place.y, height: 0)
            XCTAssertEqual(exterior.origin.x, expected.x, accuracy: 0.01, "\(study)")
            XCTAssertEqual(exterior.origin.z, expected.z, accuracy: 0.01, "\(study)")
            XCTAssertGreaterThanOrEqual(exterior.kept.near, Map3DScene.Builder.exteriorLeast, "\(study)")
            // Decision 946: Hualien's study carries the studio's welcome
            // canopy (8,656 and 2,368 triangles) besides its seven ways.
            // Decision 1174: Taichung's carries the studio's 2016 station
            // (4,268 and 1,552) beside the 1917 one (decision 945, continued); cut
            // clear of the track it is 8,607 and 3,747.
            let large = study == .hualienTRA ? (12_000, 4_000) : study == .taichungTRA ? (10_000, 4_000) : (8_000, 3_000)
            XCTAssertLessThanOrEqual(exterior.near.triangleCount, large.0, "\(study) near")
            XCTAssertLessThanOrEqual(exterior.far.triangleCount, large.1, "\(study) far")
            let lowest = exterior.near.vertices.map(\.y).min() ?? 0
            XCTAssertGreaterThanOrEqual(lowest, exterior.origin.y - 0.01, "\(study)")
        }
    }

    /// No part of a study is in the building gauge (``gaugeHalf``) of any
    /// track drawn, the player's or a real line's, nor over any platform;
    /// under a viaduct, nothing between the ground and its rails.
    func testClearOfTheTrackAndThePlatforms() async throws {
        for study in Study.allCases {
            let (_, built) = try await Self.built(round: study)
            guard let exterior = built.builder.state.exteriors.stationExteriors.first(where: { $0.station == .batch1(study) }) else { continue }
            XCTAssertEqual(Self.inTheGauge(exterior.near, built.builder, ground: exterior.origin.y), 0, "\(study) near")
            XCTAssertEqual(Self.inTheGauge(exterior.far, built.builder, ground: exterior.origin.y), 0, "\(study) far")
        }
    }

    /// Decision 625 續: each study as it stands is lit at night (its glass
    /// the landmarks' curtain glass, windows lit after dark), in its own
    /// colours (not paled with the city's, so it reads solid), opaque,
    /// and with no sliver left by the cuts.
    func testLitAtNightInItsOwnColoursWithoutSlivers() async throws {
        for study in Study.allCases {
            let (_, built) = try await Self.built(round: study)
            guard let exterior = built.builder.state.exteriors.stationExteriors.first(where: { $0.station == .batch1(study) }) else { continue }
            let chunks = built.builder.chunks(), key = built.builder.key(of: exterior.origin)
            for (detail, mesh) in [("near", exterior.near), ("far", exterior.far)] {
                XCTAssertGreaterThan(mesh.vertices.filter { $0.layer == Map3DVertex.curtainGlass }.count, 12, "\(study) \(detail): lit at night")
                // Every colour of it reaches its chunk as it is.
                let chunk = try XCTUnwrap(chunks.first { $0.column == key.column && $0.row == key.row })
                let drawn = Set((detail == "near" ? chunk.mesh : chunk.far).vertices.map(\.color))
                XCTAssertTrue(Set(mesh.vertices.map(\.color)).isSubset(of: drawn), "\(study) \(detail): its own colours")
                XCTAssertTrue(mesh.vertices.allSatisfy { $0.color >> 24 == 0xFF }, "\(study) \(detail): opaque")
                let slivers = (0..<mesh.triangleCount).filter { t in
                    let v = (0..<3).map { mesh.vertices[Int(mesh.indices[t * 3 + $0])].position }
                    return Map3DStationExterior.isSliver(v[0], v[1], v[2])
                }
                XCTAssertEqual(slivers.count, 0, "\(study) \(detail): slivers")
            }
        }
    }

    /// Decision 625 續: with the demo's real lines laid round HSR Taoyuan
    /// (as its screenshot has them), the study leaves the airport line's
    /// A18 platforms open to the sky: nothing over them at any height but
    /// a frame's ribs (the A18 concourse's floor, over the line, is one).
    func testTheA18PlatformsAreOpen() async throws {
        let (session, view) = try DemoRealLinesTrackReportTests.game(at: "桃園", in: "thsr_sched", half: 3_000)
        _ = await session.layDemoRealLines(in: view)
        let built = try Self.built(round: .taoyuanHSR, in: session.world, heights: session.heights, railways: session.railways)
        let exterior = try XCTUnwrap(built.builder.state.exteriors.stationExteriors.first { $0.station == .batch1(.taoyuanHSR) })
        let platforms = built.builder.state.platforms.laidPlatforms.filter { platform in platform.line.contains { exterior.covers($0, margin: 30) } }
        XCTAssertFalse(platforms.isEmpty, "A18's platforms beside the study")
        XCTAssertEqual(Self.inTheGauge(exterior.near, built.builder, ground: exterior.origin.y), 0)
        var over = 0
        for t in 0..<exterior.near.triangleCount {
            let v = (0..<3).map { exterior.near.vertices[Int(exterior.near.indices[t * 3 + $0])].position }
            let p = (v[0] + v[1] + v[2]) * (1 / 3)
            for platform in platforms {
                for (a, b) in zip(platform.line, platform.line.dropFirst()) {
                    guard let along = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized else { continue }
                    let right = along.cross(.up)
                    let (pa, pb) = (a + right * platform.offset, b + right * platform.offset)
                    let ab = Map3DPoint(pb.x - pa.x, 0, pb.z - pa.z), ap = Map3DPoint(p.x - pa.x, 0, p.z - pa.z)
                    let share = ab.dot(ap) / max(ab.dot(ab), 1e-6)
                    guard share > 0, share < 1, (ap - ab * share).length < platform.width / 2, p.y > pa.y else { continue }
                    // Off the frame's ribs (``Map3DTrainRoom/frame``), give or
                    // take half a rib (the platform's line and the track's
                    // are not quite parallel).
                    let rib = along.dot(p) / Map3DTrainRoom.frameSpacing
                    let off = abs(rib - rib.rounded()) * Map3DTrainRoom.frameSpacing
                    if off > Map3DTrainRoom.frameWidth { over += 1 }
                }
            }
        }
        XCTAssertEqual(over, 0, "nothing over A18's platforms but ribs")
    }

    /// Decision 625 續: the HSR Taichung screenshot
    /// (`WebsiteScreenshotTests.shootStationExterior`, its
    /// `exteriorTaichungHSR` place, 24.11248, 120.61598) looks at the
    /// middle of the station's platforms, not at the study's origin by the
    /// high-rises.
    func testTheHSRTaichungScreenshotLooksAtItsPlatforms() async throws {
        let (world, built) = try await Self.built(round: .taichungHSR)
        let exterior = try XCTUnwrap(built.builder.state.exteriors.stationExteriors.first { $0.station == .batch1(.taichungHSR) })
        let points = world.railwaySnapshot().platforms
            .filter { platform in platform.points.contains { exterior.covers(built.builder.point($0), margin: Map3DScene.Builder.exteriorCovers) } }
            .flatMap(\.points)
        XCTAssertFalse(points.isEmpty)
        let x = points.reduce(0.0) { $0 + Double($1.x) } / Double(points.count)
        let y = points.reduce(0.0) { $0 + Double($1.y) } / Double(points.count)
        let shot = built.frame.worldPosition(latitude: 24.11248, longitude: 120.61598)
        let apart = Double(hypot(shot.x - x, shot.y - y)) / Double(WorldCoordinate.unitsPerMetre)
        XCTAssertLessThan(apart, 20, "the screenshot's place is the platforms' middle")
    }

    /// How many corners and middles of `mesh`'s triangles are in a track's
    /// gauge or over a platform of `builder`'s.
    static func inTheGauge(_ mesh: Map3DMesh, _ builder: Map3DScene.Builder, ground: Float) -> Int {
        var points: [Map3DPoint] = []
        for t in 0..<mesh.triangleCount {
            let v = (0..<3).map { mesh.vertices[Int(mesh.indices[t * 3 + $0])].position }
            points += v
            points.append((v[0] + v[1] + v[2]) * (1 / 3))
        }
        guard !points.isEmpty else { return 0 }
        let minX = points.map(\.x).min()! - 10, maxX = points.map(\.x).max()! + 10
        let minZ = points.map(\.z).min()! - 10, maxZ = points.map(\.z).max()! + 10
        func near(_ a: Map3DPoint, _ b: Map3DPoint) -> Bool {
            max(a.x, b.x) > minX && min(a.x, b.x) < maxX && max(a.z, b.z) > minZ && min(a.z, b.z) < maxZ
        }
        var hits = 0
        let lines = builder.state.track.trackLines.filter { $0.kind != .tunnel }.map(\.points) + builder.state.realTrains.realTrackLines
        for line in lines {
            for (a, b) in zip(line, line.dropFirst()) where near(a, b) {
                let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z)
                for p in points {
                    let ap = Map3DPoint(p.x - a.x, 0, p.z - a.z)
                    let share = min(max(ab.dot(ap) / max(ab.dot(ab), 1e-6), 0), 1)
                    guard (ap - ab * share).length < gaugeHalf else { continue }
                    let rails = a.y + (b.y - a.y) * share
                    let from = rails - ground > Map3DTrainRoom.raised ? ground + 1.2 : rails - 0.2
                    if p.y > from && p.y < rails + gaugeAbove { hits += 1 }
                }
            }
        }
        for platform in builder.state.platforms.laidPlatforms where platform.structure != .tunnel {
            for (a, b) in zip(platform.line, platform.line.dropFirst()) where near(a, b) {
                guard let along = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized else { continue }
                // Its middle `offset` to the line's right, as the scene lays it.
                let right = along.cross(.up)
                let (pa, pb) = (a + right * platform.offset, b + right * platform.offset)
                let ab = Map3DPoint(pb.x - pa.x, 0, pb.z - pa.z)
                for p in points {
                    let ap = Map3DPoint(p.x - pa.x, 0, p.z - pa.z)
                    let share = min(max(ab.dot(ap) / max(ab.dot(ab), 1e-6), 0), 1)
                    guard (ap - ab * share).length < platform.width / 2 else { continue }
                    let top = pa.y + (pb.y - pa.y) * share + Map3DScene.Builder.platformHeight
                    if p.y > top + 0.1 && p.y < top + platformAbove { hits += 1 }
                }
            }
        }
        return hits
    }

    /// REVIEW-L20 P2-1: a studied station among buildings the far view
    /// thins (decision 709) is drawn whole at every level. It is added to
    /// its chunk's far mesh after the buildings were put in the order of
    /// their size; before, any level past 0 (from some 2.3 km out) drew
    /// none of it.
    func testDrawnFromTheFarthestAmongThinnedBuildings() async throws {
        let (_, built) = try await Self.built(round: .taichungHSR)
        var builder = built.builder
        let exterior = try XCTUnwrap(builder.state.exteriors.stationExteriors.first { $0.station == .batch1(.taichungHSR) })
        let key = builder.key(of: exterior.origin)
        // A small building beside it, as the base map's footprints are
        // kept: a part of the far mesh, of a class the far view leaves out.
        var house = Map3DMesh()
        let o = exterior.origin
        house.addQuad(Map3DPoint(o.x + 200, o.y + 6, o.z), Map3DPoint(o.x + 200, o.y + 6, o.z + 8), Map3DPoint(o.x + 208, o.y + 6, o.z + 8),
                      Map3DPoint(o.x + 208, o.y + 6, o.z), color: 0xFF80_8080)
        let first = builder.farMeshes[key]?.indices.count ?? 0
        builder.farMeshes[key, default: Map3DMesh()].append(house)
        builder.farParts[key, default: []].append(Map3DFarDetail.Part(first: first, count: house.indices.count, rank: Map3DFarDetail.rank(size: 8)))
        let chunk = try XCTUnwrap(builder.chunks().first { $0.column == key.column && $0.row == key.row })
        XCTAssertLessThan(chunk.farIndexCount(at: Map3DFarDetail.always), chunk.far.indices.count, "the house is left out from afar")
        // The station's vertices are the far mesh's last.
        let own = UInt32(chunk.far.vertices.count - exterior.far.vertices.count)
        XCTAssertGreaterThan(exterior.far.indices.count, 0)
        for level in 0..<Map3DFarDetail.ranks {
            let drawn = chunk.far.indices.prefix(chunk.farIndexCount(at: level)).filter { $0 >= own }.count
            XCTAssertEqual(drawn, exterior.far.indices.count, "level \(level)")
        }
        XCTAssertEqual(chunk.farLevels[Map3DFarDetail.always].far, chunk.farIndexCount(at: Map3DFarDetail.always))
    }

    /// Where a study stands, it is the one building: the station kit
    /// builds none of its own on it, and a real building's footprint
    /// there is not drawn.
    func testTheOneBuildingThere() async throws {
        for study in Study.allCases {
            var (_, built) = try await Self.built(round: study)
            guard let exterior = built.builder.state.exteriors.stationExteriors.first(where: { $0.station == .batch1(study) }) else { continue }
            let studied = exterior.outlines.map(Map3DStationExterior.rectangle(round:))
            for footprint in built.builder.state.stations.houseFootprints where !studied.contains(footprint) {
                let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
                for corner in footprint + [middle] {
                    XCTAssertFalse(exterior.covers(corner, margin: 0), "\(study): the kit's building on it")
                }
            }
            // A 10 m real building at each outline's middle.
            let m = Map3DScene.Builder.metre
            let buildings = exterior.outlines.map { outline -> Map3DFootprints.Building in
                let middle = outline.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(outline.count))
                let x = built.builder.originX + Double(middle.x) * m, y = built.builder.originY + Double(middle.z) * m
                return Map3DFootprints.Building(storeys: 3, storeysFrom: .guess, use: 431,
                                                rings: [[(x, y), (x, y + 10 * m), (x + 10 * m, y + 10 * m), (x + 10 * m, y)]])
            }
            let cells = built.exteriors[.batch1(study)] ?? []
            built.builder.target = .near
            let standing = built.builder.addFootprints(Map3DFootprints(buildings: buildings), clearOf: built.stations.union(cells), takenBy: [])
            XCTAssertTrue(standing.isEmpty, "\(study): a real building drawn on it")
        }
    }

    /// Review L14-7: a study whose origin is where the scene draws no
    /// chunk (``Map3DScene/Builder/studyRegion``) is drawn nowhere, so the
    /// station it would stand for draws its own building or entrances,
    /// not nothing.
    func testAStationWhoseStudyIsDrawnNowhereDrawsItsOwn() async throws {
        let (world, heights, railways) = try await Self.world(round: .banqiaoTRA)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let (region, _, _) = Self.region(round: .banqiaoTRA, frame: frame)
        let plain = try Self.built(round: .banqiaoTRA, in: world, heights: heights, railways: railways, studies: region)
        XCTAssertTrue(plain.builder.state.exteriors.stationExteriors.contains { $0.station == .batch1(.banqiaoTRA) })
        // The same, the study's origin outside where studies are drawn.
        let east = WorldRegion(minX: region.maxX, minY: region.minY, maxX: region.maxX + 1, maxY: region.maxY)
        let without = try Self.built(round: .banqiaoTRA, in: world, heights: heights, railways: railways, studies: east)
        // Decision 722: the kit's building is in the look already, apart
        // from the chunk's near mesh.
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } + builder.state.stations.houseTriangleCount }
        XCTAssertGreaterThan(triangles(without.builder), triangles(plain.builder), "the station's own building or entrances")
        XCTAssertTrue(without.stations.isSuperset(of: plain.stations))
    }

    /// An expanded station a study stands for keeps its wings, beside the
    /// study and clear of the track.
    func testAnExpandedStationKeepsItsWings() async throws {
        let (world, heights, railways) = try await Self.world(round: .banqiaoTRA)
        let plain = try Self.built(round: .banqiaoTRA, in: world, heights: heights, railways: railways)
        let study = try XCTUnwrap(plain.builder.state.exteriors.stationExteriors.first { $0.station == .batch1(.banqiaoTRA) })
        let snapshot = world.railwaySnapshot()
        let within = snapshot.platforms.filter { platform in
            platform.points.contains { study.covers(plain.builder.point($0), margin: Map3DScene.Builder.exteriorCovers) }
        }
        let id = try XCTUnwrap(within.first?.platform.station)
        // Expanded as a save would have it (a day of passengers enough
        // to expand it would take minutes here).
        let name = try XCTUnwrap(world.station(id: id)?.name)
        var tree = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        var stations = try XCTUnwrap(tree["stations"] as? [[String: Any]])
        let index = try XCTUnwrap(stations.firstIndex { $0["name"] as? String == name })
        stations[index]["expansion"] = StationExpansion.hall.rawValue
        tree["stations"] = stations
        let expanded = try JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: tree))
        XCTAssertEqual(expanded.station(id: id)?.expansion, .hall)
        let grown = try Self.built(round: .banqiaoTRA, in: expanded, heights: heights, railways: railways)
        func triangles(_ builder: Map3DScene.Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        XCTAssertGreaterThan(triangles(grown.builder), triangles(plain.builder))
        XCTAssertTrue(grown.stations.isStrictSuperset(of: plain.stations))
        // The wings alone: what they add to the plain scene's meshes.
        var alone = plain.builder
        let before = alone.nearMeshes
        let taken = alone.addExpansionWings(.hall, beside: .batch1(.banqiaoTRA), frame: plain.frame, snapshot: snapshot)
        XCTAssertFalse(taken.isEmpty)
        var wings = Map3DMesh()
        for (key, mesh) in alone.nearMeshes {
            let from = (before[key]?.indices.count ?? 0)
            guard mesh.indices.count > from else { continue }
            wings.append(Map3DMesh(vertices: mesh.vertices, indices: Array(mesh.indices[from...])), at: Map3DPoint(0, 0, 0), forward: Map3DPoint(1, 0, 0))
        }
        XCTAssertGreaterThan(wings.triangleCount, 0)
        XCTAssertEqual(Self.inTheGauge(wings, plain.builder, ground: study.origin.y), 0, "the wings clear of the track")
    }

    /// For the session's own look: what stands round each, how much of it
    /// and how long it takes. `STATION_EXTERIOR_REPORT=1` only.
    func testReportWhatStands() async throws {
        guard ProcessInfo.processInfo.environment["STATION_EXTERIOR_REPORT"] == "1" else { throw XCTSkip("report") }
        let only = ProcessInfo.processInfo.environment["STATION_EXTERIOR_ONLY"]
        for study in Study.allCases where only == nil || only == study.rawValue {
            let started = Date()
            let (world, heights, railways) = try await Self.world(round: study)
            let scene = try Self.scene(round: study, in: world, heights: heights, railways: railways)
            let stood = scene.stationExteriors.map {
                "\($0.station.rawValue) near \($0.kept.near) far \($0.kept.far) tris \($0.near.triangleCount)/\($0.far.triangleCount)"
            }
            let full = (Map3DStationExteriorBatch1.mesh(for: study, detail: .near).triangleCount,
                        Map3DStationExteriorBatch1.mesh(for: study, detail: .far).triangleCount)
            print("EXTERIOR \(study.rawValue): stations \(world.stations.count) stood \(stood) full \(full) in \(Int(Date().timeIntervalSince(started))) s")
        }
    }
}
