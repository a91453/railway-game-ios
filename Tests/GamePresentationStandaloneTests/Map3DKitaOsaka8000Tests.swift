import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1467 (KITA-OSAKA-8000-INTEGRATE): the Kita-Osaka Kyuko's 8000
/// series "POLESTAR" (``Map3DKitaOsaka8000``), ten fixed cars on the
/// Namboku Line. `Map3DTrainRegistryTests`, `Map3DModelPackLockTests`,
/// `Map3DTrainSetTests` and `Map3DTrainOwnGlassTests` check it with the
/// rest; this file checks what is its own.
final class Map3DKitaOsaka8000Tests: XCTestCase {
    /// Each unit's triangles near and far, as revision 3 counted them, and
    /// its length over the couplers.
    static let units: [(Map3DKitaOsaka8000.Unit, near: Int, far: Int, length: Float)] = [
        (.cab, 3_928, 1_870, 18.900),
        (.middle, 3_260, 1_416, 18.700),
    ]

    /// Every car decodes whole at the real car's size: 18.90 m (cab) or
    /// 18.70 m (middle) long, 2.88 m wide, 3.82 m high to the air
    /// conditioners' tops, its wheels' flanges 3 cm below the rail's top
    /// and their treads across the 1,435 mm gauge's rails; a far car has
    /// fewer than half its near car's triangles (decision 420); only the
    /// saloon's glass is marked, the cab's dark glass stays plain.
    func testEveryCarDecodesAtTheRealSize() throws {
        XCTAssertEqual(Map3DKitaOsaka8000.Unit.allCases.count, Self.units.count)
        for (unit, nearCount, farCount, length) in Self.units {
            let near = try XCTUnwrap(Map3DKitaOsaka8000.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DKitaOsaka8000.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue): no face dropped")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue)-far: no face dropped")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DKitaOsaka8000.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DKitaOsaka8000.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, length, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -length / 2, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.880, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, 3.820, accuracy: 0.002, car.name)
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
                    XCTAssertTrue(car.vertices.contains { $0.color == Map3DTrainStyle.glass && $0.layer == Map3DVertex.plain },
                                  "\(car.name): its dark windscreen and crew doors")
                }
            }
        }
    }

    /// Only the GLB's `glass` material (palette slot 8) is marked for
    /// night lighting, never `cab_glass` (slot 6); decorative red paint
    /// (`trainRed`, slot 2) is never treated as a tail lamp. Custom
    /// `cabReach = 2.10 m` lights the first passenger door's glass while
    /// keeping the windscreen and crew door dark.
    func testOnlyTheSaloonGlassIsLitAndCustomCabReachLightsFrontDoor() throws {
        for unit in Map3DKitaOsaka8000.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DKitaOsaka8000.model(unit, far: far))
                let slots = try Self.materialSlots(of: car.name)
                XCTAssertEqual(slots.count, car.triangleCount, car.name)
                XCTAssertEqual(slots.contains(6), unit.isCab, "\(car.name): cab glass only on the cab car")
                XCTAssertTrue(slots.contains(2), "\(car.name): red upper fascia and door accents")
                for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                    XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 8, "\(car.name) face \(face)")
                }
                for vertex in car.vertices where vertex.color == Map3DPalette.trainRed {
                    XCTAssertFalse(Map3DTrainLights.isLamp(vertex, ownLamps: false), "\(car.name): decorative red is no lamp")
                }
            }
        }
        XCTAssertEqual(Map3DKitaOsaka8000.cabReach, 2.1)
        for far in [false, true] {
            let key = Map3DKitaOsaka8000.key + (far ? "Far" : "")
            XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-head"), 2.1, key)
            XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-tail"), 2.1, key)
            let models = Map3DTrainSet.kitaOsaka8000(far: far).models()
            let head = try XCTUnwrap(models.first { $0.name == "set-\(key)-head" }, key)
            let tail = try XCTUnwrap(models.first { $0.name == "set-\(key)-tail" }, key)
            XCTAssertFalse(head.vertices.contains { $0.color == Map3DPalette.trainRed && $0.glows }, key)
            XCTAssertFalse(tail.vertices.contains { $0.color == Map3DPalette.trainRed && $0.glows }, key)
            for (car, way) in [(head, Float(1)), (tail, -1)] {
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                XCTAssertEqual(windows.vertexCount, marked, car.name)
                XCTAssertTrue(windows.vertices.contains { $0.x * way > 6.8 }, "\(car.name): front door glass lit")
                XCTAssertFalse(windows.vertices.contains { $0.x * way > 7.2 }, "\(car.name): cab glass stays dark")
            }
            let plain = try XCTUnwrap(Map3DKitaOsaka8000.model(.cab, far: far))
            XCTAssertEqual(Map3DTrainLights.cabReach(for: plain.name), 2.8)
            let usual = try XCTUnwrap(Map3DTrainLights.windowModel(of: plain))
            XCTAssertLessThan(usual.vertexCount, plain.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count, plain.name)
            XCTAssertFalse(usual.vertices.contains { $0.x > 6.55 }, plain.name)
        }
    }

    /// Four 1.30 m doors a side at −7.25…−5.95, −2.85…−1.55, 1.55…2.85
    /// and 5.95…7.25 m, left side first then right, symmetric about the
    /// car's centre. On cab cars, door 1 carries 112 near / 56 far faces
    /// for its red paint seam; all other doors carry 102 near / 50 far.
    func testTheDoorsAreEvenAboutTheMiddle() throws {
        let layout: [String: (left: Int, right: Int, counts: [Int])] = [
            "kita-osaka-8000-cab": (1_040, 1_458, [102, 102, 102, 112]),
            "kita-osaka-8000-cab-far": (890, 1_096, [50, 50, 50, 56]),
            "kita-osaka-8000-mid": (468, 876, [102, 102, 102, 102]),
            "kita-osaka-8000-mid-far": (500, 700, [50, 50, 50, 50]),
        ]
        let spans: [ClosedRange<Float>] = [-7.25 ... -5.95, -2.85 ... -1.55, 1.55...2.85, 5.95...7.25]
        for unit in Map3DKitaOsaka8000.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DKitaOsaka8000.model(unit, far: far))
                let info = try XCTUnwrap(layout[car.name], car.name)
                let sideFaces = info.counts.reduce(0, +)
                XCTAssertEqual(info.right - info.left, sideFaces, car.name)
                for (side, base) in [(Float(1), info.left), (-1, info.right)] {
                    var offset = base
                    for door in 0..<4 {
                        let count = info.counts[door]
                        let faces = car.vertices[offset * 3 ..< (offset + count) * 3]
                        offset += count
                        let xs = faces.map(\.x)
                        XCTAssertEqual(try XCTUnwrap(xs.min()), spans[door].lowerBound, accuracy: 0.002, "\(car.name) door \(door)")
                        XCTAssertEqual(try XCTUnwrap(xs.max()), spans[door].upperBound, accuracy: 0.002, "\(car.name) door \(door)")
                        XCTAssertTrue(faces.allSatisfy { $0.y * side > 0 }, "\(car.name) door \(door): on its side")
                    }
                }
                for span in spans { XCTAssertTrue(spans.contains(-span.upperBound ... -span.lowerBound), car.name) }
            }
        }
        let built = Map3DTrainSet.kitaOsaka8000().build()
        let tail = try XCTUnwrap(built.tail)
        XCTAssertEqual(tail.minimum.x, -built.head.maximum.x, accuracy: 0.001)
        XCTAssertEqual(tail.maximum.x, -built.head.minimum.x, accuracy: 0.001)
    }

    /// The showcase lays the ten cars from the front: car 1 cab, eight
    /// middle cars, car 10 cab turned round at the back; 187.40 m long,
    /// no pantograph (third rail), white headlamps only at car 1 and red
    /// tail lamps only at car 10.
    func testTheShowcaseLaysTheTenCarFormation() throws {
        let key = Map3DKitaOsaka8000.key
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
                    XCTAssertTrue(lamps.allSatisfy { $0.x > 9 && $0.color == Map3DTrainStyle.headlamp }, "\(car.name): white at the front")
                case "tail":
                    XCTAssertFalse(lamps.isEmpty, car.name)
                    XCTAssertTrue(lamps.allSatisfy { $0.x < -9 && $0.color == Map3DPalette.lantern }, "\(car.name): red at the back")
                default:
                    XCTAssertTrue(lamps.isEmpty, "car \(number + 1): \(car.name) lit")
                }
                XCTAssertFalse(car.vertices.contains { $0.z > 3.85 }, "car \(number + 1): \(car.name) has no pantograph")
            }
        }
    }

    /// The Namboku Line (`kitaosaka:NB`) runs the 8000 series POLESTAR on
    /// every fourth run alongside the primary 9000 series and alternate
    /// Osaka Metro 30000 series, with `.slim` cab view and matching
    /// bought-line selection.
    func testTheNambokuLineRunsItAndBoughtLineHonoursRuns() {
        let formation = Map3DRealTrains.formation(system: "kitaosaka", id: "NB", name: "南北線")
        XCTAssertEqual(formation.key, Map3DKitaOsaka9000.key)
        XCTAssertEqual(formation.alternate, Map3DOsakaMetro30000.key)
        XCTAssertEqual(formation.cars, 10)
        XCTAssertEqual(Map3DRealTrains.formation(of: formation, system: "kitaosaka", number: 0).key, Map3DKitaOsaka9000.key)
        XCTAssertEqual(Map3DRealTrains.formation(of: formation, system: "kitaosaka", number: 1).key, Map3DOsakaMetro30000.key)
        XCTAssertEqual(Map3DRealTrains.formation(of: formation, system: "kitaosaka", number: 2).key, Map3DKitaOsaka8000.key)
        XCTAssertEqual(Map3DRealTrains.formation(of: formation, system: "kitaosaka", number: 6).key, Map3DKitaOsaka8000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "kitaosaka:NB", number: 0), Map3DKitaOsaka9000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "kitaosaka:NB", number: 1), Map3DOsakaMetro30000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "kitaosaka:NB", number: 2), Map3DKitaOsaka8000.key)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKitaOsaka8000.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKitaOsaka8000.key + "Far"), .slim)
    }

    /// Its names in all three languages, on the showcase and for bought lines.
    func testItsNames() throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DKitaOsaka8000.key))
        XCTAssertEqual(entry.name(in: .english), "Kita-Osaka Kyuko 8000 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "北大阪急行 8000 形")
        XCTAssertEqual(entry.name(in: .japanese), "北大阪急行 8000形")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKitaOsaka8000.key, in: .english), "Kita-Osaka 8000 series")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKitaOsaka8000.key, in: .traditionalChinese), "北大阪急行 8000 形")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKitaOsaka8000.key, in: .japanese), "北大阪急行8000形")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == Map3DKitaOsaka8000.key }.count, 1)
    }

    static func materialSlots(of name: String) throws -> [UInt8] {
        let text = try XCTUnwrap(Map3DKitaOsaka8000.encoded[name], name)
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] }
    }
}
