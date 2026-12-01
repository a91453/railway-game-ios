import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 398's sequel: the player's department store, tower hotel and
/// amusement park are the studio's models (``Map3DEstateDepartmentStore``,
/// ``Map3DEstateHotelTower``, ``Map3DEstateAmusementPark``), in their
/// briefs' colour groups, from farther their far versions.
final class Map3DEstateStudioTests: XCTestCase {
    private typealias Store = Map3DEstateDepartmentStore
    private typealias Tower = Map3DEstateHotelTower
    private typealias Park = Map3DEstateAmusementPark

    /// Each decodes at the studio's size and triangles (its README's
    /// check), on the ground, its middle at its origin.
    func testTheModelsDecode() throws {
        let cases: [(Map3DModelPack.Model?, Map3DModelPack.Model?, near: Int, far: Int, size: (Float, Float, Float))] = [
            (Store.model(Store.name, group: 0), Store.model(Store.farName, group: 0), 2_226, 178, (44.65, 44.2, 38.0)),
            (Tower.model(Tower.name, group: 0), Tower.model(Tower.farName, group: 0), 1_184, 180, (29.0, 29.0, 48.5)),
            (Park.model(Park.name, group: 0), Park.model(Park.farName, group: 0), 6_040, 964, (92.54, 94.82, 50.0)),
        ]
        for (model, far, near, farCount, size) in cases {
            let model = try XCTUnwrap(model), far = try XCTUnwrap(far)
            XCTAssertEqual(model.triangleCount, near, model.name)
            XCTAssertEqual(far.triangleCount, farCount, far.name)
            XCTAssertEqual(model.maximum.x - model.minimum.x, size.0, accuracy: 0.6, model.name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, size.1, accuracy: 0.6, model.name)
            XCTAssertEqual(model.maximum.z, size.2, accuracy: 0.2, model.name)
            for m in [model, far] {
                XCTAssertEqual(m.minimum.z, 0, accuracy: 0.02, m.name)
                XCTAssertLessThanOrEqual(abs(m.maximum.x + m.minimum.x), 1.5, "\(m.name) in the middle")
                XCTAssertLessThanOrEqual(abs(m.maximum.y + m.minimum.y), 1.5, "\(m.name) in the middle")
            }
            // The far version stands for the model: the same footprint and height.
            XCTAssertEqual(far.maximum.z, model.maximum.z, accuracy: 1.0, far.name)
            XCTAssertEqual(far.maximum.x - far.minimum.x, model.maximum.x - model.minimum.x, accuracy: 1.0, far.name)
        }
    }

    /// Every colour is the palette's, the fixed materials the same in every
    /// group and the group's own different.
    func testTheColourGroups() throws {
        let cases: [(name: String, groups: Int, fixed: Range<Int>, own: Range<Int>, palette: (Int) -> [UInt32], model: (Int) -> Map3DModelPack.Model?)] = [
            (Store.name, 2, 2..<7, 0..<2, Store.meshPalette(group:), { Store.model(Store.name, group: $0) }),
            (Tower.name, 3, 3..<8, 0..<3, Tower.meshPalette(group:), { Tower.model(Tower.name, group: $0) }),
            (Park.name, 2, 0..<10, 10..<13, Park.meshPalette(group:), { Park.model(Park.name, group: $0) }),
        ]
        for c in cases {
            var seen: [[UInt32]] = []
            for group in 0..<c.groups {
                let palette = c.palette(group)
                XCTAssertEqual(Array(palette[c.fixed]), Array(c.palette(0)[c.fixed]), "\(c.name) \(group)")
                let model = try XCTUnwrap(c.model(group))
                let colours = Set(model.vertices.map(\.color))
                XCTAssertTrue(colours.isSubset(of: Set(palette)), "\(c.name) \(group)")
                XCTAssertTrue(colours.isSuperset(of: Set(palette[c.own])), "\(c.name) \(group): its own colours drawn")
                XCTAssertFalse(seen.contains(Array(palette[c.own])), "\(c.name) \(group) differs")
                seen.append(Array(palette[c.own]))
            }
        }
        // The store's first look white with the darker bands (assets-2 #397), the second pale grey.
        XCTAssertEqual(Store.meshPalette(group: 0)[0...1], [Map3DPalette.tileWhite, Map3DPalette.cityConcreteWalls[5]])
        XCTAssertEqual(Store.meshPalette(group: 1)[0], Map3DPalette.concreteWalls[0])
    }

