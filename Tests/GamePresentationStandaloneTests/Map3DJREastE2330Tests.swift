import GameCore
import XCTest
@testable import GamePresentation

/// Decision 1696: JR East's twelve-car E233-0 of the Chuo Line Rapid, its
/// double-deck Green cars 4 and 5 coupled back to back.
final class Map3DJREastE2330Tests: XCTestCase {
    typealias Train = Map3DJREastE2330

    func testEightMeshesKeepTheirFacesAndDimensions() throws {
        let units: [(Train.Unit, Int, Int, Float)] = [
            (.cab, 4_494, 1_872, 4.016),
            (.middle, 3_564, 1_260, 4.016),
            (.middlePantograph, 3_912, 1_464, 4.500),
            (.green, 3_984, 1_720, 4.070),
        ]
        XCTAssertEqual(Train.encoded.count, 8)
        XCTAssertEqual(Train.meshPalette.count, 13)
        for (unit, near, far, height) in units {
            XCTAssertLessThan(far * 2, near)
            for distant in [false, true] {
                let car = try XCTUnwrap(Train.model(unit, far: distant))
                XCTAssertEqual(car.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, distant ? far : near, car.name)
                XCTAssertEqual(car.length, 20.000, accuracy: 0.0011, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.0006, car.name)
                if unit == .green {
                    XCTAssertEqual(car.maximum.y - car.minimum.y, 2.880, accuracy: 0.001, car.name)
                }
                for rail: Float in [-0.5335, 0.5335] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
            }
        }
        // Twelve cars: two cabs, three pantograph cars, five plain middle
        // cars and two Green cars.
        let counts: [Train.Unit: Int] = [.cab: 2, .middlePantograph: 3, .middle: 5, .green: 2]
        XCTAssertEqual(counts.values.reduce(0, +), Train.cars)
        XCTAssertEqual(units.reduce(0) { $0 + $1.1 * counts[$1.0, default: 0] }, 46_512)
        XCTAssertEqual(units.reduce(0) { $0 + $1.2 * counts[$1.0, default: 0] }, 17_876)
    }

