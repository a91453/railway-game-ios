import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1475 (OSAKA-METRO-20): Osaka Metro's 20 series
/// (``Map3DOsakaMetro20``), fixed six-car third-rail trains of the Chuo
/// Line (`osakametro:C`). `Map3DTrainRegistryTests`, `Map3DModelPackLockTests`,
/// `Map3DTrainSetTests`, `Map3DTrainDoorsTests`, `KansaiWave3RollingStockTests`
/// and `Map3DTrainOwnGlassTests` check them with the rest; this file covers
/// what is specific to the 20 series.
final class Map3DOsakaMetro20Tests: XCTestCase {
    private static let key = Map3DOsakaMetro20.key

    /// Every car decodes whole at the real size (18.90 m cab × 2.89 m wide,
    /// 18.70 m mid × 2.88 m wide, 3.94 m high without pantographs), wheels
    /// straddling the 1,435 mm standard-gauge rails; only saloon glass
    /// (slot 9) is marked, keeping cab glass (slot 8) dark.
    func testEveryCarDecodesAtTheRealSize() throws {
        let specs: [(unit: Map3DOsakaMetro20.Unit, near: Int, far: Int, length: Float, width: Float)] = [
            (.cab, 4_000, 1_964, 18.900, 2.890),
            (.middle, 3_180, 1_476, 18.700, 2.880),
        ]
        for spec in specs {
            for far in [false, true] {
                let car = try XCTUnwrap(Map3DOsakaMetro20.model(spec.unit, far: far), spec.unit.rawValue)
                let expected = far ? spec.far : spec.near
                XCTAssertEqual(car.name, spec.unit.rawValue + (far ? "-far" : ""))
                XCTAssertEqual(car.triangleCount, expected, "\(car.name): no face dropped")
                XCTAssertTrue(Map3DOsakaMetro20.registration.triangles.contains(car.triangleCount), car.name)
                XCTAssertTrue(Map3DOsakaMetro20.registration.length.contains(car.length), car.name)
                XCTAssertEqual(car.length, spec.length, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.x, -spec.length / 2, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.y - car.minimum.y, spec.width, accuracy: 0.002, car.name)
                XCTAssertEqual(car.maximum.z, 3.940, accuracy: 0.002, car.name)
                XCTAssertEqual(car.minimum.z, -0.025, accuracy: 0.002, car.name)
                for rail in [Float(-0.7175), 0.7175] {
                    let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                    XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                    XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                }
                XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(car), car.name)
                XCTAssertFalse(car.vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.color != Map3DTrainStyle.glass }, car.name)
            }
        }
    }

    /// Only slot 9 (`glass`) is marked for night lighting; slot 8
    /// (`cab_glass`, cab cars only) never lights.
    func testOnlyTheSaloonGlassMaterialIsLit() throws {
        for far in [false, true] {
            for unit in Map3DOsakaMetro20.Unit.allCases {
                let car = try XCTUnwrap(Map3DOsakaMetro20.model(unit, far: far), unit.rawValue)
                let slots = try Self.materialSlots(of: car.name, in: Map3DOsakaMetro20.encoded)
                XCTAssertEqual(slots.count, car.triangleCount, car.name)
                XCTAssertEqual(slots.contains(8), unit.isCab, "\(car.name): cab glass only on the cab car")
                for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                    XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 9, "\(car.name) face \(face)")
                }
            }
        }
    }

    /// The custom cab reach of 2.30 m keeps all saloon windows near the
    /// front passenger door lit at night while leaving the cab dark.
    func testTheFirstSaloonWindowLightsAndTheCabStaysDark() throws {
        XCTAssertEqual(Map3DOsakaMetro20.cabReach, 2.3)
        for far in [false, true] {
            let set = Map3DTrainSet.osakaMetro20(far: far)
            let models = set.models()
            XCTAssertEqual(models.map(\.name), ["head", "car", "tail"].map { "set-\(set.key)-\($0)" })
            XCTAssertEqual(Map3DTrainLights.cabReach(for: set.headName), 2.3)
            for car in models {
                let windows = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), car.name)
                let marked = car.vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
                XCTAssertEqual(windows.vertexCount, marked, car.name)
            }
            for (name, sign) in [(set.headName, Float(1)), (set.tailName, -1)] {
                let car = try XCTUnwrap(models.first { $0.name == name }, name)
                let lit = try XCTUnwrap(Map3DTrainLights.windowModel(of: car), name)
                let first = lit.vertices.filter { $0.x * sign > 6.65 && $0.x * sign < 7.20 }
                XCTAssertFalse(first.isEmpty, "\(name): front saloon window lit")
                let plain = Map3DModelPack.Model(name: "plain", vertices: car.vertices, minimum: car.minimum, maximum: car.maximum)
                XCTAssertEqual(Map3DTrainLights.cabReach(for: plain.name), 2.8)
                let dimmer = try XCTUnwrap(Map3DTrainLights.windowModel(of: plain), name)
                XCTAssertEqual(dimmer.vertexCount, lit.vertexCount - first.count, name)
            }
        }
    }

    /// Four near-car door spans per side (ordered by triangle index): 1.30 m
    /// double doors at ±7.5..6.0 etc., zero overlap.
    func testTheDoorsSitAtFourPerSideWithoutOverlap() throws {
        for unit in Map3DOsakaMetro20.Unit.allCases {
            let car = try XCTUnwrap(Map3DOsakaMetro20.model(unit, far: false), unit.rawValue)
            let tableDoors = try XCTUnwrap(Map3DTrainDoorTable.doors[car.name], car.name)
            XCTAssertEqual(tableDoors.count, 8, car.name)
            var seen = IndexSet()
            for door in tableDoors {
                let range = door.triangles(side: door.side)
                XCTAssertEqual(range.count, 90, car.name)
                XCTAssertFalse(seen.intersects(integersIn: range), car.name)
                seen.insert(integersIn: range)
                XCTAssertEqual(door.upperBoundWidth, 1.30, accuracy: 0.002, car.name)
            }
        }
    }

    /// The showcase lays the fixed six-car train at 112.60 m total with
    /// head headlamps and tail red tail lamps, no pantographs, and standard
    /// gauge.
    func testTheShowcaseLaysTheRealSixCarFormation() throws {
        let roles = ["head", "car", "car", "car", "car", "tail"]
        let entry = try XCTUnwrap(Map3DShowcase.entry(Self.key))
        XCTAssertEqual(entry.category, .japan)
        XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001)
        XCTAssertEqual(entry.defaultCars, 6)
        XCTAssertEqual(entry.fewestCars, 6)
        XCTAssertEqual(entry.mostCars, 6)
        let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: Self.key))
        XCTAssertEqual(train.sets.map(\.key), [Self.key, Self.key + "Far"])
        let pack = Map3DModelPack(models: train.sets.flatMap { $0.models() })
        for far in [false, true] {
            let setKey = far ? Self.key + "Far" : Self.key
            let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey], setKey)
            XCTAssertTrue(set.ownLengths, setKey)
            XCTAssertEqual(set.fixedCars, 6, setKey)
            XCTAssertEqual(set.far, far ? nil : Self.key + "Far", setKey)
            let row = try XCTUnwrap(Map3DShowcase.layout(keys: [Self.key], far: far, pack: pack).first, setKey)
            XCTAssertEqual(row.length, 112.60, accuracy: 0.01, setKey)
            let cars = row.cars.map { pack.models[$0.model] }
            XCTAssertEqual(cars.map(\.name), roles.map { "set-\(setKey)-\($0)" }, setKey)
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
                XCTAssertFalse(car.vertices.contains { $0.z > 4.0 }, "\(car.name): third rail without pantographs")
            }
        }
        XCTAssertEqual(Map3DTrainSet.set(forKey: Self.key, count: 10)?.fixedCars, 6)
    }

    /// Chuo Line runs 400 series (even) and 20 series (odd), both fixed
    /// 6 cars with slim cab views; showcase and line names match in all
    /// three languages.
    func testChuoLineAlternateFormationAndNames() throws {
        let formation = Map3DRealTrains.formation(system: "osakametro", id: "C", name: "中央線")
        XCTAssertEqual(formation.key, Map3DOsakaMetro400.key)
        XCTAssertEqual(formation.cars, 6)
        XCTAssertEqual(formation.alternate, Self.key)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Self.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Self.key + "Far"), .slim)

        let entry = try XCTUnwrap(Map3DShowcase.entry(Self.key))
        XCTAssertEqual(entry.name(in: .english), "Osaka Metro 20 series")
        XCTAssertEqual(entry.name(in: .traditionalChinese), "大阪地鐵 20 系")
        XCTAssertEqual(entry.name(in: .japanese), "Osaka Metro 20系")
        XCTAssertEqual(RealLineStock.name(ofSet: Self.key, in: .english), "Series 20")
        XCTAssertEqual(RealLineStock.name(ofSet: Self.key, in: .traditionalChinese), "20 系")
        XCTAssertEqual(RealLineStock.name(ofSet: Self.key, in: .japanese), "20系")
        XCTAssertEqual(RealLineStock.lineName(ofSet: Map3DOsakaMetro400.key, in: .english), "Series 400 / 20 / 30000A")
        XCTAssertEqual(RealLineStock.lineName(ofSet: Map3DOsakaMetro400.key, in: .traditionalChinese), "400 系／20 系／30000A 系")
        XCTAssertEqual(RealLineStock.lineName(ofSet: Map3DOsakaMetro400.key, in: .japanese), "400系／20系／30000A系")
        XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == Self.key }.count, 1)
    }

    static func materialSlots(of name: String, in encoded: [String: String]) throws -> [UInt8] {
        let text = try XCTUnwrap(encoded[name], name)
        let data = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
        let points = Int(data[0]) + Int(data[1]) * 256
        let faces = 2 + points * 6 + 2
        return stride(from: faces + 6, to: data.count, by: 7).map { data[$0] }
    }
}

private extension Map3DCarDoor {
    var upperBoundWidth: Float { x.upperBound - x.lowerBound }
}
