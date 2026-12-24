import XCTest
@testable import GamePresentation

/// Decision 1587: the six-car Higashiyama Line 5050 in the showcase and the running pack.
final class Map3DNagoya5050Tests: XCTestCase {
    private let key = Map3DNagoya5050.key

    func testRevisionOneMeshesKeepEveryTriangleAndTheirDimensions() throws {
        XCTAssertEqual(Map3DNagoya5050.meshPalette.count, 14)
        XCTAssertEqual(Map3DNagoya5050.Unit.allCases, [.cab, .middle])
        let units: [(Map3DNagoya5050.Unit, Int, Int)] = [
            (.cab, 4_534, 1_886), (.middle, 3_476, 1_180),
        ]
        for (unit, nearCount, farCount) in units {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DNagoya5050.model(unit, far: far))
                XCTAssertEqual(car.triangleCount, far ? farCount : nearCount, car.name)
                XCTAssertEqual(car.length, 15.580, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.546, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.z, 3.440, accuracy: 0.001, car.name)
            }
        }
    }

    func testOneRegistrationAndThreeNames() throws {
        XCTAssertEqual(key, "nagoya5050")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(train.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [6, 6, 6])
        let names: [(DisplayLanguage, String)] = [
            (.english, "Nagoya Municipal 5050"), (.traditionalChinese, "名古屋市營 5050 形"), (.japanese, "名古屋市営 5050形"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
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
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], cars: [key: 10], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 93.480, accuracy: 0.001)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), roles.map { "set-\(setKey)-\($0)" })
            XCTAssertEqual(cars.reduce(0) { $0 + $1.triangleCount }, far ? 8_492 : 22_972)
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

    func testOnlySaloonGlassLightsAndBothCabsStayDark() throws {
        let pack = Map3DModelPack.standard
        XCTAssertEqual(Map3DNagoya5050.glassIndex, 11)
        XCTAssertEqual(Map3DNagoya5050.meshPalette[10], Map3DTrainStyle.glass)
        XCTAssertEqual(Map3DNagoya5050.meshPalette[11], Map3DTrainStyle.glass)
        XCTAssertEqual(Map3DNagoya5050.cabReach, 1.80)
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            let counts = try row.cars.map { car in
                let body = pack.models[car.model]
                let lights = try XCTUnwrap(pack.lights[car.model])
                let windows = pack.models[try XCTUnwrap(lights.windows)]
                XCTAssertEqual(windows.vertexCount, body.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count, body.name)
                let end = body.name.hasSuffix("-head") || body.name.hasSuffix("-tail")
                if end {
                    let sign: Float = body.name.hasSuffix("-head") ? 1 : -1
                    XCTAssertEqual(Map3DTrainLights.cabReach(for: body.name), 1.80)
                    // The crew window ends 1.270 m from the coupler (x 6.52).
                    let cab = body.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.x * sign > 6.0 }
                    XCTAssertTrue(cab.contains { abs($0.ny) > 0.9 }, "crew window: \(body.name)")
                    XCTAssertTrue(cab.contains { abs($0.nx) > 0.9 }, "windscreen: \(body.name)")
                    XCTAssertTrue(cab.allSatisfy { $0.layer == Map3DVertex.plain }, body.name)
                    // The nearest passenger glass begins 2.310 m from the coupler.
                    let front = try XCTUnwrap(windows.vertices.map { $0.x * sign }.max())
                    XCTAssertEqual(front, 5.480, accuracy: 0.001, body.name)
                }
                // 2.0 m crosses every side pane and door pane: per side, two
                // paired windows, the end windows and six door leaves.
                let count = panes(in: windows, at: 2.0)
                XCTAssertEqual(count, end ? 22 : 24, body.name)
                return count
            }
            XCTAssertEqual(counts, [22, 24, 24, 24, 24, 22])
            XCTAssertEqual(counts.reduce(0, +), 140)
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
                XCTAssertTrue(doors.allSatisfy { !$0.crew && $0.wall == 1.160 }, name)
                XCTAssertEqual(pack.doorRigs[car.model]?.leaves.count, 12, name)
                total += doors.count
            }
            XCTAssertEqual(total, far ? 0 : 36)
        }
    }
}
