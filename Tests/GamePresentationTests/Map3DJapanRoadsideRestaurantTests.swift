import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1108: on a Japanese map, a real shop of one floor that the
/// studio's roadside restaurant fits is drawn near as it, and afar as a box
/// halfway up its roof.
final class Map3DJapanRoadsideRestaurantTests: XCTestCase {
    typealias Restaurant = Map3DJapanRoadsideRestaurant

    /// It decodes at the studio's size and triangles (its revision-2
    /// README): the body's middle at the origin, the sign tower to the
    /// west and the porch before the front; its colours its materials'
    /// indices, each a palette colour of its own.
    func testTheModelDecodes() throws {
        let model = try XCTUnwrap(Restaurant.model)
        XCTAssertEqual(model.triangleCount, 896)
        XCTAssertEqual(model.minimum.x, -15.60, accuracy: 0.02)
        XCTAssertEqual(model.maximum.x, 12.90, accuracy: 0.02)
        XCTAssertEqual(model.minimum.y, -11.08, accuracy: 0.02)
        XCTAssertEqual(model.maximum.y, 8.90, accuracy: 0.02)
        XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01)
        XCTAssertEqual(model.maximum.z, 11.60, accuracy: 0.02)
        XCTAssertEqual(Set(model.vertices.map(\.color)), Set(Restaurant.meshPalette.indices.map { UInt32($0) }), "every material used")
        XCTAssertEqual(Set(Restaurant.meshPalette).count, Restaurant.meshPalette.count)
    }

    /// Which real buildings it is drawn as: a shop of one floor whose
    /// outline nearly fills its box, within a fifth of the body.
    func testWhatItFits() {
        func fits(_ length: Float, _ width: Float, kind: Map3DScene.Builder.RealKind = .shophouse, storeys: Int = 1, single: Bool = true,
                  fill: Float = 1) -> Bool {
            Restaurant.fits(kind: kind, storeys: storeys, single: single, area: length * width * fill, length: length, width: width)
        }
        XCTAssertTrue(fits(24, 16))
        XCTAssertTrue(fits(20, 13.5))
        XCTAssertTrue(fits(28.5, 19))
        XCTAssertFalse(fits(18, 12), "a convenience store's size")
        XCTAssertFalse(fits(30, 16), "too long")
        XCTAssertFalse(fits(24, 20), "too deep")
        XCTAssertFalse(fits(24, 16, fill: 0.7), "an L")
        XCTAssertFalse(fits(24, 16, storeys: 2), "two floors")
        XCTAssertFalse(fits(24, 16, kind: .house), "a home")
        XCTAssertFalse(fits(24, 16, kind: .office))
        XCTAssertFalse(fits(24, 16, single: false), "parts")
    }

    /// Near, on Fukuoka's map, such a building is the restaurant (its
    /// tiled roof and sign tower); afar, a box ``farHeight`` high whatever
    /// its floors said. On Taiwan's map it stays the box it was.
    func testItIsDrawnOnJapansMapsAlone() throws {
        let japan = GameWorld.newOverseasGame(try FukuokaRailwaysTests.ground())
        let taiwan = try makeWorld(width: 40_960, height: 40_960)
        let rectangle = [Map3DPoint(0, 0, 0), Map3DPoint(24, 0, 0), Map3DPoint(24, 0, 16), Map3DPoint(0, 0, 16)]
        // The same outline with a corner more along one side: not drawn as an instanced box afar.
        let ragged = rectangle + [Map3DPoint(0, 0, 8)]
        func drawn(_ world: GameWorld, _ target: Map3DScene.Builder.Target, _ ring: [Map3DPoint]) -> Map3DMesh {
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            builder.target = target
            builder.addRealBuilding([[ring]], ground: 3, height: 3.2, storeys: 1, kind: .shophouse)
            let meshes = target == .far ? builder.farMeshes : builder.nearMeshes
            return meshes.values.reduce(into: Map3DMesh()) { $0.append($1) }
        }
        for ring in [rectangle, ragged] {
            let near = drawn(japan, .near, ring)
            let colours = Set(near.vertices.map(\.color))
            XCTAssertTrue(colours.contains(Map3DPalette.terracottaTile), "the tiled roof")
            XCTAssertTrue(colours.contains(Map3DPalette.signs[2]), "the sign")
            XCTAssertEqual(near.vertices.map(\.y).max() ?? .nan, 3 + 11.6, accuracy: 0.05, "the sign tower's top")
            // Its walls on its floor (a slope's foundation may reach below).
            XCTAssertEqual(near.vertices.filter { $0.color == Map3DPalette.houseWalls[4].color }.map(\.y).min() ?? .nan, 3, accuracy: 0.6)
            let middle = near.vertices.filter { $0.color == Map3DPalette.houseWalls[4].color }
            XCTAssertEqual((middle.map(\.x).min()! + middle.map(\.x).max()!) / 2, 12, accuracy: 0.6, "its body on the outline")
            XCTAssertEqual((middle.map(\.z).min()! + middle.map(\.z).max()!) / 2, 8, accuracy: 0.6, "its body on the outline")
            let taiwanNear = drawn(taiwan, .near, ring)
            XCTAssertFalse(taiwanNear.vertices.contains { $0.color == Map3DPalette.terracottaTile }, "Taiwan's")
            XCTAssertLessThan(taiwanNear.vertices.map(\.y).max() ?? .nan, 3 + 8, "Taiwan's box, no sign tower")
        }
        let far = drawn(japan, .far, ragged)
        XCTAssertEqual(far.vertices.map(\.y).max() ?? .nan, 3 + Restaurant.farHeight, accuracy: 0.001, "afar")
    }
}
