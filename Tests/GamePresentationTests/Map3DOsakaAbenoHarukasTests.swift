import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1444: Abeno Harukas (``Map3DOsakaAbenoHarukas``) on the
/// Kansai map. `Map3DLandmarkRegistryTests`, `Map3DLandmarkGroundTests` and
/// the placement audit check it with every registered landmark; this file
/// what is its own: the studio's model as its third round left it, where
/// it stands, and the buildings round it.
final class Map3DOsakaAbenoHarukasTests: XCTestCase {
    static let harukas = Map3DOsakaAbenoHarukas.registration

    /// Its registration: on the Kansai map at the studio's origin moved by
    /// `--centre`, 3 m into its ground, the studio's eight colours in
    /// their order, its two glasses curtain glass.
    func testItsRegistration() {
        let harukas = Self.harukas
        XCTAssertEqual(harukas.id, "kansai-abeno-harukas")
        XCTAssertEqual(harukas.map, "kansai")
        XCTAssertEqual(harukas.latitude, 34.6457438, accuracy: 1e-7)
        XCTAssertEqual(harukas.longitude, 135.5144182, accuracy: 1e-7)
        XCTAssertEqual(harukas.sink, 3.0)
        XCTAssertEqual(harukas.baseHeight, 0)
        XCTAssertNil(harukas.deck)
        XCTAssertNil(harukas.station)
        XCTAssertNil(harukas.plinth)
        XCTAssertFalse(harukas.takesDefaultPlinth, "its sink stands it, no base of its own accord")
        XCTAssertEqual(harukas.size.x, 269.27, accuracy: 0.001)
        XCTAssertEqual(harukas.size.y, 157.40, accuracy: 0.001)
        XCTAssertEqual(harukas.size.z, 303.00, accuracy: 0.001)
        XCTAssertEqual(harukas.palette, [0x7A93A6, 0x9DB3C2, 0xC9CCD5, 0xB4B9BD, 0x8A9099, 0x4F5660, 0x464B51, 0xBFBBB2].map { Map3DColor.rgb($0) })
        XCTAssertEqual(harukas.palette, [Map3DPalette.paneSky, Map3DPalette.glazing, Map3DPalette.concreteWalls[0], Map3DPalette.mtrRoofSilver,
                                         Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.mtrCharcoal, Map3DPalette.stone])
        XCTAssertEqual(harukas.glass, [0, 1])
        XCTAssertTrue(harukas.bandedGlass.isEmpty)
        XCTAssertTrue(harukas.replaces.isEmpty, "the one building it stands in the place of is under it")
        XCTAssertNotNil(Map3DLandmarkRegistry.registration(harukas.id))
    }

