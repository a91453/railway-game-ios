import XCTest
@testable import GamePresentation

/// Decision 1123: the local studio's Wenhu line cars (``Map3DWenhuTrains``).
final class Map3DWenhuTests: XCTestCase {
    /// Each car decodes near and far at the real car's size, its four
    /// rubber tyres on the running surface, the far one under half the near
    /// one's triangles in the same box.
    func testTheStudioCarsAreTheirRealSize() throws {
        let fleets: [(String, (Bool) -> [Map3DModelPack.Model?], Float, Float)] = [
            ("VAL256", { far in Map3DWenhuVAL256.Role.allCases.map { Map3DWenhuVAL256.model($0, far: far) } }, 2.56, 3.46),
            ("370", { far in Map3DWenhuAPM256.Role.allCases.map { Map3DWenhuAPM256.model($0, far: far) } }, 2.54, 3.53),
        ]
        for (name, cars, width, height) in fleets {
            for (near, far) in zip(cars(false), cars(true)) {
                let near = try XCTUnwrap(near, name), far = try XCTUnwrap(far, name)
                for model in [near, far] {
                    XCTAssertEqual(model.maximum.x - model.minimum.x, 13.78, accuracy: 0.01, model.name)
                    XCTAssertEqual(model.maximum.y - model.minimum.y, width, accuracy: 0.01, model.name)
                    XCTAssertEqual(model.maximum.z, height, accuracy: 0.01, model.name)
                    XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, model.name)
                    XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(Map3DWenhuTrains.meshPalette)), model.name)
                }
                XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, near.name)
                XCTAssertLessThanOrEqual(near.triangleCount, 4_000, near.name)
                for (a, b) in [(near.minimum, far.minimum), (near.maximum, far.maximum)] {
                    XCTAssertEqual(a.x, b.x, accuracy: 0.001); XCTAssertEqual(a.y, b.y, accuracy: 0.001)
                }
            }
        }
    }

    /// The A car's outer end, with the lamps, is at +x, the B car's at -x;
    /// only the 370 has the thin green line.
    func testTheOuterEndsAndTheGreenLine() throws {
        for far in [false, true] {
            for (a, b) in [(Map3DWenhuVAL256.model(.a, far: far), Map3DWenhuVAL256.model(.b, far: far)),
                           (Map3DWenhuAPM256.model(.a, far: far), Map3DWenhuAPM256.model(.b, far: far))] {
                let a = try XCTUnwrap(a), b = try XCTUnwrap(b)
                func lamps(_ model: Map3DModelPack.Model) -> [Float] {
                    model.vertices.filter { $0.color == Map3DPalette.tunnelLamp }.map(\.x)
                }
                XCTAssertFalse(lamps(a).isEmpty, a.name)
                XCTAssertTrue(lamps(a).allSatisfy { $0 > 5 }, a.name)
                XCTAssertTrue(lamps(b).allSatisfy { $0 < -5 }, b.name)
            }
        }
        XCTAssertTrue(try XCTUnwrap(Map3DWenhuAPM256.model(.a)).vertices.contains { $0.color == Map3DPalette.wenhuGreen })
        XCTAssertFalse(try XCTUnwrap(Map3DWenhuVAL256.model(.a)).vertices.contains { $0.color == Map3DPalette.wenhuGreen })
    }
}
