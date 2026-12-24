import XCTest
@testable import GamePresentation

/// Decision 851: the local studio's cars of Hong Kong's South Island line
/// train; decision 1327: their newest round.
final class Map3DMTRSouthIslandLineTests: XCTestCase {
    func testEveryUnitDecodesNearAndFarInTheSameFrame() throws {
        for unit in Map3DMTRSouthIslandLine.Unit.allCases {
            let near = try XCTUnwrap(Map3DMTRSouthIslandLine.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DMTRSouthIslandLine.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.length, unit.pitch, accuracy: 0.01, unit.rawValue)
            XCTAssertEqual(far.length, near.length, accuracy: 0.01)
            XCTAssertEqual(near.minimum.z, 0, accuracy: 0.001, "\(unit.rawValue) stands on the rail")
            XCTAssertEqual(far.minimum.z, 0, accuracy: 0.001)
            XCTAssertEqual(near.maximum.y - near.minimum.y, 3.12, accuracy: 0.05, "\(unit.rawValue) is about 3.12 m wide")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, "\(unit.rawValue): the far car under half the near one")
            // The far car's colours are some of the near car's.
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), unit.rawValue)
        }
    }

    /// The cab car's lamps at its front: white headlamps and red tail
    /// lamps, so the game lights the right end; the black mask and red U
    /// on its front.
    func testTheCabHasItsLampsAndItsMaskAndRedU() throws {
        let model = try XCTUnwrap(Map3DMTRSouthIslandLine.model(.cab))
        let front = Map3DMTRSouthIslandLine.Unit.cab.pitch / 2 - 2.5
        for lens in [Map3DTrainStyle.headlamp, Map3DPalette.lantern] {
            let xs = model.vertices.filter { $0.color == lens }.map(\.x)
            XCTAssertFalse(xs.isEmpty)
            XCTAssertGreaterThan(xs.min() ?? 0, front, "its lamps at the cab end")
        }
        for colour in [Map3DColor.rgb(0x1D2125), Map3DPalette.mtrRed] {
            XCTAssertFalse(model.vertices.filter { $0.color == colour && $0.x > front && $0.z > 1.5 && $0.z < 3.3 }.isEmpty)
        }
    }

    /// Both cars have the red line along their eaves, dark grey doors and
    /// window bays and a steel roof (no roofSilver).
    func testEveryCarHasTheRedEavesLineDarkGreyBaysAndASteelRoof() throws {
        for unit in Map3DMTRSouthIslandLine.Unit.allCases {
            let model = try XCTUnwrap(Map3DMTRSouthIslandLine.model(unit))
            XCTAssertFalse(model.vertices.filter { $0.color == Map3DPalette.mtrRed && abs($0.x) < 5 && $0.z > 3 }.isEmpty, unit.rawValue)
            XCTAssertFalse(model.vertices.filter { $0.color == Map3DPalette.mtrCharcoal && $0.z > 1.2 && $0.z < 3 }.isEmpty, unit.rawValue)
            XCTAssertFalse(model.vertices.contains { $0.color == Map3DPalette.mtrRoofSilver }, unit.rawValue)
        }
    }

    /// Three cars as the real trains run, A B A: the pantograph car between
    /// the two cab cars, the back one turned round.
    func testTheThreeCarsAreLaidAsTheRealTrains() throws {
        let pack = Map3DModelPack.standard
        let key = Map3DMTRSouthIslandLine.key
        let names = try (0..<3).map { car in
            let index = try XCTUnwrap(pack.modelIndex(forType: key, carIndex: car, count: 3))
            return pack.models[index].name
        }
        XCTAssertEqual(names, ["head", "panto", "tail"].map { "set-\(key)-\($0)" })
        let layout = try XCTUnwrap(pack.layout(forType: key, count: 3))
        XCTAssertEqual(layout.count, 3)
        XCTAssertEqual(layout.map(\.length).reduce(0, +), 23.0 * 2 + 22.0, accuracy: 0.1, "68 m")
    }

    /// Decision 1327: each car is the studio's whole mesh, none of its
    /// triangles lost on the way in (its report's counts).
    func testEveryCarKeepsTheStudiosTriangles() throws {
        let triangles: [Map3DMTRSouthIslandLine.Unit: (Int, Int)] = [.cab: (7_180, 3_292), .pantograph: (4_090, 1_828)]
        for unit in Map3DMTRSouthIslandLine.Unit.allCases {
            XCTAssertEqual(try XCTUnwrap(Map3DMTRSouthIslandLine.model(unit)).triangleCount, triangles[unit]!.0, unit.rawValue)
            XCTAssertEqual(try XCTUnwrap(Map3DMTRSouthIslandLine.model(unit, far: true)).triangleCount, triangles[unit]!.1, unit.rawValue)
        }
    }

    /// Decision 1327: at night every car's 24 saloon windows and 20 door
    /// windows a side are lit (304 faces near, 88 far, as the studio's
    /// night view counts them) and the cab's front, side windows and
    /// display stay dark, within the default 2.8 m of a lamp end; the
    /// head's white lamps and the tail's red ones as the studio drew them.
    func testTheWindowsAndLampsAsTheStudioDrewThem() throws {
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-mtrSouthIslandLine-head"), Map3DTrainLights.cabReach)
        for far in [false, true] {
            let set = Map3DTrainSet.mtrSouthIslandLine(far: far)
            for m in set.models() {
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: m), m.name).vertices
                XCTAssertEqual(panes.count / 3, far ? 88 : 304, "\(m.name): its lit windows")
            }
            let cars = set.build()
            let glowing = { (m: Map3DModelPack.Model, colour: UInt32) in
                m.vertices.filter { $0.layer == Map3DVertex.glowing && $0.color == colour }.count / 3
            }
            XCTAssertEqual(glowing(cars.head, Map3DTrainStyle.headlamp), far ? 12 : 28, "far=\(far): the head's white lamps")
            XCTAssertEqual(glowing(try XCTUnwrap(cars.tail), Map3DPalette.lantern), far ? 12 : 24, "far=\(far): the tail's red lamps")
        }
    }
}
