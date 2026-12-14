import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1463: Hong Kong's footbridges (`footbridges.dat`, Phase B4)
/// and man-made slopes (`slopes.dat`, Phase B5) read, placed and drawn:
/// ``HKFootbridges``, ``HKSlopes``, ``HK1980Grid`` and the walkways layer
/// of the 3D map.
@MainActor
final class HKFootbridgesAndSlopesTests: XCTestCase {
    private static let ground: Result<OverseasGround, Error> = Result { try HongKongMapTests.ground() }

    // MARK: The grid

    /// The grid's forward projection gives what the tools' `hk80_point`
    /// gives (`build_hk_road_levels.py`'s constants), and its inverse
    /// takes it back to well under a millionth of a degree.
    func testTheGridMatchesTheTools() {
        // (latitude, longitude) → (easting, northing), from the tools.
        let points: [(String, Double, Double, Double, Double)] = [
            ("Exchange Square", 22.284, 114.158, 834_323.7062, 816_123.7821),
            ("Tsuen Wan", 22.3712, 114.118, 830_205.4022, 825_781.1931),
            ("Tseung Kwan O", 22.3075, 114.26, 844_834.3060, 818_728.0324),
            ("Lantau west", 22.23, 113.85, 802_568.4899, 810_181.1714),
            ("Sha Tau Kok", 22.54, 114.22, 840_705.9712, 844_472.9977),
        ]
        for (name, latitude, longitude, easting, northing) in points {
            let grid = HK1980Grid.grid(latitude: latitude, longitude: longitude)
            XCTAssertEqual(grid.easting, easting, accuracy: 1e-3, name)
            XCTAssertEqual(grid.northing, northing, accuracy: 1e-3, name)
            let back = HK1980Grid.coordinate(easting: easting, northing: northing)
            XCTAssertEqual(back.latitude, latitude, accuracy: 1e-8, name)
            XCTAssertEqual(back.longitude, longitude, accuracy: 1e-8, name)
        }
        // Across the whole territory, there and back.
        for latitude in stride(from: 22.15, through: 22.56, by: 0.05) {
            for longitude in stride(from: 113.83, through: 114.44, by: 0.05) {
                let grid = HK1980Grid.grid(latitude: latitude, longitude: longitude)
                let back = HK1980Grid.coordinate(easting: grid.easting, northing: grid.northing)
                XCTAssertEqual(back.latitude, latitude, accuracy: 1e-6)
                XCTAssertEqual(back.longitude, longitude, accuracy: 1e-6)
            }
        }
    }

    // MARK: The files' formats

    private struct Bytes {
        var data = Data()
        mutating func u8(_ value: UInt8) { data.append(value) }
        mutating func u16(_ value: UInt16) { data.append(contentsOf: [UInt8(value & 0xFF), UInt8(value >> 8)]) }
        mutating func i16(_ value: Int16) { u16(UInt16(bitPattern: value)) }
        mutating func u32(_ value: UInt32) { (0..<4).forEach { data.append(UInt8((value >> (8 * UInt32($0))) & 0xFF)) } }
        mutating func i32(_ value: Int32) { u32(UInt32(bitPattern: value)) }
        mutating func text(_ value: String) {
            u8(UInt8(value.utf8.count))
            data.append(contentsOf: Array(value.utf8))
        }
        mutating func header(_ magic: String, version: UInt16 = 1, counts: (UInt32, UInt32, UInt32)) {
            data.append(contentsOf: Array(magic.utf8))
            u16(version)
            u16(0)
            [1, 2, 3, 4].forEach { i32(Int32($0)) }
            u32(counts.0)
            u32(counts.1)
            u32(counts.2)
            u32(0)
        }
    }

