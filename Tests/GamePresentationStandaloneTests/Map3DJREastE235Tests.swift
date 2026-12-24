import XCTest
@testable import GamePresentation

/// Decision 1691: the eleven-car JR East E235 series 0 of the Yamanote
/// Line in the showcase and the running pack.
final class Map3DJREastE235Tests: XCTestCase {
    typealias Train = Map3DJREastE235

    func testSixMeshesKeepEveryTriangleAndTheirDimensions() throws {
        let units: [(Train.Unit, Int, Int, Float)] = [
            (.cab, 4_612, 1_878, 4.016), (.middle, 3_076, 1_416, 4.016), (.middlePantograph, 3_424, 1_620, 4.500),
        ]
        XCTAssertEqual(Train.encoded.count, 6)
        XCTAssertEqual(Train.meshPalette.count, 14)
        for (unit, near, far, height) in units {
            XCTAssertLessThan(far * 2, near)
            for distant in [false, true] {
                let car = try XCTUnwrap(Train.model(unit, far: distant))
                XCTAssertEqual(car.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, distant ? far : near, car.name)
                XCTAssertEqual(car.minimum.x, -10.000, accuracy: 0.0006, car.name)
                XCTAssertEqual(car.maximum.x, 10.000, accuracy: 0.0006, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.950, accuracy: 0.001, car.name)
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
        XCTAssertEqual(key, "jreastE235")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [11, 11, 11])
        let names: [(DisplayLanguage, String)] = [
            (.english, "JR East E235 series"), (.traditionalChinese, "JR 東日本 E235 系"), (.japanese, "JR東日本 E235系"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: key), .dc1500Overhead)
    }

    func testElevenCarsInOrderWithThreePantographsAndOutwardLamps() throws {
        let pack = Map3DModelPack.standard
        let roles = ["head", "car", "panto", "car", "car", "panto", "car", "car", "panto", "car", "tail"]
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.middle, .pantograph, .middle])
            XCTAssertEqual(set.fixedCars, 11)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 220.000, accuracy: 0.002, key)
            let names = roles.map { "set-\(key)-\($0)" }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 14))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let models = set.models()
            var triangles = 0
            for (index, name) in names.enumerated() {
                let car = try XCTUnwrap(models.first { $0.name == name })
                triangles += car.triangleCount
                XCTAssertEqual(car.length, 20.000, accuracy: 0.0011, name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.950, accuracy: 0.001, name)
                let raised = [2, 5, 8].contains(index)
                XCTAssertEqual(car.maximum.z, raised ? 4.500 : 4.016, accuracy: 0.0006, name)
                // Each PS33H stands over the car's −x bogie; no car with
                // one is turned, so all three face the same way.
                let pan = car.vertices.filter { $0.z > 4.1 }
                XCTAssertEqual(pan.isEmpty, !raised, name)
                if raised { XCTAssertTrue(pan.allSatisfy { $0.x < -5 }, name) }
                let lamps = car.vertices.filter(\.glows)
                switch index {
                case 0:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 9 && $0.color == Map3DTrainStyle.headlamp })
                case 10:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -9 && $0.color == Map3DPalette.lantern })
                default:
                    XCTAssertTrue(lamps.isEmpty, name)
                }
            }
            // The studio's budget for the eleven-car far set is 18,000.
            XCTAssertEqual(triangles, far ? 17_112 : 37_952, key)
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
        XCTAssertEqual(Train.cabReach, 2.30)
        XCTAssertEqual(Train.glassIndex, 11)
        XCTAssertEqual(Train.meshPalette[10], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[11], Map3DTrainStyle.glass)
        // Lit saloon, end and door glass triangles: the near panes have
        // rounded corners, the far ones are two triangles each.
        let litTriangles: [Bool: [String: Int]] = [
            false: ["head": 120, "car": 144, "panto": 144, "tail": 120],
            true: ["head": 56, "car": 64, "panto": 64, "tail": 56],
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
                // The cab_glass slot (windscreen, destination displays,
                // crew windows, side displays) stays dark on every car.
                let dark = car.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.layer != Map3DVertex.trainGlass }
                XCTAssertFalse(dark.isEmpty, car.name)
                XCTAssertTrue(dark.allSatisfy { !$0.glows }, car.name)
                if unit == "head" || unit == "tail" {
                    let sign: Float = unit == "head" ? 1 : -1
                    let limit = car.length / 2 - Train.cabReach
                    XCTAssertTrue(dark.contains { sign * $0.x > limit }, car.name)
                    XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < limit }, car.name)
                }
            }
        }
        // 28 panes on each cab car and 32 on each middle car, near and far:
        // 28 × 2 + 32 × 9 = 344.
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            let counts = try row.cars.map { car in
                let lights = try XCTUnwrap(pack.lights[car.model])
                return panes(in: pack.models[try XCTUnwrap(lights.windows)])
            }
            XCTAssertEqual(counts, [28, 32, 32, 32, 32, 32, 32, 32, 32, 32, 28], "far \(far)")
            XCTAssertEqual(counts.reduce(0, +), 344)
        }
    }

    func testOnlyTheNearFormationOpensItsEightyEightDoubleDoors() throws {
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
                XCTAssertEqual(door.wall, 1.341)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, 1.30, accuracy: 0.0001, name)
                XCTAssertEqual(door.triangles(side: door.side).count, 60, name)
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
            XCTAssertEqual(total, far ? 0 : 88)
        }
    }
}
