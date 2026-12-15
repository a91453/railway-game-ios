import XCTest
@testable import GamePresentation

/// Decision 1550: the eight-car 315 series in the showcase and the running pack.
/// Decision 1603: revision 3's bogies.
final class Map3DJRCentral315Tests: XCTestCase {
    private let key = Map3DJRCentral315.key

    func testRevisionThreeMeshesKeepEveryTriangleAndTheirDimensions() throws {
        let units: [(Map3DJRCentral315.Unit, Int, Int)] = [
            (.cab, 4_540, 2_056), (.middle, 3_584, 1_420), (.middlePantograph, 3_932, 1_600),
        ]
        for (unit, nearCount, farCount) in units {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DJRCentral315.model(unit, far: far))
                XCTAssertEqual(car.triangleCount, far ? farCount : nearCount, car.name)
                XCTAssertEqual(car.length, 20.100, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.978, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.z, unit == .middlePantograph ? 4.500 : 3.965, accuracy: 0.001, car.name)
            }
        }
    }

    func testOneRegistrationAndThreeNames() throws {
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [8, 8, 8])
        XCTAssertEqual(entry.name(in: .english), "JR Central 315 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "JR 東海 315 系")
        XCTAssertEqual(entry.name(in: .japanese), "JR東海 315系")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .english), "JR Central 315 series")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .traditionalChinese), "JR 東海 315 系")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .japanese), "JR東海 315系")
    }

    func testFixedEightCarsAndFourRaisedPantographs() throws {
        let pack = Map3DModelPack.standard
        let roles = ["head", "panto", "panto", "car", "car", "panto", "panto", "tail"]
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertTrue(set.cycleFromFront)
            XCTAssertTrue(set.ownLengths)
            XCTAssertEqual(set.fixedCars, 8)
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: setKey), .slim)
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 160.8, accuracy: 0.01)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), roles.map { "set-\(setKey)-\($0)" })
            XCTAssertEqual(cars.filter { $0.maximum.z > 4.4 }.count, 4)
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

    func testAllPassengerWindowsLightAndBothCabsStayDark() throws {
        let pack = Map3DModelPack.standard
        XCTAssertEqual(Map3DJRCentral315.glassIndex, 11)
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            let counts = try row.cars.map { car in
                let body = pack.models[car.model]
                let lights = try XCTUnwrap(pack.lights[car.model])
                let windows = pack.models[try XCTUnwrap(lights.windows)]
                XCTAssertEqual(windows.vertexCount, body.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count, body.name)
                if body.name.hasSuffix("-head") || body.name.hasSuffix("-tail") {
                    let sign: Float = body.name.hasSuffix("-head") ? 1 : -1
                    XCTAssertEqual(Map3DTrainLights.cabReach(for: body.name), 2.30)
                    let cab = body.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.x * sign > 8 }
                    XCTAssertFalse(cab.isEmpty, body.name)
                    XCTAssertTrue(cab.allSatisfy { $0.layer == Map3DVertex.plain }, body.name)
                    let front = try XCTUnwrap(windows.vertices.map { $0.x * sign }.max())
                    XCTAssertEqual(front, 7.360, accuracy: 0.001, body.name)
                }
                return panes(in: windows)
            }
            XCTAssertEqual(counts, [32, 36, 36, 36, 36, 36, 36, 32])
            XCTAssertEqual(counts.reduce(0, +), 280)
        }
    }

    func testOnlyTheNearFormationOpensIts48DoubleDoors() throws {
        let pack = Map3DModelPack.standard
        let table = Map3DTrainDoors.definitions
        let head = try XCTUnwrap(table["set-\(key)-head"])
        let tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(tail.map(\.x), head.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.side), head.map { -$0.side })
        XCTAssertEqual(tail.map(\.left), head.map(\.right))
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            var total = 0
            for car in row.cars {
                let name = pack.models[car.model].name
                if far {
                    XCTAssertNil(table[name], name)
                    XCTAssertNil(pack.doorRigs[car.model], name)
                    continue
                }
                let doors = try XCTUnwrap(table[name], name)
                XCTAssertEqual(doors.count, 6, name)
                XCTAssertTrue(doors.allSatisfy { !$0.crew && $0.wall == 1.399 }, name)
                XCTAssertEqual(pack.doorRigs[car.model]?.leaves.count, 12, name)
                total += doors.count
            }
            XCTAssertEqual(total, far ? 0 : 48)
        }
    }
}
