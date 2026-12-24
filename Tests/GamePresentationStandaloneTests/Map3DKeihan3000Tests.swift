import GameCore
import XCTest
@testable import GamePresentation

/// Decision 1810: Keihan Electric Railway's 3000 series (2nd-gen, "Comfort
/// Saloon", 8-car double Premium Car formation) in the showcase, standard pack,
/// opening double-leaf doors, Nakanoshima & Main Line service, and D1 catalog.
final class Map3DKeihan3000Tests: XCTestCase {
    typealias Train = Map3DKeihan3000

    func testEightMeshesKeepEveryTriangleDimensionsPaletteAndStandardGauge() throws {
        let units: [(Train.Unit, Int, Int, Float, Float)] = [
            (.cab, 5_074, 2_536, 9.450, 4.500),
            (.middle, 2_880, 1_328, 9.350, 4.030),
            (.middlePantograph, 3_192, 1_508, 9.350, 4.500),
            (.premium, 3_112, 1_352, 9.350, 4.030),
        ]
        XCTAssertEqual(Train.encoded.count, 8)
        XCTAssertEqual(Train.meshPalette.count, 15)
        let allowed = Set(Train.meshPalette)
        for (unit, nearCount, farCount, halfLength, height) in units {
            let near = try XCTUnwrap(Train.model(unit, far: false))
            let far = try XCTUnwrap(Train.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, nearCount, near.name)
            XCTAssertEqual(far.triangleCount, farCount, far.name)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for (model, distant) in [(near, false), (far, true)] {
                XCTAssertEqual(model.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(model.minimum.x, -halfLength, accuracy: 0.001, model.name)
                XCTAssertEqual(model.maximum.x, halfLength, accuracy: 0.001, model.name)
                XCTAssertEqual(model.length, unit.pitch, accuracy: 0.002, model.name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, 2.782, accuracy: 0.002, model.name)
                XCTAssertEqual(model.minimum.z, -0.025, accuracy: 0.002, model.name)
                XCTAssertEqual(model.maximum.z, height, accuracy: 0.001, model.name)
                XCTAssertTrue(Train.registration.triangles.contains(model.triangleCount), model.name)
                XCTAssertTrue(Train.registration.length.contains(model.length), model.name)
                let used = Set(model.vertices.map(\.color))
                XCTAssertTrue(used.isSubset(of: allowed), model.name)
                // Main body blue is existing Map3DPalette.emu800Navy (#3857B8), zero custom colours.
                XCTAssertTrue(used.contains(Map3DPalette.emu800Navy), "\(model.name) missing emu800Navy")
                XCTAssertEqual(used.contains(Map3DPalette.tileWhite), unit != .premium, "\(model.name) bodyWhite")
                XCTAssertEqual(used.contains(Map3DPalette.slatGold), unit == .premium, "\(model.name) premGold")
                XCTAssertEqual(used.contains(Map3DPalette.tunnelLamp), unit.isCab, "\(model.name) headlamps")
                XCTAssertEqual(used.contains(Map3DPalette.amberHeadlightPool), unit.isCab, "\(model.name) slashAmber")
                XCTAssertEqual(used.contains(Map3DPalette.lantern), unit.isCab, "\(model.name) taillamps")
                let aboveRoof = model.vertices.filter { $0.z > 4.05 }
                XCTAssertEqual(!aboveRoof.isEmpty, unit.hasPantograph, "\(model.name) raised single-arm pantograph")
                // Every wheel tread straddles its rail of the 1,435 mm standard gauge.
                for rail: Float in [-0.7175, 0.7175] {
                    let tread = model.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 && $0.color == Map3DPalette.rail }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min(), model.name), rail, model.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max(), model.name), rail, model.name)
                }
            }
        }
    }

    func testOneRegistrationShowcaseNamesStoryAndDC1500VOverheadSupply() throws {
        let key = Train.key
        XCTAssertEqual(key, "keihan3000")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [8, 8, 8])
        let showcaseNames: [(DisplayLanguage, String)] = [
            (.english, "Keihan 3000 series"),
            (.traditionalChinese, "京阪 3000 系"),
            (.japanese, "京阪 3000系"),
        ]
        for (language, name) in showcaseNames {
            XCTAssertEqual(entry.name(in: language), name)
        }
        let lineStockNames: [(DisplayLanguage, String)] = [
            (.english, "Keihan Series 3000"),
            (.traditionalChinese, "京阪 3000 系"),
            (.japanese, "京阪3000系"),
        ]
        for (language, name) in lineStockNames {
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: key), .dc1500Overhead)
        XCTAssertEqual(KansaiWave3RollingStockSpec.modelTraction[key], .standardOverhead)
        XCTAssertNotNil(GarageTrainStories.curated[key])
        let gauges: [(DisplayLanguage, String)] = [
            (.english, "1,435 mm standard gauge"),
            (.traditionalChinese, "1,435 mm 標準軌"),
            (.japanese, "1,435 mm 標準軌"),
        ]
        for (language, label) in gauges {
            XCTAssertEqual(GarageTrainStories.gaugeLabel(for: key, in: language), label)
        }
    }

    func testEightCarsInOrderWithThreePantographsTwinPremiumCarsAndSymmetricLamps() throws {
        let pack = Map3DModelPack.standard
        let roles = ["head", "car", "car", "panto", "centre", "fourth", "car", "tail"]
        let pantoCars: Set<Int> = [0, 3, 7]
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.middle, .middle, .pantograph, .centre, .fourth, .middle])
            XCTAssertEqual(set.fixedCars, 8)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 150.000, accuracy: 0.008, key)
            let names = roles.map { "set-\(key)-\($0)" }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 6))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let models = set.models()
            XCTAssertEqual(models.count, 6)
            var totalTriangles = 0
            for (index, name) in names.enumerated() {
                let car = try XCTUnwrap(models.first { $0.name == name })
                totalTriangles += car.triangleCount
                let isCab = index == 0 || index == 7
                XCTAssertEqual(car.length, isCab ? 18.900 : 18.700, accuracy: 0.002, name)
                XCTAssertEqual(car.maximum.z, pantoCars.contains(index) ? 4.500 : 4.030, accuracy: 0.001, name)
                let pan = car.vertices.filter { $0.z > 4.05 }
                XCTAssertEqual(!pan.isEmpty, pantoCars.contains(index), name)
                let glow = car.vertices.filter(\.glows)
                switch index {
                case 0:
                    XCTAssertEqual(glow.count / 3, far ? 40 : 56, name)
                    XCTAssertTrue(glow.allSatisfy { $0.x > 8.5 }, name)
                case 7:
                    XCTAssertEqual(glow.count / 3, far ? 40 : 56, name)
                    XCTAssertTrue(glow.allSatisfy { $0.x < -8.5 }, name)
                default:
                    XCTAssertTrue(glow.isEmpty, name)
                }
            }
            XCTAssertEqual(totalTriangles, far ? 13_268 : 28_204, key)
            // Symmetric forward and reversed night lamps: both cab noses carry
            // three headlamps plus twin amber crescent strips, and red tail lamps.
            let headLights = try XCTUnwrap(pack.lights[try XCTUnwrap(pack.index(of: "set-\(key)-head"))])
            let tailLights = try XCTUnwrap(pack.lights[try XCTUnwrap(pack.index(of: "set-\(key)-tail"))])
            XCTAssertEqual(headLights.front.head.count / 3, far ? 36 : 52, key)
            XCTAssertEqual(tailLights.back.head.count / 3, far ? 36 : 52, key)
            XCTAssertEqual(headLights.front.tail.count / 3, 4, key)
            XCTAssertEqual(tailLights.back.tail.count / 3, 4, key)
            XCTAssertTrue(headLights.front.head.contains { $0.color == Map3DPalette.tunnelLamp })
            XCTAssertTrue(headLights.front.head.contains { $0.color == Map3DPalette.amberHeadlightPool })
            XCTAssertTrue(tailLights.back.head.contains { $0.color == Map3DPalette.tunnelLamp })
            XCTAssertTrue(tailLights.back.head.contains { $0.color == Map3DPalette.amberHeadlightPool })
            XCTAssertTrue(headLights.front.tail.allSatisfy { $0.color == Map3DPalette.lantern })
            XCTAssertTrue(tailLights.back.tail.allSatisfy { $0.color == Map3DPalette.lantern })
        }
    }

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

    func testOnlySaloonAndDoorGlassLightsWithCustomCabReachWhileCabGlassStaysDark() throws {
        XCTAssertEqual(Train.cabGlassIndex, 10)
        XCTAssertEqual(Train.glassIndex, 11)
        XCTAssertEqual(Train.cabReach, 1.95, accuracy: 0.0001)
        XCTAssertEqual(Train.meshPalette[Train.cabGlassIndex], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[Train.glassIndex], Map3DTrainStyle.glass)
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(Train.key)-head"), Train.cabReach, accuracy: 0.0001)
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(Train.key)Far-tail"), Train.cabReach, accuracy: 0.0001)
        for set in Train.registration.sets {
            let far = set.far == nil
            for car in set.models() {
                let unit = try XCTUnwrap(set.unit(of: car.name))
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let glass = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                let expectedTris: Int
                let expectedPanes: Int
                switch unit {
                case "head", "tail":
                    expectedTris = 68
                    expectedPanes = 34
                case "centre", "fourth":
                    expectedTris = far ? 82 : 94
                    expectedPanes = 40
                default:
                    expectedTris = 72
                    expectedPanes = 36
                }
                XCTAssertEqual(lit.triangleCount, expectedTris, car.name)
                XCTAssertEqual(lit.vertexCount, glass.count, car.name)
                XCTAssertEqual(panes(in: lit), expectedPanes, car.name)
                let dark = car.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.layer != Map3DVertex.trainGlass }
                if unit == "head" || unit == "tail" {
                    let sign: Float = unit == "head" ? 1 : -1
                    XCTAssertEqual(dark.count, (far ? 94 : 152) * 3, car.name)
                    XCTAssertTrue(dark.allSatisfy { !$0.glows && sign * $0.x > 7.8 }, car.name)
                    XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < 7.1 }, car.name)
                } else {
                    XCTAssertTrue(dark.isEmpty, car.name)
                }
            }
        }
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            let counts = try row.cars.map { car in
                let lights = try XCTUnwrap(pack.lights[car.model])
                return panes(in: pack.models[try XCTUnwrap(lights.windows)])
            }
            XCTAssertEqual(counts, [34, 36, 36, 36, 40, 40, 36, 34], "far \(far)")
            XCTAssertEqual(counts.reduce(0, +), 292)
        }
    }

    func testOnlyNearFormationOpensAllFortyDoubleDoorsWithMirroredCarSixAndTail() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit, Int, Int, Float, Bool)] = [
            ("head", .cab, 6, 70, 1.30, false),
            ("car", .middle, 6, 70, 1.30, false),
            ("panto", .middlePantograph, 6, 70, 1.30, false),
            ("centre", .premium, 2, 62, 1.24, false),
            ("fourth", .premium, 2, 62, 1.24, true),
            ("tail", .cab, 6, 70, 1.30, true),
        ]
        for (role, unit, count, tris, width, turned) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(mesh.count, count, name)
            XCTAssertEqual(doors.count, count, name)
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, 1.301, accuracy: 0.0001, name)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, width, accuracy: 0.0005, name)
                XCTAssertEqual(door.z.lowerBound, 1.13, accuracy: 0.001, name)
                XCTAssertEqual(door.z.upperBound, 3.03, accuracy: 0.001, name)
                XCTAssertEqual(door.triangles(side: door.side).count, tris, name)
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
            XCTAssertEqual(rig.leaves.count, count * 2, name)
            for leaf in rig.leaves {
                XCTAssertEqual(abs(leaf.travel), width * 0.42, accuracy: 0.0005, name)
                XCTAssertFalse(leaf.vertices.isEmpty, name)
                if unit != .premium {
                    XCTAssertFalse(leaf.windows.isEmpty, name)
                }
            }
            if unit == .premium {
                // Premium Car's double gold door carries its iconic half-moon window on one leaf and a solid gold panel on the other.
                for side in [Map3DTrainDoors.Sides.left, .right] {
                    let sideLeaves = rig.leaves.filter { $0.side == side }
                    XCTAssertEqual(sideLeaves.count, 2, name)
                    XCTAssertEqual(sideLeaves.filter { !$0.windows.isEmpty }.count, 1, name)
                    XCTAssertEqual(sideLeaves.filter { $0.windows.isEmpty }.count, 1, name)
                }
            }
        }
        // Car 5 (centre) gold door sits at -x (facing car 6); car 6 (fourth) sits at +x (facing car 5).
        let car5 = try XCTUnwrap(Map3DTrainDoors.definitions["set-\(Train.key)-centre"])
        let car6 = try XCTUnwrap(Map3DTrainDoors.definitions["set-\(Train.key)-fourth"])
        XCTAssertTrue(car5.allSatisfy { $0.x.upperBound < 0 })
        XCTAssertTrue(car6.allSatisfy { $0.x.lowerBound > 0 })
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
            XCTAssertEqual(total, far ? 0 : 40)
        }
    }

    @MainActor
    func testKeihanMainAndNakanoshimaLinesAndAppearanceCatalog() throws {
        // Decision 1813: Keihan Main & Oto Lines run 8000 (0, 4, ...), 3000 (2, 6, ...)
        // and 13000 (odd commuter runs); Nakanoshima Line runs 3000 (even) and 13000 (odd).
        let main = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "keihan", id: "KH", name: ""))
        XCTAssertEqual(main.key, Map3DKeihan8000.key)
        XCTAssertEqual(main.cars, 8)
        XCTAssertEqual(main.alternate, Map3DKeihan13000.key)
        XCTAssertTrue(main.runsFollowTrainNumber)
        XCTAssertEqual(Map3DRealTrains.formation(of: main, system: "keihan", number: 4), .init(key: Map3DKeihan8000.key, cars: 8))
        XCTAssertEqual(Map3DRealTrains.formation(of: main, system: "keihan", number: 2), .init(key: Train.key, cars: 8))
        XCTAssertEqual(Map3DRealTrains.formation(of: main, system: "keihan", number: 1), .init(key: Map3DKeihan13000.key, cars: 7))
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KH"), Map3DKeihan8000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KH", number: 4), Map3DKeihan8000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KH", number: 2), Train.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KH", number: 1), Map3DKeihan13000.key)
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "keihan:KH", in: .english), "Keihan Series 8000 / 3000 / 13000")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "keihan:KH", in: .traditionalChinese), "京阪 8000 系／3000 系／13000 系")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "keihan:KH", in: .japanese), "京阪8000系・3000系・13000系")

        let nakanoshima = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "keihan", id: "KHN", name: ""))
        XCTAssertEqual(nakanoshima, .init(key: Train.key, cars: 8, alternate: Map3DKeihan13000.key))
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KHN"), Train.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KHN", number: 2), Train.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KHN", number: 1), Map3DKeihan13000.key)
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "keihan:KHN", in: .english), "Keihan Series 3000 / 13000")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "keihan:KHN", in: .traditionalChinese), "京阪 3000 系／13000 系")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "keihan:KHN", in: .japanese), "京阪3000系・13000系")

        let option3000 = try XCTUnwrap(TrainAppearanceOverrideRegistry.option(id: "kansai.express.series3000"))
        XCTAssertEqual(option3000.trainSetKey, Train.key)
        XCTAssertEqual(option3000.allSourceRealLineIDs, ["keihan:KHN"])
        XCTAssertEqual(option3000.formation.standardCarCount, 8)
        XCTAssertEqual(option3000.formation.gaugeMillimeters, 1435)
        let option8000 = try XCTUnwrap(TrainAppearanceOverrideRegistry.option(id: "kansai.express.series8000"))
        XCTAssertEqual(option8000.allSourceRealLineIDs, ["keihan:KH"])
        XCTAssertEqual(TrainAppearanceOverrideEngine.catalogIntegrityIssues(), [])
    }
}
