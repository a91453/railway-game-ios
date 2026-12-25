import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2075: Kishiwada Castle in Osaka, the studio's model of its keep
/// and inner bailey: as it was passed, over the very ground it was surveyed
/// on, every step of its three stairs there near and far; its gate's sill on
/// the land bridge, its moat cut down to its own water with nothing of the
/// map's ground over the water, the grass foot of the walls or the stairs;
/// the streets and the real buildings round it left as they were, and
/// standing beside the Nankai Main Line.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DKishiwadaCastleTests: XCTestCase {
    private static let landmark = Map3DKishiwadaCastle.registration
    /// The studio's origin, the middle of the keep's outline, from which it
    /// measured everything.
    private static let origin = (latitude: 34.4587898, longitude: 135.3707662)
    /// The studio's 0 over the model's foot: how deep its bases go.
    private static let base: Float = 11
    private static func surveyed(_ v: Map3DVertex) -> Float { v.z - base }

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, the dolphins on the keep's ridge and
    /// the stone wall under the keep. It is registered at the middle of its
    /// footprint, 25 m from the keep, and the keep stands where it would at
    /// the studio's origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(shift.east, -22.25, accuracy: 0.01)
        XCTAssertEqual(shift.north, 12.25, accuracy: 0.01)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, OverseasMap.kansai.packFolder)
        for (full, triangles) in [(true, 3_400), (false, 1_420)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let corners = model.vertices.map { SIMD3($0.x + shift.east, $0.y + shift.north, Self.surveyed($0)) }
            func expect(_ values: [Float], _ low: Float, _ high: Float, _ name: String) throws {
                XCTAssertEqual(try XCTUnwrap(values.min()), low, accuracy: 0.02, "\(name) \(full)")
                XCTAssertEqual(try XCTUnwrap(values.max()), high, accuracy: 0.02, "\(name) \(full)")
            }
            try expect(corners.map(\.x), -87, 42.5, "east")
            try expect(corners.map(\.y), -50.5, 75, "north")
            try expect(corners.map(\.z), -11, 25.39, "up")
            // The two dolphins, the same way either side of the origin.
            let fish = corners.filter { $0.z > 25.3 }
            XCTAssertGreaterThanOrEqual(fish.count, 2)
            let middle = fish.reduce(SIMD3<Float>.zero, +) / Float(fish.count)
            XCTAssertLessThan(hypot(middle.x, middle.y), 0.6, "the keep off its own ground: \(middle), \(full)")
        }
    }

    /// The stone and concrete steps counted on the photographs, all there
    /// near and far: the small keep's sixteen and three, the south-eastern
    /// postern's twenty-three, four and eleven, the garden's fourteen.
    func testEveryStepIsThereNearAndFar() {
        let stairs: [(name: String, x: ClosedRange<Float>, y: ClosedRange<Float>, colour: UInt32, steps: Int, low: Float, high: Float)] = [
            ("the small keep's", 17...23, 6...12, Map3DPalette.limestoneWarm, 16, -0.13, 2.42),
            ("its door's", 21...25, 5.5...9.5, Map3DPalette.concrete, 3, 2.63, 3.05),
            ("the postern's", 25...49, -46...(-29.5), Map3DPalette.limestoneWarm, 38, -6.84, -0.48),
            ("the garden's", -43...(-23.5), 13.5...33, Map3DPalette.limestoneWarm, 14, -4.07, -1.47)]
        for full in [true, false] {
            let treads = Self.level(Self.landmark.model(full: full))
            for stair in stairs {
                let heights = Set(treads.filter { t in
                    t.colour == stair.colour && t.corners.allSatisfy { stair.x.contains($0.x) && stair.y.contains(-$0.z) && $0.y > Self.base + stair.low - 0.011 && $0.y < Self.base + stair.high + 0.011 }
                }.map { Int((($0.corners[0].y - Self.base) * 100).rounded()) }).sorted()
                // A corner stone of the wall may lie level among them.
                let steps = heights.filter { height in heights.contains { abs($0 - height) >= 15 && abs($0 - height) <= 21 } }
                XCTAssertGreaterThanOrEqual(steps.count, stair.steps, "\(stair.name) \(full)")
                XCTAssertEqual(Float(heights.first ?? 0) / 100, stair.low, accuracy: 0.011, "\(stair.name) \(full)")
                XCTAssertEqual(Float(heights.last ?? 0) / 100, stair.high, accuracy: 0.011, "\(stair.name) \(full)")
                XCTAssertTrue(zip(heights, heights.dropFirst()).allSatisfy { $1 - $0 <= 21 }, "a step left out: \(stair.name) \(full)")
            }
        }
    }

    /// Its windows are glass, all upright, lit after dark; nothing else is.
    func testOnlyItsWindowsAreGlass() {
        for full in [true, false] {
            let panes = Self.landmark.model(full: full).vertices.filter { $0.layer != LandmarkMesh.plain }
            XCTAssertFalse(panes.isEmpty)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 })
            XCTAssertEqual(Set(panes.map(\.color)), [Map3DPalette.signBracket], "\(full)")
        }
    }

    /// From each of Kansai's beginnings: seen from above, no ground the map
    /// lays is over any of it (its moat, the grass foot of its walls, its
    /// stairs, its garden), the moat's water is one level sheet from its far
    /// bank to the grass foot of the walls, over the model's own strip of it
    /// and nothing else, and the
    /// land bridge comes up to the gate a hand's breadth under its sill.
    func testItStandsInItsMoatWhereverTheGameBegan() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let models = [true, false].map { full in (full: full, tops: Tops(Self.level(Self.landmark.model(full: full), steep: 0.7).map(\.corners))) }
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let round = stride(from: Float(-100), through: 100, by: 10).flatMap { x in stride(from: Float(-100), through: 100, by: 10).map { builder.steadyGround(x: x, z: $0) } }
            guard seen.insert(round).inserted else { continue }
            let foot = Self.foot(builder), laid = Self.laid(builder)
            for model in models {
                var spots = 0, open = 0, bridged = 0, least = Float.infinity
                for x in stride(from: Float(-64.6), through: 64.6, by: 0.4) {
                    for y in stride(from: Float(-62.6), through: 62.6, by: 0.4) {
                        guard let top = model.tops.heights(x, -y).max() else { continue }
                        spots += 1
                        guard let over = laid.heights(x, -y).max() else { open += 1; continue }
                        // The strip of moat it carries on before its gate,
                        // where the game has the land bridge.
                        if top < Map3DKishiwadaCastle.water, x > -34, x < -25, y > 39, y < 48.5 { bridged += 1; continue }
                        least = min(least, foot + top - over)
                    }
                }
                print("DECISION-2075 \(model.full ? "near" : "far"): \(spots) spots, \(open) over the cut, \(bridged) under the land bridge, else at least \(least) m over the ground")
                XCTAssertGreaterThan(spots, 50_000)
                XCTAssertGreaterThan(open, 50_000)
                XCTAssertLessThan(bridged, 150)
                XCTAssertGreaterThan(least, 0.02, "the ground over it, \(model.full)")
            }
            try checkMoat(laid, builder)
            checkGate(laid, models.map(\.tops), foot)
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    private func checkMoat(_ laid: Tops, _ builder: Map3DScene.Builder) throws {
        let foot = Self.foot(builder), level = foot + Map3DKishiwadaCastle.water
        let banks = try XCTUnwrap(builder.state.terraces.walls[Self.landmark.id])
        let sheet = stride(from: 0, to: banks.indices.count - 2, by: 3).map { at in (0..<3).map { banks.vertices[Int(banks.indices[at + $0])] } }
            .filter { $0[0].layer == Map3DVertex.water }
        XCTAssertTrue(sheet.allSatisfy { $0.allSatisfy { abs($0.y - level) < 0.01 && $0.ny > 0.99 } })
        let water = Tops(sheet.map { $0.map { Map3DPoint($0.x, $0.y, $0.z) } })
        var spots = 0, low = Float.infinity, high = -Float.infinity
        // Off the whole metres its corners may lie on.
        for x in stride(from: Float(-94.77), through: 97, by: 1) {
            for y in stride(from: Float(-86.67), through: 91, by: 1) where Self.landmark.terraces.contains(where: { $0.holds(x: x, y: y) }) {
                spots += 1
                XCTAssertFalse(water.heights(x, -y).isEmpty, "no water at \(x), \(y)")
                XCTAssertTrue(laid.heights(x, -y).isEmpty, "ground over the water at \(x), \(y)")
                let bank = builder.steadyGround(x: x, z: -y) - level
                low = min(low, bank)
                high = max(high, bank)
            }
        }
        print("DECISION-2075 the moat: \(spots) spots, its water \(low) to \(high) m under the ground, \(banks.triangleCount) triangles of banks and water")
        XCTAssertGreaterThan(spots, 19_000)
        XCTAssertGreaterThan(low, 1, "no bank")
        XCTAssertLessThan(high, 5, "a gorge, not a moat")
        XCTAssertLessThan(banks.triangleCount, 1_200)
        // The model's own water is just under it, so all of it shines alike,
        // and everything else of the model is over it.
        for full in [true, false] {
            let model = Self.level(Self.landmark.model(full: full))
            let own = model.filter { $0.colour == Map3DPalette.water }.flatMap(\.corners).map { Map3DKishiwadaCastle.water - $0.y }
            XCTAssertGreaterThan(try XCTUnwrap(own.min()), 0.1)
            XCTAssertLessThan(try XCTUnwrap(own.max()), 0.2)
            XCTAssertGreaterThan(try XCTUnwrap(model.filter { $0.colour != Map3DPalette.water }.flatMap(\.corners).map(\.y).min()) - Map3DKishiwadaCastle.water, 0.4, "under water")
        }
    }

    /// Down the middle of the way into the gate, from the land bridge
    /// outside to the gate's sill and in.
    private func checkGate(_ laid: Tops, _ models: [Tops], _ foot: Float) {
        for tops in models {
            var last: Float?, bridge = 0, floor = 0, step: Float = 0
            // From 20 m out to the inner end of the gate hall; what is
            // walked on is the lowest thing over the moat's bottom.
            for metre in stride(from: Float(20), through: -6, by: -0.25) {
                let x = -28.2 - metre * 0.735, y = 42.4 + metre * 0.678
                let ground = laid.heights(x, -y).max()
                let sill = tops.heights(x, -y).map { $0 + foot }.filter { $0 > foot + 4 }.min()
                guard let here = [ground, sill].compactMap({ $0 }).filter({ $0 < foot + 6.6 }).max() else {
                    XCTFail("a gap in the way \(metre) m out")
                    continue
                }
                if sill == nil { bridge += 1 } else { floor += 1 }
                if let last { step = max(step, abs(here - last)) }
                last = here
            }
            print("DECISION-2075 the way in: \(bridge) spots of the land bridge, \(floor) of the gate's floor, the highest step \(step) m")
            XCTAssertGreaterThan(bridge, 60)
            XCTAssertGreaterThan(floor, 15)
            XCTAssertLessThan(step, 0.35, "a step at the sill")
        }
    }

    /// The base map's lake there is cut away with the ground, all of it,
    /// and is no lake to swim on; the others stay.
    func testItsMoatStandsInTheLakesPlace() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let sunk = map.sinkingLakes(in: builder.state.terraces.ponds)
        XCTAssertEqual(builder.state.terraces.ponds.count, Self.landmark.terraces.count)
        XCTAssertEqual(sunk.areas.count, map.areas.count)
        XCTAssertEqual(map.sinkingLakes(in: []).areas.filter(\.isLake).count, map.areas.filter(\.isLake).count)
        let changed = map.areas.indices.filter { map.areas[$0].isLake != sunk.areas[$0].isLake }
        XCTAssertEqual(changed.count, 1)
        let lake = sunk.areas[try XCTUnwrap(changed.first)]
        for p in lake.rings[0] {
            let near = Self.landmark.terraces.map { Self.distance(Float(p.x), -Float(p.z), to: $0) }.min() ?? .infinity
            XCTAssertLessThan(near, 0.1, "the lake's shore at \(p.x), \(-p.z)")
        }
        // Laid, only a thread of it is left, behind the banks' stones.
        builder.target = .near
        var taken = Set<Map3DScene.ChunkKey>()
        builder.addArea(lake, taking: &taken)
        let left = builder.nearMeshes.values.reduce(Float(0)) { sum, mesh in
            sum + stride(from: 0, to: mesh.indices.count - 2, by: 3).reduce(Float(0)) { total, at in
                let t = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }
                return total + abs((t[1].x - t[0].x) * (t[2].z - t[0].z) - (t[1].z - t[0].z) * (t[2].x - t[0].x)) / 2
            }
        }
        print("DECISION-2075 \(left) m² of the map's own lake left")
        XCTAssertLessThan(left, 10)
        XCTAssertTrue(builder.state.baseMap.lakeCells.isEmpty, "ducks over the moat")
        XCTAssertTrue(builder.isOverWater(Map3DPoint(30, 0, 72)), "nothing keeps off the moat")
    }

    /// The streets run clear of its moat; its own outlines are not drawn
    /// again (the keep's, way 573872905, the small keep's, 242226325, and the
    /// two of the galleries and the turret, 573379018 and 564165709) and
    /// nothing else round it is taken.
    func testOnTheMap() throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })

        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        let moat = Self.landmark.terraces
        var streets = 0, street = Float.infinity, bank = Float.infinity
        for road in map.roads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2) + Map3DScene.Builder.sidewalk(of: road.kind)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                guard Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
                streets += 1
                street = min(street, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0) - half)
                let steps = max(1, Int((to - from).length))
                for step in 0...steps {
                    let p = from + (to - from) * (Float(step) / Float(steps))
                    bank = min(bank, (moat.map { Self.distance(p.x, -p.z, to: $0) }.min() ?? 0) - half)
                }
            }
        }
        print("DECISION-2075 the nearest street's edge \(street) m from it, \(bank) m from its moat, of \(streets)")
        XCTAssertGreaterThan(streets, 5, "Kishiwada's own base map")
        XCTAssertGreaterThan(street, 10, "a street by it")
        XCTAssertGreaterThan(bank, 0, "a street in its moat")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        builder.target = .near
        let placed = Self.triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 200 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard Self.triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
                XCTAssertGreaterThan(moat.map { Self.distance(a.x, -a.z, to: $0) }.min() ?? 0, 0, "a building in the moat at \(a.x), \(-a.z)")
            }
        }
        print("DECISION-2075 not drawn \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn within 200 m, the nearest \(neighbour) m away")
        XCTAssertEqual(gone.count, 4, "its own outlines alone")
        for own in [SIMD2<Float>(-37.1, 30), SIMD2(-40.9, 10.7), SIMD2(22.2, -12.3), SIMD2(28.6, 4.5)] {
            XCTAssertTrue(gone.contains { hypot($0.x - own.x, $0.y - own.y) < 2 }, "\(own)")
        }
        XCTAssertGreaterThan(stays, 100)
        XCTAssertGreaterThan(neighbour, 20)
    }

    /// The real Nankai Main Line runs 156 m south-east of it: bought, its
    /// track is laid clear of the castle and its moat, which stay.
    @MainActor
    func testItStandsBesideTheNankaiMainLine() throws {
        let session = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine, rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["nankai:NK"], on: session)
        let landmark = Self.landmark, world = session.world
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let place = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let centre = builder.point(x: place.x, y: place.y, height: 0)
        let track = builder.state.track.trackLines.filter { $0.kind != .tunnel }.flatMap { zip($0.points, $0.points.dropFirst()) }.map { a, b in
            Set(landmark.model(full: false).vertices.map { SIMD2($0.x, $0.y) })
                .map { Map3DScene.Builder.distance(Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y), Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)) }.min() ?? .infinity
        }.min() ?? .infinity
        print("DECISION-2075 the Nankai Main Line bought: the nearest track \(track) m away")
        XCTAssertTrue(built.contains(landmark.id))
        XCTAssertGreaterThan(track, 100, "the line laid by the castle")
        XCTAssertLessThan(track, 250, "the line that passes it")
    }

    // MARK: -

    /// The triangles of `model` that lie level (or no steeper than `steep`),
    /// each with its colour, metres east, over the foot and south.
    private static func level(_ model: LandmarkMesh, steep: Float = 0.999) -> [(colour: UInt32, corners: [Map3DPoint])] {
        stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at in
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            return t[0].nz > steep ? (t[0].color, t.map { Map3DPoint($0.x, $0.z, -$0.y) }) : nil
        }
    }

    /// The ground as the map lays it round the landmark, its terraces cut.
    private static func laid(_ planned: Map3DScene.Builder) -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        return Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 140 && abs($0.z) < 140 } })
    }

    /// The model's foot over the map's datum.
    private static func foot(_ builder: Map3DScene.Builder) -> Float { builder.steadyGround(x: 0, z: 0) - landmark.sink }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it and its terraces planned.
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
        let snapshot = world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return builder
    }

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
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

    /// How far (`x`, `y`) is from `terrace`, 0 on it.
    private static func distance(_ x: Float, _ y: Float, to terrace: Map3DLandmarkTerrace) -> Float {
        if terrace.holds(x: x, y: y) { return 0 }
        let ring = terrace.ring.map { Map3DPoint($0.x, 0, -$0.y) }
        return ring.indices.map { Map3DScene.Builder.distance(Map3DPoint(x, 0, -y), ring[$0], ring[($0 + 1) % ring.count]) }.min() ?? .infinity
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