    /// One covered bridge of one line, and a staircase up to it.
    private static func footbridgeFile(rise: Int16 = 52, heading: Int16 = 900, magic: String = "HKFB", version: UInt16 = 1) -> Data {
        var bytes = Bytes()
        bytes.header(magic, version: version, counts: (1, 1, 2))
        bytes.u8(1)
        bytes.u8(3)
        bytes.u16(1)
        bytes.u16(30)
        bytes.i16(rise)
        bytes.u32(250)
        bytes.text("Test Bridge")
        bytes.text("測試天橋")
        bytes.u16(2)
        for (easting, level) in [(Int32(83_432_370), Int32(1_200)), (83_434_870, 1_210)] {
            bytes.i32(easting)
            bytes.i32(81_612_378)
            bytes.i32(level)
        }
        bytes.u32(0)
        bytes.u8(12)
        bytes.u8(0)
        bytes.i16(heading)
        bytes.i32(83_432_000)
        bytes.i32(81_612_378)
        bytes.i32(1_200)
        bytes.i32(600)
        return bytes.data
    }

    /// One cut slope with a wall, a square ring, and one wall line.
    private static func slopeFile(magic: String = "HKSL", surface: UInt8 = 2) -> Data {
        var bytes = Bytes()
        bytes.header(magic, counts: (1, 1, 4))
        bytes.u8(2)
        bytes.u8(surface)
        bytes.u8(50)
        bytes.u8(1)
        bytes.u16(123)
        bytes.u16(20)
        bytes.u16(4)
        bytes.i32(8_343_000)
        bytes.i32(8_161_000)
        for (de, dn) in [(Int16(100), Int16(0)), (0, 100), (-100, 0)] {
            bytes.i16(de)
            bytes.i16(dn)
        }
        bytes.i32(8_343_000)
        bytes.i32(8_161_000)
        bytes.i16(300)
        bytes.i16(400)
        bytes.u16(35)
        bytes.u8(70)
        bytes.u8(0)
        return bytes.data
    }

    func testAFootbridgeFileDecodes() throws {
        let file = try HKFootbridges(data: Self.footbridgeFile())
        XCTAssertEqual(file.bridges.count, 1)
        let bridge = try XCTUnwrap(file.bridges.first)
        XCTAssertEqual(bridge.category, .covered)
        XCTAssertEqual(bridge.corridor, 3)
        XCTAssertEqual(bridge.width, 3, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(bridge.rise), 5.2, accuracy: 1e-5)
        XCTAssertEqual(bridge.length, 25, accuracy: 1e-5)
        XCTAssertEqual(bridge.nameEN, "Test Bridge")
        XCTAssertEqual(bridge.nameTC, "測試天橋")
        XCTAssertEqual(file.lineVertices, [0..<2])
        XCTAssertEqual(file.lineBridges, [0])
        XCTAssertEqual(file.vertices.last, HKFootbridges.Vertex(easting: 83_434_870, northing: 81_612_378, level: 1_210))
        let landing = try XCTUnwrap(file.landings.first)
        XCTAssertEqual(landing.kind, .staircase)
        XCTAssertEqual(landing.heading, 900)
        XCTAssertEqual(landing.top - landing.foot, 600)
        // The deck's height over the ground unknown.
        XCTAssertNil(try HKFootbridges(data: Self.footbridgeFile(rise: HKFootbridges.unknownRise)).bridges.first?.rise)
    }

    /// A file cut short anywhere, with a byte too many, of another magic
    /// or version, or with a landing turned past a full circle is refused.
    func testADamagedFootbridgeFileThrows() {
        let file = Self.footbridgeFile()
        for size in 0..<file.count {
            XCTAssertThrowsError(try HKFootbridges(data: file.prefix(size)), "cut to \(size) bytes")
        }
        XCTAssertThrowsError(try HKFootbridges(data: file + Data([0])))
        XCTAssertThrowsError(try HKFootbridges(data: Self.footbridgeFile(magic: "HKFX")))
        XCTAssertThrowsError(try HKFootbridges(data: Self.footbridgeFile(version: 2)))
        XCTAssertThrowsError(try HKFootbridges(data: Self.footbridgeFile(heading: 3_600)))
        XCTAssertThrowsError(try HKFootbridges(data: Self.slopeFile()))
    }

