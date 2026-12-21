import GameCore
import XCTest
@testable import GamePresentation

/// Decision 1793: JR Kyushu's four-car 783 series "Hyper Saloon" limited
/// express (standard brushed silver four-colour-block renewal livery) in the
/// showcase, standard pack, opening centre doors, and Nippo Line south service.
final class Map3DKyushu783Tests: XCTestCase {
    typealias Train = Map3DKyushu783

    func testEightMeshesKeepEveryTriangleDimensionsPaletteAndNarrowGauge() throws {
        let units: [(Train.Unit, Int, Int, Float, Float)] = [
            (.cabA, 4_086, 2_002, 10.525, 3.950),
            (.middlePantograph, 3_626, 1_776, 10.000, 4.330),
            (.middle, 3_164, 1_428, 10.000, 3.950),
            (.cabB, 4_086, 2_002, 10.525, 3.950),
        ]
        XCTAssertEqual(Train.encoded.count, 8)
        XCTAssertEqual(Train.meshPalette.count, 15)
        let allowed = Set(Train.meshPalette)
        let signatureColours: [UInt32] = [
            Map3DPalette.mtrFrontSilver, Map3DPalette.kagoshimaGreen,
            Map3DPalette.mtrRed, Map3DPalette.emu700Blue, Map3DPalette.tymetroMask,
        ]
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
                XCTAssertEqual(model.maximum.y - model.minimum.y, 2.950, accuracy: 0.002, model.name)
                XCTAssertEqual(model.minimum.z, 0.0, accuracy: 0.001, model.name)
                XCTAssertEqual(model.maximum.z, height, accuracy: 0.001, model.name)
                XCTAssertTrue(Train.registration.triangles.contains(model.triangleCount), model.name)
                XCTAssertTrue(Train.registration.length.contains(model.length), model.name)
                let used = Set(model.vertices.map(\.color))
                XCTAssertTrue(used.isSubset(of: allowed), model.name)
                for colour in signatureColours {
                    XCTAssertTrue(used.contains(colour), "\(model.name) missing palette slot \(String(colour, radix: 16))")
                }
                XCTAssertEqual(used.contains(Map3DPalette.tunnelLamp), unit.isCab, "\(model.name) headlamps")
                XCTAssertEqual(used.contains(Map3DPalette.lantern), unit.isCab, "\(model.name) taillamps")
                let aboveRoof = model.vertices.filter { $0.z > 4.0 }
                XCTAssertEqual(!aboveRoof.isEmpty, unit.hasPantograph, "\(model.name) raised 20 kV AC pantograph")
                // Every wheel tread straddles its rail of the 1,067 mm narrow gauge.
                for rail: Float in [-0.5335, 0.5335] {
                    let tread = model.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 && $0.color == Map3DPalette.rail }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min(), model.name), rail, model.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max(), model.name), rail, model.name)
                }
            }
        }
    }

    func testOneRegistrationShowcaseNamesStoryAndAC20k60HzSupply() throws {
        let key = Train.key
        XCTAssertEqual(key, "kyushu783")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [4, 4, 4])
        let showcaseNames: [(DisplayLanguage, String)] = [
            (.english, "JR Kyushu 783 series"),
            (.traditionalChinese, "JR 九州 783 系"),
            (.japanese, "JR九州 783系"),
        ]
        for (language, name) in showcaseNames {
            XCTAssertEqual(entry.name(in: language), name)
        }
        let lineStockNames: [(DisplayLanguage, String)] = [
            (.english, "Series 783"),
            (.traditionalChinese, "783 系"),
            (.japanese, "783系"),
        ]
        for (language, name) in lineStockNames {
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: key), .ac20k60Hz)
        XCTAssertNotNil(GarageTrainStories.curated[key])
        let gauges: [(DisplayLanguage, String)] = [
            (.english, "1,067 mm narrow gauge"),
            (.traditionalChinese, "1,067 mm 窄軌"),
            (.japanese, "1,067 mm 狭軌"),
        ]
        for (language, label) in gauges {
            XCTAssertEqual(GarageTrainStories.gaugeLabel(for: key, in: language), label)
        }
    }

    func testFourCarsInOrderWithRaisedACPantographAndOutwardLamps() throws {
        let pack = Map3DModelPack.standard
        let roles = ["head", "panto", "car", "tail"]
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .standard)
            XCTAssertTrue(set.ownLengths && set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.pantograph, .middle])
            XCTAssertEqual(set.fixedCars, 4)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 82.100, accuracy: 0.004, key)
            let names = roles.map { "set-\(key)-\($0)" }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 6))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let models = set.models()
            XCTAssertEqual(models.count, 4)
            var totalTriangles = 0
            for (index, name) in names.enumerated() {
                let car = try XCTUnwrap(models.first { $0.name == name })
                totalTriangles += car.triangleCount
                let isCab = index == 0 || index == 3
                XCTAssertEqual(car.length, isCab ? 21.050 : 20.000, accuracy: 0.002, name)
                XCTAssertEqual(car.maximum.z, index == 1 ? 4.330 : 3.950, accuracy: 0.001, name)
                let pan = car.vertices.filter { $0.z > 4.0 }
                XCTAssertEqual(pan.isEmpty, index != 1, name)
                let glow = car.vertices.filter(\.glows)
                switch index {
                case 0:
                    XCTAssertEqual(glow.count / 3, far ? 16 : 32, name)
                    XCTAssertTrue(glow.allSatisfy { $0.x > 9.5 && $0.color == Map3DPalette.tunnelLamp }, name)
                case 3:
                    XCTAssertEqual(glow.count / 3, 4, name)
                    XCTAssertTrue(glow.allSatisfy { $0.x < -9.5 && $0.color == Map3DPalette.lantern }, name)
                default:
                    XCTAssertTrue(glow.isEmpty, name)
                }
            }
            XCTAssertEqual(totalTriangles, far ? 7_208 : 14_962, key)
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

    func testOnlySaloonAndCentreDoorGlassLightsWhileCabGlassStaysDark() throws {
        XCTAssertEqual(Train.cabGlassIndex, 11)
        XCTAssertEqual(Train.glassIndex, 12)
        XCTAssertEqual(Train.meshPalette[Train.cabGlassIndex], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[Train.glassIndex], Map3DTrainStyle.glass)
        for set in Train.registration.sets {
            let far = set.far == nil
            for car in set.models() {
                let unit = try XCTUnwrap(set.unit(of: car.name))
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let glass = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(lit.triangleCount, far ? 68 : 284, car.name)
                XCTAssertEqual(lit.vertexCount, glass.count, car.name)
                XCTAssertEqual(panes(in: lit), 34, car.name)
                let dark = car.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.layer != Map3DVertex.trainGlass }
                if unit == "head" || unit == "tail" {
                    let sign: Float = unit == "head" ? 1 : -1
                    XCTAssertEqual(dark.count, (far ? 26 : 62) * 3, car.name)
                    XCTAssertTrue(dark.allSatisfy { !$0.glows && sign * $0.x > 7.2 }, car.name)
                    XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < 6.4 }, car.name)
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
            XCTAssertEqual(counts, [34, 34, 34, 34], "far \(far)")
            XCTAssertEqual(counts.reduce(0, +), 136)
        }
    }

    func testOnlyNearFormationOpensItsEightCentreSingleDoors() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit, Float, Float)] = [
            ("head", .cabA, 1.363, 0.72),
            ("panto", .middlePantograph, 1.364, -0.72),
            ("car", .middle, 1.364, -0.72),
            ("tail", .cabB, 1.363, -0.72),
        ]
        for (role, unit, expectedWall, expectedTravel) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(mesh.count, 2, name)
            XCTAssertEqual(doors.count, 2, name)
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, expectedWall, accuracy: 0.0001, name)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, 0.94, accuracy: 0.0005, name)
                XCTAssertEqual(door.z.lowerBound, 1.14, accuracy: 0.001, name)
                XCTAssertEqual(door.z.upperBound, 3.04, accuracy: 0.001, name)
                XCTAssertEqual(door.triangles(side: door.side).count, 108, name)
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
            XCTAssertEqual(rig.leaves.count, 2, name)
            for leaf in rig.leaves {
                XCTAssertEqual(leaf.travel, expectedTravel, accuracy: 0.0001, name)
                XCTAssertFalse(leaf.vertices.isEmpty, name)
                XCTAssertFalse(leaf.windows.isEmpty, name)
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
            XCTAssertEqual(total, far ? 0 : 8)
        }
    }

    @MainActor
    func testNippoLineSouthSplits787And783InUnboughtAndBoughtOperations() throws {
        let line = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "jrkyushu", id: "NS", name: ""))
        XCTAssertEqual(line, .init(key: Map3DKyushu787.key, cars: 4, alternate: Train.key))
        XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "jrkyushu", number: 2), .init(key: Map3DKyushu787.key, cars: 4))
        XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "jrkyushu", number: 1), .init(key: Train.key, cars: 4))
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "jrkyushu:NS"), Map3DKyushu787.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "jrkyushu:NS", number: 2), Map3DKyushu787.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "jrkyushu:NS", number: 1), Train.key)
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "jrkyushu:NS", in: .english), "Series 787 / 783")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "jrkyushu:NS", in: .traditionalChinese), "787／783 系")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "jrkyushu:NS", in: .japanese), "787／783系")
        XCTAssertEqual(TrainAppearanceOverrideEngine.catalogIntegrityIssues(), [])
    }
}
