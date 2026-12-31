import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2373: the finer ground laid over part of the 3D map. Android's
/// `Map3DAdaptiveDrapeEngineTest.kt` builds the same made-up scenes from the
/// same rules and compares them with `adaptive_drape_ios.txt`, which this
/// file writes.
final class Map3DAdaptiveDrapeTests: XCTestCase {
    typealias Grid = Map3DDrapeGrid
    typealias Rect = Map3DDrapeRect
    typealias Site = Map3DDrapeFlatSite
    typealias Field = Map3DAdaptiveDrapeField
    typealias Mesh = Map3DAdaptiveDrapeMesh
    typealias Builder = Map3DAdaptiveDrapeMeshBuilder

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Made-up scenes

    /// Everything in whole numbers and simple fractions, so both platforms
    /// make the same scene.
    struct Scene {
        let name: String
        let field: Field
        var burial = 0.25, sag = 0.5, depth = 4
        var mask: Map3DDrapeRefineMask?

        var mesh: Mesh { Builder.build(field: field, burialToleranceM: burial, sagToleranceM: sag, maxDepth: depth, mask: mask) }
    }

    static func grid(originX: Double = -200, originZ: Double = 100, columns: Int = 10, rows: Int = 9, _ height: (_ row: Int, _ column: Int) -> Int) -> Grid {
        Grid(originX: originX, originZ: originZ, stepX: 53.5, stepZ: 58.25, columns: columns, rows: rows,
             heights: (0..<rows).flatMap { row in (0..<columns).map { Int16(height(row, $0)) } })!
    }

    /// Level in the north, ever steeper to the south, with a bump here and
    /// there: the slope changes on the grid's lines.
    static func hill(_ row: Int, _ column: Int) -> Int {
        row < 3 ? 5 : 5 + (row - 2) * (row - 2) * 4 + column * row * 7 % 13
    }

    static let scenes: [Scene] = {
        let core = Rect(minX: -60, minZ: 200, maxX: 150, maxZ: 430)
        let hills = grid(hill)
        let sites = [
            Site(ring: [-20, 300, 40, 290, 50, 340, -10, 350], feather: 40, height: 18),
            // An L, left as the map has it.
            Site(ring: [90, 220, 140, 220, 140, 240, 110, 240, 110, 270, 90, 270], feather: 25, height: nil),
        ]
        let river = Site(ring: [-60, 380, 150, 400, 150, 415, -60, 395], feather: 15, height: 2.5)
        var off = Field(grid: hills, rects: [core], feather: 60, sites: sites, waters: [river]) { x, z in 1 + x / 64 - z / 128 }
        off.isEnabled = false
        let far = 327_680.0
        return [
            Scene(name: "flat", field: Field(grid: grid { _, _ in 7 }, rects: [core], feather: 60) { _, _ in 7 }),
            Scene(name: "slope", field: Field(grid: hills, rects: [core], feather: 60)),
            Scene(name: "based", field: Field(grid: hills, rects: [core], feather: 60) { x, z in 1 + x / 64 - z / 128 }, burial: 0.5),
            Scene(name: "sites", field: Field(grid: hills, rects: [core], feather: 60, sites: sites, waters: [river])),
            Scene(name: "masked", field: Field(
                grid: grid(originX: far, originZ: -far) { row, column in (row * row * 5 + column * 11) % 40 - 9 },
                rects: [Rect(minX: far + 60, minZ: -far + 70, maxX: far + 200, maxZ: -far + 180), Rect(minX: far + 150, minZ: -far + 120, maxX: far + 300, maxZ: -far + 330)],
                feather: 45
            ), mask: Map3DDrapeRefineMask(roads: [[far + 80, -far + 90, far + 180, -far + 150, far + 260, -far + 160]], radius: 30)),
            Scene(name: "capped", field: Field(grid: hills, rects: [core], feather: 60, sites: sites), burial: 0.01, sag: 0.01, depth: 2),
            Scene(name: "off", field: off),
        ]
    }()

