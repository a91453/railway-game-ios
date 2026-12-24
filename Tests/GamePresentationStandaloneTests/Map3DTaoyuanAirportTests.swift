import XCTest
@testable import GamePresentation

/// Decision 1124: the Taoyuan Airport MRT's cars as the local studio
/// modelled them (``Map3DTaoyuanAirport``), in place of decision 561's.
final class Map3DTaoyuanAirportTests: XCTestCase {
    /// Each role's car decodes near and far, at the real lengths and width,
    /// on the rail; the far car under half the near one's triangles.
    func testEveryRolesCarAtItsRealSize() throws {
        for role in Map3DTaoyuanAirport.Role.allCases {
            let near = try XCTUnwrap(Map3DTaoyuanAirport.model(role), role.rawValue)
            let far = try XCTUnwrap(Map3DTaoyuanAirport.model(role, far: true), role.rawValue)
            XCTAssertEqual(near.name, role.unit.rawValue)
            XCTAssertEqual(far.name, role.unit.rawValue + "-far")
            XCTAssertLessThanOrEqual(near.triangleCount, 4_500, near.name)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, far.name)
            for model in [near, far] {
                XCTAssertEqual(model.maximum.x, role.pitch / 2, accuracy: 0.01, model.name)
                XCTAssertEqual(model.minimum.x, -role.pitch / 2, accuracy: 0.01, model.name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, 3.03, accuracy: 0.01, model.name)
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, model.name)
                XCTAssertTrue((3.9...3.96).contains(model.maximum.z), "\(model.name): \(model.maximum.z) m high")
            }
        }
    }

    /// Decision 1124: the windscreen reaches down as far as the photographs
    /// show (the second review measured revision-1's lower inner corners
    /// 10–14 cm too high, at 2.071 m): the glass of each cab's last metre
    /// from under 2.0 m to over 3.4 m, near and far.
    func testTheWindscreenIsAsTallAsThePhotographs() throws {
        for role in [Map3DTaoyuanAirport.Role.dmc1, .dme1, .dmb] {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DTaoyuanAirport.model(role, far: far), role.rawValue)
                let nose = car.vertices.filter {
                    $0.color == Map3DTrainStyle.glass && $0.x > car.maximum.x - 1 && abs($0.y) < 1
                }.map(\.z)
                let bottom = try XCTUnwrap(nose.min(), car.name), top = try XCTUnwrap(nose.max(), car.name)
                XCTAssertLessThan(bottom, 2.0, car.name)
                XCTAssertGreaterThan(top, 3.4, car.name)
            }
        }
    }

    /// The two fleets' middle cars are one model each; the baggage car is
    /// a model of its own, not the express's cab repainted.
    func testTheRolesModels() throws {
        XCTAssertEqual(Set(Map3DTaoyuanAirport.Role.allCases.map(\.unit)), Set(Map3DTaoyuanAirport.Unit.allCases))
        XCTAssertEqual(Map3DTaoyuanAirport.Role.mc1.unit, Map3DTaoyuanAirport.Role.mc2.unit)
        XCTAssertEqual(Map3DTaoyuanAirport.Role.dmc1.unit, Map3DTaoyuanAirport.Role.dmc2.unit)
        XCTAssertEqual(Set([Map3DTaoyuanAirport.Role.me1, .me3, .me4].map(\.unit)), [.middle2000])
        let baggage = try XCTUnwrap(Map3DTaoyuanAirport.model(.dmb))
        let cab = try XCTUnwrap(Map3DTaoyuanAirport.model(.dme1))
        XCTAssertNotEqual(baggage.triangleCount, cab.triangleCount)
    }

    /// The commuter car blue and lilac, the express's purple: each fleet's
    /// colours on its own cars only.
    func testEachFleetsColours() throws {
        func colours(_ unit: Map3DTaoyuanAirport.Unit) throws -> Set<UInt32> {
            Set(try XCTUnwrap(Map3DTaoyuanAirport.model(unit)).vertices.map { $0.color })
        }
        let rgb = { (c: UInt32) in c }
        for unit in [Map3DTaoyuanAirport.Unit.cab1000, .middle1000] {
            let used = try colours(unit)
            XCTAssertTrue(used.contains(rgb(Map3DPalette.tankBlue)) && used.contains(rgb(Map3DPalette.tymetroLilac)), unit.rawValue)
            XCTAssertFalse(used.contains(rgb(Map3DPalette.tymetroPurple)), unit.rawValue)
        }
        for unit in [Map3DTaoyuanAirport.Unit.cab2000, .middle2000, .baggage] {
            let used = try colours(unit)
            XCTAssertTrue(used.contains(rgb(Map3DPalette.tymetroDeepPurple)), unit.rawValue)
            XCTAssertFalse(used.contains(rgb(Map3DPalette.tymetroLilac)), unit.rawValue)
        }
    }

    /// The cab cars' lamps at their cab end, +x; the middle cars have none.
    func testTheLampsAtTheCabEnd() throws {
        let lamp = Map3DPalette.tunnelLamp, tail = Map3DPalette.lantern
        for unit in Map3DTaoyuanAirport.Unit.allCases {
            let model = try XCTUnwrap(Map3DTaoyuanAirport.model(unit))
            let lamps = model.vertices.filter { [lamp, tail].contains($0.color) }
            if [.middle1000, .middle2000].contains(unit) {
                XCTAssertTrue(lamps.isEmpty, unit.rawValue)
            } else {
                XCTAssertTrue(lamps.contains { $0.color == lamp }, unit.rawValue)
                XCTAssertTrue(lamps.contains { $0.color == tail }, unit.rawValue)
                XCTAssertTrue(lamps.allSatisfy { $0.x > 9 }, unit.rawValue)
            }
        }
    }
}
