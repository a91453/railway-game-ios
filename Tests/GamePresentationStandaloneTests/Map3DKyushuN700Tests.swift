import XCTest
@testable import GamePresentation

/// Decision 2276: the Kyushu Shinkansen's N700 series, the author's studio's
/// cars in the palette's colours, in the place of decision 977's.
final class Map3DKyushuN700Tests: XCTestCase {
    /// Each of the eight cars is drawn near under 500 m and by its own far
    /// model from there on, and the far one has windows to light too.
    func testEveryCarHasItsFarModelFrom500Metres() throws {
        let pack = Map3DModelPack.standard
        let key = Map3DKyushuN700.key
        XCTAssertTrue(Map3DTrainSet.nearOnly.contains(key))
        XCTAssertEqual(Map3DTrainSet.reach(of: key), 500)
        let roles = ["head", "panto", "car", "car", "carBack", "carBack", "pantoBack", "tail"]
        for (car, role) in roles.enumerated() {
            let near = try XCTUnwrap(pack.modelIndex(forType: key, carIndex: car, count: 8))
            let far = try XCTUnwrap(pack.index(of: "set-\(Map3DKyushuN700.farKey)-\(role)"))
            XCTAssertEqual(pack.models[near].name, "set-\(key)-\(role)")
            XCTAssertEqual(pack.model(near, forType: key, count: 8, at: 499), near)
            for distance: Float in [500, 501, 600] {
                XCTAssertEqual(pack.model(near, forType: key, count: 8, at: distance), far)
            }
            XCTAssertNotNil(pack.lights[far]?.windows)
        }
    }