    /// Places of the feather, the grid's own lines, the rings and beyond.
    static func places(_ scene: Scene) -> [(x: Double, z: Double)] {
        let grid = scene.field.grid
        var places: [(x: Double, z: Double)] = []
        for index in 0..<144 {
            places.append((x: grid.originX - 40 + Double(index * 37 % 144) * 4, z: grid.originZ - 30 + Double(index * 61 % 144) * 3.75))
        }
        for index in 0..<9 {
            places.append((x: grid.originX + grid.stepX * Double(index), z: grid.originZ + grid.stepZ * Double(index)))
        }
        for site in scene.field.levels {
            for index in stride(from: 0, to: site.ring.count, by: 2) { places.append((x: site.ring[index], z: site.ring[index + 1])) }
        }
        return places
    }

    private static func scene(_ name: String) -> Scene { scenes.first { $0.name == name }! }

    // MARK: - Looking at a mesh

    private struct Corner { let x, y, z: Double }

    private static func corner(_ mesh: Mesh, _ index: UInt32) -> Corner {
        let at = Int(index) * 3
        return Corner(x: mesh.originX + Double(mesh.positions[at]), y: Double(mesh.positions[at + 1]), z: mesh.originZ + Double(mesh.positions[at + 2]))
    }

    /// Each edge has one triangle on either side but at the rim, so there is
    /// no gap where fine meets coarse; every triangle faces up; every corner
    /// is on the ground and there only once.
    private func checkWhole(_ mesh: Mesh, _ field: Field, _ name: String) {
        var edges: Set<UInt64> = []
        for triangle in stride(from: 0, to: mesh.indices.count, by: 3) {
            let i = (0..<3).map { mesh.indices[triangle + $0] }
            for side in 0..<3 {
                XCTAssertTrue(edges.insert(UInt64(i[side]) << 32 | UInt64(i[(side + 1) % 3])).inserted, "\(name): one edge, two triangles on one side")
            }
            let (a, b, c) = (Self.corner(mesh, i[0]), Self.corner(mesh, i[1]), Self.corner(mesh, i[2]))
            XCTAssertGreaterThan((b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z), 0, "\(name): faces up")
        }
        let corners = (0..<UInt32(mesh.vertexCount)).map { Self.corner(mesh, $0) }
        let west = corners.map(\.x).min(), east = corners.map(\.x).max(), north = corners.map(\.z).min(), south = corners.map(\.z).max()
        if name != "masked" {
            for edge in edges where !edges.contains(edge << 32 | edge >> 32) {
                let a = corners[Int(edge >> 32)], b = corners[Int(edge & 0xFFFF_FFFF)]
                let isUpright = a.x == b.x && (a.x == west || a.x == east), isAcross = a.z == b.z && (a.z == north || a.z == south)
                XCTAssertTrue(isUpright || isAcross, "\(name): a gap at \(a) \(b)")
            }
        }
        XCTAssertEqual(Set(corners.map { SIMD2($0.x, $0.z) }).count, corners.count, "\(name): one corner for one place")
        XCTAssertEqual(Set(mesh.indices).count, corners.count, "\(name): and none unused")
        for corner in corners { XCTAssertEqual(corner.y, field.height(x: corner.x, z: corner.z), accuracy: 2e-3, name) }
        XCTAssertEqual(mesh.stats.leaves, mesh.stats.cells + 3 * mesh.stats.splits, name)
    }

    /// How far the mesh as drawn rides over the ground and sags under it,
    /// looked at in ten places of each triangle its corners are not.
    private static func worst(_ mesh: Mesh, _ field: Field) -> (over: Double, under: Double) {
        var over = 0.0, under = 0.0
        for triangle in stride(from: 0, to: mesh.indices.count, by: 3) {
            let a = corner(mesh, mesh.indices[triangle]), b = corner(mesh, mesh.indices[triangle + 1]), c = corner(mesh, mesh.indices[triangle + 2])
            for i in 0...4 {
                for j in 0...(4 - i) where i != 4 && j != 4 && i + j != 0 {
                    let u = Double(i) / 4, v = Double(j) / 4, w = 1 - u - v
                    let off = a.y * w + b.y * u + c.y * v - field.height(x: a.x * w + b.x * u + c.x * v, z: a.z * w + b.z * u + c.z * v)
                    over = max(over, off)
                    under = max(under, -off)
                }
            }
        }
        return (over, under)
    }

