@testable import GamePresentation
import XCTest

/// Decision 1441. Check the seven source cars and the actual showcase layouts.
final class Map3DKintetsuWave3Tests: XCTestCase {
    func testEveryCarDecodesOnStandardGaugeAtBothDistances() throws {
        XCTAssertEqual(Map3DKintetsu5820.Unit.allCases.count, 3)
        XCTAssertEqual(Map3DKintetsu8A.Unit.allCases.count, 4)
        for unit in Map3DKintetsu5820.Unit.allCases {
            let height: Float = switch unit {
            case .cab: 4.000
            case .middle: 3.950
            case .middlePantograph: 4.700
            }
            try checkCar(unit.rawValue, height: height, registration: Map3DKintetsu5820.registration) {
                Map3DKintetsu5820.model(unit, far: $0)
            }
        }
        for unit in Map3DKintetsu8A.Unit.allCases {
            let height: Float = switch unit {
            case .cab: 3.992
            case .middle: 3.900
            case .cabPantograph, .middlePantograph: 4.700
            }
            try checkCar(unit.rawValue, height: height, registration: Map3DKintetsu8A.registration) {
                Map3DKintetsu8A.model(unit, far: $0)
            }
        }
    }

    private func checkCar(_ name: String, height: Float, registration: Map3DTrainRegistration,
                          decode: (Bool) -> Map3DModelPack.Model?) throws {
        let near = try XCTUnwrap(decode(false), name)
        let far = try XCTUnwrap(decode(true), name)
        XCTAssertEqual(near.name, name)
        XCTAssertEqual(far.name, name + "-far")
        XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, name)
        for car in [near, far] {
            XCTAssertTrue(registration.triangles.contains(car.triangleCount), car.name)
            XCTAssertTrue(registration.length.contains(car.length), car.name)
            XCTAssertEqual(car.length, 20.720, accuracy: 0.001, car.name)
            XCTAssertEqual(car.maximum.y - car.minimum.y, 2.800, accuracy: 0.001, car.name)
            XCTAssertEqual(car.maximum.z, height, accuracy: 0.001, car.name)
            XCTAssertEqual(car.minimum.z, 0, accuracy: 0.001, car.name)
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

    func testTheShowcaseKeepsTheFormationAndOutwardLamps() throws {
        try checkFormation("kintetsu5820", roles: ["head", "panto", "panto", "car", "panto", "tail"], length: 124.320)
        try checkFormation("kintetsu8A", roles: ["head", "panto", "car", "tail"], length: 82.880)
    }

    private func checkFormation(_ key: String, roles: [String], length: Float) throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual(entry.defaultCars, roles.count)
        XCTAssertEqual(entry.fewestCars, roles.count)
        XCTAssertEqual(entry.mostCars, roles.count)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let pack = Map3DModelPack(models: train.sets.flatMap { $0.models() })
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertEqual(set.fixedCars, roles.count)
            XCTAssertTrue(set.ownLengths)
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, length, accuracy: 0.001, setKey)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), roles.map { "set-\(setKey)-\($0)" })
            for (car, role) in zip(cars, roles) {
                let lamps = car.vertices.filter { $0.layer == Map3DVertex.glowing }
                if role == "head" {
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 8 && $0.color == Map3DTrainStyle.headlamp })
                } else if role == "tail" {
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -8 && $0.color == Map3DPalette.lantern })
                } else {
                    XCTAssertTrue(lamps.isEmpty)
                }
                // Car 5 of the 5820 keeps the same pan as cars 2 and 3.
                // Only the 8A's rear cab carries a reversed pan.
                let pan = car.vertices.filter { $0.z > 4.6 }
                if role == "panto" {
                    XCTAssertGreaterThan(try XCTUnwrap(pan.map(\.x).min()), 6, car.name)
                } else if key == "kintetsu8A" && role == "tail" {
                    XCTAssertLessThan(try XCTUnwrap(pan.map(\.x).max()), -6, car.name)
                } else {
                    XCTAssertTrue(pan.isEmpty, car.name)
                }
            }
        }
    }

    func testShowcaseAndStockNames() throws {
        for series in ["5820", "8A"] {
            let key = "kintetsu" + series
            let entry = try XCTUnwrap(Map3DShowcase.entry(key))
            let names: [(DisplayLanguage, String)] = [
                (.english, "Kintetsu Series " + series), (.traditionalChinese, "近鐵 \(series) 系"), (.japanese, "近鉄\(series)系"),
            ]
            for (language, name) in names {
                XCTAssertEqual(entry.name(in: language), name)
                XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
            }
        }
    }

    /// Decision 1596 (REVIEW-L55 P3-6): the 5820 and 8A series take the
    /// slim commuter cab of their batch (the 5200's and 9020's), near and
    /// far.
    func testTheyTakeTheSlimCabOfTheirBatch() {
        for key in [Map3DKintetsu5820.key, Map3DKintetsu8A.key, Map3DKintetsu5200.key, Map3DKintetsu9020.key] {
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim, key)
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key + "Far"), .slim, key)
        }
    }
}
