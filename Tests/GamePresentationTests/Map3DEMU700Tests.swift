import XCTest
@testable import GamePresentation

final class Map3DEMU700Tests: XCTestCase {
    func testAllRolesHaveIndependentLegalNearAndFarGeometry() {
        // Decision 1106: the studio's three cars; the ET and the EM are one body (no cab, no pantograph).
        var hashes = [String: Map3DEMU700.Role]()
        for role in Map3DEMU700.Role.allCases {
            let near = Map3DEMU700.model(role), far = Map3DEMU700.model(role, far: true)
            XCTAssertLessThanOrEqual(near.triangleCount, 15_000)
            XCTAssertLessThanOrEqual(far.triangleCount, 15_000)
            XCTAssertLessThan(far.triangleCount, near.triangleCount / 2)
            XCTAssertEqual(near.minimum.z, 0, accuracy: 0.0001)
            XCTAssertEqual(far.minimum.z, 0, accuracy: 0.0001)
            XCTAssertEqual(near.minimum.x, far.minimum.x, accuracy: 0.001)
            XCTAssertEqual(near.maximum.x, far.maximum.x, accuracy: 0.001)
            XCTAssertEqual(near.maximum.z, far.maximum.z, accuracy: 0.001)
            let shape = String(describing: near.vertices)
            if let earlier = hashes[shape] { XCTAssertEqual([earlier, role], [.et, .em]) } else { hashes[shape] = role }
        }
        XCTAssertEqual(hashes.count, 3)
    }
    func testOnlyPowerTrailerCarriesRaisedPantograph() {
        for role in Map3DEMU700.Role.allCases {
            let model = Map3DEMU700.model(role)
            if role == .ep { XCTAssertGreaterThan(model.maximum.z, 4.8) }
            else { XCTAssertLessThan(model.maximum.z, 4.1) }
        }
    }

    func testCabNoseBandIsALowerBowlWithSpaceBelowTheLamps() throws {
        // Decision 1106: the cab is the studio's (tra-emu700-2026-12 revision 1,
        // reviewed against photographs); its orange bowl runs from under the
        // lower lamps up round them (to 2.09 m), not the earlier recipe's band
        // that stopped at 1.9 m under them.
        let paint = Map3DPalette.emu700Orange
        for far in [false, true] {
            let model = Map3DEMU700.model(.emc, far: far)
            let vertices = model.vertices.filter {
                $0.x > 9 && abs($0.y) < 1.35 && $0.z < 2.1 && $0.color == paint
            }
            let lamps = model.vertices.filter { $0.x > 9 && $0.z < 2.5 && $0.color == Map3DTrainStyle.headlamp }
            let low = try XCTUnwrap(vertices.map(\.z).min())
            let high = try XCTUnwrap(vertices.map(\.z).max())
            XCTAssertLessThan(low, 1.5)
            XCTAssertLessThan(low, try XCTUnwrap(lamps.map(\.z).min()), "the bowl starts below the lower lamps")
            XCTAssertLessThanOrEqual(high, 2.15)
            XCTAssertGreaterThan(high - low, 0.4)
        }
    }

    func testActualCabModelsDoNotReceiveFictitiousMiddleCarEndShade() {
        for far in [false, true] {
            let cab = Map3DEMU700.model(.emc, far: far)
            XCTAssertFalse(Map3DTrainOcclusion.isMiddle(cab.name))
        }
    }
}
