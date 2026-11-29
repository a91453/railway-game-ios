import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 901: Finland's houses and blocks of flats drawn near as the
/// studio's models, fitted to a building's outline within a fifth.
final class Map3DNordicHousesTests: XCTestCase {
    /// Every model decodes, stands on the ground, its body about the size
    /// its unit says and its colours its materials' indices.
    func testTheModelsDecode() throws {
        for unit in Map3DNordicHouses.Unit.allCases {
            let model = try XCTUnwrap(Map3DNordicHouses.models[unit], unit.rawValue)
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.35, unit.rawValue)
            XCTAssertGreaterThanOrEqual(model.maximum.x - model.minimum.x, unit.body.length - 0.05, unit.rawValue)
            XCTAssertLessThanOrEqual(model.maximum.x - model.minimum.x, unit.body.length + 4, unit.rawValue)
            XCTAssertTrue(model.vertices.allSatisfy { Int($0.color) < Map3DNordicHouses.Material.allCases.count }, unit.rawValue)
        }
    }

    /// Which model a building is drawn as: by kind, floors and roof, the
    /// nearest body within a fifth; none past that.
    func testTheUnitFitsTheOutline() {
        typealias U = Map3DNordicHouses
        XCTAssertEqual(U.unit(kind: .house, storeys: 1, pitched: true, length: 12, width: 7), .houseB)
        XCTAssertEqual(U.unit(kind: .house, storeys: 1, pitched: true, length: 9, width: 7.5), .houseA)
        XCTAssertEqual(U.unit(kind: .house, storeys: 2, pitched: true, length: 8.5, width: 8), .houseC)
        XCTAssertEqual(U.unit(kind: .flats, storeys: 3, pitched: false, length: 26, width: 12), .block3)
        XCTAssertEqual(U.unit(kind: .flats, storeys: 5, pitched: false, length: 30, width: 12), .block5)
        XCTAssertNil(U.unit(kind: .house, storeys: 1, pitched: false, length: 12, width: 7), "a flat-roofed house stays a box")
        XCTAssertNil(U.unit(kind: .house, storeys: 1, pitched: true, length: 20, width: 7), "too long")
        XCTAssertNil(U.unit(kind: .flats, storeys: 8, pitched: false, length: 30, width: 12), "too tall")
        XCTAssertNil(U.unit(kind: .office, storeys: 3, pitched: false, length: 24, width: 11))
    }

    /// The building's own wall and roof colours go on its wall and roof;
    /// a white wall's trim a step deeper so it shows.
    func testTheColoursAreTheBuildings() {
        let wall = Map3DNordic.houseWalls[0], roof = Map3DNordic.flatRoof
        let colours = Map3DNordicHouses.colours(wall: wall, roof: roof)
        XCTAssertEqual(colours.count, Map3DNordicHouses.Material.allCases.count)
        XCTAssertEqual(colours[Map3DNordicHouses.Material.wall.rawValue], wall)
        XCTAssertEqual(colours[Map3DNordicHouses.Material.roof.rawValue], roof)
        let white = Map3DNordic.houseWalls[3]
        XCTAssertEqual(Map3DNordicHouses.colours(wall: white, roof: roof)[Map3DNordicHouses.Material.trim.rawValue], Map3DNordic.trim)
    }

    /// Laid along a way, stretched, each face keeps its outward side and
    /// the model stays on its outline.
    func testAppendKeepsTheOutline() throws {
        let model = try XCTUnwrap(Map3DNordicHouses.models[.houseB])
        var mesh = Map3DMesh()
        let colours = Map3DNordicHouses.colours(wall: Map3DNordic.houseWalls[0], roof: Map3DNordic.flatRoof)
        mesh.appendNordic(model, at: Map3DPoint(100, 5, 50), forward: Map3DPoint(0, 0, 1), scale: (1.1, 0.9), colours: colours, backLeft: true)
        XCTAssertEqual(mesh.triangleCount, model.triangleCount)
        let bounds = try XCTUnwrap(mesh.bounds)
        XCTAssertEqual(bounds.min.y, 5 + model.minimum.z, accuracy: 0.01)
        XCTAssertEqual((bounds.max.z + bounds.min.z) / 2, 50, accuracy: 2.5, "along the way")
        XCTAssertGreaterThanOrEqual(bounds.max.z - bounds.min.z, 12 * 1.1 - 0.05)
    }

    /// NORDIC-FAR-HEIGHT (the height audit of 2026-11-29, O15b): a
    /// building drawn near as one of the models is, from afar, a box as
    /// high as that model's roof, whatever height its own floors gave it
    /// (the audit's: block5 6.0 m lower afar, houseC 2.6 m, houseA 1.4 m,
    /// block3 2.0 m higher), within half a metre; a house whose outline
    /// is no rectangle keeps its gable afar, its ridge the model's.
    func testAfarItsRoofIsAsHighAsNear() throws {
        typealias U = Map3DNordicHouses
        let world = GameWorld.newOverseasGame(try RovaniemiRailwaysTests.ground())
        // The ridges and flat roofs the studio gave them.
        let stated: [U.Unit: Float] = [.houseA: 6.8, .houseB: 5.2, .houseC: 8.0, .block3: 10, .block5: 16]
        let cases: [(unit: U.Unit, kind: Map3DScene.Builder.RealKind, storeys: Int, height: Float)] = [
            (.houseA, .house, 1, 5.4), (.houseA, .house, 2, 6.4), (.houseB, .house, 1, 5.4), (.houseC, .house, 2, 5.4),
            (.block3, .flats, 3, 9.6), (.block3, .flats, 4, 12), (.block5, .flats, 5, 10), (.block5, .house, 6, 19.2),
        ]
        for (unit, kind, storeys, height) in cases {
            let name = "\(unit.rawValue) of \(storeys) floors, \(height) m"
            let roof = try XCTUnwrap(U.roofTop[unit], name)
            XCTAssertEqual(roof, try XCTUnwrap(stated[unit]), accuracy: 0.5, name)
            let (length, width) = unit.body
            let rectangle = [Map3DPoint(0, 0, 0), Map3DPoint(length, 0, 0), Map3DPoint(length, 0, width), Map3DPoint(0, 0, width)]
            // The same outline with a corner more along one side: not drawn as an instanced box.
            let ragged = rectangle + [Map3DPoint(0, 0, width / 2)]
            for (ring, shape) in [(rectangle, "a rectangle"), (ragged, "five corners")] {
                func top(_ target: Map3DScene.Builder.Target, _ tall: Float) -> Float {
                    var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
                    builder.target = target
                    builder.addRealBuilding([[ring]], ground: 3, height: tall, storeys: storeys, kind: kind)
                    let meshes = target == .far ? builder.farMeshes : builder.nearMeshes
                    return meshes.values.reduce(into: Map3DMesh()) { $0.append($1) }.vertices.map(\.y).max() ?? .nan
                }
                let near = top(.near, height), far = top(.far, height)
                // Near, the model: its roof at its own height, a chimney or stair house at most 2.5 m over it.
                XCTAssertGreaterThanOrEqual(near, 3 + roof - 0.001, "\(name), \(shape)")
                XCTAssertLessThanOrEqual(near, 3 + roof + 2.5, "\(name), \(shape)")
                XCTAssertEqual(far, 3 + roof, accuracy: 0.5, "\(name), \(shape)")
                // And the same whatever height the map gave it.
                XCTAssertEqual(top(.far, height + 7), far, accuracy: 0.001, "\(name), \(shape)")
            }
        }
        // A building no model fits keeps the height its floors gave it.
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.target = .far
        let long = [Map3DPoint(0, 0, 0), Map3DPoint(60, 0, 0), Map3DPoint(60, 0, 12), Map3DPoint(0, 0, 12)]
        builder.addRealBuilding([[long]], ground: 3, height: 12, storeys: 4, kind: .flats)
        let other = builder.farMeshes.values.reduce(into: Map3DMesh()) { $0.append($1) }
        XCTAssertEqual(other.vertices.map(\.y).max() ?? .nan, 15, accuracy: 0.001)
    }
}
