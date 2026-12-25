import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2122: Suizenji Jojuen in Kumamoto, the studio's six models
/// round one pond: as they were passed, where they were surveyed; the
/// torii's steps down to the shore and both stone bridges over the ground
/// they stand on and the water under them, the islet holding the two inner
/// ends; no foot in the air; the five real outlines gone, the neighbours,
/// the streets and the railways clear of them.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DSuizenjiGardenTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything, and how
        /// deep its base goes under its 0.
        let latitude: Double, longitude: Double, base: Float
        let near: Int, far: Int
        /// Its box, metres east, north and up from that origin.
        let low: SIMD3<Float>, high: SIMD3<Float>
    }

    private static let shrine = Model(landmark: Map3DSuizenjiShrine.registration, latitude: 32.7918917, longitude: 130.7343696, base: 3,
                                      near: 2_594, far: 1_164, low: [-28.44, -46.79, -3], high: [20.50, 23.58, 9.04])
    private static let teahouse = Model(landmark: Map3DSuizenjiTeahouse.registration, latitude: 32.7908348, longitude: 130.7338411, base: 2.5,
                                        near: 1_196, far: 538, low: [-6.95, -8.10, -2.5], high: [6.99, 8.10, 9.02])
    private static let fuji = Model(landmark: Map3DSuizenjiFujiMound.registration, latitude: 32.7913322, longitude: 130.7355410, base: 2,
                                    near: 646, far: 284, low: [-20.20, -21.40, -2], high: [13.60, 16.00, 7.44])
    private static let noh = Model(landmark: Map3DSuizenjiNohStage.registration, latitude: 32.7898008, longitude: 130.7345203, base: 2,
                                   near: 1_000, far: 446, low: [-6.54, -13.97, -2], high: [17.96, 3.82, 8.64])
    private static let west = Model(landmark: Map3DSuizenjiWestBridge.registration, latitude: 32.7913253, longitude: 130.7340649, base: 2,
                                    near: 272, far: 120, low: [-8.45, -4.49, -2], high: [1.73, -0.41, 1.28])
    private static let east = Model(landmark: Map3DSuizenjiEastBridge.registration, latitude: 32.7913618, longitude: 130.7341782, base: 2,
                                    near: 272, far: 120, low: [-4.28, -2.30, -2], high: [4.28, 2.30, 1.28])
    private static let all = [shrine, teahouse, fuji, noh, west, east]

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: registered at the middle of its footprint, it
    /// stands where it would at the studio's origin.
    func testTheyStandAsSurveyed() throws {
        let frame = try Self.frame()
        for item in Self.all {
            let id = item.landmark.id, shift = Self.metres(from: (item.latitude, item.longitude), to: item.landmark, frame)
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, "fukuoka", id)
            for full in [true, false] {
                let model = item.landmark.model(full: full), name = "\(id) \(full)"
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let points = model.vertices.map { SIMD3($0.x + shift.x, $0.y + shift.y, $0.z - item.base) }
                let low = points.reduce(points[0]) { pointwiseMin($0, $1) }, high = points.reduce(points[0]) { pointwiseMax($0, $1) }
                for axis in 0..<3 {
                    XCTAssertEqual(low[axis], item.low[axis], accuracy: 0.02, "\(name) \(axis)")
                    XCTAssertEqual(high[axis], item.high[axis], accuracy: 0.02, "\(name) \(axis)")
                }
                XCTAssertTrue(model.vertices.allSatisfy { $0.layer == LandmarkMesh.plain }, "\(name) has no glass")
            }
        }
    }

    /// From each of Kyushu's beginnings: the shrine's court level at its
    /// surveyed height; no ground, land or lake over the torii's steps,
    /// the paving, the islets or the pond; the water one level sheet under
    /// them; both ends of each bridge on ground just under its deck, the
    /// inner two on the islet (way 682655812), and water under its arch; the
    /// foot of every part of all six in the ground.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let ground = try Self.kyushu()
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let spots = Self.all.flatMap { item in [-1, 0, 1].map { builder.steadyGround(x: Self.place(item, builder).x + 15 * $0, z: Self.place(item, builder).z) } }
            guard seen.insert(spots).inserted else { continue }
            XCTAssertEqual(builder.steadyGround(x: 0, z: 0), 9.62, accuracy: 0.001)
            for (x, z) in [(Float(-12), Float(30)), (40, 40), (-12, -10), (40, -10)] { XCTAssertEqual(builder.steadyGround(x: x, z: z), 9.62, accuracy: 0.05) }
            let laid = try Self.laid(builder, ground)
            try checkSteps(builder, laid)
            try checkPond(builder, laid)
            for bridge in [Self.west, Self.east] { try checkBridge(bridge, builder, laid) }
            for item in Self.all { checkFeet(item, builder) }
            for item in [Self.shrine, Self.teahouse, Self.noh] { checkFloor(item, builder, laid) }
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// The torii's eight steps: each seen from above, the lowest just over
    /// the paving at their foot and the ground cut away over them all.
    private func checkSteps(_ builder: Map3DScene.Builder, _ laid: Tops) throws {
        let foot = Self.foot(Self.shrine, builder)
        for full in [true, false] {
            let model = Tops(Self.triangles(of: Self.shrine, full: full, builder))
            var levels = Set<Int>(), least = Float.infinity
            for x in stride(from: Float(-1.2), through: 4.8, by: 0.2) {
                for y in stride(from: Float(-34.6), through: -30.9, by: 0.05) {
                    guard let tread = model.heights(x, -y).filter({ $0 < foot + 3 }).max() else { continue }
                    levels.insert(Int(((tread - foot - Self.shrine.base) * 100).rounded()))
                    // Nothing of the ground is left there, or it is lower.
                    if let top = laid.heights(x, -y).max() { least = min(least, tread - top) }
                }
            }
            XCTAssertGreaterThan(least, 0.05, "the ground over the steps")
            for tread in full ? [-60, -80, -100, -120, -140, -160, -180, -200] : [-60, -200] {
                XCTAssertTrue(levels.contains { abs($0 - tread) <= 2 }, "no step at \(tread) cm: \(levels.sorted())")
            }
        }
        // The studio's shore, 2.2 m under the court, is the paving's.
        XCTAssertEqual(Map3DSuizenjiShrine.shore - Self.shrine.base, -2.22, accuracy: 0.01)
        XCTAssertTrue(Map3DSuizenjiShrine.approach[0].holds(x: 1.8, y: -33))
        XCTAssertTrue(Map3DSuizenjiShrine.approach[1].holds(x: 1.8, y: -35.2))
    }

    /// The pond: water everywhere inside its shore but on the paving and the
    /// islets, at one level, with nothing of the map's over it.
    private func checkPond(_ builder: Map3DScene.Builder, _ laid: Tops) throws {
        let foot = Self.foot(Self.shrine, builder), level = foot + Map3DSuizenjiShrine.water
        let banks = try XCTUnwrap(builder.state.terraces.walls[Self.shrine.landmark.id])
        let own = stride(from: 0, to: banks.indices.count - 2, by: 3).map { at in (0..<3).map { banks.vertices[Int(banks.indices[at + $0])] } }
        let sheet = own.filter { $0[0].layer == Map3DVertex.water }
        XCTAssertTrue(sheet.allSatisfy { $0.allSatisfy { abs($0.y - level) < 0.01 && $0.ny > 0.99 } }, "one level sheet")
        func tops(_ t: [[Map3DVertex]]) -> Tops { Tops(t.map { $0.map { Map3DPoint($0.x, $0.y, $0.z) } }) }
        let water = tops(sheet), land = tops(own.filter { $0[0].layer != Map3DVertex.water && $0.allSatisfy { $0.ny > 0.99 } })
        let islets = Map3DSuizenjiShrine.islets, raised = islets + Map3DSuizenjiShrine.approach
        var spots = 0, turf = 0, deepest: Float = 0, shallowest = Float.infinity
        for x in stride(from: Float(-61), through: 72, by: 0.73) {
            for y in stride(from: Float(-263), through: -24, by: 0.73) where Map3DSuizenjiShrine.pond.contains(where: { $0.holds(x: x, y: y) }) || islets.contains(where: { $0.holds(x: x, y: y) }) {
                XCTAssertTrue(laid.heights(x, -y).isEmpty, "ground over the pond at \(x), \(y)")
                if let island = raised.first(where: { $0.holds(x: x, y: y) }) {
                    turf += 1
                    XCTAssertEqual(try XCTUnwrap(land.heights(x, -y).max(), "\(x), \(y)"), foot + island.floor(x: x, y: y), accuracy: 0.01)
                } else {
                    spots += 1
                    XCTAssertFalse(water.heights(x, -y).isEmpty, "no water at \(x), \(y)")
                    let under = builder.steadyGround(x: x, z: -y) - level
                    deepest = max(deepest, under)
                    shallowest = min(shallowest, under)
                }
            }
        }
        print("DECISION-2122 the pond: \(spots) spots of water \(shallowest) to \(deepest) m under the ground, \(turf) on islets and paving, \(banks.triangleCount) triangles")
        XCTAssertGreaterThan(spots, 15_000)
        XCTAssertGreaterThan(turf, 700)
        XCTAssertGreaterThan(shallowest, 0.5, "the water over a bank")
        XCTAssertLessThan(deepest, 4)
        XCTAssertLessThan(banks.triangleCount, 2_500)
    }

    /// Both ends of its deck on paving or turf just under it, nothing over
    /// the deck, its middle over the water; the inner end on the islet.
    private func checkBridge(_ item: Model, _ builder: Map3DScene.Builder, _ laid: Tops) throws {
        let id = item.landmark.id, foot = Self.foot(Self.shrine, builder), at = Self.place(item, builder)
        let islet = Map3DSuizenjiShrine.islets.prefix(2), shore = Map3DSuizenjiShrine.approach.dropFirst()
        let zero = Self.foot(item, builder) + item.base
        let banks = try XCTUnwrap(builder.state.terraces.walls[Self.shrine.landmark.id])
        let top = Tops(stride(from: 0, to: banks.indices.count - 2, by: 3).map { k in (0..<3).map { banks.vertices[Int(banks.indices[k + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } })
        for full in [true, false] {
            let deck = item.landmark.model(full: full).vertices.filter { $0.color == Map3DPalette.concrete || $0.color == Map3DPalette.paved }
            let ends = deck.filter { abs($0.z - item.base - 0.04) < 0.005 }
            let corners = Set(ends.map { SIMD2(at.x + $0.x, -at.z + $0.y) })
            XCTAssertEqual(corners.count, 4, id)
            // The inner two are those nearer the islet's middle.
            let middle = SIMD2<Float>(-22, -50), sorted = corners.sorted { (($0 - middle) * ($0 - middle)).sum() < (($1 - middle) * ($1 - middle)).sum() }
            for (index, p) in sorted.enumerated() {
                let holder = index < 2 ? islet.first { $0.holds(x: p.x, y: p.y) } : shore.first { $0.holds(x: p.x, y: p.y) }
                let floor = foot + (try XCTUnwrap(holder, "\(id): nothing under its end at \(p)")).floor(x: p.x, y: p.y)
                XCTAssertEqual(zero + 0.04 - floor, 0.04, accuracy: 0.05, "\(id): a step at \(p)")
                XCTAssertTrue(laid.heights(p.x, -p.y).isEmpty, "\(id): the ground over its end")
            }
            // Nothing over the deck between its ends; water under the arch.
            let (a, b) = ((sorted[0] + sorted[1]) / 2, (sorted[2] + sorted[3]) / 2), shell = Tops(Self.triangles(of: item, full: full, builder))
            // From rail to rail: neither the ground nor a bank's wall on it.
            let way = (b - a) / ((b - a) * (b - a)).sum().squareRoot()
            for step in 1..<20 {
                for side: Float in [-1, 0, 1] {
                    let p = a + (b - a) * (Float(step) / 20) + SIMD2(-way.y, way.x) * side
                    let road = try XCTUnwrap(shell.heights(p.x, -p.y).max(), id)
                    XCTAssertTrue(laid.heights(p.x, -p.y).isEmpty, "\(id): the ground over it at \(p)")
                    XCTAssertLessThan(try XCTUnwrap(top.heights(p.x, -p.y).max(), id), road - 0.02, "\(id): its deck under the paving at \(p)")
                }
            }
            let p = (a + b) / 2, sheet = foot + Map3DSuizenjiShrine.water
            XCTAssertEqual(try XCTUnwrap(top.heights(p.x, -p.y).max(), id), sheet, accuracy: 0.01, "\(id): no water under its arch")
            XCTAssertGreaterThan(try XCTUnwrap(shell.heights(p.x, -p.y).min(), id), sheet + 0.1, "\(id): its arch in the water")
        }
    }

    /// None of the ground, or of the woods laid on it, over what a building
    /// has nearest the ground: its paving and its stone base.
    private func checkFloor(_ item: Model, _ builder: Map3DScene.Builder, _ laid: Tops) {
        let at = Self.place(item, builder), zero = Self.foot(item, builder) + item.base, half = item.landmark.size
        for full in [true, false] {
            // Its floors, not the walls and battered banks under them.
            let shell = Tops(Self.triangles(of: item, full: full, builder).filter { t in
                let n = (t[1] - t[0]).cross(t[2] - t[0])
                return n.y > 0.5 * n.length
            })
            var least = Float.infinity, spots = 0
            for x in stride(from: at.x - half.x / 2, through: at.x + half.x / 2, by: 0.31) {
                for z in stride(from: at.z - half.y / 2, through: at.z + half.y / 2, by: 0.31) {
                    guard let floor = shell.heights(x, z).max(), floor < zero + 0.8, let top = laid.heights(x, z).max() else { continue }
                    spots += 1
                    least = min(least, floor - top)
                }
            }
            print("DECISION-2122 \(item.landmark.id) \(full ? "near" : "far"): its paving \(least) m over the ground at least, \(spots) spots")
            XCTAssertGreaterThan(least, 0.02, "\(item.landmark.id): the ground over its paving")
        }
    }

    /// The lowest corners of each part under the ground, or under the paving
    /// or the water laid there.
    private func checkFeet(_ item: Model, _ builder: Map3DScene.Builder) {
        let foot = Self.foot(item, builder), at = Self.place(item, builder), datum = Self.foot(Self.shrine, builder)
        for full in [true, false] {
            let feet = Self.feet(item.landmark.model(full: full), below: item.base + 0.6)
            var least = Float.infinity
            for part in feet {
                let under = part.map { corner -> Float in
                    let x = at.x + corner.x, y = -at.z + corner.y
                    let floors = Self.shrine.landmark.terraces.filter { $0.holds(x: x, y: y) }.map { datum + $0.floor(x: x, y: y) }
                    // Of those over one another, the upper is what is seen.
                    return min(builder.steadyGround(x: x, z: -y), floors.max() ?? .infinity) - (foot + corner.z)
                }.min() ?? 0
                least = min(least, under)
                XCTAssertGreaterThan(under, 0, "\(item.landmark.id): a part in the air at \(part[0]), \(full ? "near" : "far")")
            }
            print("DECISION-2122 \(item.landmark.id) \(full ? "near" : "far"): \(feet.count) feet, \(least) m in the ground at least")
            XCTAssertFalse(feet.isEmpty)
        }
    }

    /// The base map's lake there is cut away with the ground, the whole of
    /// it, and is no lake to swim on; the others stay.
    func testItsPondStandsInTheLakesPlace() throws {
        let ground = try Self.kyushu(), tiles = try Self.tiles(ground)
        var builder = try Self.scene(ground, start: 0)
        let map = Map3DBaseMap(tiles: tiles, frame: try XCTUnwrap(RealWorldFrame(world: builder.world)), region: builder.region,
                               originX: builder.originX, originY: builder.originY)
        let sunk = map.sinkingLakes(in: builder.state.terraces.ponds)
        XCTAssertEqual(sunk.areas.count, map.areas.count)
        let changed = map.areas.indices.filter { map.areas[$0].isLake != sunk.areas[$0].isLake }
        XCTAssertEqual(changed.count, 1)
        let lake = sunk.areas[try XCTUnwrap(changed.first)]
        XCTAssertEqual(lake.rings.count, 4, "the shore and three islets'")
        let laid = Map3DSuizenjiShrine.pond + Map3DSuizenjiShrine.islets
        for p in lake.rings.joined() {
            XCTAssertTrue(laid.contains { $0.ring.contains { hypot($0.x - Float(p.x), $0.y + Float(p.z)) < 0.1 } }, "the lake's shore at \(p.x), \(-p.z)")
        }
        // Laid, only a thread of it is left at the banks.
        builder.target = .near
        var taken = Set<Map3DScene.ChunkKey>()
        builder.addArea(lake, taking: &taken)
        let left = builder.nearMeshes.values.reduce(Float(0)) { sum, mesh in
            sum + stride(from: 0, to: mesh.indices.count - 2, by: 3).reduce(Float(0)) { total, at in
                let t = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }
                return total + abs((t[1].x - t[0].x) * (t[2].z - t[0].z) - (t[1].z - t[0].z) * (t[2].x - t[0].x)) / 2
            }
        }
        print("DECISION-2122 \(left) m² of the map's own lake left")
        XCTAssertLessThan(left, 12)
        XCTAssertTrue(builder.isOverWater(Map3DPoint(-20, 0, 100)), "nothing keeps off the pond")
    }

    /// Two chunks built apart, each holding a part of the garden, cut the
    /// same ground and lay it at the same height.
    func testChunksBuiltApartCutTheSameGround() throws {
        let ground = try Self.kyushu(), whole = try Self.scene(ground, start: 0)
        for (east, south) in [(-300.0, -150.0), (300, 420), (300, -150)] {
            let part = try Self.scene(ground, start: 0, off: (east, south), half: 290)
            let (a, b) = (whole.state.terraces.cuts.pieces, part.state.terraces.cuts.pieces)
            XCTAssertEqual(a.count, b.count)
            XCTAssertFalse(a.isEmpty)
            for (one, other) in zip(a, b) {
                XCTAssertEqual(one.ring.map(\.x), other.ring.map(\.x))
                XCTAssertEqual(one.ring.map(\.z), other.ring.map(\.z))
            }
        }
    }

    /// The five real outlines (ways 277383478, 410730379, 277383480,
    /// 1558522737 and 410882145) are not drawn again and no neighbour is
    /// taken with them; the streets run clear of all six.
    func testOnTheMap() throws {
        let ground = try Self.kyushu(), tiles = try Self.tiles(ground)
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set(Self.all.flatMap { item -> [SIMD2<Float>] in
            let at = Self.place(item, builder)
            return [true, false].flatMap { item.landmark.model(full: $0).vertices }.map { SIMD2(at.x + $0.x, -at.z + $0.y) }
        })
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var clear = Float.infinity
        for road in map.roads {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                clear = min(clear, (points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? .infinity) - Float(road.kind.width(ramp: road.isRamp) / 2))
            }
        }
        print("DECISION-2122 the nearest street's edge \(clear) m away")
        // The lane east of the mound (way 138870688).
        XCTAssertGreaterThan(clear, 0.4, "a street through one of them")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).isSuperset(of: Self.all.map(\.landmark.id)))
        builder.target = .near
        func triangles(_ b: Map3DScene.Builder) -> Int { b.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x - 30) < 180, abs(middle.z - 110) < 260 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        print("DECISION-2122 not drawn \(gone.map { "\($0.x) \($0.y)" }); \(stays) drawn, the nearest \(neighbour) m away")
        XCTAssertGreaterThan(stays, 100)
        XCTAssertGreaterThan(neighbour, 1)
        // Where each of the five stands, metres from the shrine's middle.
        let own: [SIMD2<Float>] = [[4.1, 11.7], [-7.6, -19.9], [-45.3, -106.0], [18.1, -220.9], [22.8, -229.1]]
        XCTAssertEqual(gone.count, own.count)
        for place in own { XCTAssertTrue(gone.contains { (($0 - place) * ($0 - place)).sum() < 36 }, "one of its own drawn as well, or a neighbour gone: \(place)") }
    }

    /// The real lines for sale that pass it (Kumamoto's trams, the Hohi
    /// line) run clear of the boxes and the pond a landmark keeps track out
    /// of, so buying one does not take the shrine or its pond away.
    @MainActor
    func testTheRealLinesRunClearOfIt() throws {
        let frame = try Self.frame(), metre = Double(WorldCoordinate.unitsPerMetre)
        let middle = frame.worldPosition(latitude: Self.shrine.landmark.latitude, longitude: Self.shrine.landmark.longitude)
        let pond = Map3DSuizenjiShrine.pond.flatMap(\.ring)
        // The garden: the models and the pond, a box 8 m round them.
        let low = SIMD2(Double(pond.map(\.x).min()!) - 8, Double(pond.map(\.y).min()!) - 8), high = SIMD2(140.0, 45)
        var nearest: [String: Double] = [:]
        for line in try FukuokaRailwaysTests.railways().lines {
            let points = line.points.map { point in
                let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                return SIMD2((at.x - middle.x) / metre, -(at.y - middle.y) / metre)
            }
            for (a, b) in zip(points, points.dropFirst()) where min((a * a).sum(), (b * b).sum()) < 4_000 * 4_000 {
                for step in 0...100 {
                    let p = a + (b - a) * (Double(step) / 100)
                    let clear = hypot(max(0, low.x - p.x, p.x - high.x), max(0, low.y - p.y, p.y - high.y))
                    nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, clear)
                }
            }
        }
        print("DECISION-2122 the real lines clear of the garden: \(nearest)")
        XCTAssertGreaterThan(try XCTUnwrap(nearest.values.min()), 10)
    }

    // MARK: -

    private static func kyushu() throws -> OverseasGround { try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get() }

    private static func frame() throws -> RealWorldFrame { try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try kyushu()))) }

    private static func tiles(_ ground: OverseasGround) throws -> BaseMapTiles {
        try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
    }

    /// From a place to a landmark's, in the game's own metres.
    private static func metres(from: (latitude: Double, longitude: Double), to landmark: Map3DLandmarkRegistration, _ frame: RealWorldFrame) -> SIMD2<Float> {
        let a = frame.worldPosition(latitude: from.latitude, longitude: from.longitude)
        let b = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), metre = Double(WorldCoordinate.unitsPerMetre)
        return SIMD2(Float((b.x - a.x) / metre), Float(-(b.y - a.y) / metre))
    }

    /// Where a landmark is set in the scene, and its foot there.
    private static func place(_ item: Model, _ builder: Map3DScene.Builder) -> Map3DPoint {
        guard let frame = RealWorldFrame(world: builder.world) else { return .zero }
        let at = frame.worldPosition(latitude: item.landmark.latitude, longitude: item.landmark.longitude)
        return builder.point(x: at.x, y: at.y, height: 0)
    }
    private static func foot(_ item: Model, _ builder: Map3DScene.Builder) -> Float {
        let at = place(item, builder)
        return builder.steadyGround(x: at.x, z: at.z) - item.landmark.sink
    }

    /// Its triangles where they stand in the scene.
    private static func triangles(of item: Model, full: Bool, _ builder: Map3DScene.Builder) -> [[Map3DPoint]] {
        let model = item.landmark.model(full: full), at = place(item, builder), foot = foot(item, builder)
        return stride(from: 0, to: model.indices.count - 2, by: 3).map { k in
            (0..<3).map { model.vertices[Int(model.indices[k + $0])] }.map { Map3DPoint(at.x + $0.x, foot + $0.z, at.z - $0.y) }
        }
    }

    /// The scene round the garden, its middle at the shrine's, its ground as
    /// the map draws it and its terraces planned.
    private static func scene(_ ground: OverseasGround, start: Int, off: (east: Double, south: Double) = (0, 0), half: Double = 500) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), u = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: shrine.landmark.latitude, longitude: shrine.landmark.longitude)
        let x = at.x + off.east * u, y = at.y + off.south * u
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                         region: WorldRegion(minX: x - half * u, minY: y - half * u, maxX: x + half * u, maxY: y + half * u),
                                         world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        let snapshot = world.railwaySnapshot()
        builder.keepLevelledSitesDry(frame: frame, under: snapshot)
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.planLandmarkTerraces(snapshot, frame: frame)
        return builder
    }

    /// The ground as the map lays it round the garden, its terraces cut, and
    /// the base map's land and lakes on it.
    private static func laid(_ planned: Map3DScene.Builder, _ ground: OverseasGround) throws -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        let map = Map3DBaseMap(tiles: try tiles(ground), frame: try XCTUnwrap(RealWorldFrame(world: builder.world)), region: builder.region,
                               originX: builder.originX, originY: builder.originY).sinkingLakes(in: builder.state.terraces.ponds)
        var taken = Set<Map3DScene.ChunkKey>()
        for area in map.areas { builder.addArea(area, taking: &taken) }
        return Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 160 && $0.z > -90 && $0.z < 330 } })
    }

    /// The lowest corners of each separate building or paved piece: the parts
    /// of the model joined by where their boxes meet, those of a part that
    /// stands on another left out.
    private static func feet(_ model: LandmarkMesh, below floor: Float) -> [[SIMD3<Float>]] {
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
        for (index, v) in model.vertices.enumerated() { parts[root(index), default: []].append(SIMD3(v.x, v.y, v.z)) }
        struct Box { var low: SIMD3<Float>, high: SIMD3<Float>, feet: [SIMD3<Float>] }
        let boxes = parts.values.map { corners in
            let low = corners.reduce(corners[0]) { pointwiseMin($0, $1) }, high = corners.reduce(corners[0]) { pointwiseMax($0, $1) }
            return Box(low: low, high: high, feet: corners.filter { $0.z < low.z + 0.05 })
        }
        // A part that stands on no lower one.
        return boxes.enumerated().filter { index, box in
            box.low.z < floor && !boxes.enumerated().contains { other, b in
                other != index && b.low.z < box.low.z - 0.001 && b.high.z >= box.low.z - 0.05
                    && b.low.x < box.high.x && b.high.x > box.low.x && b.low.y < box.high.y && b.high.y > box.low.y
            }
        }.map(\.element.feet)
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

    private static func inside(_ x: Float, _ y: Float, _ ring: [Map3DPoint]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (-a.z > y) != (-b.z > y) {
            if x < (b.x - a.x) * (y + a.z) / (a.z - b.z) + a.x { odd.toggle() }
        }
        return odd
    }
}
