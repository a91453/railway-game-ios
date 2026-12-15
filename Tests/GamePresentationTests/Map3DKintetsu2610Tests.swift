@testable import GamePresentation
import XCTest

/// Decision 1588. Kintetsu Nagoya Line 2610 series, Tc ク2710 – M モ2660 –
/// T サ2760 – Mc モ2610.
final class Map3DKintetsu2610Tests: XCTestCase {
    private let key = Map3DKintetsu2610.key

    func testRevisionThreeMeshesKeepEveryTriangleAndTheCarEnvelope() throws {
        XCTAssertEqual(Map3DKintetsu2610.meshPalette.count, 12)
        let units: [(Map3DKintetsu2610.Unit, Int, Int, Float)] = [
            (.tc, 4_400, 1_960, 4.040),
            (.m, 3_956, 1_656, 4.700),
            (.t, 3_280, 1_384, 4.030),
            (.mc, 4_700, 2_084, 4.700),
        ]
        XCTAssertEqual(Map3DKintetsu2610.Unit.allCases, units.map { $0.0 })
        XCTAssertEqual(Map3DKintetsu2610.Unit.allCases.filter(\.isCab), [.tc, .mc])
        for (unit, nearCount, farCount, height) in units {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DKintetsu2610.model(unit, far: far))
                XCTAssertEqual(car.name, unit.rawValue + (far ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, far ? farCount : nearCount, car.name)
                XCTAssertEqual(car.length, 20.720, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.740, accuracy: 0.001, car.name)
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
        XCTAssertEqual(key, "kintetsu2610")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(train.showcase, [entry])
        XCTAssertEqual(Map3DShowcase.catalog.filter { $0.key == key }, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [4, 4, 4])
        let names: [(DisplayLanguage, String)] = [
            (.english, "Kintetsu Series 2610"), (.traditionalChinese, "近鐵 2610 系"), (.japanese, "近鉄2610系"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
    }

    func testFixedFormationPutsThreePT42sOnCarsTwoAndFour() throws {
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertEqual(set.fixedCars, 4)
            XCTAssertTrue(set.ownLengths)
            XCTAssertTrue(set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.pantograph, .middle])
            XCTAssertEqual(set.far, far ? nil : key + "Far")
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: setKey), .slim)
            let pack = Map3DModelPack(models: set.models())
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], cars: [key: 10], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 82.880, accuracy: 0.001, setKey)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), ["head", "panto", "car", "tail"].map { "set-\(setKey)-\($0)" })
            for (car, height) in zip(cars, [Float(4.040), 4.700, 4.030, 4.700]) {
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.001, car.name)
            }
            XCTAssertEqual(cars.reduce(0) { $0 + $1.triangleCount }, far ? 7_084 : 16_336)
            for car in cars {
                XCTAssertFalse(Map3DTrainMaterial.isStainless(car.name))
                let shoes = car.vertices.filter { $0.z > 4.699 }
                switch car.name {
                case set.pantographName:
                    // モ2660 raises a PT42 over each end.
                    XCTAssertTrue(shoes.contains { $0.x > 5 }, car.name)
                    XCTAssertTrue(shoes.contains { $0.x < -5 }, car.name)
                case set.tailName:
                    // モ2610 turned: its one PT42 is over the end facing car 3.
                    XCTAssertFalse(shoes.isEmpty, car.name)
                    XCTAssertTrue(shoes.allSatisfy { $0.x > 5 }, car.name)
                default:
                    XCTAssertTrue(shoes.isEmpty, car.name)
                }
                let lamps = car.vertices.filter { $0.layer == Map3DVertex.glowing }
                switch car.name {
                case set.headName:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 8 && $0.color == Map3DTrainStyle.headlamp }, car.name)
                case set.tailName:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -8 && $0.color == Map3DPalette.lantern }, car.name)
                default:
                    XCTAssertTrue(lamps.isEmpty, car.name)
                }
            }
        }
    }

    /// Count each connected patch of lit glass once.
    private func panes(_ model: Map3DModelPack.Model) -> Int {
        var patches: [Set<Map3DPoint>] = []
        for i in stride(from: 0, to: model.vertexCount, by: 3) {
            var points: Set = [model.vertices[i].position, model.vertices[i + 1].position, model.vertices[i + 2].position]
            for j in patches.indices.reversed() where !patches[j].isDisjoint(with: points) {
                points.formUnion(patches.remove(at: j))
            }
            patches.append(points)
        }
        return patches.count
    }

    func testOnlySlotNineLightsAndTheCabGlassStaysDark() throws {
        XCTAssertEqual(Map3DKintetsu2610.glassIndex, 9)
        XCTAssertEqual(Map3DKintetsu2610.meshPalette[8], Map3DTrainStyle.glass)
        XCTAssertEqual(Map3DKintetsu2610.meshPalette[9], Map3DTrainStyle.glass)
        XCTAssertEqual(Map3DKintetsu2610.cabReach, 1.40)
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            var counts: [Int] = []
            for car in row.cars {
                let body = pack.models[car.model]
                XCTAssertEqual(Map3DTrainLights.cabReach(for: body.name), 1.40)
                let lit = pack.models[try XCTUnwrap(pack.lights[car.model]?.windows)]
                let glass = body.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(lit.vertexCount, glass.count, body.name)
                // Nothing at the cab ends lights: the windscreen and the
                // crew windows are slot 8.
                if body.name.hasSuffix("-head") || body.name.hasSuffix("-tail") {
                    let sign: Float = body.name.hasSuffix("-head") ? 1 : -1
                    let cab = body.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.x * sign > 9.5 }
                    XCTAssertFalse(cab.isEmpty, body.name)
                    XCTAssertTrue(cab.allSatisfy { $0.layer == Map3DVertex.plain }, body.name)
                }
                counts.append(panes(lit))
            }
            XCTAssertEqual(counts, [32, 32, 31, 32])
            XCTAssertEqual(counts.reduce(0, +), 127)
        }
    }

    func testOnlyNearCarsOpenFourDoubleDoorsPerSide() throws {
        let pack = Map3DModelPack.standard
        let table = Map3DTrainDoors.definitions
        let mc = try XCTUnwrap(Map3DTrainDoorTable.doors["kintetsu-2610-mc"])
        let tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(tail.map(\.x), mc.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.side), mc.map { -$0.side })
        XCTAssertEqual(tail.map(\.left), mc.map(\.right))
        XCTAssertEqual(tail.map(\.right), mc.map(\.left))
        for (role, mesh) in [("head", "tc"), ("panto", "m"), ("car", "t")] {
            XCTAssertEqual(table["set-\(key)-\(role)"], Map3DTrainDoorTable.doors["kintetsu-2610-\(mesh)"], role)
        }
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            var count = 0
            for car in row.cars {
                let name = pack.models[car.model].name
                if far {
                    XCTAssertNil(pack.doorRigs[car.model], name)
                    XCTAssertNil(table[name], name)
                    continue
                }
                let doors = try XCTUnwrap(table[name], name)
                let leaves = try XCTUnwrap(pack.doorRigs[car.model], name).leaves
                XCTAssertEqual(doors.count, 8, name)
                XCTAssertTrue(doors.allSatisfy { !$0.crew && $0.wall == 1.280 }, name)
                XCTAssertEqual(leaves.count, 16, name)
                XCTAssertEqual(leaves.filter { $0.side == .left }.count, 8, name)
                XCTAssertTrue(leaves.allSatisfy { !$0.windows.isEmpty && $0.travel != 0 }, name)
                count += doors.count
            }
            XCTAssertEqual(count, far ? 0 : 32)
        }
    }
}