    // MARK: - The height

    func testTheGridIsTheBlendOfItsPostingsAndHoldsItsEdge() throws {
        let grid = Self.grid { row, column in row * 10 + column }
        XCTAssertEqual(grid.height(x: -200, z: 100), 0)
        XCTAssertEqual(grid.height(x: -200 + 53.5 * 2, z: 100 + 58.25 * 3), 32, accuracy: 1e-12)
        XCTAssertEqual(grid.height(x: -200 + 53.5 * 2.5, z: 100 + 58.25 * 3.5), 37.5, accuracy: 1e-12)
        XCTAssertGreaterThan(grid.height(x: 0, z: 300), grid.height(x: 0, z: 200), "the rows run south")
        // Past every edge and corner.
        XCTAssertEqual(grid.height(x: -9_999, z: -9_999), 0)
        XCTAssertEqual(grid.height(x: 9_999, z: 9_999), 89)
        XCTAssertEqual(grid.height(x: 9_999, z: 100 + 58.25), 19, accuracy: 1e-12)
        XCTAssertEqual(grid.height(x: -200 + 53.5 * 9, z: 100 + 58.25 * 8), 89, accuracy: 1e-12)

        func made(_ columns: Int, _ rows: Int, _ count: Int, step: Double = 30) -> Grid? {
            Grid(originX: 0, originZ: 0, stepX: step, stepZ: 30, columns: columns, rows: rows, heights: Array(repeating: 0, count: count))
        }
        XCTAssertNotNil(made(2, 2, 4))
        XCTAssertNil(made(1, 4, 4))
        XCTAssertNil(made(0, 0, 0))
        XCTAssertNil(made(2, 2, 5))
        XCTAssertNil(made(2, 2, 4, step: 0))
        XCTAssertNil(made(2, 2, 4, step: .nan))
        let extremes = try XCTUnwrap(Grid(originX: 0, originZ: 0, stepX: 1, stepZ: 1, columns: 2, rows: 2, heights: [.max, .min, .min, .max]))
        XCTAssertEqual(extremes.height(x: 0.5, z: 0.5), -0.5)
    }

    func testABoxGivesWayOverItsFeather() {
        let rect = Rect(minX: 0, minZ: 0, maxX: 10, maxZ: 10)
        XCTAssertEqual(rect.weight(x: 5, z: 10, feather: 200), 1)
        XCTAssertEqual(rect.weight(x: 110, z: 5, feather: 200), 0.5, accuracy: 1e-12)
        XCTAssertEqual(rect.weight(x: 5, z: -100, feather: 200), 0.5, accuracy: 1e-12)
        XCTAssertEqual(rect.weight(x: 210, z: 5, feather: 200), 0)
        XCTAssertEqual(rect.weight(x: 10 + 60, z: 10 + 80, feather: 200), 0.5, accuracy: 1e-12, "round at the corner")
        XCTAssertEqual(rect.weight(x: 11, z: 5, feather: 0), 0)
        XCTAssertEqual(rect.weight(x: 10, z: 5, feather: 0), 1)
        // The most of two, not both.
        let two = Field(grid: Self.grid { _, _ in 10 }, rects: [rect, Rect(minX: 200, minZ: 0, maxX: 210, maxZ: 10)])
        XCTAssertEqual(two.weight(x: 105, z: 5), rect.weight(x: 105, z: 5, feather: 200))
        XCTAssertEqual(two.height(x: 105, z: 5), 10 * two.weight(x: 105, z: 5), accuracy: 1e-12)
        XCTAssertEqual(two.height(x: 5_000, z: 5), 0)
        XCTAssertEqual(Field(grid: two.grid, rects: [Rect(minX: .nan, minZ: 0, maxX: 1, maxZ: 1), Rect(minX: 5, minZ: 0, maxX: 1, maxZ: 1)]).rects, [])
    }