    func testASlopeFileDecodes() throws {
        let file = try HKSlopes(data: Self.slopeFile())
        let face = try XCTUnwrap(file.faces.first)
        XCTAssertEqual(face.kind, .cutWithWall)
        XCTAssertEqual(face.surface, .hard)
        XCTAssertEqual(face.angle, 50)
        XCTAssertEqual(face.height, 12.3, accuracy: 1e-5)
        XCTAssertEqual(try XCTUnwrap(face.wallHeight), 2, accuracy: 1e-5)
        XCTAssertEqual(file.ringCorners, [0..<4])
        XCTAssertEqual(file.corners[2], HKSlopes.Corner(easting: 8_343_100, northing: 8_161_100))
        XCTAssertEqual(face.box.maxE, 8_343_100)
        let wall = try XCTUnwrap(file.walls.first)
        XCTAssertEqual(wall.length, 50, accuracy: 1e-9)
        XCTAssertEqual(wall.height, 3.5, accuracy: 1e-5)
        XCTAssertEqual(wall.angle, 70)
    }

    func testADamagedSlopeFileThrows() {
        let file = Self.slopeFile()
        for size in 0..<file.count {
            XCTAssertThrowsError(try HKSlopes(data: file.prefix(size)), "cut to \(size) bytes")
        }
        XCTAssertThrowsError(try HKSlopes(data: file + Data([0])))
        XCTAssertThrowsError(try HKSlopes(data: Self.slopeFile(magic: "HKSX")))
        XCTAssertThrowsError(try HKSlopes(data: Self.slopeFile(surface: 4)))
        XCTAssertThrowsError(try HKSlopes(data: Self.footbridgeFile()))
    }

    /// The download check refuses a footbridge or slope file of another
    /// version or whose end is zeros, and takes the pack's own.
    func testTheDownloadCheckKnowsTheFiles() throws {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        for name in ["footbridges", "slopes"] {
            let data = try pack.file(name, "dat")
            XCTAssertNil(MapPackFileCheck.problem(name: "\(name).dat", data: data), name)
            var zeroed = data
            zeroed.replaceSubrange((data.count - 100)..<data.count, with: Data(count: 100))
            XCTAssertNotNil(MapPackFileCheck.problem(name: "\(name).dat", data: zeroed), name)
            var other = data
            other[4] = 2
            XCTAssertNotNil(MapPackFileCheck.problem(name: "\(name).dat", data: other), name)
        }
    }

    // MARK: The pack's files

    /// The pack's files read whole: every bridge, landing, face and wall
    /// the tools wrote, by kind, and they go with Hong Kong's ground.
    func testThePacksFilesLoad() throws {
        let ground = try Self.ground.get()
        let heights = try XCTUnwrap(ground.heights)
        let bridges = try XCTUnwrap(heights.footbridges)
        let slopes = try XCTUnwrap(heights.slopes)
        XCTAssertEqual(bridges.bridges.count, 1_436)
        XCTAssertEqual(bridges.landings.count, 1_216)
        XCTAssertEqual(bridges.vertices.count, 25_199)
        XCTAssertEqual(bridges.bridges.filter { $0.rise == nil }.count, 399)
        let categories = Dictionary(grouping: bridges.bridges, by: \.category).mapValues(\.count)
        XCTAssertEqual(categories, [.open: 422, .covered: 951, .enclosed: 63])
        let kinds = Dictionary(grouping: bridges.landings, by: \.kind).mapValues(\.count)
        XCTAssertEqual(kinds, [.staircase: 808, .ramp: 241, .escalator: 142, .lift: 25])
        XCTAssertEqual(slopes.faces.count, 49_476)
        XCTAssertEqual(slopes.walls.count, 1_563)
        XCTAssertEqual(slopes.corners.count, 522_979)
        let surfaces = Dictionary(grouping: slopes.faces, by: \.surface).mapValues(\.count)
        XCTAssertEqual(surfaces, [.green: 12_826, .hard: 25_547, .wall: 11_103])
        let classes = Dictionary(grouping: slopes.faces, by: \.kind).mapValues(\.count)
        XCTAssertEqual(classes, [.cut: 27_744, .cutWithWall: 6_709, .fill: 8_794, .fillWithWall: 4_666, .wall: 1_563])
    }

