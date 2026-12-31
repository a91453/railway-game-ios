import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1473 (HANSHIN-8000-INTEGRATE): Hanshin 8000 series refurbished Type IV
/// six-car express unit (`1 Tc1 – 2 M'1 – 3 M1 – 4 M2 – 5 M'2 – 6 Tc2`).
final class Map3DHanshin8000Tests: XCTestCase {
    static let units: [(Map3DHanshin8000.Unit, near: Int, far: Int, length: Float, height: Float)] = [
        (.cab, 4_190, 1_962, 18.980, 4.050),
        (.middlePantograph, 3_364, 1_356, 18.880, 4.650),
    ]

    func testEveryCarDecodesAtTheRealSize() throws {
        XCTAssertEqual(Map3DHanshin8000.Unit.allCases.count, Self.units.count)
        for (unit, nearCount, farCount, length, height) in Self.units {
            let near = try XCTUnwrap(Map3DHanshin8000.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DHanshin8000.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue): no face dropped")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue)-far: no face dropped")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DHanshin8000.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DHanshin8000.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, length, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -length / 2, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.800, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
                XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(car), car.name)
                XCTAssertFalse(car.vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.color != Map3DTrainStyle.glass }, car.name)
            }
        }
    }

    func testCustomCabReachLightsTheFirstNarrowSaloonWindow() throws {
        XCTAssertEqual(Map3DHanshin8000.cabReach, 1.75)
        for far in [false, true] {
            let set = Map3DTrainSet.hanshin8000(far: far)
            let models = set.models()
            XCTAssertEqual(models.map(\.name), ["head", "tail", "panto", "pantoBack"].map { "set-\(set.key)-\($0)" })
            XCTAssertEqual(Map3DTrainLights.cabReach(for: set.headName), 1.75, set.key)
            for car in models {
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                XCTAssertEqual(windows.vertexCount, marked, car.name)
            }
            for (name, sign) in [(set.headName, Float(1)), (set.tailName, -1)] {
                let car = try XCTUnwrap(models.first { $0.name == name })
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                let plain = Map3DModelPack.Model(name: "plain", vertices: car.vertices, minimum: car.minimum, maximum: car.maximum)
                let atDefault = try XCTUnwrap(Map3DTrainLights.windowModel(of: plain))
                XCTAssertGreaterThan(lit.triangleCount, atDefault.triangleCount, "\(name): 1.75 m lights first saloon pane")
                XCTAssertFalse(lit.vertices.filter { $0.x * sign > 6.8 && $0.x * sign < 7.6 }.isEmpty, name)
            }
        }
    }

    func testTheShowcaseKeepsSixCarsMirroredPantographsAndOutwardLamps() throws {
        let key = Map3DHanshin8000.key
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual(entry.defaultCars, 6)
        XCTAssertEqual(entry.fewestCars, 6)
        XCTAssertEqual(entry.mostCars, 6)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let pack = Map3DModelPack(models: train.sets.flatMap { $0.models() })
        let roles = ["head", "panto", "panto", "pantoBack", "pantoBack", "tail"]
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertFalse(set.cycleFromFront, setKey)
            XCTAssertEqual(set.cycle, [.pantograph], setKey)
            XCTAssertTrue(set.ownLengths, setKey)
            XCTAssertEqual(set.fixedCars, 6, setKey)
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 113.480, accuracy: 0.01, setKey)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), roles.map { "set-\(setKey)-\($0)" })
            for (index, (car, role)) in zip(cars, roles).enumerated() {
                let lamps = car.vertices.filter { $0.layer == Map3DVertex.glowing }
                let raised = car.vertices.filter { $0.z > 4.55 }
                switch role {
                case "head":
                    XCTAssertFalse(lamps.isEmpty, car.name)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 8 && $0.color == Map3DTrainStyle.headlamp }, car.name)
                    XCTAssertTrue(raised.isEmpty, car.name)
                case "tail":
                    XCTAssertFalse(lamps.isEmpty, car.name)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -8 && $0.color == Map3DPalette.lantern }, car.name)
                    XCTAssertTrue(raised.isEmpty, car.name)
                case "panto":
                    XCTAssertTrue(lamps.isEmpty, car.name)
                    XCTAssertFalse(raised.isEmpty, "car \(index + 1) pan")
                    XCTAssertTrue(raised.allSatisfy { $0.x > 5 }, "car \(index + 1) pan towards +x")
                case "pantoBack":
                    XCTAssertTrue(lamps.isEmpty, car.name)
                    XCTAssertFalse(raised.isEmpty, "car \(index + 1) pan")
                    XCTAssertTrue(raised.allSatisfy { $0.x < -5 }, "car \(index + 1) pan towards -x")
                default:
                    XCTFail("unexpected role \(role)")
                }
            }
        }
    }

    func testHanshinMainLineRuns8000Alongside1000And5700() throws {
        let main = Map3DRealTrains.formation(system: "hanshin", id: "HS", name: "")
        XCTAssertEqual(main.key, Map3DHanshin1000.key)
        XCTAssertEqual(main.cars, 6)
        XCTAssertEqual(main.alternate, Map3DHanshin5700.key)
        XCTAssertEqual(Map3DRealTrains.formation(of: main, system: "hanshin", number: 0).key, Map3DHanshin1000.key)
        XCTAssertEqual(Map3DRealTrains.formation(of: main, system: "hanshin", number: 1).key, Map3DHanshin5700.key)
        XCTAssertEqual(Map3DRealTrains.formation(of: main, system: "hanshin", number: 2).key, Map3DHanshin8000.key)
        XCTAssertEqual(Map3DRealTrains.formation(of: main, system: "hanshin", number: 2).cars, 6)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "hanshin:HS", number: 2), Map3DHanshin8000.key)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DHanshin8000.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DHanshin8000.key + "Far"), .slim)
    }

    func testItsNames() throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DHanshin8000.key))
        XCTAssertEqual(entry.name(in: .english), "Hanshin 8000 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "阪神 8000 系")
        XCTAssertEqual(entry.name(in: .japanese), "阪神 8000系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHanshin8000.key, in: .english), "Hanshin Series 8000")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHanshin8000.key, in: .traditionalChinese), "阪神 8000 系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHanshin8000.key, in: .japanese), "阪神8000系")
    }
}
