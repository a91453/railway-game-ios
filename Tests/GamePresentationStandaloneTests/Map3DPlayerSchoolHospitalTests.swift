import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 963: the player's primary school and hospital are the
/// studio's models, in the brief's colours, laid on their plots as its
/// §11 set them.
final class Map3DPlayerSchoolHospitalTests: XCTestCase {
    typealias Studio = Map3DPlayerSchoolHospital

    /// All three decode at the studio's size and triangles (its
    /// revision-7 README's check), each its middle at its origin.
    func testTheModelsDecode() throws {
        let sizes: [(String, Int, Float, Float, Float)] = [
            (Studio.schoolName, 1_344, 32.40, 14.80, 11.40),
            (Studio.gymName, 492, 16.40, 24.00, 10.50),
            (Studio.hospitalName, 1_304, 26.40, 21.60, 14.00),
        ]
        for (name, triangles, across, deep, high) in sizes {
            let model = try XCTUnwrap(Studio.model(name), name)
            XCTAssertEqual(model.triangleCount, triangles, name)
            XCTAssertEqual(model.maximum.x - model.minimum.x, across, accuracy: 0.03, name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, deep, accuracy: 0.03, name)
            XCTAssertEqual(model.maximum.z, high, accuracy: 0.03, name)
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, name)
            XCTAssertEqual(model.maximum.x + model.minimum.x, 0, accuracy: 0.03, name)
            XCTAssertEqual(model.maximum.y + model.minimum.y, 0, accuracy: 0.03, name)
        }
    }

    /// Every colour is the palette's (the brief's §8), eleven materials
    /// eleven colours, the hospital has its blue sign and the school its
    /// tiled roof (r7).
    func testTheirColoursAreThePalettes() throws {
        let palette = Set(Studio.meshPalette)
        XCTAssertEqual(palette.count, Studio.meshPalette.count)
        for name in [Studio.schoolName, Studio.gymName, Studio.hospitalName] {
            let model = try XCTUnwrap(Studio.model(name))
            XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: palette), name)
        }
        let hospital = try XCTUnwrap(Studio.model(Studio.hospitalName))
        XCTAssertTrue(hospital.vertices.contains { $0.color == Map3DPalette.canopy }, "the sign's blue")
        let gym = try XCTUnwrap(Studio.model(Studio.gymName))
        XCTAssertTrue(gym.vertices.contains { $0.color == Map3DPalette.gymGreen }, "the gym's green roof")
        let school = try XCTUnwrap(Studio.model(Studio.schoolName))
        XCTAssertTrue(school.vertices.contains { $0.color == Map3DPalette.terracottaTile }, "the school's tiled roof")
    }

    /// The first school and the first hospital are the studio's; the
    /// kindergarten stays as it was; the second hospital's clinic is the
    /// studio's too (decision 1173), its day-care wing the Wave B3-B civic
    /// kit's (decision 1669, using `paneSky` windows).
    func testTheFirstLooksAreTheStudios() throws {
        for (kind, colour) in [(PlacedBuildingKind.school, Map3DPalette.schoolWalls), (.hospital, Map3DPalette.canopy)] {
            let layouts = try XCTUnwrap(Map3DScene.Builder.placedKitLayouts[kind])
            XCTAssertEqual(layouts.count, kind.looks)
            XCTAssertTrue(layouts[0].mesh.vertices.contains { $0.color == Map3DDepotFacilities.glass }, "\(kind): the studio's windows")
            XCTAssertTrue(layouts[0].mesh.vertices.contains { $0.color == colour }, "\(kind)")
        }
        let clinic = try XCTUnwrap(Map3DScene.Builder.placedKitLayouts[.hospital]?[1])
        XCTAssertTrue(clinic.mesh.vertices.contains { $0.color == Map3DPalette.gymGreen }, "the studio's clinic, its teal belts")
        XCTAssertTrue(clinic.mesh.vertices.contains { $0.color == Map3DPalette.paneSky }, "the day-care wing is the civic kit's")
    }

    /// Laid on its plot, each layout keeps inside the plot, and no two
    /// of its tall things (what is drawn from farther as boxes) overlap.
    func testTheyFitTheirPlots() throws {
        for kind in [PlacedBuildingKind.school, .hospital] {
            // 3,072 world units are a school's 46 m.
            let half = Float(kind.side) * 46 / 3_072 / 2
            let layout = try XCTUnwrap(Map3DScene.Builder.placedKitLayouts[kind]?.first)
            let bounds = try XCTUnwrap(layout.mesh.bounds)
            for value in [bounds.min.x, bounds.min.z] { XCTAssertGreaterThanOrEqual(value, -half, "\(kind)") }
            for value in [bounds.max.x, bounds.max.z] { XCTAssertLessThanOrEqual(value, half, "\(kind)") }
            XCTAssertEqual(layout.boxes.filter { $0.height > 9 }.count, kind == .school ? 2 : 1, "\(kind): the school and its gym, or the hospital")
            for (i, a) in layout.boxes.enumerated() {
                for b in layout.boxes[(i + 1)...] {
                    let apart = abs(a.centre.x - b.centre.x) >= (a.length + b.length) / 2 - 0.05
                        || abs(a.centre.z - b.centre.z) >= (a.width + b.width) / 2 - 0.05
                    XCTAssertTrue(apart, "\(kind): \(a) and \(b) overlap")
                }
            }
        }
    }

    /// Each faces the street (+x): the school's classroom bar, its tiled
    /// roof, at the front, its gym at the back; the hospital's ward block
    /// set back on its podium, more of the brown terrace behind it.
    func testTheyFaceTheStreet() throws {
        func meanX(_ kind: PlacedBuildingKind, _ colour: UInt32) throws -> Float {
            let layout = try XCTUnwrap(Map3DScene.Builder.placedKitLayouts[kind]?.first)
            let xs = layout.mesh.vertices.filter { $0.color == colour }.map(\.x)
            XCTAssertFalse(xs.isEmpty)
            return xs.reduce(0, +) / Float(max(xs.count, 1))
        }
        XCTAssertGreaterThan(try meanX(.school, Map3DPalette.terracottaTile), 8, "the classroom bar at the front")
        XCTAssertLessThan(try meanX(.school, Map3DPalette.gymGreen), -4, "the gym at the back")
        XCTAssertLessThan(try meanX(.hospital, Map3DPalette.cityRoofs[5].color), Studio.hospitalAt.x, "the terrace at the back")
    }

    /// Decision 963's sequel: on a plot with a pad, what stands on it
    /// stands on its top, not in it: the school's pitch (8 cm) showed only
    /// its white lines.
    func testWhatStandsOnThePadIsOnIt() throws {
        var checked = 0
        for kind in Map3DScene.Builder.placedKitLayouts.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            for (look, layout) in try XCTUnwrap(Map3DScene.Builder.placedKitLayouts[kind]).enumerated() where layout.pad != nil {
                let world = try makeWorld(width: 40_960, height: 40_960)
                let building = PlacedBuilding(id: PlacedBuildingID(rawValue: 1), kind: kind, centre: PlanPoint(x: 8_192, y: 8_192), look: look)
                let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
                var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
                let base = builder.point(x: Double(building.centre.x), y: Double(building.centre.y), height: 0)
                let side = Float(Double(kind.side) / Map3DScene.Builder.metre)
                XCTAssertTrue(builder.addPlacedKitBuilding(building, base: base, side: side))
                let lowest = try XCTUnwrap(builder.closeMeshes.values.flatMap { $0.vertices.map(\.y) }.min())
                XCTAssertGreaterThanOrEqual(lowest, base.y + Map3DScene.Builder.placedPadHeight - 1e-4, "\(kind) look \(look)")
                checked += 1
            }
        }
        XCTAssertGreaterThanOrEqual(checked, 2, "the school's and the hospital's first looks at least")
    }
}
