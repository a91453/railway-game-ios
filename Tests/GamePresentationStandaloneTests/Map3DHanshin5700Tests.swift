import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1457 (HANSHIN-5700-INTEGRATE): Hanshin's 5700 series
/// (``Map3DHanshin5700``), the Main Line's four fixed local cars.
/// `Map3DTrainRegistryTests`, `Map3DModelPackLockTests`,
/// `Map3DTrainSetTests` and `Map3DTrainOwnGlassTests` check it with the
/// rest; this file what is its own.
final class Map3DHanshin5700Tests: XCTestCase {
    /// Each unit's triangles near and far, as the studio's revision 1
    /// counted them, its length over the couplers and its height: the
    /// roof's air conditioners 4.04 m, the pantographs raised to 4.65 m.
    static let units: [(Map3DHanshin5700.Unit, near: Int, far: Int, length: Float, height: Float)] = [
        (.cab, 4_478, 1_914, 18.980, 4.040),
        (.middleTwoPantograph, 3_900, 1_592, 18.880, 4.650),
        (.middleOnePantograph, 3_724, 1_476, 18.880, 4.650),
    ]

    /// Every car decodes whole at the real car's size, 2.75 m wide, its
    /// couplers at ±half its length, its wheels' flanges 3 cm below the
    /// rail's top and their treads across the 1,435 mm gauge's rails; a
    /// far car has fewer than half its near car's triangles (decision
    /// 420); only the saloon's glass is marked, the cab's dark glass stays
    /// plain.
    func testEveryCarDecodesAtTheRealSize() throws {
        XCTAssertEqual(Map3DHanshin5700.Unit.allCases.count, Self.units.count)
        for (unit, nearCount, farCount, length, height) in Self.units {
            let near = try XCTUnwrap(Map3DHanshin5700.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DHanshin5700.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue): no face dropped")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue)-far: no face dropped")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DHanshin5700.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DHanshin5700.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, length, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -length / 2, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.750, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.z, -0.030, accuracy: 0.001, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
                XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(car), car.name)
                XCTAssertFalse(car.vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.color != Map3DTrainStyle.glass }, car.name)
                if unit.isCab {
                    XCTAssertTrue(car.vertices.contains { $0.color == Map3DPalette.dark && $0.layer == Map3DVertex.plain },
                                  "\(car.name): its dark windscreen and crew doors")
                }
            }
        }
    }

    /// The glass marked for the night is the GLB's `glass` material face
    /// for face (palette slot 6), never its `cab_glass` (slot 5), which
    /// only the cab car has.
    func testOnlyTheSaloonGlassMaterialIsLit() throws {
        for unit in Map3DHanshin5700.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DHanshin5700.model(unit, far: far))
                let slots = try Self.materialSlots(of: car.name)
                XCTAssertEqual(slots.count, car.triangleCount, car.name)
                XCTAssertEqual(slots.contains(5), unit.isCab, "\(car.name): cab glass only on the cab car")
                for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                    XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 6, "\(car.name) face \(face)")
                }
            }
        }
    }

    /// The cab's reach (``Map3DHanshin5700/cabReach``, 1.75 m): the
    /// single saloon window behind the crew door, 1.99 to 2.67 m from the
    /// coupler, lights at night with every other saloon pane, at the front
    /// of the head and at the back of the tail; at the 2.8 m every other
    /// train keeps dark it would not. The cab's own glass never lights.
    func testTheFirstSaloonWindowLightsAndTheCabStaysDark() throws {
        XCTAssertEqual(Map3DHanshin5700.cabReach, 1.75)
        for far in [false, true] {
            let set = Map3DTrainSet.hanshin5700(far: far)
            let models = set.models()
            XCTAssertEqual(models.map(\.name), ["head", "car", "tail", "panto"].map { "set-\(set.key)-\($0)" })
            XCTAssertEqual(Map3DTrainLights.cabReach(for: set.headName), 1.75, set.key)
            for car in models {
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                // Every saloon pane stands clear of the cab's reach.
                XCTAssertEqual(windows.vertexCount, marked, car.name)
            }
            for (name, sign) in [(set.headName, Float(1)), (set.tailName, -1)] {
                let car = try XCTUnwrap(models.first { $0.name == name })
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                let first = lit.vertices.filter { $0.x * sign > 6.8 && $0.x * sign < 7.6 }
                XCTAssertFalse(first.isEmpty, "\(name): the first saloon window lit")
                // The same car at the default reach loses exactly that window.
                let plain = Map3DModelPack.Model(name: "plain", vertices: car.vertices, minimum: car.minimum, maximum: car.maximum)
                XCTAssertEqual(Map3DTrainLights.cabReach(for: plain.name), 2.8)
                let dimmer = try XCTUnwrap(Map3DTrainLights.windowModel(of: plain))
                XCTAssertEqual(dimmer.vertexCount, lit.vertexCount - first.count, name)
            }
        }
    }

    /// The doors' triangles (the GLB's `-door-` nodes, kept together in
    /// the mesh, `glb_to_swift.py --door-ranges`): three a side at
    /// −6.43…−5.13, −0.65…0.65 and 5.13…6.43 m, numbered from +x, the
    /// left side's three first, then the right's. They stand evenly about
    /// the car's middle, so the cab car turned round at the back has its
    /// doors where car 1 has them, on both sides.
    func testTheDoorsAreEvenAboutTheMiddle() throws {
        let starts: [String: (left: Int, right: Int)] = [
            "hanshin-5700-cab": (0, 1_307), "hanshin-5700-cab-far": (456, 547),
            "hanshin-5700-mid-2panto": (0, 1_172), "hanshin-5700-mid-2panto-far": (404, 508),
            "hanshin-5700-mid-1panto": (0, 1_172), "hanshin-5700-mid-1panto-far": (404, 508),
        ]
        let spans: [ClosedRange<Float>] = [5.13...6.43, -0.65...0.65, -6.43 ... -5.13]
        var doors = 0
        for unit in Map3DHanshin5700.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DHanshin5700.model(unit, far: far))
                let first = try XCTUnwrap(starts[car.name], car.name)
                let each = far ? 26 : 138
                for (side, start) in [(Float(1), first.left), (-1, first.right)] {
                    for door in 0..<3 {
                        let faces = car.vertices[(start + door * each) * 3 ..< (start + (door + 1) * each) * 3]
                        let xs = faces.map(\.x), zs = faces.map(\.z)
                        XCTAssertEqual(try XCTUnwrap(xs.min()), spans[door].lowerBound, accuracy: 0.002, "\(car.name) door \(door)")
                        XCTAssertEqual(try XCTUnwrap(xs.max()), spans[door].upperBound, accuracy: 0.002, "\(car.name) door \(door)")
                        XCTAssertEqual(try XCTUnwrap(zs.min()), 1.10, accuracy: 0.002, "\(car.name) door \(door)")
                        XCTAssertEqual(try XCTUnwrap(zs.max()), 3.06, accuracy: 0.002, "\(car.name) door \(door)")
                        XCTAssertTrue(faces.allSatisfy { $0.y * side > 0 }, "\(car.name) door \(door): on its side")
                        doors += 1
                    }
                }
                // Turned round, each door lands on its mirror's span.
                for span in spans { XCTAssertTrue(spans.contains(-span.upperBound ... -span.lowerBound), car.name) }
            }
        }
        XCTAssertEqual(doors, 36)
        // The cab turned round keeps its outline mirrored about the middle.
        let built = Map3DTrainSet.hanshin5700().build()
        let tail = try XCTUnwrap(built.tail)
        XCTAssertEqual(tail.minimum.x, -built.head.maximum.x, accuracy: 0.001)
        XCTAssertEqual(tail.maximum.x, -built.head.minimum.x, accuracy: 0.001)
    }

    /// The showcase lays the four cars from the front: the cab car (5700
    /// Mc1), the two-pantograph M1, the one-pantograph M2 and the cab car
    /// turned round at the back (Mc2); 75.72 m long. Only cars 2 and 3
    /// reach above 4.6 m: car 2 at both ends, car 3 only at the end it
    /// faces car 2 with. White lamps only at the front of car 1, red only
    /// at the back of car 4.
    func testTheShowcaseLaysTheRealFormation() throws {
        let key = Map3DHanshin5700.key
        let roles = ["head", "panto", "car", "tail"]
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual(entry.defaultCars, 4)
        XCTAssertEqual(entry.fewestCars, 4)
        XCTAssertEqual(entry.mostCars, 4)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let pack = Map3DModelPack(models: train.sets.flatMap { $0.models() })
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertTrue(set.cycleFromFront, setKey)
            XCTAssertEqual(set.cycle, [.pantograph, .middle], setKey)
            XCTAssertTrue(set.ownLengths, setKey)
            XCTAssertEqual(set.fixedCars, 4, setKey)
            XCTAssertEqual(set.far, far ? nil : key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 75.72, accuracy: 0.01, setKey)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), roles.map { "set-\(setKey)-\($0)" })
            for (number, (car, role)) in zip(cars, roles).enumerated() {
                let lamps = car.vertices.filter { $0.layer == Map3DVertex.glowing }
                switch role {
                case "head":
                    XCTAssertFalse(lamps.isEmpty, car.name)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 8 && $0.color == Map3DTrainStyle.headlamp }, "\(car.name): white at the front")
                case "tail":
                    XCTAssertFalse(lamps.isEmpty, car.name)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -8 && $0.color == Map3DPalette.lantern }, "\(car.name): red at the back")
                default:
                    XCTAssertTrue(lamps.isEmpty, "car \(number + 1): \(car.name) lit")
                }
                let raised = car.vertices.filter { $0.z > 4.6 }
                XCTAssertEqual(!raised.isEmpty, [1, 2].contains(number), "car \(number + 1): \(car.name)'s pantographs")
                if number == 1 {
                    XCTAssertTrue(raised.contains { $0.x > 7 } && raised.contains { $0.x < -7 }, "car 2: a pantograph at each end")
                } else if number == 2 {
                    XCTAssertTrue(raised.allSatisfy { $0.x > 7 }, "car 3: one pantograph, at its end towards car 2")
                }
            }
        }
        // Whatever the train's count, its four cars.
        XCTAssertEqual(Map3DTrainSet.set(forKey: key, count: 6)?.fixedCars, 4)
    }

    /// The Main Line (HS) keeps the 1000 series' six cars, its
    /// odd-numbered trains the 5700's four; the Namba Line (HSN) keeps
    /// the 1000 series as primary with through-running Kintetsu 5820 as
    /// its alternate (Decision 1755).
    func testTheMainLineRunsItBesideThe1000() throws {
        let main = Map3DRealTrains.formation(system: "hanshin", id: "HS", name: "")
        XCTAssertEqual(main.key, Map3DHanshin1000.key)
        XCTAssertEqual(main.cars, 6)
        XCTAssertEqual(main.alternate, Map3DHanshin5700.key)
        for number in 1...6 {
            let train = Map3DRealTrains.formation(of: main, system: "hanshin", number: number)
            let expectedKey = number % 2 != 0 ? Map3DHanshin5700.key
                : (number % 4 == 2 ? Map3DHanshin8000.key : Map3DHanshin1000.key)
            XCTAssertEqual(train.key, expectedKey, "train \(number)")
            XCTAssertEqual(train.cars, number % 2 != 0 ? 4 : 6, "train \(number)")
            XCTAssertEqual(RealLineStock.setKey(ofRealLine: "hanshin:HS", number: number), train.key, "train \(number)")
        }
        let namba = Map3DRealTrains.formation(system: "hanshin", id: "HSN", name: "")
        XCTAssertEqual(namba.key, Map3DHanshin1000.key)
        XCTAssertEqual(namba.alternate, Map3DKintetsu5820.key)
        XCTAssertEqual(RealLineStock.formation(ofRealLine: "hanshin:HS")?.key, "hanshin1000")
        XCTAssertEqual(RealLineStock.formation(ofRealLine: "hanshin:HS")?.cars, 6)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DHanshin5700.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DHanshin5700.key + "Far"), .slim)
    }

    /// Its names in all three languages, on the showcase and for a bought
    /// line's trains; one registration of its own.
    func testItsNames() throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DHanshin5700.key))
        XCTAssertEqual(entry.name(in: .english), "Hanshin 5700 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "阪神 5700 系")
        XCTAssertEqual(entry.name(in: .japanese), "阪神 5700系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHanshin5700.key, in: .english), "Hanshin Series 5700")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHanshin5700.key, in: .traditionalChinese), "阪神 5700 系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHanshin5700.key, in: .japanese), "阪神5700系")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == Map3DHanshin5700.key }.count, 1)
        XCTAssertNotEqual(Map3DHanshin5700.key, Map3DHanshin1000.key)
    }

    /// The palette slot of each of `name`'s triangles: the byte after its
    /// three UInt16 indices in the encoded mesh (as
    /// `Map3DTrainOwnGlassTests` reads it).
    static func materialSlots(of name: String) throws -> [UInt8] {
        let text = try XCTUnwrap(Map3DHanshin5700.encoded[name], name)
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] }
    }
}