    func testASiteIsLevelInsideItsRingAndComesBackToTheHillside() {
        // An L: its notch is outside.
        let site = Site(ring: [0, 0, 100, 0, 100, 40, 40, 40, 40, 100, 0, 100], feather: 20, height: 12)
        XCTAssertEqual(site.factor(x: 20, z: 80), 0)
        XCTAssertEqual(site.factor(x: 80, z: 20), 0)
        XCTAssertEqual(site.factor(x: 80, z: 80), 1)
        XCTAssertEqual(site.factor(x: 50, z: 50), 0.5, accuracy: 1e-12, "10 m from both arms")
        XCTAssertEqual(site.factor(x: -10, z: 50), 0.5, accuracy: 1e-12)
        XCTAssertEqual(site.factor(x: -20, z: 50), 1)
        XCTAssertEqual(site.factor(x: 9_999, z: 9_999), 1)
        // The same the other way round, or closed by hand.
        let backward = Site(ring: [0, 100, 40, 100, 40, 40, 100, 40, 100, 0, 0, 0, 0, 100], feather: 20, height: 12)
        for index in 0..<200 {
            let x = Double(index * 37 % 160) - 30, z = Double(index * 53 % 160) - 30
            XCTAssertEqual(site.factor(x: x, z: z), backward.factor(x: x, z: z), accuracy: 1e-12)
        }
        // Not a ring: it does nothing.
        for ring in [[], [1, 2], [0, 0, 10, 0], [0, 0, 10, 0, 10], [0, 0, 10, 0, .nan, 10]] as [[Double]] {
            XCTAssertFalse(Site(ring: ring, feather: 20, height: 1).isSound)
            XCTAssertEqual(Site(ring: ring, feather: 20, height: 1).factor(x: 5, z: 0), 1)
        }
        XCTAssertEqual(Site(ring: [0, 0, 100, 0, 100, 100], feather: 0, height: 1).factor(x: 99, z: 100.1), 1, "no feather, a step")
    }

    func testOffOrOutsideItIsTheMapsOwnGround() {
        let based = Self.scene("based").field, off = Self.scene("off").field
        for (x, z) in Self.places(Self.scene("off")) {
            XCTAssertEqual(off.height(x: x, z: z), 1 + x / 64 - z / 128)
            if based.weight(x: x, z: z) == 0 { XCTAssertEqual(based.height(x: x, z: z), 1 + x / 64 - z / 128) }
            if based.weight(x: x, z: z) == 1 { XCTAssertEqual(based.height(x: x, z: z), based.grid.height(x: x, z: z)) }
        }
        XCTAssertEqual(Self.scene("slope").field.height(x: 900, z: 300), 0)
    }

    /// Two level grounds near each other, and one standing in the water:
    /// each is level to its own edge, and nothing jumps in between.
    func testLevelGroundsSideBySideKeepTheirOwnHeights() {
        let grid = Self.grid { row, column in row * 9 + column * 5 }
        let rect = Rect(minX: -500, minZ: -500, maxX: 900, maxZ: 900)
        func square(_ x: Double, _ z: Double, _ side: Double, _ height: Double?, feather: Double = 60) -> Site {
            Site(ring: [x, z, x + side, z, x + side, z + side, x, z + side], feather: feather, height: height)
        }
        let field = Field(grid: grid, rects: [rect], sites: [square(0, 200, 50, 30), square(70, 200, 50, 42)], waters: [square(0, 262, 200, 3)])
        XCTAssertEqual(field.height(x: 50, z: 225), 30, accuracy: 1e-6)
        XCTAssertEqual(field.height(x: 25, z: 225), 30)
        XCTAssertEqual(field.height(x: 71, z: 225), 42)
        XCTAssertEqual(field.height(x: 100, z: 263), 3, "the river does not climb to the landmark beside it")
        var last = field.height(x: -100, z: 225)
        for step in 1...30_000 {
            let now = field.height(x: -100 + Double(step) / 100, z: 225)
            XCTAssertLessThan(abs(now - last), 0.04, "at \(step)")
            last = now
        }
        // A pier in the water is the pier's height; the map's own ground where asked for.
        let pier = Field(grid: grid, rects: [rect], sites: [square(50, 300, 20, 6)], waters: [square(0, 262, 200, 3)])
        XCTAssertEqual(pier.height(x: 60, z: 310), 6)
        let kept = Field(grid: grid, rects: [rect], sites: [square(0, 200, 50, nil)]) { x, _ in x / 10 }
        XCTAssertEqual(kept.height(x: 30, z: 220), 3)
    }

