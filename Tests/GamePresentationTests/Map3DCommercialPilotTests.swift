import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1393: the commercial kit's corner office, bank branch and metro
/// entrance are the studio's models (``Map3DCommercialPilot``), near and
/// far, in the kit's axes (+x the front, +y the left, +z up), unturned.
final class Map3DCommercialPilotTests: XCTestCase {
    /// Each model's measured box (metres, the decoded mesh's own): along x,
    /// across y, high, and its triangles.
    private let expected: [(part: Map3DCommercialKit.Part, far: Bool, x: Float, y: Float, z: Float, triangles: Int)] = [
        (.cornerOffice, false, 16.17, 15.17, 23.00, 2356),
        (.cornerOffice, true, 16.11, 15.11, 23.00, 1072),
        (.bankBranch, false, 14.00, 16.00, 10.46, 1566),
        (.bankBranch, true, 14.00, 16.00, 10.46, 506),
        (.metroEntrance, false, 7.50, 4.48, 4.00, 532),
        (.metroEntrance, true, 7.50, 4.48, 3.91, 244),
    ]

    func testTheKitDrawsTheStudiosModelsInTheirBoxes() throws {
        XCTAssertEqual(Map3DCommercialPilot.parts, [.cornerOffice, .bankBranch, .metroEntrance])
        XCTAssertEqual(expected.count, 2 * Map3DCommercialPilot.parts.count)
        let colours = Set(Map3DCommercialPilot.meshPalette)
        for spec in expected {
            let label = "\(spec.part.id)\(spec.far ? "-far" : "")"
            let model = Map3DCommercialKit.model(for: spec.part, far: spec.far)
            let studio = try XCTUnwrap(Map3DCommercialPilot.model(spec.part, far: spec.far), label)
            XCTAssertEqual(model.vertices, studio.vertices, label)
            XCTAssertEqual(model.name, spec.far ? spec.part.id + "-far" : spec.part.id)
            XCTAssertEqual(model.triangleCount, spec.triangles, label)
            XCTAssertEqual(model.maximum.x - model.minimum.x, spec.x, accuracy: 0.01, label + " along x")
            XCTAssertEqual(model.maximum.y - model.minimum.y, spec.y, accuracy: 0.01, label + " across y")
            XCTAssertEqual(model.maximum.z, spec.z, accuracy: 0.01, label + " height")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, label + " stands on the ground")
            // Its middle at its origin (the office's signs stand 0.17 m out at +x and +y).
            XCTAssertEqual(model.minimum.x + model.maximum.x, 0, accuracy: 0.2, label)
            XCTAssertEqual(model.minimum.y + model.maximum.y, 0, accuracy: 0.2, label)
            for v in model.vertices {
                XCTAssertTrue(colours.contains(v.color), label + " colour outside its palette")
                XCTAssertEqual(v.layer, Map3DVertex.plain, label)
                XCTAssertEqual(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz, 1, accuracy: 0.0001, label)
            }
            let audit = Map3DClosedMeshAudit.audit(model)
            XCTAssertTrue(audit.isClosedOutwardCCW, label + " closed")
            XCTAssertEqual(audit.degenerateTriangleCount, 0, label)
        }
        // The far model stays under half the near one's triangles and its box
        // within 1% of it.
        for part in Map3DCommercialPilot.parts {
            let near = Map3DCommercialKit.model(for: part, far: false), far = Map3DCommercialKit.model(for: part, far: true)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, part.id)
            XCTAssertEqual(far.maximum.x - far.minimum.x, near.maximum.x - near.minimum.x, accuracy: 0.01 * (near.maximum.x - near.minimum.x), part.id)
            XCTAssertEqual(far.maximum.y - far.minimum.y, near.maximum.y - near.minimum.y, accuracy: 0.01 * (near.maximum.y - near.minimum.y), part.id)
        }
        // The other parts keep one recipe, near or far.
        XCTAssertNil(Map3DCommercialPilot.model(.departmentStore, far: false))
        XCTAssertEqual(Map3DCommercialKit.model(for: .departmentStore, far: true).vertices, Map3DCommercialKit.model(for: .departmentStore).vertices)
    }

    /// The palette is the studio's materials in order, each an existing
    /// ``Map3DPalette`` colour (its convergence table), none new.
    func testThePaletteIsTheStudiosMaterialsInOrder() {
        XCTAssertEqual(Map3DCommercialPilot.meshPalette, [
            Map3DPalette.schoolWalls, Map3DPalette.tileWhite, Map3DPalette.shopAwnings[3], Map3DPalette.concrete,
            Map3DPalette.limestoneWarm, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.slateRoofTile,
            Map3DPalette.heritageBrick, Map3DPalette.taipeiTempleRoofTerracotta, Map3DPalette.taipeiTempleRidgeGold,
            Map3DPalette.timber, Map3DPalette.terracottaTile, Map3DPalette.patinaGreen, Map3DPalette.tunnelLamp,
            Map3DPalette.paneSky, Map3DPalette.shopAwnings[0],
        ])
        let hex: [UInt32] = [0xEFE5CF, 0xEDEFF0, 0xF2F0EA, 0xCFCBC2, 0xDDD2BE, 0x8A9099, 0x464B51, 0x4F5660, 0x9E5846,
                             0xDB9E7F, 0xE5C581, 0x9A7657, 0xB56A4C, 0x6D8E82, 0xFFE2A6, 0x7A93A6, 0x3E8C8C]
        XCTAssertEqual(Map3DCommercialPilot.meshPalette, hex.map { Map3DColor.rgb($0) })
    }

    /// Each faces +x as the procedural part it replaces did: the office's
    /// arcades open to +x and +y, the bank's portico and the entrance's
    /// mouth to +x; their other sides are walls. None is turned 90°.
    func testTheFrontsFacePlusX() {
        func depth(_ part: Map3DCommercialKit.Part, far: Bool, from side: Map3DPoint) -> Float {
            let m = Map3DCommercialKit.model(for: part, far: far)
            let reach = Map3DPoint(side.x > 0 ? m.maximum.x : side.x < 0 ? m.minimum.x : 0.5,
                                   side.y > 0 ? m.maximum.y : side.y < 0 ? m.minimum.y : 0.5, 1.5)
            return ray(from: reach + side, direction: -side, vertices: m.vertices) - 1
        }
        let x = Map3DPoint(1, 0, 0), y = Map3DPoint(0, 1, 0)
        for far in [false, true] {
            XCTAssertGreaterThan(depth(.cornerOffice, far: far, from: x), 2.5, "the office's front arcade")
            XCTAssertGreaterThan(depth(.cornerOffice, far: far, from: y), 2.5, "the office's side arcade")
            XCTAssertLessThan(depth(.cornerOffice, far: far, from: -x), 1)
            XCTAssertLessThan(depth(.cornerOffice, far: far, from: -y), 1)
            XCTAssertGreaterThan(depth(.bankBranch, far: far, from: x), 3, "the bank's portico")
            XCTAssertLessThan(depth(.bankBranch, far: far, from: -x), 1)
            XCTAssertLessThan(depth(.bankBranch, far: far, from: y), 1)
            XCTAssertLessThan(depth(.bankBranch, far: far, from: -y), 1)
            XCTAssertGreaterThan(depth(.metroEntrance, far: far, from: x), 6, "the entrance's mouth")
            XCTAssertLessThan(depth(.metroEntrance, far: far, from: -x), 1)
            XCTAssertLessThan(depth(.metroEntrance, far: far, from: y), 1)
            XCTAssertLessThan(depth(.metroEntrance, far: far, from: -y), 1)
        }
        // The office's gold sign is on its front.
        let office = Map3DCommercialKit.model(for: .cornerOffice)
        let gold = office.vertices.filter { $0.color == Map3DPalette.taipeiTempleRidgeGold }
        XCTAssertFalse(gold.isEmpty)
        XCTAssertGreaterThan(gold.map(\.x).reduce(0, +) / Float(gold.count), 7.5)
    }

    /// In the transit hub the office stands clear of the vending machines
    /// and every building within the forecourt's width.
    func testTheTransitHubKeepsThemApart() throws {
        let hub = Map3DCommercialKit.model(for: .stationTransitHub)
        XCTAssertLessThanOrEqual(hub.maximum.y - hub.minimum.y, 38 + 0.01)
        // Both unturned: the office 9.2 m to the right of the hub's middle,
        // the vending machines 2 m to its left (`Example.stationTransitHub`);
        // to the right is -y. The office's left side (its arcade, +y) stays
        // right of the machines' right side.
        let office = Map3DCommercialKit.model(for: .cornerOffice), vending = Map3DCommercialKit.model(for: .vendingBank)
        let officeLeftEdge = 9.2 - office.maximum.y, vendingRightEdge = -2 - vending.minimum.y
        XCTAssertGreaterThan(officeLeftEdge, vendingRightEdge)
    }

    private func ray(from origin: Map3DPoint, direction: Map3DPoint, vertices: [Map3DVertex]) -> Float {
        var result = Float.infinity
        for i in stride(from: 0, to: vertices.count, by: 3) {
            let p = vertices[i..<i + 3].map { Map3DPoint($0.x, $0.y, $0.z) }
            let e = p[1] - p[0], f = p[2] - p[0], h = direction.cross(f), det = e.dot(h)
            if abs(det) < 0.000001 { continue }
            let s = origin - p[0], u = s.dot(h) / det, q = s.cross(e), v = direction.dot(q) / det, d = f.dot(q) / det
            if u >= -0.00001 && v >= -0.00001 && u + v <= 1.00001 && d > 0.00001 { result = min(result, d) }
        }
        return result
    }
}
