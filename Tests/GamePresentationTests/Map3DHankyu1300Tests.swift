import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1468 (HANKYU-1300-INTEGRATE): Hankyu's 1300 series
/// (``Map3DHankyu1300``), eight fixed cars on the Kyoto Main Line and
/// through onto Osaka Metro's Sakaisuji Line. `Map3DTrainRegistryTests`,
/// `Map3DModelPackLockTests`, `Map3DTrainSetTests` and
/// `Map3DTrainOwnGlassTests` check it with the rest; this file checks
/// what is its own.
final class Map3DHankyu1300Tests: XCTestCase {
    /// Each unit's triangles near and far, as revision 1 counted them, and
    /// its pantograph roof height.
    static let units: [(Map3DHankyu1300.Unit, near: Int, far: Int, height: Float)] = [
        (.cab, 4_821, 2_053, 3.970),
        (.middle, 3_844, 1_404, 3.970),
        (.middlePantograph, 4_276, 1_596, 4.770),
    ]

    /// Every car decodes whole at the real car's size: 18.900 m long,
    /// 2.780 m wide at the body and 2.826 m over the door thresholds, its
    /// wheels' flanges 2.5 cm below the rail's top and their treads across
    /// the 1,435 mm gauge's rails; a far car has fewer than half its near
    /// car's triangles (decision 420); only the saloon's glass is marked,
    /// the cab's dark glass stays plain.
    func testEveryCarDecodesAtTheRealSize() throws {
        XCTAssertEqual(Map3DHankyu1300.Unit.allCases.count, Self.units.count)
        for (unit, nearCount, farCount, height) in Self.units {
            let near = try XCTUnwrap(Map3DHankyu1300.model(unit), unit.rawValue)
            let far = try XCTUnwrap(Map3DHankyu1300.model(unit, far: true), unit.rawValue)
            XCTAssertEqual(near.name, unit.rawValue)
            XCTAssertEqual(far.name, unit.rawValue + "-far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue): no face dropped")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue)-far: no face dropped")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for car in [near, far] {
                XCTAssertTrue(Map3DHankyu1300.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DHankyu1300.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, 18.900, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -9.450, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, 2.826, accuracy: 0.002, car.name)
                let body = car.vertices.filter { $0.z > 1.3 && $0.z < 3.5 }.map { abs($0.y) }
                XCTAssertEqual(try XCTUnwrap(body.max()) * 2, 2.780, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, height, accuracy: 0.002, car.name)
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
                    XCTAssertTrue(car.vertices.contains { $0.color == Map3DTrainStyle.glass && $0.layer == Map3DVertex.plain },
                                  "\(car.name): its dark windscreen and crew doors")
                }
            }
        }
    }

    /// Only the GLB's `glass` material (palette slot 8) is marked for
    /// night lighting, never `cab_glass` (slot 7, cab cars only).
    func testOnlyTheSaloonGlassMaterialIsLit() throws {
        for unit in Map3DHankyu1300.Unit.allCases {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DHankyu1300.model(unit, far: far))
                let slots = try Self.materialSlots(of: car.name)
                XCTAssertEqual(slots.count, car.triangleCount, car.name)
                XCTAssertEqual(slots.contains(7), unit.isCab, "\(car.name): cab glass only on cab cars")
                for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                    XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 8, "\(car.name) face \(face)")
                }
            }
        }
    }

    /// The custom cab reach of 1.386 m keeps the narrow saloon pane behind
    /// the crew door (7.870 m max x, 1.580 m from the coupler) lit at
    /// night on both car 1 and turned car 8, while leaving `cab_glass` dark.
    func testTheFirstNarrowSaloonWindowLightsAndTheCabStaysDark() throws {
        XCTAssertEqual(Map3DHankyu1300.cabReach, 1.386)
        for far in [false, true] {
            let set = Map3DTrainSet.hankyu1300(far: far)
            let models = set.models()
            XCTAssertEqual(models.map(\.name), ["head", "car", "tail", "panto"].map { "set-\(set.key)-\($0)" })
            XCTAssertEqual(Map3DTrainLights.cabReach(for: set.headName), 1.386)
            XCTAssertEqual(Map3DTrainLights.cabReach(for: set.tailName), 1.386)
            for car in models {
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                XCTAssertEqual(windows.vertexCount, marked, car.name)
            }
            for (name, sign) in [(set.headName, Float(1)), (set.tailName, -1)] {
                let car = try XCTUnwrap(models.first { $0.name == name }, name)
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), name)
                let narrow = lit.vertices.filter { $0.x * sign > 7.2 && $0.x * sign < 8.0 }
                XCTAssertEqual(narrow.count, far ? 12 : 36, "\(name): front narrow saloon window lit")
                let plain = Map3DModelPack.Model(name: "plain", vertices: car.vertices, minimum: car.minimum, maximum: car.maximum)
                XCTAssertEqual(Map3DTrainLights.cabReach(for: plain.name), 2.8)
                let dimmer = try XCTUnwrap(Map3DTrainLights.windowModel(of: plain), name)
                XCTAssertEqual(dimmer.vertexCount, lit.vertexCount - narrow.count, name)
            }
        }
    }

    /// The showcase lays the eight cars from the front: `1 Tc1300` (cab),
    /// `2 M1800` (mid-panto), `3–5 mid`, `6 M1850` (mid-panto), `7 mid`,
    /// `8 Tc1400` turned round; 151.20 m long, headlamps only at car 1's
    /// front, red tail lamps only at car 8's back, dual pantographs on cars
    /// 2 and 6.
    func testTheShowcaseLaysTheRealFormation() throws {
        let key = Map3DHankyu1300.key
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
            XCTAssertEqual(row.length, 151.2, accuracy: 0.01, setKey)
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
                let raised = car.vertices.contains { $0.z > 4.6 }
                XCTAssertEqual(raised, [1, 5].contains(number), "car \(number + 1): \(car.name)'s pantographs")
            }
        }
    }

    /// Both the Hankyu Kyoto Main Line (`hankyu:HK`) and Osaka Metro
    /// Sakaisuji Line (`osakametro:K`) run the 1300 series as their
    /// odd-numbered alternate fleet (eight cars, slim cab view).
    func testTheKyotoAndSakaisujiLinesRunItAsAlternate() {
        let kyoto = Map3DRealTrains.formation(system: "hankyu", id: "HK", name: "")
        XCTAssertEqual(kyoto.key, Map3DHankyu2300.key)
        XCTAssertEqual(kyoto.cars, 8)
        XCTAssertEqual(kyoto.alternate, Map3DHankyu1300.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "hankyu:HK", number: 2), Map3DHankyu2300.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "hankyu:HK", number: 1), Map3DHankyu1300.key)

        let sakaisuji = Map3DRealTrains.formation(system: "osakametro", id: "K", name: "")
        XCTAssertEqual(sakaisuji.key, Map3DOsakaMetro66.key)
        XCTAssertEqual(sakaisuji.cars, 8)
        XCTAssertEqual(sakaisuji.alternate, Map3DHankyu1300.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "osakametro:K", number: 2), Map3DOsakaMetro66.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "osakametro:K", number: 1), Map3DHankyu1300.key)

        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DHankyu1300.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DHankyu1300.key + "Far"), .slim)
    }

    /// Its names in all three languages, showcase and line stock.
    func testItsNames() throws {
        let entry = try XCTUnwrap(Map3DShowcase.entry(Map3DHankyu1300.key))
        XCTAssertEqual(entry.name(in: .english), "Hankyu 1300 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "阪急 1300 系")
        XCTAssertEqual(entry.name(in: .japanese), "阪急 1300系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHankyu1300.key, in: .english), "Hankyu Series 1300")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHankyu1300.key, in: .traditionalChinese), "阪急 1300 系")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DHankyu1300.key, in: .japanese), "阪急1300系")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == Map3DHankyu1300.key }.count, 1)
    }

    static func materialSlots(of name: String) throws -> [UInt8] {
        let text = try XCTUnwrap(Map3DHankyu1300.encoded[name], name)
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] }
    }
}