    // MARK: - The mesh

    func testEveryMeshIsWholeAndWithinWhatIsAllowed() {
        for scene in Self.scenes {
            let mesh = scene.mesh, stats = mesh.stats
            checkWhole(mesh, scene.field, scene.name)
            XCTAssertLessThanOrEqual(stats.deepest, scene.depth)
            // Off by more than allowed only where the depth ran out, and told so.
            XCTAssertEqual(stats.capped == 0, stats.worstBurial <= scene.burial && stats.worstSag <= scene.sag, scene.name)
            print("Adaptive drape \(scene.name): \(mesh.vertexCount) vertices, \(mesh.triangleCount) triangles, \(stats)")
        }
        XCTAssertGreaterThan(Self.scene("capped").mesh.stats.capped, 0)
        XCTAssertEqual(Self.scene("based").mesh.stats.capped, 0)
        let flat = Self.scene("flat").mesh
        XCTAssertEqual(flat.stats.splits, 0)
        XCTAssertEqual(flat.triangleCount, 2 * flat.stats.cells, "level ground is two triangles a cell")
        XCTAssertGreaterThan(Self.scene("slope").mesh.stats.stitched, 0)
        // Boxes that overlap share their cells; those far from the road stay whole.
        let masked = Self.scene("masked").mesh.stats
        XCTAssertGreaterThan(masked.refinedCells, 0)
        XCTAssertLessThan(masked.refinedCells, masked.cells)
    }

    /// A pad of 10 m in the middle of a 53 m cell, off every place a big quad
    /// is looked at.
    func testASmallPadInsideOneCellIsNotMissed() {
        let pad = Site(ring: [-31, 290, -25, 290, -25, 296, -31, 296], feather: 2, height: 20)
        let grid = Self.grid { _, _ in 7 }, core = Rect(minX: -60, minZ: 200, maxX: 150, maxZ: 430)
        let field = Field(grid: grid, rects: [core], sites: [pad]) { _, _ in 7 }
        let mesh = Builder.build(field: field, maxDepth: 6)
        XCTAssertEqual(mesh.stats.deepest, 6)
        XCTAssertTrue(stride(from: 1, to: mesh.positions.count, by: 3).contains { mesh.positions[$0] == 20 })
        checkWhole(mesh, field, "pad")
    }

    func testNothingToCoverAndTooDeepAskedFor() {
        let grid = Self.grid(Self.hill)
        let none = Builder.build(field: Field(grid: grid, rects: []))
        XCTAssertEqual(none.triangleCount, 0)
        XCTAssertEqual(none.vertexCount, 0)
        let point = Builder.build(field: Field(grid: grid, rects: [Rect(minX: -200, minZ: 100, maxX: -200, maxZ: 100)], feather: 0), maxDepth: 99)
        XCTAssertEqual(point.stats.cells, 1)
        XCTAssertLessThanOrEqual(point.stats.deepest, Builder.deepestAllowed)
        XCTAssertEqual(Builder.build(field: Self.scene("slope").field, maxDepth: -3).stats.splits, 0)
        XCTAssertFalse(Map3DDrapeRefineMask(roads: [[], [1], [1, 2]]).refines(x: 1, z: 2))
        let mask = Map3DDrapeRefineMask(roads: [[-10, -10, -300, -10]])
        XCTAssertTrue(mask.refines(x: -150, z: 130))
        XCTAssertTrue(mask.refines(x: 120, z: -10))
        XCTAssertFalse(mask.refines(x: -150, z: 200))
        XCTAssertFalse(mask.refines(x: 200, z: -10))
    }

    // MARK: - Hong Kong's real ground

