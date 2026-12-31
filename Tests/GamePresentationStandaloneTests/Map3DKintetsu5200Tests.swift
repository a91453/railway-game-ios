@testable import GamePresentation
import XCTest

/// Decisions 1554 and 1604 (revision 3 bogies). Kintetsu Nagoya Line, Tc1 – M1 – M2 – Tc2.
final class Map3DKintetsu5200Tests: XCTestCase {
    private let key = Map3DKintetsu5200.key

    func testBothDistancesKeepTheCarEnvelopeAndStandardGauge() throws {
        let units: [(Map3DKintetsu5200.Unit, Int, Int, Float)] = [
            (.cab, 4_482, 1_920, 4.010),
            (.middlePantograph, 4_168, 1_768, 4.700),
        ]
        XCTAssertEqual(Map3DKintetsu5200.Unit.allCases, units.map { $0.0 })
        for (unit, nearCount, farCount, height) in units {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DKintetsu5200.model(unit, far: far))
                XCTAssertEqual(car.name, unit.rawValue + (far ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, far ? farCount : nearCount, car.name)
                XCTAssertEqual(car.length, 20.720, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.800, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.001, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
            }
        }
    }

    func testSingleRegistrationAndNames() throws {
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(Map3DShowcase.catalog.filter { $0.key == key }, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [4, 4, 4])
        let names: [(DisplayLanguage, String)] = [
            (.english, "Kintetsu Series 5200"), (.traditionalChinese, "近鐵 5200 系"), (.japanese, "近鉄5200系"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
    }

    func testFixedFormationHasTwoForwardPT48sAndOutwardLamps() throws {
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertEqual(set.fixedCars, 4)
            XCTAssertTrue(set.ownLengths)
            XCTAssertTrue(set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.pantograph])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: setKey), .slim)
            let pack = Map3DModelPack(models: set.models())
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 82.880, accuracy: 0.001, setKey)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), ["head", "panto", "panto", "tail"].map { "set-\(setKey)-\($0)" })
            for car in cars {
                XCTAssertFalse(Map3DTrainMaterial.isStainless(car.name))
                let lamps = car.vertices.filter { $0.layer == Map3DVertex.glowing }
                if car.name == set.pantographName {
                    XCTAssertTrue(lamps.isEmpty)
                    let shoe = car.vertices.filter { $0.z > 4.699 }
                    XCTAssertFalse(shoe.isEmpty)
                    XCTAssertTrue(shoe.allSatisfy { $0.x > 7 })
                } else {
                    let head = car.name == set.headName
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy {
                        head ? $0.x > 8 && $0.color == Map3DTrainStyle.headlamp
                             : $0.x < -8 && $0.color == Map3DPalette.lantern
                    }, car.name)
                }
            }
        }
    }

    /// A near door window has rounded corners and six triangles. Count each
    /// connected patch once, summing its triangles for the end-window limit.
    private func panes(_ model: Map3DModelPack.Model) -> [(points: Set<Map3DPoint>, area: Float)] {
        var patches: [(points: Set<Map3DPoint>, area: Float)] = []
        for i in stride(from: 0, to: model.vertexCount, by: 3) {
            let a = model.vertices[i].position, b = model.vertices[i + 1].position, c = model.vertices[i + 2].position
            var points: Set = [a, b, c]
            var area = (b - a).cross(c - a).length / 2
            for j in patches.indices.reversed() where !patches[j].points.isDisjoint(with: points) {
                let patch = patches.remove(at: j)
                points.formUnion(patch.points)
                area += patch.area
            }
            patches.append((points, area))
        }
        return patches
    }

    func testOnlyPassengerGlassLightsAtNight() throws {
        XCTAssertEqual(Map3DKintetsu5200.glassIndex, 8)
        XCTAssertEqual(Map3DKintetsu5200.cabReach, 2.20)
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            var counts: [Int] = []
            for car in row.cars {
                let body = pack.models[car.model]
                XCTAssertEqual(Map3DTrainLights.cabReach(for: body.name), 2.20)
                let lit = pack.models[try XCTUnwrap(pack.lights[car.model]?.windows)]
                let glass = body.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(lit.vertexCount, glass.count, body.name)
                let windows = panes(lit)
                counts.append(windows.count)
                let ends = windows.filter { $0.points.contains { abs($0.x) > 8 } }
                XCTAssertEqual(ends.count, body.name.hasSuffix("-panto") ? 8 : 2, body.name)
                for pane in ends {
                    XCTAssertLessThanOrEqual(pane.area, 0.50, body.name)
                    XCTAssertEqual(pane.area, 0.4947, accuracy: 0.0001, body.name)
                }
            }
            XCTAssertEqual(counts, [34, 40, 40, 34])
            XCTAssertEqual(counts.reduce(0, +), 148)
        }
    }

    func testOnlyNearCarsOpenThreeDoubleDoorsPerSide() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            var count = 0
            for car in row.cars {
                let name = pack.models[car.model].name
                if far {
                    XCTAssertNil(pack.doorRigs[car.model])
                    XCTAssertNil(Map3DTrainDoors.definitions[name])
                    continue
                }
                let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
                let leaves = try XCTUnwrap(pack.doorRigs[car.model]).leaves
                XCTAssertEqual(doors.count, 6)
                XCTAssertEqual(leaves.count, 12)
                XCTAssertEqual(leaves.filter { $0.side == .left }.count, 6)
                XCTAssertTrue(leaves.allSatisfy { !$0.windows.isEmpty && $0.travel != 0 })
                count += doors.count
            }
            XCTAssertEqual(count, far ? 0 : 24)
        }
    }
}
