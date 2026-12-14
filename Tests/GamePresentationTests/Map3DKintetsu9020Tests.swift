@testable import GamePresentation
import XCTest

/// Decision 1470. Check the Kintetsu 9020 two-car commuter unit, showcase layout,
/// night windows, pantographs, doors, and names.
final class Map3DKintetsu9020Tests: XCTestCase {
    func testEveryCarDecodesOnStandardGaugeAtBothDistances() throws {
        XCTAssertEqual(Map3DKintetsu9020.Unit.allCases.count, 2)
        for unit in Map3DKintetsu9020.Unit.allCases {
            let height: Float = switch unit {
            case .cab: 4.000
            case .cabPantograph: 4.700
            }
            let near = try XCTUnwrap(Map3DKintetsu9020.model(unit, far: false), unit.rawValue)
            let far = try XCTUnwrap(Map3DKintetsu9020.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DKintetsu9020.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DKintetsu9020.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, 20.720, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.800, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(windows.vertexCount, marked.count, car.name)
            }
        }
    }

    func testTheShowcaseKeepsTheFormationTwinPantographsAndOutwardLamps() throws {
        let key = Map3DKintetsu9020.key
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual(entry.defaultCars, 2)
        XCTAssertEqual(entry.fewestCars, 2)
        XCTAssertEqual(entry.mostCars, 2)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let pack = Map3DModelPack(models: train.sets.flatMap { $0.models() })
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertEqual(set.fixedCars, 2)
            XCTAssertTrue(set.ownLengths)
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 41.440, accuracy: 0.001, setKey)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), ["head", "tail"].map { "set-\(setKey)-\($0)" })
            for (car, role) in zip(cars, ["head", "tail"]) {
                let lamps = car.vertices.filter { $0.layer == Map3DVertex.glowing }
                if role == "head" {
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 8 && $0.color == Map3DTrainStyle.headlamp })
                    let pan = car.vertices.filter { $0.z > 4.6 }
                    XCTAssertFalse(pan.filter { $0.x > 6 }.isEmpty, car.name)
                    XCTAssertFalse(pan.filter { $0.x < -6 }.isEmpty, car.name)
                } else {
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -8 && $0.color == Map3DPalette.lantern })
                    XCTAssertTrue(car.vertices.filter { $0.z > 4.6 }.isEmpty, car.name)
                }
            }
        }
    }

    func testShowcaseAndStockNames() throws {
        let key = Map3DKintetsu9020.key
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        let names: [(DisplayLanguage, String)] = [
            (.english, "Kintetsu Series 9020"),
            (.traditionalChinese, "近鐵 9020 系"),
            (.japanese, "近鉄9020系"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
    }
}
