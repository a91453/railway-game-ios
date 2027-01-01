import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// ARCHITECTURE decision 239: the real buildings round Kaohsiung and
/// Taichung Stations, read from the 3D city preview's tiles and raised in
/// the 3D map's own look.
final class Map3DRealBuildingsTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let city = root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/city")

    private static func area(_ id: String) throws -> CityTileArea {
        let folder = city.appendingPathComponent(id)
        return try CityTileArea(manifest: Data(contentsOf: folder.appendingPathComponent("manifest.json"))) {
            try? Data(contentsOf: folder.appendingPathComponent($0))
        }
    }

    /// Decision 2521: `works` on a thread each, waited for here. With the 16
    /// MiB of stack a debug build of a scene needs; a queue's threads have
    /// half a megabyte.
    private static func sideBySide(_ works: [@Sendable () -> Void]) {
        let all = DispatchGroup()
        for work in works {
            all.enter()
            let thread = Thread {
                work()
                all.leave()
            }
            thread.stackSize = 16 << 20
            #if os(macOS)
            thread.qualityOfService = .userInitiated
            #endif
            thread.start()
        }
        all.wait()
    }

    /// What a thread of ``sideBySide(_:)`` made, read once they have all ended.
    private final class Made<Value>: @unchecked Sendable {
        var value: Value?
    }

    // MARK: - Reading

    func testTheTilesReadAsTheCompilerWroteThem() throws {
        // The manifests' own counts of each tile's buildings.
        for (id, count) in [("kaohsiung", 1212), ("taichung", 1404)] {
            let area = try Self.area(id)
            XCTAssertEqual(area.id, id)
            XCTAssertEqual(area.buildings.count, count, id)
            XCTAssertEqual(area.minX, -750)
            XCTAssertEqual(area.maxZ, 750)
            XCTAssertTrue(area.buildings.allSatisfy { $0.height > 0 && $0.storeys > 0 && !$0.polygons.isEmpty }, id)
            // Every point inside the area's square (a tile keeps a
            // building whose middle is on it, so a few reach a little out).
            let points = area.buildings.flatMap { $0.polygons.flatMap { $0.flatMap { $0 } } }
            XCTAssertTrue(points.allSatisfy { abs($0.x) < 900 && abs($0.z) < 900 }, id)
            // The uses `taiwan.mjs` gives them, shophouses the most.
            let uses = Dictionary(grouping: area.buildings, by: \.usage).mapValues(\.count)
            XCTAssertTrue(Set(uses.keys).isSubset(of: [401, 404, 413, 414, 421, 422, 431, 441, 454]), "\(uses)")
            XCTAssertEqual(uses.max { $0.value < $1.value }?.key, 413, "\(uses)")
        }
        XCTAssertEqual(Map3DScene.Builder.RealKind(usage: 413), .shophouse)
        XCTAssertEqual(Map3DScene.Builder.RealKind(usage: 404), .office)
        XCTAssertEqual(Map3DScene.Builder.RealKind(usage: 454), .temple)
    }

    func testABrokenTileIsRefused() throws {
        let folder = Self.city.appendingPathComponent("kaohsiung")
        let bytes = try [UInt8](Data(contentsOf: folder.appendingPathComponent("t_0_0.bin")))
        XCTAssertFalse(try CityTileArea.buildings(in: bytes).isEmpty)
        // Cut short in its first building (the header is 36 bytes).
        XCTAssertThrowsError(try CityTileArea.buildings(in: Array(bytes.prefix(60))))
        XCTAssertThrowsError(try CityTileArea.buildings(in: [0, 0, 0, 0] + bytes.dropFirst(4)))
        // A tile that does not read is left out, not the area.
        let area = try CityTileArea(manifest: Data(contentsOf: folder.appendingPathComponent("manifest.json"))) {
            $0 == "t_0_0.bin" ? Data([1, 2, 3]) : try? Data(contentsOf: folder.appendingPathComponent($0))
        }
        XCTAssertEqual(area.buildings.count, 1212 - (try CityTileArea.buildings(in: bytes).count))
        XCTAssertThrowsError(try CityTileArea(manifest: Data("{}".utf8)) { _ in nil })
    }

    // MARK: - Drawing

    private func builder() -> Map3DScene.Builder {
        let world = GameWorld.newGame()
        return Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
    }

    func testARealBuildingsWallsFaceOutAndItsHoleIn() {
        // A 20 m square courtyard block round a 6 m hole, its rings given
        // both ways round.
        let outer = [Map3DPoint(-10, 0, -10), Map3DPoint(10, 0, -10), Map3DPoint(10, 0, 10), Map3DPoint(-10, 0, 10)]
        let hole = [Map3DPoint(-3, 0, -3), Map3DPoint(3, 0, -3), Map3DPoint(3, 0, 3), Map3DPoint(-3, 0, 3)]
        for rings in [[outer, hole], [Array(outer.reversed()), Array(hole.reversed())]] {
            var builder = builder()
            builder.addRealBuilding([rings], ground: 0, height: 9, storeys: 3, kind: .industry)
            let mesh = builder.meshes.values.reduce(into: Map3DMesh()) { $0.append($1) }
            var outward = 0, inward = 0
            for at in stride(from: 0, to: mesh.indices.count, by: 3) {
                let a = mesh.vertices[Int(mesh.indices[at])], b = mesh.vertices[Int(mesh.indices[at + 1])], c = mesh.vertices[Int(mesh.indices[at + 2])]
                let normal = Map3DPoint(a.nx, a.ny, a.nz)
                XCTAssertGreaterThan((b.position - a.position).cross(c.position - a.position).dot(normal), 0, "wound the wrong way")
                guard abs(normal.y) < 0.5 else { continue }
                let middle = (a.position + b.position + c.position) * (1 / 3)
                let away = Map3DPoint(middle.x, 0, middle.z).dot(normal)
                // The outer walls look away from the middle, the hole's
                // toward it.
                if max(abs(middle.x), abs(middle.z)) > 5 { XCTAssertGreaterThan(away, 0); outward += 1 } else { XCTAssertLessThan(away, 0); inward += 1 }
            }
            XCTAssertEqual(outward, 8)
            XCTAssertEqual(inward, 8)
            // The roof: the square less the hole, at the top.
            let roof = mesh.vertices.filter { $0.ny > 0.99 && $0.y == 9 }
            XCTAssertFalse(roof.isEmpty)
        }
    }

    /// A scene that takes only the area's north or south half still
    /// stands its buildings, as one taking its east or west half does.
    func testAnAreaHalfInTheSceneNorthOrSouthStillStands() throws {
        let area = try Self.area("kaohsiung")
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 22.6394, longitudeDegrees: 120.3024))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let m = Double(WorldCoordinate.unitsPerMetre), x = frame.middleX, y = frame.middleY
        let halves = [
            "north": WorldRegion(minX: x - 2_000 * m, minY: y - 2_000 * m, maxX: x + 2_000 * m, maxY: y + 300 * m),
            "south": WorldRegion(minX: x - 2_000 * m, minY: y - 300 * m, maxX: x + 2_000 * m, maxY: y + 2_000 * m),
            "west": WorldRegion(minX: x - 2_000 * m, minY: y - 2_000 * m, maxX: x + 300 * m, maxY: y + 2_000 * m),
            "east": WorldRegion(minX: x - 300 * m, minY: y - 2_000 * m, maxX: x + 2_000 * m, maxY: y + 2_000 * m),
        ]
        for (name, region) in halves.sorted(by: { $0.key < $1.key }) {
            var builder = Map3DScene.Builder(originX: x, originY: y, region: region, world: world)
            XCTAssertFalse(builder.addRealBuildings([area], frame: frame, clearOf: []).isEmpty, name)
        }
    }

    /// A real building looks the same wherever the scene's origin falls
    /// (the middle of what is built moves as track is laid): its colours
    /// and faces come from where it stands on the map.
    func testARealBuildingsLookDoesNotMoveWithTheScenesOrigin() {
        let world = GameWorld.newGame()
        let m = Double(WorldCoordinate.unitsPerMetre)
        func look(shift: Float) -> [UInt32] {
            var builder = Map3DScene.Builder(originX: Double(shift) * m, originY: Double(shift / 2) * m, region: WorldRegion(bounds: world.bounds), world: world)
            builder.target = .near
            let ring = [Map3DPoint(0, 0, 0), Map3DPoint(8, 0, 0), Map3DPoint(8, 0, 14), Map3DPoint(0, 0, 14)]
                .map { $0 - Map3DPoint(shift, 0, shift / 2) }
            builder.addRealBuilding([[ring]], ground: 0, height: 12, storeys: 4, kind: .shophouse)
            return builder.nearMeshes.values.flatMap(\.vertices).map { $0.color &+ UInt32($0.layer + 2) }
        }
        let home = look(shift: 0)
        for shift: Float in [137, 777, 1_003, 2_531, 4_099] {
            XCTAssertEqual(look(shift: shift), home, "origin moved \(shift) m")
        }
    }

    func testAKaohsiungMapStandsOnItsRealBuildings() throws {
        let tiles = try BaseMapTiles(data: Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"),
                                                options: .alwaysMapped))
        // Every area the app's folder lists, as the 3D map reads them.
        let areas = CityTileArea.areas(in: Self.city)
        XCTAssertEqual(areas.map(\.id), ["kaohsiung", "taichung"])
        XCTAssertTrue(CityTileArea.areas(in: Self.city.appendingPathComponent("none")).isEmpty)
        // A real-world game at Kaohsiung Station (the tiles' origin).
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 22.6394, longitudeDegrees: 120.3024))
        let world = GameWorld.newGame(anchor: anchor)
        let taipei = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        // Decision 2521: the scenes side by side, but the real one's second
        // time after its first, as a build that changed the next would show.
        @Sendable func triangles(_ scene: Map3DScene) -> Int { scene.chunks.reduce(0) { $0 + $1.mesh.triangleCount } }
        let plainTriangles = Made<Int>(), first = Made<Map3DScene>()
        let again = Made<[[Map3DVertex]]>(), taipeiReal = Made<[[Map3DVertex]]>(), taipeiPlain = Made<[[Map3DVertex]]>()
        Self.sideBySide([
            { plainTriangles.value = triangles(Map3DScene(world: world, baseMap: tiles)) },
            {
                first.value = Map3DScene(world: world, baseMap: tiles, cityTiles: areas)
                again.value = Map3DScene(world: world, baseMap: tiles, cityTiles: areas).chunks.map(\.mesh.vertices)
            },
            { taipeiReal.value = Map3DScene(world: taipei, baseMap: tiles, cityTiles: areas).chunks.map(\.mesh.vertices) },
            { taipeiPlain.value = Map3DScene(world: taipei, baseMap: tiles).chunks.map(\.mesh.vertices) },
        ])
        let real = try XCTUnwrap(first.value)
        // Real buildings in the middle of the map: a temple's ridge and
        // sheet-steel works among them. (They take the cells they stand
        // on from the city's own lots, which since decision 345 also fill
        // the room beside the streets, so they need not add triangles.)
        XCTAssertNotEqual(triangles(real), try XCTUnwrap(plainTriangles.value))
        let colors = Set(real.chunks.flatMap(\.mesh.vertices).map(\.color))
        XCTAssertTrue(colors.contains(Map3DLook.colour(Map3DPalette.templeRidge)))
        // Afar, the same buildings, simplified: fewer triangles than near.
        let middle = try XCTUnwrap(real.chunks.first { $0.column == 0 && $0.row == 0 })
        XCTAssertFalse(middle.far.isEmpty)
        XCTAssertLessThan(middle.far.triangleCount, middle.mesh.triangleCount - middle.baseIndexCount / 3)
        // The same every time.
        XCTAssertEqual(try XCTUnwrap(again.value), real.chunks.map(\.mesh.vertices))
        // Nowhere near Taipei: nothing changes.
        XCTAssertEqual(try XCTUnwrap(taipeiReal.value), try XCTUnwrap(taipeiPlain.value))
        // A blank map has no Earth to stand them on.
        let blank = GameWorld.newGame()
        XCTAssertEqual(Map3DScene(world: blank, cityTiles: areas).chunks.map(\.mesh.vertices), Map3DScene(world: blank).chunks.map(\.mesh.vertices))
    }

    // MARK: - Foundations (BUILDING-FOOT-SKIRT)

    /// A world 1,024 m square with nothing on it.
    private func bare() throws -> GameWorld {
        try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
                      clock: GameClock(speed: .normal))
    }

    /// A builder on a valley's side: the ground falls 10 m a 64 m square
    /// to the valley's floor 32 m east of the scene's origin and rises
    /// again beyond it, falls 2 m a square to the north, and is uneven
    /// from 128 m beyond the valley on (so its squares there are not flat).
    private func slope() throws -> Map3DScene.Builder {
        var world = try bare()
        let side = GroundBlock.side
        let heights = (0..<side * side).map { at -> Int16 in
            let row = at / side, column = at % side
            return Int16(40 + 10 * abs(column - 8) + 2 * row + (column >= 10 ? (row * 3 + column) % 3 : 0))
        }
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        let metre = Double(WorldCoordinate.unitsPerMetre)
        return Map3DScene.Builder(originX: 480 * metre, originY: 544 * metre, region: WorldRegion(bounds: world.bounds), world: world)
    }

    /// The same scene on level ground at the sea.
    private func level(as sloped: Map3DScene.Builder) throws -> Map3DScene.Builder {
        Map3DScene.Builder(originX: sloped.originX, originY: sloped.originY, region: sloped.region, world: try bare())
    }

    private static let block = [Map3DPoint(-6, 0, -9), Map3DPoint(6, 0, -9), Map3DPoint(6, 0, 9), Map3DPoint(-6, 0, 9)]
    /// An L, which no box is drawn for from afar.
    private static let ell = [Map3DPoint(-8, 0, -9), Map3DPoint(8, 0, -9), Map3DPoint(8, 0, 0), Map3DPoint(0, 0, 0), Map3DPoint(0, 0, 9),
                              Map3DPoint(-8, 0, 9)]

    func testTheLowestGroundAlongAWallIsTheLowestThere() throws {
        var builder = try slope()
        var dips = 0
        // Walls long enough to cross the 64 m squares' sides and cuts.
        for turn in 0..<24 {
            let angle = Float(turn) * .pi / 12
            let a = Map3DPoint(Float(turn * 13 % 97) - 48, 0, Float(turn * 29 % 89) - 44)
            let b = a + Map3DPoint(cos(angle), 0, sin(angle)) * Float(40 + turn * 7)
            let found = builder.lowestGround(from: a, to: b)
            var sampled = Float.infinity
            let steps = Int((b - a).length / 0.05)
            for step in 0...steps {
                let p = a + (b - a) * (Float(step) / Float(steps))
                sampled = min(sampled, builder.drawnGround(x: p.x, z: p.z))
            }
            // No reading along the wall is under it, and it is the ground
            // somewhere on the wall (the slopes here are under 1 in 1).
            XCTAssertLessThanOrEqual(found, sampled + 0.001, "wall \(turn)")
            XCTAssertGreaterThan(found, sampled - 0.06, "wall \(turn)")
            let ends = min(builder.drawnGround(x: a.x, z: a.z), builder.drawnGround(x: b.x, z: b.z))
            if found < ends - 0.3 { dips += 1 }
        }
        // Some of them lowest between their ends (a valley crossed).
        XCTAssertGreaterThan(dips, 0)
    }

    func testABuildingOnASlopeStandsOnAFoundation() throws {
        var sloped = try slope()
        let floor = sloped.ground(x: sloped.originX, y: sloped.originY)
        let footing = try XCTUnwrap(sloped.realFooting([[Self.block]], floor: floor), "level ground")
        let low = try XCTUnwrap(footing.lows[0][0].min())
        XCTAssertLessThan(low, floor - 1, "a slope of over 1 m under an 18 m block")
        XCTAssertEqual(footing.foot, low - Map3DScene.Builder.footTuck)
        let tolerance = Map3DScene.Builder.footTolerance, founded = footing.lows[0][0].filter { $0 < floor - tolerance }.count
        // Not every wall: the side in the hill has none.
        XCTAssertTrue((1..<4).contains(founded), "\(footing.lows)")

        sloped.target = .near
        sloped.addRealBuilding([[Self.block]], ground: floor, height: 12.8, storeys: 4, kind: .shophouse)
        var flat = try level(as: sloped)
        XCTAssertNil(flat.realFooting([[Self.block]], floor: 0))
        flat.target = .near
        flat.addRealBuilding([[Self.block]], ground: 0, height: 12.8, storeys: 4, kind: .shophouse)
        let on = sloped.nearMeshes.values.reduce(into: Map3DMesh()) { $0.append($1) }
        let off = flat.nearMeshes.values.reduce(into: Map3DMesh()) { $0.append($1) }
        // The foundation: a plain quad under each wall the ground falls
        // away from, from the floor down to the foot.
        let foot = Map3DScene.Builder.footColour
        let base = on.vertices.filter { $0.color == foot }
        XCTAssertEqual(base.count, founded * 4)
        XCTAssertEqual(on.triangleCount, off.triangleCount + founded * 2)
        XCTAssertEqual(base.map(\.y).min() ?? .nan, footing.foot, accuracy: 0.001)
        XCTAssertEqual(base.map(\.y).max() ?? .nan, floor, accuracy: 0.001)
        XCTAssertEqual(on.vertices.map(\.y).min() ?? .nan, footing.foot, accuracy: 0.001)
        XCTAssertTrue(base.allSatisfy { abs($0.ny) < 0.001 })
        // The rest as on level ground, `floor` higher: floor, windows,
        // roof and what stands on it.
        let rest = on.vertices.filter { $0.color != foot }
        XCTAssertEqual(rest.count, off.vertices.count)
        for (a, b) in zip(rest, off.vertices) {
            XCTAssertEqual(a.y, b.y + floor, accuracy: 0.001)
            XCTAssertEqual(a.x, b.x)
            XCTAssertEqual(a.z, b.z)
            XCTAssertEqual(a.color, b.color)
            XCTAssertEqual(a.layer, b.layer)
            XCTAssertEqual(a.v, b.v, accuracy: 0.001)
        }
    }

    func testFromAfarABuildingOnASlopeReachesDownWithNoTriangleMore() throws {
        for (name, ring) in [("a box", Self.block), ("an outline", Self.ell)] {
            var sloped = try slope()
            let floor = sloped.ground(x: sloped.originX, y: sloped.originY)
            let footing = try XCTUnwrap(sloped.realFooting([[ring]], floor: floor), name)
            var flat = try level(as: sloped)
            // Each left out from afar by its own size (decision 709).
            (sloped.target, sloped.sizesFar) = (.far, true)
            (flat.target, flat.sizesFar) = (.far, true)
            sloped.addRealBuilding([[ring]], ground: floor, height: 12.8, storeys: 4, kind: .shophouse)
            flat.addRealBuilding([[ring]], ground: 0, height: 12.8, storeys: 4, kind: .shophouse)
            let on = sloped.farMeshes.values.reduce(into: Map3DMesh()) { $0.append($1) }
            let off = flat.farMeshes.values.reduce(into: Map3DMesh()) { $0.append($1) }
            XCTAssertEqual(on.triangleCount, off.triangleCount, name)
            XCTAssertEqual(on.vertices.count, off.vertices.count, name)
            XCTAssertFalse(on.vertices.contains { $0.color == Map3DScene.Builder.footColour }, name)
            XCTAssertEqual(on.vertices.map(\.y).min() ?? .nan, footing.foot, accuracy: 0.001, name)
            XCTAssertEqual(on.vertices.map(\.y).max() ?? .nan, (off.vertices.map(\.y).max() ?? .nan) + floor, accuracy: 0.001, name)
            // No larger a thing for its foundation: left out from as far.
            let ranks = (on: sloped.farParts.values.flatMap { $0 }.map(\.rank), off: flat.farParts.values.flatMap { $0 }.map(\.rank))
            XCTAssertFalse(ranks.on.isEmpty, name)
            XCTAssertEqual(ranks.on, ranks.off, name)
        }
    }

    /// Decision 2316: from afar a building's ground floor, some 4 m high
    /// whatever stands on it, goes by its own size: before the walls over
    /// it and the roof, which stay as long as they did; nearer, all of it
    /// is drawn.
    func testFromAfarTheGroundFloorGoesBeforeTheWallsOverIt() throws {
        let height: Float = 24, floor: Float = 4.6
        for (name, ring, band, rest) in [("a box", Self.block, 8, 10), ("an outline", Self.ell, 12, 16)] {
            var builder = try level(as: slope())
            (builder.target, builder.sizesFar) = (.far, true)
            builder.addRealBuilding([[ring]], ground: 0, height: height, storeys: 7, kind: .office)
            let chunks = builder.chunks()
            func drawn(at level: Int) -> [Map3DVertex] {
                chunks.flatMap { chunk in chunk.far.indices.prefix(chunk.farIndexCount(at: level)).map { chunk.far.vertices[Int($0)] } }
            }
            let own = Map3DFarDetail.rank(size: floor * Map3DFarDetail.heightSeen)
            let whole = Map3DFarDetail.rank(size: height * Map3DFarDetail.heightSeen)
            XCTAssertLessThan(own, Map3DFarDetail.level(distance: 3_000), name)
            XCTAssertGreaterThan(whole, Map3DFarDetail.level(distance: 5_200), name)
            for level in 0...own {
                XCTAssertEqual(drawn(at: level).count / 3, band + rest, "\(name), level \(level)")
                XCTAssertEqual(drawn(at: level).map(\.y).min() ?? .nan, 0, accuracy: 0.001, "\(name), level \(level)")
            }
            for level in (own + 1)...whole {
                XCTAssertEqual(drawn(at: level).count / 3, rest, "\(name), level \(level)")
                XCTAssertEqual(drawn(at: level).map(\.y).min() ?? .nan, floor, accuracy: 0.001, "\(name), level \(level)")
                XCTAssertEqual(drawn(at: level).map(\.y).max() ?? .nan, height, accuracy: 0.001, "\(name), level \(level)")
            }
            XCTAssertTrue(drawn(at: whole + 1).isEmpty, name)
        }
    }

    /// Decision 2327: from afar a jog's narrow walls go before the wide
    /// ones beside them, by their width; the roof and the wide walls stay
    /// as long as before; a curve's pieces stay with it.
    func testFromAfarANarrowWallGoesBeforeTheWideOnesBesideIt() throws {
        // 30 m by 20 m, with a corner 2 m by 2 m cut out.
        let jogged = [Map3DPoint(-15, 0, -10), Map3DPoint(15, 0, -10), Map3DPoint(15, 0, 8), Map3DPoint(13, 0, 8), Map3DPoint(13, 0, 10),
                      Map3DPoint(-15, 0, 10)]
        let height: Float = 24
        var builder = try level(as: slope())
        (builder.target, builder.sizesFar) = (.far, true)
        builder.addRealBuilding([[jogged]], ground: 0, height: height, storeys: 7, kind: .flats)
        let chunks = builder.chunks()
        func walls(at level: Int) -> [Map3DVertex] {
            chunks.flatMap { chunk in chunk.far.indices.prefix(chunk.farIndexCount(at: level)).map { chunk.far.vertices[Int($0)] } }
                .filter { abs($0.ny) < 0.1 && $0.y > height - 0.01 }
        }
        let narrow = Map3DFarDetail.rank(size: 2 * Map3DScene.Builder.narrowWall)
        let whole = Map3DFarDetail.rank(size: height * Map3DFarDetail.heightSeen)
        XCTAssertLessThan(narrow, whole)
        func jog(_ vertex: Map3DVertex) -> Bool { (abs(vertex.nx) > 0.9 && abs(vertex.x - 13) < 0.01) || (abs(vertex.nz) > 0.9 && abs(vertex.z - 8) < 0.01) }
        for level in 0...narrow { XCTAssertEqual(walls(at: level).filter(jog).count, 6, "level \(level)") }
        for level in (narrow + 1)...whole {
            XCTAssertTrue(walls(at: level).filter(jog).isEmpty, "level \(level)")
            XCTAssertEqual(walls(at: level).count, 4 * 3, "level \(level)")
        }
        // A drum 20 m across, of pieces under 2 m.
        let drum = (0..<36).map { piece in
            let angle = Float(piece) * .pi / 18
            return Map3DPoint(10 * cosf(angle), 0, 10 * sinf(angle))
        }
        for at in drum.indices {
            XCTAssertEqual(Map3DScene.Builder.farWallRank(drum, at, lean: height * Map3DFarDetail.heightSeen), whole)
        }
    }

    func testAStationsCanopyStandsItsPillarsOnTheSlope() throws {
        var sloped = try slope()
        let floor = sloped.ground(x: sloped.originX, y: sloped.originY)
        // 80 m by 60 m: a canopy (over 4,000 m²) on pillars 24 m apart.
        let ring = [Map3DPoint(-40, 0, -30), Map3DPoint(40, 0, -30), Map3DPoint(40, 0, 30), Map3DPoint(-40, 0, 30)]
        sloped.target = .near
        sloped.addRealBuilding([[ring]], ground: floor, height: 14, storeys: 2, kind: .transport)
        let mesh = sloped.nearMeshes.values.reduce(into: Map3DMesh()) { $0.append($1) }
        // No wall's foundation under an open canopy; each pillar that
        // stands over lower ground reaches into it.
        XCTAssertFalse(mesh.vertices.contains { $0.color == Map3DScene.Builder.footColour })
        var lowered = 0
        for x: Float in [-36, -12, 12, 36] {
            for z: Float in [-24, 0, 24] {
                let under = sloped.drawnGround(x: x, z: z)
                let pillar = mesh.vertices.filter { abs($0.x - x) < 0.7 && abs($0.z - z) < 0.7 && $0.y < floor + 12 }
                let foot = try XCTUnwrap(pillar.map(\.y).min(), "no pillar at \(x), \(z)")
                let sunk = under < floor - Map3DScene.Builder.footTolerance
                XCTAssertEqual(foot, sunk ? under - Map3DScene.Builder.footTuck : floor, accuracy: 0.001, "the pillar at \(x), \(z)")
                if sunk { lowered += 1 }
            }
        }
        XCTAssertGreaterThan(lowered, 0)
    }

    func testNoRealBuildingStandsWhereTheTrackRuns() throws {
        let area = try Self.area("kaohsiung")
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 22.6394, longitudeDegrees: 120.3024))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let region = WorldRegion(bounds: world.bounds)
        var all = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)
        let standing = all.addRealBuildings([area], frame: frame, clearOf: [])
        XCTAssertGreaterThan(standing.count, 100)
        // Every cell they stand on cleared: none drawn.
        var none = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)
        XCTAssertTrue(none.addRealBuildings([area], frame: frame, clearOf: standing).isEmpty)
        XCTAssertTrue(none.nearMeshes.isEmpty && none.meshes.isEmpty)
    }

    // MARK: - Roofs (decision 1136, ROOF-VARIETY)

    /// A rooftop room over the whole roof: 14 triangles under one slope or
    /// two, inside the roof's box but for the sheet's eaves, no higher
    /// than its walls and the sheet's rise.
    func testARooftopRoomCoversTheRoofInFourteenTriangles() {
        let top = Map3DPoint(0, 12, 0), length: Float = 14, width: Float = 6
        var forms = Set<Bool>()
        for seed in 0..<40 {
            let r = { (salt: Int32) in map3DRandom(Int32(seed), 7, salt: salt) }
            forms.insert(r(1105) < Map3DTaiwanRoofs.gableShare)
            var mesh = Map3DMesh()
            Map3DScene.Builder.addRooftopRoom(&mesh, top: top, along: Map3DPoint(0, 0, -1), length: length, width: width, r: r)
            XCTAssertEqual(mesh.triangleCount, 14, "seed \(seed)")
            let highest = top.y + Map3DTaiwanRoofs.roomHeight.low + Map3DTaiwanRoofs.roomHeight.more + Map3DTaiwanRoofs.sheetRise
            for vertex in mesh.vertices {
                XCTAssertGreaterThanOrEqual(vertex.y, top.y - 0.5, "seed \(seed)")
                XCTAssertLessThanOrEqual(vertex.y, highest + 0.001, "seed \(seed)")
                XCTAssertLessThanOrEqual(abs(vertex.x), width / 2 + 0.31, "seed \(seed)")
                XCTAssertLessThanOrEqual(abs(vertex.z), length / 2 + 0.31, "seed \(seed)")
            }
            // Every face wound to face the way it is lit.
            for at in stride(from: 0, to: mesh.indices.count, by: 3) {
                let a = mesh.vertices[Int(mesh.indices[at])], b = mesh.vertices[Int(mesh.indices[at + 1])], c = mesh.vertices[Int(mesh.indices[at + 2])]
                XCTAssertGreaterThan((b.position - a.position).cross(c.position - a.position).dot(Map3DPoint(a.nx, a.ny, a.nz)), 0)
            }
        }
        XCTAssertEqual(forms, [true, false], "both one slope and two")
    }

    /// On a Taiwanese map, some houses' roofs carry a room over the whole
    /// of them (near and afar), and some low houses' are pitched, with
    /// nothing standing on them.
    func testTaiwaneseRoofsShowTheirOutline() {
        let world = GameWorld.newGame()
        func house(_ index: Int, storeys: Int, length: Float, width: Float, far: Bool = false) -> (mesh: Map3DMesh, eaves: Float) {
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            builder.target = far ? .far : .near
            let corner = Map3DPoint(Float(index % 20) * 53, 0, Float(index / 20) * 41)
            let ring = [Map3DPoint(0, 0, 0), Map3DPoint(width, 0, 0), Map3DPoint(width, 0, length), Map3DPoint(0, 0, length)].map { $0 + corner }
            let eaves = Float(storeys) * 3.2
            builder.addRealBuilding([[ring]], ground: 0, height: eaves, storeys: storeys, kind: .house)
            return ((far ? builder.farMeshes : builder.nearMeshes).values.reduce(into: Map3DMesh()) { $0.append($1) }, eaves)
        }
        // A 透天 of three floors, 6 m by 14 m: what stands over its roof
        // reaching from end to end is a room over the whole of it.
        var whole = 0, farWhole = 0
        for index in 0..<300 {
            let (mesh, eaves) = house(index, storeys: 3, length: 14, width: 6)
            let raised = mesh.vertices.filter { $0.y > eaves + 2 }.map(\.z)
            guard let low = raised.min(), let high = raised.max(), high - low > 14 * 0.8 else { continue }
            whole += 1
            let (far, _) = house(index, storeys: 3, length: 14, width: 6, far: true)
            let afar = far.vertices.filter { $0.y > eaves + 2 }.map(\.z)
            if let low = afar.min(), let high = afar.max(), high - low > 14 * 0.8 { farWhole += 1 }
        }
        // Decision 764's blue tenth and half of decision 235's quarter.
        XCTAssertGreaterThan(whole, 30, "\(whole) of 300")
        XCTAssertLessThan(whole, 105, "\(whole) of 300")
        XCTAssertEqual(farWhole, whole, "the same rooms afar")
        // A house of one floor, 6 m by 10 m: its ridge 1.5 m over its
        // eaves on decision 764's red tiles and dark sheet steel (three
        // in ten), and nothing standing on it.
        var pitched = 0
        for index in 0..<300 {
            let (mesh, eaves) = house(index, storeys: 1, length: 10, width: 6)
            let ridge = eaves + 3 * Map3DNordic.pitch
            let over = mesh.vertices.filter { $0.y > eaves + 0.01 }
            guard over.contains(where: { abs($0.y - ridge) < 0.001 }) else { continue }
            pitched += 1
            XCTAssertTrue(over.allSatisfy { $0.y <= ridge + 0.001 }, "nothing over a pitched roof")
        }
        XCTAssertGreaterThan(pitched, 50, "\(pitched) of 300")
        XCTAssertLessThan(pitched, 140, "\(pitched) of 300")
    }

    // MARK: - Landmark clearance (decision 2499)

    private static func tileWorld(_ area: CityTileArea, frame: RealWorldFrame) -> (CityTileArea.Point) -> (x: Double, y: Double) {
        let phi = area.latitude * .pi / 180
        let metresPerLatitude = 111_132.954 - 559.822 * cos(2 * phi) + 1.175 * cos(4 * phi)
        let metresPerLongitude = 111_412.84 * cos(phi) - 93.5 * cos(3 * phi)
        return { point in
            frame.worldPosition(latitude: area.latitude - Double(point.z) / metresPerLatitude,
                                longitude: area.longitude + Double(point.x) / metresPerLongitude)
        }
    }

    private static func meshTriangles(_ builder: Map3DScene.Builder, target: Map3DScene.Builder.Target) -> Int {
        let meshes = target == .far ? builder.farMeshes : builder.nearMeshes
        return meshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func isBlockedByLandmark(_ building: CityTileArea.Building, world: (CityTileArea.Point) -> (x: Double, y: Double),
                                            in builder: Map3DScene.Builder) -> Bool {
        for polygon in building.polygons {
            guard let polyPoints = polygon.first, !polyPoints.isEmpty else { continue }
            let worldPoints = polyPoints.map(world)
            let outline = worldPoints.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            if builder.keptByLandmark(outline: outline) { continue }
            let polyMiddle = builder.point(
                x: worldPoints.reduce(0) { $0 + $1.x } / Double(worldPoints.count),
                y: worldPoints.reduce(0) { $0 + $1.y } / Double(worldPoints.count),
                height: 0)
            if builder.underLandmark(polyMiddle) || builder.underLandmark(outline: outline) { return true }
        }
        return false
    }

    /// Decision 2499: the Taichung East District twin shopping centre stands
    /// inside `taichung`'s ±750 m `CityTileArea`. None of the old city-tile
    /// buildings overlapping the landmark (near or far) or their floating
    /// wall signs may be drawn, while neighbouring street blocks stay intact
    /// and suppressed cells stay marked `kept` in `RealCover`.
    func testTaichungEastTwinMallClearsOverlappingCityTileBuildingsAndSigns() throws {
        let area = try Self.area("taichung")
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: Map3DTaichungEastTwinMall.latitude,
                                             longitudeDegrees: Map3DTaichungEastTwinMall.longitude))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let m = Double(WorldCoordinate.unitsPerMetre), half = 500 * m
        let region = WorldRegion(minX: frame.middleX - half, minY: frame.middleY - half,
                                 maxX: frame.middleX + half, maxY: frame.middleY + half)
        let worldPoint = Self.tileWorld(area, frame: frame)

        var withLandmarks = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)
        let built = withLandmarks.addHongKongLandmarks(frame: frame, snapshot: world.railwaySnapshot())
        XCTAssertTrue(built.contains(Map3DTaichungEastTwinMall.registration.id), "twin mall must stand")
        let bare = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)

        var overlapped = 0, leakedNear = 0, leakedFar = 0
        var neighboursExpected = 0, neighboursDrawnNear = 0, neighboursDrawnFar = 0
        var suppressedCells = Set<Map3DScene.ChunkKey>()
        let cell = Double(Land.cellLength)

        for building in area.buildings {
            let points = building.polygons.flatMap { ($0.first ?? []).map(worldPoint) }
            guard !points.isEmpty else { continue }
            let mid = (x: points.reduce(0) { $0 + $1.x } / Double(points.count), y: points.reduce(0) { $0 + $1.y } / Double(points.count))
            let sceneMid = withLandmarks.point(x: mid.x, y: mid.y, height: 0)
            guard hypot(sceneMid.x, sceneMid.z) <= 350 else { continue }
            let single = CityTileArea(id: area.id, longitude: area.longitude, latitude: area.latitude,
                                      minX: area.minX, maxX: area.maxX, minZ: area.minZ, maxZ: area.maxZ,
                                      buildings: [building], signs: [])
            var bareNear = bare
            bareNear.target = .near
            bareNear.addRealBuildings([single], frame: frame, clearOf: [])
            guard Self.meshTriangles(bareNear, target: .near) > 0 else { continue }

            var lmNear = withLandmarks, lmFar = withLandmarks
            lmNear.target = .near
            lmFar.target = .far
            let baseNear = Self.meshTriangles(lmNear, target: .near), baseFar = Self.meshTriangles(lmFar, target: .far)
            lmNear.addRealBuildings([single], frame: frame, clearOf: [])
            lmFar.addRealBuildings([single], frame: frame, clearOf: [])
            let addedNear = Self.meshTriangles(lmNear, target: .near) - baseNear
            let addedFar = Self.meshTriangles(lmFar, target: .far) - baseFar

            if Self.isBlockedByLandmark(building, world: worldPoint, in: withLandmarks) {
                overlapped += 1
                if addedNear > 0 { leakedNear += 1 }
                if addedFar > 0 { leakedFar += 1 }
                for poly in building.polygons {
                    let ring = (poly.first ?? []).map(worldPoint)
                    guard let minX = ring.map(\.x).min(), let maxX = ring.map(\.x).max(),
                          let minY = ring.map(\.y).min(), let maxY = ring.map(\.y).max() else { continue }
                    for row in Int((minY / cell).rounded(.down))...Int((maxY / cell).rounded(.down)) {
                        for col in Int((minX / cell).rounded(.down))...Int((maxX / cell).rounded(.down)) {
                            suppressedCells.insert(Map3DScene.ChunkKey(column: col, row: row))
                        }
                    }
                }
            } else {
                neighboursExpected += 1
                if addedNear > 0 { neighboursDrawnNear += 1 }
                if addedFar > 0 { neighboursDrawnFar += 1 }
            }
        }

        // Full area pass: check signs and RealCover `.kept` semantics.
        var fullBare = bare
        fullBare.target = .near
        fullBare.addRealBuildings([area], frame: frame, clearOf: [])
        let bareSigns = fullBare.signs.values.flatMap { $0 }
        let bareSignsUnder = bareSigns.filter { withLandmarks.underLandmark(Map3DPoint($0.centre.x, 0, $0.centre.z)) }.count

        var fullWithLandmarks = withLandmarks
        fullWithLandmarks.target = .near
        let standing = fullWithLandmarks.addRealBuildings([area], frame: frame, clearOf: [])
        let afterSigns = fullWithLandmarks.signs.values.flatMap { $0 }
        let afterSignsUnder = afterSigns.filter { withLandmarks.underLandmark(Map3DPoint($0.centre.x, 0, $0.centre.z)) }.count
        let afterSignsOutside = afterSigns.count - afterSignsUnder

        print("DECISION-2499 EastTwinMall: overlapped=\(overlapped), leakedNear=\(leakedNear), leakedFar=\(leakedFar), "
              + "neighbours=\(neighboursDrawnNear)/\(neighboursExpected) near \(neighboursDrawnFar)/\(neighboursExpected) far, "
              + "signsUnder bare=\(bareSignsUnder) -> after=\(afterSignsUnder), signsOutside=\(afterSignsOutside)")

        XCTAssertGreaterThan(overlapped, 0, "fixture must contain city-tile buildings overlapping the twin mall")
        XCTAssertEqual(leakedNear, 0, "no overlapping city-tile building may be drawn near")
        XCTAssertEqual(leakedFar, 0, "no overlapping city-tile building may be drawn far")
        XCTAssertGreaterThan(neighboursExpected, 20)
        XCTAssertEqual(neighboursDrawnNear, neighboursExpected, "all legitimate neighbours must stay drawn near")
        XCTAssertEqual(neighboursDrawnFar, neighboursExpected, "all legitimate neighbours must stay drawn far")
        XCTAssertGreaterThan(bareSignsUnder, 0, "fixture must contain city-tile signs inside the twin mall")
        XCTAssertEqual(afterSignsUnder, 0, "no floating city-tile sign may be hung inside the twin mall")
        XCTAssertGreaterThan(afterSignsOutside, 0, "surrounding street signs must stay")

        // RealCover `.kept` semantics: cells of landmark-suppressed buildings
        // stay in `standing` and `tileCover.kept`, so `thinlyBuilt` never
        // fills the landmark footprint with street-frontage houses.
        XCTAssertFalse(suppressedCells.isEmpty)
        XCTAssertTrue(suppressedCells.isSubset(of: standing))
        XCTAssertTrue(suppressedCells.isSubset(of: fullWithLandmarks.state.realCover.tileCover.kept))
        XCTAssertTrue(fullWithLandmarks.thinlyBuilt(but: []).isDisjoint(with: suppressedCells))
    }

    /// Decision 2499: every registered landmark inside `taichung` and
    /// `kaohsiung`'s `CityTileArea` clears overlapping city-tile buildings
    /// (near and far) and their floating wall signs, while preserving every
    /// legitimate neighbouring building and street sign.
    func testAllTaichungAndKaohsiungRegisteredLandmarksClearCityTileBuildingsAndSigns() throws {
        let cases: [(id: String, lat: Double, lon: Double, required: [String])] = [
            ("taichung", 24.1371, 120.6869, [
                Map3DTaichungEastTwinMall.registration.id,
                Map3DTaichungSugarFactory.registration.id,
            ]),
            ("kaohsiung", 22.6394, 120.3024, [
                Map3DKaohsiungNewStation.registration.id,
                Map3DKaohsiungOldStation.registration.id,
            ]),
        ]

        for entry in cases {
            let area = try Self.area(entry.id)
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: entry.lat, longitudeDegrees: entry.lon))
            let world = GameWorld.newGame(anchor: anchor)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let m = Double(WorldCoordinate.unitsPerMetre), half = 950 * m
            let region = WorldRegion(minX: frame.middleX - half, minY: frame.middleY - half,
                                     maxX: frame.middleX + half, maxY: frame.middleY + half)
            let worldPoint = Self.tileWorld(area, frame: frame)

            var withLandmarks = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)
            let built = withLandmarks.addHongKongLandmarks(frame: frame, snapshot: world.railwaySnapshot())
            for req in entry.required {
                XCTAssertTrue(built.contains(req), "\(entry.id): expected \(req) to stand; built=\(built.sorted())")
            }
            let bare = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)

            var overlapped = 0, leakedNear = 0, leakedFar = 0
            var keptTotal = 0, keptDrawnNear = 0, keptDrawnFar = 0

            for building in area.buildings {
                let single = CityTileArea(id: area.id, longitude: area.longitude, latitude: area.latitude,
                                          minX: area.minX, maxX: area.maxX, minZ: area.minZ, maxZ: area.maxZ,
                                          buildings: [building], signs: [])
                var bareNear = bare
                bareNear.target = .near
                bareNear.addRealBuildings([single], frame: frame, clearOf: [])
                guard Self.meshTriangles(bareNear, target: .near) > 0 else { continue }

                var lmNear = withLandmarks, lmFar = withLandmarks
                lmNear.target = .near
                lmFar.target = .far
                let baseNear = Self.meshTriangles(lmNear, target: .near), baseFar = Self.meshTriangles(lmFar, target: .far)
                lmNear.addRealBuildings([single], frame: frame, clearOf: [])
                lmFar.addRealBuildings([single], frame: frame, clearOf: [])
                let addedNear = Self.meshTriangles(lmNear, target: .near) - baseNear
                let addedFar = Self.meshTriangles(lmFar, target: .far) - baseFar

                if Self.isBlockedByLandmark(building, world: worldPoint, in: withLandmarks) {
                    overlapped += 1
                    if addedNear > 0 { leakedNear += 1 }
                    if addedFar > 0 { leakedFar += 1 }
                } else {
                    keptTotal += 1
                    if addedNear > 0 { keptDrawnNear += 1 }
                    if addedFar > 0 { keptDrawnFar += 1 }
                }
            }

            var fullBare = bare
            fullBare.target = .near
            fullBare.addRealBuildings([area], frame: frame, clearOf: [])
            let bareSignsUnder = fullBare.signs.values.flatMap { $0 }
                .filter { withLandmarks.underLandmark(Map3DPoint($0.centre.x, 0, $0.centre.z)) }.count

            var fullLM = withLandmarks
            fullLM.target = .near
            fullLM.addRealBuildings([area], frame: frame, clearOf: [])
            let allSigns = fullLM.signs.values.flatMap { $0 }
            let afterSignsUnder = allSigns.filter { withLandmarks.underLandmark(Map3DPoint($0.centre.x, 0, $0.centre.z)) }.count

            print("DECISION-2499 \(entry.id): built=\(built.sorted()), overlapped=\(overlapped), "
                  + "leakedNear=\(leakedNear), leakedFar=\(leakedFar), legal=\(keptDrawnNear)/\(keptTotal), "
                  + "signsUnder bare=\(bareSignsUnder) -> after=\(afterSignsUnder), signsTotal=\(allSigns.count)")

            XCTAssertGreaterThan(overlapped, 0, entry.id)
            XCTAssertEqual(leakedNear, 0, "\(entry.id): overlapping buildings leaked near")
            XCTAssertEqual(leakedFar, 0, "\(entry.id): overlapping buildings leaked far")
            XCTAssertGreaterThan(keptTotal, 500, entry.id)
            XCTAssertEqual(keptDrawnNear, keptTotal, "\(entry.id): legal neighbours dropped near")
            XCTAssertEqual(keptDrawnFar, keptTotal, "\(entry.id): legal neighbours dropped far")
            XCTAssertEqual(afterSignsUnder, 0, "\(entry.id): floating signs left under landmarks")
            XCTAssertGreaterThan(allSigns.count, 50, "\(entry.id): street signs outside landmarks must stay")
        }
    }

    /// Decision 2499: unit coverage for `keptByLandmark`, `replacedPlots`
    /// (including Decision 879 `RealCover` semantics), and multi-polygon
    /// `CityTileArea` buildings.
    func testCityTileBuildingsRespectKeptByLandmarkReplacedPlotsAndMultiPolygons() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 24.1371, longitudeDegrees: 120.6869))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let m = Double(WorldCoordinate.unitsPerMetre), half = 300 * m
        let region = WorldRegion(minX: frame.middleX - half, minY: frame.middleY - half,
                                 maxX: frame.middleX + half, maxY: frame.middleY + half)

        func square(cx: Float, cz: Float, halfSize: Float = 8) -> [[CityTileArea.Point]] {
            [[
                CityTileArea.Point(x: cx - halfSize, z: cz - halfSize),
                CityTileArea.Point(x: cx + halfSize, z: cz - halfSize),
                CityTileArea.Point(x: cx + halfSize, z: cz + halfSize),
                CityTileArea.Point(x: cx - halfSize, z: cz + halfSize),
            ]]
        }

        func makeBuilder() -> Map3DScene.Builder {
            Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)
        }

        func landmarkPlan(cx: Float, cz: Float, size: Float = 24) -> LandmarkPlan {
            var mesh = Map3DMesh()
            mesh.addBox(base: Map3DPoint(cx, 0, cz), length: size, width: size, height: 10, top: 0xFFFFFF, side: 0xFFFFFF)
            return LandmarkPlan(mesh)
        }

        // 1. `keptByLandmark` preserves both the building and its wall sign.
        do {
            let building = CityTileArea.Building(usage: 413, storeys: 4, base: 0, height: 13, polygons: [square(cx: 0, cz: 0)])
            let sign = CityTileArea.Sign(style: 0, colour: 2, x: 0, y: 3, z: 8.12, nx: 0, nz: 1, width: 3, height: 1, text: "咖啡")
            let area = CityTileArea(id: "kept", longitude: anchor.longitudeDegrees, latitude: anchor.latitudeDegrees,
                                    minX: -100, maxX: 100, minZ: -100, maxZ: 100, buildings: [building], signs: [sign])

            var blocked = makeBuilder()
            blocked.state.landmarks.landmarkPlans = [landmarkPlan(cx: 0, cz: 0)]
            blocked.target = .near
            blocked.addRealBuildings([area], frame: frame, clearOf: [])
            XCTAssertEqual(Self.meshTriangles(blocked, target: .near), 0, "without keeps, building is suppressed")
            XCTAssertTrue(blocked.signs.values.flatMap { $0 }.isEmpty, "without keeps, wall sign is suppressed")

            var kept = makeBuilder()
            kept.state.landmarks.landmarkPlans = [landmarkPlan(cx: 0, cz: 0)]
            kept.state.landmarks.keptSpots = [Map3DPoint(0, 0, 0)]
            kept.target = .near
            kept.addRealBuildings([area], frame: frame, clearOf: [])
            XCTAssertGreaterThan(Self.meshTriangles(kept, target: .near), 0, "with keeps, building stays drawn")
            XCTAssertEqual(kept.signs.values.flatMap { $0 }.count, 1, "with keeps, wall sign on kept building stays")
        }

        // 2. `replacedPlots` suppresses the building and its sign, but counts
        //    its cells as built (`share`, not `kept`), matching Decision 879.
        do {
            let building = CityTileArea.Building(usage: 413, storeys: 3, base: 0, height: 10, polygons: [square(cx: 40, cz: 0)])
            let sign = CityTileArea.Sign(style: 0, colour: 2, x: 40, y: 3, z: 8.12, nx: 0, nz: 1, width: 3, height: 1, text: "書店")
            let area = CityTileArea(id: "replaced", longitude: anchor.longitudeDegrees, latitude: anchor.latitudeDegrees,
                                    minX: -100, maxX: 100, minZ: -100, maxZ: 100, buildings: [building], signs: [sign])

            var builder = makeBuilder()
            builder.state.landmarks.replacedPlots = [.init(minX: 30, minZ: -10, maxX: 50, maxZ: 10)]
            builder.target = .near
            let standing = builder.addRealBuildings([area], frame: frame, clearOf: [])
            XCTAssertEqual(Self.meshTriangles(builder, target: .near), 0, "replaced building must not be drawn")
            XCTAssertTrue(builder.signs.values.flatMap { $0 }.isEmpty, "sign on replaced building must not be hung")
            XCTAssertFalse(standing.isEmpty)
            XCTAssertTrue(builder.state.realCover.tileCover.kept.isEmpty, "replaced plot counts as built, not kept")
            XCTAssertFalse(builder.state.realCover.tileCover.share.isEmpty, "replaced plot records cover share")
        }

        // 3. Multi-polygon building: landmark on second polygon suppresses it
        //    even though overall centroid and first polygon are clear.
        do {
            let multi = CityTileArea.Building(usage: 414, storeys: 6, base: 0, height: 20,
                                              polygons: [square(cx: -60, cz: 0), square(cx: 60, cz: 0)])
            let signOnClearWing = CityTileArea.Sign(style: 0, colour: 2, x: -60, y: 3, z: 8.12, nx: 0, nz: 1, width: 3, height: 1, text: "麵店")
            let area = CityTileArea(id: "multi", longitude: anchor.longitudeDegrees, latitude: anchor.latitudeDegrees,
                                    minX: -100, maxX: 100, minZ: -100, maxZ: 100, buildings: [multi], signs: [signOnClearWing])

            var blocked = makeBuilder()
            blocked.state.landmarks.landmarkPlans = [landmarkPlan(cx: 60, cz: 0)]
            blocked.target = .near
            let standing = blocked.addRealBuildings([area], frame: frame, clearOf: [])
            XCTAssertEqual(Self.meshTriangles(blocked, target: .near), 0, "second polygon under landmark suppresses building")
            XCTAssertTrue(blocked.signs.values.flatMap { $0 }.isEmpty, "sign on suppressed multi-polygon building is also cleared")
            XCTAssertTrue(standing.isSubset(of: blocked.state.realCover.tileCover.kept))

            var replaced = makeBuilder()
            replaced.state.landmarks.replacedPlots = [.init(minX: 50, minZ: -10, maxX: 70, maxZ: 10)]
            replaced.target = .near
            replaced.addRealBuildings([area], frame: frame, clearOf: [])
            XCTAssertEqual(Self.meshTriangles(replaced, target: .near), 0, "second polygon in replacedPlots suppresses building")
            XCTAssertTrue(replaced.state.realCover.tileCover.kept.isEmpty)

            var kept = makeBuilder()
            kept.state.landmarks.landmarkPlans = [landmarkPlan(cx: 60, cz: 0)]
            kept.state.landmarks.keptSpots = [Map3DPoint(60, 0, 0)]
            kept.target = .near
            kept.addRealBuildings([area], frame: frame, clearOf: [])
            XCTAssertGreaterThan(Self.meshTriangles(kept, target: .near), 0, "kept second polygon keeps multi-polygon building")
        }
    }

    /// Decision 2499: `addAirportBuildings` (used when `footprintTiles == nil`)
    /// also yields to registered airport landmarks (such as Taichung
    /// International Airport RMQ) and `replacedPlots`, while keeping clear
    /// hangars and `keptByLandmark` buildings.
    func testAirportBuildingsClearUnderLandmarkAndReplacedPlots() throws {
        let land = try RealNoBuildLand(data: Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_no_build.json")))
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: Map3DTaichungAirport.latitude,
                                             longitudeDegrees: Map3DTaichungAirport.longitude))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let m = Double(WorldCoordinate.unitsPerMetre), half = 600 * m
        let region = WorldRegion(minX: frame.middleX - half, minY: frame.middleY - half,
                                 maxX: frame.middleX + half, maxY: frame.middleY + half)

        var withLandmarks = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)
        withLandmarks.prepareNoBuild(land, frame: frame)
        let built = withLandmarks.addHongKongLandmarks(frame: frame, snapshot: world.railwaySnapshot())
        XCTAssertTrue(built.contains(Map3DTaichungAirport.registration.id), "Taichung Airport RMQ landmark must stand")

        var bare = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)
        bare.prepareNoBuild(land, frame: frame)

        var overlapped = 0, leakedNear = 0, leakedFar = 0
        var outsideExpected = 0, outsideDrawnNear = 0, outsideDrawnFar = 0

        for building in land.buildings {
            let places = building.ring.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
            guard !places.isEmpty else { continue }
            let middle = (x: places.reduce(0) { $0 + $1.x } / Double(places.count), y: places.reduce(0) { $0 + $1.y } / Double(places.count))
            guard withLandmarks.contains(x: middle.x, y: middle.y) else { continue }
            let single = RealNoBuildLand(areas: land.areas, buildings: [building])

            var bareNear = bare
            bareNear.target = .near
            bareNear.addAirportBuildings(single, frame: frame, clearOf: [])
            guard Self.meshTriangles(bareNear, target: .near) > 0 else { continue }

            let ring = places.map { withLandmarks.point(x: $0.x, y: $0.y, height: 0) }
            let spot = withLandmarks.point(x: middle.x, y: middle.y, height: 0)
            let blocked = !withLandmarks.keptByLandmark(outline: ring)
                && (withLandmarks.underLandmark(spot) || withLandmarks.underLandmark(outline: ring))

            var lmNear = withLandmarks, lmFar = withLandmarks
            lmNear.target = .near
            lmFar.target = .far
            let baseNear = Self.meshTriangles(lmNear, target: .near), baseFar = Self.meshTriangles(lmFar, target: .far)
            lmNear.addAirportBuildings(single, frame: frame, clearOf: [])
            lmFar.addAirportBuildings(single, frame: frame, clearOf: [])
            let addedNear = Self.meshTriangles(lmNear, target: .near) - baseNear
            let addedFar = Self.meshTriangles(lmFar, target: .far) - baseFar

            if blocked {
                overlapped += 1
                if addedNear > 0 { leakedNear += 1 }
                if addedFar > 0 { leakedFar += 1 }
            } else {
                outsideExpected += 1
                if addedNear > 0 { outsideDrawnNear += 1 }
                if addedFar > 0 { outsideDrawnFar += 1 }
            }
        }

        print("DECISION-2499 RMQ airport buildings: overlapped=\(overlapped), leakedNear=\(leakedNear), leakedFar=\(leakedFar), "
              + "outside=\(outsideDrawnNear)/\(outsideExpected) near \(outsideDrawnFar)/\(outsideExpected) far")

        XCTAssertGreaterThan(overlapped, 0, "taiwan_no_build.json must have terminal buildings overlapping RMQ")
        XCTAssertEqual(leakedNear, 0, "no overlapping airport building may be drawn near")
        XCTAssertEqual(leakedFar, 0, "no overlapping airport building may be drawn far")
        XCTAssertGreaterThan(outsideExpected, 0, "clear hangars near RMQ must remain")
        XCTAssertEqual(outsideDrawnNear, outsideExpected)
        XCTAssertEqual(outsideDrawnFar, outsideExpected)

        // Synthetic replacedPlots & keptByLandmark check on `addAirportBuildings`.
        if let sample = land.buildings.first(where: { b in
            let ps = b.ring.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
            let mid = (x: ps.reduce(0) { $0 + $1.x } / Double(ps.count), y: ps.reduce(0) { $0 + $1.y } / Double(ps.count))
            guard bare.contains(x: mid.x, y: mid.y) else { return false }
            let ring = ps.map { bare.point(x: $0.x, y: $0.y, height: 0) }
            let spot = bare.point(x: mid.x, y: mid.y, height: 0)
            return withLandmarks.underLandmark(spot) || withLandmarks.underLandmark(outline: ring)
        }) {
            let single = RealNoBuildLand(areas: land.areas, buildings: [sample])
            let ps = sample.ring.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
            let spot = bare.point(x: ps.reduce(0) { $0 + $1.x } / Double(ps.count), y: ps.reduce(0) { $0 + $1.y } / Double(ps.count), height: 0)

            var replaced = bare
            replaced.state.landmarks.replacedPlots = [.init(minX: spot.x - 10, minZ: spot.z - 10, maxX: spot.x + 10, maxZ: spot.z + 10)]
            replaced.target = .near
            replaced.addAirportBuildings(single, frame: frame, clearOf: [])
            XCTAssertEqual(Self.meshTriangles(replaced, target: .near), 0, "replacedPlots suppresses airport building")

            var kept = withLandmarks
            kept.state.landmarks.keptSpots.append(spot)
            kept.target = .near
            let base = Self.meshTriangles(kept, target: .near)
            kept.addAirportBuildings(single, frame: frame, clearOf: [])
            XCTAssertGreaterThan(Self.meshTriangles(kept, target: .near), base, "keptByLandmark preserves airport building")
        }
    }
}
