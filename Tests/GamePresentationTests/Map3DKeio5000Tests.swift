import XCTest
@testable import GamePresentation

/// Decision 1726: Keio's ten-car second 5000 series in the showcase and
/// the running pack.
final class Map3DKeio5000Tests: XCTestCase {
    typealias Train = Map3DKeio5000

    func testSixMeshesKeepEveryTriangleAndTheirDimensions() throws {
        let units: [(Train.Unit, Int, Int, Float, Float)] = [
            (.cab, 4_146, 1_984, 4.070, 10.220), (.middle, 3_000, 1_204, 4.070, 10.000),
            (.middlePantograph, 3_348, 1_408, 4.525, 10.000),
        ]
        XCTAssertEqual(Train.encoded.count, 6)
        XCTAssertEqual(Train.meshPalette.count, 15)
        for (unit, near, far, height, half) in units {
            XCTAssertLessThan(far * 2, near)
            for distant in [false, true] {
                let car = try XCTUnwrap(Train.model(unit, far: distant))
                XCTAssertEqual(car.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, distant ? far : near, car.name)
                XCTAssertEqual(car.minimum.x, -half, accuracy: 0.0006, car.name)
                XCTAssertEqual(car.maximum.x, half, accuracy: 0.0006, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.800, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.0006, car.name)
                // Every wheel tread straddles its rail of the 1,372 mm gauge.
                for rail: Float in [-0.686, 0.686] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
            }
        }
    }

