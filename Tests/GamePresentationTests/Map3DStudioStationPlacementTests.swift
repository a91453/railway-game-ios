import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1756: where the local studio's stations stand on the real map,
/// against OpenStreetMap's own station buildings.
///
/// A studio station has no place of its own. Most are the kit's building,
/// stood beside the middle of the station's laid platforms
/// (``StationKitBuilder/studioStation(_:back:far:)``), so they are as near
/// the real building as the platforms' middle is. Chiayi's and Tainan's
/// are not: decision 665's exterior studies stand them on OpenStreetMap's
/// outlines of the real buildings (``StationKitBuilder/chiayi1933(_:)``,
/// ``StationKitBuilder/tainan1936(_:)``), and the kit draws none there.
/// The audit that asked for this ticket took Chiayi's for the kit's and
/// reckoned it 89 m up the line from the real building; these tests hold
/// what the scene does: Chiayi's model on OSM way 286891391, Tainan's on
/// relation 6477070, each whole, clear of the track, and the one
/// building there.
///
/// The real buildings are `tools/station-alignment/data/taiwan.json`'s
/// (© OpenStreetMap contributors, ODbL 1.0), the neighbours the app's own
/// `taiwan_buildings.pmtiles`.
///
/// `STUDIO_STATION_PLACEMENT_REPORT=1` prints, for every studio station,
/// where its building stands in the game and how far that is from
/// OpenStreetMap's station buildings (skipped without it; some minutes):
///
///     STUDIO_STATION_PLACEMENT_REPORT=1 swift test --skip-build --filter Map3DStudioStationPlacementTests/testReport
@MainActor
final class Map3DStudioStationPlacementTests: XCTestCase {
    typealias MapTests = Map3DStationExteriorBatch2MapTests
    typealias Batch2 = Map3DStationExteriorBatch2.Station
    typealias Builder = Map3DScene.Builder

    // MARK: - The scene

    struct Scene {
        var builder: Builder
        let frame: RealWorldFrame
        let world: GameWorld
        /// The cells the track, the stations and the studies clear.
        let cleared: Set<Map3DScene.ChunkKey>
        /// The cells the real building footprints avoid (``Map3DSceneAssembly``'s
        /// `realClear`: station cells without `outlineOnlyCells`), so outlined
        /// station houses suppress real footprints only through `underRailway`.
        let realClear: Set<Map3DScene.ChunkKey>

        /// A place of the real world in the scene, on level ground.
        func point(latitude: Double, longitude: Double) -> Map3DPoint {
            let place = frame.worldPosition(latitude: latitude, longitude: longitude)
            return builder.point(x: place.x, y: place.y, height: 0)
        }

        /// The track drawn on the ground or raised: the player's, and the
        /// real lines' not yet bought.
        var openTrack: [[Map3DPoint]] {
            var lines = builder.state.realTrains.realTrackLines
            for alignment in world.railwaySnapshot().edges {
                for span in alignment.edge.sectionSpans where span.end > span.start && span.kind != .tunnel {
                    lines.append(builder.sample(alignment.geometry, from: span.start, to: span.end).map { builder.point($0) })
                }
            }
            return lines
        }
    }

