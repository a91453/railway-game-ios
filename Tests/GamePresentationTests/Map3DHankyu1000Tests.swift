import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1450 (HANKYU-1000-INTEGRATE): Hankyu's 1000 series
/// (``Map3DHankyu1000``), the Kobe and Takarazuka Lines' eight fixed
/// cars. `Map3DTrainRegistryTests`, `Map3DModelPackLockTests`,
/// `Map3DTrainSetTests` and `Map3DTrainOwnGlassTests` check it with the
/// rest; this file what is its own.
final class Map3DHankyu1000Tests: XCTestCase {
    /// Each unit's triangles near and far, as the studio's revision 1
    /// counted them, and its height: the roof's air conditioners 3.97 m,
    /// the pantographs raised to 4.77 m.
    static let units: [(Map3DHankyu1000.Unit, near: Int, far: Int, height: Float)] = [
        (.cab, 4_597, 1_925, 3.970),
        (.middle, 3_588, 1_244, 3.970),
        (.middlePantograph, 4_020, 1_436, 4.770),
    ]

    /// Every car decodes whole at the real car's size, 19.00 m by 2.77 m,
    /// on the rail, its wheels' treads across the 1,435 mm gauge's rails;
    /// a far car has fewer than half its near car's triangles (decision
    /// 420); only the saloon's glass is lit, the cab's of the same colour
    /// stays plain.
    func testEveryCarDecodesAtTheRealSize() throws {
        XCTAssertEqual(Map3DHankyu1000.Unit.allCases.count, Self.units.count)
        for (unit, nearCount, farCount, height) in Self.units {
            let near = try XCTUnwrap(Map3DHankyu1000.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DHankyu1000.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue): no face dropped")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue)-far: no face dropped")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DHankyu1000.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DHankyu1000.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, 19.000, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -9.5, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.770, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.z, 0, accuracy: 0.001, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
                XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(car), car.name)
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                if unit.isCab {
                    // The saloon panes within the cab's reach of the nose
                    // stay dark, as on every cab car (`cabReach`).
                    XCTAssertLessThan(windows.vertexCount, marked, car.name)
                    XCTAssertGreaterThan(windows.vertexCount, marked * 9 / 10, car.name)
                } else {
                    XCTAssertEqual(windows.vertexCount, marked, car.name)
                }
                if unit.isCab {
                    XCTAssertTrue(car.vertices.contains { $0.color == Map3DTrainStyle.glass && $0.layer == Map3DVertex.plain },
                                  "\(car.name): its dark windscreen and crew doors")
                }
            }
        }
    }

    /// The glass marked for the night is the GLB's `glass` material face
    /// for face (palette slot 8), never its `cab_glass` (slot 7).
    func testOnlyTheSaloonGlassMaterialIsLit() throws {
        for unit in Map3DHankyu1000.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DHankyu1000.model(unit, far: far))
                let slots = try Self.materialSlots(of: car.name)
                XCTAssertEqual(slots.count, car.triangleCount, car.name)
                XCTAssertEqual(slots.contains(7), unit.isCab, "\(car.name): cab glass only on the cab car")
                for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                    XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 8, "\(car.name) face \(face)")
                }
            }
        }
    }

    /// The doors' triangles (the GLB's `-door-` nodes, kept together in
    /// the mesh, `glb_to_swift.py --door-ranges`): three a side at
    /// −6.55…−5.25, −0.65…0.65 and 5.25…6.55 m, the right side's three
    /// first, then the left's. They stand evenly about the car's middle,
    /// so the cab car turned round at the back has its doors where car 1
    /// has them, on both sides.
    func testTheDoorsAreEvenAboutTheMiddle() throws {
        let starts: [String: Int] = [
            "hankyu-1000-cab": 2_073, "hankyu-1000-cab-far": 1_129,
            "hankyu-1000-mid": 1_148, "hankyu-1000-mid-far": 508,
            "hankyu-1000-mid-panto": 1_148, "hankyu-1000-mid-panto-far": 508,
        ]
        let spans: [ClosedRange<Float>] = [-6.55 ... -5.25, -0.65...0.65, 5.25...6.55]
        for unit in Map3DHankyu1000.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DHankyu1000.model(unit, far: far))
                let first = try XCTUnwrap(starts[car.name], car.name)
                let each = far ? 38 : 118
                var sides: [Float] = []
                for door in 0..<6 {
                    let faces = car.vertices[(first + door * each) * 3 ..< (first + (door + 1) * each) * 3]
                    let xs = faces.map(\.x), ys = faces.map(\.y)
                    let span = spans[door % 3]
                    XCTAssertEqual(try XCTUnwrap(xs.min()), span.lowerBound, accuracy: 0.002, "\(car.name) door \(door)")
                    XCTAssertEqual(try XCTUnwrap(xs.max()), span.upperBound, accuracy: 0.002, "\(car.name) door \(door)")
                    XCTAssertTrue(ys.allSatisfy { ($0 > 0) == (ys[ys.startIndex] > 0) }, "\(car.name) door \(door): one side")
                    sides.append(ys[ys.startIndex])
                }
                XCTAssertTrue(sides[0..<3].allSatisfy { $0 * sides[0] > 0 } && sides[3..<6].allSatisfy { $0 * sides[0] < 0 },
                              "\(car.name): three doors each side")
                // Turned round, each door lands on its mirror's span.
                for span in spans { XCTAssertTrue(spans.contains(-span.upperBound ... -span.lowerBound), car.name) }
            }
        }
        // The cab turned round keeps its outline mirrored about the middle.
        let built = Map3DTrainSet.hankyu1000().build()
        let tail = try XCTUnwrap(built.tail)
        XCTAssertEqual(tail.minimum.x, -built.head.maximum.x, accuracy: 0.001)
        XCTAssertEqual(tail.maximum.x, -built.head.minimum.x, accuracy: 0.001)
    }

    /// The showcase lays the eight cars from the front: the cab car, the
    /// pantograph cars 2 and 6 (two pantographs each, the only cars above
    /// 4.6 m), the middle cars 3, 4, 5 and 7, the cab car turned round at
    /// the back; 152 m long. White lamps only at the front of car 1, red
    /// only at the back of car 8.
    func testTheShowcaseLaysTheRealFormation() throws {
        let key = Map3DHankyu1000.key
        let roles = ["head", "panto", "car", "car", "car", "panto", "car", "tail"]
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual(entry.defaultCars, 8)
        XCTAssertEqual(entry.fewestCars, 8)
        XCTAssertEqual(entry.mostCars, 8)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let pack = Map3DModelPack(models: train.sets.flatMap { $0.models() })
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertTrue(set.cycleFromFront, setKey)
            XCTAssertTrue(set.ownLengths, setKey)
            XCTAssertEqual(set.fixedCars, 8, setKey)
            XCTAssertEqual(set.far, far ? nil : key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 152.0, accuracy: 0.01, setKey)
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
                let raised = car.vertices.contains { $0.z > 4.6 }
                XCTAssertEqual(raised, [1, 5].contains(number), "car \(number + 1): \(car.name)'s pantographs")
            }
        }
    }

    /// The Kobe (HKKB) and Takarazuka (HKTB) Main Lines run the 1000
    /// series (with Kobe's odd-numbered trains the 8000 series and
    /// Takarazuka's the 9000), eight cars; the Kyoto Main Line (HK)
    /// keeps the 2300.
    func testTheKobeAndTakarazukaLinesRunIt() {
        for id in ["HKKB", "HKTB"] {
            let formation = Map3DRealTrains.formation(system: "hankyu", id: id, name: "")
            XCTAssertEqual(formation.key, Map3DHankyu1000.key, id)
            XCTAssertEqual(formation.cars, 8, id)
            XCTAssertEqual(formation.alternate, id == "HKKB" ? Map3DHankyu8000.key : Map3DHankyu9000.key, id)
        }
        XCTAssertEqual(Map3DRealTrains.formation(system: "hankyu", id: "HK", name: "").key, Map3DHankyu2300.key)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DHankyu1000.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DHankyu1000.key + "Far"), .slim)
    }

    /// Its names in all three languages, on the showcase and for a bought
    /// line's trains.
    func testItsNames() throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DHankyu1000.key))
        XCTAssertEqual(entry.name(in: .english), "Hankyu 1000 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "阪急 1000 系")
        XCTAssertEqual(entry.name(in: .japanese), "阪急 1000系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHankyu1000.key, in: .english), "Hankyu Series 1000")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHankyu1000.key, in: .traditionalChinese), "阪急 1000 系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHankyu1000.key, in: .japanese), "阪急1000系")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == Map3DHankyu1000.key }.count, 1)
    }

    /// The palette slot of each of `name`'s triangles: the byte after its
    /// three UInt16 indices in the encoded mesh (as
    /// `Map3DTrainOwnGlassTests` reads it).
    static func materialSlots(of name: String) throws -> [UInt8] {
        let text = try XCTUnwrap(Map3DHankyu1000.encoded[name], name)
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] }
    }
}
