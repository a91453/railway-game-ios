@testable import GamePresentation
import XCTest

/// Decision 1552 (updated in decision 1647): the Meijo Line's third-rail 2000 series.
final class Map3DNagoya2000Tests: XCTestCase {
    private let key = Map3DNagoya2000.key

    func testBothCarsDecodeAtFullSizeAtBothDistances() throws {
        XCTAssertEqual(Map3DNagoya2000.meshPalette.count, 14)
        XCTAssertEqual(Map3DNagoya2000.glassIndex, 11)
        XCTAssertEqual(Map3DNagoya2000.Unit.allCases, [.cab, .middle])
        for far in [false, true] {
            for unit in Map3DNagoya2000.Unit.allCases {
                let car = try XCTUnwrap(Map3DNagoya2000.model(unit, far: far))
                let triangles = unit == .cab ? (far ? 1_636 : 4_276) : (far ? 1_244 : 3_428)
                XCTAssertEqual(car.triangleCount, triangles, car.name)
                XCTAssertEqual(car.length, 15.580, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.546, accuracy: 0.001, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.001, car.name)
                let roof = car.vertices.filter { $0.color == Map3DPalette.mtrRoofSilver }
                XCTAssertEqual(try XCTUnwrap(roof.map(\.z).max()), 3.300, accuracy: 0.001, car.name)
                XCTAssertEqual(car.maximum.z, 3.430, accuracy: 0.001, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
            }
        }
    }

    func testOneRegistrationAndMatchingNames() throws {
        XCTAssertEqual(key, "nagoya2000")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(train.showcase, [entry])
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual([entry.fewestCars, entry.defaultCars, entry.mostCars], [6, 6, 6])
        let names: [(DisplayLanguage, String)] = [
            (.english, "Nagoya Municipal 2000"), (.traditionalChinese, "名古屋市營 2000 形"), (.japanese, "名古屋市営 2000形"),
        ]
        for (language, name) in names {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: language), name)
        }
    }

    func testSixCarsWithoutPantographsAndLampsAtOppositeEnds() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let set = try XCTUnwrap(Map3DTrainSet.byKey[far ? key + "Far" : key])
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: set.key), .slim)
            XCTAssertTrue(set.ownLengths && set.cycle.isEmpty && set.pantographCars.isEmpty)
            XCTAssertEqual(set.fixedCars, 6)
            XCTAssertEqual(set.far, far ? nil : key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], cars: [key: 10], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 93.480, accuracy: 0.001)
            let roles = ["head", "car", "car", "car", "car", "tail"]
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), roles.map { "set-\(set.key)-\($0)" })
            XCTAssertEqual(cars.reduce(0) { $0 + $1.triangleCount }, far ? 8_248 : 22_264)
            for model in set.models() {
                let lamps = model.vertices.filter(\.glows)
                if model.name == set.middleName {
                    XCTAssertTrue(lamps.isEmpty)
                } else {
                    let front = model.name == set.headName
                    XCTAssertFalse(lamps.isEmpty)
                    XCTAssertTrue(lamps.allSatisfy { front
                        ? $0.x > 7 && $0.color == Map3DTrainStyle.headlamp
                        : $0.x < -7 && $0.color == Map3DPalette.lantern
                    }, model.name)
                }
            }
        }
    }

    /// A rounded near pane has more triangles than its rectangular far
    /// counterpart. Count separate spans of lit glass on each side.
    private func paneCount(_ windows: Map3DModelPack.Model, side: Float) -> Int {
        var spans: [ClosedRange<Float>] = []
        for start in stride(from: 0, to: windows.vertexCount, by: 3) where windows.vertices[start].y * side > 0 {
            let xs = windows.vertices[start ..< start + 3].map(\.x)
            spans.append(xs.min()! ... xs.max()!)
        }
        var end = -Float.infinity
        var count = 0
        for span in spans.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if span.lowerBound > end { count += 1 }
            end = max(end, span.upperBound)
        }
        return count
    }

    func testAllPassengerPanesLightAndBothCabsStayDark() throws {
        XCTAssertEqual(Map3DNagoya2000.cabReach, 2.40)
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            var counts: [Int] = []
            for (index, car) in row.cars.enumerated() {
                let model = pack.models[car.model]
                let windows = pack.models[try XCTUnwrap(pack.lights[car.model]?.windows)]
                let left = paneCount(windows, side: 1), right = paneCount(windows, side: -1)
                XCTAssertEqual(left, right, model.name)
                counts.append(left + right)
                if index == 0 || index == 5 {
                    XCTAssertEqual(Map3DTrainLights.cabReach(for: model.name), 2.40)
                    let sign: Float = index == 0 ? 1 : -1
                    let nearest = try XCTUnwrap(windows.vertices.map { $0.x * sign }.max())
                    XCTAssertEqual(model.length / 2 - nearest, 2.440, accuracy: 0.001, model.name)
                }
            }
            XCTAssertEqual(counts, [22, 24, 24, 24, 24, 22])
            XCTAssertEqual(counts.reduce(0, +), 140)
        }
    }

    func testOnlyNearPassengerDoorsMoveAndTailDoorsTurnWithTheCab() throws {
        let pack = Map3DModelPack.standard
        for far in [false, true] {
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            var count = 0
            for car in row.cars {
                let name = pack.models[car.model].name
                let rig = pack.doorRigs[car.model]
                let definitions = Map3DTrainDoors.definitions[name]
                if far {
                    XCTAssertNil(rig, name)
                    XCTAssertNil(definitions, name)
                    continue
                }
                let doors = try XCTUnwrap(definitions, name)
                XCTAssertEqual(doors.count, 6)
                XCTAssertEqual(doors.filter { $0.side == 1 }.count, 3)
                for door in doors {
                    XCTAssertFalse(door.crew)
                    XCTAssertEqual(door.wall, 1.183)
                    XCTAssertEqual(door.x.upperBound - door.x.lowerBound, 1.30, accuracy: 0.001)
                    XCTAssertEqual(door.triangles(side: door.side).count, 90)
                }
                let leaves = try XCTUnwrap(rig).leaves
                XCTAssertEqual(leaves.count, 12)
                XCTAssertTrue(leaves.allSatisfy { !$0.windows.isEmpty })
                count += doors.count
            }
            XCTAssertEqual(count, far ? 0 : 36)
        }
        let head = try XCTUnwrap(Map3DTrainDoors.definitions["set-\(key)-head"])
        let tail = try XCTUnwrap(Map3DTrainDoors.definitions["set-\(key)-tail"])
        XCTAssertEqual(tail.map(\.x), head.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.side), head.map { -$0.side })
        XCTAssertEqual(tail.map(\.left), head.map(\.right))
        XCTAssertEqual(tail.map(\.right), head.map(\.left))
    }
}
