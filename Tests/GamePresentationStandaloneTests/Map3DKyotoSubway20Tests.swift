import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1453 (KYOTO-SUBWAY-20-INTEGRATE): the Kyoto Municipal
/// Subway's 20 series (``Map3DKyotoSubway20``), the Karasuma Line's six
/// fixed cars. `Map3DTrainRegistryTests`, `Map3DModelPackLockTests`,
/// `Map3DTrainSetTests` and `Map3DTrainOwnGlassTests` check it with the
/// rest; this file what is its own.
final class Map3DKyotoSubway20Tests: XCTestCase {
    /// Each unit's triangles near and far, as the studio's revision 2
    /// counted them, and its height: the roof's air conditioners 4.04 m,
    /// the pantographs raised to 4.65 m.
    static let units: [(Map3DKyotoSubway20.Unit, near: Int, far: Int, height: Float)] = [
        (.cab, 4_214, 1_918, 4.040),
        (.middle, 3_696, 1_488, 4.040),
        (.middlePantograph, 4_048, 1_720, 4.650),
    ]

    /// Every car decodes whole at the real car's size, 20.50 m by 2.78 m,
    /// its wheels' flanges 3 cm below the rail's top and their treads
    /// across the 1,435 mm gauge's rails; a far car has fewer than half its
    /// near car's triangles (decision 420); only the saloon's glass is
    /// marked, the cab's dark glass stays plain.
    func testEveryCarDecodesAtTheRealSize() throws {
        XCTAssertEqual(Map3DKyotoSubway20.Unit.allCases.count, Self.units.count)
        for (unit, nearCount, farCount, height) in Self.units {
            let near = try XCTUnwrap(Map3DKyotoSubway20.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DKyotoSubway20.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue): no face dropped")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue)-far: no face dropped")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DKyotoSubway20.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DKyotoSubway20.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, 20.500, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -10.25, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.780, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.z, -0.030, accuracy: 0.001, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
                XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(car), car.name)
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                // Every saloon pane stands clear of the cab's reach.
                XCTAssertEqual(windows.vertexCount, marked, car.name)
                XCTAssertFalse(car.vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.color != Map3DTrainStyle.glass }, car.name)
                if unit.isCab {
                    XCTAssertTrue(car.vertices.contains { $0.color == Map3DPalette.dark && $0.layer == Map3DVertex.plain },
                                  "\(car.name): its dark windscreen and crew doors")
                }
            }
        }
    }

    /// The glass marked for the night is the GLB's `glass` material face
    /// for face (palette slot 6), never its `cab_glass` (slot 5).
    func testOnlyTheSaloonGlassMaterialIsLit() throws {
        for unit in Map3DKyotoSubway20.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DKyotoSubway20.model(unit, far: far))
                let slots = try Self.materialSlots(of: car.name)
                XCTAssertEqual(slots.count, car.triangleCount, car.name)
                XCTAssertEqual(slots.contains(5), unit.isCab, "\(car.name): cab glass only on the cab car")
                for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                    XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 6, "\(car.name) face \(face)")
                }
            }
        }
    }

    /// The doors' triangles (the GLB's `-door-` nodes, kept together in
    /// the mesh, `glb_to_swift.py --door-ranges`): four a side at
    /// −7.55…−6.25, −2.95…−1.65, 1.65…2.95 and 6.25…7.55 m, the left
    /// side's four first, then the right's. They stand evenly about the
    /// car's middle, so the cab car turned round at the back has its doors
    /// where car 1 has them, on both sides.
    func testTheDoorsAreEvenAboutTheMiddle() throws {
        let starts: [String: (left: Int, right: Int)] = [
            "kyoto-subway-20-cab": (0, 1_225), "kyoto-subway-20-cab-far": (402, 505),
            "kyoto-subway-20-mid": (0, 1_198), "kyoto-subway-20-mid-far": (376, 494),
            "kyoto-subway-20-mid-panto": (0, 1_198), "kyoto-subway-20-mid-panto-far": (376, 494),
        ]
        let spans: [ClosedRange<Float>] = [-7.55 ... -6.25, -2.95 ... -1.65, 1.65...2.95, 6.25...7.55]
        for unit in Map3DKyotoSubway20.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DKyotoSubway20.model(unit, far: far))
                let first = try XCTUnwrap(starts[car.name], car.name)
                let each = far ? 22 : 134
                for (side, start) in [(Float(1), first.left), (-1, first.right)] {
                    for door in 0..<4 {
                        let faces = car.vertices[(start + door * each) * 3 ..< (start + (door + 1) * each) * 3]
                        let xs = faces.map(\.x)
                        XCTAssertEqual(try XCTUnwrap(xs.min()), spans[door].lowerBound, accuracy: 0.002, "\(car.name) door \(door)")
                        XCTAssertEqual(try XCTUnwrap(xs.max()), spans[door].upperBound, accuracy: 0.002, "\(car.name) door \(door)")
                        XCTAssertTrue(faces.allSatisfy { $0.y * side > 0 }, "\(car.name) door \(door): on its side")
                    }
                }
                // Turned round, each door lands on its mirror's span.
                for span in spans { XCTAssertTrue(spans.contains(-span.upperBound ... -span.lowerBound), car.name) }
            }
        }
        // The cab turned round keeps its outline mirrored about the middle.
        let built = Map3DTrainSet.kyotoSubway20().build()
        let tail = try XCTUnwrap(built.tail)
        XCTAssertEqual(tail.minimum.x, -built.head.maximum.x, accuracy: 0.001)
        XCTAssertEqual(tail.maximum.x, -built.head.minimum.x, accuracy: 0.001)
    }

    /// The showcase lays the six cars from the front: the cab car, the
    /// pantograph cars 2 and 5 (two pantographs each, the only cars above
    /// 4.6 m), the middle cars 3 and 4, the cab car turned round at the
    /// back; 123 m long. White lamps only at the front of car 1, red only
    /// at the back of car 6.
    func testTheShowcaseLaysTheRealFormation() throws {
        let key = Map3DKyotoSubway20.key
        let roles = ["head", "panto", "car", "car", "panto", "tail"]
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual(entry.defaultCars, 6)
        XCTAssertEqual(entry.fewestCars, 6)
        XCTAssertEqual(entry.mostCars, 6)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let pack = Map3DModelPack(models: train.sets.flatMap { $0.models() })
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertEqual(set.pantographCars, [1, 4], setKey)
            XCTAssertTrue(set.ownLengths, setKey)
            XCTAssertEqual(set.fixedCars, 6, setKey)
            XCTAssertEqual(set.far, far ? nil : key + "Far")
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 123.0, accuracy: 0.01, setKey)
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
                XCTAssertEqual(raised, [1, 4].contains(number), "car \(number + 1): \(car.name)'s pantographs")
            }
        }
    }

    /// The Karasuma Line (K) runs the 20 series, six cars; the Tozai Line
    /// (T) has no model of its own yet.
    func testTheKarasumaLineRunsIt() {
        let formation = Map3DRealTrains.formation(system: "kyotosubway", id: "K", name: "烏丸線")
        XCTAssertEqual(formation.key, Map3DKyotoSubway20.key)
        XCTAssertEqual(formation.cars, 6)
        XCTAssertNil(formation.alternate)
        XCTAssertNotEqual(Map3DRealTrains.formation(system: "kyotosubway", id: "T", name: "東西線").key, Map3DKyotoSubway20.key)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKyotoSubway20.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKyotoSubway20.key + "Far"), .slim)
    }

    /// Its names in all three languages, on the showcase and for a bought
    /// line's trains.
    func testItsNames() throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DKyotoSubway20.key))
        XCTAssertEqual(entry.name(in: .english), "Kyoto Municipal Subway 20 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "京都市營地下鐵 20 系")
        XCTAssertEqual(entry.name(in: .japanese), "京都市営地下鉄 20系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyotoSubway20.key, in: .english), "Kyoto Subway Series 20")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyotoSubway20.key, in: .traditionalChinese), "京都市營地下鐵 20 系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKyotoSubway20.key, in: .japanese), "京都市営地下鉄20系")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == Map3DKyotoSubway20.key }.count, 1)
    }

    /// The palette slot of each of `name`'s triangles: the byte after its
    /// three UInt16 indices in the encoded mesh (as
    /// `Map3DTrainOwnGlassTests` reads it).
    static func materialSlots(of name: String) throws -> [UInt8] {
        let text = try XCTUnwrap(Map3DKyotoSubway20.encoded[name], name)
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] }
    }
}
