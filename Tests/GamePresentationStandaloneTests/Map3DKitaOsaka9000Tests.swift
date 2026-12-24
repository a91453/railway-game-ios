import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1455 (KITA-OSAKA-9000-INTEGRATE): the Kita-Osaka Kyuko's 9000
/// series "POLESTAR II" (``Map3DKitaOsaka9000``), ten fixed cars through
/// onto the Midosuji Line. `Map3DTrainRegistryTests`,
/// `Map3DModelPackLockTests`, `Map3DTrainSetTests` and
/// `Map3DTrainOwnGlassTests` check it with the rest; this file what is its
/// own.
final class Map3DKitaOsaka9000Tests: XCTestCase {
    /// Each unit's triangles near and far, as the studio's revision 2
    /// counted them, and its length over the couplers.
    static let units: [(Map3DKitaOsaka9000.Unit, near: Int, far: Int, length: Float)] = [
        (.cab, 3_960, 1_840, 18.900),
        (.middle, 3_444, 1_436, 18.700),
    ]

    /// Every car decodes whole at the real car's size: 18.90 m (cab) or
    /// 18.70 m (middle) long, 2.80 m wide at the body and 2.88 m over the
    /// collector shoes, 3.88 m to the air conditioners' tops, its wheels'
    /// flanges 3 cm below the rail's top and their treads across the
    /// 1,435 mm gauge's rails; a far car has fewer than half its near
    /// car's triangles (decision 420); only the saloon's glass is marked,
    /// the cab's dark glass stays plain.
    func testEveryCarDecodesAtTheRealSize() throws {
        XCTAssertEqual(Map3DKitaOsaka9000.Unit.allCases.count, Self.units.count)
        for (unit, nearCount, farCount, length) in Self.units {
            let near = try XCTUnwrap(Map3DKitaOsaka9000.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DKitaOsaka9000.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue): no face dropped")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue)-far: no face dropped")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DKitaOsaka9000.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DKitaOsaka9000.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, length, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -length / 2, accuracy: 0.002, car.name)
                // Over the collector shoes; the body itself 2.80 m.
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.880, accuracy: 0.002, car.name)
                let body = car.vertices.filter { $0.z > 1.3 && $0.z < 3.5 }.map { abs($0.y) }
                XCTAssertEqual(try XCTUnwrap(body.max()) * 2, 2.800, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, 3.880, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.z, -0.030, accuracy: 0.001, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
                XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(car), car.name)
                XCTAssertNotNil(Map3DTrainLights.windowModel(of: car), car.name)
                XCTAssertFalse(car.vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.color != Map3DTrainStyle.glass }, car.name)
                if unit.isCab {
                    XCTAssertTrue(car.vertices.contains { $0.color == Map3DPalette.dark && $0.layer == Map3DVertex.plain },
                                  "\(car.name): its dark windscreen and crew doors")
                }
            }
        }
    }

    /// The glass marked for the night is the GLB's `glass` material face
    /// for face (palette slot 8), never its `cab_glass` (slot 6); the red
    /// waist band (slot 2, the trains' red) is never a lamp, so only the
    /// lamps light at the ends. The cab cars' first passenger doors' glass
    /// begins 2.31 to 2.33 m from the coupler: with the game's usual cab
    /// reach (2.80 m) it would stay dark, so the set's cars take 2.10 m and
    /// light it as the other doors' glass, every saloon pane up to 7.35 m
    /// from the middle, none of the cab's.
    func testOnlyTheSaloonGlassIsLitAndCustomCabReachLightsFrontDoor() throws {
        for unit in Map3DKitaOsaka9000.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DKitaOsaka9000.model(unit, far: far))
                let slots = try Self.materialSlots(of: car.name)
                XCTAssertEqual(slots.count, car.triangleCount, car.name)
                XCTAssertEqual(slots.contains(6), unit.isCab, "\(car.name): cab glass only on the cab car")
                XCTAssertTrue(slots.contains(2), "\(car.name): its red waist band")
                for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                    XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 8, "\(car.name) face \(face)")
                }
                for vertex in car.vertices where vertex.color == Map3DPalette.trainRed {
                    XCTAssertFalse(Map3DTrainLights.isLamp(vertex, ownLamps: false), "\(car.name): the red band is no lamp")
                }
            }
        }
        XCTAssertEqual(Map3DKitaOsaka9000.cabReach, 2.1)
        for far in [false, true] {
            let key = Map3DKitaOsaka9000.key + (far ? "Far" : "")
            XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-head"), 2.1, key)
            XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-tail"), 2.1, key)
            let models = Map3DTrainSet.kitaOsaka9000(far: far).models()
            let head = try XCTUnwrap(models.first { $0.name == "set-\(key)-head" }, key)
            let tail = try XCTUnwrap(models.first { $0.name == "set-\(key)-tail" }, key)
            XCTAssertFalse(head.vertices.contains { $0.color == Map3DPalette.trainRed && $0.glows }, key)
            XCTAssertFalse(tail.vertices.contains { $0.color == Map3DPalette.trainRed && $0.glows }, key)
            for (car, way) in [(head, Float(1)), (tail, -1)] {
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                // Every saloon pane, the first doors' too.
                XCTAssertEqual(windows.vertexCount, marked, car.name)
                XCTAssertTrue(windows.vertices.contains { $0.x * way > 7.0 }, "\(car.name): its first door's glass lit")
                XCTAssertFalse(windows.vertices.contains { $0.x * way > 7.35 }, "\(car.name): its cab's glass dark")
            }
            // With the usual reach the first doors' glass would stay dark.
            let plain = try XCTUnwrap(Map3DKitaOsaka9000.model(.cab, far: far))
            XCTAssertEqual(Map3DTrainLights.cabReach(for: plain.name), 2.8)
            let usual = try XCTUnwrap(Map3DTrainLights.windowModel(of: plain))
            XCTAssertLessThan(usual.vertexCount, plain.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count, plain.name)
            XCTAssertFalse(usual.vertices.contains { $0.x > 6.6 }, plain.name)
        }
    }

    /// The doors' triangles (the GLB's `-door-` nodes, kept together in
    /// the mesh, `glb_to_swift.py --door-ranges`): four 1.30 m doors a side
    /// at −7.25…−5.95, −2.85…−1.55, 1.55…2.85 and 5.95…7.25 m, the left
    /// side's four first, then the right's, 32 in the four files. They
    /// stand evenly about the car's middle, so the cab car turned round at
    /// the back has its doors where car 1 has them, on both sides.
    func testTheDoorsAreEvenAboutTheMiddle() throws {
        let starts: [String: (left: Int, right: Int)] = [
            "kita-osaka-9000-cab": (984, 1_352), "kita-osaka-9000-cab-far": (896, 1_072),
            "kita-osaka-9000-mid": (540, 908), "kita-osaka-9000-mid-far": (540, 716),
        ]
        let spans: [ClosedRange<Float>] = [-7.25 ... -5.95, -2.85 ... -1.55, 1.55...2.85, 5.95...7.25]
        for unit in Map3DKitaOsaka9000.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DKitaOsaka9000.model(unit, far: far))
                let first = try XCTUnwrap(starts[car.name], car.name)
                let each = far ? 44 : 92
                XCTAssertEqual(first.right - first.left, 4 * each, car.name)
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
        let built = Map3DTrainSet.kitaOsaka9000().build()
        let tail = try XCTUnwrap(built.tail)
        XCTAssertEqual(tail.minimum.x, -built.head.maximum.x, accuracy: 0.001)
        XCTAssertEqual(tail.maximum.x, -built.head.minimum.x, accuracy: 0.001)
    }

    /// The showcase lays the ten cars from the front: the cab car, eight
    /// middle cars, the cab car turned round at the back; 187.40 m long,
    /// no pantograph (third rail). White lamps only at the front of car 1,
    /// red only at the back of car 10.
    func testTheShowcaseLaysTheTenCarFormation() throws {
        let key = Map3DKitaOsaka9000.key
        let roles = ["head"] + Array(repeating: "car", count: 8) + ["tail"]
        let entry = try XCTUnwrap(Map3DShowcase.entry(key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual(entry.defaultCars, 10)
        XCTAssertEqual(entry.fewestCars, 10)
        XCTAssertEqual(entry.mostCars, 10)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: key))
        XCTAssertEqual(train.sets.map(\.key), [key, key + "Far"])
        let pack = Map3DModelPack(models: train.sets.flatMap { $0.models() })
        for far in [false, true] {
            let setKey = far ? key + "Far" : key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey])
            XCTAssertTrue(set.pantographCars.isEmpty, setKey)
            XCTAssertTrue(set.ownLengths, setKey)
            XCTAssertEqual(set.fixedCars, 10, setKey)
            XCTAssertEqual(set.far, far ? nil : key + "Far")
            XCTAssertEqual(set.models().map(\.name), ["head", "car", "tail"].map { "set-\(setKey)-\($0)" })
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 187.4, accuracy: 0.01, setKey)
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
                XCTAssertFalse(car.vertices.contains { $0.z > 3.9 }, "car \(number + 1): \(car.name) has no pantograph")
            }
        }
    }

    /// The Midosuji Line (M) runs the 30000 series, its odd-numbered
    /// trains the 9000 series through from the Kita-Osaka Kyuko; the
    /// Kita-Osaka Kyuko Namboku Line (NB) the other way round. Ten cars
    /// both; drawn from the cab with the slim cab.
    func testMidosujiAndKitaOsakaLinesRunIt() {
        let midosuji = Map3DRealTrains.formation(system: "osakametro", id: "M", name: "御堂筋線")
        XCTAssertEqual(midosuji.key, Map3DOsakaMetro30000.key)
        XCTAssertEqual(midosuji.alternate, Map3DKitaOsaka9000.key)
        XCTAssertEqual(midosuji.cars, 10)
        let namboku = Map3DRealTrains.formation(system: "kitaosaka", id: "NB", name: "南北線")
        XCTAssertEqual(namboku.key, Map3DKitaOsaka9000.key)
        XCTAssertEqual(namboku.alternate, Map3DOsakaMetro30000.key)
        XCTAssertEqual(namboku.cars, 10)
        XCTAssertNotEqual(Map3DRealTrains.formation(system: "kitaosaka", id: "X", name: "").key, Map3DKitaOsaka9000.key)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKitaOsaka9000.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKitaOsaka9000.key + "Far"), .slim)
    }

    /// Its names in all three languages, on the showcase, for a bought
    /// line's trains and for the two lines' shared fleets.
    func testItsNames() throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DKitaOsaka9000.key))
        XCTAssertEqual(entry.name(in: .english), "Kita-Osaka Kyuko 9000 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "北大阪急行 9000 形")
        XCTAssertEqual(entry.name(in: .japanese), "北大阪急行 9000形")
        let key = Map3DKitaOsaka9000.key
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .english), "Kita-Osaka 9000 series")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .traditionalChinese), "北大阪急行 9000 形")
        XCTAssertEqual(RealLineStock.name(ofSet: key, in: .japanese), "北大阪急行9000形")
        XCTAssertEqual(RealLineStock.lineName(ofSet: key, in: .english), "Kita-Osaka 9000 / 8000, Osaka Metro 30000")
        XCTAssertEqual(RealLineStock.lineName(ofSet: key, in: .traditionalChinese), "北大阪急行 9000 形／8000 形、大阪 Metro 30000 系")
        XCTAssertEqual(RealLineStock.lineName(ofSet: key, in: .japanese), "北大阪急行9000形・8000形、Osaka Metro 30000系")
        let midosuji = Map3DOsakaMetro30000.key
        XCTAssertEqual(RealLineStock.name(ofSet: midosuji, in: .traditionalChinese), "30000 系")
        XCTAssertEqual(RealLineStock.lineName(ofSet: midosuji, in: .english), "Series 30000 / Kita-Osaka 9000")
        XCTAssertEqual(RealLineStock.lineName(ofSet: midosuji, in: .traditionalChinese), "30000 系／北大阪急行 9000 形")
        XCTAssertEqual(RealLineStock.lineName(ofSet: midosuji, in: .japanese), "30000系／北大阪急行9000形")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == key }.count, 1)
    }

    /// The palette slot of each of `name`'s triangles: the byte after its
    /// three UInt16 indices in the encoded mesh (as
    /// `Map3DTrainOwnGlassTests` reads it).
    static func materialSlots(of name: String) throws -> [UInt8] {
        let text = try XCTUnwrap(Map3DKitaOsaka9000.encoded[name], name)
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] }
    }
}
