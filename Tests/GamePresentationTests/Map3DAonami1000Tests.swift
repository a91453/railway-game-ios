import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1553 & 1610. Aonami Line 1000 series, Tc2 – M2 – M1 – Tc1 (R3 bogies).
final class Map3DAonami1000Tests: XCTestCase {
    private let key = Map3DAonami1000.key

    func testFourMeshesKeepTheirSizeAndTriangleCounts() throws {
        let units: [(Map3DAonami1000.Unit, Int, Int, Float)] = [
            (.cab, 3_904, 1_628, 4.005), (.middlePantograph, 3_416, 1_448, 4.500),
        ]
        XCTAssertEqual(Map3DAonami1000.encoded.count, 4)
        XCTAssertEqual(Map3DAonami1000.meshPalette.count, 14)
        XCTAssertEqual(Map3DAonami1000.glassIndex, 11)
        for (unit, near, far, height) in units {
            for distant in [false, true] {
                let car = try XCTUnwrap(Map3DAonami1000.model(unit, far: distant))
                XCTAssertEqual(car.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, distant ? far : near, car.name)
                XCTAssertEqual(car.length, 20, accuracy: 0.001, car.name)
                // The 2.805 m body rounds to ±1,403 mm in the encoded mesh.
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.806, accuracy: 0.0005, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.0005, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.0005, car.name)
            }
        }
    }

    func testOneRegistrationAndTheSameNamesInShowcaseAndStock() throws {
        XCTAssertEqual(key, "aonami1000")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(train.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [4, 4, 4])
        let names: [(DisplayLanguage, String)] = [
            (.english, "Aonami 1000 series"), (.traditionalChinese, "あおなみ線 1000 形"), (.japanese, "あおなみ線 1000形"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
    }

    func testFixedFourCarsWithBothPantographsFacingForward() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertEqual(set.far, far ? nil : key + "Far")
            XCTAssertEqual(set.fixedCars, 4)
            XCTAssertTrue(set.ownLengths)
            XCTAssertTrue(set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.pantograph])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: setKey), .slim)
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], cars: [key: 8], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 80, accuracy: 0.001)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), ["head", "panto", "panto", "tail"].map { "set-\(setKey)-\($0)" })
            XCTAssertEqual(cars.map(\.triangleCount).reduce(0, +), far ? 6_152 : 14_640)
            for (index, car) in cars.enumerated() {
                XCTAssertTrue(car.vertices.contains { $0.layer == Map3DVertex.trainSteel }, car.name)
                let shoe = car.vertices.filter { $0.z > 4.49 }
                XCTAssertEqual(!shoe.isEmpty, index == 1 || index == 2, car.name)
                XCTAssertTrue(shoe.allSatisfy { $0.x > 0 }, car.name)
            }
        }
    }

    /// Count disjoint spans along one wall. The same pane can have
    /// different triangulations at the two viewing distances.
    private func panes(_ vertices: [Map3DVertex], side: Float) -> Int {
        var covered = IndexSet()
        for start in stride(from: 0, to: vertices.count, by: 3) where vertices[start].y * side > 0 {
            let x = vertices[start ..< start + 3].map { Int((($0.x + 10) * 1000).rounded()) }
            covered.insert(integersIn: x.min()!...x.max()!)
        }
        return covered.rangeView.count
    }

    func testAll124SaloonPanesLightAndBothCabsStayDark() throws {
        XCTAssertEqual(Map3DAonami1000.cabReach, 1.70)
        for set in Map3DAonami1000.registration.sets {
            let models = set.models()
            var counts: [Int] = []
            for role in ["head", "panto", "panto", "tail"] {
                let car = try XCTUnwrap(models.first { $0.name == "set-\(set.key)-\(role)" })
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                XCTAssertEqual(lit.vertexCount, car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count, car.name)
                let left = panes(lit.vertices, side: 1), right = panes(lit.vertices, side: -1)
                XCTAssertEqual(left, right, car.name)
                counts.append(left + right)
                let lamps = car.vertices.filter { $0.glows }
                if role == "panto" {
                    XCTAssertTrue(lamps.isEmpty)
                } else {
                    let sign: Float = role == "head" ? 1 : -1
                    let colour = role == "head" ? Map3DTrainStyle.headlamp : Map3DPalette.lantern
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x * sign > 9 && $0.color == colour }, car.name)
                    XCTAssertEqual(Map3DTrainLights.cabReach(for: car.name), 1.70)
                    let nearest = try XCTUnwrap(lit.vertices.map { 10 - $0.x * sign }.min())
                    XCTAssertEqual(nearest, 2.120, accuracy: 0.001, car.name)
                }
            }
            XCTAssertEqual(counts, [30, 32, 32, 30])
            XCTAssertEqual(counts.reduce(0, +), 124)
        }
    }

    func testOnlyNearCarsOpenTheir24DoubleDoors() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            var total = 0
            for car in row.cars {
                let name = pack.models[car.model].name
                let doors = Map3DTrainDoors.definitions[name]
                let rig = pack.doorRigs[car.model]
                if far {
                    XCTAssertNil(doors, name)
                    XCTAssertNil(rig, name)
                } else {
                    XCTAssertEqual(try XCTUnwrap(doors).count, 6, name)
                    let leaves = try XCTUnwrap(rig).leaves
                    XCTAssertEqual(leaves.filter { $0.side == .left }.count, 6)
                    XCTAssertEqual(leaves.filter { $0.side == .right }.count, 6)
                }
                total += doors?.count ?? 0
            }
            XCTAssertEqual(total, far ? 0 : 24)
        }
    }
}
