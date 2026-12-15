import XCTest
@testable import GamePresentation

/// Decision 1602: the six-car Meitetsu 2200 series, two reserved-seat cars
/// and four commuter cars in one fixed set.
final class Map3DMeitetsu2200Tests: XCTestCase {
    typealias Train = Map3DMeitetsu2200

    func testTenMeshesKeepTheirFacesAndDimensions() throws {
        let units: [(Train.Unit, Int, Int, Float, Float)] = [
            (.cabSpecial, 3_750, 1_822, 19.415, 4.500),
            (.midSpecial, 2_912, 1_192, 19.600, 4.0385),
            (.midGeneral, 3_472, 1_352, 18.830, 4.0385),
            (.midGeneralPantograph, 3_688, 1_448, 18.830, 4.500),
            (.cabGeneral, 4_162, 1_946, 18.630, 4.500),
        ]
        XCTAssertEqual(Train.encoded.count, 10)
        XCTAssertEqual(Train.meshPalette.count, 13)
        for (unit, near, far, length, height) in units {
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
        XCTAssertEqual(key, "meitetsu2200")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [6, 6, 6])
        let names: [(DisplayLanguage, String)] = [
            (.english, "Meitetsu Series 2200"), (.traditionalChinese, "名鐵 2200 系"), (.japanese, "名鉄2200系"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
    }

    func testSixCarsInOrderWithThreePantographsAndOutwardLamps() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.fourth, .middle, .pantograph, .middle])
            XCTAssertEqual(set.fixedCars, 6)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            // The millimetre grid rounds both ends of the leading cab out by 0.5 mm.
            XCTAssertEqual(row.length, 114.135, accuracy: 0.0021, key)
            let names = ["head", "fourth", "car", "panto", "car", "tail"].map { role in "set-\(key)-\(role)" }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 8))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let models = set.models()
            let lengths: [Float] = [19.415, 19.600, 18.830, 18.830, 18.830, 18.630]
            XCTAssertEqual(lengths.reduce(0, +), 114.135, accuracy: 0.0001)
            for (index, name) in names.enumerated() {
                let car = try XCTUnwrap(models.first { $0.name == name })
                XCTAssertFalse(Map3DTrainMaterial.isStainless(name))
                XCTAssertEqual(car.length, lengths[index], accuracy: 0.0011, name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.700, accuracy: 0.001, name)
                let raised = [0, 3, 5].contains(index)
                XCTAssertEqual(car.maximum.z, raised ? 4.500 : 4.0385, accuracy: 0.0006, name)
                // Car 1's collector head over its back bogie, car 4's toward
                // car 5, and car 6's, turned round, toward car 5 as well.
                let pan = car.vertices.filter { $0.z > 4.1 }
                XCTAssertEqual(pan.isEmpty, !raised, name)
                if index == 0 || index == 3 { XCTAssertTrue(pan.allSatisfy { $0.x < -7.5 }, name) }
                if index == 5 { XCTAssertTrue(pan.allSatisfy { $0.x > 7.5 }, name) }
                let lamps = car.vertices.filter(\.glows)
                switch index {
                case 0:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 9 && $0.color == Map3DTrainStyle.headlamp })
                case 5:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -9 && $0.color == Map3DPalette.lantern })
                default:
                    XCTAssertTrue(lamps.isEmpty, name)
                }
            }
        }
    }

    func testEachCabKeepsItsOwnReachAndOnlyPassengerGlassLights() throws {
        XCTAssertEqual(Train.cabSpecialReach, 2.723)
        XCTAssertEqual(Train.cabGeneralReach, 2.185)
        XCTAssertEqual(Train.glassIndex, 10)
        XCTAssertEqual(Train.meshPalette[9], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[10], Map3DTrainStyle.glass)
        // Saloon and door glass triangles of each car, near and far alike.
        let litTriangles = ["head": 68, "fourth": 68, "car": 64, "panto": 64, "tail": 60]
        for set in Train.registration.sets {
            var panes = 0
            for car in set.models() {
                let unit = try XCTUnwrap(set.unit(of: car.name))
                let reach: Float = unit == "head" ? Train.cabSpecialReach : unit == "tail" ? Train.cabGeneralReach
                    : Map3DTrainLights.cabReach
                XCTAssertEqual(Map3DTrainLights.cabReach(for: car.name), reach, car.name)
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                let glass = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(lit.triangleCount, litTriangles[unit], car.name)
                XCTAssertEqual(lit.vertexCount, glass.count, car.name)
                panes += lit.triangleCount / 2 * (unit == "car" ? 2 : 1)
                for (pane, source) in zip(lit.vertices, glass) {
                    XCTAssertEqual(pane.x, source.x + source.nx * Map3DTrainLights.paneProud, accuracy: 0.0001)
                    XCTAssertEqual(pane.y, source.y + source.ny * Map3DTrainLights.paneProud, accuracy: 0.0001)
                    XCTAssertEqual(pane.z, source.z + source.nz * Map3DTrainLights.paneProud, accuracy: 0.0001)
                }
                // The cab_glass slot (windscreen, crew windows, destination
                // and number boxes) stays dark on every car.
                let dark = car.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.layer != Map3DVertex.trainGlass }
                XCTAssertFalse(dark.isEmpty, car.name)
                XCTAssertTrue(dark.allSatisfy { !$0.glows }, car.name)
                if unit == "head" || unit == "tail" {
                    XCTAssertEqual(dark.count, 3 * (unit == "head" ? (set.far == nil ? 130 : 170) : (set.far == nil ? 106 : 146)), car.name)
                    let sign: Float = unit == "head" ? 1 : -1
                    let limit = car.length / 2 - reach
                    XCTAssertTrue(dark.contains { sign * $0.x > limit }, car.name)
                    XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < limit }, car.name)
                }
            }
            // 34 + 34 + 32 × 3 + 30 panes.
            XCTAssertEqual(panes, 194, set.key)
        }
    }

    func testOneLeafReservedDoorsAndDoubleCommuterDoorsTurnWithTheTail() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit, Int, Float)] = [
            ("head", .cabSpecial, 4, 1.0), ("fourth", .midSpecial, 4, 1.0), ("car", .midGeneral, 6, 1.3),
            ("panto", .midGeneralPantograph, 6, 1.3), ("tail", .cabGeneral, 6, 1.3),
        ]
        var total = 0, leafCount = 0
        for (role, unit, count, width) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(doors.count, count, name)
            XCTAssertEqual(mesh.count, count, name)
            total += count
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, 1.300)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, width, accuracy: 0.0001, name)
                XCTAssertEqual(door.triangles(side: door.side).count, width < 1.15 ? 18 : 38, name)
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
            let model = pack.models[index]
            let rig = try XCTUnwrap(pack.doorRigs[index])
            let double = width >= 1.15
            XCTAssertEqual(rig.leaves.count, double ? 2 * count : count, name)
            leafCount += rig.leaves.count
            let v = rig.mesh.vertices
            for side in [Map3DTrainDoors.Sides.left, .right] {
                let sign: Float = side == .left ? 1 : -1
                let mine = doors.filter { $0.side == sign }
                let leaves = rig.leaves.filter { $0.side == side }
                let travels: [Float] = mine.flatMap { door -> [Float] in
                    let mid = (door.x.lowerBound + door.x.upperBound) / 2
                    return double ? [0.42 * width, -0.42 * width] : [mid >= 0 ? -0.72 : 0.72]
                }
                XCTAssertEqual(leaves.count, travels.count, name)
                for (leaf, travel) in zip(leaves, travels) {
                    XCTAssertEqual(leaf.travel, travel, accuracy: 0.0001, name)
                    XCTAssertFalse(leaf.vertices.isEmpty, name)
                    XCTAssertFalse(leaf.windows.isEmpty, name)
                    // Every leaf stays on its side and inside the car's ends
                    // when fully open.
                    XCTAssertTrue(v[leaf.vertices].allSatisfy {
                        $0.y * sign > 0 && $0.x + travel >= model.minimum.x && $0.x + travel <= model.maximum.x
                    }, name)
                }
                if double {
                    // Each pair splits at its door's centre.
                    for (pair, door) in zip(stride(from: 0, to: leaves.count, by: 2), mine) {
                        let mid = (door.x.lowerBound + door.x.upperBound) / 2
                        for leaf in leaves[pair..<pair + 2] {
                            for range in [leaf.vertices, leaf.windows] {
                                XCTAssertTrue(v[range].allSatisfy { leaf.travel > 0 ? $0.x >= mid - 0.0001 : $0.x <= mid + 0.0001 }, name)
                            }
                        }
                    }
                }
            }
            let far = "set-\(Train.key)Far-\(role)"
            XCTAssertNil(Map3DTrainDoors.definitions[far])
            XCTAssertNil(pack.doorRigs[try XCTUnwrap(pack.index(of: far))])
        }
        // Five meshes: 4 + 4 one-leaf doors and 3 × 6 double doors.
        XCTAssertEqual(total, 26)
        XCTAssertEqual(leafCount, 44)
    }
}
