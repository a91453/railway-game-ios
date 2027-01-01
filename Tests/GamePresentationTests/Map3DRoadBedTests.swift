import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 865 (HK-ROAD-TILT): a road lay on the drawn ground corner by
/// corner, so on a hillside one kerb stood metres over the other (Hong
/// Kong's hillside roads 3–8 m at the 95th percentile). It lies on a bed
/// now, level across, the ground's highest under it, with a wall down its
/// downhill side; roads meet at one height.
final class Map3DRoadBedTests: XCTestCase {
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    /// A world 1,024 m square: a hillside climbing east, 16 m a 64 m
    /// corner (25 %), or `climb` metres a corner, or level at 20 m; or
    /// each corner (column, row) at `height` metres.
    private func world(hillside: Bool, climb: Int = 16, height: ((Int, Int) -> Int)? = nil) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        let heights: [Int16] = (0..<(side * side)).map { corner in
            if let height { return Int16(height(corner % side, corner / side)) }
            return Int16(hillside ? 20 + climb * (corner % side) : 20)
        }
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        return world
    }

    private func road(_ points: [(Double, Double)], kind: Map3DBaseMap.RoadKind, bounds: Map3DBaseMap.Bounds = Map3DRoadBedTests.bounds) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: bounds)
    }

    /// `roads` laid on `world` as a real map's are.
    private func built(_ world: GameWorld, roads: [Map3DBaseMap.Road]) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        let map = Map3DBaseMap(roads: roads)
        builder.state.roadGrade = builder.gradeMotorways(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        builder.addTrenches()
        return builder
    }

    private func triangles(_ builder: Map3DScene.Builder) -> [[Map3DVertex]] {
        (Array(builder.meshes.values) + Array(builder.nearMeshes.values)).flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { index in (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] } }
        }
    }

    private func top(_ x: Float, _ z: Float, in triangles: [[Map3DVertex]], colour: UInt32) -> Float? {
        Map3DTrenchTests.heights(over: x, z, in: triangles, colours: [colour]).max()
    }

    /// The hillside's ground at `x` metres east.
    private func hill(_ x: Float) -> Float { 20 + x / 4 }

    /// Isolate the walls of a straight 24 m panel on level ground. Set the
    /// road edge explicitly so a drop of exactly 2 m survives smoothing.
    private func walls(drop: Float, endDrop: Float? = nil, hongKong: Bool = false,
                       kind: Map3DBaseMap.RoadKind = .secondary, building: [Map3DBaseMap.Point] = []) throws -> [Map3DVertex] {
        var flat = try world(hillside: false)
        if hongKong { flat.geoAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 22.28, longitudeDegrees: 114.15)) }
        let line = road([(500, 256), (500, 280)], kind: kind)
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: flat.bounds), world: flat)
        var bed = builder.roadBed(of: Map3DBaseMap(roads: [line]))
        var piece = try XCTUnwrap(bed.pieces.first)
        let lift = (kind == .motorway ? piece.lift : Map3DScene.Builder.sidewalkLift) - 0.02
        piece.levels = piece.along.map { distance in
            let over = drop + ((endDrop ?? drop) - drop) * Float(distance / 24)
            return (20 + over) - lift
        }
        bed.pieces[0] = piece
        if !building.isEmpty { bed.buildingGuard.add(ring: building) }
        builder.state.roadBed = bed
        builder.addRoadBedWalls([line])
        return builder.meshes.values.flatMap(\.vertices)
    }

    func testCutAndFillHaveSolidWallsAndCoping() throws {
        for drop: Float in [-3, 1] {
            let vertices = try walls(drop: drop)
            let crest: Float = drop < 0 ? 20.08 : 21
            XCTAssertEqual(vertices.count, 2 * 8 * 4, "eight quads per side, including both ends and the sole")
            XCTAssertTrue(vertices.allSatisfy { $0.surface == .concrete })
            for sign: Float in [-1, 1] {
                let side = vertices.filter { ($0.x - 500) * sign > 0 }
                let normal = drop < 0 ? -sign : sign
                let front = side.filter { $0.color == Map3DPalette.concrete }
                let back = side.filter { $0.nx * normal < -0.99 && $0.y < crest }
                XCTAssertEqual(front.count, 4)
                XCTAssertTrue(front.allSatisfy { $0.nx * normal > 0.99 && $0.x == 500 + 7 * sign })
                XCTAssertEqual(back.count, 2, "the two bottom corners on the reverse face")
                let x = try XCTUnwrap(front.first?.x)
                XCTAssertTrue(back.allSatisfy { abs($0.x - (x - 0.30 * normal)) < 0.001 })
                let cap = side.filter { $0.ny > 0.99 }
                XCTAssertEqual(cap.count, 4)
                let xs = cap.map(\.x)
                XCTAssertEqual(try XCTUnwrap(xs.max()) - XCTUnwrap(xs.min()), 0.30, accuracy: 0.001)
                XCTAssertTrue(cap.allSatisfy { abs($0.y - crest - 0.08) < 0.001 })
                XCTAssertEqual(side.filter { $0.ny < -0.99 }.count, 4)
                XCTAssertEqual(side.filter { abs($0.nz) > 0.99 }.count, 8)
            }
        }
    }

    /// Decision 2327: from afar a road's wall counts as how far its height
    /// leans, though laid among what carries the bridges; and the size it
    /// was laid at is as it was after. Decision 2526: that is its face;
    /// what of it is in the soil, its ends, coping and railing go first.
    func testFromAfarAWallCountsAsItsOwnHeight() throws {
        let flat = try world(hillside: false)
        let line = road([(500, 256), (500, 280)], kind: .secondary)
        for drop in [Float(1), 6] {
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: flat.bounds), world: flat)
            var bed = builder.roadBed(of: Map3DBaseMap(roads: [line]))
            bed.pieces[0].levels = bed.pieces[0].along.map { _ in 20 + drop - (Map3DScene.Builder.sidewalkLift - 0.02) }
            builder.state.roadBed = bed
            builder.sizing = Map3DFarDetail.bridgeStructure
            builder.addRoadBedWalls([line])
            XCTAssertEqual(builder.sizing, Map3DFarDetail.bridgeStructure)
            let parts = builder.baseParts.values.flatMap { $0 }
            // A face and the rest of it each side.
            let face = Map3DFarDetail.rank(size: (drop + Map3DScene.Builder.wallFoot) * Map3DFarDetail.heightSeen)
            let rest = Map3DFarDetail.rank(size: Map3DRoadBed.railHeight * Map3DFarDetail.heightSeen)
            XCTAssertEqual(parts.map(\.rank), [face, rest, face, rest], "\(drop) m")
            XCTAssertEqual(parts.map(\.count)[0], 6)
            XCTAssertEqual(parts.map(\.count)[2], 6)
            XCTAssertGreaterThan(parts[1].count, 24)
            XCTAssertLessThan(face, Map3DFarDetail.level(distance: 5_500))
            XCTAssertLessThan(rest, Map3DFarDetail.level(distance: Map3DFarDetail.from + 1))
            // What is left from afar is the two faces, the wall's own height.
            guard let mesh = builder.meshes.values.first else { return XCTFail("no wall") }
            for part in [parts[0], parts[2]] {
                let ys = mesh.indices[part.first..<part.first + part.count].map { mesh.vertices[Int($0)].y }
                XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), drop + Map3DScene.Builder.wallFoot, accuracy: 0.05, "\(drop) m")
            }
        }
    }

    func testRailStartsAtTwoMetresOfExposedFillOnly() throws {
        for drop: Float in [-4, 1.99, 2, 3] {
            let vertices = try walls(drop: drop)
            let rail = vertices.filter { $0.color == Map3DPalette.rail }
            if drop < 2 {
                XCTAssertTrue(rail.isEmpty, "neither deep cuts nor the buried foot qualify")
                XCTAssertTrue(vertices.allSatisfy { $0.surface == .concrete })
                continue
            }
            let cap = try XCTUnwrap(vertices.filter { $0.surface == .concrete }.map(\.y).max())
            XCTAssertEqual(try XCTUnwrap(rail.map(\.y).max()), cap + 1, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(rail.map(\.y).min()), cap, accuracy: 0.001)
            XCTAssertEqual(rail.filter { $0.ny > 0.99 }.count, 8, "a continuous top rail on each side")
            XCTAssertEqual(rail.filter { abs($0.y - cap) < 0.001 }.count, 2 * 4 * 4, "four crossed posts per 24 m side")
            XCTAssertTrue(rail.allSatisfy { abs($0.x - 500) > 6.85 && abs($0.x - 500) <= 7 })
        }
        // The drop reaches 2 m at z = 265, between two 2 m samples.
        for ascending in [true, false] {
            let vertices = try walls(drop: ascending ? 1.25 : 2.75, endDrop: ascending ? 3.25 : 0.75)
            let z = vertices.filter { $0.color == Map3DPalette.rail }.map(\.z)
            XCTAssertEqual(try XCTUnwrap(ascending ? z.min() : z.max()), 265, accuracy: 0.001)
        }
    }

    func testOnlyHongKongCutFacesUsePaleShotcrete() throws {
        for hongKong in [true, false] {
            for drop: Float in [-3, 3] {
                let faces = try walls(drop: drop, hongKong: hongKong).filter {
                    abs($0.x - 500) == 7 && abs($0.nx) > 0.99 && $0.y < 20
                }
                let expected = hongKong && drop < 0 ? Map3DPalette.paved : Map3DPalette.concrete
                XCTAssertEqual(faces.count, 4)
                XCTAssertTrue(faces.allSatisfy { $0.color == expected && $0.surface == .concrete })
            }
        }
    }

    func testWallBackAndRailKeepBuildingSetbackBetweenSamples() throws {
        for drop: Float in [-3, 3] {
            // A thin footprint between z = 266 and 268. Its nearest edge
            // clears the original face but is only 15 cm off the new back.
            let back: Double = drop < 0 ? 507.3 : 506.7
            let sign: Double = drop < 0 ? 1 : -1
            func eastWall(clearance: Double) throws -> [Map3DVertex] {
                let x = back + sign * clearance
                let ring = [Map3DBaseMap.Point(x: x, z: 266.8), .init(x: x + sign, z: 266.8),
                            .init(x: x + sign, z: 267.2), .init(x: x, z: 267.2)]
                return try walls(drop: drop, building: ring).filter { $0.x > 500 }
            }
            let blocked = try eastWall(clearance: 0.15)
            XCTAssertTrue(blocked.contains { $0.z < 266 })
            XCTAssertTrue(blocked.contains { $0.z > 268 })
            XCTAssertTrue(blocked.count.isMultiple(of: 4))
            for i in stride(from: 0, to: blocked.count - 3, by: 4) {
                let face = blocked[i..<(i + 4)]
                XCTAssertTrue(face.allSatisfy { $0.z <= 266.6 } || face.allSatisfy { $0.z >= 267.4 })
            }
            let clear = try eastWall(clearance: 0.25).filter { $0.color == Map3DPalette.concrete }
            XCTAssertEqual(Set(clear.map(\.z)), [256, 280], "a clear panel stays whole")
        }
    }

    func testTaiwanMotorwayHasNoRoadBedWallOrRail() throws {
        for drop: Float in [-3, 3] {
            XCTAssertTrue(try walls(drop: drop, kind: .motorway).isEmpty)
        }
        // At a ridge of uniform height across the road the 1:1 grass
        // slopes run out horizontally by exactly the depth of the cut.
        let ridge = try world(hillside: false) { column, _ in
            20 + max(0, 16 - 8 * abs(column - 8))
        }
        let line = road([(40, 512), (984, 512)], kind: .motorway)
        let map = Map3DBaseMap(roads: [line])
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: ridge.bounds), world: ridge)
        builder.state.roadGrade = builder.gradeMotorways(of: map)
        builder.state.roadBed = builder.roadBed(of: map)
        let crest = try XCTUnwrap(builder.state.roadGrade.cuts.runs.joined().first { $0.rail.x == 512 })
        let depth = 36 - crest.floorHeight
        XCTAssertGreaterThan(depth, 2)
        XCTAssertEqual(crest.rim.minus - crest.floor.minus, depth, accuracy: 0.001)
        XCTAssertEqual(crest.rim.plus - crest.floor.plus, depth, accuracy: 0.001)
        XCTAssertTrue(builder.state.roadBed.cuts.isEmpty)
        builder.addRoadBedWalls([line])
        XCTAssertTrue(builder.meshes.isEmpty)
    }

    func testWallChunksMatchWholeMeshBitForBit() throws {
        let slope = try world(hillside: true)
        func builtWalls(in region: WorldRegion, bounds: Map3DBaseMap.Bounds) -> Map3DScene.Builder {
            let line = road([(500, 320), (500, 704)], kind: .secondary, bounds: bounds)
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: region, world: slope)
            builder.state.roadBed = builder.roadBed(of: Map3DBaseMap(roads: [line]))
            builder.addRoadBedWalls([line])
            return builder
        }
        let whole = builtWalls(in: WorldRegion(bounds: slope.bounds), bounds: Self.bounds)
        XCTAssertEqual(whole.meshes.count, 2)
        let side = Double(Map3DScene.chunkSize)
        let m = Map3DScene.Builder.metre
        for (key, mesh) in whole.meshes {
            let z = Double(key.row) * side
            let region = WorldRegion(minX: 0, minY: z * m, maxX: side * m, maxY: (z + side) * m)
            let part = builtWalls(in: region, bounds: .init(minX: 0, minZ: z, maxX: side, maxZ: z + side))
            XCTAssertEqual(part.meshes.count, 1)
            let chunk = try XCTUnwrap(part.meshes[key])
            XCTAssertTrue(mesh.vertices.contains { $0.color == Map3DPalette.rail })
            XCTAssertEqual(chunk.indices, mesh.indices)
            XCTAssertTrue(chunk.vertices.withUnsafeBytes { bytes in
                mesh.vertices.withUnsafeBytes { bytes.elementsEqual($0) }
            }, "wall positions, normals, colours and texture coordinates in \(key)")
        }
    }

    /// A road along a hillside: both kerbs, both pavements' edges and its
    /// centre line at one height, the ground's highest under it (less the
    /// slack); never under the ground; a wall down its downhill side, none
    /// on its uphill side.
    func testARoadAlongAHillsideIsLevelAcross() throws {
        var builder = built(try world(hillside: true), roads: [road([(500, 40), (500, 984)], kind: .secondary)])
        let all = triangles(builder)
        let half = Float(Map3DRoadBed.half(.secondary, ramp: false))
        XCTAssertEqual(half, 7, "a secondary road's 8 m and a 3 m pavement each side")
        let bed = hill(500 + half) - Map3DRoadBed.slack
        let lift = Map3DScene.Builder.lift(of: .secondary)
        for z: Float in [100, 333, 512, 700, 931] {
            for x: Float in [496.2, 500, 503.8] {
                XCTAssertEqual(try XCTUnwrap(top(x, z, in: all, colour: Map3DPalette.road(.secondary)), "\(x) \(z)"), bed + lift, accuracy: 0.02, "the road at \(x), \(z)")
            }
            for x: Float in [493.2, 506.8] {
                let pavement = try XCTUnwrap(top(x, z, in: all, colour: builder.look.streets.sidewalk), "\(x) \(z)")
                XCTAssertEqual(pavement, bed + Map3DScene.Builder.sidewalkLift, accuracy: 0.02, "the pavement at \(x), \(z)")
                XCTAssertGreaterThan(pavement, builder.drawnGround(x: x, z: z), "over the ground at \(x), \(z)")
            }
        }
        // The wall: concrete from the downhill pavement's edge down into
        // the ground there, and none uphill, where the ground meets it.
        let concrete = all.flatMap { $0 }.filter { $0.color == Map3DPalette.concrete }
        let downhill = concrete.filter { abs($0.x - (500 - half)) < 0.05 }, uphill = concrete.filter { abs($0.x - (500 + half)) < 0.05 }
        XCTAssertFalse(downhill.isEmpty, "a wall down the downhill side")
        XCTAssertTrue(uphill.isEmpty, "none on the uphill side")
        XCTAssertEqual(try XCTUnwrap(downhill.map(\.y).max()), bed + Map3DScene.Builder.sidewalkLift - 0.02, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(downhill.map(\.y).min()), hill(500 - half) - 0.3, accuracy: 0.02)
        // Straight and level along: the bed bends nowhere, so the road is
        // no more pieces than the ground's grid cuts it into.
        let road = all.filter { $0[0].color == Map3DPalette.road(.secondary) }
        XCTAssertLessThanOrEqual(road.count, 2 * 2 * 16 + 8, "\(road.count) triangles")
        // And the wall one piece a cell (every 64 m of the world's metres
        // along it), not one every step.
        XCTAssertLessThanOrEqual(concrete.count / 3, 2 * (16 + 1), "\(concrete.count / 3) triangles of wall")
    }

    /// A bed is kept as its bends: the samples the line through the others
    /// passes more than ``Map3DRoadBed/tolerance`` from, and every fixed
    /// one; what lies past a fixed sample changes nothing before it.
    func testABedIsKeptAsItsBends() {
        let along = (0...10).map { Double($0) * 2 }
        func bends(_ levels: [Float], fixed: Set<Int> = []) -> [Int] {
            Map3DRoadBed.bends(along: along, levels: levels, fixed: along.indices.map { $0 == 0 || $0 == 10 || fixed.contains($0) })
        }
        let straight = along.map { Float($0) * 0.25 }
        XCTAssertEqual(bends(straight), [0, 10], "a straight climb: its ends")
        XCTAssertEqual(bends(straight, fixed: [3]), [0, 3, 10], "a fixed one stays")
        var kinked = straight
        for index in 6...10 { kinked[index] = straight[6] }
        XCTAssertEqual(bends(kinked), [0, 6, 10], "where it turns")
        var rough = straight
        rough[4] += 0.04
        XCTAssertEqual(bends(rough), [0, 10], "within the tolerance: left out")
        rough[4] += 0.02
        XCTAssertEqual(bends(rough), [0, 4, 10], "past it: kept")
        // Between the fixed ones only: a chunk built apart, which sees the
        // road no further than the next fixed sample, keeps the same.
        var other = kinked
        other[2] += 1
        XCTAssertEqual(bends(kinked, fixed: [4]).filter { $0 >= 4 }, bends(other, fixed: [4]).filter { $0 >= 4 })
        XCTAssertLessThan(2 * Map3DRoadBed.tolerance, Map3DScene.Builder.sidewalkLift - Map3DRoadBed.slack, "the ground stays covered")
    }

    /// Roads over rough ground (every corner at another height, each
    /// cell's two triangles creased): level across, longitudinally smoothed
    /// (cutting local crests via `outsideTrenches` with concrete cut/fill
    /// walls instead of bouncing over every 64 m corner), and simplified
    /// to far fewer pieces than one every ``Map3DRoadBed/step``.
    func testRoadsOverRoughGroundAreCutAtTheirBedsBends() throws {
        let rough = try world(hillside: false) { column, row in 20 + 2 * ((column * 5 + row * 3) % 7) }
        let lines: [[(Double, Double)]] = [[(100, 130), (420, 470), (560, 500), (900, 870)], [(120, 800), (500, 640), (880, 200)]]
        let map = Map3DBaseMap(roads: lines.map { road($0, kind: .secondary) })
        // SceneAssembly order: roadBed BEFORE addGround so cuts remove overhanging hills.
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: rough.bounds), world: rough)
        builder.trackCover = Map3DTrackCover(rough.railwaySnapshot(), builder: &builder)
        builder.state.roadBed = builder.roadBed(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        builder.addTrenches()
        let all = triangles(builder)
        let half = Map3DRoadBed.half(.secondary, ramp: false)
        var length = 0.0
        var roadGrades: [Float] = [], rawGrades: [Float] = []
        for line in lines {
            for (a, b) in zip(line, line.dropFirst()) {
                let span = ((b.0 - a.0) * (b.0 - a.0) + (b.1 - a.1) * (b.1 - a.1)).squareRoot()
                length += span
                let way = ((b.0 - a.0) / span, (b.1 - a.1) / span)
                var prevRoad: Float?, prevRaw: Float?
                for travelled in stride(from: 12.0, to: span - 12, by: 8.0) {
                    func at(_ across: Double) -> (Float, Float) {
                        (Float(a.0 + way.0 * travelled + way.1 * across), Float(a.1 + way.1 * travelled - way.0 * across))
                    }
                    let left = at(-3.5), right = at(3.5)
                    let kerbs = [left, right].map { top($0.0, $0.1, in: all, colour: Map3DPalette.road(.secondary)) }
                    XCTAssertEqual(try XCTUnwrap(kerbs[0]), try XCTUnwrap(kerbs[1]), accuracy: 0.02, "level across \(travelled) m along")
                    let mid = at(0)
                    let rTop = try XCTUnwrap(top(mid.0, mid.1, in: all, colour: Map3DPalette.road(.secondary)))
                    let groundOver = Map3DTrenchTests.heights(over: mid.0, mid.1, in: all, colours: [Map3DPalette.ground]).filter { $0 > rTop + 0.05 }
                    XCTAssertTrue(groundOver.isEmpty, "cut clears ground over road at \(travelled) m: \(groundOver)")
                    let raw = builder.drawnGround(x: mid.0, z: mid.1)
                    if let pr = prevRoad, let pg = prevRaw {
                        roadGrades.append(abs(rTop - pr) / 8)
                        rawGrades.append(abs(raw - pg) / 8)
                    }
                    prevRoad = rTop; prevRaw = raw
                    _ = half
                }
            }
        }
        let peakRoadGrade = roadGrades.max() ?? 0, peakRawGrade = rawGrades.max() ?? 0
        let avgRoadGrade = roadGrades.reduce(0, +) / Float(max(1, roadGrades.count))
        let avgRawGrade = rawGrades.reduce(0, +) / Float(max(1, rawGrades.count))
        XCTAssertLessThan(peakRoadGrade, peakRawGrade, "longitudinal smoothing reduces peak grade (\(peakRoadGrade) vs \(peakRawGrade))")
        XCTAssertLessThan(avgRoadGrade, avgRawGrade * 0.90, "longitudinal smoothing eases average grade across rough terrain (\(avgRoadGrade) vs \(avgRawGrade))")
        let everyStep = Int(length / Map3DRoadBed.step) * 2
        let lanes = all.filter { $0[0].color == Map3DPalette.road(.secondary) }.count
        let walls = all.filter { $0[0].color == Map3DPalette.concrete }.count
        XCTAssertLessThan(lanes, everyStep / 4, "\(lanes) triangles of road over \(Int(length)) m")
        XCTAssertLessThan(walls, everyStep / 2, "\(walls) triangles of cut/fill walls, both sides, over \(Int(length)) m")
        XCTAssertGreaterThan(walls, 0)
    }

    /// An edge under ``Map3DRoadBed/wall`` over the ground has no wall: a
    /// kerb's height is left open, as a pavement's edge always was.
    func testALowEdgeHasNoWall() throws {
        let half = Float(Map3DRoadBed.half(.secondary, ramp: false))
        // 1 m a corner: the bed 2 × 7 m / 64 less the slack over the
        // downhill edge's ground, the pavement 0.24 m more: 0.31 m.
        let over = 2 * half / 64 - Map3DRoadBed.slack + Map3DScene.Builder.sidewalkLift - 0.02
        XCTAssertLessThan(over, Map3DRoadBed.wall)
        let gentle = triangles(built(try world(hillside: true, climb: 1), roads: [road([(500, 40), (500, 984)], kind: .secondary)]))
        XCTAssertFalse(gentle.contains { $0[0].color == Map3DPalette.concrete }, "no wall under a kerb's height")
        // 4 m a corner: 0.97 m, a wall.
        let steeper = triangles(built(try world(hillside: true, climb: 4), roads: [road([(500, 40), (500, 984)], kind: .secondary)]))
        XCTAssertTrue(steeper.contains { $0[0].color == Map3DPalette.concrete })
    }

    /// On level ground nothing moves: the road on the ground, no wall.
    func testARoadOnLevelGroundLiesOnIt() throws {
        let builder = built(try world(hillside: false), roads: [road([(500, 40), (500, 984)], kind: .secondary), road([(40, 512), (984, 512)], kind: .minor)])
        let all = triangles(builder)
        for (x, z): (Float, Float) in [(497, 200), (503, 700), (500, 512)] {
            XCTAssertEqual(try XCTUnwrap(top(x, z, in: all, colour: Map3DPalette.road(.secondary))), 20 + Map3DScene.Builder.lift(of: .secondary), accuracy: 0.001)
        }
        XCTAssertEqual(try XCTUnwrap(top(300, 513, in: all, colour: Map3DPalette.road(.minor))), 20 + Map3DScene.Builder.lift(of: .minor), accuracy: 0.001)
        XCTAssertFalse(all.contains { $0[0].color == Map3DPalette.concrete }, "no wall on level ground")
    }

    /// A side street up the hill meets the road along it at the road's
    /// height, and comes down from it at ``Map3DRoadBed/ramp`` over its
    /// own ground: no step at the junction; far from it, on the ground.
    func testASideStreetMeetsTheRoadAtItsHeight() throws {
        var builder = built(try world(hillside: true), roads: [road([(500, 40), (500, 984)], kind: .secondary), road([(200, 512), (500, 512)], kind: .minor)])
        let all = triangles(builder)
        let half = Float(Map3DRoadBed.half(.secondary, ramp: false))
        let bed = hill(500 + half) - Map3DRoadBed.slack
        let minor = Map3DScene.Builder.lift(of: .minor)
        // On the main road's bed, at its height.
        for x: Float in [494, 497, 499.5] {
            XCTAssertEqual(try XCTUnwrap(top(x, 512, in: all, colour: Map3DPalette.road(.minor)), "\(x)"), bed + minor, accuracy: 0.05, "at \(x)")
        }
        // Down from where it is held (a step and a metre past the bed's
        // edge, on the bed's own samples: within 3 m of the edge): what
        // holds it up there less 15 cm a metre, on its own ground beyond.
        var last = bed + minor
        for back: Float in [4, 8, 12, 16, 20, 24] {
            let x = 500 - half - back
            let here = try XCTUnwrap(top(x, 512, in: all, colour: Map3DPalette.road(.minor)), "\(x)")
            let low = hill(x) + (bed - hill(500 - half)) - Map3DRoadBed.ramp * back, high = hill(x) + (bed - hill(497 - half)) - Map3DRoadBed.ramp * (back - 3)
            XCTAssertGreaterThanOrEqual(here, max(low, hill(x)) + minor - 0.02, "\(back) m down the ramp")
            XCTAssertLessThanOrEqual(here, max(high, hill(x)) + minor + 0.02, "\(back) m down the ramp")
            XCTAssertLessThan(here, last, "down all the way")
            XCTAssertLessThanOrEqual(last - here, 4 * (0.25 + Map3DRoadBed.ramp) + 0.02, "no steeper than its ground and the ramp")
            last = here
        }
        // Decision 2255: the ramp on a hill already too steep is spread further down it, so that
        // the street is as little steeper than the hill as it can be: gone within 100 m.
        let foot = try XCTUnwrap(top(460, 512, in: all, colour: Map3DPalette.road(.minor))) - hill(460) - minor
        XCTAssertGreaterThanOrEqual(foot, -0.02)
        XCTAssertLessThan(foot, 0.2)
        for x: Float in [250, 400] {
            XCTAssertEqual(try XCTUnwrap(top(x, 512, in: all, colour: Map3DPalette.road(.minor)), "\(x)"), hill(x) + minor, accuracy: 0.02, "on its own ground at \(x)")
        }
        // Its own kerbs level all the way (its ground is level across).
        for x: Float in [300, 470, 485] {
            let north = try XCTUnwrap(top(x, 510, in: all, colour: Map3DPalette.road(.minor))), south = try XCTUnwrap(top(x, 514, in: all, colour: Map3DPalette.road(.minor)))
            XCTAssertEqual(north, south, accuracy: 0.02, "at \(x)")
        }
        XCTAssertEqual(builder.roadGround(at: .init(x: 499, z: 512), along: (1, 0), onDeck: false), bed, accuracy: 0.05)
    }

    /// Two carriageways side by side on a gentle slope take one height
    /// (neither's pavement over the other's lanes); on a steep one each
    /// keeps its own.
    func testCarriagewaysSideBySideTakeOneHeight() throws {
        let roads = [road([(500, 40), (500, 984)], kind: .trunk), road([(488, 984), (488, 40)], kind: .trunk)]
        let half = Float(Map3DRoadBed.half(.trunk, ramp: false))
        let steep = built(try world(hillside: true), roads: roads)
        let upper = try XCTUnwrap(steep.state.roadBed.level(at: .init(x: 500, z: 500), along: (0, 1), onDeck: false))
        let lower = try XCTUnwrap(steep.state.roadBed.level(at: .init(x: 488, z: 500), along: (0, 1), onDeck: false))
        XCTAssertEqual(upper, hill(500 + half) - Map3DRoadBed.slack, accuracy: 0.01)
        XCTAssertEqual(lower, hill(488 + half) - Map3DRoadBed.slack, accuracy: 0.01, "3 m apart in height: each its own")
        // 2 m a corner: the two beds 0.375 m apart, so one height.
        let gentle = built(try world(hillside: true, climb: 2), roads: roads)
        let high = try XCTUnwrap(gentle.state.roadBed.level(at: .init(x: 500, z: 500), along: (0, 1), onDeck: false))
        let low = try XCTUnwrap(gentle.state.roadBed.level(at: .init(x: 488, z: 500), along: (0, 1), onDeck: false))
        XCTAssertEqual(high, 20 + (500 + half) / 32 - Map3DRoadBed.slack, accuracy: 0.01)
        XCTAssertEqual(low, high, accuracy: 0.001)
        XCTAssertEqual(Map3DRoadBed.taper(0.4), 0.4)
        XCTAssertEqual(Map3DRoadBed.taper(1.5), 0.5)
        XCTAssertEqual(Map3DRoadBed.taper(3), 0)
    }

    /// Two tiles' pieces of one road meet at one height, as the whole
    /// road's, and a chunk's reach holds what a bed depends on.
    func testPiecesOfOneRoadMeet() throws {
        XCTAssertLessThanOrEqual(Map3DRoadBed.reach, Map3DBaseMap.bridgeReach, "the base map reads the roads a bed depends on")
        XCTAssertLessThanOrEqual(Double(Map3DRoadBed.passes) * (Double(Map3DRoadBed.tallest / Map3DRoadBed.ramp) + 20), Map3DRoadBed.reach)
        let hillside = try world(hillside: true)
        let line: [(Double, Double)] = [(200, 300), (800, 700)]
        let west = road(line, kind: .tertiary, bounds: .init(minX: 0, minZ: 0, maxX: 480, maxZ: 1_024))
        let east = road(line, kind: .tertiary, bounds: .init(minX: 480, minZ: 0, maxX: 1_024, maxZ: 1_024))
        let split = triangles(built(hillside, roads: [west, east])), whole = triangles(built(hillside, roads: [road(line, kind: .tertiary)]))
        // No step where the tiles meet (decision 2255: it was up to 6 cm on a hill this steep).
        let ends = [Float(479.95), 480.05].map { x in top(x, 300 + (x - 200) * 2 / 3, in: split, colour: Map3DPalette.road(.tertiary)) }
        XCTAssertEqual(try XCTUnwrap(ends[1]) - (try XCTUnwrap(ends[0])), 0.1 / 4, accuracy: 0.01, "the hill's own rise over 10 cm")
        for x: Float in [380, 470, 479, 481, 490, 600] {
            let z = 300 + (x - 200) * 2 / 3
            let a = try XCTUnwrap(top(x, z, in: split, colour: Map3DPalette.road(.tertiary)), "\(x)")
            let b = try XCTUnwrap(top(x, z, in: whole, colour: Map3DPalette.road(.tertiary)), "\(x)")
            XCTAssertEqual(a, b, accuracy: 0.02, "at \(x)")
        }
    }

    /// Decision 1182: intersecting classes share the higher class's exact
    /// junction elevation (`primary > minor`), and the lower class ramps
    /// smoothly off the plateau without any step at the junction.
    func testPriorityJunctionSharesHigherRoadElevation() throws {
        let rough = try world(hillside: false) { column, row in
            // Make East-West trunk/primary corridor higher at x = 512 than N-S approaches
            column == 8 ? 30 : 20 + (row % 2) * 2
        }
        let primaryRoad = road([(100, 512), (900, 512)], kind: .primary)
        let minorRoad = road([(512, 100), (512, 900)], kind: .minor)
        let map = Map3DBaseMap(roads: [primaryRoad, minorRoad])
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: rough.bounds), world: rough)
        builder.trackCover = Map3DTrackCover(rough.railwaySnapshot(), builder: &builder)
        builder.state.roadBed = builder.roadBed(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        let pBed = try XCTUnwrap(builder.state.roadBed.level(at: .init(x: 512, z: 512), along: (1, 0), onDeck: false))
        let mBed = try XCTUnwrap(builder.state.roadBed.level(at: .init(x: 512, z: 512), along: (0, 1), onDeck: false))
        XCTAssertEqual(pBed, mBed, accuracy: 0.01, "intersecting roads share exact junction elevation")
        // The minor road's own way there has no say in it: with only its few metres across the
        // junction, the primary's height is the same (the junction level, as decision 2255 holds it).
        var alone = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: rough.bounds), world: rough)
        alone.trackCover = Map3DTrackCover(rough.railwaySnapshot(), builder: &alone)
        alone.state.roadBed = alone.roadBed(of: Map3DBaseMap(roads: [primaryRoad, road([(512, 500), (512, 524)], kind: .minor)]))
        let primaryAlone = try XCTUnwrap(alone.state.roadBed.level(at: .init(x: 512, z: 512), along: (1, 0), onDeck: false))
        XCTAssertEqual(pBed, primaryAlone, accuracy: 0.01, "higher road class owns the junction height")
    }

    /// Decision 1182 / HK-ROAD-CUTS: on Hong Kong's surveyed Mid-Levels roads
    /// (`StreetLevelGrid`), surveyed levels below ground cut smoothly into the
    /// slope with `roadBed` built before `addGround`, generating vertical
    /// concrete retaining walls on the uphill side while leaving terrain above
    /// cut corridors removed.
    func testHongKongSurveyedCutWallsAndClearedGround() throws {
        let ground = try HongKongMapTests.ground()
        let heights = try XCTUnwrap(ground.heights)
        let grid = try XCTUnwrap(heights.streetLevels)
        var hkWorld = GameWorld.newOverseasGame(ground, balance: Money(1_000_000))
        // As in the launcher, enable mapped ground before the builder reads
        // the height grid. An unmapped world reports 0 m even on the hillside.
        try hkWorld.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: hkWorld))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let regionPt = frame.worldPosition(latitude: 22.2798, longitude: 114.1510)
        let reach = 700.0
        let reg = WorldRegion(minX: regionPt.x - reach * metre,
                              minY: regionPt.y - reach * metre,
                              maxX: regionPt.x + reach * metre,
                              maxY: regionPt.y + reach * metre)
        let tiles = try HongKongBaseMapTests.tiles()
        let originX = reg.minX, originY = reg.minY
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: reg, originX: originX, originY: originY)
        var builder = Map3DScene.Builder(originX: originX, originY: originY, region: reg, world: hkWorld, heights: heights)
        XCTAssertEqual(builder.look.streets, .hongKong)
        XCTAssertGreaterThan(builder.drawnGround(x: Float(reach), z: Float(reach)), 0, "Mid-Levels terrain must be loaded")
        let levels = Map3DStreetLevels(grid: grid, frame: frame, originX: originX, originY: originY)
        builder.state.streets.levels = levels
        builder.trackCover = Map3DTrackCover(hkWorld.railwaySnapshot(), builder: &builder)
        builder.state.roadBed = builder.roadBed(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        let tris = triangles(builder)
        let groundTris = tris.filter { $0[0].color == Map3DPalette.ground }
        XCTAssertFalse(groundTris.isEmpty)
        var surveyedCuts = 0
        for road in map.groundRoads where road.kind != .motorway && road.points.count >= 2 {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let len = hypot(b.x - a.x, b.z - a.z)
                guard len >= 2 else { continue }
                let way = ((b.x - a.x) / len, (b.z - a.z) / len)
                for d in stride(from: min(2.0, len * 0.5), to: len, by: 8.0) {
                    let mid = Map3DBaseMap.Point(x: a.x + way.0 * d, z: a.z + way.1 * d)
                    // groundRoads includes neighbouring tiles used for bridge approaches.
                    guard builder.contains(x: originX + mid.x * metre, y: originY + mid.z * metre),
                          let bed = builder.state.roadBed.level(at: mid, along: way, onDeck: false) else { continue }
                    let raw = builder.drawnGround(x: Float(mid.x), z: Float(mid.z))
                    if raw - bed > 0.3 {
                        let groundOver = Map3DTrenchTests.heights(over: Float(mid.x), Float(mid.z), in: groundTris, colours: [Map3DPalette.ground])
                            .filter { $0 > bed + Map3DScene.Builder.lift(of: road.kind) + 0.08 }
                        XCTAssertTrue(groundOver.isEmpty, "cut corridor must clear hillside ground above lowered HK road: \(groundOver)")
                        if let survey = levels.surveyed(x: mid.x, z: mid.z), survey.weight > 0 {
                            surveyedCuts += 1
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(surveyedCuts, 0, "Mid-Levels surveyed cuts exist")
        XCTAssertFalse(builder.state.roadBed.cuts.isEmpty, "cut trenches generated for HK below-ground roads")
        XCTAssertTrue(tris.contains { $0[0].color == Map3DPalette.concrete }, "ordinary concrete remains on fills")
        XCTAssertTrue(tris.contains { $0[0].color == Map3DPalette.paved && $0[0].surface == .concrete && abs($0[0].ny) < 0.01 },
                      "surveyed cuts have pale shotcrete faces")
    }

    /// Decision 1182: a bridge's open end (`end.rise` via `bridgeDecks`)
    /// meets its adjoining cut ground road smoothly with zero vertical cliff.
    func testBridgeEndMeetsSmoothedGroundRoad() throws {
        let hillWorld = try world(hillside: true, climb: 8)
        let gRoad = road([(100, 512), (450, 512)], kind: .secondary)
        let bridge = Map3DBaseMap.Road(kind: .secondary, isRamp: false,
                                       points: [.init(x: 450, z: 512), .init(x: 700, z: 512)],
                                       bounds: Self.bounds, bridgeLevel: 1)
        let map = Map3DBaseMap(roads: [gRoad, bridge])
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: hillWorld.bounds), world: hillWorld)
        builder.trackCover = Map3DTrackCover(hillWorld.railwaySnapshot(), builder: &builder)
        builder.state.roadBed = builder.roadBed(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        let all = triangles(builder)
        let atGroundSide = try XCTUnwrap(top(448, 512, in: all, colour: Map3DPalette.road(.secondary)))
        let atBridgeSide = try XCTUnwrap(top(452, 512, in: all, colour: Map3DPalette.road(.secondary)))
        XCTAssertEqual(atGroundSide, atBridgeSide, accuracy: 0.55, "bridge end meets ground road smoothly (grade rise + continuity)")
    }

    /// Decision 1182: road cut corridors (`state.roadBed.cuts`) stop outside
    /// roadside building footprints registered via `prepareRoadCutBuildings`,
    /// never slicing into adjacent buildings or plinths.
    func testCutRoadStopsOutsideBuildingFootprint() throws {
        let ridgeWorld = try world(hillside: false) { _, row in row == 8 ? 35 : 20 }
        let gRoad = road([(500, 100), (500, 900)], kind: .secondary)
        let map = Map3DBaseMap(roads: [gRoad])
        let m = Map3DScene.Builder.metre
        let footprint: [(x: Double, y: Double)] = [
            (503.5 * m, 495 * m), (515.0 * m, 495 * m), (515.0 * m, 530 * m), (503.5 * m, 530 * m),
        ]
        let building = Map3DFootprints.Building(storeys: 3, storeysFrom: .landsd, use: 0, rings: [footprint])
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: ridgeWorld.bounds), world: ridgeWorld)
        builder.trackCover = Map3DTrackCover(ridgeWorld.railwaySnapshot(), builder: &builder)
        builder.prepareRoadCutBuildings([building])
        builder.state.roadBed = builder.roadBed(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)

        XCTAssertNotNil(builder.cutting(at: Map3DBaseMap.Point(x: 500, z: 512), includeRoadBeds: true),
                        "road ridge cut corridor still runs along centreline outside building")
        XCTAssertNil(builder.cutting(at: Map3DBaseMap.Point(x: 504.0, z: 512), includeRoadBeds: true),
                     "road cut stops outside building edge")
        XCTAssertNil(builder.cutting(at: Map3DBaseMap.Point(x: 506.0, z: 512), includeRoadBeds: true),
                     "road cut does not enter building interior")
    }

    /// Decision 1182: `bends(at:along:onDeck:turning:)` only returns bends
    /// within half a `step` of the queried position along the piece, so bends
    /// on a distant angled/perpendicular leg of the same polyline are never
    /// projected onto a straight stretch in `bedCuts` (preserving both mesh
    /// cleanliness and incremental chunk rebuild determinism).
    func testBedCutsIgnoreBendsOnDistantLegOfSameRoad() throws {
        let flat = try world(hillside: false)
        // Bent road whose second leg runs across the z-range of the first leg,
        // crossed by side roads far from the first leg (x = 300, 500, 700).
        let main = road([(100, 100), (100, 300), (900, 150)], kind: .primary)
        let crossA = road([(300, 100), (300, 350)], kind: .minor)
        let crossB = road([(500, 100), (500, 350)], kind: .minor)
        let crossC = road([(700, 100), (700, 350)], kind: .minor)
        let map = Map3DBaseMap(roads: [main, crossA, crossB, crossC])
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: flat.bounds), world: flat)
        builder.trackCover = Map3DTrackCover(flat.railwaySnapshot(), builder: &builder)
        builder.state.roadBed = builder.roadBed(of: map)

        let cuts = builder.bedCuts(from: .init(x: 100, z: 100), to: .init(x: 100, z: 300), along: (0, 1), onDeck: false)
        XCTAssertEqual(cuts, [], "distant bends on the angled leg must not project onto the flat north-south leg")
        let local = builder.state.roadBed.bends(at: .init(x: 100, z: 200), along: (0, 1), onDeck: false, turning: false)
        XCTAssertTrue(local.isEmpty, "no bends lie within half a step of the flat midpoint")
    }
}
