import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1464 (OSAKA-METRO-22-23): Osaka Metro's 22 and 23 series
/// (``Map3DOsakaMetro22`` and ``Map3DOsakaMetro23``), six-car third-rail
/// trains of the Tanimachi and Yotsubashi Lines. `Map3DTrainRegistryTests`,
/// `Map3DModelPackLockTests`, `Map3DTrainSetTests`, `Map3DTrainDoorsTests`,
/// `KansaiWave3AWiringTests` and `Map3DTrainOwnGlassTests` check them with
/// the rest; this file what is their own.
final class Map3DOsakaMetro22And23Tests: XCTestCase {
    private struct SeriesSpec: Sendable {
        let key: String
        let id: String
        let lineChinese: String
        let showcaseEnglish: String
        let showcaseChinese: String
        let showcaseJapanese: String
        let stockEnglish: String
        let stockChinese: String
        let stockJapanese: String
        let minZ: Float
        let cabNear: Int
        let cabFar: Int
        let midNear: Int
        let midFar: Int
        let encoded: [String: String]
        let models: @Sendable (Bool) -> [(name: String, isCab: Bool, car: Map3DModelPack.Model?)]
        let registration: Map3DTrainRegistration
        let buildSet: @Sendable (Bool) -> Map3DTrainSet
    }

    private static let specs: [SeriesSpec] = [
        SeriesSpec(
            key: Map3DOsakaMetro22.key,
            id: "T",
            lineChinese: "谷町線",
            showcaseEnglish: "Osaka Metro 22 series",
            showcaseChinese: "大阪地鐵 22 系",
            showcaseJapanese: "Osaka Metro 22系",
            stockEnglish: "Series 22",
            stockChinese: "22 系",
            stockJapanese: "22系",
            minZ: -0.025,
            cabNear: 4_332,
            cabFar: 1_860,
            midNear: 2_988,
            midFar: 1_312,
            encoded: Map3DOsakaMetro22.encoded,
            models: { far in
                Map3DOsakaMetro22.Unit.allCases.map { ($0.rawValue, $0.isCab, Map3DOsakaMetro22.model($0, far: far)) }
            },
            registration: Map3DOsakaMetro22.registration,
            buildSet: { far in Map3DTrainSet.osakaMetro22(far: far) }
        ),
        SeriesSpec(
            key: Map3DOsakaMetro23.key,
            id: "Y",
            lineChinese: "四橋線",
            showcaseEnglish: "Osaka Metro 23 series",
            showcaseChinese: "大阪地鐵 23 系",
            showcaseJapanese: "Osaka Metro 23系",
            stockEnglish: "Series 23",
            stockChinese: "23 系",
            stockJapanese: "23系",
            minZ: -0.030,
            cabNear: 4_680,
            cabFar: 1_948,
            midNear: 3_036,
            midFar: 1_380,
            encoded: Map3DOsakaMetro23.encoded,
            models: { far in
                Map3DOsakaMetro23.Unit.allCases.map { ($0.rawValue, $0.isCab, Map3DOsakaMetro23.model($0, far: far)) }
            },
            registration: Map3DOsakaMetro23.registration,
            buildSet: { far in Map3DTrainSet.osakaMetro23(far: far) }
        ),
    ]

