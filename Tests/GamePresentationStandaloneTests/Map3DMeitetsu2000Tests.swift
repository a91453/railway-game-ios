import XCTest
@testable import GamePresentation

/// Decision 1555 & 1609 (revision 3): the four-car Meitetsu airport express.
final class Map3DMeitetsu2000Tests: XCTestCase {
    typealias Train = Map3DMeitetsu2000

    func testEightMeshesKeepTheirFacesAndDimensions() throws {
        let units: [(Train.Unit, Int, Int, Float, Float)] = [
            (.cab, 4_330, 1_818, 19.415, 4.0385),
            (.middle, 3_768, 1_360, 19.600, 4.0385),
            (.middlePantograph, 3_984, 1_456, 19.600, 4.500),
            (.cabPantograph, 4_546, 1_914, 19.415, 4.500),
        ]
        XCTAssertEqual(Train.encoded.count, 8)
        XCTAssertEqual(Train.meshPalette.count, 12)
        for (unit, near, far, length, height) in units {
            XCTAssertEqual(unit.isCab, length == 19.415)
            XCTAssertLessThan(far * 2, near)
            for distant in [false, true] {
                let car = try XCTUnwrap(Train.model(unit, far: distant))
                XCTAssertEqual(car.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, distant ? far : near, car.name)
                XCTAssertEqual(car.minimum.x, -length / 2, accuracy: 0.0006, car.name)
                XCTAssertEqual(car.maximum.x, length / 2, accuracy: 0.0006, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.700, accuracy: 0.001, car.name)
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
        XCTAssertEqual(key, "meitetsu2000")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [4, 4, 4])
        let names: [(DisplayLanguage, String)] = [
            (.english, "Meitetsu Series 2000 Mu-Sky"), (.traditionalChinese, "名鐵 2000 系 μSKY"),
            (.japanese, "名鉄2000系 ミュースカイ"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
    }

    func testFixedFormationHasTwoRaisedPantographsAndOutwardLamps() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .airport)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.middle, .pantograph])
            XCTAssertEqual(set.fixedCars, 4)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            // The millimetre grid rounds both ends of each cab out by 0.5 mm.
            XCTAssertEqual(row.length, 78.030, accuracy: 0.0021, key)
            let names = ["head", "car", "panto", "tail"].map { "set-\(key)-\($0)" }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 8))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let models = set.models()
            for (index, name) in names.enumerated() {
                let car = try XCTUnwrap(models.first { $0.name == name })
                XCTAssertFalse(Map3DTrainMaterial.isStainless(name))
                XCTAssertEqual(car.maximum.z, index < 2 ? 4.0385 : 4.500, accuracy: 0.0006, name)
                // The two collector heads face the coupling between cars 3 and 4.
                let pan = car.vertices.filter { $0.z > 4.4 }
                if index == 2 { XCTAssertTrue(pan.allSatisfy { $0.x < -7.5 }, name) }
                if index == 3 { XCTAssertTrue(pan.allSatisfy { $0.x > 7.5 }, name) }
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

    func testOnlyThe152PassengerPanesLightAtNight() throws {
        XCTAssertEqual(Train.cabReach, 2.128)
        XCTAssertEqual(Train.glassIndex, 9)
        XCTAssertEqual(Train.meshPalette[8], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[9], Map3DTrainStyle.glass)
        for set in Train.registration.sets {
            var panes = 0
            for car in set.models() {
                XCTAssertEqual(Map3DTrainLights.cabReach(for: car.name), 2.128)
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                let glass = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(lit.triangleCount, set.far == nil ? 76 : 140, car.name)
                // Near door panes round their corners (80 tris for 8 panes vs 16 far); all 38 panes per car light.
                panes += set.far == nil ? lit.triangleCount / 2 : 38
                XCTAssertEqual(lit.vertexCount, glass.count, car.name)
                for (pane, source) in zip(lit.vertices, glass) {
                    XCTAssertEqual(pane.x, source.x + source.nx * Map3DTrainLights.paneProud, accuracy: 0.0001)
                    XCTAssertEqual(pane.y, source.y + source.ny * Map3DTrainLights.paneProud, accuracy: 0.0001)
                    XCTAssertEqual(pane.z, source.z + source.nz * Map3DTrainLights.paneProud, accuracy: 0.0001)
                }
                if car.name == set.headName || car.name == set.tailName {
                    let sign: Float = car.name == set.headName ? 1 : -1
                    let cab = car.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.layer != Map3DVertex.trainGlass }
                    XCTAssertEqual(cab.count, 3 * (set.far == nil ? 126 : 164), car.name)
                    XCTAssertTrue(cab.allSatisfy { !$0.glows })
                    let limit = car.length / 2 - Train.cabReach
                    XCTAssertTrue(cab.contains { sign * $0.x > limit })
                    XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < limit })
                }
            }
            XCTAssertEqual(panes, 152, set.key)
        }
    }

    func testSixteenDoubleDoorsTurnWithTheTailAndHaveNoFarRig() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit)] = [
            ("head", .cab), ("car", .middle), ("panto", .middlePantograph), ("tail", .cabPantograph),
        ]
        for (role, unit) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(doors.count, 4)
            XCTAssertEqual(mesh.count, 4)
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, 1.300)
                XCTAssertEqual(door.triangles(side: door.side).count, 102)
                if role == "tail" {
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
            XCTAssertEqual(rig.leaves.count, 8, name)
            for side in [Map3DTrainDoors.Sides.left, .right] {
                let leaves = rig.leaves.filter { $0.side == side }
                XCTAssertEqual(leaves.map(\.travel), [0.42, -0.42, 0.42, -0.42], name)
                XCTAssertTrue(leaves.allSatisfy { !$0.vertices.isEmpty && !$0.windows.isEmpty }, name)
            }
            let far = "set-\(Train.key)Far-\(role)"
            XCTAssertNil(Map3DTrainDoors.definitions[far])
            XCTAssertNil(pack.doorRigs[try XCTUnwrap(pack.index(of: far))])
        }
    }
}