    /// The app's own heights round a place, the place at (0, 0).
    private static func hongKong(latitude: Double, longitude: Double, reach: Double) throws -> Grid {
        let heights = try HeightGrid(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/hongkong/heights.dat"), options: .mappedIfSafe))
        let projection = Map3DHorizonProjection(anchorLatitude: latitude, anchorLongitude: longitude, anchorX: 0, anchorZ: 0)
        let cell = heights.cellDegrees
        // A height is its cell's middle's.
        func x(_ column: Int) -> Double { projection.x(longitude: heights.west + (Double(column) + 0.5) * cell) }
        func z(_ row: Int) -> Double { projection.z(latitude: heights.north - (Double(row) + 0.5) * cell) }
        let left = Int(((projection.longitude(x: -reach) - heights.west) / cell - 0.5).rounded(.down))
        let right = Int(((projection.longitude(x: reach) - heights.west) / cell - 0.5).rounded(.up))
        let top = Int(((heights.north - projection.latitude(z: -reach)) / cell - 0.5).rounded(.down))
        let bottom = Int(((heights.north - projection.latitude(z: reach)) / cell - 0.5).rounded(.up))
        var reader = HeightGrid.Reader(heights)
        let grid = try XCTUnwrap(Grid(
            originX: x(left), originZ: z(top), stepX: (x(right) - x(left)) / Double(right - left), stepZ: (z(bottom) - z(top)) / Double(bottom - top),
            columns: right - left + 1, rows: bottom - top + 1,
            heights: (top...bottom).flatMap { row in (left...right).map { Int16(reader.height(row: row, column: $0)) } }
        ))
        // Mercator's rows are not quite evenly spaced; here they may as well be.
        for row in top...bottom { XCTAssertEqual(grid.originZ + grid.stepZ * Double(row - top), z(row), accuracy: 0.05) }
        return grid
    }

    /// Square quads of one size all over, split as the scene's ground is: how
    /// far they ride over the ground at most, sag under it, and the share of
    /// the ground they ride over by more than 4 cm.
    private static func evenly(_ field: Field, stepX: Double, stepZ: Double, originX: Double, originZ: Double, reach: Double) -> (over: Double, under: Double, share: Double) {
        var over = 0.0, under = 0.0, buried = 0, looked = 0
        for x in stride(from: -reach + 0.7, to: reach, by: 3.1) {
            for z in stride(from: -reach + 1.3, to: reach, by: 3.1) {
                let west = originX + ((x - originX) / stepX).rounded(.down) * stepX, north = originZ + ((z - originZ) / stepZ).rounded(.down) * stepZ
                let u = (x - west) / stepX, v = (z - north) / stepZ
                let nw = field.height(x: west, z: north), se = field.height(x: west + stepX, z: north + stepZ)
                let other = u >= v ? field.height(x: west + stepX, z: north) : field.height(x: west, z: north + stepZ)
                let plane = u >= v ? nw + (other - nw) * u + (se - other) * v : nw + (other - nw) * v + (se - other) * u
                let off = plane - field.height(x: x, z: z)
                over = max(over, off)
                under = max(under, -off)
                looked += 1
                if off > 0.04 { buried += 1 }
            }
        }
        return (over, under, Double(buried) / Double(looked))
    }

    /// The Mid-Levels, 5 to 519 m up within 600 m of the place, and the
    /// airport's reclaimed ground.
    func testHongKongsHillsideWithinFourCentimetres() throws {
        let reach = 250.0
        var perCell: [String: Double] = [:]
        for (name, latitude, longitude) in [("Mid-Levels", 22.27562, 114.15262), ("Chek Lap Kok", 22.3080, 113.9185)] {
            let grid = try Self.hongKong(latitude: latitude, longitude: longitude, reach: 600)
            let field = Field(grid: grid, rects: [Rect(minX: -reach, minZ: -reach, maxX: reach, maxZ: reach)])
            // A look between the places the builder looks at can be a little
            // further off in the feather, so ask for half a centimetre more.
            let mesh = Builder.build(field: field, burialToleranceM: 0.035, sagToleranceM: 0.035, maxDepth: 6)
            checkWhole(mesh, field, name)
            let worst = Self.worst(mesh, field)
            XCTAssertEqual(mesh.stats.capped, 0)
            XCTAssertLessThanOrEqual(worst.over, 0.04, name)
            XCTAssertLessThanOrEqual(worst.under, 0.04, name)
            perCell[name] = Double(mesh.triangleCount) / Double(mesh.stats.cells)
            let bytes = mesh.positions.count * 4 + mesh.indices.count * 4
            print("Adaptive drape \(name), \(grid.heights.min()!) to \(grid.heights.max()!) m, cells of \(grid.stepX) × \(grid.stepZ): \(mesh.triangleCount) triangles, \(bytes / 1_024) KB, over \(worst.over), under \(worst.under), \(mesh.stats)")
            let loose = Builder.build(field: field, burialToleranceM: 0.035, sagToleranceM: 0.10, maxDepth: 6), looseWorst = Self.worst(loose, field)
            print("  sagging up to 10 cm: \(loose.triangleCount) triangles, over \(looseWorst.over), under \(looseWorst.under)")
            XCTAssertLessThan(loose.triangleCount, mesh.triangleCount)

            // Quads of one size over the same ground.
            let side = 2 * (reach + field.feather)
            for step in [64.0, 32, 14] {
                let even = Self.evenly(field, stepX: step, stepZ: step, originX: -512, originZ: -512, reach: reach)
                print("  \(Int(step)) m quads: \(Int(2 * side * side / step / step)) triangles, over \(even.over), under \(even.under), \(even.share * 100) % over 4 cm")
                if name == "Mid-Levels" { XCTAssertGreaterThan(even.over, 1) }
            }
            // Every cell cut alike, over the boxes alone and with the feather:
            // the fewest that stay within 4 cm all over.
            var enough: Int?
            for depth in 0...5 {
                let parts = Double(1 << depth), triangles = mesh.stats.cells * 2 << (2 * depth)
                func even(_ reach: Double) -> (over: Double, under: Double, share: Double) {
                    Self.evenly(field, stepX: grid.stepX / parts, stepZ: grid.stepZ / parts, originX: grid.originX, originZ: grid.originZ, reach: reach)
                }
                let core = even(reach), all = even(reach + field.feather)
                print("  cells cut \(1 << depth) ways: \(triangles) triangles, in the box over \(core.over), under \(core.under); all, over \(all.over), under \(all.under), \(all.share * 100) % over 4 cm")
                if enough == nil, max(all.over, all.under) <= 0.04 { enough = triangles }
            }
            XCTAssertLessThan(mesh.triangleCount * 5, try XCTUnwrap(enough) * 2, "under two fifths of cutting every cell alike")
            // Where a cell's four postings are on one plane, two triangles are enough.
            let flat = (0..<(grid.rows - 1) * (grid.columns - 1)).filter { cell in
                let at = cell / (grid.columns - 1) * grid.columns + cell % (grid.columns - 1), h = grid.heights
                return Int(h[at]) + Int(h[at + grid.columns + 1]) == Int(h[at + 1]) + Int(h[at + grid.columns])
            }.count
            print("  \(flat) of \((grid.rows - 1) * (grid.columns - 1)) cells on one plane")
        }
        XCTAssertLessThan(try XCTUnwrap(perCell["Chek Lap Kok"]) * 10, try XCTUnwrap(perCell["Mid-Levels"]), "flat ground takes a tenth of the hillside's")
    }

    /// A landmark's 60 × 40 m grounds on the Mid-Levels' slope: level inside,
    /// and back on the hillside 200 m out without a step.
    func testALandmarksGroundsOnTheMidLevels() throws {
        let grid = try Self.hongKong(latitude: 22.27562, longitude: 114.15262, reach: 600)
        let level = grid.height(x: 0, z: 0).rounded()
        let ring: [Double] = [-30, -20, 30, -20, 30, 20, -30, 20]
        let field = Field(grid: grid, rects: [Rect(minX: -250, minZ: -250, maxX: 250, maxZ: 250)], sites: [Site(ring: ring, feather: 200, height: level)])
        var under = (least: Double.infinity, most: -Double.infinity)
        for x in stride(from: -30.0, through: 30, by: 2) {
            for z in stride(from: -20.0, through: 20, by: 2) {
                XCTAssertEqual(field.height(x: x, z: z), level, accuracy: 1e-9)
                under = (min(under.least, grid.height(x: x, z: z)), max(under.most, grid.height(x: x, z: z)))
            }
        }
        XCTAssertGreaterThan(under.most - under.least, 10, "the hillside under it is not level")
        var steepest = 0.0
        for way in 0..<16 {
            let angle = Double(way) * .pi / 8, east = cos(angle), south = sin(angle)
            var last = level
            for step in 0...2_400 {
                let out = Double(step) / 10, x = east * out, z = south * out
                let now = field.height(x: x, z: z)
                steepest = max(steepest, abs(now - last))
                last = now
            }
            XCTAssertEqual(last, grid.height(x: east * 240, z: south * 240), accuracy: 1e-9, "back on the hillside")
        }
        // 10 cm along, never more than a wall's slope: no step.
        XCTAssertLessThan(steepest, 0.15)
        let mesh = Builder.build(field: field, burialToleranceM: 0.035, sagToleranceM: 0.035, maxDepth: 6)
        checkWhole(mesh, field, "landmark")
        let corners = (0..<UInt32(mesh.vertexCount)).map { Self.corner(mesh, $0) }.filter { abs($0.x) <= 30 && abs($0.z) <= 20 }
        XCTAssertGreaterThanOrEqual(corners.count, 4)
        XCTAssertTrue(corners.allSatisfy { $0.y == level })
        let worst = Self.worst(mesh, field)
        XCTAssertLessThanOrEqual(max(worst.over, worst.under), 0.04)
        print("Adaptive drape landmark at \(level) m on \(under.least) to \(under.most) m: \(mesh.triangleCount) triangles, steepest \(steepest) m in 10 cm, off by \(worst)")
    }

    // MARK: - The same as Android's

    private static let fixture = root.appendingPathComponent("Android/app/src/test/resources/adaptive_drape_ios.txt")

    /// FNV-1a over the corners' numbers.
    private static func digest(_ indices: [UInt32]) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for index in indices {
            for byte in 0..<4 { hash = (hash ^ UInt64(index >> (8 * UInt32(byte)) & 0xFF)) &* 0x100_0000_01B3 }
        }
        return String(format: "%016llx", hash)
    }

