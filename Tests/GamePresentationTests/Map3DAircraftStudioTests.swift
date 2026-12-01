import XCTest
@testable import GamePresentation

/// Batch 8 D: verifies the four studio-built civil aircraft models
/// (`aircraft-civil-4types-2026-12/revision-2`, #885) decoded through
/// ``Map3DAircraftStudio``, ``Map3DAircraftStudies`` and ``Map3DAircraft/drawn``.
final class Map3DAircraftStudioTests: XCTestCase {
    private static let expectedTriangles: [Map3DAircraftStudies.Kind: (near: Int, far: Int)] = [
        .commuter19: (1_792, 872),
        .regional70: (2_420, 936),
        .narrowJet: (2_960, 1_072),
        .wideJet: (3_400, 1_184),
    ]

    func testStudioTriangleBudgetsAndFarRatio() {
        for kind in Map3DAircraftStudies.Kind.allCases {
            let expected = Self.expectedTriangles[kind]!
            let near = Map3DAircraftStudies.model(kind, far: false)
            let far = Map3DAircraftStudies.model(kind, far: true)
            XCTAssertEqual(near.triangleCount, expected.near, kind.rawValue)
            XCTAssertEqual(far.triangleCount, expected.far, "\(kind.rawValue)-far")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, "\(kind.rawValue) far < 50% near")
        }
    }

    func testDynamicSevenLiverySlotAndNightGlowArePreserved() {
        let drawnByName = Dictionary(uniqueKeysWithValues: Map3DAircraft.drawn.map { ($0.name, $0) })
        for kind in Map3DAircraft.Kind.allCases {
            for far in [false, true] {
                let name = Map3DAircraft.name(kind, far: far)
                let model = drawnByName[name]
                XCTAssertNotNil(model, name)
                guard let model else { continue }
                let clearCount = model.vertices.filter { $0.color >> 24 == 0 }.count
                let total = model.vertices.count
                let share = Double(clearCount) / Double(max(1, total))
                XCTAssertGreaterThan(share, 0.05, "\(name) livery tint share too small: \(share)")
                XCTAssertLessThan(share, 0.30, "\(name) livery tint share too large: \(share)")

                // Cabin windows and navigation/beacon lamps glow at night.
                let glowingColours = Set(model.vertices.filter { $0.layer == Map3DVertex.glowing }.map(\.color))
                XCTAssertTrue(glowingColours.contains(Map3DStudyColor.window), "\(name) cabin windows glow")
                XCTAssertTrue(glowingColours.contains(Map3DStudyColor.lampRed), "\(name) nav/beacon red glows")
                XCTAssertTrue(glowingColours.contains(Map3DStudyColor.lampGreen), "\(name) nav green glows")
            }
        }
    }

    func testPaletteSwitchOnlyChangesLiverySlot() {
        for kind in Map3DAircraftStudies.Kind.allCases {
            let a = Map3DAircraftStudies.model(kind, far: false, palette: 0)
            let b = Map3DAircraftStudies.model(kind, far: false, palette: 2)
            XCTAssertEqual(a.vertices.count, b.vertices.count, kind.rawValue)
            var changed = 0
            for (va, vb) in zip(a.vertices, b.vertices) {
                XCTAssertEqual(va.x, vb.x)
                XCTAssertEqual(va.y, vb.y)
                XCTAssertEqual(va.z, vb.z)
                if va.color != vb.color {
                    XCTAssertEqual(va.color, Map3DAircraftStudies.paints[0])
                    XCTAssertEqual(vb.color, Map3DAircraftStudies.paints[2])
                    changed += 1
                }
            }
            XCTAssertGreaterThan(changed, 0, kind.rawValue)
        }
    }
}
