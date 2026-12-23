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

    /// The Red and the Orange Line bought: they share the station and its four
    /// entrances, with no general exit beside them, and no street light or tree stands in one.
    func testTheBoughtLinesShareTheFour() throws {
        let session = try RealLineAcquisitionTests.game(round: "krtc:KR", side: 1 << 21, heights: true)
        for id in ["krtc:KR", "krtc:KO"] {
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id)
            XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? id)
        }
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
        _ = builder.addStations(snapshot, frame: frame)
        let outlines = builder.state.stations.formosaOutlines
        XCTAssertEqual(outlines.count, 4)
        // Theirs alone: a general exit would stand in the crossroads.
        XCTAssertFalse(builder.state.underground.exits.isEmpty)
        XCTAssertTrue(builder.state.underground.exits.values.allSatisfy(\.isEmpty))
        for instance in builder.props.values.joined() {
            let foot = Map3DPoint(instance.transform[12], 0, instance.transform[14])
            for outline in outlines { XCTAssertFalse(Map3DScene.Builder.inside(foot, [outline])) }
        }
    }
}
