import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2160: Nakatsu Castle in Oita, the studio's model of the whole
/// park: as it was passed, over the very ground it was surveyed on; its
/// moats and pond open to the sky at their surveyed height, with nothing of
/// the map's ground over any part of it and the public road to its gate on
/// its own ground between two moats; its 38 real outlines gone, the
/// neighbours, the streets and the railways clear of it.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DNakatsuCastleTests: XCTestCase {
    private static let landmark = Map3DNakatsuCastle.registration
    /// The studio's origin, from which it measured everything, and its 0
    /// (the moats' water, 1.80 m over the sea) over the model's foot.
    private static let origin = (latitude: 33.6064, longitude: 131.18585)
    private static let base: Float = 2.5, surveyedWater: Float = 1.8

    /// The OpenStreetMap outlines it stands in the place of (ways), each at
    /// the middle of its corners, metres east and north of the landmark's.
    private static let own: [(way: Int, x: Float, y: Float)] = [
        (212723752, 68.9, 15.7), (212723755, 25.0, 16.6), (212723761, 83.7, 57.2),
        (212723765, 38.1, 33.1), (212723769, -20.1, 29.8), (212723770, 66.1, 5.1),
        (212723774, 74.6, 25.2), (629142720, -71.4, -0.7), (629142721, -63.1, 14.8),
        (629142722, -37.3, 15.1), (629142723, 33.3, 64.7), (629142781, -97.2, -6.8),
        (629142782, -106.6, 0.4), (629142783, -106.5, -6.1), (629142784, -57.4, -16.4),
        (629142785, -84.9, 6.0), (629142786, 24.7, -62.3), (629142788, -40.6, 26.5),
        (629142789, -28.3, 20.4), (629142790, -21.0, 17.7), (629142791, -6.8, 16.1),
        (629142792, -6.1, 34.2), (629142793, -0.7, 42.2), (629142794, -15.0, 46.0),
        (629142795, -5.1, 51.5), (629142796, 9.4, 59.4), (629142797, 66.0, -6.8),
        (629142798, 64.0, 44.9), (629142799, 53.2, 68.1), (629142800, 39.5, 74.4),
        (629142801, 46.3, 51.0), (629142802, 31.6, 46.6), (629142803, 34.6, 3.3),
        (635630648, 61.4, -8.1), (635630660, 71.5, 60.3), (635630661, 68.4, 53.7),
        (635630687, 35.2, 53.7), (635630714, -67.9, 16.6),
    ]

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it: its box, and the two dolphins on the keep.
    /// It is registered at the middle of its footprint, 45 m from the
    /// studio's origin, and stands where it would at that origin.
    func testItStandsAsSurveyed() throws {
        let shift = try Self.shift()
        XCTAssertEqual(shift.x, -33.295, accuracy: 0.02)
        XCTAssertEqual(shift.y, -30.60, accuracy: 0.02)
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, "fukuoka")
        for (full, triangles) in [(true, 7_438), (false, 2_988)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            let points = model.vertices.map { SIMD3($0.x + shift.x, $0.y + shift.y, $0.z - Self.base) }
            let low = points.reduce(points[0]) { pointwiseMin($0, $1) }, high = points.reduce(points[0]) { pointwiseMax($0, $1) }
            for (axis, reach) in [(Float(-152.04), Float(85.45)), (-123.40, 62.20), (-2.50, 30.45)].enumerated() {
                XCTAssertEqual(low[axis], reach.0, accuracy: 0.02, "\(axis) \(full)")
                XCTAssertEqual(high[axis], reach.1, accuracy: 0.02, "\(axis) \(full)")
            }
            // The keep's own outline (way 212723761) under its dolphins.
            let fish = points.filter { $0.z > 30 }
            XCTAssertGreaterThanOrEqual(fish.count, 2)
            let middle = fish.reduce(SIMD3<Float>.zero, +) / Float(fish.count)
            XCTAssertLessThan(hypot(middle.x - 51.3, middle.y - 26.2), 1.5, "the keep off its own ground: \(middle), \(full)")
        }
    }

    /// Its windows are glass, all upright, lit after dark; nothing else is.
    func testOnlyItsWindowsAreGlass() {
        for (full, count) in [(true, 80), (false, 12)] {
            let panes = Self.landmark.model(full: full).vertices.filter { $0.isWindow }
            XCTAssertEqual(panes.count, 3 * count)
            XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 })
            XCTAssertEqual(Set(panes.map(\.color)), [Map3DPalette.paneSky], "\(full)")
        }
    }

    /// From each of Kyushu's beginnings: the moats' water at its surveyed
    /// height and the pond's 2.02 m over it, each one level sheet just over
    /// the model's own, 1 m or more under the streets; and, seen from above,
    /// nothing the map lays (ground, woods, lawns, lakes) over any floor,
    /// lawn, stair or water of the model, near or far.
    func testItsWaterIsOpenWhereverTheGameBegan() throws {
        let ground = try Self.kyushu()
        let models = [true, false].map { full in (full: full, tops: Tops(Self.floors(Self.landmark.model(full: full)))) }
        var seen = Set<[Float]>()
        for start in ground.layout.starts.indices {
            let builder = try Self.scene(ground, start: start)
            let round = stride(from: Float(-150), through: 150, by: 10).flatMap { x in stride(from: Float(-130), through: 130, by: 10).map { builder.steadyGround(x: x, z: $0) } }
            guard seen.insert(round).inserted else { continue }
            let foot = Self.foot(builder)
            XCTAssertEqual(foot + Self.base, Self.surveyedWater, accuracy: 0.02, "its moats' water")
            let laid = try Self.laid(builder, ground)
            for model in models {
                var spots = 0, open = 0, least = Float.infinity, at = SIMD2<Float>.zero
                for x in stride(from: Float(-118.6), through: 118.6, by: 0.47) {
                    for y in stride(from: Float(-92.7), through: 92.7, by: 0.47) {
                        guard let top = model.tops.heights(x, -y).max() else { continue }
                        spots += 1
                        guard let over = laid.heights(x, -y).max() else { open += 1; continue }
                        if foot + top - over < least { least = foot + top - over; at = SIMD2(x, y) }
                    }
                }
                print("DECISION-2160 \(model.full ? "near" : "far"): \(spots) spots, \(open) over the cut, else at least \(least) m over the ground, at \(at)")
                XCTAssertGreaterThan(spots, 90_000)
                XCTAssertGreaterThan(open, 18_000)
                XCTAssertGreaterThan(least, 0.02, "the ground over it at \(at), \(model.full)")
            }
            try checkWater(builder, laid, models.map(\.tops))
            checkRoad(builder, laid)
        }
        XCTAssertEqual(seen.count, 1, "one ground whichever the beginning")
    }

    /// The sheets of water, and what stands beside them.
    private func checkWater(_ builder: Map3DScene.Builder, _ laid: Tops, _ models: [Tops]) throws {
        let foot = Self.foot(builder)
        let banks = try XCTUnwrap(builder.state.terraces.walls[Self.landmark.id])
        let own = stride(from: 0, to: banks.indices.count - 2, by: 3).map { at in (0..<3).map { banks.vertices[Int(banks.indices[at + $0])] } }
        func tops(_ t: [[Map3DVertex]]) -> Tops { Tops(t.map { $0.map { Map3DPoint($0.x, $0.y, $0.z) } }) }
        let sheet = own.filter { $0[0].layer == Map3DVertex.water }
        XCTAssertTrue(sheet.allSatisfy { $0.allSatisfy { v in v.ny > 0.99 && [Map3DNakatsuCastle.water, Map3DNakatsuCastle.pondWater].contains { abs(foot + $0 - v.y) < 0.01 } } })
        let water = tops(sheet), banked = tops(own.filter { $0[0].layer != Map3DVertex.water && $0.allSatisfy { $0.ny > 0.9 } })
        for (name, pieces, level, least) in [("the moats", Map3DNakatsuCastle.moats, Map3DNakatsuCastle.water, 15_000), ("the pond", Map3DNakatsuCastle.pond, Map3DNakatsuCastle.pondWater, 1_000)] {
            var spots = 0, low = Float.infinity, high = -Float.infinity, shown = 0
            for x in stride(from: Float(-111.03), through: 121, by: 0.5) {
                for y in stride(from: Float(-94.03), through: 95, by: 0.5) where pieces.contains(where: { $0.holds(x: x, y: y) }) {
                    spots += 1
                    XCTAssertFalse(water.heights(x, -y).isEmpty, "\(name): no water at \(x), \(y)")
                    XCTAssertTrue(laid.heights(x, -y).isEmpty, "\(name): ground over the water at \(x), \(y)")
                    let bank = builder.steadyGround(x: x, z: -y) - foot - level
                    (low, high) = (min(low, bank), max(high, bank))
                    // Not under the model's own banks, walls and islets.
                    if models.allSatisfy({ ($0.heights(x, -y).max() ?? 0) < level }) { shown += 1 }
                }
            }
            print("DECISION-2160 \(name): \(spots) spots, \(shown) of them seen, the water \(low) to \(high) m under the ground")
            XCTAssertGreaterThan(spots, least)
            XCTAssertGreaterThan(shown * 2, spots, "\(name) covered")
            XCTAssertGreaterThan(low, 0, "\(name) over their banks")
            XCTAssertLessThan(high, 3, "a gorge, not a moat")
        }
        XCTAssertLessThan(banks.triangleCount, 1_500)
        // The model's own water 5 cm under each sheet, near and far.
        for full in [true, false] {
            let model = Self.landmark.model(full: full)
            let levels = Set(model.vertices.filter { $0.color == Map3DPalette.water && $0.nz > 0.99 }.map { Int(($0.z * 100).rounded()) })
            XCTAssertEqual(levels, [250, 452], "\(full)")
        }
        XCTAssertEqual(Map3DNakatsuCastle.water, 2.55, accuracy: 0.001)
        XCTAssertEqual(Map3DNakatsuCastle.pondWater, 4.57, accuracy: 0.001)
        // The strips along the outer banks lie on the ground beside them.
        for strip in Map3DNakatsuCastle.turf + Map3DNakatsuCastle.coping {
            for p in strip.ring {
                let over = foot + p.z - builder.steadyGround(x: p.x, z: -p.y)
                XCTAssertGreaterThan(over, 0, "a bank under the ground at \(p.x), \(p.y)")
                XCTAssertLessThan(over, 0.2, "a bank in the air at \(p.x), \(p.y)")
            }
            let middle = strip.ring.reduce(SIMD2<Float>.zero) { $0 + SIMD2($1.x, $1.y) / Float(strip.ring.count) }
            XCTAssertEqual(try XCTUnwrap(banked.heights(middle.x, -middle.y).max()), foot + strip.floor(x: middle.x, y: middle.y), accuracy: 0.02)
        }
    }

    /// Down the public road to the gate (way 114785883), whose bridge the
    /// studio left out: its ground is whole from the town to the park, a
    /// hand's breadth or two under the park's paving, with a moat on either
    /// side.
    private func checkRoad(_ builder: Map3DScene.Builder, _ laid: Tops) {
        let foot = Self.foot(builder)
        for metre in stride(from: Float(0), through: 40, by: 0.5) {
            // From 40 m out to the end of the road at the park's paving.
            let x = 6.3 - (40 - metre) * 0.342, y = -57.4 - (40 - metre) * 0.94
            for side: Float in [-2, 0, 2] {
                let p = SIMD2(x + 0.94 * side, y - 0.342 * side)
                XCTAssertFalse(laid.heights(p.x, -p.y).isEmpty, "the road cut at \(p)")
                XCTAssertEqual(builder.steadyGround(x: p.x, z: -p.y) - foot - Self.base, 2.38, accuracy: 0.08)
            }
        }
        XCTAssertTrue(Map3DNakatsuCastle.moats[5].holds(x: -12, y: -69), "no moat west of the road")
        XCTAssertTrue(Map3DNakatsuCastle.moats[6].holds(x: 12, y: -75), "no moat east of the road")
    }

    /// The base map's two lakes there are cut away with the ground, all of
    /// them, and are no lakes to swim on; the others stay.
    func testItsMoatsStandInTheLakesPlace() throws {
        let ground = try Self.kyushu(), map: Map3DBaseMap
        var builder = try Self.scene(ground, start: 0)
        map = try Self.map(ground, builder)
        let sunk = map.sinkingLakes(in: builder.state.terraces.ponds)
        XCTAssertEqual(sunk.areas.count, map.areas.count)
        let changed = map.areas.indices.filter { map.areas[$0].isLake != sunk.areas[$0].isLake }
        XCTAssertEqual(changed.count, 2)
        XCTAssertGreaterThan(sunk.areas.filter(\.isLake).count, 0, "the other lakes")
        builder.target = .near
        var taken = Set<Map3DScene.ChunkKey>()
        for index in changed { builder.addArea(sunk.areas[index], taking: &taken) }
        let left = builder.nearMeshes.values.reduce(Float(0)) { sum, mesh in
            sum + stride(from: 0, to: mesh.indices.count - 2, by: 3).reduce(Float(0)) { total, at in
                let t = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }
                return total + abs((t[1].x - t[0].x) * (t[2].z - t[0].z) - (t[1].z - t[0].z) * (t[2].x - t[0].x)) / 2
            }
        }
        print("DECISION-2160 \(left) m² of the map's own lakes left")
        XCTAssertLessThan(left, 12)
        XCTAssertTrue(builder.isOverWater(Map3DPoint(105, 0, -50)), "nothing keeps off the moat")
    }

    /// Two regions built apart, each holding a part of the park, cut the
    /// same ground.
    func testChunksBuiltApartCutTheSameGround() throws {
        let ground = try Self.kyushu(), whole = try Self.scene(ground, start: 0)
        for (east, south) in [(-300.0, -200.0), (300, 250), (300, -200)] {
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

    /// None of the 38 outlines it stands in the place of can be drawn again
    /// (the map keeps 22 of them, all left out), and no neighbour goes with
    /// them; the streets run clear of its walls and its water.
    func testOnTheMap() throws {
        let ground = try Self.kyushu()
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        var builder = try Self.scene(ground, start: 0)
        let frame = try XCTUnwrap(RealWorldFrame(world: builder.world))
        let points = Set([true, false].flatMap { Self.landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })
        let water = Map3DNakatsuCastle.moats + Map3DNakatsuCastle.pond

        var streets = 0, wet = 0
        for road in try Self.map(ground, builder).roads {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                guard Map3DScene.Builder.distance(.zero, from, to) < 200 else { continue }
                streets += 1
                let way = (to - from) * (1 / max((to - from).length, 0.01)), half = Float(road.kind.width(ramp: road.isRamp) / 2)
                for step in 0...max(1, Int((to - from).length * 2)) {
                    let middle = from + (to - from) * (Float(step) / Float(max(1, Int((to - from).length * 2))))
                    for side in [-half, 0, half] where water.contains(where: { $0.holds(x: middle.x - way.z * side, y: -(middle.z + way.x * side)) }) { wet += 1 }
                }
            }
        }
        XCTAssertGreaterThan(streets, 20, "Nakatsu's own base map")
        XCTAssertEqual(wet, 0, "a street in its water")

        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(Self.landmark.id))
        XCTAssertEqual(Set(Self.own.map(\.way)).count, 38)
        for outline in Self.own { XCTAssertTrue(builder.underLandmark(Map3DPoint(outline.x, 0, -outline.y)), "way \(outline.way) would be drawn") }
        builder.target = .near
        func triangles(_ b: Map3DScene.Builder) -> Int { b.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        let placed = triangles(builder)
        var gone: [SIMD2<Float>] = [], stays = 0, neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard hypot(middle.x, middle.z) < 220 else { continue }
            var alone = builder
            alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            guard triangles(alone) > placed else {
                gone.append(SIMD2(middle.x, -middle.z))
                continue
            }
            stays += 1
            XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "in the building at \(middle.x), \(-middle.z)")
            XCTAssertFalse(water.contains { piece in ring.contains { piece.holds(x: $0.x, y: -$0.z) } }, "the building at \(middle.x), \(-middle.z) in its water")
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                neighbour = min(neighbour, points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), a, b) }.min() ?? .infinity)
            }
        }
        print("DECISION-2160 \(gone.count) outlines not drawn; \(stays) drawn within 220 m, the nearest \(neighbour) m away")
        XCTAssertEqual(gone.count, 22, "its own outlines alone")
        for middle in gone { XCTAssertTrue(Self.own.contains { hypot($0.x - middle.x, $0.y - middle.y) < 4 }, "a neighbour gone at \(middle)") }
        XCTAssertGreaterThan(stays, 90)
        XCTAssertGreaterThan(neighbour, 0.8)
    }

    /// The base map has a park there, and the model keeps every tree, lamp
    /// and bench of the map's off its own lawns and pond; those round it
    /// stay. (Decision 2428: no scene of the park kit's is laid in a real
    /// park any more, on its lawns or off them.)
    func testNothingOfTheMapsOnItsLawns() throws {
        let ground = try Self.kyushu()
        var builder = try Self.scene(ground, start: 0)
        builder.addHongKongLandmarks(frame: try XCTUnwrap(RealWorldFrame(world: builder.world)))
        let map = try Self.map(ground, builder)
        let plan = try XCTUnwrap(builder.state.landmarks.propFreePlans.first)
        XCTAssertEqual(builder.state.landmarks.propFreePlans.count, 1)
        let parks = map.areas.filter { $0.cover == .park }.map { $0.rings.map { $0.map { Map3DPoint(Float($0.x), 0, Float($0.z)) } } }
        XCTAssertTrue(stride(from: Float(-120), through: 120, by: 5).contains { x in
            stride(from: Float(-100), through: 100, by: 5).contains { z in
                plan.holds(Map3DPoint(x, 0, z)) && parks.contains { Map3DScene.Builder.inside(Map3DPoint(x, 0, z), $0) }
            }
        }, "the base map's park under it")
        // A tree every 10 m, over it and round it.
        for x in stride(from: Float(-200), through: 200, by: 10) {
            for z in stride(from: Float(-200), through: 200, by: 10) {
                let foot = Map3DPoint(x, 0, z)
                builder.props[builder.key(of: foot), default: []].append(.prop(0, at: foot, forward: Map3DPoint(1, 0, 0), scale: 1, tint: 0xFFFFFF))
            }
        }
        func trees(_ builder: Map3DScene.Builder) -> [Bool] {
            builder.props.values.joined().map { plan.holds(Map3DPoint($0.transform[12], 0, $0.transform[14])) }
        }
        let before = trees(builder)
        XCTAssertGreaterThan(before.filter { $0 }.count, 20, "nothing to keep off")
        builder.removePropsOnLandmarks()
        let after = trees(builder)
        XCTAssertFalse(after.contains(true))
        XCTAssertEqual(after.count, before.filter { !$0 }.count, "round it")
    }

    /// The real lines for sale (the Nippo Line passes to the south-east) run
    /// clear of the box a landmark keeps track out of, so buying one does not
    /// take the castle away.
    @MainActor
    func testTheRealLinesRunClearOfIt() throws {
        let frame = try Self.frame(), metre = Double(WorldCoordinate.unitsPerMetre)
        let middle = frame.worldPosition(latitude: Self.landmark.latitude, longitude: Self.landmark.longitude)
        var nearest: [String: Double] = [:]
        for line in try FukuokaRailwaysTests.railways().lines {
            let points = line.points.map { point in
                let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                return Map3DPoint(Float((at.x - middle.x) / metre), 0, Float((at.y - middle.y) / metre))
            }
            for (a, b) in zip(points, points.dropFirst()) {
                let clear = Double(Map3DScene.Builder.distance(.zero, a, b))
                if clear < 6_000 { nearest[line.lineKey] = min(nearest[line.lineKey] ?? .infinity, clear) }
            }
        }
        print("DECISION-2160 the real lines pass at \(nearest)")
        XCTAssertGreaterThan(try XCTUnwrap(nearest.values.min(), "no Nippo Line"), 400)
    }

    // MARK: -

    private static func kyushu() throws -> OverseasGround { try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["fukuoka"]).get() }

    private static func frame() throws -> RealWorldFrame { try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try kyushu()))) }

    private static func map(_ ground: OverseasGround, _ builder: Map3DScene.Builder) throws -> Map3DBaseMap {
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        return Map3DBaseMap(tiles: tiles, frame: try XCTUnwrap(RealWorldFrame(world: builder.world)), region: builder.region, originX: builder.originX, originY: builder.originY)
    }

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> SIMD2<Float> {
        let frame = try frame(), metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return SIMD2(Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }

    /// The model's foot over the sea.
    private static func foot(_ builder: Map3DScene.Builder) -> Float { builder.steadyGround(x: 0, z: 0) - landmark.sink }

    /// Its triangles that lie level or no steeper than a lawn's bank, metres
    /// east, over the foot and south; not the battered stone, whose foot
    /// stands in the ground.
    private static func floors(_ model: LandmarkMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: model.indices.count - 2, by: 3).compactMap { at in
            let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }
            return t[0].nz > 0.7 ? t.map { Map3DPoint($0.x, $0.z, -$0.y) } : nil
        }
    }

    /// The scene round it, its middle at the scene's, its ground as the map
    /// draws it and its terraces planned.
    private static func scene(_ ground: OverseasGround, start: Int, off: (east: Double, south: Double) = (0, 0), half: Double = 400) throws -> Map3DScene.Builder {
        var world = GameWorld.newOverseasGame(ground, start: start)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), u = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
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

    /// The ground as the map lays it round the landmark, its terraces cut,
    /// and the base map's land and lakes on it.
    private static func laid(_ planned: Map3DScene.Builder, _ ground: OverseasGround) throws -> Tops {
        var builder = planned
        builder.target = .near
        builder.addGround(water: false)
        var taken = Set<Map3DScene.ChunkKey>()
        for area in try map(ground, builder).sinkingLakes(in: builder.state.terraces.ponds).areas { builder.addArea(area, taking: &taken) }
        return Tops(builder.nearMeshes.values.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }.map { Map3DPoint($0.x, $0.y, $0.z) } }
        }.filter { $0.contains { abs($0.x) < 200 && abs($0.z) < 200 } })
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
