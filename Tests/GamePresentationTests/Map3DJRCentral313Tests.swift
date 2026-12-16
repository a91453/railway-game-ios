import XCTest
@testable import GamePresentation

/// Decision 1567 / 1634: the eight-car 313 series in the showcase and the running pack.
final class Map3DJRCentral313Tests: XCTestCase {
    private let key = Map3DJRCentral313.key

    func testRevisionThreeMeshesKeepEveryTriangleAndTheirDimensions() throws {
        let units: [(Map3DJRCentral313.Unit, Int, Int)] = [
            (.cabPantograph, 4_434, 1_996), (.cab, 4_042, 1_748),
            (.middlePantograph, 3_232, 1_484), (.middle, 2_852, 1_248),
        ]
        for (unit, nearCount, farCount) in units {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DJRCentral313.model(unit, far: far))
                XCTAssertEqual(car.triangleCount, far ? farCount : nearCount, car.name)
                XCTAssertEqual(car.length, unit.isCab ? 20.100 : 20.000, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.930, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                XCTAssertTrue(car.vertices.contains { abs($0.z - 3.630) < 0.001 }, car.name)
                let raised = unit == .cabPantograph || unit == .middlePantograph
                XCTAssertEqual(car.maximum.z, raised ? 4.500 : 3.980, accuracy: 0.001, car.name)
            }
        }
    }

    func testOneRegistrationAndThreeNames() throws {
        XCTAssertEqual(key, "jrcentral313")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [8, 8, 8])
        XCTAssertEqual(entry.name(in: .english), "JR Central 313 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "JR 東海 313 系")
        XCTAssertEqual(entry.name(in: .japanese), "JR東海 313系")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .english), "JR Central 313 series")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .traditionalChinese), "JR 東海 313 系")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .japanese), "JR東海 313系")
    }

    func testSixPlusTwoWithPantographsOnCarsOneFourAndSeven() throws {
        let pack = Map3DModelPack.standard
        let roles = ["head", "car", "car", "panto", "car", "centre", "fourth", "tail"]
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertTrue(set.cycleFromFront)
            XCTAssertTrue(set.ownLengths)
            XCTAssertEqual(set.fixedCars, 8)
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: setKey), .slim)
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 160.400, accuracy: 0.001)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), roles.map { "set-\(setKey)-\($0)" })
            let raised = cars.indices.filter { abs(cars[$0].maximum.z - 4.500) < 0.001 }
            XCTAssertEqual(raised.map { $0 + 1 }, [1, 4, 7])
        }
    }

    /// At 2.4 m every pane has one rectangular middle, even where the
    /// near mesh adds triangles for rounded corners above and below it.
    private func panes(in windows: Map3DModelPack.Model) -> Int {
        var spans = Set<SIMD3<Float>>()
        for start in stride(from: 0, to: windows.vertexCount, by: 3) {
            let face = windows.vertices[start ..< start + 3]
            guard face.contains(where: { $0.z < 2.4 }), face.contains(where: { $0.z > 2.4 }) else { continue }
            let xs = face.map(\.x)
            spans.insert(SIMD3(xs.min()!, xs.max()!, windows.vertices[start].y))
        }
        return spans.count
    }

    func testAllPassengerWindowsLightAndAllFourCabsStayDark() throws {
        let pack = Map3DModelPack.standard
        XCTAssertEqual(Map3DJRCentral313.glassIndex, 9)
        XCTAssertEqual(Map3DJRCentral313.cabReach, 2.30)
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            let counts = try row.cars.enumerated().map { index, car in
                let body = pack.models[car.model]
                let windows = pack.models[try XCTUnwrap(pack.lights[car.model]?.windows)]
                let glass = body.vertices.filter { $0.layer == Map3DVertex.trainGlass }
                XCTAssertEqual(windows.vertexCount, glass.count, body.name)
                // Every lit vertex must sit on marked passenger glass. This also
                // excludes the slot 8 destination panels on the middle cars.
                XCTAssertTrue(zip(windows.vertices, glass).allSatisfy { pane, source in
                    let offset = Map3DPoint(source.nx, source.ny, source.nz) * Map3DTrainLights.paneProud
                    return (pane.position - source.position - offset).length < 0.0001
                }, body.name)
                if [0, 5, 6, 7].contains(index) {
                    let sign: Float = index == 5 || index == 7 ? -1 : 1
                    XCTAssertEqual(Map3DTrainLights.cabReach(for: body.name), 2.30)
                    let cab = body.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.x * sign > 8 }
                    XCTAssertFalse(cab.isEmpty, body.name)
                    XCTAssertTrue(cab.allSatisfy { $0.layer == Map3DVertex.plain }, body.name)
                    let front = try XCTUnwrap(windows.vertices.map { $0.x * sign }.max())
                    XCTAssertEqual(front, 7.550, accuracy: 0.001, body.name)
                }
                return panes(in: windows)
            }
            XCTAssertEqual(counts, [30, 32, 32, 32, 32, 30, 30, 30])
            XCTAssertEqual(counts.reduce(0, +), 248)
        }
    }

    func testOnlyTheOuterEndsLightAtNight() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let set = Map3DTrainSet.jrcentral313(far: far).build()
            XCTAssertTrue(set.head.vertices.contains(where: \.glows))
            XCTAssertTrue(try XCTUnwrap(set.tail).vertices.contains(where: \.glows))
            XCTAssertFalse(try XCTUnwrap(set.centre).vertices.contains(where: \.glows))
            XCTAssertFalse(try XCTUnwrap(set.fourth).vertices.contains(where: \.glows))

            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            var frame = Map3DShowcase.frame([row], pack: pack)
            XCTAssertEqual(frame.ends, [.init(instance: 0, atFront: true, isTail: false),
                                        .init(instance: 7, atFront: false, isTail: true)])
            Map3DTrainLights.add(to: &frame, pack: pack, lights: 1)
            let windows = try row.cars.map { try XCTUnwrap(pack.lights[$0.model]?.windows) }
            XCTAssertEqual(frame.instances.dropFirst(8).map(\.model), windows)
            let lamps = frame.boxes.vertices
            let head = lamps.filter { $0.color == Map3DTrainStyle.headlamp }
            let tail = lamps.filter { $0.color == Map3DPalette.lantern }
            XCTAssertEqual(head.count, 3 * (far ? 12 : 32))
            XCTAssertEqual(tail.count, 3 * (far ? 28 : 12))
            XCTAssertEqual(lamps.count, head.count + tail.count)
            XCTAssertTrue(head.allSatisfy { $0.glows && $0.x > -0.5 })
            XCTAssertTrue(tail.allSatisfy { $0.glows && $0.x < row.tailX + 0.5 })
        }
    }

    func testNearDoorsFollowAllSixRolesAndBothReversedCabs() throws {
        let pack = Map3DModelPack.standard
        let units: [Map3DJRCentral313.Unit] = [
            .cabPantograph, .middle, .middle, .middlePantograph, .middle, .cab, .cabPantograph, .cab,
        ]
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.cars.count, units.count)
            var total = 0
            for (car, unit) in zip(row.cars, units) {
                let name = pack.models[car.model].name
                let doors = Map3DTrainDoors.definitions[name]
                let rig = pack.doorRigs[car.model]
                if far {
                    XCTAssertNil(doors, name)
                    XCTAssertNil(rig, name)
                    continue
                }
                let source = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue])
                let actual = try XCTUnwrap(doors, name)
                XCTAssertEqual(actual.count, 6, name)
                XCTAssertTrue(actual.allSatisfy { !$0.crew && $0.wall == (unit.isCab ? 1.352 : 1.351) }, name)
                if unit == .cab {
                    XCTAssertEqual(actual.map(\.x), source.map { -$0.x.upperBound ... -$0.x.lowerBound }, name)
                    XCTAssertEqual(actual.map(\.side), source.map { -$0.side }, name)
                    XCTAssertEqual(actual.map(\.left), source.map(\.right), name)
                    XCTAssertEqual(actual.map(\.right), source.map(\.left), name)
                    XCTAssertEqual(actual.map(\.z), source.map(\.z), name)
                } else {
                    XCTAssertEqual(actual, source, name)
                }
                let leaves = try XCTUnwrap(rig, name).leaves
                XCTAssertEqual(leaves.count, 12, name)
                XCTAssertTrue(leaves.allSatisfy { !$0.windows.isEmpty }, name)
                total += actual.count
            }
            XCTAssertEqual(total, far ? 0 : 48)
        }
    }
}
