import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2282: Sun Moon Lake's Wenwu Temple, the studio's model of the
/// whole precinct in the place of its three halls: as it was passed, facing
/// the lake; every level at the height it was measured at wherever the game
/// began, the hill cut away over them and nothing left bare; its neighbours
/// kept, its own outlines alone taken from the map; and its woods clear of it.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DWenwuTempleTests: XCTestCase {
    private static let landmark = Map3DWenwuTemple.registration
    private static let grove = Map3DWenwuMainHallGrove.registration
    /// The studio's zero, the foot of the steps from the road, over the
    /// model's foot and over the datum.
    private static let zero: Float = 7.60, level: Float = 804.05

    /// Every triangle kept, near and far in the same box; the pillars of the
    /// stone gate on the hill behind the highest; no glass; and none of the
    /// halls it took the place of left.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark, half = landmark.size
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.id.contains("wenwu") }.map(\.id).sorted(), [Self.grove.id, landmark.id].sorted())
        XCTAssertFalse(Map3DSunMoonLandmark.all.contains { $0.name.contains("wenwu") })
        XCTAssertEqual(landmark.map, "taiwan")
        XCTAssertEqual(landmark.baseHeight - landmark.sink + Self.zero, Self.level, accuracy: 0.001)
        for (full, triangles) in [(true, 9_848), (false, 4_196)] {
            let model = landmark.model(full: full), vertices = model.vertices
            XCTAssertEqual(model.indices.count / 3, triangles)
            for (found, wanted) in try [(XCTUnwrap(vertices.map(\.x).min()), -half.x / 2), (XCTUnwrap(vertices.map(\.x).max()), half.x / 2),
                                        (XCTUnwrap(vertices.map(\.y).min()), -half.y / 2), (XCTUnwrap(vertices.map(\.y).max()), half.y / 2),
                                        (XCTUnwrap(vertices.map(\.z).min()), 0), (XCTUnwrap(vertices.map(\.z).max()), half.z)] {
                XCTAssertEqual(found, wanted, accuracy: 0.02, "\(full)")
            }
            XCTAssertFalse(vertices.contains(where: \.isWindow), "it has no glass")
            // Decision 2242: its walls, lions, brackets, gold and white stone
            // are lit at night, its roofs are not.
            let lit = Set(vertices.filter { $0.layer == Map3DVertex.floodlit }.map(\.color))
            XCTAssertEqual(lit, [Map3DPalette.heritageBrick, Map3DPalette.slatGold, Map3DPalette.bracketGreen, Map3DPalette.patinaGreen,
                                 Map3DPalette.tileWhite], "lit at night")
            XCTAssertTrue(vertices.allSatisfy { $0.layer == LandmarkMesh.plain || $0.layer == Map3DVertex.floodlit }, "nothing of it glows")
            print("DECISION-2282", full ? "near" : "far", "floodlit share", Map3DLandmarkNightLightingTests.share(model, Map3DVertex.floodlit))
            // Up the line back from the archway, which faces 236.31 degrees
            // (3 west to 2 south).
            let top = try XCTUnwrap(vertices.max { $0.z < $1.z })
            XCTAssertGreaterThan((top.x * 3 + top.y * 2) / Float(13).squareRoot(), 40, "the gate on the hill behind")
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began. At every one of 64 beginnings, and on the maps
    /// of the whole island and of two cities, its foot is at one height and
    /// in the ground everywhere.
    func testItStandsAtOneHeightWhereverTheGameBegan() throws {
        let footprint = Self.tops(Self.landmark.model(full: true), foot: 0)
        let starts = (0..<64).map { (Start.here, Double($0 % 8) * 8, Double($0 / 8) * 8) } + [(.island, 0, 0), (.taipei, 0, 0), (.kaohsiung, 0, 0)]
        var middle: (Float, Float) = (.infinity, -.infinity), road = middle, under: (Float, Float) = (.infinity, -.infinity)
        for (start, east, north) in starts {
            var (builder, frame) = try Self.scene(start, east: east, north: north, half: 200)
            let ground = builder.steadyGround(x: 0, z: 0)
            middle = (min(middle.0, ground), max(middle.1, ground))
            // Half a metre before the lowest of the steps up from the road.
            let before = builder.steadyGround(x: -52.6, z: 35.1)
            road = (min(road.0, before), max(road.1, before))
            for x in stride(from: Float(-61), through: 61, by: 2) {
                for y in stride(from: Float(-53), through: 53, by: 2) where !footprint.heights(x, -y).isEmpty {
                    let ground = builder.steadyGround(x: x, z: -y)
                    under = (min(under.0, ground), max(under.1, ground))
                }
            }
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id), "\(start) \(east) \(north)")
            let foot = try XCTUnwrap(builder.state.landmarks.placedGround[Self.landmark.id])
            XCTAssertEqual(foot + Self.zero, Self.level, accuracy: 0.001, "\(start) \(east) \(north): the studio's zero")
        }
        let foot = Self.level - Self.zero
        print("DECISION-2282 over \(starts.count) beginnings the ground at its middle is \(middle.0) to \(middle.1) m, under it \(under.0) to \(under.1) m, its foot \(foot) m; before the steps \(road.0) to \(road.1) m, their lowest \(Self.level) m")
        XCTAssertLessThan(middle.1, Self.landmark.baseHeight - 1, "the ground at its middle over the height it is held at")
        XCTAssertGreaterThan(under.0 - foot, 1, "its foot out of the ground")
    }

    /// Nothing the map lays as ground over any court or paving, near or far;
    /// no hole beside it.
    func testNothingLiesOverItsCourts() throws {
        let landmark = Self.landmark, foot = landmark.baseHeight - landmark.sink
        let bodies = [true, false].map { Self.tops(landmark.model(full: $0), foot: foot) }
        for (start, east, north) in [(Start.here, 0.0, 0.0), (.here, 32, 0), (.here, 0, 32), (.here, 32, 32), (.here, 16, 48), (.here, 48, 16), (.island, 0, 0)] {
            let name = "\(start) \(east) \(north)"
            let (planned, _) = try Self.scene(start, east: east, north: north, half: 200)
            XCTAssertEqual(planned.state.terraces.stands[landmark.id], true, name)
            let walls = try XCTUnwrap(planned.state.terraces.walls[landmark.id]), laid = Self.laid(planned)
            for (full, body) in zip([true, false], bodies) {
                var spots = 0, uncut = -Float.infinity, buried = -Float.infinity, over = -Float.infinity, bare = 0, holes = 0, past = 0
                var covered: [String] = []
                for x in stride(from: Float(-68.13), to: 68, by: 0.5) {
                    for y in stride(from: Float(-60.17), to: 60, by: 0.5) {
                        let heights = body.heights(x, -y), own = planned.steadyGround(x: x, z: -y), top = laid.heights(x, -y).max()
                        let terrace = landmark.terraces.first { $0.holds(x: x, y: y) }
                        if let highest = heights.max() {
                            spots += 1
                            guard let terrace else {
                                past += 1
                                over = max(over, own - highest)
                                if own - highest > 0.05 { covered.append("\(x) \(y) \(own - highest)") }
                                continue
                            }
                            let floor = foot + terrace.floor(x: x, y: y)
                            uncut = max(uncut, own - floor)
                            if let top { buried = max(buried, top - floor) }
                            if highest < floor { bare += 1 }
                        } else if terrace != nil {
                            // A terrace takes the model's paving, not its own.
                            bare += 1
                        } else if top == nil {
                            holes += 1
                        }
                    }
                }
                print("DECISION-2282 \(name) \(full ? "near" : "far"): \(spots) spots; the ground \(uncut) m over its courts before the cut, \(buried) m after; \(past) spots of it past the terraces, the ground \(over) m over them, \(covered.count) covered \(covered.prefix(12)); \(bare) bare, \(holes) holes; \(walls.triangleCount) triangles of walls")
                XCTAssertGreaterThan(spots, 20_000, name)
                XCTAssertGreaterThan(uncut, 5, "\(name): the hill it was cut out of")
                XCTAssertLessThan(buried, 0.001, "\(name): the ground over its paving")
                XCTAssertEqual(bare, 0, "\(name): a court that is not the model's")
                XCTAssertEqual(holes, 0, "\(name): a hole beside it")
            }
            XCTAssertLessThan(walls.triangleCount, 1_500, name)
        }
    }

    /// Of the real buildings round it only its own outlines are not drawn
    /// again; the Matchmaker Temple and the toilets beside it are, and
    /// neither they nor any other stands in it; the lake road, 9 m wide as the
    /// map draws it, no more than touches the forecourt's wall.
    func testOnTheMap() throws {
        let landmark = Self.landmark
        var (builder, frame) = try Self.scene(half: 400)
        let body = Self.tops(landmark.model(full: true), foot: 0)
        func inside(_ p: Map3DPoint) -> Bool { !body.heights(p.x, p.z).isEmpty }
        let map = Map3DBaseMap(tiles: try Self.tiles(), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var touching: [String] = [], deepest: Float = 0, seen = 0
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z)), length = (to - from).length
                guard length > 0.01 else { continue }
                seen += 1
                let side = Map3DPoint(-(to.z - from.z), 0, to.x - from.x) * (half / length), steps = max(1, Int((length * 2).rounded(.up)))
                for step in 0...steps {
                    let p = from + (to - from) * (Float(step) / Float(steps))
                    XCTAssertFalse(inside(p), "the middle of a \(road.kind) under it")
                    for way in [side, side * -1] where inside(p + way) {
                        // How far in from the road's edge the model is over it.
                        let deep = Float((0...100).last { inside(p + way * (1 - Float($0) / 100)) } ?? 0) / 100 * half, q = p + way
                        deepest = max(deepest, deep)
                        touching.append("\(road.kind) \(half * 2) m wide, \(deep) m in at \(q.x) \(-q.z)")
                    }
                }
            }
        }
        print("DECISION-2282 of \(seen) stretches of street under it, by half metres: \(touching)")
        XCTAssertLessThan(deepest, 0.4, "a street under it")
        XCTAssertLessThan(touching.count, 5, "a street under it")
        XCTAssertGreaterThan(seen, 5)

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).isSuperset(of: [landmark.id, Self.grove.id]))
        builder.target = .near
        let placed = Self.triangles(builder)
        let tiles = try FootprintTiles(data: Data(contentsOf: Self.maps.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        var gone: [SIMD2<Float>] = [], stays: [(middle: SIMD2<Float>, ring: [SIMD2<Float>], inside: Int)] = []
        for building in Map3DFootprints(tiles: tiles, frame: frame, region: builder.region).buildings {
            guard let corners = building.rings.first, corners.count >= 3 else { continue }
            let ring = corners.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 200 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            let at = SIMD2(middle.x, -middle.z)
            guard Self.triangles(alone) > placed else { gone.append(at); continue }
            stays.append((at, ring.map { SIMD2($0.x, -$0.z) }, ring.filter(inside).count))
        }
        print("DECISION-2282 not drawn \(gone.count): \(gone.map { "\($0.x) \($0.y)" })")
        print("DECISION-2282 drawn \(stays.count): \(stays.map { "\($0.middle.x) \($0.middle.y): \($0.inside)" })")
        XCTAssertTrue(stays.allSatisfy { $0.inside == 0 }, "a house in it")
        for spot in landmark.keeps {
            XCTAssertTrue(stays.contains { Self.holds($0.ring, SIMD2(spot.east, spot.north)) }, "the neighbour at \(spot) taken with it")
        }
        // Its own: each has its middle on the model.
        XCTAssertGreaterThan(gone.count, 0)
        XCTAssertTrue(gone.allSatisfy { inside(Map3DPoint($0.x, 0, -$0.y)) }, "a neighbour taken with it")
    }

    /// In a scene as the game builds it no tree or lamp of the map's stands
    /// in it; those round it stay.
    func testNoTreeOrLampOfTheMapsStandsInIt() throws {
        let (builder, _) = try Self.scene(half: 200)
        let half = 130 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: builder.originX - half, minY: builder.originY - half, maxX: builder.originX + half, maxY: builder.originY + half)
        let scene = Map3DScene(world: builder.world, snapshot: nil, skyline: nil, frame: (region, builder.originX, builder.originY),
                               baseMap: try Self.tiles(), cityTiles: [], heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get(), landCover: nil, lineBands: nil, railways: nil,
                               temples: nil, water: try Self.waterGrid.get())
        let body = Self.tops(Self.landmark.model(full: true), foot: 0)
        let props = scene.chunks.flatMap(\.props).map { Map3DPoint($0.transform[12], $0.transform[13], $0.transform[14]) }
        let standing = props.filter { !body.heights($0.x, $0.z).isEmpty }
        print("DECISION-2282 props \(props.count), in it \(standing)")
        XCTAssertTrue(standing.isEmpty)
        XCTAssertFalse(props.isEmpty, "nothing round it")
    }

    /// Its woods stand beside it, not in it, near and far, wherever the game
    /// began: of the grove made round the three halls the five trees and
    /// banks where the precinct now stands are gone (decision 2282).
    func testItsWoodsStandClearOfIt() throws {
        let landmark = Self.landmark, grove = Self.grove
        XCTAssertEqual(grove.model(full: true).indices.count / 3, 1_106)
        XCTAssertEqual(grove.model(full: false).indices.count / 3, 520)
        let body = Self.tops(landmark.model(full: true), foot: 0)
        for start in Start.allCases {
            let (builder, frame) = try Self.scene(start, half: 200)
            let place = frame.worldPosition(latitude: grove.latitude, longitude: grove.longitude)
            let at = builder.point(x: place.x, y: place.y, height: 0)
            for full in [true, false] {
                let model = grove.model(full: full)
                var inside = 0
                for index in stride(from: 0, to: model.indices.count - 2, by: 3) {
                    let c = (0..<3).map { model.vertices[Int(model.indices[index + $0])] }.map { SIMD2(at.x + $0.x, -at.z + $0.y) }
                    for i in 0...6 {
                        for j in 0...(6 - i) {
                            let p = c[0] + (c[1] - c[0]) * (Float(i) / 6) + (c[2] - c[0]) * (Float(j) / 6)
                            if !body.heights(p.x, -p.y).isEmpty { inside += 1 }
                        }
                    }
                }
                print("DECISION-2282 \(start) \(full ? "near" : "far"): the woods at \(at.x) \(-at.z), \(inside) spots of them in it")
                XCTAssertEqual(inside, 0, "\(start) \(full)")
            }
        }
    }

    /// A line across its courts leaves it out; a tunnel under them, or a
    /// line past the corner of the square round it, does not.
    func testTheTrackKeepsClear() throws {
        func stands(_ from: SIMD2<Float>, _ to: SIMD2<Float>, _ kind: TrackSectionKind = .surface) throws -> Bool {
            var (crossed, frame) = try Self.scene(half: 200)
            let a = Map3DPoint(from.x, 0, -from.y), b = Map3DPoint(to.x, 0, -to.y), steps = Int((b - a).length / 2)
            crossed.state.track.trackLines = [((0...steps).map { a + (b - a) * (Float($0) / Float(steps)) }, kind)]
            return crossed.addHongKongLandmarks(frame: frame).contains(Self.landmark.id)
        }
        XCTAssertFalse(try stands(SIMD2(-90, 0), SIMD2(90, 0)), "through the courts")
        XCTAssertTrue(try stands(SIMD2(-90, 0), SIMD2(90, 0), .tunnel), "a tunnel under them")
        XCTAssertTrue(try stands(SIMD2(-75, 10), SIMD2(-10, 75)), "past them, across the corner of the square round it")
    }

    // MARK: -

    /// The map of a game: 16 km round the temple, the whole of Taiwan's, or
    /// the island bought tile by tile from Taipei's or Kaohsiung's main
    /// station.
    private enum Start: CaseIterable {
        case here, island, taipei, kaohsiung
    }

    private static let maps = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    private static func tiles() throws -> BaseMapTiles {
        try BaseMapTiles(data: Data(contentsOf: maps.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
    }

    private static let waterGrid = Result {
        try WaterGrid(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
    }

    /// The scene round it in a game begun at `start`, `east` and `north`
    /// metres from there, its middle at the scene's, its ground as the map
    /// draws it and its terraces planned.
    private static func scene(_ start: Start = .here, east: Double = 0, north: Double = 0, half: Double)
        throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        var world: GameWorld
        switch start {
        case .here:
            let degree = 111_319.49
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north / degree,
                                                 longitudeDegrees: landmark.longitude + east / (degree * cos(landmark.latitude * .pi / 180))))
            let bounds = GameWorld.newGameBounds
            world = GameWorld.newGame(anchor: anchor, land: [], water: try waterGrid.get().cells(frame: RealWorldFrame(anchor: anchor, bounds: bounds), bounds: bounds))
        case .island:
            world = GameWorld.newWholeTaiwanGame()
        case .taipei, .kaohsiung:
            let pick = start == .taipei ? (25.0478, 121.5170) : (22.6394, 120.3025)
            let expansion = try XCTUnwrap(RealWorldExpansion(around: XCTUnwrap(GeoAnchor(latitudeDegrees: pick.0, longitudeDegrees: pick.1))))
            world = GameWorld.newRealWorldExpansionGame(expansion, ridersStep: 1_000)
        }
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), reach = half * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
        let snapshot = world.railwaySnapshot()
        builder.state.water.grid = try waterGrid.get()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return (builder, frame)
    }

    /// The ground as the map lays it, its terraces cut.
    private static func laid(_ planned: Map3DScene.Builder) -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        return Tops(builder.nearMeshes.values.flatMap(corners).filter { $0.contains { abs($0.x) < 140 && abs($0.z) < 140 } })
    }

    private static func corners(of mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) }
        }
    }

    private static func tops(_ model: LandmarkMesh, foot: Float) -> Tops {
        Tops(stride(from: 0, to: model.indices.count - 2, by: 3).map { at in
            (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { Map3DPoint($0.x, foot + $0.z, -$0.y) }
        })
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func holds(_ ring: [SIMD2<Float>], _ p: SIMD2<Float>) -> Bool {
        Map3DOceanParkRides.contains(ring.map { (x: Double($0.x), y: Double($0.y)) }, x: Double(p.x), y: Double(p.y))
    }

    /// Triangles seen from above, by the 8 m squares they reach.
    private struct Tops {
        private var cells: [SIMD2<Int32>: [[Map3DPoint]]] = [:]

        init(_ triangles: [[Map3DPoint]]) {
            for corners in triangles {
                let xs = corners.map(\.x), zs = corners.map(\.z)
                for column in Self.cell(xs.min()!)...Self.cell(xs.max()!) {
                    for row in Self.cell(zs.min()!)...Self.cell(zs.max()!) { cells[SIMD2(column, row), default: []].append(corners) }
                }
            }
        }

        private static func cell(_ x: Float) -> Int32 { Int32((x / 8).rounded(.down)) }

        /// The heights of every triangle over (or under) a point.
        func heights(_ x: Float, _ z: Float) -> [Float] {
            (cells[SIMD2(Self.cell(x), Self.cell(z))] ?? []).compactMap { t in
                let (a, b, c) = (t[0], t[1], t[2])
                let area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
                guard abs(area) > 1e-4 else { return nil }
                let v = ((x - a.x) * (c.z - a.z) - (z - a.z) * (c.x - a.x)) / area, w = ((b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x)) / area
                guard v >= 0, w >= 0, v + w <= 1 else { return nil }
                return a.y + (b.y - a.y) * v + (c.y - a.y) * w
            }
        }
    }
}
