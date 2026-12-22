import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1461 (NANKAI-8300-INTEGRATE): Nankai's 8300 series
/// (``Map3DNankai8300``), the Main Line's four fixed commuter cars.
/// `Map3DTrainRegistryTests`, `Map3DModelPackLockTests`,
/// `Map3DTrainSetTests`, `Map3DTrainOwnGlassTests` and
/// `Map3DTrainDoorsTests` check it with the rest; this file what is its
/// own.
final class Map3DNankai8300Tests: XCTestCase {
    /// Each unit's triangles near and far, as the studio's revision 2
    /// counted them, its length over the couplers and its height: the cab
    /// car's pantograph raised to 4.65 m, the middle car's air
    /// conditioners 4.05 m.
    static let units: [(Map3DNankai8300.Unit, near: Int, far: Int, length: Float, height: Float)] = [
        (.cab, 4_668, 1_944, 20.765, 4.650),
        (.middle, 3_432, 1_316, 20.665, 4.050),
    ]

    /// Every car decodes whole at the real car's size, 2.83 m wide, its
    /// couplers at ±half its length, its wheels' flanges 3 cm below the
    /// rail's top and their treads across the 1,067 mm gauge's rails; a
    /// far car has fewer than half its near car's triangles (decision
    /// 420); only the saloon's glass is marked, the cab's dark glass stays
    /// plain.
    func testEveryCarDecodesAtTheRealSize() throws {
        XCTAssertEqual(Map3DNankai8300.Unit.allCases.count, Self.units.count)
        for (unit, nearCount, farCount, length, height) in Self.units {
            let near = try XCTUnwrap(Map3DNankai8300.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DNankai8300.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue): no face dropped")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue)-far: no face dropped")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DNankai8300.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DNankai8300.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, length, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -length / 2, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.830, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.z, -0.030, accuracy: 0.001, car.name)
                for rail in [Float(-0.5335), 0.5335] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
                XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(car), car.name)
                XCTAssertFalse(car.vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.color != Map3DTrainStyle.glass }, car.name)
                // The orange bands are not a lamp's colour, so they never light.
                XCTAssertTrue(car.vertices.contains { $0.color == Map3DPalette.temu1000Orange }, car.name)
                XCTAssertFalse(Map3DTrainLights.lensColours.contains(Map3DPalette.temu1000Orange))
                if unit.isCab {
                    XCTAssertTrue(car.vertices.contains { $0.color == Map3DPalette.dark && $0.layer == Map3DVertex.plain },
                                  "\(car.name): its dark windscreen and crew doors")
                }
            }
        }
    }

    /// The glass marked for the night is the GLB's `glass` material face
    /// for face (palette slot 7), never its `cab_glass` (slot 6), which
    /// only the cab car has.
    func testOnlyTheSaloonGlassMaterialIsLit() throws {
        for unit in Map3DNankai8300.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DNankai8300.model(unit, far: far))
                let slots = try Self.materialSlots(of: car.name)
                XCTAssertEqual(slots.count, car.triangleCount, car.name)
                XCTAssertEqual(slots.contains(6), unit.isCab, "\(car.name): cab glass only on the cab car")
                for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                    XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 7, "\(car.name) face \(face)")
                }
            }
        }
    }

    /// The cab's reach (``Map3DNankai8300/cabReach``, 2.3 m): the first
    /// passenger door's glass, which ends 2.66 m from the coupler, lights
    /// at night with every other saloon pane, at the front of the head and
    /// at the back of the tail; at the 2.8 m every other train keeps dark
    /// part of it would not. The cab's own glass never lights.
    func testTheFirstDoorLightsAndTheCabStaysDark() throws {
        XCTAssertEqual(Map3DNankai8300.cabReach, 2.3)
        for far in [false, true] {
            let set = Map3DTrainSet.nankai8300(far: far)
            let models = set.models()
            XCTAssertEqual(models.map(\.name), ["head", "car", "tail"].map { "set-\(set.key)-\($0)" })
            XCTAssertEqual(Map3DTrainLights.cabReach(for: set.headName), 2.3, set.key)
            XCTAssertEqual(Map3DTrainLights.cabReach(for: set.tailName), 2.3, set.key)
            for car in models {
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                // Every saloon pane stands clear of the cab's reach.
                XCTAssertEqual(windows.vertexCount, marked, car.name)
            }
            for (name, sign) in [(set.headName, Float(1)), (set.tailName, -1)] {
                let car = try XCTUnwrap(models.first { $0.name == name })
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car))
                // No lit pane within the cab's 2.3 m.
                XCTAssertTrue(lit.vertices.allSatisfy { $0.x * sign < car.length / 2 - 2.3 }, name)
                // The same car at the default reach loses the first door's
                // panes past 2.8 m from the coupler, and nothing else.
                let edge = car.length / 2 - 2.8
                var dropped = 0
                for start in stride(from: 0, to: lit.vertices.count, by: 3) {
                    let xs = lit.vertices[start ..< start + 3].map { $0.x * sign }
                    guard try XCTUnwrap(xs.max()) > edge else { continue }
                    dropped += 1
                    XCTAssertTrue(xs.allSatisfy { (6.55...7.85).contains($0) }, "\(name): only the first door's glass")
                }
                XCTAssertGreaterThan(dropped, 0, "\(name): the first door's glass lit")
                let plain = Map3DModelPack.Model(name: "plain", vertices: car.vertices, minimum: car.minimum, maximum: car.maximum)
                XCTAssertEqual(Map3DTrainLights.cabReach(for: plain.name), 2.8)
                let dimmer = try XCTUnwrap(Map3DTrainLights.windowModel(of: plain))
                XCTAssertEqual(dimmer.triangleCount, lit.triangleCount - dropped, name)
            }
        }
    }

    /// The doors' triangles (the GLB's `-door-` nodes, kept together in
    /// the mesh, `glb_to_swift.py --door-ranges`): four a side at
    /// 6.55…7.85, 1.75…3.05, −3.05…−1.75 and −7.85…−6.55 m, numbered from
    /// +x, the left side's four first, then the right's. They stand evenly
    /// about the car's middle, so the cab car turned round at the back has
    /// its doors where car 1 has them, on both sides.
    func testTheDoorsAreEvenAboutTheMiddle() throws {
        let starts: [String: (left: Int, right: Int)] = [
            "nankai-8300-cab": (0, 1_325), "nankai-8300-cab-far": (540, 733),
            "nankai-8300-mid": (0, 1_158), "nankai-8300-mid-far": (428, 646),
        ]
        let spans: [ClosedRange<Float>] = [6.55...7.85, 1.75...3.05, -3.05 ... -1.75, -7.85 ... -6.55]
        var doors = 0
        for unit in Map3DNankai8300.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DNankai8300.model(unit, far: far))
                let first = try XCTUnwrap(starts[car.name], car.name)
                let each = far ? 42 : 110
                for (side, start) in [(Float(1), first.left), (-1, first.right)] {
                    for door in 0..<4 {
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
        XCTAssertEqual(doors, 32)
        // The near meshes' doors are the door table's (decision 1461).
        for unit in Map3DNankai8300.Unit.allCases {
            let table = try XCTUnwrap(Map3DTrainDoorTable.doors[unit.rawValue], unit.rawValue)
            XCTAssertEqual(table.count, 8, unit.rawValue)
            XCTAssertEqual(table.map(\.x), spans + spans, unit.rawValue)
            let first = try XCTUnwrap(starts[unit.rawValue])
            XCTAssertEqual(table.prefix(4).map(\.left.lowerBound), [0, 110, 220, 330].map { $0 + first.left }, unit.rawValue)
            XCTAssertEqual(table.suffix(4).map(\.right.lowerBound), [0, 110, 220, 330].map { $0 + first.right }, unit.rawValue)
        }
        // The cab turned round keeps its outline mirrored about the middle.
        let built = Map3DTrainSet.nankai8300().build()
        let tail = try XCTUnwrap(built.tail)
        XCTAssertEqual(tail.minimum.x, -built.head.maximum.x, accuracy: 0.001)
        XCTAssertEqual(tail.maximum.x, -built.head.minimum.x, accuracy: 0.001)
    }

    /// The showcase lays the four cars from the front: the cab car (8300
    /// Mc1), the two middle cars (8600 T1, 8650 T2) and the cab car turned
    /// round at the back (8400 Mc2); 82.86 m long. Only the cab cars reach
    /// above 4.6 m, each with its pantograph at the end next to the
    /// middle cars. White lamps only at the front of car 1, red only at
    /// the back of car 4.
    func testTheShowcaseLaysTheRealFormation() throws {
        let key = Map3DNankai8300.key
        let roles = ["head", "car", "car", "tail"]
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.067, accuracy: 0.0001)
        XCTAssertEqual(entry.defaultCars, 4)
        XCTAssertEqual(entry.fewestCars, 4)
        XCTAssertEqual(entry.mostCars, 4)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let pack = Map3DModelPack(models: train.sets.flatMap { $0.models() })
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertTrue(set.ownLengths, setKey)
            XCTAssertEqual(set.fixedCars, 4, setKey)
            XCTAssertEqual(set.far, far ? nil : key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 82.86, accuracy: 0.01, setKey)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), roles.map { "set-\(setKey)-\($0)" })
            for (number, (car, role)) in zip(cars, roles).enumerated() {
                let lamps = car.vertices.filter { $0.layer == Map3DVertex.glowing }
                switch role {
                case "head":
                    XCTAssertFalse(lamps.isEmpty, car.name)
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 9 && $0.color == Map3DTrainStyle.headlamp }, "\(car.name): white at the front")
                case "tail":
                    XCTAssertFalse(lamps.isEmpty, car.name)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -9 && $0.color == Map3DPalette.lantern }, "\(car.name): red at the back")
                default:
                    XCTAssertTrue(lamps.isEmpty, "car \(number + 1): \(car.name) lit")
                }
                let raised = car.vertices.filter { $0.z > 4.6 }
                XCTAssertEqual(!raised.isEmpty, [0, 3].contains(number), "car \(number + 1): \(car.name)'s pantograph")
                if number == 0 {
                    XCTAssertTrue(raised.allSatisfy { $0.x < -6 }, "car 1: its pantograph at its end towards car 2")
                } else if number == 3 {
                    XCTAssertTrue(raised.allSatisfy { $0.x > 6 }, "car 4: its pantograph at its end towards car 3")
                }
            }
        }
        // Whatever the train's count, its four cars.
        XCTAssertEqual(Map3DTrainSet.set(forKey: key, count: 6)?.fixedCars, 4)
    }

    /// The Main Line (NK) runs it (even-numbered trains) alongside the
    /// 12000 series express (odd-numbered trains, decision 1817), both four
    /// cars; the Airport Line (NKA) keeps the rapi:t's six.
    func testTheMainLineRunsIt() throws {
        let main = Map3DRealTrains.formation(system: "nankai", id: "NK", name: "")
        XCTAssertEqual(main.key, Map3DNankai8300.key)
        XCTAssertEqual(main.cars, 4)
        XCTAssertEqual(main.alternate, Map3DNankai12000.key)
        for number in 1...6 {
            let expected = number % 2 == 0 ? Map3DNankai8300.key : Map3DNankai12000.key
            let train = Map3DRealTrains.formation(of: main, system: "nankai", number: number)
            XCTAssertEqual(train.key, expected, "train \(number)")
            XCTAssertEqual(train.cars, 4, "train \(number)")
            XCTAssertEqual(RealLineStock.setKey(ofRealLine: "nankai:NK", number: number), expected, "train \(number)")
        }
        let airport = Map3DRealTrains.formation(system: "nankai", id: "NKA", name: "")
        XCTAssertEqual(airport.key, Map3DNankai50000.key)
        XCTAssertEqual(airport.cars, Map3DNankai50000.cars)
        XCTAssertNil(airport.alternate)
        XCTAssertEqual(RealLineStock.formation(ofRealLine: "nankai:NK")?.key, Map3DNankai8300.key)
        XCTAssertEqual(RealLineStock.formation(ofRealLine: "nankai:NKA")?.key, Map3DNankai50000.key)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DNankai8300.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DNankai8300.key + "Far"), .slim)
    }

    /// Its names in all three languages, on the showcase and for a bought
    /// line's trains; one registration of its own.
    func testItsNames() throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DNankai8300.key))
        XCTAssertEqual(entry.name(in: .english), "Nankai 8300 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "南海 8300 系")
        XCTAssertEqual(entry.name(in: .japanese), "南海 8300系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DNankai8300.key, in: .english), "Nankai Series 8300")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DNankai8300.key, in: .traditionalChinese), "南海 8300 系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DNankai8300.key, in: .japanese), "南海8300系")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == Map3DNankai8300.key }.count, 1)
        XCTAssertNotEqual(Map3DNankai8300.key, Map3DNankai50000.key)
    }

    /// The palette slot of each of `name`'s triangles: the byte after its
    /// three UInt16 indices in the encoded mesh (as
    /// `Map3DTrainOwnGlassTests` reads it).
    static func materialSlots(of name: String) throws -> [UInt8] {
        let text = try XCTUnwrap(Map3DNankai8300.encoded[name], name)
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] }
    }
}
