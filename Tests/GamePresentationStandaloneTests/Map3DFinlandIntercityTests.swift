import XCTest
@testable import GamePresentation

/// Decision 864: the local studio's Finnish Sr2 locomotive and intercity
/// double-deck coach, and Rovaniemi's trains made of them.
final class Map3DFinlandIntercityTests: XCTestCase {
    func testBothDecodeNearAndFarInTheSameFrame() throws {
        let pairs: [(String, Map3DModelPack.Model?, Map3DModelPack.Model?, Float, Float)] = [
            ("sr2", Map3DFinlandSr2.model(), Map3DFinlandSr2.model(far: true), 19.02, 3.0),
            ("coach", Map3DFinlandDoubleDeck.model(), Map3DFinlandDoubleDeck.model(far: true), 26.40, 3.2),
        ]
        for (label, near, far, length, width) in pairs {
            let near = try XCTUnwrap(near, label), far = try XCTUnwrap(far, label)
            XCTAssertEqual(near.length, length, accuracy: 0.01, label)
            XCTAssertEqual(far.length, near.length, accuracy: 0.01, label)
            XCTAssertEqual(near.maximum.y - near.minimum.y, width, accuracy: 0.02, label)
            XCTAssertEqual(near.minimum.z, 0, accuracy: 0.03, "\(label) stands on the rail")
            XCTAssertEqual(far.maximum.z, near.maximum.z, accuracy: 0.01, label)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, "\(label): the far model less than half")
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), label)
        }
    }

    /// The Sr2's cab windows are dark: they mirror the sky, the doors'
    /// frames do not, and nothing of it lights as a window at night. Its
    /// lamps are at both ends.
    func testTheSr2HasNoLitWindowsAndLampsAtBothEnds() throws {
        let sr2 = try XCTUnwrap(Map3DFinlandSr2.model())
        let glass = sr2.vertices.filter { $0.layer == Map3DVertex.trainGlass }
        XCTAssertFalse(glass.isEmpty, "the windscreens mirror")
        XCTAssertTrue(glass.allSatisfy { abs($0.x) > 6.9 }, "only the cabs' windows")
        XCTAssertFalse(sr2.vertices.contains { $0.color == Map3DTrainStyle.glass })
        XCTAssertNil(Map3DTrainLights.windowModel(of: sr2), "no window lights at night")
        XCTAssertNotNil(Map3DTrainLights.windowModel(of: try XCTUnwrap(Map3DFinlandDoubleDeck.model())), "the coach's do")
        let lamps = sr2.vertices.filter { $0.color == Map3DTrainStyle.headlamp }.map(\.x)
        XCTAssertGreaterThan(lamps.max() ?? 0, 8.5)
        XCTAssertLessThan(lamps.min() ?? 0, -8.5)
    }

    /// The coach's windows are its glass material's faces, two rows of
    /// them, the upper deck's above 3 m.
    func testTheCoachHasTwoRowsOfWindows() throws {
        let coach = try XCTUnwrap(Map3DFinlandDoubleDeck.model())
        let glass = coach.vertices.filter { $0.layer == Map3DVertex.trainGlass && abs($0.x) < 6 }
        XCTAssertTrue(glass.contains { $0.z > 3 }, "the upper deck's windows")
        XCTAssertTrue(glass.contains { $0.z < 2 }, "the lower deck's windows")
        XCTAssertTrue(coach.vertices.contains { $0.color == Map3DPalette.crown && abs($0.x) < 4 }, "the green band")
    }

    /// Decision 2310: every saloon window of the coach and the control car
    /// lights at night, those by the gangways too; the cab's, and the
    /// locomotive's, never.
    func testEverySaloonWindowLightsAndNoCabsDoes() throws {
        let pack = Map3DModelPack.standard
        for key in [Map3DFinlandSr2.key, Map3DFinlandSr3.key] {
            for name in ["set-\(key)-car", "set-\(key)Far-car", "set-\(key)-tail", "set-\(key)Far-tail"] {
                let index = try XCTUnwrap(pack.index(of: name), name), model = pack.models[index]
                let lit = pack.models[try XCTUnwrap(pack.lights[index]?.windows, name)].vertices
                var saloon = 0, cab = 0
                for start in stride(from: 0, to: model.vertices.count, by: 3) where model.vertices[start].layer == Map3DVertex.trainGlass {
                    // The control car's cab glass: over 11 m back from the middle, the last window before it 7.2 m.
                    if name.hasSuffix("-tail"), model.vertices[start].x < -9 { cab += 1 } else { saloon += 1 }
                }
                XCTAssertEqual(lit.count / 3, saloon, name)
                XCTAssertEqual(cab > 0, name.hasSuffix("-tail"), name)
                XCTAssertGreaterThan(lit.map(\.x).max() ?? 0, 10.8, "\(name): the window by the gangway")
                if cab > 0 { XCTAssertGreaterThan(lit.map(\.x).min() ?? -20, -9, "\(name): the cab is dark") }
            }
            XCTAssertNil(pack.lights[try XCTUnwrap(pack.index(of: "set-\(key)-head"))]?.windows, key)
        }
    }

    /// Decision 2310: two low doors a side open on the coach and the
    /// control car, the same ones behind either locomotive, whose own doors
    /// stay shut.
    func testTheCoachesAndTheControlCarOpenTheirDoors() throws {
        let doors = Map3DTrainDoors.definitions
        for key in [Map3DFinlandSr2.key, Map3DFinlandSr3.key] {
            XCTAssertNil(doors["set-\(key)-head"], key)
            for role in ["car", "tail"] {
                let own = try XCTUnwrap(doors["set-\(key)-\(role)"], key)
                XCTAssertEqual(own.map(\.side).sorted(), [-1, -1, 1, 1], "\(key) \(role)")
                XCTAssertTrue(own.allSatisfy { !$0.crew && $0.z.lowerBound < 0.5 && $0.x.upperBound - $0.x.lowerBound < 1 }, "\(key) \(role)")
            }
        }
        let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[Map3DFinlandControlCar.name])
        let tail = try XCTUnwrap(doors["set-\(Map3DFinlandSr3.key)-tail"])
        XCTAssertEqual(tail.map(\.x.lowerBound), mesh.map { -$0.x.upperBound }, "turned round with the car")
        // The leaves push out before they slide, and the dark plate behind an open door is 6 cm clear of them.
        let pack = Map3DModelPack.standard
        for key in [Map3DFinlandSr2.key, Map3DFinlandSr3.key] {
            for role in ["car", "tail"] {
                let rig = try XCTUnwrap(pack.index(of: "set-\(key)-\(role)").flatMap { pack.doorRigs[$0] }, "\(key) \(role)")
                XCTAssertFalse(rig.slidesInside)
                XCTAssertEqual(rig.leaves.count, 4)
                for leaf in rig.leaves {
                    XCTAssertEqual(abs(leaf.travel), 0.72, accuracy: 0.0001)
                    let inner = try XCTUnwrap(rig.mesh.vertices[leaf.vertices].map { abs($0.y) }.min())
                    let plate = try XCTUnwrap(rig.mesh.vertices[try XCTUnwrap(rig.backings[leaf.side])].map { abs($0.y) }.min())
                    XCTAssertEqual(inner - plate, 0.06, accuracy: 0.001, "\(key) \(role)")
                }
            }
        }
    }

    /// The Sr2 at the front, five coaches behind and FINLAND-TRAINS-2's
    /// control car at the back, its tail lamps lit, each car at its own
    /// length.
    func testRovaniemisTrainIsTheSr2FiveCoachesAndTheControlCar() throws {
        let pack = Map3DModelPack.standard
        let key = Map3DFinlandSr2.key
        let count = Map3DFinlandSr2.cars
        let names = try (0..<count).map { car in
            pack.models[try XCTUnwrap(pack.modelIndex(forType: key, carIndex: car, count: count))].name
        }
        XCTAssertEqual(names, ["set-\(key)-head"] + Array(repeating: "set-\(key)-car", count: 5) + ["set-\(key)-tail"])
        let layout = try XCTUnwrap(pack.layout(forType: key, count: count))
        XCTAssertEqual(layout.map(\.length).reduce(0, +), 19.02 + 26.40 * 5 + 27.40, accuracy: 0.1, "178.42 m")
        XCTAssertEqual(Map3DRealTrains.formation(system: "vr", id: "KJA", name: "KJA"), .init(key: key, cars: count))
    }
}
