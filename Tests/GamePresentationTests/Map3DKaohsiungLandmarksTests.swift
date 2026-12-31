import Foundation
@testable import GameCore
@testable import GamePresentation
import Map3DMeshData
import XCTest

/// Decision 1884: the Kaohsiung Music Center's studio model in place of
/// decision 592's, and Formosa Boulevard station's four entrances in place
/// of decision 321's two glass pyramids: ``Map3DKaohsiungMusicCenter`` and
/// ``Map3DFormosaEntrances``, close by and far off, where they stand on the
/// map and what they stand clear of.
@MainActor
final class Map3DKaohsiungLandmarksTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    private typealias Bounds = (x: ClosedRange<Float>, y: ClosedRange<Float>, z: ClosedRange<Float>)

    private func bounds(_ mesh: LandmarkMesh) -> Bounds {
        let xs = mesh.vertices.map(\.x), ys = mesh.vertices.map(\.y), zs = mesh.vertices.map(\.z)
        return ((xs.min() ?? 0)...(xs.max() ?? 0), (ys.min() ?? 0)...(ys.max() ?? 0), (zs.min() ?? 0)...(zs.max() ?? 0))
    }

    private func assert(_ a: Bounds, _ b: Bounds, within accuracy: Float, _ label: String) {
        for (one, other) in [(a.x, b.x), (a.y, b.y), (a.z, b.z)] {
            XCTAssertEqual(one.lowerBound, other.lowerBound, accuracy: accuracy, label)
            XCTAssertEqual(one.upperBound, other.upperBound, accuracy: accuracy, label)
        }
    }

    // MARK: The models

    /// Each face the studio's, in the palette, and the far model the same
    /// size; the panes of the canyon alone are glass.
    func testTheMusicCenterIsTheStudios() {
        let near = Map3DKaohsiungMusicCenter.model(full: true), far = Map3DKaohsiungMusicCenter.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 5_484)
        XCTAssertEqual(far.indices.count / 3, 2_498)
        assert(bounds(near), bounds(far), within: 0.06, "far off")
        XCTAssertEqual(bounds(near).z.upperBound, 85, accuracy: 0.01, "the high tower")
        for mesh in [near, far] {
            XCTAssertTrue(Set(mesh.vertices.map(\.color)).isSubset(of: Set(Map3DKaohsiungMusicCenter.palette)))
            let glass = Set(mesh.vertices.filter { $0.layer == Map3DVertex.curtainGlass }.map(\.color))
            XCTAssertEqual(glass, [Map3DPalette.paneSky])
        }
        XCTAssertEqual(Set(near.vertices.map(\.color)), Set(Map3DKaohsiungMusicCenter.palette))
    }

    /// Standing, each of its points is where the studio's survey has it:
    /// metres east and north of (22.6180431, 120.2888741), not turned.
    func testTheMusicCenterStandsAsTheStudioSurveyedIt() throws {
        let landmark = Map3DTaipeiLandmark.kaohsiungMusicCenter
        XCTAssertEqual(landmark.latitude, 22.6180431, accuracy: 1e-7)
        XCTAssertEqual(landmark.longitude, 120.2888741, accuracy: 1e-7)
        XCTAssertEqual(landmark.yard, Map3DTaipeiLandmark.palette["gateStone"])
        for full in [true, false] {
            let name = full ? "tw-kaohsiung-music-center" : "tw-kaohsiung-music-center-far"
            let data = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(Map3DKaohsiungMusicCenter.encoded[name]), options: .ignoreUnknownCharacters))
            let studio = try XCTUnwrap(LandmarkMesh.decodedLandmark(Array(data), full: full, palette: Map3DKaohsiungMusicCenter.palette,
                                                                    glass: Map3DKaohsiungMusicCenter.glass))
            let placed = landmark.model(full: full).placed(origin: .zero, ground: 0, rotation: landmark.rotation)
            XCTAssertEqual(placed.vertices.count, studio.vertices.count)
            for (a, b) in zip(placed.vertices, studio.vertices) {
                XCTAssertLessThan((Map3DPoint(a.x, a.y, a.z) - Map3DPoint(b.x, b.z, -b.y)).length, 0.001)
                XCTAssertGreaterThan(Map3DPoint(a.nx, a.ny, a.nz).dot(Map3DPoint(b.nx, b.nz, -b.ny)), 0.9999)
            }
            // The low tower west, the hall north-east.
            let size = bounds(studio)
            XCTAssertEqual(size.x.upperBound - size.x.lowerBound, 148.91, accuracy: 0.05)
            XCTAssertEqual(size.y.upperBound - size.y.lowerBound, 176.35, accuracy: 0.05)
        }
    }

    /// Every face of the four entrances the studio's, each entrance whole
    /// and round its own middle, close by and far off the same size.
    func testTheFourEntrancesAreTheStudios() {
        let near = Map3DFormosaEntrances.models(full: true), far = Map3DFormosaEntrances.models(full: false)
        XCTAssertEqual(near.map { $0.indices.count / 3 }.reduce(0, +), 3_484)
        XCTAssertEqual(far.map { $0.indices.count / 3 }.reduce(0, +), 1_484)
        XCTAssertEqual(near.map { $0.indices.count / 3 }.sorted(), [870, 870, 870, 874])
        XCTAssertEqual(far.map { $0.indices.count / 3 }.sorted(), [370, 370, 370, 374])
        for (exit, (n, f)) in zip(near, far).enumerated() {
            assert(bounds(n), bounds(f), within: 0.06, "exit \(exit + 1)")
            let size = bounds(n)
            XCTAssertEqual(size.z.lowerBound, 0, accuracy: 0.001)
            XCTAssertEqual(size.z.upperBound, 15.96, accuracy: 0.02)
            XCTAssertEqual(size.x.lowerBound + size.x.upperBound, 0, accuracy: 1, "round its middle")
            XCTAssertEqual(size.y.lowerBound + size.y.upperBound, 0, accuracy: 1, "round its middle")
            XCTAssertLessThan(max(size.x.upperBound, size.y.upperBound), 18)
            for mesh in [n, f] {
                XCTAssertTrue(Set(mesh.vertices.map(\.color)).isSubset(of: Set(Map3DFormosaEntrances.palette)))
                XCTAssertEqual(Set(mesh.vertices.map(\.layer)), [Map3DVertex.plain])
            }
        }
    }

    // MARK: Where they stand

    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    /// The ground 300 m round (`latitude`, `longitude`), its real roads
    /// and its real buildings.
    private func place(latitude: Double, longitude: Double) throws
        -> (builder: Map3DScene.Builder, frame: RealWorldFrame, roads: [Map3DBaseMap.Road], buildings: [[Map3DPoint]]) {
        let (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: latitude, longitude: longitude, half: 300)
        let tiles = try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let buildings = Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings.compactMap(\.rings.first)
            .map { $0.map { builder.point(x: $0.x, y: $0.y, height: 0) } }
        return (builder, frame, map.roads, buildings)
    }

    /// The music center on its stone yard over the highest ground under it;
    /// no road runs through it.
    func testTheMusicCenterOnTheMap() throws {
        let landmark = Map3DTaipeiLandmark.kaohsiungMusicCenter
        var (builder, _, roads, _) = try place(latitude: landmark.latitude, longitude: landmark.longitude)
        let footing = builder.taipeiFooting(landmark, centre: .zero)
        let base = try XCTUnwrap(footing.bases.first)
        let r = landmark.rotation * .pi / 180, c = cos(r), s = sin(r)
        let ring = base.ring.map { Map3DPoint($0.x * c - $0.y * s, 0, -($0.x * s + $0.y * c)) }
        let heights = LandmarkMesh.plinthSamples(base.ring, step: 1).map { builder.drawnGround(x: $0.x * c - $0.y * s, z: -($0.x * s + $0.y * c)) }
        let high = try XCTUnwrap(heights.max()), low = try XCTUnwrap(heights.min())
        XCTAssertLessThan(high - footing.ground, 0.05, "not in the ground")
        XCTAssertLessThan(footing.ground + base.bottom, low, "its yard reaches the ground")
        XCTAssertEqual(base.colour, Map3DTaipeiLandmark.palette["gateStone"])
        let outline = StationOutline(ring, margin: 0)
        for road in roads where road.bridgeLevel == 0 {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                XCTAssertFalse(outline.overlaps([Map3DPoint(Float(a.x), 0, Float(a.z)), Map3DPoint(Float(b.x), 0, Float(b.z))]), "\(road.kind)")
            }
        }
    }

    /// Each entrance on the highest ground under it with a base to the
    /// lowest, off the lanes of every road round it and out of the
    /// roundabout's ring, with no real building drawn in it.
    func testTheEntrancesStandOnTheirOwnGroundOffTheRoads() throws {
        var (builder, frame, roads, buildings) = try place(latitude: Map3DFormosaEntrances.latitude, longitude: Map3DFormosaEntrances.longitude)
        builder.addFormosaEntrances(frame: frame)
        let outlines = builder.state.stations.formosaOutlines
        XCTAssertEqual(outlines.count, 4)
        for (exit, outline) in outlines.enumerated() {
            let surveyed = Map3DFormosaEntrances.middles[exit], back = Map3DFormosaEntrances.setBacks[exit]
            let middle = (x: surveyed.x + back.x, y: surveyed.y + back.y)
            XCTAssertLessThan(hypot(back.x, back.y), 2.7)
            // Where the survey has it, the map's own scale apart.
            let xs = outline.map(\.x), zs = outline.map(\.z)
            let centre = (x: ((xs.min() ?? 0) + (xs.max() ?? 0)) / 2, z: ((zs.min() ?? 0) + (zs.max() ?? 0)) / 2)
            XCTAssertLessThan(hypot(centre.x - middle.x, centre.z + middle.y), 0.5, "exit \(exit + 1)")
            let corners = outline.map { (x: $0.x, y: -$0.z) }
            let heights = LandmarkMesh.plinthSamples(corners, step: 1).map { builder.drawnGround(x: $0.x, z: -$0.y) }
            let high = try XCTUnwrap(heights.max()), low = try XCTUnwrap(heights.min())
            let foot = outline[0].y
            XCTAssertEqual(foot, high, accuracy: 0.05, "exit \(exit + 1) neither floats nor sinks")
            let key = builder.key(of: builder.point(x: builder.originX + Double(middle.x) * Self.metre, y: builder.originY - Double(middle.y) * Self.metre, height: 0))
            for mesh in [builder.ownColourNear[key], builder.ownColourFar[key]] {
                let under = try XCTUnwrap(mesh).vertices.filter { StationOutline(outline, margin: 0.5).overlaps([Map3DPoint($0.x, 0, $0.z)]) }
                XCTAssertLessThan(try XCTUnwrap(under.map(\.y).min()), low + 0.001, "exit \(exit + 1) reaches the ground")
                XCTAssertEqual(try XCTUnwrap(under.map(\.y).max()), foot + 15.96, accuracy: 0.03)
            }
            // Off every road's lanes as the game draws them.
            let sides = Array(zip(outline, outline.dropFirst() + outline.prefix(1)))
            for road in roads where road.bridgeLevel == 0 {
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let p = Map3DPoint(Float(a.x), 0, Float(a.z)), q = Map3DPoint(Float(b.x), 0, Float(b.z))
                    XCTAssertFalse(StationOutline(outline, margin: 0).overlaps([p, q]), "exit \(exit + 1): \(road.kind)")
                    let gap = (outline.map { Map3DScene.Builder.distance($0, p, q) } + sides.flatMap { [Map3DScene.Builder.distance(p, $0, $1), Map3DScene.Builder.distance(q, $0, $1)] })
                        .min() ?? 0
                    XCTAssertGreaterThan(gap, road.kind.width(ramp: road.isRamp) / 2 + 0.2, "exit \(exit + 1): \(road.kind)")
                }
            }
            let round = outline.map { hypot($0.x + 9.614, $0.z + 0.447) }.min() ?? 0
            XCTAssertGreaterThan(round, 18, "exit \(exit + 1) is out of the roundabout")
            for building in buildings where StationOutline(outline, margin: 0).overlaps(building) {
                XCTAssertTrue(builder.underRailway(building), "exit \(exit + 1): no real building in it")
            }
        }
        // Once, however many lines have a station here.
        let vertices = builder.ownColourNear.values.map(\.vertices.count).reduce(0, +)
        builder.addFormosaEntrances(frame: frame)
        XCTAssertEqual(builder.ownColourNear.values.map(\.vertices.count).reduce(0, +), vertices)
    }

    /// No entrance where the open track runs through it; the others stay.
    func testNoEntranceOverTheOpenTrack() throws {
        var (builder, frame, _, _) = try place(latitude: Map3DFormosaEntrances.latitude, longitude: Map3DFormosaEntrances.longitude)
        let west = Map3DFormosaEntrances.middles[1]
        builder.state.track.trackLines.append((points: [Map3DPoint(0, 0, 200), Map3DPoint(0, 0, -200)], kind: .surface))
        builder.addFormosaEntrances(frame: frame)
        XCTAssertEqual(builder.state.stations.formosaOutlines.count, 4)
        builder.state.stations.formosaOutlines = []
        builder.state.track.trackLines.append((points: [Map3DPoint(west.x, 0, 200), Map3DPoint(west.x, 0, 0)], kind: .surface))
        builder.addFormosaEntrances(frame: frame)
        XCTAssertEqual(builder.state.stations.formosaOutlines.count, 3)
    }

    // MARK: With and without the lines there

    /// 高雄's part of Taiwan, 32 km a side, with nothing bought.
    private func kaohsiung() throws -> GameSession {
        try RealLineAcquisitionTests.game(round: "krtc:KR", side: 1 << 21, heights: true)
    }

    private func buy(_ id: String, in session: GameSession) throws {
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id)
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? id)
    }

    /// Where exit `exit` (0 to 3) stands seen from `grid`'s origin, and how
    /// many corners its tips have close by and far off.
    private func exit(_ exit: Int, in grid: Map3DStreaming, frame: RealWorldFrame) -> (centre: Map3DPoint, near: Int, far: Int) {
        let middle = Map3DFormosaEntrances.middles[exit], back = Map3DFormosaEntrances.setBacks[exit]
        let place = Map3DFormosaEntrances.place(of: (middle.x + back.x, middle.y + back.y))
        let world = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        func tips(_ full: Bool) -> Int {
            let mesh = Map3DFormosaEntrances.models(full: full)[exit]
            return mesh.vertices.filter { $0.z > bounds(mesh).z.upperBound - 0.02 }.count
        }
        return (Map3DPoint(Float((world.x - grid.originX) / Self.metre), 0, Float((world.y - grid.originY) / Self.metre)), tips(true), tips(false))
    }

    /// How many corners of `mesh` are the tips of an entrance standing
    /// round `centre`: at the entrances' height over the drawn ground.
    private func tips(_ mesh: Map3DMesh, round centre: Map3DPoint, foot: Float) -> Int {
        mesh.vertices.filter { hypot($0.x - centre.x, $0.z - centre.z) < 18 && abs($0.y - foot - 15.96) < 0.03 }.count
    }

    /// The whole scene as the app builds it, 150 m round the roundabout:
    /// each of the four entrances once, close by and far off.
    private func assertTheFourOnce(in session: GameSession, _ label: String) throws {
        let world = session.world, frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: Map3DFormosaEntrances.latitude, longitude: Map3DFormosaEntrances.longitude)
        let reach = 150 * Self.metre, region = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
        let scene = Map3DScene(
            world: world, snapshot: world.railwaySnapshot(), skyline: nil, frame: (region, at.x, at.y),
            baseMap: try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped)), cityTiles: [],
            footprints: try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped)),
            heights: session.heights, lineBands: nil, railways: session.railways, temples: nil
        )
        // Where the four stand on that ground.
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: session.heights)
        builder.levelGround(under: world.railwaySnapshot())
        builder.planUndergroundExits(world.railwaySnapshot(), frame: frame)
        XCTAssertEqual(builder.state.underground.exits.isEmpty, world.stations.isEmpty, label)
        XCTAssertTrue(builder.state.underground.exits.values.allSatisfy(\.isEmpty), "\(label): no general exit")
        builder.addFormosaEntrances(frame: frame)
        let grid = Map3DStreaming(originX: at.x, originY: at.y, map: WorldRegion(bounds: world.bounds))
        XCTAssertEqual(builder.state.stations.formosaOutlines.count, 4, label)
        for (number, outline) in builder.state.stations.formosaOutlines.enumerated() {
            let one = exit(number, in: grid, frame: frame)
            XCTAssertEqual(scene.chunks.map { tips($0.mesh, round: one.centre, foot: outline[0].y) }.reduce(0, +), one.near, "\(label), exit \(number + 1)")
            XCTAssertEqual(scene.chunks.map { tips($0.far, round: one.centre, foot: outline[0].y) }.reduce(0, +), one.far, "\(label), exit \(number + 1) far off")
            for instance in scene.chunks.flatMap(\.props) {
                XCTAssertFalse(Map3DScene.Builder.inside(Map3DPoint(instance.transform[12], 0, instance.transform[14]), [outline]), label)
            }
        }
    }

    /// Decision 1998: the four stand before any line is bought.
    func testTheFourStandBeforeAnyLineIsBought() throws {
        let session = try kaohsiung()
        XCTAssertTrue(session.world.stations.isEmpty)
        try assertTheFourOnce(in: session, "nothing bought")
    }

    /// Decision 1998: the Red Line alone bought, its station is under the same
    /// four, with no general exit beside them.
    func testTheRedLineAloneKeepsTheFour() throws {
        let session = try kaohsiung()
        try buy("krtc:KR", in: session)
        try assertTheFourOnce(in: session, "the Red Line")
    }

    /// Decision 1998: in a new game's 高雄, with its people and jobs, no house
    /// of the game's stands in an entrance, close by or far off, and the
    /// roundabout is open: the map's outline of the station under it was drawn
    /// as one building over the whole crossroads.
    func testNothingStandsInTheEntrancesOrOverTheRoundabout() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: Map3DFormosaEntrances.latitude, longitudeDegrees: Map3DFormosaEntrances.longitude))
        let bounds = GameWorld.newGameBounds, frame = RealWorldFrame(anchor: anchor, bounds: bounds)
        let water = try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json"))
        let world = GameWorld.newGame(
            anchor: anchor,
            land: LandImport.cells(population: try XCTUnwrap(HighSpeedDemoTests.population), places: HighSpeedDemoTests.places, water: water,
                                   frame: frame, bounds: bounds),
            water: water.cells(frame: frame, bounds: bounds)
        )
        let at = frame.worldPosition(latitude: Map3DFormosaEntrances.latitude, longitude: Map3DFormosaEntrances.longitude)
        let reach = 200 * Self.metre, region = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
        XCTAssertFalse(CitySkyline(world: world).lots(in: region).isEmpty)
        let scene = Map3DScene(
            world: world, snapshot: nil, skyline: nil, frame: (region, at.x, at.y),
            baseMap: try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped)), cityTiles: [],
            footprints: try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped)),
            heights: nil, lineBands: nil, railways: nil, temples: nil
        )
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: nil)
        builder.addFormosaEntrances(frame: frame)
        let outlines = builder.state.stations.formosaOutlines
        XCTAssertEqual(outlines.count, 4)
        let shapes = outlines.map { (inner: StationOutline($0, margin: 0), outer: StationOutline($0, margin: 0.5).corners, foot: $0[0].y) }
        let roundabout = Map3DPoint(-9.614, 0, -0.447)
        var walls = 0
        for chunk in scene.chunks {
            for mesh in [chunk.mesh, chunk.far, chunk.close, chunk.standIn] {
                for first in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                    let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[first + $0])] }
                    let high = corners.map(\.y).max() ?? 0, ring = corners.map { Map3DPoint($0.x, 0, $0.z) }
                    guard high > outlines[0][0].y + 2 else { continue }
                    walls += 1
                    XCTAssertFalse(Map3DScene.Builder.inside(roundabout, [ring]), "over the roundabout")
                    for (number, shape) in shapes.enumerated() where high > shape.foot + 2 && shape.inner.overlaps(ring) {
                        // An entrance's own faces stand on its own ground.
                        XCTAssertTrue(ring.allSatisfy { Map3DScene.Builder.inside($0, [shape.outer]) }, "a house in exit \(number + 1)")
                    }
                }
            }
            for box in chunk.farBoxes {
                let along = Map3DPoint(box.alongX, 0, box.alongZ), right = along.cross(.up)
                let ring = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map {
                    Map3DPoint(box.x, 0, box.z) + along * (Float($0.0) * box.length) + right * (Float($0.1) * box.width)
                }
                for (number, shape) in shapes.enumerated() { XCTAssertFalse(shape.inner.overlaps(ring), "a house in exit \(number + 1) far off") }
            }
        }
        XCTAssertGreaterThan(walls, 1_000, "the city round it stands")
    }

    /// Decision 1998: an entrance across the corner of four chunks is drawn
    /// whole and once, the chunks built one at a time; the map elsewhere has
    /// none.
    func testAnEntranceAcrossChunksIsWhole() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: Map3DFormosaEntrances.latitude, longitudeDegrees: Map3DFormosaEntrances.longitude))
        let world = GameWorld.newGame(anchor: anchor), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let map = WorldRegion(bounds: world.bounds), flat = Map3DStreaming(originX: 0, originY: 0, map: map)
        for number in 0..<4 {
            let place = exit(number, in: flat, frame: frame).centre
            // The chunks' corner 3 m from the entrance's middle, a side each.
            let grid = Map3DStreaming(originX: (Double(place.x) + (number < 2 ? 3 : -3)) * Self.metre,
                                      originY: (Double(place.z) + (number % 2 == 0 ? 3 : -3)) * Self.metre, map: map)
            let one = exit(number, in: grid, frame: frame)
            let reach = 300 * Self.metre
            var builder = Map3DScene.Builder(originX: grid.originX, originY: grid.originY, region: WorldRegion(
                minX: grid.originX - reach, minY: grid.originY - reach, maxX: grid.originX + reach, maxY: grid.originY + reach
            ), world: world, heights: nil)
            builder.addFormosaEntrances(frame: frame)
            let foot = try XCTUnwrap(builder.state.stations.formosaOutlines.first { Map3DScene.Builder.inside(one.centre, [$0]) })[0].y
            var near = 0, far = 0
            for (column, row) in [(-1, -1), (0, -1), (-1, 0), (0, 0)] {
                for chunk in Map3DScene.chunks([.init(column: column, row: row)], of: grid, world: world) {
                    near += tips(chunk.mesh, round: one.centre, foot: foot)
                    far += tips(chunk.far, round: one.centre, foot: foot)
                }
            }
            XCTAssertEqual(near, one.near, "exit \(number + 1)")
            XCTAssertEqual(far, one.far, "exit \(number + 1) far off")
        }
        var (elsewhere, away) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: 22.6394, longitude: 120.3024, half: 300)
        elsewhere.addFormosaEntrances(frame: away)
        XCTAssertTrue(elsewhere.state.stations.formosaOutlines.isEmpty)
        XCTAssertTrue(elsewhere.ownColourNear.isEmpty)
    }

    /// Decision 1998: the scene opened 12 km from the roundabout, the camera
    /// flown there and the ground round it built ahead; then the Red Line is
    /// bought. None of the scene's own chunks change, but each chunk built
    /// ahead along the line is built again at once, with the line in it.
    func testBuyingALineFarFromTheSceneBuildsTheGroundSeenThereAgain() throws {
        let session = try kaohsiung(), before = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: before)), map = WorldRegion(bounds: before.bounds)
        let at = frame.worldPosition(latitude: Map3DFormosaEntrances.latitude, longitude: Map3DFormosaEntrances.longitude)
        let grid = Map3DStreaming(originX: at.x + 9_000 * Self.metre, originY: at.y - 8_000 * Self.metre, map: map)
        let scene = try XCTUnwrap(grid.region(of: [Map3DStreaming.Key(column: -2, row: -2), Map3DStreaming.Key(column: 1, row: 1)]))
        let target = exit(0, in: grid, frame: frame).centre
        let kept = Set(grid.area(round: target, radius: Map3DStreaming.around))
        XCTAssertTrue(kept.isDisjoint(with: Map3DSceneRebuild.keys(of: scene, in: grid)))

        try buy("krtc:KR", in: session)
        let after = session.world
        let changed = Map3DSceneRebuild.changes(from: before.railwaySnapshot(), before, to: after.railwaySnapshot(), after)
        XCTAssertTrue(Map3DSceneRebuild.keys(round: changed, grid: grid, region: scene, own: []).isEmpty, "none of the scene's own chunks")
        // As the app's streamer takes them out of what it keeps.
        let dirty = Set(changed.flatMap { point in
            grid.area(round: Map3DPoint(Float((point.x - grid.originX) / Self.metre), 0, Float((point.y - grid.originY) / Self.metre)), radius: Map3DSceneRebuild.reach)
        })
        // Every station's chunk, and the roundabout's.
        let stations = after.stations.map { station in
            grid.key(of: Map3DPoint(Float((Double(station.point.x) - grid.originX) / Self.metre), 0, Float((Double(station.point.y) - grid.originY) / Self.metre)))
        }
        XCTAssertGreaterThan(stations.count, 20)
        XCTAssertTrue(dirty.isSuperset(of: stations))
        XCTAssertTrue(dirty.isSuperset(of: (0..<4).map { grid.key(of: exit($0, in: grid, frame: frame).centre) }))

        var window = Map3DStreaming.Window(grid: grid, region: scene, generation: 2, kept: kept.subtracting(dirty))
        var left = kept.intersection(dirty), first = true, time = 1.0
        XCTAssertGreaterThan(left.count, 10)
        while !left.isEmpty {
            let build = window.step(target: target, at: time, priority: dirty).build
            guard !build.isEmpty else { return XCTFail("\(left.count) chunks along the line left as they were") }
            if first { XCTAssertTrue(build.contains(grid.key(of: target)), "what the camera looks at first") }
            XCTAssertTrue(dirty.isSuperset(of: build), "before anything the line does not touch")
            XCTAssertTrue(window.finished(build, generation: 2))
            left.subtract(build)
            first = false
            time += 1
        }

        // And what is built there now has the line in it.
        let key = try XCTUnwrap(stations.first { kept.contains($0) && !(0..<4).map { grid.key(of: exit($0, in: grid, frame: frame).centre) }.contains($0) })
        func triangles(_ world: GameWorld) -> Int { Map3DScene.chunks([key], of: grid, world: world, heights: session.heights).map(\.mesh.triangleCount).reduce(0, +) }
        XCTAssertNotEqual(triangles(before), triangles(after))
    }

    /// The Red and the Orange Line bought: they share the station and its four
    /// entrances, with no general exit beside them, and no street light or tree stands in one.
    func testTheBoughtLinesShareTheFour() throws {
        let session = try kaohsiung()
        for id in ["krtc:KR", "krtc:KO"] { try buy(id, in: session) }
        let world = session.world, frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: Map3DFormosaEntrances.latitude, longitude: Map3DFormosaEntrances.longitude)
        let reach = 300 * Self.metre
        let region = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: session.heights)
        let tiles = try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let snapshot = world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.planUndergroundExits(snapshot, frame: frame)
        _ = builder.addBaseMap(Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y))
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot, frame: frame)
        // Decision 1998: laid before the stations, as the scene does, and by
        // the station again: each still once, close by and far off.
        builder.addFormosaEntrances(frame: frame)
        _ = builder.addStations(snapshot, frame: frame)
        let outlines = builder.state.stations.formosaOutlines
        XCTAssertEqual(outlines.count, 4)
        let grid = Map3DStreaming(originX: at.x, originY: at.y, map: WorldRegion(bounds: world.bounds))
        for (number, outline) in outlines.enumerated() {
            let one = exit(number, in: grid, frame: frame)
            XCTAssertEqual(builder.ownColourNear.values.map { tips($0, round: one.centre, foot: outline[0].y) }.reduce(0, +), one.near, "exit \(number + 1)")
            XCTAssertEqual(builder.ownColourFar.values.map { tips($0, round: one.centre, foot: outline[0].y) }.reduce(0, +), one.far, "exit \(number + 1) far off")
        }
        // Theirs alone: a general exit would stand in the crossroads.
        XCTAssertFalse(builder.state.underground.exits.isEmpty)
        XCTAssertTrue(builder.state.underground.exits.values.allSatisfy(\.isEmpty))
        for instance in builder.props.values.joined() {
            let foot = Map3DPoint(instance.transform[12], 0, instance.transform[14])
            for outline in outlines { XCTAssertFalse(Map3DScene.Builder.inside(foot, [outline])) }
        }
    }
}