    /// The layouts: the store's two looks the studio's, the hotel's first
    /// and the park; the hotel's resort and inn the kit's, their roofs
    /// still the building's. Each studio one inside its plot, its front
    /// (−y) to the layout's (+x), on its pad.
    func testTheLayouts() throws {
        let layouts = Map3DScene.Builder.placedKitLayouts
        let stores = try XCTUnwrap(layouts[.departmentStore]), hotels = try XCTUnwrap(layouts[.hotel])
        let parks = try XCTUnwrap(layouts[.amusementPark])
        XCTAssertEqual(parks.map(\.variants.count), [2])
        XCTAssertEqual(stores.map(\.variants.count), [1, 1])
        XCTAssertEqual(hotels.map(\.variants.count), [3, 0, 1])
        XCTAssertEqual(hotels.map(\.recolours), [false, true, false])
        for (kind, layout) in [(PlacedBuildingKind.departmentStore, stores[0]), (.departmentStore, stores[1]), (.hotel, hotels[0]), (.hotel, hotels[2]), (.amusementPark, parks[0])] {
            XCTAssertFalse(layout.recolours, "\(kind)")
            let half = Float(Double(kind.side) / Map3DScene.Builder.metre) / 2
            for variant in layout.variants {
                for mesh in [variant.mesh, variant.far] {
                    let bounds = try XCTUnwrap(mesh.bounds)
                    for value in [bounds.min.x, bounds.min.z, -bounds.max.x, -bounds.max.z] {
                        XCTAssertGreaterThanOrEqual(value, -half, "\(kind) inside its plot")
                    }
                    XCTAssertEqual(bounds.min.y, 0, accuracy: 0.02, "\(kind) on its pad")
                }
            }
            XCTAssertEqual(layout.mesh.vertices.count, layout.variants[0].mesh.vertices.count, "\(kind): the first group is its mesh")
        }
        // The store's front, its glass entrance and canopy, at +x.
        let glass = stores[0].mesh.vertices.filter { $0.color == Map3DPalette.glazing && $0.y < 5 }
        let front = glass.filter { $0.x > 0 }.count
        XCTAssertGreaterThan(front, glass.count - front, "the store's entrance at its front")
        // The park's gate at its front, its wheel, the top, at the back.
        let top = try XCTUnwrap(parks[0].mesh.vertices.max { $0.y < $1.y })
        XCTAssertLessThan(top.x, -10, "the park's wheel at its back")
    }

    /// Laid on the map, a hotel in the building's colour group by its
    /// number, close up the model and from farther its far version, not
    /// the boxes.
    func testDrawnByTheBuildingsNumber() throws {
        var world = try makeWorld(width: 40_960, height: 40_960, balance: 1_000_000_000)
        let hotels = try [8_192, 20_480, 32_768].map { try world.placeBuilding(.hotel, at: PlanPoint(x: $0, y: 8_192)) }
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var walls: [UInt32] = []
        for hotel in hotels {
            var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
            let point = builder.point(x: Double(hotel.centre.x), y: Double(hotel.centre.y), height: 0)
            XCTAssertTrue(builder.addPlacedKitBuilding(hotel, base: point, side: 30))
            let group = hotel.id.rawValue % 3
            let close = builder.closeMeshes.values.reduce(0) { $0 + $1.triangleCount }
            let far = builder.farMeshes.values.reduce(0) { $0 + $1.triangleCount }
            XCTAssertEqual(close, 1_184)
            XCTAssertEqual(far, 180)
            XCTAssertEqual(builder.standInMeshes.values.reduce(0) { $0 + $1.triangleCount }, 180)
            let colours = Set(builder.closeMeshes.values.flatMap { $0.vertices.map(\.color) })
            XCTAssertTrue(colours.contains(Tower.groups[group][0]), "hotel \(hotel.id.rawValue) in group \(group)")
            walls.append(Tower.groups[group][0])
        }
        XCTAssertEqual(Set(walls).count, 3, "three hotels side by side, three colours")
    }