    func testAllUnitsDecodeAtTheRealSize() throws {
        for unit in Map3DKyushuN700.Unit.allCases {
            let model = try XCTUnwrap(Map3DKyushuN700.model(unit), unit.rawValue)
            XCTAssertEqual(model.length, unit.pitch, accuracy: 0.01, unit.rawValue)
            XCTAssertEqual(model.maximum.y - model.minimum.y, 3.36, accuracy: 0.02, "\(unit.rawValue) is 3.36 m wide")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.03, unit.rawValue)
            XCTAssertTrue(Map3DKyushuN700.registration.triangles.contains(model.triangleCount), unit.rawValue)
            // The far model: the same box, under 45 % of the triangles, no colour of its own.
            let far = try XCTUnwrap(Map3DKyushuN700.model(unit, far: true), unit.rawValue)
            for (a, b) in [(far.minimum, model.minimum), (far.maximum, model.maximum)] {
                XCTAssertEqual(a.x, b.x, accuracy: 0.005, unit.rawValue)
                XCTAssertEqual(a.y, b.y, accuracy: 0.005, unit.rawValue)
                XCTAssertEqual(a.z, b.z, accuracy: 0.005, unit.rawValue)
            }
            XCTAssertTrue(Map3DKyushuN700.registration.triangles.contains(far.triangleCount), unit.rawValue)
            XCTAssertLessThan(Double(far.triangleCount), Double(model.triangleCount) * 0.45, unit.rawValue)
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(model.vertices.map(\.color))), unit.rawValue)
        }
        // The roof 3.60 m up; the cab carries its aerial a little over it,
        // the second and the seventh car a pantograph raised to 4.58 m.
        XCTAssertEqual(try XCTUnwrap(Map3DKyushuN700.model(.pantograph)).maximum.z, 4.58, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(Map3DKyushuN700.model(.middle)).maximum.z, 3.60, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(Map3DKyushuN700.model(.cab)).maximum.z, 3.82, accuracy: 0.02)
    }

    /// The wheels stand on standard-gauge rails: 1,435 mm between the
    /// rails' inner faces, the wheels' outer faces a little wider.
    func testTheWheelsStandOnStandardGauge() throws {
        for unit in Map3DKyushuN700.Unit.allCases {
            let low = try XCTUnwrap(Map3DKyushuN700.model(unit)).vertices.filter { $0.z < 0.05 }
            XCTAssertFalse(low.isEmpty, unit.rawValue)
            XCTAssertTrue(low.allSatisfy { $0.color == Map3DPalette.slateRoofTile }, "\(unit.rawValue): only the wheels reach the rail")
            let widest = low.map { abs($0.y) }.max() ?? 0
            XCTAssertGreaterThan(widest, 1.435 / 2, unit.rawValue)
            XCTAssertLessThan(widest, 1.435 / 2 + 0.2, unit.rawValue)
        }
    }

    /// The real train's colours (the owner, 2026-11-25): a pale white-blue
    /// body down to the skirts' foot, and under the windows a navy line
    /// with a thin gold line along each edge. No colour that is not the
    /// palette's.
    func testTheBodyIsWhiteBlueWithTheNavyAndGoldLine() throws {
        XCTAssertEqual(Map3DPalette.kyushuWhiteBlue, Map3DColor.rgb(0xD8E5EB))
        XCTAssertEqual(Map3DPalette.kyushuNavy, Map3DColor.rgb(0x214168))
        XCTAssertEqual(Map3DPalette.kyushuGold, Map3DColor.rgb(0x897455))
        let colours: Set<UInt32> = [
            Map3DPalette.kyushuWhiteBlue, Map3DPalette.kyushuNavy, Map3DPalette.kyushuGold, Map3DTrainStyle.glass,
            Map3DPalette.ground, Map3DPalette.tankSteel, Map3DPalette.slateRoofTile, Map3DPalette.signBracket,
            Map3DPalette.rail, Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern, Map3DPalette.steel, Map3DPalette.mtrCream,
        ]
        XCTAssertEqual(Set(Map3DKyushuN700.meshPalette), colours)
        for unit in Map3DKyushuN700.Unit.allCases {
            let model = try XCTUnwrap(Map3DKyushuN700.model(unit))
            XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: colours), unit.rawValue)
            let side = model.vertices.filter { abs($0.x) < 5 && abs($0.y) > 1.5 }
            let body = side.filter { $0.color == Map3DPalette.kyushuWhiteBlue }.map(\.z)
            XCTAssertGreaterThan(body.max() ?? 0, 2.6, unit.rawValue)
            XCTAssertLessThan(body.min() ?? 9, 0.5, "\(unit.rawValue): the skirts the body's colour")
            let centre = stride(from: 0, to: model.vertices.count, by: 3).flatMap { i -> [Map3DVertex] in
                let tri = Array(model.vertices[i..<i + 3])
                guard tri.contains(where: { $0.x <= 0 }), tri.contains(where: { $0.x >= 0 }) else { return [] }
                return tri
            }
            let navy = centre.filter { $0.color == Map3DPalette.kyushuNavy }.map(\.z)
            let gold = centre.filter { $0.color == Map3DPalette.kyushuGold }.map(\.z)
            let glass = side.filter { $0.color == Map3DTrainStyle.glass }.map(\.z)
            XCTAssertFalse(navy.isEmpty, unit.rawValue)
            XCTAssertFalse(gold.isEmpty, unit.rawValue)
            XCTAssertFalse(glass.isEmpty, unit.rawValue)
            // The gold lines 3 cm each, the navy line 10 cm between them.
            let foot = try XCTUnwrap(gold.min()), top = try XCTUnwrap(gold.max())
            XCTAssertEqual(try XCTUnwrap(navy.min()) - foot, 0.03, accuracy: 0.006, unit.rawValue)
            XCTAssertEqual(top - (try XCTUnwrap(navy.max())), 0.03, accuracy: 0.006, unit.rawValue)
            XCTAssertEqual(top - foot, 0.160, accuracy: 0.001, unit.rawValue)
            XCTAssertLessThan(top, glass.min() ?? 0, "\(unit.rawValue): the line under the windows")
        }
    }

    /// Every door has its seams round it (the owner, 2026-11-25: a door's
    /// small window must not float on the wall): thin steel-grey lines on
    /// the side walls, some 1.9 m high, the door between them the body's
    /// colour; the cab car has its crew door and two doors a side, the
    /// middle car a door at each end a side.
    func testEveryDoorHasItsSeams() throws {
        for unit in Map3DKyushuN700.Unit.allCases {
            let model = try XCTUnwrap(Map3DKyushuN700.model(unit))
            for door in Map3DKyushuN700.doors(unit) {
                let range = door.triangles(side: door.side)
                let leaf = model.vertices[3 * range.lowerBound ..< 3 * range.upperBound]
                let seams = leaf.filter { $0.color == Map3DPalette.steel }
                XCTAssertGreaterThan(seams.count, 15)
                XCTAssertTrue(seams.allSatisfy { $0.y * door.side > 1.3 })
                XCTAssertEqual(try XCTUnwrap(seams.map(\.z).max()) - (seams.map(\.z).min() ?? 0), 1.88, accuracy: 0.01)
                let glass = leaf.filter { $0.color == Map3DTrainStyle.glass }
                XCTAssertFalse(glass.isEmpty)
                for x in [door.x.lowerBound, door.x.upperBound] {
                    XCTAssertTrue(seams.contains { abs($0.x - x) < 0.025 })
                }
            }
        }
    }

    /// Each door is a run of triangles of its own, all within its outline
    /// and on its own wall, so it can slide open at a platform (the cab
    /// car's crew doors stay shut): 520 faces on the cab car's six doors,
    /// 432 on the other cars' four.
    func testEachDoorIsAPieceOfItsOwn() throws {
        for unit in Map3DKyushuN700.Unit.allCases {
            let model = try XCTUnwrap(Map3DKyushuN700.model(unit))
            let doors = Map3DKyushuN700.doors(unit)
            var used = Set<Int>()
            for side: Float in [-1, 1] {
                let leaves = doors.filter { $0.side == side }
                XCTAssertEqual(leaves.count, unit.isCab ? 3 : 2)
                XCTAssertEqual(leaves.filter(\.crew).count, unit.isCab ? 1 : 0)
                for door in leaves {
                    let range = door.triangles(side: side)
                    XCTAssertGreaterThan(range.count, 40)
                    XCTAssertTrue(door.triangles(side: -side).isEmpty)
                    XCTAssertGreaterThanOrEqual(door.x.upperBound - door.x.lowerBound, door.crew ? 0.599 : 0.959)
                    XCTAssertEqual(door.z.upperBound - door.z.lowerBound, 1.88, accuracy: 0.001)
                    for i in range {
                        XCTAssertTrue(used.insert(i).inserted)
                        for v in model.vertices[3 * i ..< 3 * i + 3] {
                            XCTAssertTrue(door.contains(Map3DPoint(v.x, v.y, v.z)))
                            XCTAssertGreaterThan(side * v.y, door.wall)
                        }
                    }
                }
            }
            XCTAssertEqual(used.count, unit.isCab ? 520 : 432)
        }
    }

    /// Decision 977, section 8: the real cars' proportions, the windows
    /// as the ruler. The windows 1.04 m apart as the seats are (the cab
    /// car's 1.035 m), fourteen a side on the cab car (the real car 8 has
    /// fourteen) and twenty on the others; the middle car's doors 0.94 m from its ends to their middle
    /// (the real car's 0.74 m), and the nose's tip 8.5 m ahead of the
    /// driver's door's middle (the real car's about 8.0 m).
    func testTheCarsAreAtTheRealCarsProportions() throws {
        for unit in Map3DKyushuN700.Unit.allCases {
            let model = try XCTUnwrap(Map3DKyushuN700.model(unit))
            for side: Float in [-1, 1] {
                // The windows along the car: the glass triangles of the
                // side wall, the doors' own windows left out, each window
                // the triangles whose spans along the car touch.
                let doors = Map3DKyushuN700.doors(unit)
                var spans: [(low: Float, high: Float)] = []
                for first in stride(from: 0, to: model.vertices.count, by: 3) {
                    let points = model.vertices[first..<first + 3]
                    guard points.allSatisfy({ $0.color == Map3DTrainStyle.glass && $0.y * side > 1.58 }) else { continue }
                    let low = points.map(\.x).min() ?? 0, high = points.map(\.x).max() ?? 0
                    if doors.contains(where: { $0.x.contains((low + high) / 2) }) { continue }
                    spans.append((low, high))
                }
                var windows: [(low: Float, high: Float)] = []
                for span in spans.sorted(by: { $0.low < $1.low }) {
                    if let last = windows.last, span.low <= last.high + 0.005 {
                        windows[windows.count - 1].high = max(last.high, span.high)
                    } else {
                        windows.append(span)
                    }
                }
                // The cab car's small window by its back door is not one of the seats'.
                let seats = windows.filter { abs(($0.high - $0.low) - 0.456) < 0.001 }
                XCTAssertEqual(seats.count, unit.isCab ? 14 : 20, "\(unit.rawValue) side \(side)")
                let middles = seats.map { ($0.low + $0.high) / 2 }
                let pitch = ((middles.last ?? 0) - (middles.first ?? 0)) / Float(max(middles.count - 1, 1))
                XCTAssertEqual(pitch, unit.isCab ? 1.035 : 1.04, accuracy: 0.001, "\(unit.rawValue) side \(side)")
            }
        }
        let middleDoor = try XCTUnwrap(Map3DKyushuN700.doors(.middle).first { $0.x.lowerBound > 0 })
        XCTAssertEqual(12.5 - (middleDoor.x.lowerBound + middleDoor.x.upperBound) / 2, 0.94, accuracy: 0.01)
        let crew = try XCTUnwrap(Map3DKyushuN700.doors(.cab).first { $0.crew })
        XCTAssertEqual(27.35 / 2 - (crew.x.lowerBound + crew.x.upperBound) / 2, 8.535, accuracy: 0.001)
    }

    /// The bogies stand where the real car's do (3.75 m from a coupling
    /// face, 17.5 m apart; the cab car's front one 6.10 m behind the nose's
    /// tip), and each sits in the middle of the opening in the skirts that
    /// shows its wheels (the owner, 2026-11-26: the openings had stretched
    /// with the body and the wheels stood at one end of them).
    func testTheWheelsAreInTheMiddleOfTheirOpenings() throws {
        for unit in Map3DKyushuN700.Unit.allCases {
            let model = try XCTUnwrap(Map3DKyushuN700.model(unit))
            let half = unit.pitch / 2
            let wheels = model.vertices.filter { $0.color == Map3DPalette.slateRoofTile && $0.z < 0.3 }.map(\.x).sorted()
            var axles: [[Float]] = []
            for x in wheels {
                if let last = axles.last?.last, x - last < 0.8 { axles[axles.count - 1].append(x) } else { axles.append([x]) }
            }
            XCTAssertEqual(axles.count, 4, unit.rawValue)
            guard axles.count == 4 else { continue }
            // The skirts' foot along the side walls: where the openings begin and end.
            var feet: [Float] = []
            for i in stride(from: 0, to: model.vertices.count, by: 3) {
                let t = Array(model.vertices[i ..< i + 3])
                guard t.allSatisfy({ $0.color == Map3DPalette.kyushuWhiteBlue && $0.y > 1.1 }) else { continue }
                for k in 0..<3 {
                    let a = t[k], b = t[(k + 1) % 3]
                    if (a.z < 0.480) != (b.z < 0.480) {
                        feet.append(a.x + (b.x - a.x) * (0.480 - a.z) / (b.z - a.z))
                    }
                }
            }
            var centres: [Float] = []
            for pair in [axles[0] + axles[1], axles[2] + axles[3]] {
                let low = pair.min() ?? 0, high = pair.max() ?? 0, centre = (low + high) / 2
                centres.append(centre)
                let front = try XCTUnwrap(feet.filter { $0 < low }.max(), unit.rawValue)
                let back = try XCTUnwrap(feet.filter { $0 > high }.min(), unit.rawValue)
                XCTAssertEqual((front + back) / 2, centre, accuracy: 0.01, "\(unit.rawValue): the opening's middle is the bogie's")
                XCTAssertEqual(back - front, 4.40, accuracy: 0.05, unit.rawValue)
            }
            XCTAssertEqual(centres[1] - centres[0], 17.5, accuracy: 0.01, unit.rawValue)
            XCTAssertEqual(centres[0], -half + 3.75, accuracy: 0.01, unit.rawValue)
            if unit.isCab {
                XCTAssertEqual(half - centres[1], 6.10, accuracy: 0.01, "the front bogie 6.10 m behind the nose's tip")
            }
        }
    }

    /// Between two cars a full-width hood in the real train's beige, flush
    /// with the body from the skirts to the roof, so the gap between two
    /// cars is not seen through (the old cars had only a narrow gangway,
    /// 0.6 m of open air beside it); only the couplers' wedges are dark.
    /// The cab car has it at its back, the middle car at both ends.
    func testAGangwayHoodClosesTheGapBetweenTwoCars() throws {
        for unit in Map3DKyushuN700.Unit.allCases {
            let model = try XCTUnwrap(Map3DKyushuN700.model(unit))
            let half = unit.pitch / 2
            for end: Float in unit.isCab ? [-1] : [-1, 1] {
                let hood = model.vertices.filter { $0.color == Map3DPalette.mtrCream && $0.x * end > 0 }
                XCTAssertFalse(hood.isEmpty, "\(unit.rawValue) end \(end)")
                // Within 4 cm of the coupling plane at the middle, as wide
                // as the body and from near the skirts to near the roof.
                XCTAssertGreaterThan(hood.map { $0.x * end }.max() ?? 0, half - 0.04, unit.rawValue)
                XCTAssertLessThanOrEqual(hood.map { $0.x * end }.max() ?? 0, half - 0.02 + 0.001, unit.rawValue)
                XCTAssertEqual((hood.map(\.y).max() ?? 0) - (hood.map(\.y).min() ?? 0), 3.36, accuracy: 0.05, unit.rawValue)
                XCTAssertGreaterThan((hood.map(\.z).max() ?? 0) - (hood.map(\.z).min() ?? 0), 2.5, unit.rawValue)
            }
            if unit.isCab {
                XCTAssertTrue(model.vertices.allSatisfy { $0.color != Map3DPalette.mtrCream || $0.x < 0 }, "no hood at the nose")
            }
        }
    }

    /// The glass is marked face by face, so the pack guesses none; the
    /// cab's lamps are at its nose and the middle car has none.
    func testTheGlassAndTheLampsAreMarked() throws {
        for unit in Map3DKyushuN700.Unit.allCases {
            let model = try XCTUnwrap(Map3DKyushuN700.model(unit))
            XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(model), unit.rawValue)
        }
        let cab = try XCTUnwrap(Map3DKyushuN700.model(.cab))
        for lens in [Map3DTrainStyle.headlamp, Map3DPalette.lantern] {
            let xs = cab.vertices.filter { $0.color == lens }.map(\.x)
            XCTAssertFalse(xs.isEmpty)
            XCTAssertGreaterThan(xs.min() ?? 0, Map3DKyushuN700.Unit.cab.pitch * 0.2, "the lamps on the nose")
        }
        // The headlamps outside, the tail lamps beside them towards the nose's centre line.
        func side(_ lens: UInt32) -> Float {
            let ys = cab.vertices.filter { $0.color == lens }.map { abs($0.y) }
            return ys.reduce(0, +) / Float(max(ys.count, 1))
        }
        XCTAssertGreaterThan(side(Map3DTrainStyle.headlamp), side(Map3DPalette.lantern) + 0.1)
        // The aerial's fin on the roof is a closed plate 2.5 cm thick, seen from either side.
        let fin = cab.vertices.filter { $0.z > 3.61 }
        XCTAssertFalse(fin.filter { $0.ny > 0.9 }.isEmpty)
        XCTAssertFalse(fin.filter { $0.ny < -0.9 }.isEmpty)
        XCTAssertEqual((fin.map(\.y).max() ?? 0) - (fin.map(\.y).min() ?? 0), 0.025, accuracy: 0.002)
        // The windscreen over the nose, on the car's centre line too.
        XCTAssertFalse(cab.vertices.filter { $0.color == Map3DTrainStyle.glass && $0.x > 6 && abs($0.y) < 0.3 }.isEmpty)
        let middle = try XCTUnwrap(Map3DKyushuN700.model(.middle))
        XCTAssertTrue(middle.vertices.allSatisfy { $0.color != Map3DTrainStyle.headlamp && $0.color != Map3DPalette.lantern })
    }

    /// Eight cars as the real trains run, a cab at each end, the head's
    /// white lamps and the tail's red lamps lit.
    func testTheEightCarsAreLaidAsTheRealTrains() throws {
        let pack = Map3DModelPack.standard
        let key = Map3DKyushuN700.key
        let cars = Map3DKyushuN700.cars
        XCTAssertEqual(cars, 8)
        let models = try (0..<cars).map { car in
            pack.models[try XCTUnwrap(pack.modelIndex(forType: key, carIndex: car, count: cars))]
        }
        XCTAssertEqual(models.map(\.name), ["head", "panto", "car", "car", "carBack", "carBack", "pantoBack", "tail"].map { "set-\(key)-\($0)" })
        let layout = try XCTUnwrap(pack.layout(forType: key, count: cars))
        XCTAssertEqual(layout.map(\.length).reduce(0, +), 27.35 * 2 + 25.0 * 6, accuracy: 0.1, "204.7 m, as the real train")
        // Decision 449: the pack lights a running car's lamps only at its
        // train's ends, the head's white and the tail's red.
        let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
        let head = try XCTUnwrap(pack.lights[try XCTUnwrap(pack.index(of: set.headName))]).lamps(atFront: true)
        XCTAssertFalse(head.head.isEmpty)
        XCTAssertTrue(head.head.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 5 })
        let tail = try XCTUnwrap(pack.lights[try XCTUnwrap(pack.index(of: set.tailName))]).lamps(atFront: false)
        XCTAssertFalse(tail.tail.isEmpty)
        XCTAssertTrue(tail.tail.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -5 })
    }

    /// The whole train's triangles, near and far (`docs/decisions/2276.md`).
    func testTheWholeTrainsTriangles() throws {
        let pack = Map3DModelPack.standard
        for (key, triangles) in [(Map3DKyushuN700.key, 34_912), (Map3DKyushuN700.farKey, 14_780)] {
            let cars = try ["head", "panto", "car", "car", "carBack", "carBack", "pantoBack", "tail"].map { role in
                pack.models[try XCTUnwrap(pack.index(of: "set-\(key)-\(role)"), role)].triangleCount
            }
            XCTAssertEqual(cars.reduce(0, +), triangles, key)
        }
    }

    /// The two pantographs stand at the ends nearer the train's middle: at
    /// the back of the second car, at the front of the seventh.
    func testThePantographsFaceTheTrainsMiddle() throws {
        let pack = Map3DModelPack.standard
        for key in [Map3DKyushuN700.key, Map3DKyushuN700.farKey] {
            for (role, ahead) in [("panto", Float(-1)), ("pantoBack", 1)] {
                let raised = pack.models[try XCTUnwrap(pack.index(of: "set-\(key)-\(role)"), role)].vertices.filter { $0.z > 4.4 }
                XCTAssertFalse(raised.isEmpty, "\(key) \(role)")
                XCTAssertTrue(raised.allSatisfy { $0.x * ahead > 5 }, "\(key) \(role)")
            }
        }
    }

    /// At night the windows are lit from the back door's to the front
    /// passenger door's, near and far, and the crew doors' windows and the
    /// windscreen are not, at either end of the train.
    func testTheCabIsDarkAtNight() throws {
        let pack = Map3DModelPack.standard
        for key in [Map3DKyushuN700.key, Map3DKyushuN700.farKey] {
            for (role, ahead) in [("head", Float(1)), ("tail", -1)] {
                let name = "set-\(key)-\(role)", index = try XCTUnwrap(pack.index(of: name))
                XCTAssertEqual(Map3DTrainLights.cabReach(for: name), Map3DKyushuN700.cabReach, name)
                let lit = pack.models[try XCTUnwrap(pack.lights[index]?.windows, name)].vertices.map { $0.x * ahead }
                XCTAssertEqual(lit.max() ?? 0, 4.20, accuracy: 0.01, "\(name): the front passenger door's window")
                XCTAssertEqual(lit.min() ?? 0, -12.75, accuracy: 0.01, "\(name): the back door's")
                XCTAssertTrue(pack.models[index].vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.x * ahead > 6 },
                              "\(name): the windscreen is glass by day")
            }
        }
    }

    /// Decision 2268: the nose is one smooth curve, its painted corners'
    /// normals turned from their triangles' own; the glass stays flat.
    func testTheNoseIsSmoothAndTheGlassFlat() throws {
        for far in [false, true] {
            let vertices = try XCTUnwrap(Map3DKyushuN700.model(.cab, far: far)).vertices
            var turned = 0, painted = 0
            for first in stride(from: 0, to: vertices.count, by: 3) {
                let face = Map3DTrainNormals.faceNormal(vertices, first)
                let along = vertices[first ..< first + 3].map { $0.nx * face.x + $0.ny * face.y + $0.nz * face.z }
                if vertices[first].layer == Map3DVertex.trainGlass {
                    XCTAssertTrue(along.allSatisfy { $0 > 0.999 }, "a pane's corner turned at \(vertices[first].x)")
                } else if vertices[first].color == Map3DPalette.kyushuWhiteBlue, vertices[first].x > 6, face.z > 0.25 {
                    painted += 1
                    if along.contains(where: { $0 < 0.9999 }) { turned += 1 }
                    XCTAssertTrue(along.allSatisfy { $0 > 0.8 }, "a corner turned too far at \(vertices[first].x)")
                }
            }
            XCTAssertGreaterThan(painted, far ? 200 : 400)
            XCTAssertGreaterThan(Double(turned), Double(painted) * 0.8, "far \(far)")
        }
    }

    /// The garage lists it under Japan, on standard gauge, and the Kyushu
    /// Shinkansen's own trains are drawn as it.
    func testTheGarageAndTheKyushuShinkansenUseIt() throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DKyushuN700.key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.defaultCars, 8)
        XCTAssertEqual(entry.fewestCars, 8)
        XCTAssertEqual(entry.gauge, 1.435)
        // Decision 978: the line's other fleet is the 800 series.
        XCTAssertEqual(Map3DRealTrains.formation(system: "kyushushinkansen", id: "KS", name: "KS"),
                       .init(key: Map3DKyushuN700.key, cars: 8, alternate: Map3DKyushu800.key))
    }
}