    /// No other map's pack has them.
    func testOtherMapsHaveNone() throws {
        for city in [OverseasMap.rovaniemi, .fukuoka] {
            guard let pack = HongKongRailwaysTests.pack(city) else { continue }
            XCTAssertFalse(FileManager.default.fileExists(atPath: pack.url(of: "footbridges.dat").path), "\(city)")
            XCTAssertFalse(FileManager.default.fileExists(atPath: pack.url(of: "slopes.dat").path), "\(city)")
        }
    }

    /// The index gives each line and landing to one block alone: four
    /// blocks' lines are the lines of the region they make, in the file's
    /// order, the same every time.
    func testTheIndexSplitsTheMapIntoBlocks() throws {
        let ground = try Self.ground.get()
        let heights = try XCTUnwrap(ground.heights)
        let bridges = try XCTUnwrap(heights.footbridges), slopes = try XCTUnwrap(heights.slopes)
        let world = GameWorld.newOverseasGame(ground)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        // Central to Admiralty, some 2 km a side.
        let a = frame.worldPosition(latitude: 22.272, longitude: 114.148), b = frame.worldPosition(latitude: 22.290, longitude: 114.168)
        let region = WorldRegion(minX: min(a.x, b.x), minY: min(a.y, b.y), maxX: max(a.x, b.x), maxY: max(a.y, b.y))
        let midX = (region.minX + region.maxX) / 2, midY = (region.minY + region.maxY) / 2
        let blocks = [WorldRegion(minX: region.minX, minY: region.minY, maxX: midX, maxY: midY),
                      WorldRegion(minX: midX, minY: region.minY, maxX: region.maxX, maxY: midY),
                      WorldRegion(minX: region.minX, minY: midY, maxX: midX, maxY: region.maxY),
                      WorldRegion(minX: midX, minY: midY, maxX: region.maxX, maxY: region.maxY)]
        let lines = bridges.lineNumbers(in: region, frame: frame)
        XCTAssertGreaterThan(lines.count, 100, "Central's footbridges")
        XCTAssertEqual(lines, lines.sorted())
        XCTAssertEqual(bridges.lineNumbers(in: region, frame: frame), lines)
        let apart = blocks.map { bridges.lineNumbers(in: $0, frame: frame) }
        XCTAssertEqual(apart.flatMap { $0 }.sorted(), lines)
        XCTAssertEqual(Set(apart.flatMap { $0 }).count, lines.count, "each line in one block")
        let landings = bridges.landingNumbers(in: region, frame: frame)
        XCTAssertGreaterThan(landings.count, 20)
        XCTAssertEqual(blocks.flatMap { bridges.landingNumbers(in: $0, frame: frame) }.sorted(), landings)
        let faces = slopes.faceNumbers(in: region, frame: frame)
        XCTAssertGreaterThan(faces.count, 100, "the Mid-Levels' slopes")
        XCTAssertEqual(faces, faces.sorted())
        XCTAssertEqual(slopes.faceNumbers(in: region, frame: frame), faces)
        XCTAssertEqual(slopes.wallNumbers(in: region, frame: frame), slopes.wallNumbers(in: region, frame: frame))
    }

    // MARK: The 3D map

    /// The rules of a deck's height and a landing's run.
    func testDecksStandClearOfTheGround() {
        typealias Builder = Map3DScene.Builder
        XCTAssertEqual(Builder.walkwayDeck(level: 12, ground: 5, clearance: Builder.walkwayClearance), 12)
        XCTAssertEqual(Builder.walkwayDeck(level: 3, ground: 5, clearance: Builder.walkwayUnknownClearance), 10.2, accuracy: 1e-5)
        XCTAssertEqual(Builder.landingRun(.staircase, rise: 6.2), 10, accuracy: 0.01)
        XCTAssertEqual(Builder.landingRun(.ramp, rise: 6), Builder.longestRamp)
        XCTAssertGreaterThan(Builder.landingRun(.escalator, rise: 6), Builder.landingRun(.staircase, rise: 6))
        XCTAssertEqual(Builder.slopeLook(.green).colour, Map3DPalette.embankment)
        XCTAssertEqual(Builder.slopeLook(.hard).colour, Map3DPalette.concrete)
        XCTAssertGreaterThan(Builder.slopeLift, Builder.lift(of: Map3DBaseMap.Cover.water))
        XCTAssertLessThan(Builder.slopeLift, Builder.sidewalkLift)
    }