    /// The studio's six day-work and night-leisure company buildings decode
    /// at their READMEs' sizes and triangle counts, grounded and centred,
    /// with matching far footprints and palette-only colours.
    func testCompanyBuildingsSixModelsDecode() throws {
        typealias Day = Map3DEstateDayWork
        typealias Night = Map3DEstateNightLeisure
        let cases: [(Map3DModelPack.Model?, Map3DModelPack.Model?, near: Int, far: Int, size: (Float, Float, Float), palette: [UInt32], signature: [UInt32])] = [
            (Day.model(Day.morningMarketName), Day.model(Day.morningMarketFarName), 768, 372, (32.0, 24.0, 10.5), Day.meshPalette,
             [Map3DPalette.hallRoofs[1], Map3DPalette.trainRed, Map3DPalette.gold]),
            (Day.model(Day.glassOfficeName), Day.model(Day.glassOfficeFarName), 1_968, 760, (26.0, 24.0, 44.0), Day.meshPalette,
             [Map3DPalette.officeWalls[0], Map3DPalette.officeWalls[2], Map3DPalette.playerRim]),
            (Day.model(Day.leisureFarmName), Day.model(Day.leisureFarmFarName), 2_006, 746, (34.0, 28.0, 13.6), Day.meshPalette,
             [Map3DPalette.farm, Map3DPalette.redBrick, Map3DPalette.timber]),
            (Night.model(Night.nightTheaterName), Night.model(Night.nightTheaterFarName), 1_120, 448, (30.0, 28.0, 18.5), Night.meshPalette,
             [Map3DPalette.terrazzo, Map3DPalette.gold, Map3DPalette.arcade]),
            (Night.model(Night.sportsArenaName), Night.model(Night.sportsArenaFarName), 1_668, 788, (42.0, 36.0, 18.0), Night.meshPalette,
             [Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.canopy]),
            (Night.model(Night.onsenRyokanName), Night.model(Night.onsenRyokanFarName), 1_636, 784, (32.0, 26.0, 14.8), Night.meshPalette,
             [Map3DPalette.water, Map3DPalette.timber, Map3DPalette.arcade]),
        ]
        for (model, far, near, farCount, size, palette, signature) in cases {
            let model = try XCTUnwrap(model), far = try XCTUnwrap(far)
            XCTAssertEqual(model.triangleCount, near, model.name)
            XCTAssertEqual(far.triangleCount, farCount, far.name)
            XCTAssertEqual(model.maximum.x - model.minimum.x, size.0, accuracy: 0.5, model.name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, size.1, accuracy: 0.5, model.name)
            XCTAssertEqual(model.maximum.z, size.2, accuracy: 0.2, model.name)
            for m in [model, far] {
                XCTAssertEqual(m.minimum.z, 0, accuracy: 0.02, m.name)
                XCTAssertLessThanOrEqual(abs(m.maximum.x + m.minimum.x), 0.1, "\(m.name) centred x")
                XCTAssertLessThanOrEqual(abs(m.maximum.y + m.minimum.y), 0.1, "\(m.name) centred y")
                let colours = Set(m.vertices.map(\.color))
                XCTAssertTrue(colours.isSubset(of: Set(palette)), "\(m.name) palette only")
                XCTAssertTrue(colours.isSuperset(of: Set(signature)), "\(m.name) signature colours")
            }
            XCTAssertEqual(far.maximum.z, model.maximum.z, accuracy: 0.5, far.name)
            XCTAssertEqual(far.maximum.x - far.minimum.x, model.maximum.x - model.minimum.x, accuracy: 0.5, far.name)
        }
    }

    /// Hotel look 2 (hot-spring inn) draws the studio's onsen ryokan close
    /// up and its far version from farther, with the open-air bath water.
    func testOnsenRyokanOnHotelLook2() throws {
        var world = try makeWorld(width: 40_960, height: 40_960, balance: 1_000_000_000)
        let onsen = try world.placeBuilding(.hotel, at: PlanPoint(x: 20_480, y: 20_480), look: 2)
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        let point = builder.point(x: Double(onsen.centre.x), y: Double(onsen.centre.y), height: 0)
        XCTAssertTrue(builder.addPlacedKitBuilding(onsen, base: point, side: 32))
        let close = builder.closeMeshes.values.reduce(0) { $0 + $1.triangleCount }
        let far = builder.farMeshes.values.reduce(0) { $0 + $1.triangleCount }
        let standIn = builder.standInMeshes.values.reduce(0) { $0 + $1.triangleCount }
        XCTAssertEqual(close, 1_636)
        XCTAssertEqual(far, 784)
        XCTAssertEqual(standIn, 784)
        let colours = Set(builder.closeMeshes.values.flatMap { $0.vertices.map(\.color) })
        XCTAssertTrue(colours.contains(Map3DPalette.water), "onsen ryokan open-air bath water")
    }
}
