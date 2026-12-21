import XCTest
@testable import GamePresentation

/// Decision 1757: Tokyu's ten-car 2020 series of the Den-en-toshi Line in
/// the showcase and the running pack.
final class Map3DTokyu2020Tests: XCTestCase {
    typealias Train = Map3DTokyu2020

    func testEightMeshesKeepEveryTriangleAndTheirDimensions() throws {
        let units: [(Train.Unit, Int, Int, Float, Float)] = [
            (.cab, 4_694, 1_924, 4.046, 10.235), (.middle, 2_624, 1_016, 4.046, 10.000),
            (.middlePantograph, 2_948, 1_220, 4.500, 10.000), (.middleTwoPantographs, 3_284, 1_424, 4.500, 10.000),
        ]
        XCTAssertEqual(Train.encoded.count, 8)
        XCTAssertEqual(Train.meshPalette.count, 15)
        for (unit, near, far, height, half) in units {
            XCTAssertLessThan(far * 2, near)
            for distant in [false, true] {
                let car = try XCTUnwrap(Train.model(unit, far: distant))
                XCTAssertEqual(car.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, distant ? far : near, car.name)
                XCTAssertEqual(car.minimum.x, -half, accuracy: 0.0006, car.name)
                XCTAssertEqual(car.maximum.x, half, accuracy: 0.0006, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.788, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.0006, car.name)
                // Every wheel tread straddles its rail of the 1,067 mm gauge.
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
        XCTAssertEqual(key, "tokyu2020")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [10, 10, 10])
        let names: [(DisplayLanguage, String)] = [
            (.english, "Tokyu 2020 series"), (.traditionalChinese, "東急電鐵 2020 系"), (.japanese, "東急 2020系"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: key), .dc1500Overhead)
        // The garage card names the narrow gauge.
        let gauges: [(DisplayLanguage, String)] = [
            (.english, "1,067 mm narrow gauge"), (.traditionalChinese, "1,067 mm 窄軌"), (.japanese, "1,067 mm 狭軌"),
        ]
        for (language, label) in gauges {
            XCTAssertEqual(GarageTrainStories.gaugeLabel(for: key, in: language), label)
        }
    }

    func testTenCarsInOrderWithFivePantographsAndOutwardLamps() throws {
        let pack = Map3DModelPack.standard
        let roles = ["head", "panto", "car", "car", "centre", "car", "car", "panto", "car", "tail"]
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.pantograph, .middle, .middle, .centre, .middle, .middle, .pantograph, .middle])
            XCTAssertEqual(set.fixedCars, 10)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 200.940, accuracy: 0.002, key)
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
                XCTAssertEqual(car.length, cab ? 20.470 : 20.000, accuracy: 0.0011, name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.788, accuracy: 0.001, name)
                let raised = [1, 4, 7].contains(index)
                XCTAssertEqual(car.maximum.z, raised ? 4.500 : 4.046, accuracy: 0.0006, name)
                // Cars 9 and 3 carry a single-arm pantograph over each end
                // and car 6 one over its −x (Shibuya) end; no car with one
                // is turned.
                let pan = car.vertices.filter { $0.z > 4.1 }
                XCTAssertEqual(pan.isEmpty, !raised, name)
                if index == 4 { XCTAssertTrue(pan.allSatisfy { $0.x < -5 }, name) }
                if index == 1 || index == 7 {
                    XCTAssertTrue(pan.allSatisfy { abs($0.x) > 5 }, name)
                    XCTAssertTrue(pan.contains { $0.x > 5 } && pan.contains { $0.x < -5 }, name)
                }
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
            // The studio's budget for the ten-car far set is 16,100.
            XCTAssertEqual(triangles, far ? 12_996 : 32_024, key)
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
        XCTAssertEqual(Train.cabReach, 2.00)
        XCTAssertEqual(Train.glassIndex, 12)
        XCTAssertEqual(Train.meshPalette[11], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[12], Map3DTrainStyle.glass)
        // The white nose and the green band are slots of their own.
        XCTAssertNotEqual(Train.meshPalette[0], Train.meshPalette[1])
        // Lit saloon, end and door glass triangles: the near panes have
        // rounded corners, the far ones are two triangles each.
        let litTriangles: [Bool: [String: Int]] = [
            false: ["head": 124, "car": 144, "panto": 144, "centre": 144, "tail": 124],
            true: ["head": 60, "car": 64, "panto": 64, "centre": 64, "tail": 60],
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
                // The cab_glass slot (windscreen and crew windows) stays
                // dark; only the cab cars have it.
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
            ("head", .cab), ("car", .middle), ("panto", .middleTwoPantographs), ("centre", .middlePantograph), ("tail", .cab),
        ]
        for (role, unit) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(doors.count, 8, name)
            XCTAssertEqual(mesh.count, 8, name)
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, 1.304)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, 1.30, accuracy: 0.0001, name)
                XCTAssertEqual(door.triangles(side: door.side).count, 50, name)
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
