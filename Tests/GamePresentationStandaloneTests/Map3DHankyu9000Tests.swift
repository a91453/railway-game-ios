import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1466 (HANKYU-9000-INTEGRATE): Hankyu's 9000 series
/// (``Map3DHankyu9000``), the Takarazuka Main Line's fixed eight cars.
/// `Map3DTrainRegistryTests`, `Map3DModelPackLockTests`,
/// `Map3DTrainSetTests`, `Map3DTrainDoorsTests` and
/// `Map3DTrainOwnGlassTests` check it with the rest; this file what is
/// its own.
final class Map3DHankyu9000Tests: XCTestCase {
    /// Each unit's triangles near and far, as the studio's revision 2
    /// counted them, and its height: 3.970 m roof on intermediate cars,
    /// 4.085 m antenna on the pantograph-less cab car, and dual PT7105-B-M
    /// pantographs raised to 4.770 m on cars 1 and 7.
    static let units: [(Map3DHankyu9000.Unit, near: Int, far: Int, height: Float)] = [
        (.cab, 4_590, 1_994, 4.770),
        (.middle, 3_440, 1_216, 3.970),
        (.middlePantograph, 3_920, 1_448, 4.770),
        (.cabNoPantograph, 4_110, 1_762, 4.085),
    ]

    /// Every car decodes whole at the real car's size (19.000 m by
    /// 2.750 m, wheel flange -0.030 m across the 1,435 mm rails); a far
    /// car has fewer than half its near car's triangles (decision 420);
    /// only saloon glass (slot 8) lights at night while cab glass stays
    /// dark.
    func testEveryCarDecodesAtTheRealSize() throws {
        XCTAssertEqual(Map3DHankyu9000.Unit.allCases.count, Self.units.count)
        for (unit, nearCount, farCount, height) in Self.units {
            let near = try XCTUnwrap(Map3DHankyu9000.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DHankyu9000.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue): no face dropped")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue)-far: no face dropped")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DHankyu9000.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DHankyu9000.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, 19.000, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -9.5, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.750, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.z, -0.030, accuracy: 0.002, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
                XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(car), car.name)
                XCTAssertFalse(car.vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.color != Map3DTrainStyle.glass },
                               car.name)
                if unit.isCab {
                    XCTAssertTrue(car.vertices.contains { $0.color == Map3DTrainStyle.glass && $0.layer == Map3DVertex.plain },
                                  "\(car.name): its dark windscreen and crew doors")
                }
            }
        }
    }

    /// Only the GLB's `glass` material (palette slot 8) is marked for
    /// night lighting, never `cab_glass` (slot 7, cab cars only).
    func testOnlyTheSaloonGlassMaterialIsLit() throws {
        for unit in Map3DHankyu9000.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DHankyu9000.model(unit, far: far))
                let slots = try Self.materialSlots(of: car.name)
                XCTAssertEqual(slots.count, car.triangleCount, car.name)
                XCTAssertEqual(slots.contains(7), unit.isCab, "\(car.name): cab glass only on cab cars")
                for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                    XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 8, "\(car.name) face \(face)")
                }
            }
        }
    }

    /// The custom cab reach of 1.95 m keeps the narrow saloon pane behind
    /// the crew door (6.855..7.305 m from origin, 2.195 m from coupler)
    /// lit at night on both car 1 and turned car 8, while leaving `cab_glass`
    /// dark.
    func testTheFirstNarrowSaloonWindowLightsAndTheCabStaysDark() throws {
        XCTAssertEqual(Map3DHankyu9000.cabReach, 1.95)
        for far in [false, true] {
            let set = Map3DTrainSet.hankyu9000(far: far)
            let models = set.models()
            XCTAssertEqual(models.map(\.name), ["head", "car", "tail", "panto"].map { "set-\(set.key)-\($0)" })
            XCTAssertEqual(Map3DTrainLights.cabReach(for: set.headName), 1.95)
            XCTAssertEqual(Map3DTrainLights.cabReach(for: set.tailName), 1.95)
            for car in models {
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                XCTAssertEqual(windows.vertexCount, marked, car.name)
            }
            for (name, sign) in [(set.headName, Float(1)), (set.tailName, -1)] {
                let car = try XCTUnwrap(models.first { $0.name == name }, name)
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), name)
                let narrow = lit.vertices.filter { $0.x * sign > 6.70 && $0.x * sign < 7.55 }
                XCTAssertEqual(narrow.count, far ? 12 : 36, "\(name): front narrow saloon window lit")
                let plain = Map3DModelPack.Model(name: "plain", vertices: car.vertices, minimum: car.minimum, maximum: car.maximum)
                XCTAssertEqual(Map3DTrainLights.cabReach(for: plain.name), 2.8)
                let dimmer = try XCTUnwrap(Map3DTrainLights.windowModel(of: plain), name)
                XCTAssertEqual(dimmer.vertexCount, lit.vertexCount - narrow.count, name)
            }
        }
    }

    /// The showcase lays the eight cars from the front: `1 cab` (dual
    /// pantographs), `2–6 mid`, `7 mid-panto` (dual pantographs), and `8
    /// cab-nopanto` turned round at the tail; 152 m long, headlamps only
    /// on car 1, red tail lamps only on car 8.
    func testTheShowcaseLaysTheRealFormation() throws {
        let key = Map3DHankyu9000.key
        let roles = ["head", "car", "car", "car", "car", "car", "panto", "tail"]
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
                XCTAssertEqual(raised, [0, 6].contains(number), "car \(number + 1): \(car.name)'s pantographs")
            }
        }
    }

    /// The Takarazuka Main Line (`hankyu:HKTB`) runs the 9000 series as its
    /// odd-numbered alternate fleet (eight cars, slim cab view).
    func testTheTakarazukaLineRunsItAsAlternate() {
        let formation = Map3DRealTrains.formation(system: "hankyu", id: "HKTB", name: "")
        XCTAssertEqual(formation.key, Map3DHankyu1000.key)
        XCTAssertEqual(formation.cars, 8)
        XCTAssertEqual(formation.alternate, Map3DHankyu9000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "hankyu:HKTB", number: 2), Map3DHankyu1000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "hankyu:HKTB", number: 1), Map3DHankyu9000.key)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DHankyu9000.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DHankyu9000.key + "Far"), .slim)
    }

    /// Its showcase and line stock names in English, Traditional Chinese
    /// and Japanese, and one unique registration.
    func testItsNames() throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DHankyu9000.key))
        XCTAssertEqual(entry.name(in: .english), "Hankyu 9000 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "阪急 9000 系")
        XCTAssertEqual(entry.name(in: .japanese), "阪急 9000系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHankyu9000.key, in: .english), "Hankyu Series 9000")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHankyu9000.key, in: .traditionalChinese), "阪急 9000 系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHankyu9000.key, in: .japanese), "阪急9000系")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == Map3DHankyu9000.key }.count, 1)
    }

    static func materialSlots(of name: String) throws -> [UInt8] {
        let text = try XCTUnwrap(Map3DHankyu9000.encoded[name], name)
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] }
    }
}
