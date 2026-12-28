import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2363: the real mountains round the 3D map, 3 to 35 km off.
/// Android's `Map3DHorizonRingsEngineTest.kt` builds the same nine made-up
/// maps from the same rules and compares them with `horizon_rings_ios.txt`,
/// which this file writes.
final class Map3DHorizonRingsTests: XCTestCase {
    typealias Rings = Map3DHorizonRings

    // MARK: - Made-up maps

    /// A map of heights worked out in whole numbers, so both platforms make
    /// the same bytes.
    struct Land {
        var north = 24.0, west = 121.0, cell = 0.005, rows = 240, columns = 240
        /// Every cell at least this high.
        var floor = 0
        /// Hills: middle row and column, height, and how fast they fall.
        var hills: [(row: Int, column: Int, height: Int, fall: Int)] = []
        /// Sea from this column on.
        var seaFrom = Int.max

        func height(_ row: Int, _ column: Int) -> Int16 {
            guard column < seaFrom else { return 0 }
            return Int16(hills.reduce(floor) { best, hill in
                let down = row - hill.row, across = column - hill.column
                return max(best, hill.height - (down * down + across * across) * hill.fall)
            })
        }

        var file: Data {
            Map3DHorizonRingsTests.file(north: north, west: west, cell: cell, rows: (0..<rows).map { row in (0..<columns).map { height(row, $0) } })
        }
    }

