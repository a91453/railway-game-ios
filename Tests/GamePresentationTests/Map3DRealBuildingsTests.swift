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

    private static let base: Result<BaseMapTiles, Error> = Result {
        try BaseMapTiles(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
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
        let tiles = try Self.base.get()
        // Every area the app's folder lists, as the 3D map reads them.
        let areas = CityTileArea.areas(in: Self.city)
        XCTAssertEqual(areas.map(\.id), ["kaohsiung", "taichung"])
        XCTAssertTrue(CityTileArea.areas(in: Self.city.appendingPathComponent("none")).isEmpty)
        // A real-world game at Kaohsiung Station (the tiles' origin).
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 22.6394, longitudeDegrees: 120.3024))
        let world = GameWorld.newGame(anchor: anchor)
        let plain = Map3DScene(world: world, baseMap: tiles)
        let real = Map3DScene(world: world, baseMap: tiles, cityTiles: areas)
        func triangles(_ scene: Map3DScene) -> Int { scene.chunks.reduce(0) { $0 + $1.mesh.triangleCount } }
        // Real buildings in the middle of the map: a temple's ridge and
        // sheet-steel works among them. (They take the cells they stand
        // on from the city's own lots, which since decision 345 also fill
        // the room beside the streets, so they need not add triangles.)
        XCTAssertNotEqual(triangles(real), triangles(plain))
        let colors = Set(real.chunks.flatMap(\.mesh.vertices).map(\.color))
        XCTAssertTrue(colors.contains(Map3DLook.colour(Map3DPalette.templeRidge)))
        // Afar, the same buildings, simplified: fewer triangles than near.
        let middle = try XCTUnwrap(real.chunks.first { $0.column == 0 && $0.row == 0 })
        XCTAssertFalse(middle.far.isEmpty)
        XCTAssertLessThan(middle.far.triangleCount, middle.mesh.triangleCount - middle.baseIndexCount / 3)
        // The same every time.
        XCTAssertEqual(Map3DScene(world: world, baseMap: tiles, cityTiles: areas).chunks.map(\.mesh.vertices), real.chunks.map(\.mesh.vertices))
        // Nowhere near Taipei: nothing changes.
        let taipei = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        XCTAssertEqual(Map3DScene(world: taipei, baseMap: tiles, cityTiles: areas).chunks.map(\.mesh.vertices),
                       Map3DScene(world: taipei, baseMap: tiles).chunks.map(\.mesh.vertices))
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
}
