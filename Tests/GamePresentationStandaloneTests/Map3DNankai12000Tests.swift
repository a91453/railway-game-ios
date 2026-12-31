import GameCore
import XCTest
@testable import GamePresentation

/// Decision 1817: Nankai Electric Railway's 12000 series ("Southern Premium",
/// 4-car reserved-seat express set with distinct car 1 `cab` and car 4 `cab4`)
/// in the showcase, standard pack, opening single-leaf doors, Nankai Main Line
/// dual-fleet service alongside the 8300 series, and D1 appearance catalog.
final class Map3DNankai12000Tests: XCTestCase {
    typealias Train = Map3DNankai12000

    func testSixMeshesKeepEveryTriangleDimensionsPaletteAndNarrowGauge() throws {
        let units: [(Train.Unit, Int, Int, Float, Float)] = [
            (.cab, 4_126, 2_014, 10.382, 4.650),
            (.cab4, 4_206, 2_062, 10.382, 4.650),
            (.middle, 3_120, 1_292, 10.333, 4.050),
        ]
        XCTAssertEqual(Train.encoded.count, 6)
        XCTAssertEqual(Train.meshPalette.count, 14)
        let allowed = Set(Train.meshPalette)
        XCTAssertFalse(Map3DTrainLights.lensColours.contains(Map3DPalette.temu1000Orange))
        for (unit, nearCount, farCount, halfLength, height) in units {
            let near = try XCTUnwrap(Train.model(unit, far: false))
            let far = try XCTUnwrap(Train.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, nearCount, near.name)
            XCTAssertEqual(far.triangleCount, farCount, far.name)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for (model, distant) in [(near, false), (far, true)] {
                XCTAssertEqual(model.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(model.minimum.x, -halfLength, accuracy: 0.002, model.name)
                XCTAssertEqual(model.maximum.x, halfLength, accuracy: 0.002, model.name)
                XCTAssertEqual(model.length, unit.pitch, accuracy: 0.002, model.name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, 2.820, accuracy: 0.002, model.name)
                XCTAssertEqual(model.minimum.z, -0.030, accuracy: 0.001, model.name)
                XCTAssertEqual(model.maximum.z, height, accuracy: 0.001, model.name)
                XCTAssertTrue(Train.registration.triangles.contains(model.triangleCount), model.name)
                XCTAssertTrue(Train.registration.length.contains(model.length), model.name)
                let used = Set(model.vertices.map(\.color))
                XCTAssertTrue(used.isSubset(of: allowed), model.name)
                // South Wave palette matches existing Map3DPalette slots (zero custom colours).
                XCTAssertTrue(used.contains(Map3DPalette.mtrFrontSilver), "\(model.name) missing silver")
                XCTAssertTrue(used.contains(Map3DPalette.emu800Navy), "\(model.name) missing nankai_blue")
                XCTAssertTrue(used.contains(Map3DPalette.temu1000Orange), "\(model.name) missing nankai_orange")
                XCTAssertTrue(used.contains(Map3DPalette.mtrRoofSilver), "\(model.name) missing roof")
                XCTAssertEqual(used.contains(Map3DPalette.tunnelLamp), unit.isCab, "\(model.name) headlamps")
                XCTAssertEqual(used.contains(Map3DPalette.amberHeadlightPool), unit.isCab, "\(model.name) markerAmber")
                XCTAssertEqual(used.contains(Map3DPalette.lantern), unit.isCab, "\(model.name) taillamps")
                let aboveRoof = model.vertices.filter { $0.z > 4.10 }
                XCTAssertEqual(!aboveRoof.isEmpty, unit.hasPantograph, "\(model.name) raised PT7144-B pantograph")
                if unit.hasPantograph {
                    XCTAssertTrue(aboveRoof.allSatisfy { $0.x < -6.0 }, "\(model.name) pantograph at inner coupled end")
                }
                // Every wheel tread straddles its rail of the 1,067 mm narrow gauge.
                for rail: Float in [-0.5335, 0.5335] {
                    let tread = model.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 && $0.color == Map3DPalette.rail }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min(), model.name), rail, model.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max(), model.name), rail, model.name)
                }
            }
        }
        // Car 1 (cab) and car 4 (cab4) are distinct prototypes (6+1 vs 7+1 windows & different door X).
        let cab1 = try XCTUnwrap(Train.model(.cab))
        let cab4 = try XCTUnwrap(Train.model(.cab4))
        XCTAssertNotEqual(cab1.triangleCount, cab4.triangleCount)
        XCTAssertEqual(Train.formation.count, Train.cars)
        XCTAssertEqual(Train.formation, [.cab, .middle, .middle, .cab4])
        XCTAssertEqual(Train.formation.reduce(Float(0)) { $0 + $1.pitch }, 82.860, accuracy: 0.001)
    }

    func testCar4CouplerAndProfileAlignWithNankai8300() throws {
        let cab4 = try XCTUnwrap(Train.model(.cab4))
        let cab8300 = try XCTUnwrap(Map3DNankai8300.model(.cab))
        let mid12000 = try XCTUnwrap(Train.model(.middle))
        let mid8300 = try XCTUnwrap(Map3DNankai8300.model(.middle))

        // Exact shared coupler-to-coupler pitch, wheel flange floor, AC roof and raised pantograph heights.
        XCTAssertEqual(cab4.length, cab8300.length, accuracy: 0.001)
        XCTAssertEqual(cab4.maximum.x, cab8300.maximum.x, accuracy: 0.001)
        XCTAssertEqual(cab4.minimum.z, cab8300.minimum.z, accuracy: 0.001)
        XCTAssertEqual(cab4.maximum.z, cab8300.maximum.z, accuracy: 0.001)
        XCTAssertEqual(mid12000.length, mid8300.length, accuracy: 0.001)
        XCTAssertEqual(mid12000.maximum.z, mid8300.maximum.z, accuracy: 0.001)

        // Coupler contact face at x = +10.382 m aligns in Z with the 8300 series coupler (0.645–0.880 m).
        let coupler12000 = cab4.vertices.filter { $0.x > 10.34 && abs($0.y) < 0.25 && $0.z > 0.55 && $0.z < 0.95 }.map(\.z)
        let coupler8300 = cab8300.vertices.filter { $0.x > 10.34 && abs($0.y) < 0.25 && $0.z > 0.55 && $0.z < 0.95 }.map(\.z)
        XCTAssertEqual(try XCTUnwrap(coupler12000.max()), 0.880, accuracy: 0.002)
        XCTAssertEqual(try XCTUnwrap(coupler12000.min()), 0.645, accuracy: 0.002)
        XCTAssertEqual(try XCTUnwrap(coupler12000.max()), try XCTUnwrap(coupler8300.max()), accuracy: 0.030)
        XCTAssertEqual(try XCTUnwrap(coupler12000.min()), try XCTUnwrap(coupler8300.min()), accuracy: 0.040)
    }

    func testOneRegistrationShowcaseNamesStoryAndDC1500VOverheadSupply() throws {
        let key = Train.key
        XCTAssertEqual(key, "nankai12000")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [4, 4, 4])
        let showcaseNames: [(DisplayLanguage, String)] = [
            (.english, "Nankai 12000 series"),
            (.traditionalChinese, "南海 12000 系"),
            (.japanese, "南海 12000系"),
        ]
        for (language, name) in showcaseNames {
            XCTAssertEqual(entry.name(in: language), name)
        }
        let lineStockNames: [(DisplayLanguage, String)] = [
            (.english, "Nankai 12000 series"),
            (.traditionalChinese, "南海 12000 系"),
            (.japanese, "南海 12000系"),
        ]
        for (language, name) in lineStockNames {
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: key), .dc1500Overhead)
        XCTAssertEqual(KansaiWave3RollingStockSpec.modelTraction[key], .capeOverhead)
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

    func testFourCarsInOrderWithDistinctCabsTurnedCar3AndSymmetricLamps() throws {
        let pack = Map3DModelPack.standard
        let roles = ["head", "car", "carBack", "tail"]
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .slim)
            XCTAssertTrue(set.ownLengths && !set.cycleFromFront)
            XCTAssertEqual(set.cycle, [.middle])
            XCTAssertEqual(set.fixedCars, 4)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 82.860, accuracy: 0.008, key)
            let names = roles.map { "set-\(key)-\($0)" }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 6))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let models = set.models()
            XCTAssertEqual(models.count, 4)
            let expectedTriangles = far ? [2_014, 1_292, 1_292, 2_062] : [4_126, 3_120, 3_120, 4_206]
            var totalTriangles = 0
            for (index, name) in names.enumerated() {
                let car = try XCTUnwrap(models.first { $0.name == name })
                XCTAssertEqual(car.triangleCount, expectedTriangles[index], name)
                totalTriangles += car.triangleCount
                let isCab = index == 0 || index == 3
                XCTAssertEqual(car.length, isCab ? 20.764 : 20.666, accuracy: 0.002, name)
                XCTAssertEqual(car.maximum.z, isCab ? 4.650 : 4.050, accuracy: 0.001, name)
                let pan = car.vertices.filter { $0.z > 4.10 }
                XCTAssertEqual(!pan.isEmpty, isCab, name)
                if index == 0 {
                    XCTAssertTrue(pan.allSatisfy { $0.x < -6.0 }, "car 1 pantograph at rear towards car 2")
                } else if index == 3 {
                    XCTAssertTrue(pan.allSatisfy { $0.x > 6.0 }, "car 4 pantograph at inner end towards car 3")
                }
                let glow = car.vertices.filter(\.glows)
                switch index {
                case 0:
                    XCTAssertEqual(glow.count / 3, far ? 20 : 28, name)
                    XCTAssertTrue(glow.allSatisfy { $0.x > 9.5 }, name)
                case 3:
                    XCTAssertEqual(glow.count / 3, far ? 20 : 28, name)
                    XCTAssertTrue(glow.allSatisfy { $0.x < -9.5 }, name)
                default:
                    XCTAssertTrue(glow.isEmpty, name)
                }
            }
            XCTAssertEqual(totalTriangles, far ? 6_660 : 14_572, key)
            // Symmetric forward and reversed night lamps: both cab noses carry
            // twin round headlamps + outer amber trapezoid markers, and inner red tail lamps.
            let headLights = try XCTUnwrap(pack.lights[try XCTUnwrap(pack.index(of: "set-\(key)-head"))])
            let tailLights = try XCTUnwrap(pack.lights[try XCTUnwrap(pack.index(of: "set-\(key)-tail"))])
            XCTAssertEqual(headLights.front.head.count / 3, far ? 16 : 24, key)
            XCTAssertEqual(tailLights.back.head.count / 3, far ? 16 : 24, key)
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
        XCTAssertEqual(Train.cabGlassIndex, 9)
        XCTAssertEqual(Train.glassIndex, 10)
        XCTAssertEqual(Train.cabReach, 1.50, accuracy: 0.0001)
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
                case "head":
                    expectedTris = far ? 56 : 128
                    expectedPanes = 28
                case "tail":
                    expectedTris = far ? 64 : 144
                    expectedPanes = 32
                default:
                    expectedTris = far ? 72 : 160
                    expectedPanes = 36
                }
                XCTAssertEqual(lit.triangleCount, expectedTris, car.name)
                XCTAssertEqual(lit.vertexCount, glass.count, car.name)
                XCTAssertEqual(panes(in: lit), expectedPanes, car.name)
                let dark = car.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.layer != Map3DVertex.trainGlass }
                if unit == "head" || unit == "tail" {
                    let sign: Float = unit == "head" ? 1 : -1
                    XCTAssertEqual(dark.count, (far ? 34 : 42) * 3, car.name)
                    XCTAssertTrue(dark.allSatisfy { !$0.glows && sign * $0.x > 9.10 }, car.name)
                    XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < 8.65 }, car.name)
                    // Default 2.8 m cabReach would clip the first saloon window (which reaches 8.615 m).
                    let plain = Map3DModelPack.Model(name: "plain", vertices: car.vertices, minimum: car.minimum, maximum: car.maximum)
                    let clipped = try XCTUnwrap(Map3DTrainLights.windowModel(of: plain))
                    XCTAssertLessThan(clipped.triangleCount, lit.triangleCount, car.name)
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
            XCTAssertEqual(counts, [28, 36, 36, 32], "far \(far)")
            XCTAssertEqual(counts.reduce(0, +), 132)
        }
    }

    func testOnlyNearFormationOpensAllEightSingleLeafDoorsWithMirroredCar3AndTail() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit, Bool, ClosedRange<Float>)] = [
            ("head", .cab, false, -6.305 ... -5.355),
            ("car", .middle, false, 8.895...9.845),
            ("carBack", .middle, true, -9.845 ... -8.895),
            ("tail", .cab4, true, 7.215...8.165),
        ]
        for (role, unit, turned, expectedX) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(mesh.count, 2, name)
            XCTAssertEqual(doors.count, 2, name)
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, 1.253, accuracy: 0.0001, name)
                XCTAssertEqual(door.x.lowerBound, expectedX.lowerBound, accuracy: 0.0005, name)
                XCTAssertEqual(door.x.upperBound, expectedX.upperBound, accuracy: 0.0005, name)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, 0.950, accuracy: 0.0005, name)
                XCTAssertEqual(door.z.lowerBound, 1.08, accuracy: 0.001, name)
                XCTAssertEqual(door.z.upperBound, 3.05, accuracy: 0.001, name)
                XCTAssertEqual(door.triangles(side: door.side).count, 70, name)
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
            // 0.95 m door is below the 1.15 m double-leaf threshold: one sliding leaf per side, sliding inward.
            XCTAssertEqual(rig.leaves.count, 2, name)
            let expectedTravel: Float = (expectedX.lowerBound + expectedX.upperBound) / 2 >= 0 ? -0.72 : 0.72
            for leaf in rig.leaves {
                XCTAssertEqual(leaf.travel, expectedTravel, accuracy: 0.0005, name)
                XCTAssertFalse(leaf.vertices.isEmpty, name)
                XCTAssertFalse(leaf.windows.isEmpty, name)
            }
        }
        // Car 1 (head) and car 4 (tail, cab4) have distinct door placements even after mirroring.
        XCTAssertNotEqual(Map3DTrainDoors.definitions["set-\(Train.key)-head"]?.map(\.x),
                          Map3DTrainDoors.definitions["set-\(Train.key)-tail"]?.map { -$0.x.upperBound ... -$0.x.lowerBound })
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
    func testNankaiMainLineDualFleetAndAppearanceCatalog() throws {
        let main = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "nankai", id: "NK", name: ""))
        XCTAssertEqual(main, .init(key: Map3DNankai8300.key, cars: 4, alternate: Train.key))
        XCTAssertEqual(Map3DRealTrains.formation(of: main, system: "nankai", number: 2), .init(key: Map3DNankai8300.key, cars: 4))
        XCTAssertEqual(Map3DRealTrains.formation(of: main, system: "nankai", number: 1), .init(key: Train.key, cars: 4))
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "nankai:NK"), Map3DNankai8300.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "nankai:NK", number: 2), Map3DNankai8300.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "nankai:NK", number: 1), Train.key)
        XCTAssertEqual(RealLineStock.allSetKeys(ofRealLine: "nankai:NK"), [Map3DNankai8300.key, Train.key])
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "nankai:NK", in: .english), "Nankai Series 8300 / 12000")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "nankai:NK", in: .traditionalChinese), "南海 8300 系／12000 系")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "nankai:NK", in: .japanese), "南海8300系・12000系")

        let airport = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "nankai", id: "NKA", name: ""))
        XCTAssertEqual(airport, .init(key: Map3DNankai50000.key, cars: 6))

        let option12000 = try XCTUnwrap(TrainAppearanceOverrideRegistry.option(id: "kansai.express.series12000"))
        XCTAssertEqual(option12000.trainSetKey, Train.key)
        XCTAssertEqual(option12000.allSourceRealLineIDs, ["nankai:NK"])
        XCTAssertEqual(option12000.formation.standardCarCount, 4)
        XCTAssertEqual(option12000.formation.minCars, 4)
        XCTAssertEqual(option12000.formation.maxCars, 8)
        XCTAssertEqual(option12000.formation.gaugeMillimeters, 1067)
        XCTAssertEqual(option12000.compatibility, .railwayOnly)
        XCTAssertEqual(TrainAppearanceOverrideEngine.catalogIntegrityIssues(), [])
    }
}
