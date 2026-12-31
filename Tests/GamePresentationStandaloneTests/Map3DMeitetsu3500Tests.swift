import XCTest
@testable import GamePresentation

/// Decision 1600: Meitetsu's fixed four-car 3500 series.
final class Map3DMeitetsu3500Tests: XCTestCase {
    typealias Train = Map3DMeitetsu3500

    func testFourMeshesKeepTheirFacesAndDimensions() throws {
        let units: [(Train.Unit, Int, Int, Float, Float)] = [
            (.cab, 3_914, 1_766, 18.950, 3.880),
            (.middlePantograph, 3_544, 1_392, 18.830, 4.500),
        ]
        XCTAssertEqual(Train.encoded.count, 4)
        XCTAssertEqual(Train.meshPalette.count, 13)
        for (unit, near, far, length, height) in units {
            XCTAssertEqual(unit.isCab, unit == .cab)
            XCTAssertLessThan(far * 2, near)
            for distant in [false, true] {
                let car = try XCTUnwrap(Train.model(unit, far: distant))
                XCTAssertEqual(car.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, distant ? far : near, car.name)
                XCTAssertEqual(car.minimum.x, -length / 2, accuracy: 0.0006, car.name)
                XCTAssertEqual(car.maximum.x, length / 2, accuracy: 0.0006, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.740, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.0006, car.name)
                for rail: Float in [-0.5335, 0.5335] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
            }
        }
    }

    func testOneRegistrationAndOneFixedShowcaseEntryInThreeLanguages() throws {
        let key = Train.key
        XCTAssertEqual(key, "meitetsu3500")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [4, 4, 4])
        let names: [(DisplayLanguage, String)] = [
            (.english, "Meitetsu Series 3500"), (.traditionalChinese, "名鐵 3500 系"), (.japanese, "名鉄3500系"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
    }

    func testCarsThreeAndFourTurnAndOnlyTheOuterEndsLight() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.pantograph, .centre])
            XCTAssertEqual(set.fixedCars, 4)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 75.560, accuracy: 0.002, key)
            let names = ["head", "panto", "centre", "tail"].map { "set-\(key)-" + $0 }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 8))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let models = set.models()
            for (index, name) in names.enumerated() {
                let car = try XCTUnwrap(models.first { $0.name == name })
                XCTAssertFalse(Map3DTrainMaterial.isStainless(name))
                XCTAssertEqual(car.maximum.z, [1, 2].contains(index) ? 4.500 : 3.880, accuracy: 0.0006, name)
                // Car 2's pantograph faces car 1, car 3's (turned) faces car 4.
                let pan = car.vertices.filter { $0.z > 4.4 }
                if index == 1 { XCTAssertTrue(!pan.isEmpty && pan.allSatisfy { $0.x > 5 }, name) }
                if index == 2 { XCTAssertTrue(!pan.isEmpty && pan.allSatisfy { $0.x < -5 }, name) }
                let lamps = car.vertices.filter(\.glows)
                switch index {
                case 0:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 8 && $0.color == Map3DTrainStyle.headlamp })
                case 3:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -8 && $0.color == Map3DPalette.lantern })
                default:
                    XCTAssertTrue(lamps.isEmpty)
                }
            }
        }
    }

    func testOnlyPassengerGlassLightsAtNight() throws {
        XCTAssertEqual(Train.cabReach, 1.810)
        XCTAssertEqual(Train.glassIndex, 10)
        XCTAssertEqual(Train.meshPalette[9], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[10], Map3DTrainStyle.glass)
        for set in Train.registration.sets {
            let near = set.far != nil
            var triangles = 0
            for car in set.models() {
                let cab = car.name == set.headName || car.name == set.tailName
                XCTAssertEqual(Map3DTrainLights.cabReach(for: car.name), 1.810)
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                let glass = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(lit.triangleCount, cab ? (near ? 164 : 68) : (near ? 168 : 72), car.name)
                // The fallback middle car is not one of the four cars drawn.
                if car.name != set.middleName { triangles += lit.triangleCount }
                XCTAssertEqual(lit.vertexCount, glass.count, car.name)
                let dark = car.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.layer != Map3DVertex.trainGlass }
                XCTAssertEqual(dark.count, 3 * (cab ? (near ? 106 : 90) : 28), car.name)
                XCTAssertTrue(dark.allSatisfy { !$0.glows })
                if cab {
                    let sign: Float = car.name == set.headName ? 1 : -1
                    let limit = car.length / 2 - Train.cabReach
                    XCTAssertTrue(dark.contains { sign * $0.x > limit })
                    XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < limit })
                }
            }
            XCTAssertEqual(triangles, near ? 664 : 280, set.key)
        }
    }

    func testTwentyFourDoubleDoorsTurnWithCarsThreeAndFourAndHaveNoFarRig() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit, Bool)] = [
            ("head", .cab, false), ("car", .middlePantograph, false), ("panto", .middlePantograph, false),
            ("centre", .middlePantograph, true), ("tail", .cab, true),
        ]
        for (role, unit, turned) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(doors.count, 6)
            XCTAssertEqual(mesh.map(\.side), [1, 1, 1, -1, -1, -1])
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, 1.281)
                XCTAssertEqual(door.triangles(side: door.side).count, 108)
                if turned {
                    XCTAssertEqual(door.x, -source.x.upperBound ... -source.x.lowerBound)
                    XCTAssertEqual(door.side, -source.side)
                    XCTAssertEqual(door.left, source.right)
                    XCTAssertEqual(door.right, source.left)
                } else {
                    XCTAssertEqual(door, source)
                }
            }
            let index = try XCTUnwrap(pack.index(of: name))
            let rig = try XCTUnwrap(pack.doorRigs[index])
            XCTAssertEqual(rig.leaves.count, 12, name)
            for side in [Map3DTrainDoors.Sides.left, .right] {
                let leaves = rig.leaves.filter { $0.side == side }
                XCTAssertEqual(leaves.count, 6, name)
                XCTAssertTrue(leaves.allSatisfy { abs(abs($0.travel) - 0.546) < 0.001 }, name)
                XCTAssertTrue(leaves.allSatisfy { !$0.vertices.isEmpty && !$0.windows.isEmpty }, name)
            }
            let far = "set-\(Train.key)Far-\(role)"
            XCTAssertNil(Map3DTrainDoors.definitions[far])
            XCTAssertNil(pack.doorRigs[try XCTUnwrap(pack.index(of: far))])
        }
    }
}