    /// Every car of both series decodes whole at the real size (18.90 m
    /// cab, 18.70 m mid, 2.88 m wide, 3.94 m high without pantographs),
    /// its wheels straddling the 1,435 mm standard-gauge rails; only
    /// saloon glass (slot 8) is marked, keeping cab glass (slot 7) dark.
    func testEveryCarDecodesAtTheRealSize() throws {
        for spec in Self.specs {
            let nearCars = spec.models(false)
            let farCars = spec.models(true)
            XCTAssertEqual(nearCars.count, 2, spec.key)
            for ((unitName, isCab, maybeNear), (_, _, maybeFar)) in zip(nearCars, farCars) {
                let near = try XCTUnwrap(maybeNear, unitName)
                let far = try XCTUnwrap(maybeFar, unitName)
                let nearExpected = isCab ? spec.cabNear : spec.midNear
                let farExpected = isCab ? spec.cabFar : spec.midFar
                let length: Float = isCab ? 18.900 : 18.700
                XCTAssertEqual(near.name, unitName)
                XCTAssertEqual(far.name, unitName + "-far")
                XCTAssertEqual(near.triangleCount, nearExpected, "\(unitName): no face dropped")
                XCTAssertEqual(far.triangleCount, farExpected, "\(unitName)-far: no face dropped")
                XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unitName)
                for car in [near, far] {
                    XCTAssertTrue(spec.registration.triangles.contains(car.triangleCount), car.name)
                    XCTAssertTrue(spec.registration.length.contains(car.length), car.name)
                    XCTAssertEqual(car.length, length, accuracy: 0.002, car.name)
                    XCTAssertEqual(car.minimum.x, -length / 2, accuracy: 0.002, car.name)
                    XCTAssertEqual(car.maximum.y - car.minimum.y, 2.880, accuracy: 0.002, car.name)
                    XCTAssertEqual(car.maximum.z, 3.940, accuracy: 0.002, car.name)
                    XCTAssertEqual(car.minimum.z, spec.minZ, accuracy: 0.002, car.name)
                    for rail in [Float(-0.7175), 0.7175] {
                        let tread = car.vertices.filter { $0.z < 0.05 && $0.y * rail > 0 }.map(\.y)
                        XCTAssertLessThan(try XCTUnwrap(tread.min()), rail, car.name)
                        XCTAssertGreaterThan(try XCTUnwrap(tread.max()), rail, car.name)
                    }
                    XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(car), car.name)
                    XCTAssertFalse(car.vertices.contains { $0.layer == Map3DVertex.trainGlass && $0.color != Map3DTrainStyle.glass }, car.name)
                    if isCab {
                        XCTAssertTrue(car.vertices.contains { $0.color == Map3DPalette.dark && $0.layer == Map3DVertex.plain },
                                      "\(car.name): dark cab glass stays plain")
                    }
                }
            }
        }
    }

    /// Only slot 8 (`glass`) is marked for night lighting; slot 7
    /// (`cab_glass`, cab cars only) never lights.
    func testOnlyTheSaloonGlassMaterialIsLit() throws {
        for spec in Self.specs {
            for far in [false, true] {
                for (_, isCab, maybeCar) in spec.models(far) {
                    let car = try XCTUnwrap(maybeCar, spec.key)
                    let slots = try Self.materialSlots(of: car.name, in: spec.encoded)
                    XCTAssertEqual(slots.count, car.triangleCount, car.name)
                    XCTAssertEqual(slots.contains(7), isCab, "\(car.name): cab glass only on the cab car")
                    for (face, slot) in slots.enumerated() where car.vertices[face * 3].nz >= Map3DTrainMaterial.lowestNormal {
                        XCTAssertEqual(car.vertices[face * 3].layer == Map3DVertex.trainGlass, slot == 8, "\(car.name) face \(face)")
                    }
                }
            }
        }
    }

    /// The custom cab reach of 2.30 m keeps all saloon windows near the
    /// front passenger door lit at night while leaving the cab dark.
    func testTheFirstSaloonWindowLightsAndTheCabStaysDark() throws {
        XCTAssertEqual(Map3DOsakaMetro22.cabReach, 2.3)
        XCTAssertEqual(Map3DOsakaMetro23.cabReach, 2.3)
        for spec in Self.specs {
            for far in [false, true] {
                let set = spec.buildSet(far)
                let models = set.models()
                XCTAssertEqual(models.map(\.name), ["head", "car", "tail"].map { "set-\(set.key)-\($0)" }, spec.key)
                XCTAssertEqual(Map3DTrainLights.cabReach(for: set.headName), 2.3, spec.key)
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
    }

    /// Each series's four near-car door spans (ordered by triangle index)
    /// sit at ±7.5..7.3 m etc.; the doors are 1.30 m double doors on a
    /// wall at 1.36 m.
    func testTheDoorsSitAtFourPerSideWithoutOverlap() throws {
        for spec in Self.specs {
            for (unitName, _, maybeCar) in spec.models(false) {
                let car = try XCTUnwrap(maybeCar, unitName)
                let tableDoors = try XCTUnwrap(Map3DTrainDoorTable.doors[car.name], car.name)
                XCTAssertEqual(tableDoors.count, 8, car.name)
                var seen = IndexSet()
                for door in tableDoors {
                    let range = door.triangles(side: door.side)
                    XCTAssertEqual(range.count, 80, car.name)
                    XCTAssertFalse(seen.intersects(integersIn: range), car.name)
                    seen.insert(integersIn: range)
                    XCTAssertEqual(door.upperBoundWidth, 1.30, accuracy: 0.002, car.name)
                }
            }
        }
    }

    /// The showcase lays each fixed six-car train at 112.60 m total with
    /// head headlamps and tail red tail lamps, no pantographs, and standard
    /// gauge.
    func testTheShowcaseLaysTheRealSixCarFormations() throws {
        let roles = ["head", "car", "car", "car", "car", "tail"]
        for spec in Self.specs {
            let entry = try XCTUnwrap(Map3DShowcase.entry(spec.key), spec.key)
            XCTAssertEqual(entry.category, .japan, spec.key)
            XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001, spec.key)
            XCTAssertEqual(entry.defaultCars, 6, spec.key)
            XCTAssertEqual(entry.fewestCars, 6, spec.key)
            XCTAssertEqual(entry.mostCars, 6, spec.key)
            let train = try XCTUnwrap(Map3DTrainRegistry.registration(ofSet: spec.key), spec.key)
            XCTAssertEqual(train.sets.map(\.key), [spec.key, spec.key + "Far"], spec.key)
            let pack = Map3DModelPack(models: train.sets.flatMap { $0.models() })
            for far in [false, true] {
                let setKey = far ? spec.key + "Far" : spec.key
                let set = try XCTUnwrap(Map3DTrainSet.byKey[setKey], setKey)
                XCTAssertTrue(set.ownLengths, setKey)
                XCTAssertEqual(set.fixedCars, 6, setKey)
                XCTAssertEqual(set.far, far ? nil : spec.key + "Far", setKey)
                let row = try XCTUnwrap(Map3DShowcase.layout(keys: [spec.key], far: far, pack: pack).first, setKey)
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
            XCTAssertEqual(Map3DTrainSet.set(forKey: spec.key, count: 10)?.fixedCars, 6, spec.key)
        }
    }

    /// Tanimachi Line runs 22 series, Yotsubashi Line runs 23 series, both
    /// fixed 6 cars with slim cab views; showcase and line names match in
    /// all three languages.
    func testTanimachiAndYotsubashiFormationsAndNames() throws {
        for spec in Self.specs {
            let formation = Map3DRealTrains.formation(system: "osakametro", id: spec.id, name: spec.lineChinese)
            XCTAssertEqual(formation.key, spec.key, spec.key)
            XCTAssertEqual(formation.cars, 6, spec.key)
            XCTAssertNil(formation.alternate, spec.key)
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: spec.key), .slim, spec.key)
            XCTAssertEqual(Map3DCabModels.variant(forModelKey: spec.key + "Far"), .slim, spec.key)

            let entry = try XCTUnwrap(Map3DShowcase.entry(spec.key), spec.key)
            XCTAssertEqual(entry.name(in: .english), spec.showcaseEnglish, spec.key)
            XCTAssertEqual(entry.name(in: .traditionalChinese), spec.showcaseChinese, spec.key)
            XCTAssertEqual(entry.name(in: .japanese), spec.showcaseJapanese, spec.key)
            XCTAssertEqual(RealLineStock.name(ofSet: spec.key, in: .english), spec.stockEnglish, spec.key)
            XCTAssertEqual(RealLineStock.name(ofSet: spec.key, in: .traditionalChinese), spec.stockChinese, spec.key)
            XCTAssertEqual(RealLineStock.name(ofSet: spec.key, in: .japanese), spec.stockJapanese, spec.key)
            XCTAssertEqual(Map3DTrainRegistry.trains.filter { $0.id == spec.key }.count, 1, spec.key)
        }
        XCTAssertNotEqual(Map3DOsakaMetro22.key, Map3DOsakaMetro23.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "osakametro", id: "M", name: "").key, Map3DOsakaMetro30000.key)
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