    /// Of each scene: its heights at some places, what the mesh came to, and
    /// every vertex.
    private static func rows(_ scene: Scene) -> [String] {
        let mesh = scene.mesh, stats = mesh.stats
        let heights = places(scene).map { "H \($0.x) \($0.z) \(scene.field.weight(x: $0.x, z: $0.z)) \(scene.field.height(x: $0.x, z: $0.z))" }
        let counts = [stats.cells, stats.refinedCells, stats.splits, stats.leaves, stats.stitched, stats.deepest, stats.capped, mesh.vertexCount, mesh.triangleCount]
        return ["S \(scene.name) \(heights.count)"] + heights
            + ["M \(counts.map(String.init).joined(separator: " ")) \(digest(mesh.indices)) \(stats.worstBurial) \(stats.worstSag) \(mesh.originX) \(mesh.originZ)"]
            + (0..<mesh.vertexCount).map { "V \(mesh.positions[$0 * 3]) \(mesh.positions[$0 * 3 + 1]) \(mesh.positions[$0 * 3 + 2])" }
    }

    /// To write the file anew after a change of the rules, run with
    /// `ADAPTIVE_DRAPE_WRITE=1`.
    func testTheSameAsAndroids() throws {
        let made = Self.scenes.flatMap(Self.rows)
        if ProcessInfo.processInfo.environment["ADAPTIVE_DRAPE_WRITE"] != nil {
            try (made.joined(separator: "\n") + "\n").write(to: Self.fixture, atomically: true, encoding: .utf8)
        }
        let told = try String(contentsOf: Self.fixture, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(made.count, told.count)
        for (a, b) in zip(made, told) where a != b {
            let a = a.split(separator: " "), b = b.split(separator: " ")
            XCTAssertTrue(a.count == b.count && a[0] == b[0] && zip(a, b).allSatisfy { x, y in
                x == y || (Double(x).flatMap { x in Double(y).map { abs(x - $0) <= 1e-5 } } ?? false)
            }, "\(a) and \(b)")
        }
    }
}
