import XCTest
@testable import GamePresentation

/// Decision 1697: the fifteen-car (10 + 5) JR East E233-3000 of the
/// Tokaido Line in the showcase and the running pack.
final class Map3DJREastE2333000Tests: XCTestCase {
    typealias Train = Map3DJREastE2333000

    /// Each car of the formation from the front: its role in the set, its
    /// mesh and whether it is turned round.
    static let formation: [(role: String, unit: Train.Unit, turned: Bool)] = [
        ("head", .cab, false), ("car", .middle, false), ("panto", .middlePantograph, false),
        ("centre", .green, false), ("fourth", .green, true), ("car", .middle, false),
        ("car", .middle, false), ("panto", .middlePantograph, false), ("car", .middle, false),
        ("fifth", .cab, true), ("sixth", .cab, false), ("car", .middle, false),
        ("panto", .middlePantograph, false), ("car", .middle, false), ("tail", .cab, true),
    ]

    func testEightMeshesKeepEveryTriangleAndTheirDimensions() throws {
        let units: [(Train.Unit, Int, Int, Float, Float, Float)] = [
            (.cab, 4_720, 1_950, 20.000, 2.950, 4.016),
            (.middle, 3_704, 1_356, 20.000, 2.950, 4.016),
            (.middlePantograph, 4_040, 1_560, 20.000, 2.950, 4.500),
            (.green, 4_072, 1_736, 20.500, 2.900, 4.070),
        ]
        XCTAssertEqual(Train.encoded.count, 8)
        XCTAssertEqual(Train.meshPalette.count, 14)
        for (unit, near, far, length, width, height) in units {
            XCTAssertLessThan(far * 2, near)
            for distant in [false, true] {
                let car = try XCTUnwrap(Train.model(unit, far: distant))
                XCTAssertEqual(car.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, distant ? far : near, car.name)
                XCTAssertEqual(car.length, length, accuracy: 0.0011, car.name)
                XCTAssertEqual(car.minimum.x + car.maximum.x, 0, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, width, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, 0, accuracy: 0.1, car.name)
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
        XCTAssertEqual(key, "jreastE233_3000")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        XCTAssertEqual(registration.triangles, 1_350...4_800)
        XCTAssertEqual(registration.length, 19.99...20.51)
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [15, 15, 15])
        let names: [(DisplayLanguage, String)] = [
            (.english, "JR East E233-3000 series"), (.traditionalChinese, "JR 東日本 E233 系 3000 番台"),
            (.japanese, "JR東日本 E233系3000番台"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: key), .dc1500Overhead)
    }

    func testFifteenCarsInOrderWithFacingGreenCarsAndADarkCoupling() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.middle, .pantograph, .centre, .fourth, .middle, .middle, .pantograph,
                                       .middle, .fifth, .sixth, .middle, .pantograph, .middle])
            XCTAssertEqual(set.fixedCars, 15)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 301.000, accuracy: 0.003, key)
            let names = Self.formation.map { "set-\(key)-\($0.role)" }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 14))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let built = set.build()
            let models = set.models()
            var triangles = 0
            var length: Float = 0
            for (index, name) in names.enumerated() {
                let car = try XCTUnwrap(models.first { $0.name == name })
                let unit = Self.formation[index].unit
                triangles += car.triangleCount
                length += car.length
                XCTAssertEqual(car.length, unit == .green ? 20.500 : 20.000, accuracy: 0.0011, name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, unit == .green ? 2.900 : 2.950, accuracy: 0.001, name)
                let raised = unit == .middlePantograph
                XCTAssertEqual(car.maximum.z, raised ? 4.500 : unit == .green ? 4.070 : 4.016, accuracy: 0.0006, name)
                // Only cars 3, 8 and 13 carry a pantograph.
                XCTAssertEqual(car.vertices.contains { $0.z > 4.1 }, raised, name)
                // Car 1's white headlamps and car 15's red tail lamps; the
                // inner cabs of cars 10 and 11 stay dark at the coupling.
                let lamps = car.vertices.filter(\.glows)
                switch index {
                case 0:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 9 && $0.color == Map3DTrainStyle.headlamp })
                case 14:
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -9 && $0.color == Map3DPalette.lantern })
                default:
                    XCTAssertTrue(lamps.isEmpty, name)
                }
            }
            XCTAssertEqual(length, 301.000, accuracy: 0.003, key)
            XCTAssertEqual(triangles, far ? 24_088 : 61_368, key)
            // Car 5 is car 4 turned round, car 10 is car 11 turned round.
            let car4 = try XCTUnwrap(built.centre), car5 = try XCTUnwrap(built.fourth)
            let car10 = try XCTUnwrap(built.fifth), car11 = try XCTUnwrap(built.sixth)
            for (forward, back) in [(car4, car5), (car11, car10)] {
                XCTAssertEqual(forward.triangleCount, back.triangleCount)
                XCTAssertEqual(forward.minimum.x, -back.maximum.x, accuracy: 0.0006)
                XCTAssertEqual(forward.maximum.x, -back.minimum.x, accuracy: 0.0006)
                let sum = { (model: Map3DModelPack.Model) in model.vertices.reduce(Float(0)) { $0 + $1.x } }
                XCTAssertEqual(sum(forward), -sum(back), accuracy: 0.001 * Float(forward.vertexCount))
            }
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

    func testOnlyPassengerGlassLightsAndEveryCabStaysDark() throws {
        XCTAssertEqual(Train.cabReach, 2.30)
        XCTAssertEqual(Train.glassIndex, 11)
        XCTAssertEqual(Train.meshPalette[10], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[11], Map3DTrainStyle.glass)
        // Lit saloon, end and door glass triangles of the far meshes within
        // Map3DTrainLights' 30 %–92 % car-height window band: two a pane on
        // the commuter cars (28 cab, 32 mid), and 136 on the 4.070 m Green
        // Car (whose lower-deck panes sit across horizontal shell seams and
        // four 1.09–1.27 m fillet triangles sit below 0.3 × 4.070 = 1.221 m).
        let farLit: [String: Int] = [
            "head": 56, "car": 64, "panto": 64, "centre": 136, "fourth": 136, "fifth": 56, "sixth": 56, "tail": 56,
        ]
        // Which way each cab car's cab faces: the head's and car 11's
        // forward, car 10's and the tail's back.
        let cabFacing: [String: Float] = ["head": 1, "sixth": 1, "fifth": -1, "tail": -1]
        for set in Train.registration.sets {
            let far = set.far == nil
            let models = set.models()
            XCTAssertEqual(models.count, 8)
            for car in models {
                let unit = try XCTUnwrap(set.unit(of: car.name))
                let farTriangles = try XCTUnwrap(farLit[unit], car.name)
                XCTAssertEqual(Map3DTrainLights.cabReach(for: car.name), Train.cabReach, car.name)
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                let bottom = car.maximum.z * 0.3, top = car.maximum.z * 0.92
                var glass: [Map3DVertex] = []
                for start in stride(from: 0, to: car.vertices.count - 2, by: 3) where car.vertices[start].layer == Map3DVertex.trainGlass {
                    let corners = car.vertices[start ..< start + 3]
                    let zs = corners.map(\.z)
                    let midZ = (zs.min()! + zs.max()!) / 2
                    if midZ >= bottom, midZ <= top { glass.append(contentsOf: corners) }
                }
                if far {
                    XCTAssertEqual(lit.triangleCount, farTriangles, car.name)
                } else {
                    // The near panes have rounded corners.
                    XCTAssertGreaterThanOrEqual(lit.triangleCount, farTriangles, car.name)
                }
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
                if let sign = cabFacing[unit] {
                    let limit = car.length / 2 - Train.cabReach
                    XCTAssertTrue(dark.contains { sign * $0.x > limit }, car.name)
                    XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < limit }, car.name)
                }
            }
        }
        // Far formation connected glass islands: 28 × 4 cab + 32 × 9 mid +
        // 72 × 2 Green Car (lower-deck panes split by shell seam) = 544.
        let pack = Map3DModelPack.standard
        let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: true, pack: pack).first)
        let counts = try row.cars.map { car in
            let lights = try XCTUnwrap(pack.lights[car.model])
            return panes(in: pack.models[try XCTUnwrap(lights.windows)])
        }
        XCTAssertEqual(counts, [28, 32, 32, 72, 72, 32, 32, 32, 32, 28, 28, 32, 32, 32, 28])
        XCTAssertEqual(counts.reduce(0, +), 544)
    }

    func testOnlyTheNearFormationOpensItsHundredAndTwelveDoors() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit, Bool)] = [
            ("head", .cab, false), ("car", .middle, false), ("panto", .middlePantograph, false),
            ("centre", .green, false), ("fourth", .green, true), ("fifth", .cab, true),
            ("sixth", .cab, false), ("tail", .cab, true),
        ]
        for (role, unit, turned) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            let green = unit == .green
            let count = green ? 4 : 8
            let width: Float = green ? 0.81 : 1.30
            XCTAssertEqual(doors.count, count, name)
            XCTAssertEqual(mesh.count, count, name)
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, green ? 1.360 : 1.378)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, width, accuracy: 0.0001, name)
                XCTAssertEqual(door.triangles(side: door.side).count, green ? 66 : 76, name)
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
            let model = pack.models[index]
            let rig = try XCTUnwrap(pack.doorRigs[index])
            // A Green Car door under 1.15 m slides as one leaf.
            XCTAssertEqual(rig.leaves.count, green ? count : 2 * count, name)
            let v = rig.mesh.vertices
            for side in [Map3DTrainDoors.Sides.left, .right] {
                let sign: Float = side == .left ? 1 : -1
                let mine = doors.filter { $0.side == sign }
                let leaves = rig.leaves.filter { $0.side == side }
                let travels: [Float] = mine.flatMap { door -> [Float] in
                    let mid = (door.x.lowerBound + door.x.upperBound) / 2
                    return green ? [(mid >= 0 ? -1 : 1) * min(width * 0.85, 0.72)] : [0.42 * width, -0.42 * width]
                }
                XCTAssertEqual(leaves.count, travels.count, name)
                for (leaf, travel) in zip(leaves, travels) {
                    XCTAssertEqual(leaf.travel, travel, accuracy: 0.0001, name)
                    XCTAssertFalse(leaf.vertices.isEmpty, name)
                    // Every leaf stays on its side and inside the car's ends
                    // when fully open.
                    XCTAssertTrue(v[leaf.vertices].allSatisfy {
                        $0.y * sign > 0 && $0.x + travel >= model.minimum.x && $0.x + travel <= model.maximum.x
                    }, name)
                }
                if !green {
                    // Each pair splits at its door's centre.
                    for (pair, door) in zip(stride(from: 0, to: leaves.count, by: 2), mine) {
                        let mid = (door.x.lowerBound + door.x.upperBound) / 2
                        for leaf in leaves[pair..<pair + 2] {
                            XCTAssertTrue(v[leaf.vertices].allSatisfy {
                                leaf.travel > 0 ? $0.x >= mid - 0.0001 : $0.x <= mid + 0.0001
                            }, name)
                        }
                    }
                }
            }
        }
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            var total = 0, leaves = 0
            for car in row.cars {
                let name = pack.models[car.model].name
                if far {
                    XCTAssertNil(Map3DTrainDoors.definitions[name], name)
                    XCTAssertNil(pack.doorRigs[car.model], name)
                    continue
                }
                total += try XCTUnwrap(Map3DTrainDoors.definitions[name], name).count
                leaves += try XCTUnwrap(pack.doorRigs[car.model], name).leaves.count
            }
            // 13 commuter cars × 8 double doors and 2 Green Cars × 4 one-leaf
            // doors: 112 doors, 13 × 16 + 2 × 4 = 216 leaves.
            XCTAssertEqual(total, far ? 0 : 112)
            XCTAssertEqual(leaves, far ? 0 : 216)
        }
    }
}