    func testOneRegistrationAndOneFixedShowcaseEntryInThreeLanguages() throws {
        let key = Train.key
        XCTAssertEqual(key, "jreastE233_0")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [12, 12, 12])
        let names: [(DisplayLanguage, String)] = [
            (.english, "JR East E233-0 series"), (.traditionalChinese, "JR 東日本 E233 系 0 番台"),
            (.japanese, "JR東日本 E233系0番台"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: key), .dc1500Overhead)
    }

    func testTwelveCarsWithTheGreenCarsBackToBackAndOutwardLamps() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.pantograph, .middle, .centre, .fourth, .middle,
                                       .pantograph, .middle, .middle, .pantograph, .middle])
            XCTAssertEqual(set.fixedCars, 12)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 240.000, accuracy: 0.005, key)
            let roles = ["head", "panto", "car", "centre", "fourth", "car", "panto", "car", "car", "panto", "car", "tail"]
            let names = roles.map { "set-\(key)-\($0)" }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 8))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let models = set.models()
            let green = try XCTUnwrap(Train.model(.green, far: far))
            for (index, name) in names.enumerated() {
                let car = try XCTUnwrap(models.first { $0.name == name })
                XCTAssertEqual(car.length, 20.000, accuracy: 0.0011, name)
                let role = roles[index]
                let height: Float = role == "panto" ? 4.500 : role == "centre" || role == "fourth" ? 4.070 : 4.016
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.0006, name)
                // Only cars 2, 7 and 10 reach above the roofs with a pantograph.
                XCTAssertEqual(car.vertices.contains { $0.z > 4.1 }, role == "panto", name)
                // Car 5 is car 4's mesh turned round.
                if role == "centre" { XCTAssertEqual(car.vertices.map(\.x), green.vertices.map(\.x), name) }
                if role == "fourth" {
                    XCTAssertEqual(car.vertexCount, green.vertexCount, name)
                    XCTAssertEqual(car.minimum.x, -green.maximum.x, accuracy: 0.0001, name)
                    XCTAssertEqual(car.maximum.x, -green.minimum.x, accuracy: 0.0001, name)
                    XCTAssertEqual(car.minimum.y, -green.maximum.y, accuracy: 0.0001, name)
                }
                let lamps = car.vertices.filter(\.glows)
                switch role {
                case "head":
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 9 && $0.color == Map3DTrainStyle.headlamp })
                case "tail":
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -9 && $0.color == Map3DPalette.lantern })
                default:
                    XCTAssertTrue(lamps.isEmpty, name)
                }
            }
        }
    }

    func testFourHundredTwentyPanesLightAndTheCabGlassStaysDark() throws {
        XCTAssertEqual(Train.cabReach, 2.30)
        XCTAssertEqual(Train.glassIndex, 10)
        XCTAssertEqual(Train.meshPalette[9], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[10], Map3DTrainStyle.glass)
        // Saloon and door glass triangles of each car: near panes have rounded
        // corners (120 / 144 / 308 triangles), far panes use 2 triangles each
        // (28 panes a cab, 32 a single-deck middle car, 54 a Green car = 420).
        let nearLitTriangles = ["head": 120, "car": 144, "panto": 144, "centre": 308, "fourth": 308, "tail": 120]
        let farLitTriangles = ["head": 56, "car": 64, "panto": 64, "centre": 108, "fourth": 108, "tail": 56]
        // How many cars of the twelve each role draws.
        let repeats = ["head": 1, "car": 5, "panto": 3, "centre": 1, "fourth": 1, "tail": 1]
        for set in Train.registration.sets {
            let isFar = set.key.hasSuffix("Far")
            let expectedTriangles = isFar ? farLitTriangles : nearLitTriangles
            var totalTriangles = 0
            for car in set.models() {
                let unit = try XCTUnwrap(set.unit(of: car.name))
                XCTAssertEqual(Map3DTrainLights.cabReach(for: car.name), Train.cabReach, car.name)
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                let glass = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(lit.triangleCount, expectedTriangles[unit], car.name)
                XCTAssertEqual(lit.vertexCount, glass.count, car.name)
                totalTriangles += lit.triangleCount * (repeats[unit] ?? 0)
                for (pane, source) in zip(lit.vertices, glass) {
                    XCTAssertEqual(pane.x, source.x + source.nx * Map3DTrainLights.paneProud, accuracy: 0.0001)
                    XCTAssertEqual(pane.y, source.y + source.ny * Map3DTrainLights.paneProud, accuracy: 0.0001)
                    XCTAssertEqual(pane.z, source.z + source.nz * Map3DTrainLights.paneProud, accuracy: 0.0001)
                }
                // The cab_glass slot (windscreen, crew windows, destination
                // boxes) never lights.
                let dark = car.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.layer != Map3DVertex.trainGlass }
                XCTAssertTrue(dark.allSatisfy { !$0.glows }, car.name)
                if unit == "head" || unit == "tail" {
                    XCTAssertFalse(dark.isEmpty, car.name)
                    let sign: Float = unit == "head" ? 1 : -1
                    let limit = car.length / 2 - Train.cabReach
                    XCTAssertTrue(dark.contains { sign * $0.x > limit }, car.name)
                    XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < limit }, car.name)
                }
            }
            if isFar {
                // 28 + 32 × 8 + 54 × 2 + 28 = 420 panes (2 triangles each).
                XCTAssertEqual(totalTriangles / 2, 420, set.key)
            } else {
                // 120 × 2 + 144 × 8 + 308 × 2 = 2,008 rounded-corner glass triangles.
                XCTAssertEqual(totalTriangles, 2_008, set.key)
            }
        }
    }

    func testDoubleDoorsOnEveryCarAndTheGreenCarsOwnWall() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit, Int, Float, Int)] = [
            ("head", .cab, 8, 1.378, 60), ("car", .middle, 8, 1.378, 60), ("panto", .middlePantograph, 8, 1.378, 60),
            ("centre", .green, 4, 1.350, 92), ("fourth", .green, 4, 1.350, 92), ("tail", .cab, 8, 1.378, 60),
        ]
        let repeats = ["head": 1, "car": 5, "panto": 3, "centre": 1, "fourth": 1, "tail": 1]
        var total = 0, leafCount = 0
        for (role, unit, count, wall, triangles) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(doors.count, count, name)
            XCTAssertEqual(mesh.count, count, name)
            total += count * (repeats[role] ?? 0)
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, wall, name)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, 1.30, accuracy: 0.0001, name)
                XCTAssertEqual(door.triangles(side: door.side).count, triangles, name)
                if role == "tail" || role == "fourth" {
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
            XCTAssertEqual(rig.leaves.count, 2 * count, name)
            leafCount += rig.leaves.count * (repeats[role] ?? 0)
            let v = rig.mesh.vertices
            for side in [Map3DTrainDoors.Sides.left, .right] {
                let sign: Float = side == .left ? 1 : -1
                let mine = doors.filter { $0.side == sign }
                let leaves = rig.leaves.filter { $0.side == side }
                let travels: [Float] = mine.flatMap { _ in [0.42 * 1.30, -0.42 * 1.30] }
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
            let far = "set-\(Train.key)Far-\(role)"
            XCTAssertNil(Map3DTrainDoors.definitions[far])
            XCTAssertNil(pack.doorRigs[try XCTUnwrap(pack.index(of: far))])
        }
        // Ten single-deck cars of 8 double doors and two Green cars of 4.
        XCTAssertEqual(total, 88)
        XCTAssertEqual(leafCount, 176)
    }
}
