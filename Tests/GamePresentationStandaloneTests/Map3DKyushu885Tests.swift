import XCTest
@testable import GamePresentation

/// Decision 1028 (continued): JR Kyushu's 885 series, the Relay Kamome's
/// train, the owner's old cars ported by the local studio; decision 1327:
/// its second round, near and far, with the pantograph car; decision 2154:
/// the cars made again with a smooth nose.
final class Map3DKyushu885Tests: XCTestCase {
    func testEveryUnitDecodesAtTheRealSize() throws {
        for unit in Map3DKyushu885.Unit.allCases {
            for far in [false, true] {
                let name = "\(unit.rawValue) far=\(far)"
                let model = try XCTUnwrap(Map3DKyushu885.model(unit, far: far), name)
                XCTAssertEqual(model.length, unit.pitch, accuracy: 0.01, name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, 2.91, accuracy: 0.01, "\(name) is 2.91 m wide")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, name)
                let height: Float = unit == .cab ? 3.825 : unit == .middle ? 3.734 : 4.85
                XCTAssertEqual(model.maximum.z, height, accuracy: 0.01, name)
                XCTAssertTrue(Map3DKyushu885.registration.triangles.contains(model.triangleCount), name)
                XCTAssertTrue(Map3DKyushu885.registration.length.contains(model.length), name)
            }
        }
        // The real set: two 21.65 m cab cars and four 20.50 m middle cars,
        // 125.3 m in all.
        XCTAssertEqual(2 * Map3DKyushu885.Unit.cab.pitch + 4 * Map3DKyushu885.Unit.middle.pitch, 125.3, accuracy: 0.001)
    }

    /// Decisions 1327 and 2154: each car is the studio's whole mesh, none of its
    /// triangles lost on the way in (its report's count), the far car
    /// under half the near one.
    func testEveryCarKeepsTheStudiosTriangles() throws {
        let triangles: [Map3DKyushu885.Unit: (Int, Int)] = [.cab: (10_210, 3_600), .middle: (3_208, 1_176), .pantograph: (3_996, 1_448)]
        for unit in Map3DKyushu885.Unit.allCases {
            let near = try XCTUnwrap(Map3DKyushu885.model(unit)), far = try XCTUnwrap(Map3DKyushu885.model(unit, far: true))
            XCTAssertEqual(near.triangleCount, triangles[unit]!.0, unit.rawValue)
            XCTAssertEqual(far.triangleCount, triangles[unit]!.1, unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
        }
    }

    /// Decision 2154: the six cars together stay within a train's budget
    /// (`tools/train-models/budgets.json`: twelve near cars 240,000
    /// triangles, twelve far ones 120,000, so half of each for six).
    func testTheSixCarsStayWithinATrainsBudget() throws {
        for (far, triangles) in [(false, 34_828), (true, 12_448)] {
            let train = try Map3DKyushu885.Unit.allCases.map { unit in
                2 * (try XCTUnwrap(Map3DKyushu885.model(unit, far: far)).triangleCount)
            }.reduce(0, +)
            XCTAssertEqual(train, triangles, "far=\(far)")
            XCTAssertLessThan(train, far ? 60_000 : 120_000, "far=\(far)")
        }
    }

    /// The wheels stand on the 1,067 mm gauge, and only they and the dark
    /// foot under the cab's snowplough (decision 2154) reach the rail.
    func testTheWheelsStandOnTheNarrowGauge() throws {
        for unit in Map3DKyushu885.Unit.allCases {
            let low = try XCTUnwrap(Map3DKyushu885.model(unit)).vertices.filter { $0.z < 0.05 }
            XCTAssertFalse(low.isEmpty, unit.rawValue)
            XCTAssertTrue(low.allSatisfy { $0.color == Map3DPalette.dark }, "\(unit.rawValue): only the dark running gear reaches the rail")
            let widest = low.map { abs($0.y) }.max() ?? 0
            XCTAssertGreaterThan(widest, 1.067 / 2, unit.rawValue)
            XCTAssertLessThan(widest, 1.067 / 2 + 0.15, unit.rawValue)
        }
    }

    /// Only the palette's colours: a white body, the blue front frame and
    /// line, and nothing that is not the mesh's palette.
    func testTheColoursAreThePalettes() throws {
        let colours = Set(Map3DKyushu885.meshPalette)
        for unit in Map3DKyushu885.Unit.allCases {
            let model = try XCTUnwrap(Map3DKyushu885.model(unit))
            let used = Set(model.vertices.map(\.color))
            XCTAssertTrue(used.isSubset(of: colours), unit.rawValue)
            XCTAssertTrue(used.contains(Map3DPalette.mtrAirportBlue), "\(unit.rawValue): the blue line")
        }
        // The lamps are on the cab car only.
        for unit in [Map3DKyushu885.Unit.middle, .pantograph] {
            let middle = Set(try XCTUnwrap(Map3DKyushu885.model(unit)).vertices.map(\.color))
            XCTAssertFalse(middle.contains(Map3DTrainStyle.headlamp), unit.rawValue)
            XCTAssertFalse(middle.contains(Map3DPalette.lantern), unit.rawValue)
        }
    }

    /// Each door is the run of triangles the studio's tool wrote as its
    /// node, all of them inside its outline on its own wall, and no other
    /// triangle on that wall is.
    func testEachDoorIsAPieceOfItsOwn() throws {
        for unit in Map3DKyushu885.Unit.allCases {
          for far in [false, true] {
            let vertices = try XCTUnwrap(Map3DKyushu885.model(unit, far: far)).vertices
            let doors = Map3DKyushu885.doors(unit, far: far)
            XCTAssertEqual(doors.map { $0.triangles(side: $0.side).upperBound }.max(), vertices.count / 3, "\(unit.rawValue): the doors are the last triangles")
            var taken = Set<Int>()
            for door in doors {
                let run = door.triangles(side: door.side)
                XCTAssertFalse(run.isEmpty, unit.rawValue)
                for triangle in run {
                    taken.insert(triangle)
                    for corner in vertices[3 * triangle ..< 3 * triangle + 3] {
                        XCTAssertTrue(door.contains(Map3DPoint(corner.x, corner.y, corner.z)),
                                      "\(unit.rawValue): triangle \(triangle) is outside its door")
                    }
                }
            }
            XCTAssertEqual(taken.count, doors.map { $0.triangles(side: $0.side).count }.reduce(0, +), "\(unit.rawValue): no triangle in two doors")
            for triangle in 0 ..< vertices.count / 3 where !taken.contains(triangle) {
                let corners = vertices[3 * triangle ..< 3 * triangle + 3].map { Map3DPoint($0.x, $0.y, $0.z) }
                XCTAssertFalse(doors.contains { door in corners.allSatisfy { door.contains($0) } },
                               "\(unit.rawValue): wall triangle \(triangle) lies in a door")
            }
          }
        }
    }

    /// The Relay Kamome is drawn as the 885 series, six cars, and its
    /// odd-numbered trains as the 787 series, where it was the Taroko
    /// until it had its own.
    func testTheRelayKamomeRunsTheSeries885() {
        let line = Map3DRealTrains.japanFormation(system: "jrkyushu", id: "RK", name: "")
        XCTAssertEqual(line, .init(key: Map3DKyushu885.key, cars: 6, alternate: Map3DKyushu787.key))
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushu885.key, in: .english), "Series 885")
    }

    /// Decision 1327: the SM set's six cars as the studio laid them: the
    /// cab car, the pantograph car, two middle cars (the back one turned
    /// round), the pantograph car turned round and the cab car turned
    /// round, near and far, 125.3 m.
    func testTheSetIsTheSMSixCars() throws {
        for far in [false, true] {
            let set = Map3DTrainSet.kyushu885(far: far)
            XCTAssertEqual(set.key, far ? "kyushu885Far" : "kyushu885")
            XCTAssertEqual(set.far, far ? nil : "kyushu885Far")
            let pack = Map3DModelPack.standard
            let names = try (0..<6).map { car in
                let index = try XCTUnwrap(pack.modelIndex(forType: set.key, carIndex: car, count: 6), "far=\(far) car \(car)")
                return pack.models[index].name
            }
            XCTAssertEqual(names, ["head", "panto", "car", "carBack", "pantoBack", "tail"].map { "set-\(set.key)-\($0)" })
            let layout = try XCTUnwrap(pack.layout(forType: set.key, count: 6))
            XCTAssertEqual(layout.map(\.length).reduce(0, +), 125.3, accuracy: 0.1)
        }
    }

    /// Decision 1327: at night the saloon's windows and its passenger
    /// doors' windows are lit, every one of them (as the studio's night
    /// view draws them, decision 2154: 260 near and 156 far on the cab car,
    /// 320 and 192 on the others); the cab's own glass, its windscreen, its
    /// side windows and the crew doors' windows (786 faces near, 242 far),
    /// stays dark at the front car and at the back car turned round. By day
    /// the cab's glass is glass.
    func testTheCabAndItsCrewDoorsAreDarkAtNight() throws {
        XCTAssertEqual(Map3DKyushu885.cabReach, 4.325, accuracy: 0.0001)
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-kyushu885Far-tail"), Map3DKyushu885.cabReach)
        XCTAssertGreaterThan(Map3DKyushu885.cabReach, Map3DTrainLights.cabReach)
        for far in [false, true] {
            let models = Map3DTrainSet.kyushu885(far: far).models()
            let saloon = far ? 192 : 320, cabSaloon = far ? 156 : 260
            XCTAssertEqual(Set(models.map { String($0.name.split(separator: "-").last!) }),
                           ["head", "tail", "car", "carBack", "panto", "pantoBack"])
            for m in models {
                let role = String(m.name.split(separator: "-").last!)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: m), m.name).vertices
                let cab = role == "head" || role == "tail"
                XCTAssertEqual(panes.count / 3, cab ? cabSaloon : saloon, "\(m.name): its lit windows")
                guard cab else { continue }
                let way: Float = role == "head" ? 1 : -1
                var cabGlass = 0
                for start in stride(from: 0, to: m.vertices.count, by: 3) where m.vertices[start].layer == Map3DVertex.trainGlass {
                    let x = (m.vertices[start].x + m.vertices[start + 1].x + m.vertices[start + 2].x) / 3
                    if x * way > Map3DKyushu885.cabGlassFrom { cabGlass += 1 }
                }
                XCTAssertEqual(cabGlass, far ? 242 : 786, "\(m.name): the cab's glass is glass by day")
                XCTAssertTrue(panes.allSatisfy { $0.x * way < Map3DKyushu885.cabGlassFrom }, "\(m.name): the cab and its crew doors dark")
            }
        }
    }

    /// Decision 2154: on each side of the cab car twelve separate windows are
    /// lit, five ahead of the passenger door and seven behind it, besides
    /// the door's own; the dark destination sign beside the door is not one.
    func testTheCabCarHasTwelveWindowsASide() throws {
        for far in [false, true] {
            let cars = Map3DTrainSet.kyushu885(far: far).models()
            for (role, way) in [("head", Float(1)), ("tail", -1)] {
                let car = try XCTUnwrap(cars.first { $0.name.hasSuffix("-" + role) })
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: car)).vertices
                let door = Map3DKyushu885.Unit.cab.passengerDoor
                for side in [Float(1), -1] {
                    var spans = stride(from: 0, to: panes.count, by: 3)
                        .map { panes[$0 ..< $0 + 3] }
                        .filter { $0.allSatisfy { $0.y * side > 0 } }
                        .map { corners in (corners.map { $0.x * way }.min()!, corners.map { $0.x * way }.max()!) }
                        .filter { !(door.contains($0.0) && door.contains($0.1)) }
                    spans.sort { $0.0 < $1.0 }
                    var windows: [ClosedRange<Float>] = []
                    for (low, high) in spans {
                        if let last = windows.last, low < last.upperBound + 0.02 {
                            windows[windows.count - 1] = last.lowerBound ... max(last.upperBound, high)
                        } else {
                            windows.append(low ... high)
                        }
                    }
                    let name = "\(car.name) side \(side)"
                    XCTAssertEqual(windows.count, 12, name)
                    XCTAssertEqual(windows.filter { $0.lowerBound > door.upperBound }.count, 5, "\(name): ahead of the door")
                    XCTAssertEqual(windows.filter { $0.upperBound < door.lowerBound }.count, 7, "\(name): behind the door")
                }
            }
        }
    }

    /// Decisions 1327 and 2154: the lamps lit as the studio's night view
    /// draws them: the head's white faces at the front (24 near, 8 far),
    /// the tail's red ones at the back (20 near, 4 far), none between the
    /// cars.
    func testTheLampsAsTheStudioDrewThem() throws {
        for far in [false, true] {
            let cars = Map3DTrainSet.kyushu885(far: far).build()
            let head = cars.head, tail = try XCTUnwrap(cars.tail)
            let glowing = { (m: Map3DModelPack.Model, colour: UInt32) in
                m.vertices.filter { $0.layer == Map3DVertex.glowing && $0.color == colour }.count / 3
            }
            XCTAssertEqual(glowing(head, Map3DTrainStyle.headlamp), far ? 8 : 24, "far=\(far): the head's white lamps")
            XCTAssertEqual(glowing(head, Map3DPalette.lantern), 0, "far=\(far): the head's red lamps dark")
            XCTAssertEqual(glowing(tail, Map3DPalette.lantern), far ? 4 : 20, "far=\(far): the tail's red lamps")
            XCTAssertEqual(glowing(tail, Map3DTrainStyle.headlamp), 0, "far=\(far): the tail's white lamps dark")
            for middle in [cars.middle, cars.pantograph].compactMap({ $0 }) {
                XCTAssertFalse(middle.vertices.contains { $0.layer == Map3DVertex.glowing }, "far=\(far): no lamps between the cars")
            }
        }
    }
}

private extension Map3DKyushu885.Unit {
    /// Where the passenger door is along the car.
    var passengerDoor: ClosedRange<Float> {
        Map3DKyushu885.doors(self).first { !$0.crew }!.x
    }
}