    func testOneRegistrationAndOneFixedShowcaseEntryInThreeLanguages() throws {
        let key = Train.key
        XCTAssertEqual(key, "keio5000")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.372, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [10, 10, 10])
        let names: [(DisplayLanguage, String)] = [
            (.english, "Keio 5000 series"), (.traditionalChinese, "京王 5000 系"), (.japanese, "京王 5000系"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: key), .dc1500Overhead)
        // The garage card names Keio's own gauge, not standard gauge.
        let gauges: [(DisplayLanguage, String)] = [
            (.english, "1,372 mm Scotch gauge"), (.traditionalChinese, "1,372 mm 蘇格蘭軌距"), (.japanese, "1,372 mm 馬車軌間"),
        ]
        for (language, label) in gauges {
            XCTAssertEqual(GarageTrainStories.gaugeLabel(for: key, in: language), label)
        }
    }

    func testTenCarsInOrderWithFivePantographsAndOutwardLamps() throws {
        let pack = Map3DModelPack.standard
        let roles = ["head", "panto", "panto", "car", "car", "panto", "car", "panto", "panto", "tail"]
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.pantograph, .pantograph, .middle, .middle, .pantograph, .middle, .pantograph, .pantograph])
            XCTAssertEqual(set.fixedCars, 10)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 200.880, accuracy: 0.002, key)
            let names = roles.map { "set-\(key)-\($0)" }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 14))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let models = set.models()
            var triangles = 0
            for (index, name) in names.enumerated() {
                let car = try XCTUnwrap(models.first { $0.name == name })
                triangles += car.triangleCount
                let cab = index == 0 || index == 9
                XCTAssertEqual(car.length, cab ? 20.440 : 20.000, accuracy: 0.0011, name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.800, accuracy: 0.001, name)
                let raised = [1, 2, 5, 7, 8].contains(index)
                XCTAssertEqual(car.maximum.z, raised ? 4.525 : 4.070, accuracy: 0.0006, name)
                // Each single-arm pantograph stands over the car's −x
                // bogie; no car with one is turned, so all five face the
                // same way.
                let pan = car.vertices.filter { $0.z > 4.1 }
                XCTAssertEqual(pan.isEmpty, !raised, name)
                if raised { XCTAssertTrue(pan.allSatisfy { $0.x < -5 }, name) }
                let lamps = car.vertices.filter(\.glows)
                switch index {
                case 0:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 9 && $0.color == Map3DTrainStyle.headlamp })
                case 9:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -9 && $0.color == Map3DPalette.lantern })
                default:
                    XCTAssertTrue(lamps.isEmpty, name)
                }
            }
            // The studio's budget for the ten-car far set is 16,500.
            XCTAssertEqual(triangles, far ? 14_620 : 34_032, key)
        }
    }

    /// The panes of a window model: triangles that share a corner belong
    /// to one pane, however many the near mesh's rounded corners add.
    private func panes(in windows: Map3DModelPack.Model) -> Int {
        let faces = windows.vertexCount / 3
        var parent = Array(0..<faces)
        func root(_ face: Int) -> Int {
            var face = face
            while parent[face] != face { parent[face] = parent[parent[face]]; face = parent[face] }
            return face
        }
        var owner: [SIMD3<Int32>: Int] = [:]
        for index in 0..<windows.vertexCount {
            let v = windows.vertices[index]
            let corner = SIMD3(Int32((v.x * 10_000).rounded()), Int32((v.y * 10_000).rounded()), Int32((v.z * 10_000).rounded()))
            if let other = owner[corner] { parent[root(index / 3)] = root(other) } else { owner[corner] = index / 3 }
        }
        return Set((0..<faces).map(root)).count
    }

    func testOnlyPassengerGlassLightsAndBothCabsStayDark() throws {
        XCTAssertEqual(Train.cabReach, 2.40)
        XCTAssertEqual(Train.glassIndex, 12)
        XCTAssertEqual(Train.meshPalette[11], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[12], Map3DTrainStyle.glass)
        // Keio red and the red tail lamps are two slots.
        XCTAssertNotEqual(Train.meshPalette[2], Train.meshPalette[14])
        // Lit saloon, end and door glass triangles: the near panes have
        // rounded corners, the far ones are two triangles each.
        let litTriangles: [Bool: [String: Int]] = [
            false: ["head": 124, "car": 144, "panto": 144, "tail": 124],
            true: ["head": 60, "car": 64, "panto": 64, "tail": 60],
        ]
        for set in Train.registration.sets {
            let far = set.far == nil
            for car in set.models() {
                let unit = try XCTUnwrap(set.unit(of: car.name))
                XCTAssertEqual(Map3DTrainLights.cabReach(for: car.name), Train.cabReach, car.name)
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                let glass = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(lit.triangleCount, litTriangles[far]?[unit], car.name)
                XCTAssertEqual(lit.vertexCount, glass.count, car.name)
                for (pane, source) in zip(lit.vertices, glass) {
                    XCTAssertEqual(pane.x, source.x + source.nx * Map3DTrainLights.paneProud, accuracy: 0.0001)
                    XCTAssertEqual(pane.y, source.y + source.ny * Map3DTrainLights.paneProud, accuracy: 0.0001)
                    XCTAssertEqual(pane.z, source.z + source.nz * Map3DTrainLights.paneProud, accuracy: 0.0001)
                }
                // The cab_glass slot (windscreen, destination display,
                // crew windows) stays dark; only the cab cars have it.
                let dark = car.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.layer != Map3DVertex.trainGlass }
                XCTAssertEqual(dark.isEmpty, unit != "head" && unit != "tail", car.name)
                XCTAssertTrue(dark.allSatisfy { !$0.glows }, car.name)
                if unit == "head" || unit == "tail" {
                    let sign: Float = unit == "head" ? 1 : -1
                    let limit = car.length / 2 - Train.cabReach
                    XCTAssertTrue(dark.contains { sign * $0.x > limit }, car.name)
                    XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < limit }, car.name)
                }
            }
        }
        // 30 panes on each cab car and 32 on each middle car, near and far:
        // 30 × 2 + 32 × 8 = 316.
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            let counts = try row.cars.map { car in
                let lights = try XCTUnwrap(pack.lights[car.model])
                return panes(in: pack.models[try XCTUnwrap(lights.windows)])
            }
            XCTAssertEqual(counts, [30, 32, 32, 32, 32, 32, 32, 32, 32, 30], "far \(far)")
            XCTAssertEqual(counts.reduce(0, +), 316)
        }
    }

    func testOnlyTheNearFormationOpensItsEightyDoubleDoors() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit)] = [
            ("head", .cab), ("car", .middle), ("panto", .middlePantograph), ("tail", .cab),
        ]
        for (role, unit) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(doors.count, 8, name)
            XCTAssertEqual(mesh.count, 8, name)
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, 1.31)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, 1.30, accuracy: 0.0001, name)
                XCTAssertEqual(door.triangles(side: door.side).count, 66, name)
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
            XCTAssertEqual(rig.leaves.count, 16, name)
            let v = rig.mesh.vertices
            for side in [Map3DTrainDoors.Sides.left, .right] {
                let sign: Float = side == .left ? 1 : -1
                let mine = doors.filter { $0.side == sign }
                let leaves = rig.leaves.filter { $0.side == side }
                XCTAssertEqual(leaves.count, 2 * mine.count, name)
                for (pair, door) in zip(stride(from: 0, to: leaves.count, by: 2), mine) {
                    let mid = (door.x.lowerBound + door.x.upperBound) / 2
                    for leaf in leaves[pair..<pair + 2] {
                        XCTAssertEqual(abs(leaf.travel), 0.42 * 1.30, accuracy: 0.0001, name)
                        XCTAssertFalse(leaf.vertices.isEmpty, name)
                        // Each pair splits at its door's centre and stays on
                        // its side and inside the car's ends when fully open.
                        XCTAssertTrue(v[leaf.vertices].allSatisfy {
                            $0.y * sign > 0 && $0.x + leaf.travel >= model.minimum.x && $0.x + leaf.travel <= model.maximum.x
                                && (leaf.travel > 0 ? $0.x >= mid - 0.0001 : $0.x <= mid + 0.0001)
                        }, name)
                    }
                }
            }
        }
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            var total = 0
            for car in row.cars {
                let name = pack.models[car.model].name
                if far {
                    XCTAssertNil(Map3DTrainDoors.definitions[name], name)
                    XCTAssertNil(pack.doorRigs[car.model], name)
                    continue
                }
                total += try XCTUnwrap(Map3DTrainDoors.definitions[name], name).count
            }
            XCTAssertEqual(total, far ? 0 : 80)
        }
    }
}
