import XCTest
@testable import GamePresentation

/// Decision 1028 (continued), rebuilt by decision 1323: JR Kyushu's 787
/// series, the Relay Kamome's other train, its four cars near and far;
/// decision 2206: made again with a smooth nose and the studio's standard
/// bogies and pantographs.
final class Map3DKyushu787Tests: XCTestCase {
    /// Each car's triangles, near and far, as the studio's report counts
    /// them: no face lost in the conversion.
    static let triangles: [Map3DKyushu787.Unit: (near: Int, far: Int)] = [
        .cab: (9_126, 3_654), .cabPantograph: (11_348, 4_154), .middlePantograph: (4_978, 1_208), .middle: (3_648, 1_012),
    ]

    func testEveryCarDecodesAtTheRealSize() throws {
        for unit in Map3DKyushu787.Unit.allCases { for far in [false, true] {
            let name = "\(unit.rawValue) far=\(far)"
            let model = try XCTUnwrap(Map3DKyushu787.model(unit, far: far), name)
            XCTAssertEqual(model.length, unit.pitch, accuracy: 0.01, name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, 2.944, accuracy: 0.01, "\(name) is 2.944 m wide")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, name)
            XCTAssertEqual(model.maximum.z, unit.height, accuracy: 0.01, name)
            let counts = try XCTUnwrap(Self.triangles[unit])
            XCTAssertEqual(model.triangleCount, far ? counts.far : counts.near, name)
            XCTAssertTrue(Map3DKyushu787.registration.triangles.contains(model.triangleCount), name)
            XCTAssertTrue(Map3DKyushu787.registration.length.contains(model.length), name)
        }}
        // The BM six-car set: two 21.60 m cab cars and four 20.50 m middle
        // cars, 125.2 m in all.
        XCTAssertEqual(2 * Map3DKyushu787.Unit.cab.pitch + 4 * Map3DKyushu787.Unit.middle.pitch, 125.2, accuracy: 0.001)
    }

    /// Each far car has under 45% of its near car's triangles, in the very
    /// same outline.
    func testTheFarCarsAreUnder45PercentInTheSameOutline() throws {
        for unit in Map3DKyushu787.Unit.allCases {
            let near = try XCTUnwrap(Map3DKyushu787.model(unit)), far = try XCTUnwrap(Map3DKyushu787.model(unit, far: true))
            XCTAssertLessThan(far.triangleCount * 100, near.triangleCount * 45, unit.rawValue)
            XCTAssertEqual(near.minimum, far.minimum, unit.rawValue)
            XCTAssertEqual(near.maximum, far.maximum, unit.rawValue)
        }
    }

    /// Decision 2206: the six cars together stay within a train's budget
    /// (`tools/train-models/budgets.json`: twelve near cars 240,000
    /// triangles, twelve far ones 120,000, so half of each for six).
    func testTheSixCarsStayWithinATrainsBudget() throws {
        let formation: [Map3DKyushu787.Unit] = [.cab, .middlePantograph, .middle, .middle, .middle, .cabPantograph]
        for (far, triangles) in [(false, 36_396), (true, 12_052)] {
            let train = try formation.reduce(0) { sum, unit in try sum + XCTUnwrap(Map3DKyushu787.model(unit, far: far)).triangleCount }
            XCTAssertEqual(train, triangles, "far=\(far)")
            XCTAssertLessThan(train, far ? 60_000 : 120_000, "far=\(far)")
        }
    }

    /// Decision 2206: by day both glasses are glass, the saloon's and the
    /// cab's, and nothing else is: read from the mesh's own palette indices,
    /// for the two have one colour. In a cab car the cab's lies beyond 7.0 m
    /// of the middle, the saloon's short of it.
    func testBothGlassesAreGlassByDay() throws {
        for unit in Map3DKyushu787.Unit.allCases { for far in [false, true] {
            let model = try XCTUnwrap(Map3DKyushu787.model(unit, far: far))
            let slots = try Self.slots(of: model)
            for (triangle, slot) in slots.enumerated() {
                let corners = model.vertices[3 * triangle ..< 3 * triangle + 3], face = corners.first!
                let saloon = slot == Map3DKyushu787.glassIndex, cab = slot == Map3DKyushu787.cabGlassIndex
                XCTAssertEqual(face.layer == Map3DVertex.trainGlass, (saloon || cab) && face.nz >= Map3DTrainMaterial.lowestNormal,
                               "\(model.name) triangle \(triangle)")
                if saloon, unit.isCab { XCTAssertTrue(corners.allSatisfy { $0.x < Map3DKyushu787.cabGlassFrom }, "\(model.name) triangle \(triangle)") }
                if cab { XCTAssertTrue(corners.allSatisfy { $0.x > Map3DKyushu787.cabGlassFrom }, "\(model.name) triangle \(triangle)") }
            }
            XCTAssertTrue(slots.contains(Map3DKyushu787.glassIndex), model.name)
            XCTAssertEqual(slots.contains(Map3DKyushu787.cabGlassIndex), unit.isCab, model.name)
        }}
    }

    /// Each triangle's palette index, read from the encoded mesh
    /// (``Map3DRedCommuter/decodedMesh(_:named:palette:glass:cabGlass:lamps:perMetre:)``'s format).
    private static func slots(of model: Map3DModelPack.Model) throws -> [Int] {
        let text = try XCTUnwrap(Map3DKyushu787.encoded[model.name], model.name)
        let data = [UInt8](try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters)))
        let faces = 2 + (Int(data[0]) + Int(data[1]) * 256) * 6 + 2
        XCTAssertEqual(data.count, faces + model.triangleCount * 7, "\(model.name): no triangle left out")
        return stride(from: faces + 6, to: data.count, by: 7).map { Int(data[$0]) }
    }

    /// The wheels stand on the 1,067 mm gauge, and only they reach the rail.
    func testTheWheelsStandOnTheNarrowGauge() throws {
        for unit in Map3DKyushu787.Unit.allCases { for far in [false, true] {
            let name = "\(unit.rawValue) far=\(far)"
            let low = try XCTUnwrap(Map3DKyushu787.model(unit, far: far)).vertices.filter { $0.z < 0.05 }
            XCTAssertFalse(low.isEmpty, name)
            XCTAssertTrue(low.allSatisfy { $0.color == Map3DPalette.dark }, "\(name): only the wheels reach the rail")
            let widest = low.map { abs($0.y) }.max() ?? 0
            XCTAssertGreaterThan(widest, 1.067 / 2, name)
            XCTAssertLessThan(widest, 1.067 / 2 + 0.15, name)
        }}
    }

    /// Only the palette's colours: the charcoal body, the darker skirt,
    /// the slate roof fairing; the lamps on the cab cars only, the
    /// insulators on the pantograph cars only.
    func testTheColoursAreThePalettes() throws {
        let colours = Set(Map3DKyushu787.meshPalette)
        for unit in Map3DKyushu787.Unit.allCases { for far in [false, true] {
            let name = "\(unit.rawValue) far=\(far)"
            let used = Set(try XCTUnwrap(Map3DKyushu787.model(unit, far: far)).vertices.map(\.color))
            XCTAssertTrue(used.isSubset(of: colours), name)
            XCTAssertTrue(used.contains(Map3DPalette.mtrCharcoal), "\(name): the body")
            XCTAssertTrue(used.contains(Map3DPalette.tymetroDark), "\(name): the skirt")
            XCTAssertTrue(used.contains(Map3DPalette.roofSlate), "\(name): the roof fairing")
            for lamp in [Map3DTrainStyle.headlamp, Map3DPalette.lantern, Map3DPalette.platformEdge] {
                XCTAssertEqual(used.contains(lamp), unit.isCab, "\(name): lamp \(String(lamp, radix: 16))")
            }
            XCTAssertEqual(used.contains(Map3DPalette.ballast), unit.hasPantograph, "\(name): the insulators")
        }}
    }

    /// A pantograph car's raised pantograph reaches 4.85 m, its head
    /// steel horns and dark carbon strips; every other car stops at the air
    /// conditioners' hood.
    func testThePantographsAreRaisedOnTwoCars() throws {
        for unit in Map3DKyushu787.Unit.allCases { for far in [false, true] {
            let model = try XCTUnwrap(Map3DKyushu787.model(unit, far: far))
            let top = model.vertices.filter { $0.z > 4.1 }
            XCTAssertEqual(!top.isEmpty, unit.hasPantograph, "\(unit.rawValue) far=\(far)")
            // Above the roof only the pantograph with its joints, its
            // insulators and its feet; its head, the highest, steel and
            // dark strips.
            let allowed: Set<UInt32> = [Map3DPalette.steel, Map3DPalette.ballast, Map3DPalette.dark, Map3DPalette.rail]
            XCTAssertTrue(Set(top.map(\.color)).isSubset(of: allowed), "\(unit.rawValue) far=\(far): \(Set(top.map(\.color)))")
            XCTAssertTrue(top.filter { $0.z > 4.8 }.allSatisfy { [Map3DPalette.steel, Map3DPalette.dark].contains($0.color) },
                          "\(unit.rawValue) far=\(far): a steel head with dark strips")
        }}
    }

    /// Each door is the run of triangles the studio's tool wrote as its
    /// node, all of them inside its outline on its own wall, and no other
    /// triangle on that wall is.
    func testEachDoorIsAPieceOfItsOwn() throws {
        for unit in Map3DKyushu787.Unit.allCases { for far in [false, true] {
            let name = "\(unit.rawValue) far=\(far)"
            let vertices = try XCTUnwrap(Map3DKyushu787.model(unit, far: far)).vertices
            let doors = Map3DKyushu787.doors(unit, far: far)
            XCTAssertEqual(doors.count, unit.isCab ? 4 : 2, name)
            var taken = Set<Int>()
            for door in doors {
                let run = door.triangles(side: door.side)
                XCTAssertFalse(run.isEmpty, name)
                for triangle in run {
                    taken.insert(triangle)
                    for corner in vertices[3 * triangle ..< 3 * triangle + 3] {
                        XCTAssertTrue(door.contains(Map3DPoint(corner.x, corner.y, corner.z)),
                                      "\(name): triangle \(triangle) is outside its door")
                    }
                }
            }
            XCTAssertEqual(taken.count, doors.map { $0.triangles(side: $0.side).count }.reduce(0, +), "\(name): no triangle in two doors")
            XCTAssertEqual(taken.max(), vertices.count / 3 - 1, "\(name): the doors are the last triangles")
            for triangle in 0 ..< vertices.count / 3 where !taken.contains(triangle) {
                let corners = vertices[3 * triangle ..< 3 * triangle + 3].map { Map3DPoint($0.x, $0.y, $0.z) }
                XCTAssertFalse(doors.contains { door in corners.allSatisfy { door.contains($0) } },
                               "\(name): wall triangle \(triangle) lies in a door")
            }
        }}
    }

    /// Six cars as the BM sets run: the first car, the pantograph car
    /// second, the middle cars (the back two turned round) and the last
    /// car with its pantograph turned round at the back; the white lamps
    /// lit at the front and the red ones at the back.
    func testTheSetIsTheBMSixCars() throws {
        for far in [false, true] {
            let set = Map3DTrainSet.kyushu787(far: far)
            XCTAssertEqual(set.key, far ? "kyushu787Far" : "kyushu787")
            XCTAssertEqual(set.pantographCars, [1])
            XCTAssertNil(set.fixedCars, "four cars north of Hakata, six on the Relay Kamome")
            XCTAssertEqual(set.far, far ? nil : "kyushu787Far")
            let cars = set.build()
            let head = cars.head, tail = try XCTUnwrap(cars.tail)
            XCTAssertEqual(head.length, 21.6, accuracy: 0.01)
            XCTAssertEqual(tail.length, 21.6, accuracy: 0.01)
            XCTAssertEqual(tail.maximum.z, 4.85, accuracy: 0.01, "the last car has a pantograph")
            XCTAssertEqual(head.maximum.z, 4.083, accuracy: 0.01, "the first car has none")
            XCTAssertEqual(try XCTUnwrap(cars.pantograph).maximum.z, 4.85, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(cars.middle).maximum.z, 4.083, accuracy: 0.01)
            XCTAssertNotNil(cars.middleBack)
            let headGlow = head.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertEqual(headGlow.count / 3, far ? 54 : 126, "far=\(far): the head's white lamps")
            XCTAssertTrue(headGlow.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 8.1 })
            let tailGlow = tail.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertEqual(tailGlow.count / 3, far ? 36 : 60, "far=\(far): the tail's red lamps")
            XCTAssertTrue(tailGlow.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -8.1 })
        }
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushu787.key, in: .english), "Series 787")
    }

    /// Decision 1323: the night of the studio's night view, face for face.
    /// Every saloon and door window lit (the first car 100 + 20 faces
    /// near, 20 + 4 far, every other car 280 + 20 near, 56 + 4 far: decision
    /// 2206's near windows have round corners); the cab cars' windscreen,
    /// driver's side windows and crew doors' glass (64 faces near, 24 far, all
    /// beyond 7.0 m of the middle) dark, wider than the 2.8 m reach every
    /// other train's cab has.
    func testTheCabGlassIsDarkAtNight() throws {
        XCTAssertEqual(Map3DKyushu787.cabReach, 3.8, accuracy: 0.0001)
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-kyushu787-head"), 3.8, accuracy: 0.0001)
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-kyushu787Far-tail"), 3.8, accuracy: 0.0001)
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-kyushu885-head"), Map3DKyushu885.cabReach)
        let cabGlass: [Bool: Int] = [false: 64, true: 24]
        for far in [false, true] {
            let models = Dictionary(uniqueKeysWithValues: Map3DTrainSet.kyushu787(far: far).models().map { ($0.name, $0) })
            let key = far ? "kyushu787Far" : "kyushu787"
            let units: [(name: String, way: Float?, lit: Int)] = [
                ("head", 1, far ? 24 : 120), ("panto", nil, far ? 60 : 300), ("car", nil, far ? 60 : 300),
                ("carBack", nil, far ? 60 : 300), ("tail", -1, far ? 60 : 300),
            ]
            for unit in units {
                let name = "set-\(key)-\(unit.name)"
                let m = try XCTUnwrap(models[name], name)
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: m), name).vertices
                XCTAssertEqual(panes.count / 3, unit.lit, "\(name): its lit windows")
                guard let way = unit.way else { continue }
                var cab = 0
                for start in stride(from: 0, to: m.vertices.count, by: 3) where m.vertices[start].layer == Map3DVertex.trainGlass {
                    let x = (m.vertices[start].x + m.vertices[start + 1].x + m.vertices[start + 2].x) / 3
                    if x * way > Map3DKyushu787.cabGlassFrom { cab += 1 }
                }
                XCTAssertEqual(cab, cabGlass[far]!, "\(name): the cab's glass")
                XCTAssertTrue(panes.allSatisfy { $0.x * way < Map3DKyushu787.cabGlassFrom }, "\(name): the cab's glass dark")
            }
        }
    }

    /// The Relay Kamome's odd-numbered trains are the 787 series' six
    /// cars, its even-numbered ones the 885's.
    func testTheRelayKamomesOddTrainsAreTheSeries787() throws {
        let line = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "jrkyushu", id: "RK", name: ""))
        XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "jrkyushu", number: 1), .init(key: Map3DKyushu787.key, cars: 6))
        XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "jrkyushu", number: 2), .init(key: Map3DKyushu885.key, cars: 6))
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyushu787.key, in: .english), "Series 787")
    }
}
