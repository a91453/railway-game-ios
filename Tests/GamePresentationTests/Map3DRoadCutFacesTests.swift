import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2360 (HK-ROAD-CUTS): where a road's cutting is narrowed beside a
/// building, meets another road's or ends in the hillside, no wall stood and
/// one looked in under the ground. A face closes it there now, and none is
/// laid where the road's own wall stands.
///
/// Decision 2378: a building's corner by a road's middle line narrows the
/// cutting on its own side only, a road going in under a building has a face
/// across it there, and a road more than 2.5 m over another beside it has a
/// wall down to that one's bed.
final class Map3DRoadCutFacesTests: XCTestCase {
    private typealias Point = Map3DBaseMap.Point

    /// A world 1,024 m square, level at 20 m, or with a ridge of `ridge`
    /// metres across it at z 512, or each corner (column, row) at `height`.
    private func world(ridge: Int = 20, height: ((Int, Int) -> Int)? = nil) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        let heights = (0..<(side * side)).map { Int16(height?($0 % side, $0 / side) ?? ($0 / side == 8 ? ridge : 20)) }
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        return world
    }

    /// A cutting `depth` metres deep and 10 m wide along x 500, 40 m long
    /// from z `start`, and nothing but its faces.
    private func cutting(depth: Float, from start: Float = 100, region: WorldRegion? = nil) throws -> Map3DScene.Builder {
        let flat = try world()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: region ?? WorldRegion(bounds: flat.bounds), world: flat)
        let rail = 20 - depth + Map3DScene.Builder.bedDrop + Map3DTrenches.floorDrop
        let sections = stride(from: start, through: start + 40, by: 2).map {
            Map3DTrenches.Section(rail: Map3DPoint(500, rail, $0), across: Map3DPoint(1, 0, 0), floor: (5, 5), rim: (5, 5))
        }
        builder.state.roadBed.cuts = Map3DTrenches(runs: [], portalEnds: [], bores: [sections])
        builder.addRoadCutFaces()
        return builder
    }

    private func triangles(_ builder: Map3DScene.Builder) -> [[Map3DVertex]] {
        (Array(builder.meshes.values) + Array(builder.nearMeshes.values)).flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { index in (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] } }
        }
    }

    /// The upright ones: a face, not its coping.
    private func faces(_ triangles: [[Map3DVertex]]) -> [[Map3DVertex]] { triangles.filter { abs($0[0].ny) < 0.01 } }

    /// The triangles by the 8 m squares they touch, and whether a segment
    /// crosses one.
    private struct Solid {
        private let triangles: [[Map3DPoint]]
        private var cells: [Map3DScene.ChunkKey: [Int]] = [:]

        private static func squares(_ points: [Map3DPoint]) -> [Map3DScene.ChunkKey] {
            func key(_ value: Float) -> Int { Int((value / 8).rounded(.down)) }
            let xs = points.map(\.x), zs = points.map(\.z)
            return (key(zs.min()!)...key(zs.max()!)).flatMap { row in
                (key(xs.min()!)...key(xs.max()!)).map { Map3DScene.ChunkKey(column: $0, row: row) }
            }
        }

        init(_ drawn: [[Map3DVertex]]) {
            triangles = drawn.map { $0.map { Map3DPoint($0.x, $0.y, $0.z) } }
            for (index, triangle) in triangles.enumerated() {
                for square in Self.squares(triangle) { cells[square, default: []].append(index) }
            }
        }

        func stands(between a: Map3DPoint, and b: Map3DPoint) -> Bool {
            let way = b - a
            return Self.squares([a, b]).contains { square in
                (cells[square] ?? []).contains { index in
                    let t = triangles[index], one = t[1] - t[0], two = t[2] - t[0]
                    let h = way.cross(two), det = one.dot(h)
                    guard abs(det) > 1e-7 else { return false }
                    let s = a - t[0], u = s.dot(h) / det, q = s.cross(one), v = way.dot(q) / det
                    guard u >= -1e-3, u <= 1.001, v >= -1e-3, u + v <= 1.001 else { return false }
                    return (0...1).contains(two.dot(q) / det)
                }
            }
        }
    }

    /// Both sides and both ends of a cutting with no road's wall are closed
    /// from under its bed to over the ground, looking into it; between its
    /// pieces nothing stands.
    func testACuttingNoWallStandsAlongIsClosedAllRound() throws {
        let drawn = triangles(try cutting(depth: 3)), solid = Solid(drawn)
        XCTAssertFalse(drawn.isEmpty)
        let inside = Map3DPoint(500, 0, 120)
        for height: Float in [17.1, 18.5, 19.9] {
            for z in stride(from: Float(101), to: 140, by: 1.5) {
                for x: Float in [494, 506] {
                    XCTAssertTrue(solid.stands(between: .init(500, height, z), and: .init(x, height, z)), "open towards x \(x) at z \(z), \(height) m")
                }
            }
            for x in stride(from: Float(495.5), to: 505, by: 1.5) {
                for z: Float in [99, 141] {
                    XCTAssertTrue(solid.stands(between: .init(x, height, 120), and: .init(x, height, z)), "open towards z \(z) at x \(x), \(height) m")
                }
            }
            XCTAssertFalse(solid.stands(between: .init(500, height, 100.5), and: .init(500, height, 139.5)), "nothing across the road")
        }
        for face in faces(drawn) {
            let v = face[0]
            XCTAssertGreaterThan(v.nx * (inside.x - v.x) + v.nz * (inside.z - v.z), 0, "a face is seen from the road")
            XCTAssertLessThan(face.map(\.y).min()!, 17)
            XCTAssertGreaterThan(face.map(\.y).max()!, 16.8)
        }
        // Its coping reaches less far than a cutting keeps from a building.
        XCTAssertTrue(drawn.joined().allSatisfy { (494.84...505.16).contains($0.x) && (99.84...140.16).contains($0.z) })
    }

    /// A road's kerb is no cutting.
    func testAShallowCuttingHasNoFaces() throws {
        XCTAssertTrue(try triangles(cutting(depth: 0.1)).isEmpty)
    }

    /// A cutting over the line between two chunks, each built on its own:
    /// each has the faces the whole has there, though one piece of the
    /// cutting lies mostly in the other.
    func testAChunksFacesAreThoseOfTheWhole() throws {
        let metre = Map3DScene.Builder.metre, side = Double(Map3DScene.chunkSize)
        let whole = try cutting(depth: 3, from: Float(side) - 19.5)
        XCTAssertEqual(whole.meshes.count, 2)
        for (key, mesh) in whole.meshes {
            let z = Double(key.row) * side
            let part = try cutting(depth: 3, from: Float(side) - 19.5, region: WorldRegion(minX: 0, minY: z * metre, maxX: side * metre, maxY: (z + side) * metre))
            XCTAssertEqual(part.meshes.count, 1)
            let chunk = try XCTUnwrap(part.meshes[key])
            XCTAssertEqual(chunk.indices, mesh.indices)
            XCTAssertTrue(chunk.vertices.withUnsafeBytes { bytes in mesh.vertices.withUnsafeBytes { bytes.elementsEqual($0) } }, "\(key)")
        }
    }

    /// A road over a ridge, its cutting narrowed beside a building 3.5 m from
    /// its middle: a face stands there, short of the building, and the other
    /// side, where the road's own wall stands, has no second one.
    func testACuttingNarrowedByABuildingIsClosedShortOfIt() throws {
        let ridge = try world(ridge: 35), metre = Map3DScene.Builder.metre
        let road = Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: [.init(x: 500, z: 100), .init(x: 500, z: 900)],
                                     bounds: .init(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024))
        let map = Map3DBaseMap(roads: [road])
        let footprint: [(x: Double, y: Double)] = [(503.5, 495), (515, 495), (515, 530), (503.5, 530)].map { ($0.0 * metre, $0.1 * metre) }
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: ridge.bounds), world: ridge)
        builder.trackCover = Map3DTrackCover(ridge.railwaySnapshot(), builder: &builder)
        builder.prepareRoadCutBuildings([Map3DFootprints.Building(storeys: 3, storeysFrom: .landsd, use: 0, rings: [footprint])])
        builder.state.roadBed = builder.roadBed(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        let bed = try XCTUnwrap(builder.state.roadBed.level(at: .init(x: 500, z: 512), along: (0, 1), onDeck: false))
        XCTAssertGreaterThan(builder.drawnGround(x: 500, z: 512) - bed, 1, "a cutting to close")
        let height = (builder.drawnGround(x: 500, z: 512) + bed) / 2 + 0.1
        let road512 = Map3DPoint(501, height, 512), building = Map3DPoint(503.6, height, 512)
        XCTAssertFalse(Solid(triangles(builder)).stands(between: road512, and: building), "open before")

        builder.meshes = [:]
        builder.nearMeshes = [:]
        builder.addRoadCutFaces()
        let added = triangles(builder)
        XCTAssertTrue(Solid(added).stands(between: road512, and: building), "closed after")
        XCTAssertTrue(added.joined().allSatisfy { !($0.x > 503.5 && $0.x < 515 && $0.z > 495 && $0.z < 530) }, "none in the building")
        XCTAssertFalse(Solid(added).stands(between: road512, and: .init(480, height, 512)), "the road's own wall stands on the other side")
    }

    /// Hong Kong's Mid-Levels, `half` metres each way: its ground and its
    /// roads laid, their cuttings' faces not yet.
    private func midLevels(half: Double) throws -> (builder: Map3DScene.Builder, map: Map3DBaseMap) {
        let ground = try HongKongMapTests.ground(), heights = try XCTUnwrap(ground.heights)
        var world = GameWorld.newOverseasGame(ground, balance: Money(1_000_000))
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Map3DScene.Builder.metre
        let at = frame.worldPosition(latitude: 22.2798, longitude: 114.1510)
        func box(_ reach: Double) -> WorldRegion {
            WorldRegion(minX: at.x - reach * metre, minY: at.y - reach * metre, maxX: at.x + reach * metre, maxY: at.y + reach * metre)
        }
        let map = Map3DBaseMap(tiles: try HongKongBaseMapTests.tiles(), frame: frame, region: box(half), originX: at.x, originY: at.y)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: box(half), world: world, heights: heights)
        builder.state.streets.levels = Map3DStreetLevels(grid: try XCTUnwrap(heights.streetLevels), frame: frame, originX: at.x, originY: at.y)
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        builder.state.roadGrade = builder.gradeMotorways(of: map)
        let buildings = try XCTUnwrap(XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)).buildingsFile)
        let tiles = try FootprintTiles(data: Data(contentsOf: buildings, options: .alwaysMapped), cities: [])
        builder.prepareRoadCutBuildings(Map3DFootprints(tiles: tiles, frame: frame, region: box(half + 250)).buildings)
        builder.state.roadBed = builder.roadBed(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        return (builder, map)
    }

    /// The hills south-west of Nangang Station, `half` metres each way, by where
    /// the high-speed demo opens, as ``midLevels(half:)``.
    private func nangang(half: Double) throws -> Map3DScene.Builder {
        // (Its real ground, in place of a new game's level one.)
        let latitude = 25.0270, longitude = 121.5800
        var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)), land: [], water: [])
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Map3DScene.Builder.metre, resources = Map3DRealTrainsTests.resources
        func file(_ name: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(name), options: .alwaysMapped) }
        let place = frame.worldPosition(latitude: latitude, longitude: longitude), at = (x: place.x.rounded(), y: place.y.rounded())
        func box(_ reach: Double) -> WorldRegion {
            WorldRegion(minX: at.x - reach * metre, minY: at.y - reach * metre, maxX: at.x + reach * metre, maxY: at.y + reach * metre)
        }
        let map = Map3DBaseMap(tiles: try BaseMapTiles(data: file("BaseMap/taiwan.pmtiles")), frame: frame, region: box(half), originX: at.x, originY: at.y)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: box(half), world: world, heights: try HeightGrid(data: file("RealWorld/taiwan_heights.dat")))
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        builder.state.roadGrade = builder.gradeMotorways(of: map)
        let tiles = try FootprintTiles(data: file("BaseMap/taiwan_buildings.pmtiles"), cities: [])
        builder.prepareRoadCutBuildings(Map3DFootprints(tiles: tiles, frame: frame, region: box(half + 250)).buildings)
        builder.state.roadBed = builder.roadBed(of: map)
        return builder
    }

    /// Decision 2608: laid faster, the faces are the same: every vertex and
    /// index, and every part left out from afar, in the same order, bit for
    /// bit, in `builder` and in its north-west quarter on its own.
    private func assertSameFaces(_ laid: Map3DScene.Builder, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        var whole = laid
        (whole.meshes, whole.nearMeshes, whole.baseParts) = ([:], [:], [:])
        // (What was laid on the whole's ground, in a builder of the quarter.)
        var quarter = Map3DScene.Builder(originX: whole.originX, originY: whole.originY, region: WorldRegion(
            minX: whole.region.minX, minY: whole.region.minY, maxX: whole.originX, maxY: whole.originY), world: whole.world, heights: nil)
        quarter.state = whole.state
        quarter.trackCover = whole.trackCover
        quarter.corners = whole.corners
        for (part, empty) in [("whole", whole), ("a quarter", quarter)] {
            var now = empty, before = empty
            let clock = ContinuousClock()
            let slow = clock.measure { before.addReferenceRoadCutFaces() }, fast = clock.measure { now.addRoadCutFaces() }
            print("[2608] \(name), \(part): \(slow) before, \(fast) now, \(before.meshes.values.map(\.triangleCount).reduce(0, +)) triangles")
            XCTAssertFalse(before.meshes.isEmpty, "\(name), \(part): faces to compare", file: file, line: line)
            XCTAssertEqual(Set(now.meshes.keys), Set(before.meshes.keys), file: file, line: line)
            for (key, mesh) in before.meshes {
                guard let same = now.meshes[key] else { continue }
                XCTAssertEqual(same.indices, mesh.indices, "\(name), \(part), \(key)", file: file, line: line)
                XCTAssertTrue(same.vertices.withUnsafeBytes { one in mesh.vertices.withUnsafeBytes { one.elementsEqual($0) } }, "\(name), \(part), \(key)", file: file, line: line)
                func parts(_ builder: Map3DScene.Builder) -> [[Int]] { (builder.baseParts[key] ?? []).map { [$0.first, $0.count, Int($0.rank)] } }
                XCTAssertEqual(parts(now), parts(before), "\(name), \(part), \(key)", file: file, line: line)
            }
        }
    }

    func testTheFacesAreThoseOfTheSlowerWayBitForBit() throws {
        assertSameFaces(try midLevels(half: 500).builder, "the Mid-Levels")
    }

    func testTaipeisFacesAreThoseOfTheSlowerWayBitForBit() throws {
        assertSameFaces(try nangang(half: 500), "Nangang")
    }

    /// Decision 2608: what the faster way asks says what the slower did: where
    /// a way crosses buildings, whether a ring holds a point (on its edges
    /// too), and whether any piece is near.
    func testTheFasterQuestionsHaveTheSameAnswers() throws {
        let builder = try nangang(half: 250), bed = builder.state.roadBed, buildings = bed.buildingGuard, cuts = bed.cuts
        var crossed = 0, held = 0, found = (some: 0, none: 0), onBed = 0
        for column in stride(from: -240.0, to: 240, by: 7.3) {
            for row in stride(from: -240.0, to: 240, by: 7.3) {
                let a = Point(x: column, z: row)
                for b in [Point(x: column + 31, z: row + 3), Point(x: column, z: row - 23), Point(x: column - 0.4, z: row + 0.3)] {
                    let crossings = buildings.crossings(from: a, to: b)
                    XCTAssertEqual(crossings, buildings.referenceCrossings(from: a, to: b))
                    crossed += crossings.count
                }
                XCTAssertEqual(bed.isOnGroundBed(a), bed.level(at: a, along: nil, onDeck: false, beyond: 0) != nil)
                if bed.isOnGroundBed(a) { onBed += 1 }
                let pieces = cuts.pieces(minX: a.x - 1, minZ: a.z - 1, maxX: a.x + 1, maxZ: a.z + 1)
                XCTAssertEqual(cuts.hasPiece(minX: a.x - 1, minZ: a.z - 1, maxX: a.x + 1, maxZ: a.z + 1), !pieces.isEmpty)
                if pieces.isEmpty { found.none += 1 } else { found.some += 1 }
                for piece in pieces {
                    let ring = cuts.pieces[piece].ring
                    for p in [a, ring[0], Point(x: (ring[0].x + ring[1].x) / 2, z: (ring[0].z + ring[1].z) / 2)] {
                        XCTAssertEqual(Map3DTrenches.holds(ring, p), Map3DTrenches.referenceHolds(ring, p))
                        if Map3DTrenches.holds(ring, p) { held += 1 }
                    }
                }
            }
        }
        XCTAssertTrue(crossed > 0 && held > 0 && found.some > 0 && found.none > 0 && onBed > 0, "\(crossed) \(held) \(found) \(onBed)")
        XCTAssertTrue(Map3DTrenches.holds([], .init(x: 0, z: 0)))
        XCTAssertFalse(Map3DTrenches().hasPiece(minX: 0, minZ: 0, maxX: 1, maxZ: 1))
    }

    /// Hong Kong's Mid-Levels, 1 km square, from the roads' own middle lines.
    ///
    /// Its middle 500 m: every 2 m to each side, where the ground rises over
    /// the road something stands at half that height. Counted by what is
    /// open, its length by its height: 31 % before the faces, 1 % after.
    ///
    /// Decision 2378, all of it: no ground lies over a road outside a
    /// building (24 m of roads did), every road's way in under a building is
    /// closed, and what is open under a road more than 2.5 m over another is
    /// at most 20 m².
    func testTheMidLevelsCuttingsAreClosed() throws {
        let half = 250.0
        let (laid, map) = try midLevels(half: 500)
        var builder = laid

        // Where a road's side is cut into the ground, and what lies half way up.
        var edges: [(near: Map3DPoint, far: Map3DPoint, over: Double)] = []
        for road in map.roads where road.bridgeLevel == 0 && road.kind != .motorway && road.points.count >= 2 {
            let reach = Map3DRoadBed.half(road.kind, ramp: road.isRamp) + 1
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let length = hypot(b.x - a.x, b.z - a.z)
                guard length > 0.01 else { continue }
                let way = (x: (b.x - a.x) / length, z: (b.z - a.z) / length)
                for metres in stride(from: 1.0, to: length, by: 2) {
                    let p = Point(x: a.x + way.x * metres, z: a.z + way.z * metres), raised = builder.roadRise(at: p, along: way, onDeck: false)
                    guard abs(p.x) < half - 20, abs(p.z) < half - 20, !raised.onBridge, abs(raised.rise) < 0.01,
                          let bed = builder.state.roadBed.level(at: p, along: way, onDeck: false) else { continue }
                    let top = bed + Map3DScene.Builder.sidewalkLift
                    for side in [1.0, -1.0] {
                        func out(_ u: Double) -> Point { Point(x: p.x + way.z * side * u, z: p.z - way.x * side * u) }
                        guard let edge = stride(from: 0.0, through: reach, by: 0.1).first(where: { u in
                            builder.cutting(at: out(u)) == nil && builder.drawnGround(x: Float(out(u).x), z: Float(out(u).z)) > top + 0.3
                        }), edge > 0.05 else { continue }
                        let over = builder.drawnGround(x: Float(out(edge).x), z: Float(out(edge).z)) - top
                        let near = out(max(0, edge - 0.35)), far = out(edge + 0.25)
                        edges.append((.init(Float(near.x), top + over / 2, Float(near.z)), .init(Float(far.x), top + over / 2, Float(far.z)), Double(over)))
                    }
                }
            }
        }
        func open() -> Double {
            let solid = Solid(triangles(builder))
            return edges.filter { !solid.stands(between: $0.near, and: $0.far) }.map(\.over).reduce(0, +) / edges.map(\.over).reduce(0, +)
        }
        let before = open()
        builder.addRoadCutFaces()
        let after = open()
        let count = builder.meshes.values.map { $0.indices.count / 3 }.reduce(0, +)
        XCTAssertLessThanOrEqual(count, 122_862, "the ground's and roads' triangles: 119,284 at decision 2360, and 3 %")
        let seen = try looked(at: builder, map: map, half: 480)
        print("[2378] covered: \(seen.outside) m outside buildings, \(seen.inside) m inside")
        print("[2378] ways in: \(seen.portals), open \(seen.openPortals); under a higher road: \(seen.under) m²; triangles: \(count)")
        XCTAssertLessThanOrEqual(seen.outside, 2)
        XCTAssertGreaterThan(seen.inside, 0, "roads do go in under buildings here")
        XCTAssertGreaterThan(seen.portals, 0)
        XCTAssertEqual(seen.openPortals, 0)
        XCTAssertLessThanOrEqual(seen.under, 20)
        XCTAssertGreaterThan(edges.count, 500)
        XCTAssertGreaterThan(before, 0.1)
        XCTAssertLessThan(after, 0.03)
    }

    /// Decision 2378: along the ground roads' middle lines within `half`
    /// metres: how many metres lie under ground more than 0.15 m over them,
    /// outside buildings and inside; how many ways in under a building there
    /// are where ground stands over the road within, and at how many one sees
    /// past it; and the area open under a road more than
    /// ``Map3DRoadBed/parallelSyncLimit`` over them.
    private func looked(at laid: Map3DScene.Builder, map: Map3DBaseMap, half: Double) throws
        -> (outside: Double, inside: Double, portals: Int, openPortals: Int, under: Double) {
        var builder = laid
        let solid = Solid(triangles(builder)), bed = builder.state.roadBed, buildings = bed.buildingGuard
        var found = (outside: 0.0, inside: 0.0, portals: 0, openPortals: 0, under: 0.0)
        for road in map.roads where road.bridgeLevel == 0 && road.kind != .motorway && road.points.count >= 2 {
            let reach = Map3DRoadBed.half(road.kind, ramp: road.isRamp) + Map3DRoadBed.join, lift = Map3DScene.Builder.lift(of: road.kind)
            let lanes = Double(road.kind.width(ramp: road.isRamp)) / 2
            var last: (p: Point, isInside: Bool, isCovered: Bool)?
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let length = hypot(b.x - a.x, b.z - a.z)
                guard length > 0.01 else { continue }
                let way = (x: (b.x - a.x) / length, z: (b.z - a.z) / length)
                for (number, metres) in stride(from: 0.25, to: length, by: 0.5).enumerated() {
                    let p = Point(x: a.x + way.x * metres, z: a.z + way.z * metres), raised = builder.roadRise(at: p, along: way, onDeck: false)
                    guard abs(p.x) < half, abs(p.z) < half, !raised.onBridge, abs(raised.rise) < 0.01,
                          let level = bed.level(at: p, along: way, onDeck: false) else { last = nil; continue }
                    func over(_ q: Point) -> Float { builder.drawnGround(x: Float(q.x), z: Float(q.z)) - level - lift }
                    let isInside = buildings.contains(p, margin: 0), isCovered = over(p) > 0.15 && builder.cutting(at: p) == nil
                    if isCovered { if isInside { found.inside += 0.5 } else { found.outside += 0.5 } }
                    defer { last = (p, isInside, isCovered) }
                    if let last, last.isInside != isInside, !(isInside ? last.isCovered : isCovered) {
                        let outer = isInside ? last.p : p, inner = isInside ? p : last.p, sign = isInside ? 1.0 : -1.0
                        let gap = max(over(inner), over(Point(x: inner.x + way.x * sign, z: inner.z + way.z * sign)))
                        if gap > 0.3 {
                            found.portals += 1
                            let isOpen = [-0.8, 0, 0.8].contains { across in
                                [Float(0.1), 0.5, 0.9].contains { share in
                                    func eye(_ ahead: Double) -> Map3DPoint {
                                        Map3DPoint(Float(outer.x + way.x * sign * ahead - way.z * lanes * across), level + lift + gap * share,
                                                   Float(outer.z + way.z * sign * ahead + way.x * lanes * across))
                                    }
                                    return !solid.stands(between: eye(-1.5), and: eye(3))
                                }
                            }
                            if isOpen { found.openPortals += 1 }
                        }
                    }
                    guard number % 4 == 0 else { continue }
                    let top = level + Map3DScene.Builder.sidewalkLift
                    for side in [1.0, -1.0] {
                        func out(_ u: Double) -> Point { Point(x: p.x + way.z * side * u, z: p.z - way.x * side * u) }
                        /// The highest road drawn there.
                        func highest(_ u: Double) -> Float { bed.tops(at: out(u), onDeck: false).filter { !$0.past }.map(\.height).max() ?? top }
                        /// It, where it is that far up.
                        func high(_ u: Double) -> Float? { highest(u) - top > Map3DRoadBed.parallelSyncLimit ? highest(u) : nil }
                        // (Beds are at least 3.5 m wide.)
                        guard stride(from: 0.5, through: reach, by: 1).contains(where: { high($0) != nil }),
                              let edge = stride(from: 0.1, through: reach, by: 0.1).first(where: { high($0) != nil }), let deck = high(edge),
                              !stride(from: 0, to: edge, by: 0.1).contains(where: { u in
                                  builder.cutting(at: out(u)) == nil && builder.drawnGround(x: Float(out(u).x), z: Float(out(u).z)) > top + 0.3
                              }) else { continue }
                        let near = out(max(0, edge - 0.35)), far = out(edge + 0.25), middle = (top + deck) / 2
                        // (Up at once: a road that climbs away, or all over this one, has no side there.)
                        if highest(edge - 0.1) < middle, !solid.stands(between: .init(Float(near.x), middle, Float(near.z)), and: .init(Float(far.x), middle, Float(far.z))) {
                            found.under += Double(deck - top) * 2
                        }
                    }
                }
            }
        }
        return found
    }

    /// Decision 2378: a building's corner 0.3 m from a road's middle line
    /// leaves the setback on its own side and all of the other; one on each
    /// side, the setback on both; a middle line inside one is blocked, and so
    /// is a cutting asked for on the corner's side alone.
    func testACornerByTheMiddleLineNarrowsItsOwnSide() {
        var buildings = Map3DRoadBed.BuildingGuard()
        func reaches(_ p: Point, minus: Double = 6) -> (blocked: Bool, minus: Double, plus: Double, tight: Bool) {
            buildings.clampReaches(at: p, along: (1, 0), half: 6, minusReach: minus, plusReach: 6)
        }
        let none = reaches(.init(x: 50, z: 0))
        XCTAssertTrue(none == (false, 6, 6, false), "no buildings: \(none)")
        buildings.add(ring: [.init(x: 50, z: 0.3), .init(x: 56, z: 8), .init(x: 44, z: 8)])
        let one = reaches(.init(x: 50, z: 0))
        XCTAssertTrue(one == (false, 6, 0.2, true), "\(one)")
        XCTAssertTrue(reaches(.init(x: 50, z: 0), minus: -1).blocked)
        XCTAssertTrue(reaches(.init(x: 50, z: 1)).blocked)
        buildings.add(ring: [.init(x: 50, z: -0.3), .init(x: 56, z: -8), .init(x: 44, z: -8)])
        let two = reaches(.init(x: 50, z: 0))
        XCTAssertTrue(two == (false, 0.2, 0.2, true), "\(two)")
        // A long side with no corner near: its own side again, whichever way the road runs.
        buildings = .init()
        buildings.add(ring: [.init(x: 0, z: 0.4), .init(x: 100, z: 0.4), .init(x: 100, z: 9), .init(x: 0, z: 9)])
        XCTAssertTrue(reaches(.init(x: 50, z: 0)) == (false, 6, 0.2, true))
        XCTAssertTrue(buildings.clampReaches(at: .init(x: 50, z: 0), along: (-1, 0), half: 6, minusReach: 6, plusReach: 6) == (false, 0.2, 6, true))
    }

    /// Decision 2378: where the ground over a road comes down on one side as
    /// it goes up on the other, the narrowest of each side left nothing and
    /// the road lay under the ground, wherever a building stood on the map.
    func testSidesThatRiseByTurnsLeaveNoRoadCovered() throws {
        let world = try world { ($0 * 5 + $1 * 3) % 7 * 4 + 20 }
        let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)
        let roads = [[Point(x: 100, z: 300), Point(x: 900, z: 360)], [Point(x: 100, z: 420), Point(x: 600, z: 500), Point(x: 900, z: 430)]]
            .map { Map3DBaseMap.Road(kind: .minor, isRamp: false, points: $0, bounds: bounds) }
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        builder.state.roadBed.buildingGuard.add(ring: [.init(x: 20, z: 20), .init(x: 30, z: 20), .init(x: 30, z: 30)])
        builder.state.roadBed = builder.roadBed(of: Map3DBaseMap(roads: roads))
        var over = 0
        for road in builder.state.roadBed.pieces {
            for metres in stride(from: 1.0, to: road.distances[road.distances.count - 1], by: 0.5) {
                let p = road.point(at: metres), level = Map3DRoadBed.level(along: road.along, levels: road.levels, at: metres)
                guard builder.drawnGround(x: Float(p.x), z: Float(p.z)) - level - road.lift > 0.15 else { continue }
                over += 1
                XCTAssertNotNil(builder.cutting(at: p), "ground over the road at \(p)")
            }
        }
        XCTAssertGreaterThan(over, 100)
    }

    /// Decision 2378: a road through a ridge with a building over it, from
    /// z 494 to 530: across its whole bed a face stands 0.2 m before the
    /// building (3 cm nearer it, into the soil), from under the bed up to the
    /// ground, at each end, and looks out of the building. Each chunk lays
    /// those whose middle lies in it, and a road all in a building has none.
    func testARoadInUnderABuildingIsClosedAcrossItsBed() throws {
        let ridge = try world(ridge: 35), bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)
        func faces(from start: Double = 100, to end: Double = 900, region: WorldRegion? = nil) throws -> (builder: Map3DScene.Builder, faces: [[Map3DVertex]]) {
            let map = Map3DBaseMap(roads: [Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: [.init(x: 500, z: start), .init(x: 500, z: end)], bounds: bounds)])
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: region ?? WorldRegion(bounds: ridge.bounds), world: ridge)
            builder.trackCover = Map3DTrackCover(ridge.railwaySnapshot(), builder: &builder)
            builder.state.roadBed.buildingGuard.add(ring: [.init(x: 480, z: 494), .init(x: 520, z: 494), .init(x: 520, z: 530), .init(x: 480, z: 530)])
            builder.state.roadBed = builder.roadBed(of: map)
            builder.addRoadCutFaces()
            return (builder, self.faces(triangles(builder)).filter { face in face.allSatisfy { abs($0.nz) > 0.99 && (abs($0.z - 493.83) < 0.01 || abs($0.z - 530.17) < 0.01) } })
        }
        var (builder, portals) = try faces()
        let half = Float(Map3DRoadBed.half(.secondary, ramp: false))
        for (z, nz) in [(Float(493.83), Float(-1)), (530.17, 1)] {
            let face = portals.filter { abs($0[0].z - z) < 0.01 }.joined()
            XCTAssertFalse(face.isEmpty, "none at z \(z)")
            XCTAssertTrue(face.allSatisfy { $0.nz * nz > 0.99 }, "it looks out of the building")
            XCTAssertEqual(face.map(\.x).min() ?? 0, 500 - half, accuracy: 0.01)
            XCTAssertEqual(face.map(\.x).max() ?? 0, 500 + half, accuracy: 0.01)
            let bed = try XCTUnwrap(builder.state.roadBed.level(at: .init(x: 500, z: Double(z)), along: (0, 1), onDeck: false))
            XCTAssertEqual(face.map(\.y).min() ?? 0, bed - Map3DScene.Builder.bedDrop, accuracy: 0.02)
            XCTAssertEqual(face.map(\.y).max() ?? 0, builder.drawnGround(x: 500, z: z), accuracy: 0.02)
        }
        // One end each side of the line between two chunks.
        let side = Double(Map3DScene.chunkSize), metre = Map3DScene.Builder.metre
        for (row, z) in [(0.0, Float(493.83)), (1, 530.17)] {
            let part = try faces(region: WorldRegion(minX: 0, minY: row * side * metre, maxX: side * metre, maxY: (row + 1) * side * metre)).faces
            XCTAssertFalse(part.isEmpty)
            XCTAssertTrue(part.joined().allSatisfy { abs($0.z - z) < 0.01 }, "chunk \(row) lays its own")
        }
        XCTAssertTrue(try faces(from: 498, to: 526).faces.isEmpty, "a road all inside is the building's to hide")
    }

    /// Decision 2378: a road on level ground beside one in a cutting: more
    /// than 2.5 m over it, a wall stands down its edge to 3 cm under that
    /// one's bed, with a coping of 0.15 m and a railing, on that side alone;
    /// up to 2.5 m over it, none.
    func testARoadFarOverAnotherHasAWallDownToIt() throws {
        let flat = try world(), bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)
        let half = Map3DRoadBed.half(.secondary, ramp: false), low = Map3DRoadBed.half(.minor, ramp: false)
        /// `gap` metres between the two beds.
        func walls(drop: Float, gap: Double) throws -> [Map3DVertex] {
            let x = 500 + half + gap + low
            let roads = [(Map3DBaseMap.RoadKind.secondary, 500), (.minor, x)].map { kind, x in
                Map3DBaseMap.Road(kind: kind, isRamp: false, points: [.init(x: x, z: 256), .init(x: x, z: 280)], bounds: bounds)
            }
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: flat.bounds), world: flat)
            var bed = builder.roadBed(of: Map3DBaseMap(roads: roads))
            bed.pieces[0].levels = bed.pieces[0].levels.map { _ in 20 }
            bed.pieces[1].levels = bed.pieces[1].levels.map { _ in 20 - drop }
            bed.cuts = Map3DTrenches(runs: [], portalEnds: [], bores: [[Float(256), 280].map {
                .init(rail: Map3DPoint(Float(x), 20 - drop + Map3DScene.Builder.bedDrop + Map3DTrenches.floorDrop, $0), across: Map3DPoint(1, 0, 0),
                      floor: (Float(low), Float(low)), rim: (Float(low), Float(low)))
            }])
            builder.state.roadBed = bed
            builder.addRoadBedWalls([roads[0]])
            return builder.meshes.values.flatMap(\.vertices)
        }
        let top = 20 + Map3DScene.Builder.sidewalkLift - 0.02
        for gap in [-2.0, 0, 0.5, 1.4] {
            let wall = try walls(drop: 3, gap: gap), concrete = wall.filter { $0.color != Map3DPalette.rail }
            XCTAssertFalse(wall.isEmpty, "none at a gap of \(gap) m")
            XCTAssertTrue(wall.allSatisfy { $0.x > 500 }, "on the lower road's side alone")
            XCTAssertEqual(concrete.map(\.y).min() ?? 0, 17 - 0.03, accuracy: 0.001)
            XCTAssertEqual(concrete.filter { $0.color == Map3DPalette.cityRoof }.map(\.y).max() ?? 0, top + 0.15, accuracy: 0.001)
            XCTAssertEqual(concrete.map(\.x).max() ?? 0, Float(500 + half), accuracy: 0.001)
            XCTAssertTrue(wall.contains { $0.color == Map3DPalette.rail })
        }
        for (drop, gap) in [(Float(2.5), 0.0), (2.4, -2), (3, 1.6)] {
            XCTAssertTrue(try walls(drop: drop, gap: gap).allSatisfy { $0.y > 17.4 }, "\(drop) m at a gap of \(gap) m")
        }
        XCTAssertTrue(try walls(drop: 3, gap: 1.6).isEmpty, "ground stands between")
    }
}
