import XCTest
@testable import GamePresentation

/// FINLAND-TRAINS-2: the local studio's Sr3 locomotive, intercity control
/// car and double-deck sleeping car, and Rovaniemi's trains each drawn by
/// its name in the timetable.
final class Map3DFinlandTrains2Tests: XCTestCase {
    func testAllThreeDecodeNearAndFarInTheSameFrame() throws {
        let cars: [(String, Map3DModelPack.Model?, Map3DModelPack.Model?, Float, Float)] = [
            ("sr3", Map3DFinlandSr3.model(), Map3DFinlandSr3.model(far: true), 19.05, 3.02),
            ("control", Map3DFinlandControlCar.model(), Map3DFinlandControlCar.model(far: true), 27.40, 3.2),
            ("sleeper", Map3DFinlandSleeper.model(), Map3DFinlandSleeper.model(far: true), 26.40, 3.2),
            // Decision 914.
            ("car carrier", Map3DFinlandCarCarrier.model(), Map3DFinlandCarCarrier.model(far: true), 26.70, 2.9),
            // Decision 916.
            ("open car carrier", Map3DFinlandCarCarrierGfot.model(), Map3DFinlandCarCarrierGfot.model(far: true), 26.40, 2.6),
            // Decision 930.
            ("luggage car", Map3DFinlandEdg.model(), Map3DFinlandEdg.model(far: true), 26.40, 3.2),
            ("restaurant car", Map3DFinlandRestaurantCar.model(), Map3DFinlandRestaurantCar.model(far: true), 26.40, 3.2),
        ]
        for (label, near, far, length, width) in cars {
            let near = try XCTUnwrap(near, label), far = try XCTUnwrap(far, label)
            XCTAssertEqual(near.length, length, accuracy: 0.02, label)
            XCTAssertEqual(far.length, near.length, accuracy: 0.01, label)
            XCTAssertEqual(near.maximum.y - near.minimum.y, width, accuracy: 0.03, label)
            XCTAssertEqual(near.minimum.z, 0, accuracy: 0.04, "\(label) stands on the rail")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount + 400, "\(label): the far model about half")
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), label)
        }
    }

    /// As the Sr2's: the Sr3's cab windows mirror the sky and none lights
    /// at night; its pantographs' lower arms are the palette's train red.
    func testTheSr3HasNoLitWindowsAndRedPantographArms() throws {
        let sr3 = try XCTUnwrap(Map3DFinlandSr3.model())
        let glass = sr3.vertices.filter { $0.layer == Map3DVertex.trainGlass }
        XCTAssertFalse(glass.isEmpty, "the windscreens mirror")
        XCTAssertTrue(glass.allSatisfy { abs($0.x) > Map3DFinlandSr3.cabWindows - 0.3 }, "only the cabs' windows")
        XCTAssertNil(Map3DTrainLights.windowModel(of: sr3), "no window lights at night")
        XCTAssertTrue(sr3.vertices.contains { $0.color == Map3DPalette.trainRed && $0.z > 4 }, "the pantographs' lower arms")
        let lamps = sr3.vertices.filter { $0.color == Map3DTrainStyle.headlamp }.map(\.x)
        XCTAssertGreaterThan(lamps.max() ?? 0, 8.5)
        XCTAssertLessThan(lamps.min() ?? 0, -8.5)
    }

    /// The control car's headlamps are at its cab end only (+x), and its
    /// passenger windows light at night as the coach's.
    func testTheControlCarHasItsCabAtOneEnd() throws {
        let control = try XCTUnwrap(Map3DFinlandControlCar.model())
        let lamps = control.vertices.filter { $0.color == Map3DTrainStyle.headlamp }.map(\.x)
        XCTAssertGreaterThan(lamps.min() ?? 0, 12, "the headlamps at the cab")
        XCTAssertNotNil(Map3DTrainLights.windowModel(of: control))
        // Decision 2310: the cab's own glass at the cab end, as the windows'.
        XCTAssertEqual(Map3DFinlandControlCar.meshPalette.count, Map3DFinlandControlCar.cabGlassIndex + 1)
        XCTAssertEqual(Map3DFinlandControlCar.meshPalette[Map3DFinlandControlCar.cabGlassIndex], Map3DTrainStyle.glass)
        XCTAssertTrue(control.vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.x > 12.7 }, "the windscreen")
        XCTAssertNotNil(Map3DTrainLights.windowModel(of: try XCTUnwrap(Map3DFinlandSleeper.model())))
    }

    /// The intercity: the locomotive, five coaches, the control car at the
    /// back with its cab turned back; the night train: the locomotive, a
    /// sleeping car, (decision 930) the restaurant car and the luggage
    /// car, a sleeping car and (decisions 914 and 916) two car carriers,
    /// the open one and then the closed one, its tail lamps lit at the back.
    func testTheSetsAreLaidAsTheRealTrains() throws {
        let pack = Map3DModelPack.standard
        let count = Map3DFinlandSr2.cars
        func names(_ key: String) throws -> [String] {
            try (0..<count).map { car in
                pack.models[try XCTUnwrap(pack.modelIndex(forType: key, carIndex: car, count: count), key)].name
            }
        }
        for key in [Map3DFinlandSr2.key, Map3DFinlandSr3.key] {
            let coaches: [String] = Array(repeating: "set-\(key)-car", count: 5)
            let expected: [String] = ["set-\(key)-head"] + coaches + ["set-\(key)-tail"]
            XCTAssertEqual(try names(key), expected, key)
        }
        for key in [Map3DFinlandSleeper.key, Map3DFinlandSleeper.sr3Key] {
            let expected: [String] = ["set-\(key)-head", "set-\(key)-car", "set-\(key)-panto", "set-\(key)-fourth", "set-\(key)-car",
                                      "set-\(key)-centre", "set-\(key)-tail"]
            XCTAssertEqual(try names(key), expected, key)
        }
        let sr3 = try XCTUnwrap(pack.layout(forType: Map3DFinlandSr3.key, count: count))
        XCTAssertEqual(sr3.map(\.length).reduce(0, +), 19.05 + 26.40 * 5 + 27.40, accuracy: 0.15)
        let night = try XCTUnwrap(pack.layout(forType: Map3DFinlandSleeper.key, count: count))
        let nightLength: Float = 19.02 + 26.40 * 5 + 26.70
        XCTAssertEqual(night.map(\.length).reduce(0, +), nightLength, accuracy: 0.15)
        // The car carrier's tail lamps lit at the train's back, the other's not.
        let nightCars = Map3DTrainSet.finlandNight(sr3: false).build()
        let carrierTail = try XCTUnwrap(nightCars.tail), carrier = try XCTUnwrap(nightCars.centre)
        XCTAssertEqual(carrierTail.length, 26.70, accuracy: 0.02)
        let lit = carrierTail.vertices.filter { $0.layer == Map3DVertex.glowing }.map(\.x)
        XCTAssertFalse(lit.isEmpty)
        XCTAssertLessThan(lit.max() ?? 0, carrierTail.minimum.x + 1, "the lamps at its back end")
        XCTAssertFalse(carrier.vertices.contains { $0.layer == Map3DVertex.glowing })
        XCTAssertEqual(carrier.length, 26.40, accuracy: 0.02, "the open car carrier before it")
        XCTAssertEqual(carrier.maximum.z, 4.535, accuracy: 0.03)
        // Decision 930: the restaurant car a single-deck one, the luggage
        // car as tall as the sleeping cars; neither lit as a train's end.
        let restaurant = try XCTUnwrap(nightCars.pantograph), luggage = try XCTUnwrap(nightCars.fourth)
        XCTAssertEqual(restaurant.maximum.z, 3.97, accuracy: 0.05)
        XCTAssertEqual(luggage.maximum.z, 5.2, accuracy: 0.05)
        XCTAssertFalse((restaurant.vertices + luggage.vertices).contains { $0.layer == Map3DVertex.glowing })
        // The control car's cab (its headlamps) at the train's back.
        let tail = try XCTUnwrap(pack.models.first { $0.name == "set-\(Map3DFinlandSr2.key)-tail" })
        let lamps = tail.vertices.filter { $0.color == Map3DTrainStyle.headlamp }.map(\.x)
        XCTAssertLessThan(lamps.max() ?? 0, tail.minimum.x + 2, "its cab faces back")
    }

    /// Decision 2347: the sleeping car is closed near and far, stands
    /// on its wheels' flanges, and its far model is under 45 % of the near.
    func testTheSleepingCarIsClosedNearAndFar() throws {
        let near = try XCTUnwrap(Map3DFinlandSleeper.model()), far = try XCTUnwrap(Map3DFinlandSleeper.model(far: true))
        XCTAssertLessThanOrEqual(near.triangleCount, 6_000)
        XCTAssertLessThan(Float(far.triangleCount), Float(near.triangleCount) * 0.45)
        for (label, car) in [("near", near), ("far", far)] {
            XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.002, label)
            XCTAssertEqual(car.maximum.z, 5.2, accuracy: 0.011, label)
            var edges: [[SIMD3<Float>]: Int] = [:]
            for start in stride(from: 0, to: car.vertices.count, by: 3) {
                let corners = car.vertices[start ..< start + 3].map { SIMD3<Float>($0.x, $0.y, $0.z) }
                for i in 0..<3 {
                    edges[[corners[i], corners[(i + 1) % 3]], default: 0] += 1
                    edges[[corners[(i + 1) % 3], corners[i]], default: 0] -= 1
                }
            }
            XCTAssertTrue(edges.values.allSatisfy { $0 == 0 }, "\(label): every edge has its other face")
        }
    }

    /// Decision 2347: the two sides are not alike: on the car's left
    /// (+y) eight narrow windows upstairs and four wide ones below, on its
    /// right six upstairs, four of them wide, and eight narrow ones below.
    func testTheSleepingCarsSidesAreNotAlike() throws {
        for far in [false, true] {
            let car = try XCTUnwrap(Map3DFinlandSleeper.model(far: far))
            /// The widths of the panes on one side of one deck, the lower deck's between the door and the front end's tall windows.
            func panes(_ side: Float, upper: Bool) -> [Float] {
                var spans: [ClosedRange<Float>] = []
                for start in stride(from: 0, to: car.vertices.count, by: 3) where car.vertices[start].layer == Map3DVertex.trainGlass {
                    let corners = car.vertices[start ..< start + 3], xs = corners.map(\.x)
                    guard corners.allSatisfy({ $0.y * side > 1 && ($0.z > 3) == upper }), let low = xs.min(), let high = xs.max() else { continue }
                    if !upper, low < -5.3 || low > 8 { continue }
                    spans.append(low...high)
                }
                var whole: [ClosedRange<Float>] = []
                for span in spans.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                    if let last = whole.last, last.overlaps(span) {
                        whole[whole.count - 1] = last.lowerBound...max(last.upperBound, span.upperBound)
                    } else {
                        whole.append(span)
                    }
                }
                return whole.map { $0.upperBound - $0.lowerBound }
            }
            let label = far ? "far" : "near"
            XCTAssertEqual([panes(1, upper: true).count, panes(1, upper: false).count], [8, 4], label)
            XCTAssertEqual([panes(-1, upper: true).count, panes(-1, upper: false).count], [6, 8], label)
            XCTAssertEqual(panes(-1, upper: true).filter { $0 > 1 }.count, 4, label)
            XCTAssertTrue(panes(1, upper: true).allSatisfy { $0 < 0.6 } && panes(1, upper: false).allSatisfy { $0 > 1 }, label)
        }
    }

    /// Decision 2347: every window of the sleeping car lights at
    /// night, both decks' and those by the gangways, behind either
    /// locomotive, near and far; the night train's other cars keep the
    /// rules they had.
    func testEveryWindowOfTheSleepingCarLights() throws {
        let pack = Map3DModelPack.standard
        for key in [Map3DFinlandSleeper.key, Map3DFinlandSleeper.sr3Key] {
            for set in [key, key + "Far"] {
                let name = "set-\(set)-car", index = try XCTUnwrap(pack.index(of: name), name), model = pack.models[index]
                let lit = pack.models[try XCTUnwrap(pack.lights[index]?.windows, name)].vertices
                XCTAssertEqual(lit.count, model.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count, name)
                XCTAssertGreaterThan(lit.map(\.x).max() ?? 0, 9, name)
                XCTAssertLessThan(lit.map(\.x).min() ?? 0, -11, name)
                XCTAssertTrue(lit.contains { $0.z < 1.56 }, "\(name): the lower deck's down to their sills")
                XCTAssertEqual(Map3DTrainLights.windowFloor(name), 0.2, name)
                XCTAssertTrue(Map3DTrainLights.redLampsOnly(name) == (true, true), name)
                for role in ["head", "panto", "fourth", "centre", "tail"] {
                    let other = "set-\(set)-\(role)"
                    XCTAssertNotNil(pack.index(of: other), other)
                    XCTAssertEqual(Map3DTrainLights.windowFloor(other), 0.3, other)
                    XCTAssertTrue(Map3DTrainLights.redLampsOnly(other) == (false, false), other)
                }
            }
        }
    }

    /// Decision 2347: one low door a side opens on the sleeping cars,
    /// pushed out and slid 720 mm, the dark plate behind it 6 cm clear of
    /// the leaf; no other car of the night train has a door that opens.
    func testTheSleepingCarsOpenOneDoorASide() throws {
        let pack = Map3DModelPack.standard, doors = Map3DTrainDoors.definitions
        for key in [Map3DFinlandSleeper.key, Map3DFinlandSleeper.sr3Key] {
            for role in ["head", "panto", "fourth", "centre", "tail"] { XCTAssertNil(doors["set-\(key)-\(role)"], role) }
            let own = try XCTUnwrap(doors["set-\(key)-car"], key)
            XCTAssertEqual(own.map(\.side).sorted(), [-1, 1], key)
            XCTAssertTrue(own.allSatisfy { !$0.crew && $0.z.lowerBound < 0.5 && $0.x.upperBound < -5 }, key)
            let rig = try XCTUnwrap(pack.index(of: "set-\(key)-car").flatMap { pack.doorRigs[$0] }, key)
            XCTAssertFalse(rig.slidesInside, key)
            XCTAssertEqual(rig.leaves.count, 2, key)
            for leaf in rig.leaves {
                XCTAssertEqual(abs(leaf.travel), 0.72, accuracy: 0.0001, key)
                let inner = try XCTUnwrap(rig.mesh.vertices[leaf.vertices].map { abs($0.y) }.min())
                let plate = try XCTUnwrap(rig.mesh.vertices[try XCTUnwrap(rig.backings[leaf.side])].map { abs($0.y) }.min())
                XCTAssertGreaterThanOrEqual(inner - plate, 0.0599, key)
            }
        }
    }

    /// Each train by its name: `PYO` a night train, any other an
    /// intercity; three numbers in eight behind the Sr3, the Kemijärvi line's night
    /// trains behind the Sr2.
    func testRovaniemisTrainsByTheirNames() {
        func key(_ train: String) -> String { Map3DRealTrains.finland(train: train).key }
        XCTAssertEqual(key("PYO 265"), Map3DFinlandSleeper.key, "the Kemijärvi line's night trains behind the Sr2")
        XCTAssertEqual(key("PYO 274"), Map3DFinlandSleeper.key)
        XCTAssertEqual(key("PYO 273"), Map3DFinlandSleeper.key)
        XCTAssertEqual(key("PYO 267"), Map3DFinlandSleeper.sr3Key)
        XCTAssertEqual(key("IC 27"), Map3DFinlandSr3.key)
        XCTAssertEqual(key("IC 24"), Map3DFinlandSr2.key)
        XCTAssertEqual(key("S 28"), Map3DFinlandSr2.key)
        XCTAssertEqual(key("MUS 1974"), Map3DFinlandSr3.key)
        let line = Map3DRealTrains.Formation(key: Map3DFinlandSr2.key, cars: 7)
        XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "vr", place: "x#0", train: "PYO 265").key, Map3DFinlandSleeper.key)
        XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "vr", place: "x#0"), line, "no name: the line's")
    }

    /// The timetable file names Rovaniemi's trains, and the traffic finds
    /// each running train's name from its place.
    func testTheTimetableNamesEachTrip() throws {
        let data = """
        {"system": "VR", "lines": {"KJA": {"days": ["a"], "sets": {"a": [[0, 100, 1, 200], [1, 300, 0, 400]]},
         "kinds": {"a": "11"}, "trains": {"a": ["PYO 265", "IC 24"]}}}}
        """.data(using: .utf8)!
        let timetable = try RealSystemTimetable(data: data)
        XCTAssertEqual(timetable.lines["KJA"]?.sets["a"]?.map(\.name), ["PYO 265", "IC 24"])
    }
}