    /// Central's footbridges, landings, slopes and walls drawn: the
    /// bridges and slopes with the city in full, the landings only close
    /// up, nothing in the far view or the ground; walls beside a road
    /// left to the road's own (decision 1182); no point off the map; the
    /// blocks built apart the whole scene's (decision 359).
    func testCentralIsDrawnTheSameApartAndWhole() throws {
        let ground = try Self.ground.get()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: 22.2810, longitude: 114.1570)
        let tiles = try HongKongBaseMapTests.tiles()
        let origin = (x: at.x.rounded(), y: at.y.rounded())
        let grid = Map3DStreaming(originX: origin.x, originY: origin.y, map: WorldRegion(bounds: world.bounds))
        typealias Key = Map3DStreaming.Key
        let whole = try XCTUnwrap(grid.region(of: [Key(column: -2, row: -2), Key(column: 1, row: 1)]))
        let scene = Map3DScene(world: world, snapshot: nil, skyline: nil, frame: (whole, origin.x, origin.y), baseMap: tiles,
                               cityTiles: [], heights: ground.heights, lineBands: nil, railways: nil, temples: nil)
        let drawn = scene.hongKongWalkways
        XCTAssertGreaterThan(drawn.lines[.covered] ?? 0, 0, "\(drawn)")
        XCTAssertGreaterThan(drawn.lines[.open] ?? 0, 0, "\(drawn)")
        XCTAssertGreaterThan(drawn.landings.values.reduce(0, +), 0, "\(drawn)")
        XCTAssertGreaterThan(drawn.slopeTriangles, 0, "\(drawn)")
        XCTAssertGreaterThan(drawn.wallPieces, 0, "\(drawn)")
        XCTAssertGreaterThan(drawn.wallPiecesBesideRoads, 0, "decision 1182: the roads lay their own walls; \(drawn)")
        let layer = try XCTUnwrap(scene.layers.first { $0.layer == "Hong Kong footbridges and slopes" })
        XCTAssertGreaterThan(layer.near, 0)
        XCTAssertGreaterThan(layer.close, 0, "the landings")
        XCTAssertEqual(layer.base, 0)
        XCTAssertEqual(layer.far, 0)
        XCTAssertEqual(layer.boxes, 0)
        for chunk in scene.chunks {
            for vertex in chunk.mesh.vertices + chunk.close.vertices {
                XCTAssertTrue(vertex.x.isFinite && vertex.y.isFinite && vertex.z.isFinite, "(\(chunk.column), \(chunk.row))")
            }
        }
        let inner = (-1...0).flatMap { row in (-1...0).map { Key(column: $0, row: row) } }
        var apart: [Map3DScene.Chunk] = []
        for block in [inner.filter { $0.column < 0 }, inner.filter { $0.column >= 0 }] {
            apart += Map3DScene.chunks(block, of: grid, world: world, baseMap: tiles, heights: ground.heights)
        }
        let wholeChunks = Dictionary(uniqueKeysWithValues: scene.chunks.map { (Key(column: $0.column, row: $0.row), $0) })
        XCTAssertEqual(Set(apart.map { Key(column: $0.column, row: $0.row) }), Set(inner).intersection(wholeChunks.keys))
        for chunk in apart {
            let key = Key(column: chunk.column, row: chunk.row)
            let same = try XCTUnwrap(wholeChunks[key])
            XCTAssertEqual(chunk.mesh.vertices, same.mesh.vertices, "\(key)")
            XCTAssertEqual(chunk.mesh.indices, same.mesh.indices, "\(key)")
            XCTAssertEqual(chunk.baseIndexCount, same.baseIndexCount, "\(key)")
            XCTAssertEqual(chunk.close.vertices, same.close.vertices, "\(key)")
            XCTAssertEqual(chunk.close.indices, same.close.indices, "\(key)")
            XCTAssertEqual(chunk.far.vertices, same.far.vertices, "\(key)")
            XCTAssertEqual(chunk.cityTops, same.cityTops, "\(key)")
        }
    }
}
