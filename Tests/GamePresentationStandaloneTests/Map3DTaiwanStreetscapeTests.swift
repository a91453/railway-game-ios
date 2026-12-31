import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2000: Taiwan's streets closer to the real ones: shops only on
/// the walls that look onto a street, in units of three widths with plain
/// awnings, lit, dim or shuttered beside a dark doorway; walls mostly of
/// pale tile, red brick one in eleven; trees and shrubs in three sizes.
final class Map3DTaiwanStreetscapeTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder

    /// A seeded number as the scene's are.
    private func number(_ index: Int, salt: Int32 = 0) -> Float { map3DRandom(Int32(index), Int32(index &* 7 &+ 3), salt: salt) }

    private func builder(_ target: Builder.Target, streets: Set<Map3DScene.ChunkKey>?, facades: Bool = true) -> Builder {
        let world = GameWorld.newGame()
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.target = target
        builder.state.facades.buildsFacades = facades
        builder.state.facades.facadeStreets = streets
        return builder
    }

    /// The 4 m street cells of a road along z = 16…22 m.
    private let street: Set<Map3DScene.ChunkKey> = {
        var cells = Set<Map3DScene.ChunkKey>()
        for row in 4...5 { for column in -10...500 { cells.insert(Map3DScene.ChunkKey(column: column, row: row)) } }
        return cells
    }()

    /// The building from (`x`, 0) to (`x` + `width`, 14), its front on the
    /// street along z = 14 m.
    private func ring(_ x: Float, width: Float = 8) -> [Map3DPoint] {
        [Map3DPoint(x, 0, 0), Map3DPoint(x + width, 0, 0), Map3DPoint(x + width, 0, 14), Map3DPoint(x, 0, 14)]
    }

    // MARK: Walls

    /// Red brick is 8–10% of the homes' weights and pale tile 85–90%, and
    /// so are the walls picked for 20,000 places; no hall is brick more
    /// often. Every colour is one the palette already had.
    func testTheWallsSharesAreTaiwans() {
        for (name, walls) in [("homes", Map3DTaiwanWalls.homes), ("halls", Map3DTaiwanWalls.halls)] {
            let total = walls.reduce(0) { $0 + $1.weight }
            let brick = walls.filter { $0.family == .redBrick }.reduce(0) { $0 + $1.weight } / total
            XCTAssertTrue((0.08...0.10).contains(brick), "\(name): \(brick)")
            let families = Dictionary(walls.map { ($0.color, $0.family) }) { first, _ in first }
            XCTAssertEqual(families.count, walls.count, "\(name): each colour once")
            var count: [Map3DTaiwanWalls.Family: Int] = [:]
            for index in 0..<20_000 { count[families[Map3DTaiwanWalls.pick(walls, number(index, salt: 7))] ?? .tinted, default: 0] += 1 }
            XCTAssertEqual(Float(count[.redBrick] ?? 0) / 20_000, brick, accuracy: 0.01, name)
            if name == "homes" { XCTAssertTrue((0.85...0.90).contains(Float(count[.paleTile] ?? 0) / 20_000), "\(count)") }
        }
        let known = Set(Map3DPalette.houseWalls.map(\.color) + Map3DPalette.cityConcreteWalls + [Map3DPalette.redBrick])
        XCTAssertTrue(Map3DTaiwanWalls.homes.allSatisfy { known.contains($0.color) })
        XCTAssertEqual(Map3DTaiwanWalls.pick(Map3DTaiwanWalls.homes, 0), Map3DTaiwanWalls.homes[0].color)
        XCTAssertEqual(Map3DTaiwanWalls.pick(Map3DTaiwanWalls.homes, 1), Map3DTaiwanWalls.homes[9].color)
    }

    /// Near and far, on every side, a building's walls are the one colour.
    func testNearAndFarShareTheWallsColour() {
        let windows: [Map3DSurface?] = [.homeWindows, .homeBalcony, .hkWindows, .flatBalconies]
        func walls(_ target: Builder.Target, _ x: Float) -> Set<UInt32> {
            var builder = builder(target, streets: target == .near ? street : nil)
            // Five corners: afar its own outline, not a box.
            builder.addRealBuilding([[ring(x) + [Map3DPoint(x - 2, 0, 7)]]], ground: 0, height: 14.2, storeys: 4, kind: .shophouse)
            var colours = Set<UInt32>()
            for chunk in builder.chunks() {
                for vertex in (target == .near ? chunk.mesh : chunk.far).vertices where windows.contains(vertex.surface) {
                    colours.insert(vertex.color)
                }
            }
            return colours
        }
        for x in stride(from: Float(20), to: 400, by: 40) {
            let near = walls(.near, x)
            XCTAssertEqual(near.count, 1, "at \(x)")
            XCTAssertEqual(walls(.far, x), near, "at \(x)")
        }
    }

    /// A wall of coloured tiles has windows that leave it its colour (no
    /// more than 0.6 of a mirror, over which the walls are drawn in the
    /// glass's pale blue); only the grey ones keep the painted grilles.
    /// Materials and floors stay, and other maps' windows do.
    func testTheWindowsLeaveTheTilesTheirColour() {
        for wall in Map3DTaiwanWalls.homes {
            for surface in [Map3DSurface.homeWindows, .homeBalcony, .flatWindows, .flatBlinds] {
                let paint = Map3DPaint.bays(surface, bay: 6, floors: 4).on(.mosaicTile)
                let own = Builder.homeWindows(paint, wall: wall.color, on: .taiwan)
                if Map3DTaiwanWalls.coolWalls.contains(wall.color) {
                    XCTAssertEqual(own, paint)
                } else {
                    XCTAssertLessThanOrEqual(Map3DReflection.glass(own.surface).share, 0.6)
                }
                XCTAssertEqual(own.detail, .mosaicTile)
                guard case .bays(_, 4) = own.fit else { XCTFail("\(own)"); continue }
                XCTAssertEqual(Builder.homeWindows(paint, wall: wall.color, on: .japan), paint)
            }
        }
        let cool = Map3DTaiwanWalls.homes.filter { Map3DTaiwanWalls.coolWalls.contains($0.color) }
        XCTAssertEqual(cool.count, Map3DTaiwanWalls.coolWalls.count)
        XCTAssertLessThanOrEqual(cool.reduce(0) { $0 + $1.weight }, 15)
    }

    // MARK: Shops

    /// A home whose use the data does not tell stands over a shop on most
    /// of a main street and little of a lane; never one of one floor, nor
    /// with no street by it.
    func testHomesOnMainStreetsStandOverShops() {
        func open(_ main: Set<Map3DScene.ChunkKey>?, streets: Set<Map3DScene.ChunkKey>?, storeys: Int = 4) -> Float {
            var builder = builder(.near, streets: streets)
            builder.state.facades.mainStreets = main
            let outline = ring(40), centre = Map3DPoint(44, 0, 7)
            return Float((0..<1_000).filter { builder.opensShop(outline, centre: centre, storeys: storeys, share: Float($0) / 1_000) }.count) / 1_000
        }
        XCTAssertEqual(open(street, streets: street), Map3DRealFacade.mainStreetShopShare, accuracy: 0.002)
        XCTAssertEqual(open([], streets: street), Map3DRealFacade.laneShopShare, accuracy: 0.002)
        XCTAssertEqual(open(street, streets: street, storeys: 1), 0)
        XCTAssertEqual(open(street, streets: []), 0)
        XCTAssertEqual(open(nil, streets: street), 0)
        for kind in [Map3DBaseMap.RoadKind.tertiary, .secondary, .primary, .trunk] {
            XCTAssertTrue(Builder.isMainStreet((kind, false)), "\(kind)")
            XCTAssertFalse(Builder.isMainStreet((kind, true)), "\(kind): a link road")
        }
        XCTAssertFalse(Builder.isMainStreet((.motorway, false)))
    }

    /// The ground floor's shops are on the wall that looks onto the street
    /// alone, whether the street fronts are built or not; with no street
    /// by it a building has none. A map with no streets worked out (built
    /// simplified) keeps them all round.
    func testShopsAreOnTheStreetWallAlone() {
        let shops = Set(Map3DSurface.shops + [.shutter])
        func shopfronts(_ streets: Set<Map3DScene.ChunkKey>?, _ kind: Builder.RealKind, x: Float, facades: Bool = true) -> [Map3DVertex] {
            var builder = builder(.near, streets: streets, facades: facades)
            builder.addRealBuilding([[ring(x)]], ground: 0, height: 14.2, storeys: 4, kind: kind)
            return builder.chunks().flatMap(\.mesh.vertices).filter { vertex in vertex.surface.map(shops.contains) ?? false }
        }
        for kind in [Builder.RealKind.shophouse, .flats, .office] {
            var found = 0
            for x in stride(from: Float(0), to: 480, by: 40) {
                let front = shopfronts(street, kind, x: x)
                found += front.count
                XCTAssertTrue(front.allSatisfy { abs($0.z - 14) < 0.001 }, "\(kind) at \(x)")
                XCTAssertEqual(shopfronts(street, kind, x: x, facades: false).count, front.count)
                XCTAssertTrue(shopfronts([], kind, x: x).isEmpty, "\(kind) at \(x): on a back lane")
                XCTAssertEqual(shopfronts(nil, kind, x: x).count, front.count * 4, "\(kind) at \(x)")
            }
            XCTAssertGreaterThan(found, 0, "\(kind)")
        }
    }

    /// Shops of three widths side by side fill a wall from end to end, each
    /// near its own width; the same numbers, the same shops.
    func testShopsAreOfThreeWidths() {
        for fine in [false, true] {
            var ratios = Set<Int>()
            for seed in 0..<200 {
                for length in [Float(3), 6.5, 11, 24, 52] {
                    let units = Map3DRealFacade.shopUnits(along: length, fine: fine) { number(seed, salt: Int32($0)) }
                    XCTAssertEqual(units, Map3DRealFacade.shopUnits(along: length, fine: fine) { number(seed, salt: Int32($0)) })
                    XCTAssertEqual(units.first?.start, 0)
                    XCTAssertEqual(units.last.map { $0.start + $0.width } ?? 0, length, accuracy: 0.01)
                    for (one, next) in zip(units, units.dropFirst()) { XCTAssertEqual(one.start + one.width, next.start, accuracy: 0.001) }
                    XCTAssertTrue(units.allSatisfy { $0.width >= 2 && $0.width <= 12 }, "\(length) m: \(units)")
                    if length == 52 { for unit in units { ratios.insert(Int((unit.width / (units.map(\.width).min() ?? 1) * 10).rounded())) } }
                }
            }
            XCTAssertGreaterThanOrEqual(ratios.count, 3, "fine \(fine)")
        }
        XCTAssertEqual(Map3DRealFacade.shopUnits(along: 400, fine: false) { _ in 0.5 }.count, Map3DRealFacade.mostBays)
    }

    /// An awning is one of five plain colours the palette has, red and
    /// green the most; half the shops are bright, some dim, some shut.
    func testAwningsAndShopsVary() {
        var colours: [UInt32: Int] = [:], states: [Map3DRealFacade.ShopState: Int] = [:]
        for index in 0..<20_000 {
            colours[Map3DRealFacade.awning(number(index)), default: 0] += 1
            states[Map3DRealFacade.ShopState.pick(number(index, salt: 1)), default: 0] += 1
        }
        XCTAssertEqual(Set(colours.keys), Set(Map3DRealFacade.awnings.map(\.color)))
        XCTAssertEqual(colours.count, 5)
        for awning in Map3DRealFacade.awnings {
            XCTAssertEqual(Float(colours[awning.color] ?? 0) / 20_000, awning.weight / 100, accuracy: 0.015)
        }
        XCTAssertEqual(Float(states[.bright] ?? 0) / 20_000, 0.50, accuracy: 0.015)
        XCTAssertEqual(Float(states[.dim] ?? 0) / 20_000, 0.28, accuracy: 0.015)
        XCTAssertEqual(Float(states[.shuttered] ?? 0) / 20_000, 0.22, accuracy: 0.015)
    }

    /// A shop's doorway is on the wall, dark, beside its window, which
    /// stands out of it; no two panels lie in one place; a dim shop has a
    /// small lamp, a shut one none; its awning hangs over head height and
    /// no farther out than the longest blade sign.
    func testAShopHasADoorwayBesideItsWindow() throws {
        let foot = Map3DPoint(0, 0, 0), along = Map3DPoint(1, 0, 0), out = Map3DPoint(0, 0, 1)
        let awning = Map3DRealFacade.awnings[0].color
        func shop(_ state: Map3DRealFacade.ShopState, bay: Float = 5, height: Float = 3.8, atEnd: Bool = true, awning: UInt32? = nil) -> Map3DMesh {
            var mesh = Map3DMesh()
            Builder.addShopfront(&mesh, foot: foot, along: along, out: out, bay: bay, street: Builder.FrontStreetLevel(arcade: true, shops: true, height: height),
                                 board: Map3DPalette.tileWhite, state: state, look: 0.3, doorAtEnd: atEnd, awning: awning)
            return mesh
        }
        func width(_ vertices: [Map3DVertex]) -> Float { (vertices.map(\.x).max() ?? 0) - (vertices.map(\.x).min() ?? 0) }
        for bay: Float in [3.1, 3.8, 5, 7.6] {
            for atEnd in [true, false] {
                let mesh = shop(.bright, bay: bay, atEnd: atEnd)
                XCTAssertLessThanOrEqual(mesh.triangleCount, 20)
                let door = mesh.vertices.filter { $0.color == Map3DRealFacade.doorway }, window = mesh.vertices.filter { $0.color == Map3DRealFacade.shopInterior }
                XCTAssertEqual(door.count, 4)
                XCTAssertEqual(width(door), Map3DRealFacade.doorWidth, accuracy: 0.001)
                XCTAssertGreaterThanOrEqual(width(window), Map3DRealFacade.leastWindow - 0.001)
                XCTAssertTrue(door.allSatisfy { abs($0.z - 0.03) < 0.001 && abs($0.x) <= bay / 2 })
                XCTAssertTrue(window.allSatisfy { abs($0.z - Map3DRealFacade.windowOut) < 0.001 && abs($0.x) <= bay / 2 })
                // Side by side, at the end asked for.
                let (left, right) = atEnd ? (window, door) : (door, window)
                XCTAssertEqual(try XCTUnwrap(left.map(\.x).max()), try XCTUnwrap(right.map(\.x).min()), accuracy: 0.001)
            }
        }
        func light(_ mesh: Map3DMesh) -> [Map3DVertex] { mesh.vertices.filter { $0.layer == Map3DVertex.glowing } }
        XCTAssertEqual(light(shop(.shuttered)).count, 0)
        XCTAssertTrue(light(shop(.bright)).allSatisfy { $0.color == Map3DRealFacade.shopLight })
        XCTAssertEqual(width(light(shop(.dim))), width(light(shop(.bright))) * 0.3, accuracy: 0.001)
        // The awning.
        let covered = shop(.shuttered, awning: awning), cloth = covered.vertices.filter { $0.color == awning || $0.color == Map3DColor.shaded(awning, 0.86) }
        XCTAssertEqual(covered.triangleCount - shop(.shuttered).triangleCount, 4)
        XCTAssertEqual(cloth.count, 8)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(cloth.map(\.y).min()), Map3DRealFacade.awningHeadroom)
        XCTAssertLessThanOrEqual(try XCTUnwrap(cloth.map(\.z).max()), 1.4 + 0.001)
        XCTAssertEqual(shop(.bright, height: 3.2, awning: awning).triangleCount, shop(.bright, height: 3.2).triangleCount, "too low for one")
        XCTAssertTrue(shop(.bright, height: 2.4).isEmpty)
    }

    /// A street of them has awnings of several colours, every state of
    /// shop, and is the same built again.
    func testAStreetOfShopsVaries() {
        func built() -> Map3DMesh {
            var builder = builder(.near, streets: street), mesh = Map3DMesh()
            for index in 0..<12 { builder.addRealBuilding([[ring(Float(index) * 40, width: 30)]], ground: 0, height: 25, storeys: 7, kind: .flats) }
            // As built: a scene's chunks hold paler colours (``Map3DLook``).
            for key in builder.state.facades.facadeParts.keys.sorted(by: { ($0.column, $0.row) < ($1.column, $1.row) }) {
                for part in builder.state.facades.facadeParts[key] ?? [] { mesh.append(part.mesh) }
            }
            return mesh
        }
        let mesh = built(), colours = Set(mesh.vertices.map(\.color))
        XCTAssertGreaterThanOrEqual(Map3DRealFacade.awnings.filter { colours.contains($0.color) }.count, 3)
        XCTAssertTrue(colours.contains(Map3DRealFacade.shutterGrey))
        XCTAssertTrue(colours.contains(Map3DRealFacade.doorway))
        let again = built()
        XCTAssertEqual(again.indices, mesh.indices)
        XCTAssertEqual(again.vertices.map { [$0.x.bitPattern, $0.y.bitPattern, $0.z.bitPattern, $0.color] },
                       mesh.vertices.map { [$0.x.bitPattern, $0.y.bitPattern, $0.z.bitPattern, $0.color] })
    }

    // MARK: Trees

    /// Trees stand in three sizes, 12% young, 63% grown, 25% old, shrubs
    /// 25, 55 and 20%, with nothing between the sizes; the same number the
    /// same size; elsewhere than Taiwan the sizes they had.
    func testTreesAndShrubsStandInThreeSizes() {
        for (sizes, shares) in [(Map3DNatureTrees.treeSizes, [Float(0.12), 0.63, 0.25]), (Map3DNatureTrees.shrubSizes, [0.25, 0.55, 0.20])] {
            XCTAssertEqual(sizes.map(\.share), shares)
            XCTAssertEqual(sizes.reduce(0) { $0 + $1.share }, 1, accuracy: 1e-5)
            for (small, large) in zip(sizes, sizes.dropFirst()) { XCTAssertGreaterThan(large.scale.lowerBound - small.scale.upperBound, 0.14) }
            var counts = [0, 0, 0]
            for index in 0..<20_000 {
                let share = number(index, salt: 72), scale = Map3DNatureTrees.scale(share, of: sizes)
                XCTAssertEqual(scale, Map3DNatureTrees.scale(share, of: sizes))
                guard let at = sizes.firstIndex(where: { $0.scale.lowerBound - 1e-4 <= scale && scale <= $0.scale.upperBound + 1e-4 }) else {
                    XCTFail("\(scale) is no size")
                    continue
                }
                counts[at] += 1
            }
            for (count, share) in zip(counts, shares) { XCTAssertEqual(Float(count) / 20_000, share, accuracy: 0.015) }
            XCTAssertEqual(Map3DNatureTrees.scale(0, of: sizes), sizes[0].scale.lowerBound)
            XCTAssertEqual(Map3DNatureTrees.scale(1, of: sizes), sizes[2].scale.upperBound, accuracy: 1e-4)
        }
        XCTAssertTrue(Map3DNatureTrees.sizesTrees(.taiwan))
        for streets in [Map3DStreetRegion.hongKong, .japan, .finland] {
            XCTAssertFalse(Map3DNatureTrees.sizesTrees(Map3DRegionLook(streets: streets, buildings: .taiwan, snow: false, gauge: Map3DTrackGauge.cape)))
        }
        XCTAssertEqual(Map3DNatureTrees.treeScale(0.9, sized: false, else: 1.11), 1.11)
        XCTAssertEqual(Map3DNatureTrees.shrubScale(0.9, sized: false, else: 1.12), 1.12)
        XCTAssertEqual(Map3DNatureTrees.treeScale(0, sized: true, times: 1.25, else: 9), 0.625, accuracy: 1e-5)
    }
}
