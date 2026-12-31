import XCTest
@testable import GamePresentation

/// Decision 1695: the ten-car JR East E233 series 1000 of the
/// Keihin-Tohoku and Negishi Lines in the showcase and the running pack.
final class Map3DJREastE2331000Tests: XCTestCase {
    typealias Train = Map3DJREastE2331000

    func testSixMeshesKeepEveryTriangleAndTheirDimensions() throws {
        let units: [(Train.Unit, Int, Int, Float)] = [
            (.cab, 4_338, 1_944, 4.016), (.middle, 3_416, 1_356, 4.016), (.middlePantograph, 3_752, 1_560, 4.500),
        ]
        XCTAssertEqual(Train.encoded.count, 6)
        XCTAssertEqual(Train.meshPalette.count, 13)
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
        XCTAssertEqual(key, "jreastE233_1000")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [10, 10, 10])
        let names: [(DisplayLanguage, String)] = [
            (.english, "JR East E233-1000 series"), (.traditionalChinese, "JR 東日本 E233 系 1000 番台"),
            (.japanese, "JR東日本 E233系1000番台"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: key), .dc1500Overhead)
    }

    func testTenCarsInOrderWithThreePantographsAndOutwardLamps() throws {
        let pack = Map3DModelPack.standard
        // Car 10 (the Omiya end) leads; cars 8, 6 and 3 carry the pantographs.
        let roles = ["head", "car", "panto", "car", "panto", "car", "car", "panto", "car", "tail"]
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.middle, .pantograph, .middle, .pantograph, .middle, .middle, .pantograph, .middle])
            XCTAssertEqual(set.fixedCars, 10)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 200.000, accuracy: 0.002, key)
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
                let raised = [2, 4, 7].contains(index)
                XCTAssertEqual(car.maximum.z, raised ? 4.500 : 4.016, accuracy: 0.0006, name)
                // Each PS33D stands over its car's −x half; no car with one
                // is turned, so all three face the same way.
                let pan = car.vertices.filter { $0.z > 4.1 }
                XCTAssertEqual(pan.isEmpty, !raised, name)
                if raised { XCTAssertTrue(pan.allSatisfy { $0.x < 0 }, name) }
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
            XCTAssertEqual(triangles, far ? 15_348 : 37_012, key)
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
        XCTAssertEqual(Train.glassIndex, 10)
        XCTAssertEqual(Train.meshPalette[9], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[10], Map3DTrainStyle.glass)
        for set in Train.registration.sets {
            for car in set.models() {
                let unit = try XCTUnwrap(set.unit(of: car.name))
                XCTAssertEqual(Map3DTrainLights.cabReach(for: car.name), Train.cabReach, car.name)
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                let glass = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(lit.vertexCount, glass.count, car.name)
                for (pane, source) in zip(lit.vertices, glass) {
                    XCTAssertEqual(pane.x, source.x + source.nx * Map3DTrainLights.paneProud, accuracy: 0.0001)
                    XCTAssertEqual(pane.y, source.y + source.ny * Map3DTrainLights.paneProud, accuracy: 0.0001)
                    XCTAssertEqual(pane.z, source.z + source.nz * Map3DTrainLights.paneProud, accuracy: 0.0001)
                }
                // The cab_glass slot (windscreen, destination displays,
                // crew windows and the roof-side displays every car has)
                // stays dark on every car.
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
        // 28 × 2 + 32 × 8 = 312, as the studio's check counted.
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            let counts = try row.cars.map { car in
                let lights = try XCTUnwrap(pack.lights[car.model])
                return panes(in: pack.models[try XCTUnwrap(lights.windows)])
            }
            XCTAssertEqual(counts, [28, 32, 32, 32, 32, 32, 32, 32, 32, 28], "far \(far)")
            XCTAssertEqual(counts.reduce(0, +), 312)
        }
    }

    func testOnlyTheNearFormationOpensItsEightyDoubleDoors() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit)] = [
            ("head", .cab), ("car", .middle), ("panto", .middlePantograph), ("tail", .cab),
        ]
        // Door centres along each side: the cab's fourth door stands
        // further back to leave room for the crew door.
        let centres: [Train.Unit: [Float]] = [
            .cab: [-7.23, -2.41, 2.41, 6.15], .middle: [-7.23, -2.41, 2.41, 7.23], .middlePantograph: [-7.23, -2.41, 2.41, 7.23],
        ]
        for (role, unit) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(doors.count, 8, name)
            XCTAssertEqual(mesh.count, 8, name)
            for side: Float in [-1, 1] {
                let mid = mesh.filter { $0.side == side }.map { ($0.x.lowerBound + $0.x.upperBound) / 2 }
                XCTAssertEqual(mid.count, 4, name)
                for (found, expected) in zip(mid.sorted(), try XCTUnwrap(centres[unit])) {
                    XCTAssertEqual(found, expected, accuracy: 0.0001, name)
                }
            }
            let leafTriangles = Set(mesh.map { $0.triangles(side: $0.side).count })
            XCTAssertEqual(leafTriangles.count, 1, name)
            XCTAssertGreaterThan(try XCTUnwrap(leafTriangles.first), 0, name)
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, 1.378)
                XCTAssertEqual(door.z, 1.14...2.9)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, 1.30, accuracy: 0.0001, name)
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