    /// The bytes of a `TWHG` v1 file.
    static func file(north: Double = 24, west: Double = 121, cell: Double = 0.25, rows: [[Int16]]) -> Data {
        var bytes = Array("TWHG".utf8)
        func little(_ value: UInt64, _ size: Int) { bytes += (0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * UInt64($0))) } }
        var body: [UInt8] = [], offsets = [0]
        func varint(_ value: Int) {
            var value = value
            while value >= 0x80 {
                body.append(UInt8(value & 0x7F) | 0x80)
                value >>= 7
            }
            body.append(UInt8(value))
        }
        for row in rows {
            var last = 0, column = 0
            while column < row.count {
                let now = Int(row[column])
                if now == last {
                    var end = column
                    while end < row.count, Int(row[end]) == last { end += 1 }
                    body.append(0)
                    varint(end - column)
                    column = end
                } else {
                    varint(((now - last) << 1) ^ ((now - last) >> 63))
                    last = now
                    column += 1
                }
            }
            offsets.append(body.count)
        }
        little(1, 2)
        little(0, 2)
        for number in [north, west, cell] { little(number.bitPattern, 8) }
        little(UInt64(rows.count), 4)
        little(UInt64(rows[0].count), 4)
        for offset in offsets { little(UInt64(offset), 4) }
        return Data(bytes + body)
    }

    struct Case {
        let name: String
        let land: Land
        let latitude: Double, longitude: Double
        let eyeY: Double
        var placeMinimum = Rings.nearestPlace
        var strip: Rings.BuiltStrip?
        let air: Map3DHorizonAir
        var beacons: [Map3DHorizonBeacon] = []

        var projection: Map3DHorizonProjection {
            Map3DHorizonProjection(anchorLatitude: latitude + 0.031, anchorLongitude: longitude - 0.047, anchorX: 8_192, anchorZ: 8_192)
        }
    }

    static func air(_ region: Rings.Region = .taiwan, fog: SIMD3<Double> = SIMD3(0.87, 0.9, 0.91), fogFar: Double = 1, night: Double = 0,
                    sun: Map3DHorizonAir.Sun? = nil) -> Map3DHorizonAir {
        Map3DHorizonAir(fogColour: fog, fogFar: fogFar, ridgeColour: Rings.ridgeColour(region, night: night), sun: sun)
    }

    static let nightFog = SIMD3<Double>(0.118, 0.247, 0.294)

    /// `Map3DHorizonRingsEngineTest.kt` has the same nine.
    static let cases: [Case] = [
        Case(name: "plain", land: Land(floor: 30), latitude: 23.4037, longitude: 121.6021, eyeY: 60, air: air()),
        Case(name: "cone", land: Land(floor: 5, hills: [(100, 120, 1_000, 6)]), latitude: 23.4037, longitude: 121.6021, eyeY: 60, air: air()),
        Case(name: "range", land: Land(floor: 40, hills: [(80, 60, 1_500, 5), (75, 105, 2_600, 3), (84, 150, 1_900, 9), (160, 130, 700, 2)]),
             latitude: 23.4037, longitude: 121.6021, eyeY: 420, air: air(.kansai)),
        Case(name: "island", land: Land(hills: [(118, 134, 480, 40), (60, 60, 900, 7)], seaFrom: 170), latitude: 23.4037, longitude: 121.6021,
             eyeY: 90, air: air(.hongKong)),
        Case(name: "edge", land: Land(rows: 199, columns: 197, floor: 300, hills: [(3, 100, 1_200, 4)]), latitude: 23.9037, longitude: 121.4521,
             eyeY: 330, air: air(.kyushu)),
        Case(name: "night", land: Land(floor: 8, hills: [(105, 122, 950, 9), (140, 170, 1_700, 3)]), latitude: 23.4037, longitude: 121.6021, eyeY: 45,
             air: air(fog: nightFog, night: 1),
             beacons: [Map3DHorizonBeacon(azimuth: 0.02, distance: 4_100, luma: 0.185), Map3DHorizonBeacon(azimuth: 6.27, distance: 5_000, luma: 0.16),
                       Map3DHorizonBeacon(azimuth: 2.0, distance: 9_000, luma: 0.205), Map3DHorizonBeacon(azimuth: -1.2, distance: 3_600, luma: 0.02)]),
        Case(name: "rain", land: Land(north: 67.0, west: 25.0, rows: 200, columns: 320, floor: 90, hills: [(70, 160, 480, 1), (120, 230, 390, 2)]),
             latitude: 66.5039, longitude: 25.7294, eyeY: 140, air: air(.lapland, fogFar: 0.76)),
        Case(name: "lowSun", land: Land(floor: 60, hills: [(118, 80, 1_100, 4), (128, 40, 1_800, 2)]), latitude: 23.4037, longitude: 121.6021, eyeY: 85,
             air: air(.kyushu, fog: SIMD3(0.96, 0.73, 0.55), fogFar: 0.84, night: 0.12,
                      sun: .init(direction: SIMD3(-0.95, 0.09, 0.3), colour: SIMD3(1, 0.7, 0.46)))),
        Case(name: "pushed", land: Land(floor: 20, hills: [(112, 126, 800, 14), (90, 150, 1_400, 5)]), latitude: 23.4037, longitude: 121.6021, eyeY: 800,
             placeMinimum: Rings.placeMinimum(eyeToTarget: 1_400, edgeReach: 5_500), strip: Rings.BuiltStrip(azimuth: 0.7, reach: 9_500, halfWidth: 1_500),
             air: air()),
    ]

    private struct Made {
        let land: Case
        let grid: HeightGrid
        let window: Map3DHorizonWindow
        let rings: Rings
        let vertices: [Map3DCompactVertex]
    }

    private static let made: [Made] = cases.map { land in
        do {
            let grid = try HeightGrid(data: land.land.file)
            let projection = land.projection
            let x = projection.x(longitude: land.longitude), z = projection.z(latitude: land.latitude)
            let window = try XCTUnwrap(Map3DHorizonWindow(grid: grid, projection: projection, centreX: x, centreZ: z))
            let rings = try XCTUnwrap(Rings(window: window, eyeX: x, eyeY: land.eyeY, eyeZ: z, placeMinimum: land.placeMinimum, strip: land.strip))
            return Made(land: land, grid: grid, window: window, rings: rings, vertices: rings.vertices(air: land.air, beacons: land.beacons))
        } catch {
            fatalError("\(land.name): \(error)")
        }
    }

    private static func made(_ name: String) -> Made { made.first { $0.land.name == name }! }

    private static func colour(_ vertex: Map3DCompactVertex) -> SIMD3<Double> {
        SIMD3(Double(vertex.color & 0xFF), Double(vertex.color >> 8 & 0xFF), Double(vertex.color >> 16 & 0xFF)) / 255
    }

    // MARK: - The shape

    func testEveryRingHasTheSameShape() {
        XCTAssertEqual(Rings.vertexCount, 1_548)
        XCTAssertEqual(Rings.triangleCount, 2_048)
        XCTAssertEqual(Rings.indices.count, 6_144)
        XCTAssertEqual(Set(Rings.indices).count, 1_548, "every vertex is drawn")
        XCTAssertEqual(Rings.indices.max(), 1_547)
        for made in Self.made {
            let name = made.land.name, vertices = made.vertices
            XCTAssertEqual(vertices.count, 1_548, name)
            XCTAssertTrue(vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }, name)
            XCTAssertTrue(vertices.allSatisfy { $0.color >> 24 == 253 }, name)
            XCTAssertTrue(vertices.allSatisfy { hypotf($0.x, $0.z) < Float(Rings.farPlane) }, name)
            for triangle in stride(from: 0, to: Rings.indices.count, by: 3) {
                let (a, b, c) = (vertices[Int(Rings.indices[triangle])], vertices[Int(Rings.indices[triangle + 1])], vertices[Int(Rings.indices[triangle + 2])])
                let p = Map3DPoint(a.x, a.y, a.z), q = Map3DPoint(b.x, b.y, b.z), r = Map3DPoint(c.x, c.y, c.z)
                let normal = (q - p).cross(r - p)
                XCTAssertGreaterThan(normal.length, 100, "\(name) \(triangle / 3): no area")
                // The eye is at x and z 0, in front of it.
                XCTAssertLessThan(normal.x * p.x + normal.z * p.z, 0, "\(name) \(triangle / 3): faces away from the eye")
            }
        }
    }

    /// The last column is the first one again, so no gap shows due north.
    func testTheRingsClose() {
        for made in Self.made {
            for ring in 0..<4 {
                for row in 0..<3 {
                    XCTAssertEqual(made.vertices[ring * 387 + row], made.vertices[ring * 387 + 128 * 3 + row], made.land.name)
                }
            }
        }
        // The smoothing goes round it too.
        let ring = Array(Self.made("range").rings.columns[128..<256])
        let around = (ring[127].rawElevation + 2 * ring[0].rawElevation + ring[1].rawElevation) / 4
        XCTAssertEqual(ring[0].elevation, max(around, ring[0].rawElevation - 0.15 * abs(ring[0].rawElevation)), accuracy: 1e-12)
    }

    /// North is -z, east +x: a hill north of the eye stands in segment 0,
    /// one to the east in segment 32.
    func testTheRingsFaceTheWayTheMapDoes() throws {
        for (row, column, segment) in [(100, 120, 0), (120, 140, 32), (140, 120, 64), (120, 100, 96)] {
            let land = Land(hills: [(row, column, 900, 20)])
            let grid = try HeightGrid(data: land.file)
            // The eye over cell (120, 120)'s middle.
            let projection = Map3DHorizonProjection(anchorLatitude: 23.3975, anchorLongitude: 121.6025, anchorX: 0, anchorZ: 0)
            let window = try XCTUnwrap(Map3DHorizonWindow(grid: grid, projection: projection, centreX: 0, centreZ: 0))
            let rings = try XCTUnwrap(Rings(window: window, eyeX: 0, eyeY: 10, eyeZ: 0))
            let highest = try XCTUnwrap(rings.columns.indices.max { rings.columns[$0].rawElevation < rings.columns[$1].rawElevation })
            let apart = (highest % 128 - segment + 128) % 128
            XCTAssertTrue(apart <= 3 || apart >= 125, "\(segment): \(highest % 128)")
            let vertex = rings.vertices(air: Self.air())[(highest / 128 * 129 + highest % 128) * 3]
            let way = Double(segment) / 128 * 2 * Double.pi
            XCTAssertGreaterThan(Double(vertex.x) * sin(way) - Double(vertex.z) * cos(way), 7_000)
        }
    }

    func testTheEarthCurvesAwayAndTheAirBendsLightBack() {
        XCTAssertEqual(Rings.effectiveRadius, 7_322_988.5, accuracy: 0.1)
        XCTAssertEqual(Rings.drop(at: 35_000), 83.64, accuracy: 0.01)
        XCTAssertEqual(Rings.drop(at: 3_000), 0.61, accuracy: 0.01)
    }

    // MARK: - The heights' window

    /// Reading the window leaves the rows the near ground is built from as
    /// they were.
    func testTheWindowTouchesNoRowTheNearGroundUses() throws {
        let land = Self.cases[2]
        let grid = try HeightGrid(data: land.land.file)
        for row in 100..<103 { _ = grid.height(latitude: grid.north - (Double(row) + 0.6) * grid.cellDegrees, longitude: 121.6) }
        let held = grid.rowMemo.heldRows
        XCTAssertEqual(held, [100, 101, 102, 103])
        let projection = land.projection
        XCTAssertNotNil(Map3DHorizonWindow(grid: grid, projection: projection, centreX: 8_192, centreZ: 8_192))
        XCTAssertEqual(grid.rowMemo.heldRows, held)
        let fresh = try HeightGrid(data: land.land.file)
        XCTAssertNotNil(Map3DHorizonWindow(grid: fresh, projection: projection, centreX: 8_192, centreZ: 8_192))
        XCTAssertTrue(fresh.rowMemo.heldRows.isEmpty)
    }

    /// Each square is the highest of its cells, the squares at the end of
    /// the file of the one to three cells left there, and none past it.
    func testASquareIsTheHighestOfItsCells() throws {
        func height(_ row: Int, _ column: Int) -> Int16 { Int16((row * 37 + column * 53) % 97 - 20) }
        let rows = (0..<10).map { row in (0..<11).map { height(row, $0) } }
        let grid = try HeightGrid(data: Self.file(rows: rows))
        let squares = grid.blockMaxima(rows: 0..<4, columns: 0..<4)
        for down in 0..<4 {
            for across in 0..<4 {
                var cells: [Int16] = []
                for row in 0..<10 where row / 4 == down {
                    for column in 0..<11 where column / 4 == across { cells.append(height(row, column)) }
                }
                XCTAssertEqual(squares[down * 4 + across], cells.max() ?? 0, "\(down), \(across)")
            }
        }
        XCTAssertEqual(grid.blockMaxima(rows: 1..<3, columns: 1..<3), [squares[5], squares[6], squares[9], squares[10]])
        XCTAssertEqual(grid.blockMaxima(rows: 0..<0, columns: 0..<3), [])
        // All under the sea stays under it; a row that does not decode is 0.
        let low = try HeightGrid(data: Self.file(rows: [[-9, -7, -8, -9]]))
        XCTAssertEqual(low.blockMaxima(rows: 0..<1, columns: 0..<1), [-7])
        var broken = Self.file(rows: [[40, 50, 60, 70]])
        broken[broken.count - 1] |= 0x80
        XCTAssertNil(try HeightGrid(data: broken).row(0))
        XCTAssertEqual(try HeightGrid(data: broken).blockMaxima(rows: 0..<1, columns: 0..<1), [0])
    }

    /// The ground sinks to the sea over the file's last 2 km, and off the
    /// file there is none.
    func testTheGroundSinksToTheSeaAtTheFilesEdge() throws {
        let made = Self.made("edge"), window = made.window, projection = made.land.projection
        let x = projection.x(longitude: 121.8), north = projection.z(latitude: 24)
        XCTAssertEqual(window.height(x: x, z: north - 1), 0)
        XCTAssertEqual(window.height(x: x, z: north), 0)
        XCTAssertEqual(window.height(x: x, z: north + 1_000), 150, accuracy: 0.01)
        XCTAssertEqual(window.height(x: x, z: north + 2_001), 300)
        var last = 0.0
        for metres in stride(from: 0.0, through: 2_000, by: 50) {
            let height = window.height(x: x, z: north + metres)
            XCTAssertGreaterThanOrEqual(height, last)
            XCTAssertLessThan(height - last, 12, "no cliff")
            last = height
        }
        // The east edge, where 197 columns leave one to the last square.
        let east = projection.x(longitude: 121 + 197 * 0.005), z = projection.z(latitude: 23.7)
        let atEdge = try XCTUnwrap(Map3DHorizonWindow(grid: made.grid, projection: projection, centreX: east, centreZ: z))
        XCTAssertEqual(atEdge.height(x: east + 0.01, z: z), 0)
        XCTAssertEqual(atEdge.height(x: east - 1_000, z: z), 150, accuracy: 0.01)
        // Two windows agree wherever both reach.
        for step in 0..<60 {
            let x = east - 20_000 - Double(step) * 311, z = z + Double(step) * 397
            XCTAssertEqual(atEdge.height(x: x, z: z), window.height(x: x, z: z), accuracy: 1e-9)
        }
    }

    /// A place with none of the file round it has no window and no rings;
    /// an eye that is nowhere none either.
    func testNoHeightsNoRings() throws {
        let made = Self.made("plain")
        XCTAssertNil(Map3DHorizonWindow(grid: made.grid, projection: made.land.projection, centreX: 400_000, centreZ: 0))
        XCTAssertNil(Map3DHorizonWindow(grid: made.grid, projection: made.land.projection, centreX: .nan, centreZ: 0))
        XCTAssertNil(Rings(window: made.window, eyeX: 0, eyeY: .infinity, eyeZ: 0))
        // Nothing but sea: every vertex the fog's colour, and it says so.
        let sea = try HeightGrid(data: Land().file)
        let window = try XCTUnwrap(Map3DHorizonWindow(grid: sea, projection: made.land.projection, centreX: 0, centreZ: 0))
        let rings = try XCTUnwrap(Rings(window: window, eyeX: 0, eyeY: 50, eyeZ: 0))
        XCTAssertFalse(rings.hasLand)
        XCTAssertTrue(made.rings.hasLand)
        XCTAssertEqual(Set(rings.vertices(air: Self.air(), beacons: Self.cases[5].beacons).map(\.color)).count, 1)
    }

    // MARK: - The ridges

    /// The sea is not a wall: its curtain stands at the curved sea's own
    /// height and is the fog's colour.
    func testTheSeaStaysFlat() {
        let made = Self.made("island"), columns = made.rings.columns
        let sea = columns.indices.filter { columns[$0].isSea }
        XCTAssertGreaterThan(sea.count, 100)
        XCTAssertLessThan(sea.count, 500)
        for index in sea {
            XCTAssertLessThan(columns[index].ground, 1)
            XCTAssertEqual(columns[index].ridge, -Rings.drop(at: columns[index].place), accuracy: 1e-9)
            let vertex = made.vertices[(index / 128 * 129 + index % 128) * 3]
            XCTAssertEqual(vertex.color, Rings.packed(made.land.air.fogColour, push: []))
        }
    }

    func testSmoothingKeepsThePeaks() {
        for made in Self.made {
            for ring in 0..<4 {
                let columns = Array(made.rings.columns[(ring * 128)..<(ring * 128 + 128)])
                for (segment, column) in columns.enumerated() where !column.isSea {
                    let raw = column.rawElevation
                    XCTAssertGreaterThanOrEqual(column.elevation, raw - 0.15 * abs(raw) - 1e-12, made.land.name)
                    let blend = (columns[(segment + 127) % 128].rawElevation + 2 * raw + columns[(segment + 1) % 128].rawElevation) / 4
                    XCTAssertEqual(column.elevation, max(blend, raw - 0.15 * abs(raw)), accuracy: 1e-12)
                }
            }
        }
        // It smooths: the steps round the ring come to less than before.
        let columns = Array(Self.made("range").rings.columns[128..<256])
        func steps(_ value: (Rings.Column) -> Double) -> Double {
            columns.indices.reduce(0) { $0 + abs(value(columns[$1]) - value(columns[($1 + 1) % 128])) }
        }
        XCTAssertLessThan(steps(\.elevation), steps(\.rawElevation))
    }

    /// A curtain pushed out past the built land is seen at the same angle,
    /// and rings pushed to one place do not share it.
    func testNoCurtainStandsInTheBuiltLand() {
        XCTAssertEqual(Rings.placeMinimum(eyeToTarget: 200, edgeReach: 2_000), 3_300)
        XCTAssertEqual(Rings.placeMinimum(eyeToTarget: 1_400, edgeReach: 5_500), 7_200)
        for made in Self.made {
            let columns = made.rings.columns
            for (index, column) in columns.enumerated() {
                XCTAssertGreaterThanOrEqual(column.place, made.land.placeMinimum)
                XCTAssertGreaterThanOrEqual(column.place, column.distance)
                if !column.isSea { XCTAssertEqual(atan2(column.ridge - made.land.eyeY, column.place), column.elevation, accuracy: 1e-12) }
                XCTAssertLessThanOrEqual(column.foot, column.ridge - 30 + 1e-9)
                if index >= 128 { XCTAssertGreaterThan(column.place, columns[index - 128].place) }
            }
        }
        // Along the strip the nearest ring stands past its end, 9.5 km off.
        let pushed = Self.made("pushed").rings.columns
        XCTAssertEqual(pushed[14].place, 9_800, accuracy: 20)
        XCTAssertEqual(pushed[60].place, 7_200, accuracy: 1e-9, "not behind the eye")
        let far = Self.made("plain")
        let rings = Rings(window: far.window, eyeX: 0, eyeY: 9_000, eyeZ: 0, placeMinimum: 60_000)
        XCTAssertTrue(rings!.columns.allSatisfy { $0.place < Rings.farPlane && $0.foot < $0.ridge })
    }

    func testWhenToWorkItOutAgain() {
        XCTAssertFalse(Rings.shouldRebuildRing(eyeMove: 800, eyeYDelta: -200))
        XCTAssertTrue(Rings.shouldRebuildRing(eyeMove: 801, eyeYDelta: 0))
        XCTAssertTrue(Rings.shouldRebuildRing(eyeMove: 0, eyeYDelta: -201))
        XCTAssertFalse(Rings.shouldRebuildWindow(distanceFromWindowCentre: 10_000))
        XCTAssertTrue(Rings.shouldRebuildWindow(distanceFromWindowCentre: 10_001))
        XCTAssertTrue(Rings.shouldDraw(topRayElevation: -2))
        XCTAssertFalse(Rings.shouldDraw(topRayElevation: -2.01))
        XCTAssertEqual(Rings.farPlane, 40_000)
    }

    // MARK: - The air

    func testTheAirTakesTheFarMountains() {
        XCTAssertEqual(Rings.clear(at: 3_000, fogFar: 1), 0.62)
        XCTAssertEqual(Rings.clear(at: 19_500, fogFar: 1), 0.62 / M_E, accuracy: 1e-12)
        XCTAssertEqual(Rings.clear(at: 19_500, fogFar: 0.76), 0.62 * exp(-1 / 0.5776), accuracy: 1e-12)
        XCTAssertEqual(Rings.clear(at: 19_500, fogFar: 0.84), 0.62 * exp(-1 / 0.7056), accuracy: 1e-12)
        XCTAssertTrue(Rings.clear(at: 35_000, fogFar: 0).isFinite)
        // Paler ring by ring, and from the ridge down to the foot.
        let made = Self.made("plain"), fog = Rings.luma(made.land.air.fogColour)
        var last = 1.0
        for ring in 0..<4 {
            let rows = (0..<3).map { fog - Rings.luma(Self.colour(made.vertices[ring * 387 + 30 + $0])) }
            XCTAssertLessThan(rows[0], last)
            XCTAssertGreaterThan(rows[0], rows[1])
            XCTAssertGreaterThan(rows[1], rows[2])
            XCTAssertGreaterThan(rows[2], 0)
            last = rows[0]
        }
        // Darker than the sky by day and by night, everywhere.
        for region in Rings.Region.allCases {
            XCTAssertLessThan(Rings.luma(Rings.ridgeColour(region, night: 0)), 0.6)
            XCTAssertLessThan(Rings.luma(Rings.ridgeColour(region, night: 1)), Rings.luma(Self.nightFog))
        }
    }

    func testTheLowSunLightsTheAirTowardIt() {
        let west = SIMD3<Double>(-0.99, 0.08, 0)
        XCTAssertGreaterThan(Rings.scatter(azimuth: 1.5 * .pi, clear: 0.3, sun: west), 0.2)
        XCTAssertEqual(Rings.scatter(azimuth: 0.5 * .pi, clear: 0.3, sun: west), 0)
        XCTAssertEqual(Rings.scatter(azimuth: 1.5 * .pi, clear: 0.3, sun: SIMD3(-0.8, 0.6, 0)), 0, "high")
        XCTAssertEqual(Rings.scatter(azimuth: 1.5 * .pi, clear: 0.3, sun: SIMD3(-0.9, -0.3, 0)), 0, "set")
        XCTAssertEqual(Rings.scatter(azimuth: 1, clear: 0.3, sun: SIMD3(0, 1, 0)), 0)
    }

    func testWhoseMountains() {
        for (region, latitude, longitude) in [(Rings.Region.taiwan, 25.05, 121.52), (.hongKong, 22.29, 114.17), (.kansai, 34.99, 135.76),
                                              (.kyushu, 31.58, 130.54), (.lapland, 66.5, 25.73), (.taiwan, 24.44, 118.32)] {
            XCTAssertEqual(Rings.Region(latitude: latitude, longitude: longitude), region)
        }
    }

    /// At night the lower half of Taipei 101 came to within 0.008 of the
    /// mountain behind it. The mountain moves off to 0.06, all of what is
    /// drawn behind the tower, whichever side of it it was.
    func testAMountainStandsOffFromTheLandmarkBeforeIt() throws {
        let made = Self.made("night"), air = made.land.air
        let before = made.rings.vertices(air: air)
        for segment in [0, 40, 127] {
            for offset in [0.008, -0.008, 0, 0.055, -0.055] {
                let index = 128 + segment
                let mountain = Rings.luma(made.rings.colours(air: air)[index][0])
                let beacon = Map3DHorizonBeacon(azimuth: (Double(segment) + 0.5) / 128 * 2 * .pi, distance: 5_000, luma: mountain - offset)
                let after = made.rings.vertices(air: air, beacons: [beacon])
                var sides = Set<Bool>()
                for ring in 0..<4 {
                    for column in [segment + 127, segment, segment + 1].map({ $0 % 128 }) {
                        for row in 0..<3 {
                            let vertex = (ring * 129 + column) * 3 + row
                            guard made.rings.columns[ring * 128 + column].distance > beacon.distance else {
                                XCTAssertEqual(after[vertex], before[vertex], "before the landmark, not behind it")
                                continue
                            }
                            let now = Rings.luma(Self.colour(after[vertex])), then = Rings.luma(Self.colour(before[vertex]))
                            XCTAssertGreaterThanOrEqual(abs(now - beacon.luma), 0.06 - 1e-6)
                            XCTAssertLessThanOrEqual(abs(now - then), 0.12 + 0.006, "and no further than it needs")
                            if ring == 1 { sides.insert(now > beacon.luma) }
                        }
                    }
                }
                XCTAssertEqual(sides.count, 1, "nothing drawn in between crosses it")
                if offset != 0 { XCTAssertEqual(sides, [offset > 0], "away from the landmark") }
                let changed = zip(before, after).enumerated().filter { $1.0 != $1.1 }.map { $0.offset / 3 % 129 % 128 }
                XCTAssertTrue(Set(changed).isSubset(of: Set([segment + 127, segment, segment + 1].map { $0 % 128 })), "and nothing else moves")
            }
        }
        // The order they are told in changes nothing.
        XCTAssertEqual(made.rings.vertices(air: air, beacons: made.land.beacons.reversed()), made.vertices)
        // Two of nearly one brightness are kept off together; a black one
        // is only got away from upward.
        let two = [0.17, 0.19].map { Map3DHorizonBeacon(azimuth: 1, distance: 4_000, luma: $0) }
        let index = 128 + Int(1 / (2 * Double.pi) * 128)
        XCTAssertEqual(made.rings.pushes(colours: made.rings.colours(air: air), beacons: two)[index].count, 1)
        let black = made.rings.pushes(colours: made.rings.colours(air: air), beacons: [Map3DHorizonBeacon(azimuth: 1, distance: 4_000, luma: 0.02)])
        XCTAssertEqual(try XCTUnwrap(black[index].first).isUp, true)
    }

    // MARK: - The same as Android's

    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Android/app/src/test/resources/horizon_rings_ios.txt")

    /// FNV-1a over 64-bit numbers.
    private static func digest(_ values: some Sequence<Int64>) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for value in values {
            for byte in 0..<8 { hash = (hash ^ (UInt64(bitPattern: value) >> (8 * UInt64(byte)) & 0xFF)) &* 0x100_0000_01B3 }
        }
        return String(format: "%016llx", hash)
    }

    /// Of each map: its file, its window and every vertex (to 0.1 mm) as one
    /// number each, then every eighth column's vertices written out.
    private static func rows(_ made: Made) -> [String] {
        // Halves up, as Android's `Math.round` takes them.
        func tenths(_ value: Float) -> Int64 { Int64((Double(value) * 10_000 + 0.5).rounded(.down)) }
        let file = digest(made.land.land.file.map(Int64.init)), window = digest(made.window.maxima.map(Int64.init))
        let vertices = digest(made.vertices.flatMap { [tenths($0.x), tenths($0.y), tenths($0.z), Int64($0.color)] })
        return ["C \(made.land.name) \(file) \(made.window.rows)x\(made.window.columns) \(window) \(vertices)"] + stride(from: 0, to: 128, by: 8).flatMap { segment in
            (0..<4).map { ring in
                let at = (ring * 129 + segment) * 3, corner = made.vertices[at]
                return "V \(ring) \(segment) " + ([corner.x, corner.z] + (0..<3).map { made.vertices[at + $0].y }).map { String(format: "%.4f", $0) }.joined(separator: " ")
                    + (0..<3).map { " " + String(format: "%08x", made.vertices[at + $0].color) }.joined()
            }
        }
    }

    /// To write the file anew after a change of the rules, run with
    /// `HORIZON_RINGS_WRITE=1`; `HORIZON_RINGS_DUMP=<file>` writes every
    /// vertex.
    func testTheSameAsAndroids() throws {
        let made = Self.made.flatMap(Self.rows), environment = ProcessInfo.processInfo.environment
        if environment["HORIZON_RINGS_WRITE"] != nil {
            try (made.joined(separator: "\n") + "\n").write(to: Self.fixture, atomically: true, encoding: .utf8)
        }
        if let path = environment["HORIZON_RINGS_DUMP"] {
            let lines = Self.made.flatMap { map in map.vertices.map { "\(map.land.name) \($0.x) \($0.y) \($0.z) \($0.color)" } }
            try (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
        let told = try String(contentsOf: Self.fixture, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(made.count, told.count)
        for (a, b) in zip(made, told) where a != b {
            let a = a.split(separator: " "), b = b.split(separator: " ")
            XCTAssertTrue(a.count == b.count && zip(a, b).allSatisfy { x, y in
                x == y || (a[0] == "V" && Double(x).flatMap { x in Double(y).map { abs(x - $0) < 1e-4 } } ?? false)
            }, "\(b.prefix(3))")
        }
    }

    // MARK: - The real mountains

    /// What stands on the horizon at six places of the game's own maps, from
    /// 30 m over the ground (the Grand Hotel's upper floors at 60).
    func testTheRealMountainsStandWhereTheyDo() throws {
        struct View {
            let name: String, file: String, latitude: Double, longitude: Double, up: Double
            /// Mountains to be found: their name, their way (degrees), how
            /// far off and at least how high.
            let summit: String, way: Double, distance: ClosedRange<Double>, least: Double
        }
        let views = [
            View(name: "圓山大飯店", file: "RealWorld/taiwan_heights.dat", latitude: 25.0785629, longitude: 121.5262637, up: 60,
                 summit: "七星山", way: 14, distance: 9_000...13_500, least: 900),
            View(name: "臺中車站", file: "RealWorld/taiwan_heights.dat", latitude: 24.1369, longitude: 120.6869, up: 30,
                 summit: "雪山山脈南段", way: 65, distance: 25_000...35_000, least: 2_200),
            View(name: "京都車站", file: "MapPacks/kansai/heights.dat", latitude: 34.985616, longitude: 135.7571083, up: 30,
                 summit: "比叡山", way: 38, distance: 10_000...13_000, least: 780),
            View(name: "尖沙咀", file: "MapPacks/hongkong/heights.dat", latitude: 22.2932198, longitude: 114.168548, up: 30,
                 summit: "太平山", way: 230, distance: 3_000...4_500, least: 450),
            View(name: "鹿兒島中央", file: "MapPacks/fukuoka/heights.dat", latitude: 31.5838, longitude: 130.5413, up: 30,
                 summit: "櫻島", way: 91, distance: 9_500...12_500, least: 900),
            View(name: "羅瓦涅米", file: "MapPacks/rovaniemi/heights.dat", latitude: 66.4978, longitude: 25.7063, up: 30,
                 summit: "東北方丘陵", way: 24, distance: 22_000...35_000, least: 250),
        ]
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Resources")
        var read = 0
        for view in views {
            guard let data = try? Data(contentsOf: resources.appendingPathComponent(view.file), options: .mappedIfSafe) else { continue }
            read += 1
            let grid = try HeightGrid(data: data)
            let projection = Map3DHorizonProjection(anchorLatitude: view.latitude, anchorLongitude: view.longitude, anchorX: 0, anchorZ: 0)
            let eyeY = grid.height(latitude: view.latitude, longitude: view.longitude) + view.up
            let held = grid.rowMemo.heldRows
            let start = Date()
            let window = try XCTUnwrap(Map3DHorizonWindow(grid: grid, projection: projection, centreX: 0, centreZ: 0))
            let windowed = Date()
            let rings = try XCTUnwrap(Rings(window: window, eyeX: 0, eyeY: eyeY, eyeZ: 0))
            let ringed = Date()
            let vertices = rings.vertices(air: Self.air())
            let painted = Date()
            XCTAssertEqual(grid.rowMemo.heldRows, held)
            XCTAssertTrue(vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
            func told(_ column: Rings.Column) -> String {
                String(format: "%.0f m, %.1f°, %.2f km, %.2f° up", column.ground, column.azimuth * 180 / .pi, column.distance / 1_000, column.elevation * 180 / .pi)
            }
            let highest = try XCTUnwrap(rings.columns.max { $0.ground < $1.ground }), steepest = try XCTUnwrap(rings.columns.max { $0.rawElevation < $1.rawElevation })
            print("Horizon \(view.name): eye \(Int(eyeY)) m; highest \(told(highest)); steepest \(told(steepest));",
                  String(format: "window %dx%d %.1f ms, rings %.1f ms, colours %.1f ms", window.rows, window.columns, windowed.timeIntervalSince(start) * 1_000,
                         ringed.timeIntervalSince(windowed) * 1_000, painted.timeIntervalSince(ringed) * 1_000))
            let found = rings.columns.filter { column in
                let apart = abs((column.azimuth * 180 / .pi - view.way + 540).truncatingRemainder(dividingBy: 360) - 180)
                return apart < 12 && view.distance.contains(column.distance)
            }.max { $0.ground < $1.ground }
            let summit = try XCTUnwrap(found, view.name)
            print("Horizon \(view.name) → \(view.summit): \(told(summit)), drawn \(Int(summit.ridge)) m high at \(Int(summit.place)) m")
            XCTAssertGreaterThan(summit.ground, view.least, view.name)
        }
        if read < views.count { print("Horizon: \(views.count - read) of the heights files are not here") }
    }
}