    /// What the scene does 900 m each way round a place up to its
    /// stations, in its order
    /// (``Map3DStationExteriorBatch2MapTests/built(round:in:studies:)``),
    /// keeping the cells the studies clear.
    static func scene(latitude: Double, longitude: Double, in session: GameSession) throws -> Scene {
        let world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let middle = frame.worldPosition(latitude: latitude, longitude: longitude)
        let reach = 900 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: middle.x - reach, minY: middle.y - reach, maxX: middle.x + reach, maxY: middle.y + reach)
        var builder = Builder(originX: middle.x.rounded(), originY: middle.y.rounded(), region: region, world: world, heights: session.heights)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        var cleared = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        let realTrains = Map3DScene.realTrains(world: world, railways: session.railways, snapshot: snapshot, builder: &builder)
        builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
        builder.addViaducts()
        for cells in builder.addStationExteriors(snapshot, frame: frame).values { cleared.formUnion(cells) }
        let stationCells = builder.addStations(snapshot, frame: frame, shops: false)
        cleared.formUnion(stationCells)
        let realClear = stationCells.subtracting(builder.state.stations.outlineOnlyCells)
        builder.indexTrackOutline()
        return Scene(builder: builder, frame: frame, world: world, cleared: cleared, realClear: realClear)
    }

    /// The demo's game at a real station, its real lines laid 4 km each
    /// way when `laid` (a line not on sale is laid only so).
    static func demo(at name: String, in system: String, laid: Bool) async throws -> GameSession {
        let (session, view) = try DemoRealLinesTrackReportTests.game(at: name, in: system, half: 4_000)
        if laid { _ = await session.layDemoRealLines(in: view) }
        return session
    }

    // MARK: - Geometry, across the ground

    /// A rectangle's middle, its two sides' directions and half lengths.
    struct Box {
        let centre: Map3DPoint
        let long: Map3DPoint, short: Map3DPoint
        let halfLong: Float, halfShort: Float

        var corners: [Map3DPoint] {
            [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { centre + long * (Float($0.0) * halfLong) + short * (Float($0.1) * halfShort) }
        }
    }

    /// The smallest rectangle round `points` with a side along `axis`.
    static func box(round points: [Map3DPoint], along axis: Map3DPoint) -> Box {
        let long = Map3DPoint(axis.x, 0, axis.z).normalized ?? Map3DPoint(1, 0, 0), short = Map3DPoint(-long.z, 0, long.x)
        let u = points.map { $0.x * long.x + $0.z * long.z }, v = points.map { $0.x * short.x + $0.z * short.z }
        let (u0, u1, v0, v1) = (u.min() ?? 0, u.max() ?? 0, v.min() ?? 0, v.max() ?? 0)
        let centre = long * ((u0 + u1) / 2) + short * ((v0 + v1) / 2)
        return Box(centre: centre, long: long, short: short, halfLong: (u1 - u0) / 2, halfShort: (v1 - v0) / 2)
    }

    /// The smallest rectangle round an outline with a side along one of
    /// its own (``Map3DStationExterior/rectangle(round:)``), its long
    /// side first.
    static func box(round outline: [Map3DPoint]) -> Box {
        let corners = Map3DStationExterior.rectangle(round: outline)
        guard corners.count == 4 else { return box(round: outline, along: Map3DPoint(1, 0, 0)) }
        let a = corners[1] - corners[0], b = corners[2] - corners[1]
        return box(round: outline, along: a.length >= b.length ? a : b)
    }

    static func flat(_ p: Map3DPoint) -> Map3DPoint { Map3DPoint(p.x, 0, p.z) }

    /// How far `p` is from the line `line`, across the ground.
    static func distance(from p: Map3DPoint, to line: [Map3DPoint]) -> Float {
        var nearest = Float.infinity
        for (a, b) in zip(line, line.dropFirst()) {
            let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), ap = Map3DPoint(p.x - a.x, 0, p.z - a.z)
            let share = min(max(ab.dot(ap) / max(ab.dot(ab), 1e-6), 0), 1)
            nearest = min(nearest, (ap - ab * share).length)
        }
        return nearest
    }

    /// Whether two simple outlines overlap: a corner of either inside the
    /// other, or two of their sides crossing.
    static func overlap(_ a: [Map3DPoint], _ b: [Map3DPoint]) -> Bool {
        if a.contains(where: { Map3DStationExterior.distance(from: $0, to: b) == 0 }) { return true }
        if b.contains(where: { Map3DStationExterior.distance(from: $0, to: a) == 0 }) { return true }
        for (i, p) in a.enumerated() {
            for (j, q) in b.enumerated() where StationOutline.cross(p, a[(i + 1) % a.count], q, b[(j + 1) % b.count]) { return true }
        }
        return false
    }

    // MARK: - OpenStreetMap's station buildings

    static let osm = Result { try StationAlignmentReportTests.osm("taiwan") }

    /// The outline of OpenStreetMap's building `id` in `scene`.
    static func outline(of id: String, in scene: Scene) throws -> [Map3DPoint] {
        let building = try XCTUnwrap(try osm.get().buildings.first { $0.id == id }, id)
        var ring = try XCTUnwrap(building.rings?.first, id).map { scene.point(latitude: $0[0], longitude: $0[1]) }
        if let first = ring.first, let last = ring.last, ring.count > 3, (first - last).length < 0.01 { ring.removeLast() }
        return ring
    }

    /// The app's own real buildings whose middles are within `reach`
    /// metres of `centre` and which the scene would draw: none of their
    /// corners on a cell the railway cleared, and not under the track or a
    /// station's outline (``Map3DScene/Builder/addFootprints(_:clearOf:takenBy:)``).
    static func neighbours(of centre: Map3DPoint, within reach: Float, in scene: Scene) throws -> [[Map3DPoint]] {
        let tiles = try FootprintTiles(data: Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap/taiwan_buildings.pmtiles"),
                                                  options: .alwaysMapped))
        let builder = scene.builder
        let metre = Builder.metre, cell = Double(Land.cellLength)
        let x = builder.originX + Double(centre.x) * metre, y = builder.originY + Double(centre.z) * metre, r = Double(reach) * metre
        let region = WorldRegion(minX: x - r, minY: y - r, maxX: x + r, maxY: y + r)
        return Map3DFootprints(tiles: tiles, frame: scene.frame, region: region).buildings.compactMap { building in
            guard let outline = building.rings.first, outline.count >= 3 else { return nil }
            let cleared = outline.contains { scene.cleared.contains(Map3DScene.ChunkKey(column: Int(($0.x / cell).rounded(.down)), row: Int(($0.y / cell).rounded(.down)))) }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            return cleared || builder.underRailway(ring) ? nil : ring
        }
    }

    // MARK: - A study's model

    struct Stood {
        let exterior: Map3DStationExterior
        /// The model's corners that stand (over half a metre up), on the
        /// ground: the study's outline lies lower and is not the model.
        let body: [Map3DPoint]
        /// OpenStreetMap's outline of the real building, and the
        /// smallest rectangle round it.
        let real: [Map3DPoint]
        let realBox: Box
        /// The smallest rectangle round the model along the real one's sides.
        let box: Box
    }

    /// `study`'s model as it stands in `scene`, beside the real building
    /// `id`. Tainan's study draws the underground station's entrance
    /// too, 60 m east: only what stands within 12 m of the real outline
    /// is the old station.
    static func stood(_ study: Batch2, real id: String, in scene: Scene) throws -> Stood {
        let exterior = try XCTUnwrap(scene.builder.state.exteriors.stationExteriors.first { $0.station == .batch2(study) }, "\(study) stands")
        let real = try outline(of: id, in: scene)
        let body = exterior.near.vertices.map(\.position).filter { $0.y - exterior.origin.y > 0.5 }.map(flat)
            .filter { Map3DStationExterior.distance(from: $0, to: real) < 12 }
        XCTAssertFalse(body.isEmpty, "\(study)")
        let realBox = box(round: real)
        return Stood(exterior: exterior, body: body, real: real, realBox: realBox, box: box(round: body, along: realBox.long))
    }

    // MARK: - Chiayi

    /// Chiayi's 1933 station stands on OpenStreetMap's outline of it (way
    /// 286891391), not beside the middle of the platforms 92 m up the
    /// line: its middle inside the outline and within 15 m of the
    /// outline's (the ticket's allowance; it is under 5 m), its long side
    /// the outline's, and all of it within 5 m of the outline. With the
    /// line through Chiayi laid as without.
    func testChiayisStationStandsOnItsRealOutline() async throws {
        for laid in [false, true] {
            let session = try await Self.demo(at: "嘉義", in: "tra_sched", laid: laid)
            let origin = Map3DExteriorStudy.batch2(.chiayi).origin
            let scene = try Self.scene(latitude: origin.latitude, longitude: origin.longitude, in: session)
            let stood = try Self.stood(.chiayi, real: "w286891391", in: scene)
            let label = laid ? "laid" : "not laid"
            // Whole: nothing of it cut away for the track.
            XCTAssertEqual(stood.exterior.kept.near, 1, accuracy: 0.001, label)
            XCTAssertEqual(stood.exterior.kept.far, 1, accuracy: 0.001, label)
            // On the real outline.
            let off = stood.box.centre - stood.realBox.centre
            XCTAssertLessThanOrEqual(off.length, 15, "\(label): \(off.length) m from the real building's middle")
            XCTAssertLessThan(off.length, 5, label)
            XCTAssertLessThan(abs(off.dot(stood.realBox.long)), 3, "\(label): along the line")
            XCTAssertEqual(Map3DStationExterior.distance(from: stood.box.centre, to: stood.real), 0, "\(label): its middle inside the outline")
            XCTAssertEqual(stood.box.halfLong * 2, 64.7, accuracy: 0.5, label)
            XCTAssertEqual(stood.box.halfLong, stood.realBox.halfLong, accuracy: 1, label)
            // Its front canopy's corners are the farthest out, 4.7 m.
            let farthest = stood.body.map { Map3DStationExterior.distance(from: $0, to: stood.real) }.max() ?? .infinity
            XCTAssertLessThan(farthest, 5, "\(label): its farthest corner from the outline")
            // The station's own point, the platforms' middle, is 80 m and
            // more up the line: the kit's place, where it does not stand.
            let station = scene.point(latitude: 23.479916, longitude: 120.441569)
            XCTAssertGreaterThan((stood.box.centre - station).length, 80, label)
        }
    }

    /// Clear of the track, and the one building there: no corner of it
    /// within the structure gauge of any track drawn, the real lines' and
    /// the laid; the station laid at Chiayi draws no building of the
    /// kit's (it would stand beside the platforms' middle, up the line);
    /// and no real building the scene draws overlaps it.
    func testChiayisStationIsClearOfTheTrackAndItsNeighbours() async throws {
        let session = try await Self.demo(at: "嘉義", in: "tra_sched", laid: true)
        let origin = Map3DExteriorStudy.batch2(.chiayi).origin
        let scene = try Self.scene(latitude: origin.latitude, longitude: origin.longitude, in: session)
        let stood = try Self.stood(.chiayi, real: "w286891391", in: scene)
        let track = scene.openTrack
        XCTAssertFalse(track.isEmpty)
        let nearest = stood.body.map { corner in track.map { Self.distance(from: corner, to: $0) }.min() ?? .infinity }.min() ?? .infinity
        XCTAssertGreaterThanOrEqual(nearest, Map3DStationExteriorsTests.gaugeHalf, "its nearest corner \(nearest) m from a track's middle")
        XCTAssertLessThan(nearest, 20, "beside platform 1, as the real one")
        // The laid station is the study's, and draws none of its own.
        XCTAssertFalse(scene.world.stations.isEmpty)
        XCTAssertFalse(scene.builder.state.stations.studiedStations.isEmpty)
        let studied = stood.exterior.outlines.map(Map3DStationExterior.rectangle(round:))
        let station = scene.point(latitude: 23.479916, longitude: 120.441569)
        for footprint in scene.builder.state.stations.houseFootprints where !studied.contains(footprint) {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertGreaterThan((Self.flat(middle) - Self.flat(station)).length, 150, "a second building at Chiayi")
            XCTAssertFalse(Self.overlap(footprint.map(Self.flat), stood.box.corners), "a building of the kit's on it")
        }
        // No real building drawn on it.
        let neighbours = try Self.neighbours(of: stood.box.centre, within: 250, in: scene)
        XCTAssertGreaterThan(neighbours.count, 20, "the town round the station")
        for ring in neighbours {
            XCTAssertFalse(Self.overlap(ring, stood.box.corners), "a real building on it at \(ring[0])")
        }
    }

    // MARK: - Tainan

    /// Tainan's 1936 station stands on OpenStreetMap's relation 6477070
    /// (the old building with platform 1's canopy behind it): its middle
    /// inside the outline, all of it within 8 m of it (its porch stands
    /// out of the west face), whole. The line's new track is under the ground
    /// there, so no track on the ground comes within the gauge of it.
    func testTainansOldStationStandsOnItsRealOutlineClearOfTheTrack() async throws {
        for laid in [false, true] {
            let session = try await Self.demo(at: "臺南", in: "tra_sched", laid: laid)
            let origin = Map3DExteriorStudy.batch2(.tainan).origin
            let scene = try Self.scene(latitude: origin.latitude, longitude: origin.longitude, in: session)
            let stood = try Self.stood(.tainan, real: "r6477070", in: scene)
            let label = laid ? "laid" : "not laid"
            XCTAssertGreaterThanOrEqual(stood.exterior.kept.near, 0.999, label)
            XCTAssertEqual(stood.box.halfLong * 2, 51.0, accuracy: 0.5, label)
            XCTAssertEqual(Map3DStationExterior.distance(from: stood.box.centre, to: stood.real), 0, "\(label): its middle inside the outline")
            // Its porch's canopy stands out of the west face, 7.7 m.
            let farthest = stood.body.map { Map3DStationExterior.distance(from: $0, to: stood.real) }.max() ?? .infinity
            XCTAssertLessThan(farthest, 8, "\(label): its farthest corner from the outline")
            let track = scene.openTrack
            let nearest = stood.body.map { corner in track.map { Self.distance(from: corner, to: $0) }.min() ?? .infinity }.min() ?? .infinity
            XCTAssertGreaterThanOrEqual(nearest, Map3DStationExteriorsTests.gaugeHalf, "\(label): \(nearest) m from a track on the ground")
        }
    }

    /// The app's own real buildings drawn within `reach` metres of `centre`
    /// under `Map3DSceneAssembly`'s `realClear` + `underRailway` rules
    /// (``Map3DScene/Builder/addFootprints(_:clearOf:takenBy:)``).
    static func drawnRealBuildings(of centre: Map3DPoint, within reach: Float, in scene: Scene,
                                   tiles: FootprintTiles) -> [[Map3DPoint]] {
        let builder = scene.builder
        let metre = Builder.metre, cell = Double(Land.cellLength)
        let x = builder.originX + Double(centre.x) * metre, y = builder.originY + Double(centre.z) * metre, r = Double(reach) * metre
        let region = WorldRegion(minX: x - r, minY: y - r, maxX: x + r, maxY: y + r)
        return Map3DFootprints(tiles: tiles, frame: scene.frame, region: region).buildings.compactMap { building in
            guard let outline = building.rings.first, outline.count >= 3 else { return nil }
            let cleared = outline.contains { scene.realClear.contains(Map3DScene.ChunkKey(column: Int(($0.x / cell).rounded(.down)), row: Int(($0.y / cell).rounded(.down)))) }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            return cleared || builder.underRailway(ring) ? nil : ring
        }
    }

    // MARK: - Decision 1772: seven Taiwan studio stations aligned to their real building side

    /// The seven Taiwan kit-placed studio stations whose side of the tracks
    /// is anchored to their OpenStreetMap station building (decision 1772).
    static let realSideAlignedStations: [(station: Map3DStudioStation, osmID: String)] = [
        (.fenglin, "w509776363"),
        (.fangliao, "w101917176"),
        (.shuili, "w1004986902"),
        (.fuli, "w747024863"),
        (.guangfu, "w1434068725"),
        (.chishang, "w299297063"),
        (.yuli, "w646361636"),
    ]

    /// The kit house footprint nearest `station` in `scene`, its bounding box,
    /// and the laid platform axis there. Uses `stationFronts` (the actual
    /// placed buildings) rather than `houseFootprints`, which may also contain
    /// extra excluded real-station footprints or freight yards.
    static func kitHouse(near station: Map3DPoint, in scene: Scene) throws -> (corners: [Map3DPoint], box: Box, along: Map3DPoint, across: Map3DPoint) {
        let front = try XCTUnwrap(
            scene.builder.state.stations.stationFronts.min { (Self.flat($0.centre) - station).length < (Self.flat($1.centre) - station).length },
            "no kit house near station"
        )
        XCTAssertLessThan((Self.flat(front.centre) - station).length, Float(Map3DStationKit.realReach))
        let right = front.forward.cross(.up)
        let corners = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map {
            Self.flat(front.centre + front.forward * (Float($0.0) * front.depth) + right * (Float($0.1) * front.wide))
        }
        let box = Self.box(round: corners, along: corners[3] - corners[0])
        let platforms = scene.builder.state.platforms.laidPlatforms.compactMap { Map3DStreetLife.Path($0.line) }
        let nearest = try XCTUnwrap(platforms.map { $0.at($0.length / 2) }.min { ($0.point - station).length < ($1.point - station).length })
        let axis = Self.flat(nearest.along).normalized ?? box.long
        let across = Map3DPoint(-axis.z, 0, axis.x)
        return (corners, box, axis, across)
    }

    /// Decision 1772: each of the seven aligned Taiwan studio stations stands
    /// on the same side of the laid tracks as its OpenStreetMap building
    /// (`taiwan.json`), within 25 m of the real building's centre, clear of
    /// every track by at least the structure gauge half-width (2.2 m), and
    /// suppresses the real station footprint via `stationOutlines` (2.8 m
    /// margin) so no duplicate base-map building is drawn underneath it.
    /// When both South-Link and Pingtung lines widen Fangliao to six platforms,
    /// Fangliao still stays on the real south-west side, clear of all tracks,
    /// with the real station building suppressed by `underRailway`.
    func testSevenTaiwanStudioStationsStandOnTheirRealBuildingSideClearOfTrack() throws {
        let lines: Set<String> = ["tra:JIJI", RealBranchLine.taitungLine, RealBranchLine.southLinkLine]
        let (session, _) = try Map3DPlacementAuditTests.game(.taiwan, start: 0, buying: lines, owned: [])
        let tiles = try FootprintTiles(
            data: Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap/taiwan_buildings.pmtiles"),
                       options: .alwaysMapped)
        )
        for (own, osmID) in Self.realSideAlignedStations {
            let real = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == own.rawValue }, "\(own)")
            let scene = try Self.scene(latitude: real.latitude, longitude: real.longitude, in: session)
            let station = scene.point(latitude: real.latitude, longitude: real.longitude)
            let placed = try Self.kitHouse(near: station, in: scene)
            let realOutline = try Self.outline(of: osmID, in: scene)
            let realBox = Self.box(round: realOutline)

            let modelAcross = (placed.box.centre - station).dot(placed.across)
            let realAcross = (realBox.centre - station).dot(placed.across)
            XCTAssertGreaterThan(modelAcross * realAcross, 0, "\(own.name): model across \(modelAcross) vs real \(realAcross)")

            let centreDistance = (placed.box.centre - realBox.centre).length
            XCTAssertLessThanOrEqual(centreDistance, 25, "\(own.name): centre \(centreDistance) m from OSM \(osmID)")

            let track = scene.openTrack
            XCTAssertFalse(track.isEmpty, own.name)
            let nearestTrack = placed.box.corners.map { corner in
                track.map { Self.distance(from: corner, to: $0) }.min() ?? .infinity
            }.min() ?? .infinity
            XCTAssertGreaterThanOrEqual(nearestTrack, Map3DStationExteriorsTests.gaugeHalf,
                                        "\(own.name): nearest corner \(nearestTrack) m from track centre")

            let coveredByOutline = scene.builder.state.stations.stationOutlines.contains { $0.overlaps(realOutline) }
            XCTAssertTrue(coveredByOutline, "\(own.name): OSM \(osmID) must be covered by stationOutlines (2.8 m margin)")
            XCTAssertTrue(scene.builder.underRailway(realOutline), "\(own.name): OSM \(osmID) must be suppressed by underRailway")

            let drawn = Self.drawnRealBuildings(of: placed.box.centre, within: 150, in: scene, tiles: tiles)
            for ring in drawn {
                XCTAssertFalse(Self.overlap(ring, placed.corners), "\(own.name): drawn real building overlaps studio house")
                XCTAssertFalse(Self.overlap(ring, realOutline), "\(own.name): drawn real building overlaps OSM station \(osmID)")
            }
        }

        // Wide six-platform interchange at Fangliao (South-Link + Pingtung):
        // catalog-relative side selection keeps Fangliao on the real south-west
        // side rather than flipping back north-east when the longest platform
        // lies further south-west than the real station building.
        let pingtungBundle = try XCTUnwrap(session.realLineBundles.first { bundle in
            bundle.lines.contains { $0.id == RealBranchLine.pingtungLine }
        })
        XCTAssertTrue(session.acquireRealLines(session.realLineBundleOffer(for: pingtungBundle)))
        let fangliao = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == Map3DStudioStation.fangliao.rawValue })
        let wideScene = try Self.scene(latitude: fangliao.latitude, longitude: fangliao.longitude, in: session)
        let fangliaoPoint = wideScene.point(latitude: fangliao.latitude, longitude: fangliao.longitude)
        let widePlaced = try Self.kitHouse(near: fangliaoPoint, in: wideScene)
        let fangliaoReal = try Self.outline(of: "w101917176", in: wideScene)
        let fangliaoRealBox = Self.box(round: fangliaoReal)
        XCTAssertGreaterThan((widePlaced.box.centre - fangliaoPoint).dot(widePlaced.across)
                             * (fangliaoRealBox.centre - fangliaoPoint).dot(widePlaced.across),
                             0, "Fangliao (6 platforms) stays on the real south-west side")
        let wideNearest = widePlaced.box.corners.map { corner in
            wideScene.openTrack.map { Self.distance(from: corner, to: $0) }.min() ?? .infinity
        }.min() ?? .infinity
        XCTAssertGreaterThanOrEqual(wideNearest, Map3DStationExteriorsTests.gaugeHalf, "Fangliao (6 platforms) clear of tracks")
        XCTAssertTrue(wideScene.builder.underRailway(fangliaoReal), "Fangliao (6 platforms) suppresses real station footprint")
    }

    /// Decision 1772: when a freight facility is built at Chishang, the
    /// freight yard stands on the opposite side of the tracks from the
    /// real-side station house and does not overlap the house's footprint.
    func testChishangFreightYardStandsOppositeTheRealSideStationHouse() throws {
        let (session, _) = try Map3DPlacementAuditTests.game(.taiwan, start: 0, buying: [RealBranchLine.taitungLine], owned: [])
        let chishang = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == Map3DStudioStation.chishang.rawValue })
        let chishangGame = try XCTUnwrap(session.world.stations.first { $0.name == "池上" }, "Chishang station on Taitung Line")
        try session.world.buildFreightFacility(at: chishangGame.id)

        let scene = try Self.scene(latitude: chishang.latitude, longitude: chishang.longitude, in: session)
        let station = scene.point(latitude: chishang.latitude, longitude: chishang.longitude)
        let houseFront = try XCTUnwrap(
            scene.builder.state.stations.stationFronts.min { ($0.centre - station).length < ($1.centre - station).length }
        )
        let yard = try XCTUnwrap(scene.builder.state.freight.freightYardPlaces.first { $0.station == chishangGame.id })
        let realOutline = try Self.outline(of: "w299297063", in: scene)
        let realBox = Self.box(round: realOutline)

        let platforms = scene.builder.state.platforms.laidPlatforms.compactMap { Map3DStreetLife.Path($0.line) }
        let nearest = try XCTUnwrap(platforms.map { $0.at($0.length / 2) }.min { ($0.point - station).length < ($1.point - station).length })
        let axis = Self.flat(nearest.along).normalized ?? Map3DPoint(1, 0, 0)
        let across = Map3DPoint(-axis.z, 0, axis.x)

        let houseAcross = (Self.flat(houseFront.centre) - station).dot(across)
        let realAcross = (realBox.centre - station).dot(across)
        let yardAcross = (Self.flat(yard.centre) - station).dot(across)
        XCTAssertGreaterThan(houseAcross * realAcross, 0, "Chishang house stands on the real south-east side")
        XCTAssertLessThan(houseAcross * yardAcross, 0, "Chishang freight yard stands on the opposite north-west side")
        XCTAssertLessThan(houseFront.forward.dot(yard.forward), -0.9, "freight yard faces away from the station house")

        let houseCorners = Map3DMesh.footprint(centre: Self.flat(houseFront.centre), forward: houseFront.forward,
                                               length: houseFront.depth, width: houseFront.wide).map(Self.flat)
        let yardCorners = Map3DMesh.footprint(centre: Self.flat(yard.centre), forward: yard.forward,
                                              length: Map3DFreightYard.depth, width: Map3DFreightYard.length).map(Self.flat)
        XCTAssertFalse(Self.overlap(houseCorners, yardCorners), "freight yard must not overlap the station house footprint")
    }

    /// The six remaining Taiwan kit-placed studio stations aligned in
    /// decision 1779 (Group B: shop-street suppression, multi-outline
    /// exclusion, along-track alignment, and landmark forecourt/plinth).
    static let groupBRealSideAlignedStations: [(station: Map3DStudioStation, osmID: String)] = [
        (.neiwan, "w211932597"),
        (.ershui, "w541688316"),
        (.ruifang, "w193622251"),
        (.taimali, "w547476105"),
        (.dawu, "w369606389"),
        (.baoan, "w440499083"),
    ]

    /// All 13 Taiwan kit-placed studio stations aligned to their real
    /// OpenStreetMap building side (decisions 1772 and 1779).
    static var allRealSideAlignedStations: [(station: Map3DStudioStation, osmID: String)] {
        realSideAlignedStations + groupBRealSideAlignedStations
    }

    /// Scene builder including real base-map roads (`taiwan.pmtiles`), station
    /// shop streets, forecourt bushes and forecourt animals so overlap checks
    /// against drawn real buildings match the live 3D map.
    static func sceneWithForecourt(latitude: Double, longitude: Double, in session: GameSession,
                                   baseMapTiles: BaseMapTiles) throws -> Scene {
        let world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let middle = frame.worldPosition(latitude: latitude, longitude: longitude)
        let reach = 900 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: middle.x - reach, minY: middle.y - reach, maxX: middle.x + reach, maxY: middle.y + reach)
        var builder = Builder(originX: middle.x.rounded(), originY: middle.y.rounded(), region: region, world: world, heights: session.heights)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: false)
        _ = builder.addBaseMap(Map3DBaseMap(tiles: baseMapTiles, frame: frame, region: region,
                                            originX: middle.x.rounded(), originY: middle.y.rounded()))
        var cleared = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        let realTrains = Map3DScene.realTrains(world: world, railways: session.railways, snapshot: snapshot, builder: &builder)
        builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
        builder.addViaducts()
        for cells in builder.addStationExteriors(snapshot, frame: frame).values { cleared.formUnion(cells) }
        let stationCells = builder.addStations(snapshot, frame: frame, shops: false)
        cleared.formUnion(stationCells)
        let realClear = stationCells.subtracting(builder.state.stations.outlineOnlyCells)
        builder.indexTrackOutline()
        builder.addShopStreets()
        builder.addStationBushes()
        builder.addStationAnimals()
        return Scene(builder: builder, frame: frame, world: world, cleared: cleared, realClear: realClear)
    }

    /// The footprints of every forecourt bush clump placed for `front`
    /// (matching ``Map3DScene/Builder/addStationBushes()``).
    static func placedStationBushFootprints(for front: (centre: Map3DPoint, forward: Map3DPoint, depth: Float, wide: Float),
                                            in builder: Builder) -> [[Map3DPoint]] {
        let right = front.forward.cross(.up), entrance = front.centre + front.forward * (front.depth / 2 + 4)
        var footprints: [[Map3DPoint]] = []
        for out in [front.wide / 2 - 1.5, -(front.wide / 2 - 1.5), front.wide / 2 + 4, -(front.wide / 2 + 4)] {
            let spot = entrance + right * out
            let footprint = [(-1.7, -1.7), (1.7, -1.7), (1.7, 1.7), (-1.7, 1.7)].map {
                spot + front.forward * Float($0.0) + right * Float($0.1)
            }
            if builder.isClear(footprint, facing: front.forward) {
                footprints.append(footprint.map(Self.flat))
            }
        }
        return footprints
    }

    /// The footprints of the two 3 m forecourt animal squares when clear
    /// (matching ``Map3DScene/Builder/addStationAnimals()``).
    static func placedStationAnimalFootprints(for front: (centre: Map3DPoint, forward: Map3DPoint, depth: Float, wide: Float),
                                              in builder: Builder) -> [[Map3DPoint]] {
        let right = front.forward.cross(.up), entrance = front.centre + front.forward * (front.depth / 2 + 7)
        let out = max(front.wide / 4, 3)
        let footprints = [out, -out].map { across -> [Map3DPoint] in
            let spot = entrance + right * across
            return [(-1.5, -1.5), (1.5, -1.5), (1.5, 1.5), (-1.5, 1.5)].map {
                spot + front.forward * Float($0.0) + right * Float($0.1)
            }
        }
        guard footprints.allSatisfy({ builder.isClear($0, facing: front.forward) }) else { return [] }
        return footprints.map { $0.map(Self.flat) }
    }

    /// Decision 1779: Group B Taiwan studio stations on bought lines (Neiwan,
    /// Ershui, Ruifang across Yilan/Pingxi/Shen'ao combinations, Taimali, Dawu)
    /// stand on their real OpenStreetMap building side, keep every corner at
    /// least 2.2 m clear of every open track (including unbought background
    /// West Coast tracks at Ershui), suppress every real station outline
    /// (including Ershui's second way `497078920` and Dawu's downhill way
    /// `369606389`), align Ruifang along-track within 15 m of its 1954 front
    /// station while restoring its rear station outline, and never overlap
    /// shops or forecourt bushes onto drawn residential buildings at Neiwan
    /// or Ershui.
    func testGroupBFiveBoughtTaiwanStationsAlignToRealSideAndAvoidBaseMapConflicts() throws {
        let baseTiles = try BaseMapTiles(
            data: Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap/taiwan.pmtiles"),
                       options: .alwaysMapped)
        )
        let fpTiles = try FootprintTiles(
            data: Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap/taiwan_buildings.pmtiles"),
                       options: .alwaysMapped)
        )
        let initialLines: Set<String> = ["tra:NEIWAN", "tra:JIJI", RealBranchLine.southLinkLine, RealBranchLine.yilanLine]
        let (session, _) = try Map3DPlacementAuditTests.game(.taiwan, start: 0, buying: initialLines, owned: [])

        func verify(_ own: Map3DStudioStation, osmIDs: [String], checkForecourtClearOfBuildings: Bool,
                    maxAlongDiff: Float? = nil, restoredRearOSMID: String? = nil,
                    requireBackgroundTrackWithin: Float? = nil, label: String) throws {
            let real = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == own.rawValue }, label)
            let scene = try Self.sceneWithForecourt(latitude: real.latitude, longitude: real.longitude,
                                                    in: session, baseMapTiles: baseTiles)
            let station = scene.point(latitude: real.latitude, longitude: real.longitude)
            let placed = try Self.kitHouse(near: station, in: scene)
            let front = try XCTUnwrap(
                scene.builder.state.stations.stationFronts.min { (Self.flat($0.centre) - station).length < (Self.flat($1.centre) - station).length },
                label
            )

            let track = scene.openTrack
            XCTAssertFalse(track.isEmpty, label)
            if let bgReach = requireBackgroundTrackWithin {
                let bgNearest = scene.builder.state.realTrains.realTrackLines.map { Self.distance(from: station, to: $0) }.min() ?? .infinity
                XCTAssertLessThan(bgNearest, bgReach, "\(label): expected unbought background trunk track within \(bgReach) m")
            }
            let nearestTrack = placed.box.corners.map { corner in
                track.map { Self.distance(from: corner, to: $0) }.min() ?? .infinity
            }.min() ?? .infinity
            XCTAssertGreaterThanOrEqual(nearestTrack, Map3DStationExteriorsTests.gaugeHalf,
                                        "\(label): nearest corner \(nearestTrack) m from track centre")

            let drawn = Self.drawnRealBuildings(of: placed.box.centre, within: 150, in: scene, tiles: fpTiles)
            for ring in drawn {
                XCTAssertFalse(Self.overlap(ring, placed.corners), "\(label): drawn real building overlaps studio house")
            }

            let modelAcross = (placed.box.centre - station).dot(placed.across)
            for (index, osmID) in osmIDs.enumerated() {
                let realOutline = try Self.outline(of: osmID, in: scene)
                let realBox = Self.box(round: realOutline)
                let realAcross = (realBox.centre - station).dot(placed.across)
                XCTAssertGreaterThan(modelAcross * realAcross, 0,
                                     "\(label) \(osmID): model across \(modelAcross) vs real \(realAcross)")
                if index == 0, let maxAlongDiff {
                    let alongDiff = abs((placed.box.centre - realBox.centre).dot(placed.along))
                    XCTAssertLessThanOrEqual(alongDiff, maxAlongDiff,
                                             "\(label) \(osmID): along-track offset \(alongDiff) m exceeds \(maxAlongDiff) m")
                }
                let covered = scene.builder.state.stations.stationOutlines.contains { $0.overlaps(realOutline) }
                XCTAssertTrue(covered, "\(label) \(osmID): must be covered by stationOutlines")
                XCTAssertTrue(scene.builder.underRailway(realOutline), "\(label) \(osmID): must be suppressed by underRailway")
                for ring in drawn {
                    XCTAssertFalse(Self.overlap(ring, realOutline), "\(label): drawn real building overlaps OSM station \(osmID)")
                }
            }

            if let rearID = restoredRearOSMID {
                let rearOutline = try Self.outline(of: rearID, in: scene)
                XCTAssertFalse(scene.builder.state.stations.stationOutlines.contains { $0.overlaps(rearOutline) },
                               "\(label): rear station \(rearID) should not be covered by stationOutlines")
                if !scene.builder.onTrack(rearOutline) {
                    XCTAssertFalse(scene.builder.underRailway(rearOutline),
                                   "\(label): rear station \(rearID) should be restored as a normal base-map building")
                    XCTAssertTrue(drawn.contains { Self.overlap($0, rearOutline) },
                                  "\(label): rear station \(rearID) should appear in drawn base-map buildings")
                }
            }

            if checkForecourtClearOfBuildings {
                if own.suppressesShopStreet {
                    XCTAssertTrue(scene.builder.state.shops.shopFootprints.isEmpty,
                                  "\(label): shop street must be suppressed beside mapped residential houses")
                }
                for shop in scene.builder.state.shops.shopFootprints {
                    let flatShop = shop.map(Self.flat)
                    for ring in drawn {
                        XCTAssertFalse(Self.overlap(ring, flatShop), "\(label): shop footprint overlaps drawn real building")
                    }
                }
                let bushes = Self.placedStationBushFootprints(for: (front.centre, front.forward, front.depth, front.wide),
                                                              in: scene.builder)
                for bush in bushes {
                    for ring in drawn {
                        XCTAssertFalse(Self.overlap(ring, bush), "\(label): station bush overlaps drawn real building")
                    }
                }
                let animals = Self.placedStationAnimalFootprints(for: (front.centre, front.forward, front.depth, front.wide),
                                                                 in: scene.builder)
                for square in animals {
                    for ring in drawn {
                        XCTAssertFalse(Self.overlap(ring, square), "\(label): station forecourt animals overlap drawn real building")
                    }
                }
            }
        }

        try verify(.neiwan, osmIDs: ["w211932597"], checkForecourtClearOfBuildings: true, label: "neiwan")
        try verify(.ershui, osmIDs: ["w541688316", "w497078920"], checkForecourtClearOfBuildings: true,
                   requireBackgroundTrackWithin: 200, label: "ershui-jiji")
        try verify(.taimali, osmIDs: ["w547476105"], checkForecourtClearOfBuildings: true, label: "taimali")
        try verify(.dawu, osmIDs: ["w369606389"], checkForecourtClearOfBuildings: true, label: "dawu")
        try verify(.ruifang, osmIDs: ["w193622251"], checkForecourtClearOfBuildings: true,
                   maxAlongDiff: 15, restoredRearOSMID: "w256116915", label: "ruifang-yilan")

        // Acquire Pingxi and Shen'ao lines onto the same Taiwan session to verify
        // Ruifang across the two-line and three-line interchange combinations.
        for lineID in ["tra:PINGXI", "tra:SHENAO"] {
            if let bundle = session.realLineBundles.first(where: { b in b.lines.contains { $0.id == lineID } }) {
                XCTAssertTrue(session.acquireRealLines(session.realLineBundleOffer(for: bundle)), "acquire \(lineID)")
            }
            try verify(.ruifang, osmIDs: ["w193622251"], checkForecourtClearOfBuildings: false,
                       maxAlongDiff: 15, restoredRearOSMID: "w256116915", label: "ruifang+\(lineID)")
        }

        // Canonical bundle purchase order for all three Ruifang lines
        // (Pingxi/Shen'ao + Yilan): front station aligns within 15 m and rear
        // station is completely restored as a drawn base-map building.
        let (rfAll3, _) = try Map3DPlacementAuditTests.game(.taiwan, start: 0,
                                                           buying: [RealBranchLine.yilanLine, "tra:PINGXI", "tra:SHENAO"],
                                                           owned: [])
        let rfReal = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == Map3DStudioStation.ruifang.rawValue })
        let rfScene = try Self.sceneWithForecourt(latitude: rfReal.latitude, longitude: rfReal.longitude,
                                                  in: rfAll3, baseMapTiles: baseTiles)
        let rfStation = rfScene.point(latitude: rfReal.latitude, longitude: rfReal.longitude)
        let rfPlaced = try Self.kitHouse(near: rfStation, in: rfScene)
        let rfFrontOutline = try Self.outline(of: "w193622251", in: rfScene)
        let rfRearOutline = try Self.outline(of: "w256116915", in: rfScene)
        let rfFrontBox = Self.box(round: rfFrontOutline)
        XCTAssertGreaterThan((rfPlaced.box.centre - rfStation).dot(rfPlaced.across)
                             * (rfFrontBox.centre - rfStation).dot(rfPlaced.across), 0, "ruifang-all3 same side")
        XCTAssertLessThanOrEqual(abs((rfPlaced.box.centre - rfFrontBox.centre).dot(rfPlaced.along)), 15,
                                 "ruifang-all3 aligned along-track within 15 m")
        let rfNearest = rfPlaced.box.corners.map { c in
            rfScene.openTrack.map { Self.distance(from: c, to: $0) }.min() ?? .infinity
        }.min() ?? .infinity
        XCTAssertGreaterThanOrEqual(rfNearest, Map3DStationExteriorsTests.gaugeHalf, "ruifang-all3 clear of tracks")
        XCTAssertTrue(rfScene.builder.state.stations.stationOutlines.contains { $0.overlaps(rfFrontOutline) })
        XCTAssertTrue(rfScene.builder.underRailway(rfFrontOutline))
        XCTAssertFalse(rfScene.builder.underRailway(rfRearOutline), "ruifang-all3 restores rear station outline")
        let rfDrawn = Self.drawnRealBuildings(of: rfPlaced.box.centre, within: 150, in: rfScene, tiles: fpTiles)
        XCTAssertTrue(rfDrawn.contains { Self.overlap($0, rfRearOutline) }, "ruifang-all3 draws rear station building")
        for ring in rfDrawn {
            XCTAssertFalse(Self.overlap(ring, rfPlaced.corners), "ruifang-all3: drawn real building overlaps studio house")
            XCTAssertFalse(Self.overlap(ring, rfFrontOutline), "ruifang-all3: drawn real building overlaps front station")
        }
    }

    /// Decision 1779: Bao'an in the demo world stands on its real south-west
    /// side with its kit forecourt and recalculated plinth, keeps every corner
    /// clear of tracks (≥ 2.2 m), suppresses its track-adjacent OSM outline
    /// (`w440499083`), and has no shops or forecourt props overlapping drawn
    /// real buildings.
    func testBaoanDemoWorldStandsOnRealSideWithForecourtAndPlinthClearOfTrack() async throws {
        let baseTiles = try BaseMapTiles(
            data: Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap/taiwan.pmtiles"),
                       options: .alwaysMapped)
        )
        let fpTiles = try FootprintTiles(
            data: Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap/taiwan_buildings.pmtiles"),
                       options: .alwaysMapped)
        )
        let session = try await Self.demo(at: "保安", in: "tra_sched", laid: true)
        let real = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == Map3DStudioStation.baoan.rawValue })
        var scene = try Self.sceneWithForecourt(latitude: real.latitude, longitude: real.longitude,
                                                in: session, baseMapTiles: baseTiles)
        let station = scene.point(latitude: real.latitude, longitude: real.longitude)
        let placed = try Self.kitHouse(near: station, in: scene)
        let front = try XCTUnwrap(
            scene.builder.state.stations.stationFronts.min { (Self.flat($0.centre) - station).length < (Self.flat($1.centre) - station).length }
        )

        // Full kit forecourt envelope is retained on the real south-west side.
        XCTAssertGreaterThan(front.wide, 25, "Bao'an retains kit forecourt width")
        XCTAssertGreaterThan(front.depth, 18, "Bao'an retains kit forecourt depth")

        let realOutline = try Self.outline(of: "w440499083", in: scene)
        let realBox = Self.box(round: realOutline)
        let modelAcross = (placed.box.centre - station).dot(placed.across)
        let realAcross = (realBox.centre - station).dot(placed.across)
        XCTAssertGreaterThan(modelAcross * realAcross, 0, "Bao'an stands on the real south-west side")

        let track = scene.openTrack
        XCTAssertFalse(track.isEmpty)
        let nearestTrack = placed.box.corners.map { corner in
            track.map { Self.distance(from: corner, to: $0) }.min() ?? .infinity
        }.min() ?? .infinity
        XCTAssertGreaterThanOrEqual(nearestTrack, Map3DStationExteriorsTests.gaugeHalf,
                                    "Bao'an forecourt corner \(nearestTrack) m from track centre")

        // Plinth is recalculated for the new south-west ground range.
        let back = front.centre - front.forward * (front.depth / 2)
        let groundRange = scene.builder.drawnGroundRange(foot: back, forward: front.forward, depth: front.depth, wide: front.wide)
        XCTAssertEqual(front.centre.y, groundRange.upperBound, accuracy: 0.05, "Bao'an sits on highest ground under its SW forecourt")
        let houseVerts = scene.builder.ownColourNear.values.flatMap(\.vertices)
        XCTAssertFalse(houseVerts.isEmpty)
        XCTAssertLessThanOrEqual(houseVerts.map(\.y).min() ?? .infinity, groundRange.lowerBound + 0.01,
                                 "Bao'an plinth reaches down to lowest ground under its SW forecourt")

        // OSM station building is suppressed and never redrawn underneath.
        XCTAssertTrue(scene.builder.state.stations.stationOutlines.contains { $0.overlaps(realOutline) })
        XCTAssertTrue(scene.builder.underRailway(realOutline))
        let drawn = Self.drawnRealBuildings(of: placed.box.centre, within: 150, in: scene, tiles: fpTiles)
        for ring in drawn {
            XCTAssertFalse(Self.overlap(ring, placed.corners), "drawn real building overlaps Bao'an forecourt")
            XCTAssertFalse(Self.overlap(ring, realOutline), "drawn real building overlaps OSM Bao'an station")
        }
        XCTAssertTrue(scene.builder.state.shops.shopFootprints.isEmpty, "Bao'an is a landmark and places no shop street")
        for bush in Self.placedStationBushFootprints(for: (front.centre, front.forward, front.depth, front.wide), in: scene.builder) {
            for ring in drawn {
                XCTAssertFalse(Self.overlap(ring, bush), "Bao'an station bush overlaps drawn real building")
            }
        }
        for square in Self.placedStationAnimalFootprints(for: (front.centre, front.forward, front.depth, front.wide), in: scene.builder) {
            for ring in drawn {
                XCTAssertFalse(Self.overlap(ring, square), "Bao'an forecourt animals overlap drawn real building")
            }
        }
    }

    /// Decisions 1772 & 1779: `realHouseCoordinate` covers all 13 aligned
    /// Taiwan stations (each point inside its `taiwan.json` OSM outline);
    /// excluded real station footprints cover their target OSM outlines;
    /// side selection and Ruifang's along-track alignment are invariant when
    /// track direction reverses and safely fall back when a track blocks the
    /// preferred site.
    func testRealHouseSideIsDirectionInvariantAndFallsBackWhenBlocked() throws {
        let configured = Set(Map3DStudioStation.allCases.filter { $0.realHouseCoordinate != nil })
        XCTAssertEqual(configured, Set(Self.allRealSideAlignedStations.map(\.station)))

        // Each configured coordinate lies inside its OSM building outline.
        let osmBuildings = try Self.osm.get().buildings
        for (own, osmID) in Self.allRealSideAlignedStations {
            let coord = try XCTUnwrap(own.realHouseCoordinate, own.name)
            let building = try XCTUnwrap(osmBuildings.first { $0.id == osmID }, osmID)
            let ring = try XCTUnwrap(building.rings?.first, osmID)
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: coord.latitude, longitudeDegrees: coord.longitude))
            let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newGame(anchor: anchor)))
            let pts = ring.map { p -> Map3DPoint in
                let wp = frame.worldPosition(latitude: p[0], longitude: p[1])
                return Map3DPoint(Float(wp.x / Builder.metre), 0, Float(wp.y / Builder.metre))
            }
            let targetWp = frame.worldPosition(latitude: coord.latitude, longitude: coord.longitude)
            let targetPt = Map3DPoint(Float(targetWp.x / Builder.metre), 0, Float(targetWp.y / Builder.metre))
            XCTAssertEqual(Map3DStationExterior.distance(from: targetPt, to: pts), 0,
                           "\(own.name): realHouseCoordinate should sit inside OSM \(osmID)")
        }

        // Direction invariance and blocked-side fallback at Fenglin.
        let fenglin = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == Map3DStudioStation.fenglin.rawValue })
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: fenglin.latitude, longitudeDegrees: fenglin.longitude))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: fenglin.latitude, longitude: fenglin.longitude)
        let reach = 400 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
        let axisNNE = Map3DPoint(0.4226, 0, -0.9063) // ~25° NNE along Taitung Line at Fenglin

        func placeFenglin(reversed: Bool, blockRealSide: Bool) throws -> Map3DPoint {
            var builder = Builder(originX: at.x.rounded(), originY: at.y.rounded(), region: region, world: world)
            let along = reversed ? -axisNNE : axisNNE
            let line = [along * (-80), along * 80]
            let stationID = StationID(rawValue: 1)
            builder.state.platforms.laidPlatforms = [
                Builder.LaidPlatform(station: stationID, line: line, offset: -3.2, width: 3.2, structure: .surface),
                Builder.LaidPlatform(station: stationID, line: line, offset: 3.2, width: 3.2, structure: .surface),
            ]
            builder.state.track.trackLines = [(points: line, kind: .surface)]
            if blockRealSide {
                // Place a parallel blocking track 14 m to ESE (outside the 5 m clear step
                // from the platform edge, directly inside the 12 m building footprint).
                let ese = Map3DPoint(-axisNNE.z, 0, axisNNE.x)
                let blocking = stride(from: Float(-80), through: 80, by: 4).map { axisNNE * $0 + ese * 14 }
                builder.state.track.trackLines.append((points: blocking, kind: .surface))
            }
            _ = builder.addStations(world.railwaySnapshot(), frame: frame, shops: false)
            let front = try XCTUnwrap(builder.state.stations.stationFronts.first, "reversed=\(reversed), block=\(blockRealSide)")
            return front.forward
        }

        let forwardNormal = try placeFenglin(reversed: false, blockRealSide: false)
        let forwardReversed = try placeFenglin(reversed: true, blockRealSide: false)
        let targetCoord = try XCTUnwrap(Map3DStudioStation.fenglin.realHouseCoordinate)
        let targetWp = frame.worldPosition(latitude: targetCoord.latitude, longitude: targetCoord.longitude)
        let expectedDir = Map3DPoint(Float((targetWp.x - at.x) / Builder.metre), 0, Float((targetWp.y - at.y) / Builder.metre)).normalized!

        XCTAssertGreaterThan(forwardNormal.dot(expectedDir), 0.9, "normal direction faces real ESE building side")
        XCTAssertGreaterThan(forwardReversed.dot(expectedDir), 0.9, "reversed direction still faces real ESE building side")
        XCTAssertGreaterThan(forwardNormal.dot(forwardReversed), 0.99, "side selection is direction-invariant")

        let forwardBlocked = try placeFenglin(reversed: false, blockRealSide: true)
        XCTAssertLessThan(forwardBlocked.dot(expectedDir), -0.9, "blocked real side safely falls back to the clear opposite side")

        // Along-track alignment direction invariance and near-track fallback at Ruifang.
        let ruifang = try XCTUnwrap(Map3DStationKit.stations.first { $0.id == Map3DStudioStation.ruifang.rawValue })
        let rfAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: ruifang.latitude, longitudeDegrees: ruifang.longitude))
        let rfWorld = GameWorld.newGame(anchor: rfAnchor)
        let rfFrame = try XCTUnwrap(RealWorldFrame(world: rfWorld))
        let rfAt = rfFrame.worldPosition(latitude: ruifang.latitude, longitude: ruifang.longitude)
        let rfRegion = WorldRegion(minX: rfAt.x - reach, minY: rfAt.y - reach, maxX: rfAt.x + reach, maxY: rfAt.y + reach)
        let axisESE = Map3DPoint(0.9781, 0, 0.2079) // ~102° ESE along Yilan Line at Ruifang
        let rfTargetCoord = try XCTUnwrap(Map3DStudioStation.ruifang.realHouseCoordinate)
        let rfTargetWp = rfFrame.worldPosition(latitude: rfTargetCoord.latitude, longitude: rfTargetCoord.longitude)
        let rfTarget = Map3DPoint(Float((rfTargetWp.x - rfAt.x) / Builder.metre), 0, Float((rfTargetWp.y - rfAt.y) / Builder.metre))
        let rfSouth = Map3DPoint(-axisESE.z, 0, axisESE.x)

        func placeRuifang(reversed: Bool, blockAligned: Bool) throws -> (centre: Map3DPoint, forward: Map3DPoint) {
            var builder = Builder(originX: rfAt.x.rounded(), originY: rfAt.y.rounded(), region: rfRegion, world: rfWorld)
            let along = reversed ? -axisESE : axisESE
            let line = [along * (-100), along * 100]
            let stationID = StationID(rawValue: 2)
            builder.state.platforms.laidPlatforms = [
                Builder.LaidPlatform(station: stationID, line: line, offset: -3.2, width: 3.2, structure: .surface),
                Builder.LaidPlatform(station: stationID, line: line, offset: 3.2, width: 3.2, structure: .surface),
            ]
            builder.state.track.trackLines = [(points: line, kind: .surface)]
            if blockAligned {
                // Background real track crossing right through the aligned -28 m site
                // (but clear of the unshifted 0 m site) forces fallback to unshifted south.
                let spur = [axisESE * (-45) + rfSouth * 14, axisESE * (-18) + rfSouth * 14]
                builder.state.realTrains.realTrackLines = [spur]
            }
            _ = builder.addStations(rfWorld.railwaySnapshot(), frame: rfFrame, shops: false)
            let front = try XCTUnwrap(builder.state.stations.stationFronts.first)
            return (Self.flat(front.centre), front.forward)
        }

        let rfNormal = try placeRuifang(reversed: false, blockAligned: false)
        let rfReversed = try placeRuifang(reversed: true, blockAligned: false)
        XCTAssertGreaterThan(rfNormal.forward.dot(rfSouth), 0.99, "Ruifang faces real south side")
        XCTAssertGreaterThan(rfReversed.forward.dot(rfSouth), 0.99, "Ruifang reversed still faces real south side")
        XCTAssertLessThan(abs((rfNormal.centre - rfTarget).dot(axisESE)), 1.0, "Ruifang aligns along-track to front station")
        XCTAssertLessThan(abs((rfReversed.centre - rfTarget).dot(axisESE)), 1.0, "Ruifang reversed still aligns along-track")

        let rfFallback = try placeRuifang(reversed: false, blockAligned: true)
        XCTAssertGreaterThan(rfFallback.forward.dot(rfSouth), 0.99, "blocked aligned site still keeps real south side")
        XCTAssertLessThan(abs(rfFallback.centre.dot(axisESE)), 1.0, "blocked aligned site safely falls back to unshifted midpoint")
    }

    // MARK: - The report

    /// The study that stands a studio station where OpenStreetMap has it.
    static let studied: [Map3DStudioStation: Map3DExteriorStudy] = [
        .chiayi: .batch2(.chiayi), .tainan: .batch2(.tainan), .beimen: .batch2(.beimen),
        .hsinchu: .batch1(.hsinchuTRA), .taichungOld: .batch1(.taichungTRA),
    ]

    /// The real building to measure to where the nearest is another: the
    /// old station at Guanshan (now a bicycle shop), the old houses at
    /// Shanjia and Tainan. (Taichung's old station, way 223056023, is not
    /// in the tool's data: its row is measured to the new station.)
    static let realBuilding: [Map3DStudioStation: String] = [
        .chiayi: "w286891391", .tainan: "r6477070", .guanshanOld: "w407749113", .shanjia: "w236033179",
        .hsinchu: "w293504390", .ruifang: "w193622251",
    ]

    /// Where the tool's data has no outline of the real building: which
    /// of the study's own outlines is it (old Taichung's: way 223056023,
    /// the second of the study's).
    static let studyOutline: [Map3DStudioStation: Int] = [.taichungOld: 1]

    func testReport() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STUDIO_STATION_PLACEMENT_REPORT"] != nil, "STUDIO_STATION_PLACEMENT_REPORT=1 prints the table")
        let only = (ProcessInfo.processInfo.environment["STUDIO_STATION_PLACEMENT_ONLY"] ?? "").split(separator: ",").map(String.init)
        // `STUDIO_STATION_PLACEMENT_DEMO=1`: every station in the demo's game
        // (quicker for a station whose line is not on sale).
        let demoOnly = ProcessInfo.processInfo.environment["STUDIO_STATION_PLACEMENT_DEMO"] != nil
        // `STUDIO_STATION_PLACEMENT_LINES=...`: comma-separated real line IDs
        // to buy instead of every line on sale (quicker for a targeted subset).
        let lines = (ProcessInfo.processInfo.environment["STUDIO_STATION_PLACEMENT_LINES"] ?? "").split(separator: ",").map(String.init)
        let bought = demoOnly ? nil : try Map3DPlacementAuditTests.game(.taiwan, start: 0, buying: lines.isEmpty ? nil : Set(lines), owned: []).session
        let buildings = try Self.osm.get().buildings
        print("STUDIO-STATION\tcase\tname\tworld\tstood as\tmodel m\tmodel middle (lat, lon)\tfrom the station point: m (along/across)\tplatform's middle from the station point m\tnearest track m\tOSM buildings: middle to middle m (along/across), middle to outline m")
        for own in Map3DStudioStation.allCases where only.isEmpty || only.contains("\(own)") {
            guard let real = Map3DStationKit.stations.first(where: { $0.id == own.rawValue }) else { continue }
            // Where the game lays the station: in the game with every
            // line on sale bought, else in the demo's.
            var session = bought, world = "bought"
            func near(_ session: GameSession) throws -> Bool {
                let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
                let at = frame.worldPosition(latitude: real.latitude, longitude: real.longitude)
                let reach = Map3DStationKit.realReach * Double(WorldCoordinate.unitsPerMetre)
                return session.world.railwaySnapshot().platforms.contains { platform in
                    platform.points.contains { hypot(Double($0.x) - at.x, Double($0.y) - at.y) <= reach }
                }
            }
            if try bought.map(near) != true {
                let demo = try await Self.demo(at: real.name, in: real.system, laid: true)
                session = demo
                world = try near(demo) ? "demo" : "demo, no platform"
            }
            let scene = try Self.scene(latitude: real.latitude, longitude: real.longitude, in: XCTUnwrap(session))
            let station = scene.point(latitude: real.latitude, longitude: real.longitude)
            let model = try XCTUnwrap(own.model())
            // The way the line runs there: the laid platform nearest.
            let platforms = scene.builder.state.platforms.laidPlatforms.compactMap { Map3DStreetLife.Path($0.line) }
            let nearestPlatform = platforms.map { $0.at($0.length / 2) }.min { ($0.point - station).length < ($1.point - station).length }
            var along = nearestPlatform.map { Self.flat($0.along) }
            var how = "none", box: Box?, studyOutline: [Map3DPoint]?
            if let placed = scene.builder.state.stations.throughTrackStudioStations.values.first(where: { $0.station == own }) {
                how = "over its track"
                let corners = [(model.minimum.x, model.minimum.y), (model.maximum.x, model.minimum.y), (model.maximum.x, model.maximum.y),
                               (model.minimum.x, model.maximum.y)].map { Self.flat(placed.point($0.0, $0.1, 0)) }
                box = Self.box(round: corners, along: placed.forward)
            } else if let study = Self.studied[own],
                      let exterior = scene.builder.state.exteriors.stationExteriors.first(where: { $0.station == study }) {
                // The study's model: what of it stands within 12 m of the
                // real building's outline (a study draws other buildings
                // too), or in the model's own colours where the tool's
                // data has no outline of it.
                how = "study"
                var real = try Self.realBuilding[own].map { try Self.outline(of: $0, in: scene) }
                if real == nil, let index = Self.studyOutline[own], exterior.outlines.indices.contains(index) {
                    let outline = exterior.outlines[index].map(Self.flat)
                    real = outline
                    studyOutline = outline
                }
                let palette = Set(own.meshPalette)
                let body = exterior.near.vertices.filter { $0.position.y - exterior.origin.y > 0.5 }.filter { vertex in
                    real.map { Map3DStationExterior.distance(from: Self.flat(vertex.position), to: $0) < 12 } ?? palette.contains(vertex.color)
                }.map { Self.flat($0.position) }
                if !body.isEmpty { box = Self.box(round: body, along: real.map { Self.box(round: $0).long } ?? along ?? Map3DPoint(1, 0, 0)) }
            } else {
                // The kit's: the placed house nearest the station point
                // (`stationFronts`, excluding extra real-station exclusion footprints).
                if let front = scene.builder.state.stations.stationFronts.min(by: { (Self.flat($0.centre) - station).length < (Self.flat($1.centre) - station).length }),
                   (Self.flat(front.centre) - station).length < Float(Map3DStationKit.realReach) {
                    how = own.keepsKitForecourt ? "kit, with its forecourt" : "kit"
                    let right = front.forward.cross(.up)
                    let footprint = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map {
                        Self.flat(front.centre + front.forward * (Float($0.0) * front.depth) + right * (Float($0.1) * front.wide))
                    }
                    box = Self.box(round: footprint, along: footprint[3] - footprint[0])
                }
            }
            guard let box else {
                print("STUDIO-STATION\t\(own)\t\(real.name)\t\(world)\tnot drawn")
                continue
            }
            if along == nil { along = box.long }
            let axis = along ?? box.long, across = Map3DPoint(-axis.z, 0, axis.x)
            func split(_ d: Map3DPoint) -> String { String(format: "%.1f (%+.0f/%+.0f)", d.length, d.dot(axis), d.dot(across)) }
            let track = scene.openTrack
            let nearestTrack = box.corners.map { corner in track.map { Self.distance(from: corner, to: $0) }.min() ?? .infinity }.min() ?? .infinity
            // Where the model's middle is in the real world.
            let metre = Builder.metre
            let place = scene.frame.coordinate(worldX: scene.builder.originX + Double(box.centre.x) * metre, worldY: scene.builder.originY + Double(box.centre.z) * metre)
            // OpenStreetMap's station buildings within 250 m of the station point.
            var found: [(distance: Float, text: String)] = []
            for building in buildings {
                guard let ring = building.rings?.first, let first = ring.first,
                      abs(first[0] - real.latitude) < 0.004, abs(first[1] - real.longitude) < 0.004 else { continue }
                let outline = ring.map { scene.point(latitude: $0[0], longitude: $0[1]) }
                let realBox = Self.box(round: outline)
                guard (realBox.centre - station).length < 250 else { continue }
                let off = box.centre - realBox.centre
                let modelAcross = (box.centre - station).dot(across)
                let realAcross = (realBox.centre - station).dot(across)
                let sameSide = (modelAcross > 0) == (realAcross > 0)
                let covered = scene.builder.state.stations.stationOutlines.contains { $0.overlaps(outline) }
                let suppressed = scene.builder.underRailway(outline)
                let wanted = Self.realBuilding[own] == building.id
                let text = "\(wanted ? "*" : "")\(building.id) \(building.name) \(String(format: "%.0f×%.0f", realBox.halfLong * 2, realBox.halfShort * 2)): \(split(off)), \(String(format: "%.1f", Map3DStationExterior.distance(from: box.centre, to: outline))), real=\(split(realBox.centre - station)), sameSide=\(sameSide ? "是" : "否"), covered=\(covered ? "是" : "否"), suppressed=\(suppressed ? "是" : "否")"
                found.append((wanted ? -1 : off.length, text))
            }
            if let studyOutline {
                let realBox = Self.box(round: studyOutline)
                found.append((-1, "*the study's outline \(String(format: "%.0f×%.0f", realBox.halfLong * 2, realBox.halfShort * 2)): \(split(box.centre - realBox.centre)), \(String(format: "%.1f", Map3DStationExterior.distance(from: box.centre, to: studyOutline)))"))
            }
            let osmText = found.sorted { $0.distance < $1.distance }.prefix(3).map(\.text).joined(separator: " ／ ")
            let size = String(format: "%.0f×%.0f", box.halfLong * 2, box.halfShort * 2)
            let platform = nearestPlatform.map { String(format: "%.1f", (Self.flat($0.point) - Self.flat(station)).length) } ?? "none"
            print("STUDIO-STATION\t\(own)\t\(real.name)\t\(world)\t\(how)\t\(size)\t\(String(format: "%.5f, %.5f", place.latitude, place.longitude))\t\(split(box.centre - station))\t\(platform)\t\(String(format: "%.1f", nearestTrack))\t\(osmText.isEmpty ? "none within 250 m" : osmText)")
        }
    }
}
