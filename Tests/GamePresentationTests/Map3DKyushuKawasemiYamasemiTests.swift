import GameCore
import XCTest
@testable import GamePresentation

/// Decision 1773: JR Kyushu's two-car Kawasemi Yamasemi sightseeing limited
/// express (KiHa 47 back-to-back formation) in the showcase, standard pack,
/// and Hohi Main Line afternoon sightseeing service.
final class Map3DKyushuKawasemiYamasemiTests: XCTestCase {
    typealias Train = Map3DKyushuKawasemiYamasemi

    func testFourMeshesKeepEveryTriangleDimensionsAndExistingPalette() throws {
        let units: [(Train.Unit, UInt32, UInt32)] = [
            (.first, Map3DPalette.chuKuangNavy, Map3DPalette.bracketGreen),
            (.second, Map3DPalette.bracketGreen, Map3DPalette.chuKuangNavy),
        ]
        XCTAssertEqual(Train.encoded.count, 4)
        XCTAssertEqual(Train.meshPalette.count, 14)
        let allowed = Set(Train.meshPalette)
        for (unit, ownBody, otherBody) in units {
            let near = try XCTUnwrap(Train.model(unit, far: false))
            let far = try XCTUnwrap(Train.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, 3_212, near.name)
            XCTAssertEqual(far.triangleCount, 1_576, far.name)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount)
            for (model, distant) in [(near, false), (far, true)] {
                XCTAssertEqual(model.name, unit.rawValue + (distant ? "-far" : ""))
                XCTAssertEqual(model.minimum.x, -10.65, accuracy: 0.001, model.name)
                XCTAssertEqual(model.maximum.x, 10.65, accuracy: 0.001, model.name)
                XCTAssertEqual(model.length, 21.30, accuracy: 0.002, model.name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, 2.90, accuracy: 0.002, model.name)
                XCTAssertEqual(model.minimum.z, 0.0, accuracy: 0.001, model.name)
                XCTAssertEqual(model.maximum.z, 4.04, accuracy: 0.001, model.name)
                let used = Set(model.vertices.map(\.color))
                XCTAssertTrue(used.isSubset(of: allowed), model.name)
                XCTAssertTrue(used.contains(ownBody), model.name)
                XCTAssertFalse(used.contains(otherBody), model.name)
                // Every wheel tread straddles its rail of the 1,067 mm narrow gauge.
                for rail: Float in [-0.5335, 0.5335] {
                    let tread = model.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, model.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, model.name)
                }
            }
        }
    }

    func testOneRegistrationShowcaseNamesStoryAndDieselSupply() throws {
        let key = Train.key
        XCTAssertEqual(key, "kyushuKawasemiYamasemi")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let registration = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(registration.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(registration.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [2, 2, 2])
        let showcaseNames: [(DisplayLanguage, String)] = [
            (.english, "JR Kyushu Kawasemi Yamasemi"),
            (.traditionalChinese, "JR 九州 翡翠 山翡翠"),
            (.japanese, "JR九州 かわせみ やませみ"),
        ]
        for (language, name) in showcaseNames {
            XCTAssertEqual(entry.name(in: language), name)
        }
        let lineStockNames: [(DisplayLanguage, String)] = [
            (.english, "Kawasemi Yamasemi"),
            (.traditionalChinese, "翡翠 山翡翠"),
            (.japanese, "かわせみ やませみ"),
        ]
        for (language, name) in lineStockNames {
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: key), .nonElectrified)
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

    func testTwoCarsBackToBackWithIndigoLeadGreenTailAndOutwardLamps() throws {
        let pack = Map3DModelPack.standard
        let roles = ["head", "tail"]
        for far in [false, true] {
            let key = Train.key + (far ? "Far" : "")
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: key), .meiji)
            XCTAssertTrue(set.ownLengths)
            XCTAssertEqual(set.fixedCars, 2)
            XCTAssertEqual(set.far, far ? nil : Train.key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 42.600, accuracy: 0.004, key)
            let names = roles.map { "set-\(key)-\($0)" }
            XCTAssertEqual(row.cars.map { pack.models[$0.model].name }, names)
            let cars = try XCTUnwrap(pack.layout(forType: key, count: 6))
            XCTAssertEqual(cars.map { pack.models[$0.model].name }, names)
            let models = set.models()
            XCTAssertEqual(models.count, 2)
            let head = try XCTUnwrap(models.first { $0.name == names[0] })
            let tail = try XCTUnwrap(models.first { $0.name == names[1] })
            XCTAssertEqual(head.triangleCount + tail.triangleCount, far ? 3_152 : 6_424, key)
            XCTAssertTrue(head.vertices.contains { $0.color == Map3DPalette.chuKuangNavy })
            XCTAssertTrue(tail.vertices.contains { $0.color == Map3DPalette.bracketGreen })
            let headGlow = head.vertices.filter(\.glows)
            XCTAssertFalse(headGlow.isEmpty)
            XCTAssertTrue(headGlow.allSatisfy { $0.x > 9 && $0.color == Map3DPalette.tunnelLamp }, key)
            let tailGlow = tail.vertices.filter(\.glows)
            XCTAssertFalse(tailGlow.isEmpty)
            XCTAssertTrue(tailGlow.allSatisfy { $0.x < -9 && $0.color == Map3DPalette.lantern }, key)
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

    func testOnlySaloonAndDoorGlassLightsWhileCabGlassStaysDark() throws {
        XCTAssertEqual(Train.cabGlassIndex, 10)
        XCTAssertEqual(Train.glassIndex, 11)
        XCTAssertEqual(Train.meshPalette[Train.cabGlassIndex], Map3DTrainStyle.glass)
        XCTAssertEqual(Train.meshPalette[Train.glassIndex], Map3DTrainStyle.glass)
        for set in Train.registration.sets {
            for car in set.models() {
                let unit = try XCTUnwrap(set.unit(of: car.name))
                let sign: Float = unit == "head" ? 1 : -1
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let glass = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(lit.triangleCount, 36, car.name)
                XCTAssertEqual(lit.vertexCount, glass.count, car.name)
                XCTAssertEqual(panes(in: lit), 18, car.name)
                // Cab glass (8 panes = 16 triangles) stays unlit at the cab end.
                let dark = car.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.layer != Map3DVertex.trainGlass }
                XCTAssertEqual(dark.count, 16 * 3, car.name)
                XCTAssertTrue(dark.allSatisfy { !$0.glows && sign * $0.x > 8.5 }, car.name)
                XCTAssertTrue(lit.vertices.allSatisfy { sign * $0.x < 6.0 }, car.name)
            }
        }
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Train.key], far: far, pack: pack).first)
            let counts = try row.cars.map { car in
                let lights = try XCTUnwrap(pack.lights[car.model])
                return panes(in: pack.models[try XCTUnwrap(lights.windows)])
            }
            XCTAssertEqual(counts, [18, 18], "far \(far)")
        }
    }

    func testOnlyNearFormationOpensItsFourPassengerDoors() throws {
        let pack = Map3DModelPack.standard
        let roles: [(String, Train.Unit)] = [("head", .first), ("tail", .second)]
        for (role, unit) in roles {
            let name = "set-\(Train.key)-\(role)"
            let mesh = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name])
            XCTAssertEqual(mesh.count, 2, name)
            XCTAssertEqual(doors.count, 2, name)
            for (door, source) in zip(doors, mesh) {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, 1.375)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, 1.00, accuracy: 0.0001, name)
                XCTAssertEqual(door.triangles(side: door.side).count, 106, name)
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
            let expectedTravel: Float = role == "head" ? 0.72 : -0.72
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
            XCTAssertEqual(total, far ? 0 : 4)
        }
    }

    @MainActor
    func testHohiKeySplitsMorningAsoboyAndAfternoonKawasemiYamasemi() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 10_000_000, speed: .normal)
        let track = TestLine(tiles: 7, row: 1)
        try track.build(in: &world)
        let kumamoto = try track.buildStation(named: "熊本", beside: 1, at: 0, in: &world)
        let miyaji = try track.buildStation(named: "宮地", beside: 4, at: 0, in: &world)

        func stockFor(from: StationID, to: StationID, departureSeconds: Int64) throws -> String? {
            let train = try world.purchaseTrain(named: "HH-\(departureSeconds)").id
            try world.setTrainTimetable(train, to: [
                ScheduledStop(station: from, arrival: GameTime(seconds: departureSeconds), departure: GameTime(seconds: departureSeconds)),
                ScheduledStop(station: to, arrival: GameTime(seconds: departureSeconds + 5_400), departure: GameTime(seconds: departureSeconds + 5_400)),
            ])
            return RealLineStock.hohiKey(of: try XCTUnwrap(world.train(id: train)), in: world)
        }

        // Morning round trip (09:57 Kumamoto->Miyaji, 12:02 Miyaji->Kumamoto): ASO BOY!
        XCTAssertEqual(try stockFor(from: kumamoto, to: miyaji, departureSeconds: 9 * 3600 + 57 * 60), Map3DKyushuAsoboy.key)
        XCTAssertEqual(try stockFor(from: miyaji, to: kumamoto, departureSeconds: 12 * 3600 + 2 * 60), Map3DKyushuAsoboy.key)
        // Afternoon round trip (13:36 Kumamoto->Miyaji, 15:48 Miyaji->Kumamoto): Kawasemi Yamasemi
        XCTAssertEqual(try stockFor(from: kumamoto, to: miyaji, departureSeconds: 13 * 3600 + 36 * 60), Train.key)
        XCTAssertEqual(try stockFor(from: miyaji, to: kumamoto, departureSeconds: 15 * 3600 + 48 * 60), Train.key)
        // Multi-day rollover wraps modulo 86,400 s.
        XCTAssertEqual(try stockFor(from: kumamoto, to: miyaji, departureSeconds: 3 * 86_400 + 13 * 3600 + 36 * 60), Train.key)
    }
}
