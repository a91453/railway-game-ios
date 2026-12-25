import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2067: Nishinomiya Shrine in Hyogo, the studio's model of its
/// whole precinct: as it was passed, where it was surveyed, its paving,
/// steps and pond over the ground and the base map's own pond, the foot of
/// every part of it in the ground, its 30 outlines not drawn again and no
/// neighbour taken with them, and standing once the Hanshin Main Line
/// beside it is bought.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DNishinomiyaShrineTests: XCTestCase {
    private static let landmark = Map3DNishinomiyaShrine.registration
    /// The studio's origin, before the worship hall, from which it measured
    /// everything.
    private static let origin = (latitude: 34.73573, longitude: 135.33458)
    /// The studio's 0 over the model's foot: how deep its bases go.
    private static let datum: Float = 3.2

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the three crossed finials of the
    /// main hall, the great torii, the row of small red ones and the pond.
    /// It is registered at the middle of its footprint, 83.9 m from the
    /// studio's origin, and stands where it would at that origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 3_588), (false, 1_500)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { (at: SIMD3($0.x + shift.east, $0.y + shift.north, $0.z - Self.datum), color: $0.color) }
            func check(_ points: [SIMD3<Float>], east: (Float, Float), north: (Float, Float), top: Float, line: UInt = #line) throws {
                func reach(_ values: [Float]) throws -> (Float, Float) {
                    (try XCTUnwrap(values.min(), line: line), try XCTUnwrap(values.max(), line: line))
                }
                let x = try reach(points.map(\.x)), y = try reach(points.map(\.y)), z = try reach(points.map(\.z))
                for (found, wanted) in [(x.0, east.0), (x.1, east.1), (y.0, north.0), (y.1, north.1), (z.1, top)] {
                    XCTAssertEqual(found, wanted, accuracy: 0.02, "\(full)", line: line)
                }
            }
            func of(_ color: UInt32, _ holds: (SIMD3<Float>) -> Bool) -> [SIMD3<Float>] {
                corners.filter { $0.color == color && holds($0.at) }.map(\.at)
            }
            try check(corners.map(\.at), east: (-64.50, 127.99), north: (-180.19, 24.94), top: 11.20)
            XCTAssertEqual(try XCTUnwrap(corners.map(\.at.z).min()), -3.2, accuracy: 0.02)
            let finials = of(Map3DPalette.slatGold) { $0.z > 10 && $0.y < 14 }
            XCTAssertEqual(try XCTUnwrap(finials.map(\.x).min()), -2.06, accuracy: 0.02)
            XCTAssertEqual(try XCTUnwrap(finials.map(\.z).max()), 10.02, accuracy: 0.02)
            let torii = of(Map3DPalette.tankSteel) { $0.x > 110 && $0.z > 5.7 && $0.z < 8.47 }
            try check(torii, east: (116.47, full ? 119.74 : 119.73), north: (-158.78, -148.92), top: full ? 8.30 : 8.46)
            let red = of(Map3DPalette.terracottaTile) { $0.x < -45 && $0.y < -20 && $0.z > 2 }
            try check(red, east: full ? (-59.54, -54.16) : (-59.58, -54.12), north: full ? (-36.42, -34.28) : (-36.43, -34.27), top: 2.68)
            try check(of(Map3DPalette.water) { $0.z > 0 }, east: (-18.70, 20.30), north: (-90.20, -28.40), top: 0.08)
            // The assembly hall's windows are the only glass, near alone.
            XCTAssertEqual(model.vertices.contains { $0.layer != LandmarkMesh.plain }, full)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain || $0.color == Map3DPalette.paneSky })
        }
    }

    /// From each of Kansai's beginnings, neither the ground nor the woods
    /// and the pond the map lays on it are over its paving, its flights of
    /// steps, its pond or its islands, and the foot of every part of it,
    /// near and far, is in the ground.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let models = [true, false].map { Self.landmark.model(full: $0) }
        // What is trodden or swum on, level or nearly: each place once.
        let floors = Set(models.flatMap { Self.spots(of: $0) { Self.floors.contains($0.color) && $0.z > Self.datum - 0.05 && $0.z < Self.datum + 1.3 } }
            .map { SIMD3($0.x, $0.y, $0.z) })
        let levels = Set(floors.map { Int((($0.z - Self.datum) * 100).rounded()) })
        // The treads of the halls' and the side shrines' steps.
        for tread in [25, 39, 54, 69, 83, 31, 52, 74, 95, 59, 78, 97] { XCTAssertTrue(levels.contains(tread), "no step at \(tread) cm") }
        let feet = models.map(Self.feet)
        XCTAssertGreaterThan(feet[0].count, 60)
        XCTAssertGreaterThan(feet[1].count, 25)
        let bridges = models.flatMap(\.vertices).filter { $0.z < Self.datum - 0.3 && $0.z > Self.datum - 0.7 }
        XCTAssertGreaterThan(bridges.count, 20, "the two bridges' ends")
        var least = Float.infinity, bridge = Float.infinity, clear = Float.infinity, pond = Float.infinity
        var covers = Set<Map3DBaseMap.Cover>(), seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let foot = builder.steadyGround(x: 0, z: 0) - Self.landmark.sink
            func over(_ x: Float, _ y: Float) -> Float { builder.steadyGround(x: x, z: -y) - foot }
            let round = stride(from: Float(-104), through: 104, by: 8).flatMap { x in stride(from: Float(-104), through: 104, by: 8).map { over(x, $0) } }
            guard seen.insert(round).inserted else { continue }
            for corner in feet.joined().joined() { least = min(least, over(corner.x, corner.y) - corner.z) }
            for corner in bridges { bridge = min(bridge, over(corner.x, corner.y) - corner.z) }
            let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
            let areas = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY).areas
                .filter { $0.bounds.minX < 98 && $0.bounds.maxX > -98 && $0.bounds.minZ < 104 && $0.bounds.maxZ > -104 }
                .map { (cover: $0.cover, ring: ($0.rings.first ?? []).map { Map3DPoint(Float($0.x), 0, Float($0.z)) }) }
            for spot in floors {
                let here = areas.filter { Self.inside(spot.x, spot.y, $0.ring) }.map(\.cover)
                covers.formUnion(here)
                let shows = spot.z - over(spot.x, spot.y) - (here.map { Map3DScene.Builder.lift(of: $0) }.max() ?? 0)
                clear = min(clear, shows)
                if here.contains(.water) { pond = min(pond, shows) }
            }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
        print("DECISION-2067 \(floors.count) places at least \(clear) m over the map's ground, \(pond) m over its pond; "
              + "\(feet.map(\.count)) feet at least \(least) m in the ground, the bridges' ends \(bridge) m; the map's land there \(covers)")
        XCTAssertGreaterThan(floors.count, 3_000)
        XCTAssertTrue(covers.contains(.wood) && covers.contains(.water), "the base map's woods and pond: \(covers)")
        XCTAssertGreaterThan(clear, 0.05, "the map's ground or pond over its own")
        XCTAssertGreaterThan(least, 1.5, "in the air")
        XCTAssertGreaterThan(bridge, 0.02, "a bridge's end in the air")
    }

    /// The streets round it run clear of it; its own 30 outlines (the map
    /// has no others of the shrine's 56) are not drawn again, and none of
    /// the buildings round the precinct is taken.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var streets = 0, street = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2) + Map3DScene.Builder.sidewalk(of: road.kind)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                streets += 1
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
            }
        }
        print("DECISION-2067 the nearest street's edge \(street) m away of \(streets)")
        XCTAssertGreaterThan(streets, 5, "Nishinomiya's own base map")
        XCTAssertGreaterThan(street, 1, "on a street")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        let precinct = Self.precinct.map { Map3DPoint($0.0, 0, -$0.1) }
        var gone: [SIMD2<Float>] = [], stays = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 250 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            XCTAssertFalse(Self.inside(middle.x, -middle.z, precinct), "its own drawn as well at \(middle.x), \(-middle.z)")
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
        }
        print("DECISION-2067 not drawn \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 250 m")
        XCTAssertEqual(gone.count, 30)
        XCTAssertTrue(gone.allSatisfy { Self.inside($0.x, $0.y, precinct) }, "a neighbour gone")
        XCTAssertGreaterThan(stays, 200)
    }

    /// The real Hanshin Main Line passes north-west of it: bought, its track
    /// is laid clear of the shrine, which stays standing.
    @MainActor
    func testItStandsBesideTheHanshinLine() throws {
        let session = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine, rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["hanshin:HS"], on: session)
        let landmark = Self.landmark, world = session.world
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let place = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let centre = builder.point(x: place.x, y: place.y, height: 0)
        let points = Set(landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) }).map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
        let track = builder.state.track.trackLines.filter { $0.kind != .tunnel }.flatMap { zip($0.points, $0.points.dropFirst()) }.map { a, b in
            points.map { Map3DScene.Builder.distance($0, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity
        }.min() ?? .infinity
        print("DECISION-2067 the Hanshin Main Line bought: the nearest track \(track) m away")
        XCTAssertTrue(built.contains(landmark.id))
        XCTAssertGreaterThan(track, 30, "the line laid by the shrine")
        XCTAssertLessThan(track, 100, "the line that passes it")
    }

    // MARK: -

    /// The paving, the steps, the pond's water, its rim and its islands.
    private static let floors: Set = [Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.tankSteel, Map3DPalette.concrete,
                                      Map3DPalette.water, Map3DPalette.ballast, Map3DPalette.crown]

    /// The precinct (OpenStreetMap's way 581912257), metres east and north
    /// of the landmark's middle.
    private static let precinct: [(Float, Float)] = [
        (-103, 151), (28, 134), (29, 102), (69, 92), (69, 40), (96, 39), (91, -74), (79, -109), (-72, -96),
        (-56, -33), (-51, -34), (-48, -27), (-107, -12), (-111, -19), (-146, -3), (-138, 32), (-124, 137),
    ]

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it.
    private static func scene(_ ground: OverseasGround, start: Int) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 400 * Double(WorldCoordinate.unitsPerMetre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        builder.levelGround(under: world.railwaySnapshot())
        return builder
    }

    /// The lowest corners of each separate building or paved piece: the parts
    /// of the model joined by where their boxes meet, those of a part that
    /// stands on another left out.
    private static func feet(_ model: LandmarkMesh) -> [[SIMD3<Float>]] {
        var parent = Array(model.vertices.indices), first: [SIMD3<Int32>: Int] = [:]
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for (index, v) in model.vertices.enumerated() {
            let key = SIMD3(Int32((v.x * 100).rounded()), Int32((v.y * 100).rounded()), Int32((v.z * 100).rounded()))
            if let other = first[key] { parent[root(index)] = root(other) } else { first[key] = index }
        }
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let a = root(Int(model.indices[at]))
            for k in 1...2 { parent[root(Int(model.indices[at + k]))] = a }
        }
        var parts: [Int: [SIMD3<Float>]] = [:]
        for (index, v) in model.vertices.enumerated() { parts[root(index), default: []].append(SIMD3(v.x, v.y, v.z - datum)) }
        struct Box { var low: SIMD3<Float>, high: SIMD3<Float>, feet: [SIMD3<Float>] }
        let boxes = parts.values.map { corners in
            let low = corners.reduce(corners[0]) { pointwiseMin($0, $1) }, high = corners.reduce(corners[0]) { pointwiseMax($0, $1) }
            return Box(low: low, high: high, feet: corners.filter { $0.z < low.z + 0.05 })
        }
        // A part that stands on no lower one.
        return boxes.enumerated().filter { index, box in
            box.low.z < 1 && !boxes.enumerated().contains { other, b in
                other != index && b.low.z < box.low.z - 0.001 && b.high.z >= box.low.z - 0.05
                    && b.low.x < box.high.x && b.high.x > box.low.x && b.low.y < box.high.y && b.high.y > box.low.y
            }
        }.map { $0.element.feet.map { SIMD3($0.x, $0.y, $0.z + datum) } }
    }

    /// The level triangles of `model` that hold only corners `where`, a
    /// point every metre or so of them.
    private static func spots(of model: LandmarkMesh, where holds: (Map3DVertex) -> Bool) -> [Map3DVertex] {
        var spots: [Map3DVertex] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let a = model.vertices[Int(model.indices[at])], b = model.vertices[Int(model.indices[at + 1])], c = model.vertices[Int(model.indices[at + 2])]
            guard a.nz > 0.9, holds(a), holds(b), holds(c) else { continue }
            let steps = max(1, Int(max(hypot(b.x - a.x, b.y - a.y), hypot(c.x - a.x, c.y - a.y)).rounded(.up)))
            for i in 0...steps {
                for j in 0...(steps - i) {
                    let u = Float(i) / Float(steps), v = Float(j) / Float(steps)
                    var spot = a
                    spot.x += (b.x - a.x) * u + (c.x - a.x) * v
                    spot.y += (b.y - a.y) * u + (c.y - a.y) * v
                    spot.z += (b.z - a.z) * u + (c.z - a.z) * v
                    spots.append(spot)
                }
            }
        }
        return spots
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func inside(_ x: Float, _ y: Float, _ ring: [Map3DPoint]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (-a.z > y) != (-b.z > y) {
            if x < (b.x - a.x) * (y + a.z) / (a.z - b.z) + a.x { odd.toggle() }
        }
        return odd
    }
}
