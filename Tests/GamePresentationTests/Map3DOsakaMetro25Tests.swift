import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1469 (OSAKA-METRO-25-INTEGRATE): Osaka Metro's refurbished
/// 25 series (``Map3DOsakaMetro25``), four fixed third-rail cars on the
/// Sennichimae Line (`osakametro:S`), replacing the 30000 series stand-in.
final class Map3DOsakaMetro25Tests: XCTestCase {
    /// Each unit's triangles near and far, as revision 2 counted them, and
    /// its length over the couplers.
    static let units: [(Map3DOsakaMetro25.Unit, near: Int, far: Int, length: Float)] = [
        (.cab, 4_484, 1_944, 18.900),
        (.middle, 3_060, 1_380, 18.700),
    ]

    /// Every car decodes whole at the real size (18.90 m cab, 18.70 m mid,
    /// 2.88 m wide over collector shoes, 3.94 m high without pantographs,
    /// flange −0.025 m across 1,435 mm rails); only saloon glass (slot 8)
    /// is marked, keeping cab glass (slot 7) and pink livery (slot 2) plain.
    func testEveryCarDecodesAtTheRealSize() throws {
        XCTAssertEqual(Map3DOsakaMetro25.Unit.allCases.count, Self.units.count)
        for (unit, nearCount, farCount, length) in Self.units {
            let near = try XCTUnwrap(Map3DOsakaMetro25.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DOsakaMetro25.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue): no face dropped")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue)-far: no face dropped")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DOsakaMetro25.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DOsakaMetro25.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, length, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -length / 2, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.880, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, 3.940, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.002, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
                XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(car), car.name)
                XCTAssertFalse(car.vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.color != Map3DTrainStyle.glass },
                               car.name)
                if unit.isCab {
                    XCTAssertTrue(car.vertices.contains { $0.color == Map3DPalette.dark && $0.layer == Map3DVertex.plain },
                                  "\(car.name): dark cab glass stays unlit")
                }
            }
        }
    }

    /// Only slot 8 (`glass`) lights at night, never slot 7 (`cab_glass`),
    /// and cherry-pink (`oceanParkCrownPink`, slot 2) is never taken as a
    /// tail lamp. Custom `cabReach = 2.30 m` lights passenger door 1's
    /// front pane (7.13 m max x, 2.32 m from coupler) while keeping crew
    /// windows dark.
    func testOnlySaloonGlassLightsAndCustomCabReachLightsFrontDoor() throws {
        for unit in Map3DOsakaMetro25.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DOsakaMetro25.model(unit, far: far))
                let slots = try Self.materialSlots(of: car.name)
                XCTAssertEqual(slots.count, car.triangleCount, car.name)
                XCTAssertEqual(slots.contains(7), unit.isCab, "\(car.name): cab glass only on cab cars")
                XCTAssertTrue(slots.contains(2), "\(car.name): cherry-pink livery")
                for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                    XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 8, "\(car.name) face \(face)")
                }
                for vertex in car.vertices where vertex.color == Map3DPalette.oceanParkCrownPink {
                    XCTAssertFalse(Map3DTrainLights.isLamp(vertex, ownLamps: false), "\(car.name): pink livery is no lamp")
                }
            }
        }
        XCTAssertEqual(Map3DOsakaMetro25.cabReach, 2.3)
        for far in [false, true] {
            let key = Map3DOsakaMetro25.key + (far ? "Far" : "")
            XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-head"), 2.3, key)
            XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-\(key)-tail"), 2.3, key)
            let models = Map3DTrainSet.osakaMetro25(far: far).models()
            let head = try XCTUnwrap(models.first { $0.name == "set-\(key)-head" }, key)
            let tail = try XCTUnwrap(models.first { $0.name == "set-\(key)-tail" }, key)
            XCTAssertFalse(head.vertices.contains { $0.color == Map3DPalette.oceanParkCrownPink && $0.glows }, key)
            XCTAssertFalse(tail.vertices.contains { $0.color == Map3DPalette.oceanParkCrownPink && $0.glows }, key)
            for (car, way) in [(head, Float(1)), (tail, -1)] {
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                XCTAssertEqual(windows.vertexCount, marked, car.name)
                XCTAssertTrue(windows.vertices.contains { $0.x * way > 7.0 }, "\(car.name): door 1 front pane lit")
                XCTAssertFalse(windows.vertices.contains { $0.x * way > 7.35 }, "\(car.name): cab glass stays dark")
            }
            let plain = try XCTUnwrap(Map3DOsakaMetro25.model(.cab, far: far))
            XCTAssertEqual(Map3DTrainLights.cabReach(for: plain.name), 2.8)
            let usual = try XCTUnwrap(Map3DTrainLights.windowModel(of: plain))
            XCTAssertLessThan(usual.vertexCount, plain.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count, plain.name)
            XCTAssertFalse(usual.vertices.contains { $0.x > 6.65 }, plain.name)
        }
    }

    /// Four 1.30 m doors per side on near models: right side first then
    /// left, shifted on the cab car (−6.85/−2.35/+2.15/+6.65) and symmetric
    /// about zero on the middle car (±6.75/±2.25).
    func testTheNearDoorsMatchTheirMeasuredSpans() throws {
        let cabSpans: [ClosedRange<Float>] = [-7.5 ... -6.2, -3.0 ... -1.7, 1.5...2.8, 6.0...7.3]
        let midSpans: [ClosedRange<Float>] = [-7.4 ... -6.1, -2.9 ... -1.6, 1.6...2.9, 6.1...7.4]
        let layout: [Map3DOsakaMetro25.Unit: (right: Int, left: Int, spans: [ClosedRange<Float>])] = [
            .cab: (2_280, 2_600, cabSpans),
            .middle: (896, 1_216, midSpans),
        ]
        for (unit, info) in layout {
            let car = try XCTUnwrap(Map3DOsakaMetro25.model(unit), unit.rawValue)
            let each = 80
            XCTAssertEqual(info.left - info.right, 4 * each, car.name)
            for (side, start) in [(Float(-1), info.right), (1, info.left)] {
                for door in 0..<4 {
                    let faces = car.vertices[(start + door * each) * 3 ..< (start + (door + 1) * each) * 3]
                    let xs = faces.map(\.x)
                    XCTAssertEqual(try XCTUnwrap(xs.min()), info.spans[door].lowerBound, accuracy: 0.002, "\(car.name) door \(door)")
                    XCTAssertEqual(try XCTUnwrap(xs.max()), info.spans[door].upperBound, accuracy: 0.002, "\(car.name) door \(door)")
                    XCTAssertTrue(faces.allSatisfy { $0.y * side > 0 }, "\(car.name) door \(door): on its side")
                }
            }
        }
        let built = Map3DTrainSet.osakaMetro25().build()
        let tail = try XCTUnwrap(built.tail)
        XCTAssertEqual(tail.minimum.x, -built.head.maximum.x, accuracy: 0.001)
        XCTAssertEqual(tail.maximum.x, -built.head.minimum.x, accuracy: 0.001)
    }

    /// The showcase lays the fixed four cars (`head – car – car – tail`),
    /// 75.20 m long, no pantograph, white headlamps only on car 1 and red
    /// tail lamps only on car 4.
    func testTheShowcaseLaysTheFourCarFormation() throws {
        let key = Map3DOsakaMetro25.key
        let roles = ["head", "car", "car", "tail"]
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
            XCTAssertTrue(set.pantographCars.isEmpty, setKey)
            XCTAssertTrue(set.ownLengths, setKey)
            XCTAssertEqual(set.fixedCars, 4, setKey)
            XCTAssertEqual(set.far, far ? nil : key + "Far")
            XCTAssertEqual(set.models().map(\.name), ["head", "car", "tail"].map { "set-\(setKey)-\($0)" })
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [key], far: far, pack: pack).first)
            XCTAssertEqual(row.length, 75.20, accuracy: 0.01, setKey)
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
                XCTAssertFalse(car.vertices.contains { $0.z > 4.0 }, "car \(number + 1): \(car.name) has no pantograph")
            }
        }
    }

    /// The Sennichimae Line (`osakametro:S`) now runs its own four-car
    /// 25 series (with `.slim` cab view) instead of the 30000 stand-in,
    /// with names in all three languages.
    func testSennichimaeFormationAndNames() throws {
        let formation = Map3DRealTrains.formation(system: "osakametro", id: "S", name: "千日前線")
        XCTAssertEqual(formation.key, Map3DOsakaMetro25.key)
        XCTAssertEqual(formation.cars, 4)
        XCTAssertNil(formation.alternate)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DOsakaMetro25.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DOsakaMetro25.key + "Far"), .slim)

        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DOsakaMetro25.key))
        XCTAssertEqual(entry.name(in: .english), "Osaka Metro 25 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "大阪地鐵 25 系")
        XCTAssertEqual(entry.name(in: .japanese), "Osaka Metro 25系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DOsakaMetro25.key, in: .english), "Series 25")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DOsakaMetro25.key, in: .traditionalChinese), "25 系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DOsakaMetro25.key, in: .japanese), "25系")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == Map3DOsakaMetro25.key }.count, 1)
    }

    static func materialSlots(of name: String) throws -> [UInt8] {
        let text = try XCTUnwrap(Map3DOsakaMetro25.encoded[name], name)
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] }
    }
}
