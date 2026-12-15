import XCTest
@testable import GamePresentation

/// Decision 1551 & 1611: the six-car Higashiyama Line N1000 in the showcase and the running pack (R3 bogies).
final class Map3DNagoyaN1000Tests: XCTestCase {
    private let key = Map3DNagoyaN1000.key

    func testRevisionThreeMeshesKeepEveryTriangleAndTheirDimensions() throws {
        let units: [(Map3DNagoyaN1000.Unit, Int, Int)] = [
            (.cab, 4_438, 2_048), (.middle, 3_180, 1_364),
        ]
        for (unit, nearCount, farCount) in units {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DNagoyaN1000.model(unit, far: far))
                XCTAssertEqual(car.triangleCount, far ? farCount : nearCount, car.name)
                XCTAssertEqual(car.length, 15.580, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.548, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.z, 3.440, accuracy: 0.001, car.name)
            }
        }
    }

    func testOneRegistrationAndThreeNames() throws {
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [6, 6, 6])
        XCTAssertEqual(entry.name(in: .english), "Nagoya Municipal N1000")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "名古屋市營 N1000 形")
        XCTAssertEqual(entry.name(in: .japanese), "名古屋市営 N1000形")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .english), "Nagoya Municipal N1000")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .traditionalChinese), "名古屋市營 N1000 形")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .japanese), "名古屋市営 N1000形")
    }

    func testFixedSixCarFormationWithoutPantographs() throws {
        let pack = Map3DModelPack.standard
        let roles = ["head", "car", "car", "car", "car", "tail"]
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertTrue(set.cycle.isEmpty)
            XCTAssertTrue(set.pantographCars.isEmpty)
            XCTAssertEqual(set.far, far ? nil : key + "Far")
            XCTAssertTrue(set.ownLengths)
            XCTAssertEqual(set.fixedCars, 6)
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: setKey), .slim)
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 93.48, accuracy: 0.01)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), roles.map { "set-\(setKey)-\($0)" })
            XCTAssertEqual(cars.reduce(0) { $0 + $1.triangleCount }, far ? 9_552 : 21_596)
        }
    }

    /// A horizontal cut through the flat centres counts both triangles
    /// of a pane once, independent of the near mesh's rounded corners.
    private func panes(in windows: Map3DModelPack.Model, at height: Float) -> Int {
        var spans = Set<SIMD3<Float>>()
        for start in stride(from: 0, to: windows.vertexCount, by: 3) {
            let face = windows.vertices[start ..< start + 3]
            guard face.contains(where: { $0.z < height }), face.contains(where: { $0.z > height }) else { continue }
            let xs = face.map(\.x)
            spans.insert(SIMD3(xs.min()!, xs.max()!, windows.vertices[start].y))
        }
        return spans.count
    }

    func testAllPassengerWindowsLightAndBothCabsStayDark() throws {
        let pack = Map3DModelPack.standard
        XCTAssertEqual(Map3DNagoyaN1000.glassIndex, 10)
        XCTAssertEqual(Map3DNagoyaN1000.cabReach, 1.80)
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            let counts = try row.cars.map { car in
                let body = pack.models[car.model]
                let lights = try XCTUnwrap(pack.lights[car.model])
                let windows = pack.models[try XCTUnwrap(lights.windows)]
                XCTAssertEqual(windows.vertexCount, body.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count, body.name)
                if body.name.hasSuffix("-head") || body.name.hasSuffix("-tail") {
                    let sign: Float = body.name.hasSuffix("-head") ? 1 : -1
                    XCTAssertEqual(Map3DTrainLights.cabReach(for: body.name), 1.80)
                    let cab = body.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.x * sign > 5.99 }
                    XCTAssertTrue(cab.contains { abs($0.ny) > 0.9 }, "crew window: \(body.name)")
                    XCTAssertTrue(cab.contains { abs($0.nx) > 0.9 }, "windscreen: \(body.name)")
                    XCTAssertTrue(cab.allSatisfy { $0.layer == Map3DVertex.plain }, body.name)
                    let front = try XCTUnwrap(windows.vertices.map { $0.x * sign }.max())
                    XCTAssertEqual(front, 5.930, accuracy: 0.001, body.name)
                }
                // 2.1 m crosses lower side panes and door panes. The upper
                // panes continue above the door glass, which ends at 2.56 m.
                let lower = panes(in: windows, at: 2.1)
                let upper = panes(in: windows, at: 2.58)
                XCTAssertEqual(lower, 24, body.name)
                XCTAssertEqual(upper, 12, body.name)
                return lower + upper
            }
            XCTAssertEqual(counts, [36, 36, 36, 36, 36, 36])
            XCTAssertEqual(counts.reduce(0, +), 216)
        }
    }

    func testOnlyTheNearFormationOpensIts36DoubleDoors() throws {
        let pack = Map3DModelPack.standard
        let table = Map3DTrainDoors.definitions
        let head = try XCTUnwrap(table["set-\(key)-head"])
        let tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(tail.map(\.x), head.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.side), head.map { -$0.side })
        XCTAssertEqual(tail.map(\.left), head.map(\.right))
        XCTAssertEqual(tail.map(\.right), head.map(\.left))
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
                XCTAssertTrue(doors.allSatisfy { !$0.crew && $0.wall == 1.161 }, name)
                XCTAssertEqual(pack.doorRigs[car.model]?.leaves.count, 12, name)
                total += doors.count
            }
            XCTAssertEqual(total, far ? 0 : 36)
        }
    }
}
