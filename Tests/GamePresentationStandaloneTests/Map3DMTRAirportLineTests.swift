import XCTest
@testable import GamePresentation

/// Decisions 780 and 2292: the local studio's cars of Hong Kong's airport railway.
final class Map3DMTRAirportLineTests: XCTestCase {
    func testEveryUnitDecodesNearAndFarInTheSameFrame() throws {
        for unit in Map3DMTRAirportLine.Unit.allCases {
            let near = try XCTUnwrap(Map3DMTRAirportLine.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DMTRAirportLine.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.length, unit.pitch, accuracy: 0.01, unit.rawValue)
            XCTAssertEqual(far.length, near.length, accuracy: 0.01)
            XCTAssertEqual(near.minimum.z, 0, accuracy: 0.001, "\(unit.rawValue) stands on the rail")
            XCTAssertEqual(far.minimum.z, 0, accuracy: 0.001)
            XCTAssertEqual(near.maximum.y - near.minimum.y, 3.096, accuracy: 0.02, "\(unit.rawValue) is 3.096 m wide")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, "\(unit.rawValue): the far car under half the near")
            XCTAssertTrue((unit.rawValue.hasSuffix("pantograph") ? 4.80...4.90 : 3.70...3.75).contains(near.maximum.z),
                          "\(unit.rawValue): its top at \(near.maximum.z) m")
            for (a, b) in [(near.minimum, far.minimum), (near.maximum, far.maximum)] {
                XCTAssertEqual(a.x, b.x, accuracy: 0.0005, unit.rawValue)
                XCTAssertEqual(a.y, b.y, accuracy: 0.0005, unit.rawValue)
                XCTAssertEqual(a.z, b.z, accuracy: 0.0005, unit.rawValue)
            }
            // The far car's colours are some of the near car's.
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), unit.rawValue)
        }
    }

    /// The cab cars' lamps at their front: white headlamps and red tail
    /// lamps, so the game lights the right end.
    func testTheCabsHaveTheirLampsAtTheFront() throws {
        for unit in Map3DMTRAirportLine.Unit.allCases where unit.cab {
            let model = try XCTUnwrap(Map3DMTRAirportLine.model(unit))
            for lens in [Map3DTrainStyle.headlamp, Map3DPalette.lantern] {
                let xs = model.vertices.filter { $0.color == lens }.map(\.x)
                XCTAssertFalse(xs.isEmpty, unit.rawValue)
                XCTAssertGreaterThan(xs.min() ?? 0, unit.pitch / 2 - 2, "\(unit.rawValue): its lamps at the cab end")
            }
        }
    }

    /// The baggage car has no saloon windows: no glass along its body
    /// behind the cab.
    func testTheBaggageCarHasNoSaloonWindows() throws {
        let baggage = try XCTUnwrap(Map3DMTRAirportLine.model(.expressBaggage))
        let saloon = baggage.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.x < 8 && abs($0.y) > 1.4 }
        XCTAssertTrue(saloon.isEmpty)
        let cab = try XCTUnwrap(Map3DMTRAirportLine.model(.expressCab))
        XCTAssertFalse(cab.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.x < 8 && abs($0.y) > 1.4 }.isEmpty)
    }

    /// As the photographs have them, the white headlamps are inside the
    /// red tail lamps on every cab, both on both sides of the middle.
    func testTheHeadlampsAreInsideTheTailLamps() throws {
        for unit in Map3DMTRAirportLine.Unit.allCases where unit.cab {
            for far in [false, true] {
                let model = try XCTUnwrap(Map3DMTRAirportLine.model(unit, far: far))
                func across(_ lens: UInt32) -> [Float] { model.vertices.filter { $0.color == lens }.map(\.y) }
                let white = across(Map3DTrainStyle.headlamp), red = across(Map3DPalette.lantern)
                XCTAssertLessThan(try XCTUnwrap(white.map(abs).max()), try XCTUnwrap(red.map(abs).min()), unit.rawValue)
                for ys in [white, red] {
                    XCTAssertEqual(try XCTUnwrap(ys.max()), -(try XCTUnwrap(ys.min())), accuracy: 0.002, unit.rawValue)
                }
            }
        }
    }

    /// At night the saloon's windows are lit and the cab's are not, and the
    /// baggage car has none to light, near and far.
    func testOnlyTheSaloonsWindowsAreLitAtNight() throws {
        for (key, tail) in [(Map3DMTRAirportLine.expressKey, false), (Map3DMTRAirportLine.tungChungKey, true)] {
            for suffix in ["", "Far"] {
                let pack = Map3DModelPack.standard
                func windows(_ role: String) throws -> Map3DModelPack.Model? {
                    let index = try XCTUnwrap(pack.index(of: "set-\(key)\(suffix)-\(role)"), "\(key)\(suffix)-\(role)")
                    return pack.lights[index]?.windows.map { pack.models[$0] }
                }
                XCTAssertNotNil(try windows("car"), key + suffix)
                let head = try XCTUnwrap(try windows("head"), key + suffix)
                XCTAssertLessThan(try XCTUnwrap(head.vertices.map(\.x).max()), 12.3 - Map3DMTRAirportLine.cabReach, key + suffix)
                XCTAssertEqual(try windows("tail") != nil, tail, key + suffix)
            }
        }
    }

    /// Two double doors a side open on the Airport Express and five on the
    /// Tung Chung line, two leaves each, every leaf a closed body of its own
    /// once parted; the baggage car's stay shut.
    func testTheDoorsOpenAsTwoLeaves() throws {
        let pack = Map3DModelPack.standard
        for (name, leaves) in [("mtrAirportExpress-head", 8), ("mtrAirportExpress-car", 8), ("mtrAirportExpress-panto", 8),
                               ("mtrTungChung-head", 20), ("mtrTungChung-car", 20), ("mtrTungChung-panto", 20), ("mtrTungChung-tail", 20)] {
            let index = try XCTUnwrap(pack.index(of: "set-" + name), name)
            let rig = try XCTUnwrap(pack.doorRigs[index], name)
            XCTAssertEqual(rig.leaves.count, leaves, name)
            for (n, leaf) in rig.leaves.enumerated() {
                // On the millimetres the mesh is stored in: a thread half a micrometre wide, cut off
                // where a corner stands on the middle, has no area there.
                let corners = rig.mesh.vertices[leaf.vertices].map { v in [v.x, v.y, v.z].map { Int(($0 * 1000).rounded()) } }
                var edges: [[[Int]]: Int] = [:]
                for i in stride(from: 0, to: corners.count, by: 3) {
                    let face = Array(corners[i..<i + 3])
                    guard Set(face).count == 3 else { continue }
                    for k in 0..<3 { edges[[face[k], face[(k + 1) % 3]], default: 0] += 1 }
                }
                XCTAssertFalse(edges.isEmpty, "\(name) leaf \(n)")
                XCTAssertTrue(edges.allSatisfy { $0.value == 1 && edges[[$0.key[1], $0.key[0]]] == 1 }, "\(name) leaf \(n) is open")
            }
        }
        XCTAssertNil(pack.doorRigs[try XCTUnwrap(pack.index(of: "set-mtrAirportExpress-tail"))])
    }

    /// Eight cars as the real trains run: the Airport Express's baggage car
    /// turned round at the back, the pantograph car fourth.
    func testTheEightCarsAreLaidAsTheRealTrains() throws {
        let pack = Map3DModelPack.standard
        func names(_ key: String) throws -> [String] {
            try (0..<8).map { car in
                let index = try XCTUnwrap(pack.modelIndex(forType: key, carIndex: car, count: 8))
                return pack.models[index].name
            }
        }
        XCTAssertEqual(try names("mtrAirportExpress"), ["set-mtrAirportExpress-head", "set-mtrAirportExpress-car", "set-mtrAirportExpress-car",
                                                       "set-mtrAirportExpress-panto", "set-mtrAirportExpress-car", "set-mtrAirportExpress-car",
                                                       "set-mtrAirportExpress-car", "set-mtrAirportExpress-tail"])
        XCTAssertEqual(try names("mtrTungChung")[3], "set-mtrTungChung-panto")
    }
}