    /// The studio's models as its README counts them: 4,796 triangles near
    /// and 2,192 far (45.7 %), both centred on its footprint's middle, from
    /// its walls' foot 3 m below its ground to the crown's frame 300 m over
    /// it; every one of its eight colours near and far.
    func testItsModels() throws {
        let near = Self.harukas.model(full: true), far = Self.harukas.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 4_796)
        XCTAssertEqual(far.indices.count / 3, 2_192)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "the far model under half the near one")
        for model in [near, far] {
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            let name = model.full ? "near" : "far"
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.001, name)
            XCTAssertEqual(try XCTUnwrap(zs.max()), 303.0, accuracy: 0.001, name)
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 269.27, accuracy: 0.02, name)
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 157.40, accuracy: 0.02, name)
            XCTAssertEqual(xs.max()! + xs.min()!, 0, accuracy: 0.02, "\(name): centred east")
            XCTAssertEqual(ys.max()! + ys.min()!, 0, accuracy: 0.02, "\(name): centred north")
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(Self.harukas.palette), name)
        }
        // Its curtain walls drawn as curtain glass; nothing else is.
        let curtain = near.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
        XCTAssertFalse(curtain.isEmpty)
        XCTAssertEqual(Set(curtain.map(\.color)), [Map3DPalette.paneSky, Map3DPalette.glazing])
        // The plan as OpenStreetMap's outline has it, 18,819.5 m², and
        // the tower its long side: 300 m only at the west end.
        let plan = Self.plan(far, east: 0, north: 0)
        XCTAssertEqual(Double(plan.count), 18_819.5, accuracy: 200, "its footprint, square metres")
        let tops = near.vertices.filter { $0.z > 290 }.map(\.x)
        XCTAssertLessThan(try XCTUnwrap(tops.max()), -40, "the crown over the west tower")
    }

    /// It stands on the Kansai map's ground, its floor (3 m over its
    /// foot) on the ground at its middle, 300 m up; the spot of the small
    /// building of OpenStreetMap's on its east wing's roof (way
    /// 1499503024, which the game's buildings do not hold) is under it,
    /// and none of the buildings round it, nor JR Tennoji Station's model
    /// across the road, reaches into it.
    func testItStandsAmongItsNeighbours() throws {
        let harukas = Self.harukas
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: harukas.map, latitude: harukas.latitude,
                                                                            longitude: harukas.longitude, half: 400)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(harukas.id))
        let place = frame.worldPosition(latitude: harukas.latitude, longitude: harukas.longitude)
        let anchor = builder.point(x: place.x, y: place.y, height: 0)
        let ground = try XCTUnwrap(builder.state.landmarks.placedGround[harukas.id])
        XCTAssertEqual(ground, builder.drawnGround(x: anchor.x, z: anchor.z) - 3.0, accuracy: 0.01, "its floor on the ground at its middle")
        // The tallest thing round it (Tennoji Station is 70.5 m).
        let top = try XCTUnwrap(builder.nearMeshes.values.flatMap(\.vertices).map(\.y).max())
        XCTAssertEqual(top - ground, 303.0, accuracy: 0.05, "300 m over its floor, its foot 3 m under that")

        // The buildings within 250 m, as the game reads them, standing
        // where the scene puts them.
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai))
        let tiles = try FootprintTiles(data: Data(contentsOf: HongKongBuildingsTests.taiwan, options: .alwaysMapped),
                                       cities: pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) })
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 250.0 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        let rings: [[(east: Float, north: Float)]] = Map3DFootprints(tiles: tiles, frame: frame, region: region).buildings.compactMap { building in
            guard let ring = building.rings.first, ring.count >= 3 else { return nil }
            return ring.map { let p = builder.point(x: $0.x, y: $0.y, height: 0); return (p.x - anchor.x, -(p.z - anchor.z)) }
        }
        func middle(_ ring: [(east: Float, north: Float)]) -> (east: Float, north: Float) {
            (ring.reduce(0) { $0 + $1.east } / Float(ring.count), ring.reduce(0) { $0 + $1.north } / Float(ring.count))
        }
        func under(_ ring: [(east: Float, north: Float)]) -> Bool {
            let m = middle(ring)
            return builder.underLandmark(Map3DPoint(anchor.x + m.east, 0, anchor.z - m.north))
                || builder.underLandmark(outline: ring.map { Map3DPoint(anchor.x + $0.east, 0, anchor.z - $0.north) })
        }
        // Way 1499503024: 9.4 m by 2.8 m, its middle 41.0 m east and
        // 34.5 m south of Harukas's, on the east wing.
        // The pack (OpenStreetMap to December 2026) has no outline of its
        // own there; were one added, it is not drawn.
        let small = rings.filter { hypot(middle($0).east - 41.04, middle($0).north + 34.48) < Map3DLandmarkRegistration.replacedReach }
        XCTAssertTrue(small.allSatisfy(under), "way 1499503024 under its east wing")
        let spot = Map3DPoint(anchor.x + 41.04, 0, anchor.z + 34.48)
        XCTAssertTrue(builder.underLandmark(spot), "the east wing's roof is its ground")

        let plan = Self.plan(harukas.model(full: false), east: 0, north: 0)
        let drawn = rings.filter { !under($0) }
        XCTAssertGreaterThan(drawn.count, 1_000, "the buildings round it")
        // Only where two walls meet: Hotel Miyako Tennoji's outline shares
        // the east wing's (0.10 m apart in the studio's model), so a
        // metre's cell on that edge may count for both; none of its
        // model is deeper than such a cell into a building drawn beside it.
        var touching = 0, deepest: Float = 0
        for ring in drawn {
            let depth = Self.depth(ring, into: plan)
            if depth > 0 { touching += 1 }
            deepest = max(deepest, depth)
            XCTAssertLessThanOrEqual(depth, 0.75, "a building at \(middle(ring)) is \(depth) m inside it")
        }
        print("ABENO-HARUKAS: \(rings.count) buildings within 250 m, \(rings.count - drawn.count) under it, \(drawn.count) drawn round it, \(touching) touching its walls, \(deepest) m at most")

        // JR Tennoji Station's model across the road (decision 1293).
        let tennoji = Map3DTennojiStation.registration
        let at = frame.worldPosition(latitude: tennoji.latitude, longitude: tennoji.longitude)
        let there = builder.point(x: at.x, y: at.y, height: 0)
        let station = Self.plan(tennoji.model(full: false), east: there.x - anchor.x, north: -(there.z - anchor.z))
        XCTAssertTrue(plan.isDisjoint(with: station), "\(plan.intersection(station).count) m² shared with Tennoji Station")
    }

    /// The four lines that pass it (the Midosuji Line under it, the Osaka
    /// Loop, Hanwa and Haruka lines at JR Tennoji 23 to 70 m beyond its
    /// box) bought, it still stands: no track or platform of theirs but
    /// the subway's tunnel within its body.
    @MainActor
    func testItStandsWithTennojisLinesBought() throws {
        let session = try KansaiRailwaysTests.kansai()
        _ = try SharedStationLayoutTests.buy([KansaiShinOsakaTests.midosuji, "jrwest:O", "jrwest:R", "jrwest:HRK"], on: session)
        let (builder, built) = try Map3DStationLandmarksTests.built(round: Self.harukas, world: session.world, heights: session.heights,
                                                                    railways: session.railways)
        XCTAssertTrue(built.contains(Self.harukas.id), "\(built.sorted())")
        XCTAssertFalse(builder.state.track.trackLines.isEmpty, "the lines' track laid round it")
    }

    /// The one-metre cells (their middles) of `model`'s plan, its middle
    /// `east` and `north` metres from Harukas's.
    static func plan(_ model: LandmarkMesh, east: Float, north: Float) -> Set<Cell> {
        var cells = Set<Cell>()
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { (x: $0.x + east, y: $0.y + north) }
            let d = (t[1].y - t[2].y) * (t[0].x - t[2].x) + (t[2].x - t[1].x) * (t[0].y - t[2].y)
            guard abs(d) > 1e-6 else { continue }
            for i in Int(floor(t.map(\.x).min()!))...Int(floor(t.map(\.x).max()!)) {
                for j in Int(floor(t.map(\.y).min()!))...Int(floor(t.map(\.y).max()!)) {
                    let px = Float(i) + 0.5, py = Float(j) + 0.5
                    let a = ((t[1].y - t[2].y) * (px - t[2].x) + (t[2].x - t[1].x) * (py - t[2].y)) / d
                    let b = ((t[2].y - t[0].y) * (px - t[2].x) + (t[0].x - t[2].x) * (py - t[2].y)) / d
                    if a >= 0, b >= 0, a + b <= 1 { cells.insert(Cell(i: i, j: j)) }
                }
            }
        }
        return cells
    }

    struct Cell: Hashable { let i: Int, j: Int }

    /// How far inside `ring` (metres from its nearest wall) the deepest of
    /// `plan`'s cells whose middles are inside it is; 0 for none.
    static func depth(_ ring: [(east: Float, north: Float)], into plan: Set<Cell>) -> Float {
        let xs = ring.map(\.east), ys = ring.map(\.north)
        var deepest: Float = 0
        for i in Int(floor(xs.min()!))...Int(floor(xs.max()!)) {
            for j in Int(floor(ys.min()!))...Int(floor(ys.max()!)) where plan.contains(Cell(i: i, j: j)) {
                let px = Float(i) + 0.5, py = Float(j) + 0.5
                var inside = false, wall = Float.infinity
                for k in ring.indices {
                    let a = ring[k], b = ring[(k + 1) % ring.count]
                    if (a.north > py) != (b.north > py), px < a.east + (py - a.north) / (b.north - a.north) * (b.east - a.east) { inside.toggle() }
                    let dx = b.east - a.east, dy = b.north - a.north
                    let t = max(0, min(1, ((px - a.east) * dx + (py - a.north) * dy) / max(dx * dx + dy * dy, 1e-6)))
                    wall = min(wall, hypot(px - a.east - t * dx, py - a.north - t * dy))
                }
                if inside { deepest = max(deepest, wall) }
            }
        }
        return deepest
    }
}
