import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1440 (KANSAI-WAVE3-OSAKA-METRO-400-66): the Chuo Line's
/// ``Map3DOsakaMetro400`` and the Sakaisuji Line's refurbished
/// ``Map3DOsakaMetro66``. `Map3DTrainRegistryTests`,
/// `Map3DModelPackLockTests` and `Map3DTrainOwnGlassTests` check them with
/// the rest; this file what is theirs alone, as `Map3DKansaiModelsTests`
/// does for the earlier Kansai trains.
final class Map3DOsakaMetroWave3Tests: XCTestCase {
    typealias Car = (name: String, model: Map3DModelPack.Model?, registration: Map3DTrainRegistration, width: Float,
                     length: Float, height: Float)

    /// Every car of the two trains, near and far, with the studio's
    /// measured width, length over the couplers and highest point.
    static func cars() -> [Car] {
        var cars: [Car] = []
        for far in [false, true] {
            let suffix = far ? "-far" : ""
            cars += Map3DOsakaMetro400.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DOsakaMetro400.model($0, far: far), Map3DOsakaMetro400.registration, 2.80,
                 $0 == .cab ? 18.90 : 18.70, 3.90)
            }
            cars += Map3DOsakaMetro66.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DOsakaMetro66.model($0, far: far), Map3DOsakaMetro66.registration,
                 $0 == .cab ? 2.84 : 2.82, 18.90, $0 == .middlePantograph ? 4.50 : 3.92)
            }
        }
        return cars
    }

    /// Each car decodes at the real car's width, length and height, on the
    /// rail, within its registration's triangles; the wheels straddle the
    /// 1,435 mm gauge's rail heads.
    func testEveryCarDecodesAtTheRealSize() throws {
        let cars = Self.cars()
        XCTAssertEqual(cars.count, 10)
        let gauge: Float = 1.435
        for car in cars {
            let model = try XCTUnwrap(car.model, car.name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, car.width, accuracy: 0.01, "\(car.name) width")
            XCTAssertEqual(model.length, car.length, accuracy: 0.01, "\(car.name) length")
            XCTAssertEqual(model.maximum.z, car.height, accuracy: 0.01, "\(car.name) height")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, "\(car.name) on the rail")
            XCTAssertTrue(car.registration.triangles.contains(model.triangleCount), "\(car.name): \(model.triangleCount)")
            XCTAssertTrue(car.registration.length.contains(model.length), "\(car.name): \(model.length)")
            let wheels = model.vertices.filter { $0.z < 0.05 }.map { abs($0.y) }
            XCTAssertLessThan(wheels.min() ?? .infinity, gauge / 2, "\(car.name): a tread inside the rail head")
            XCTAssertGreaterThan(wheels.max() ?? 0, gauge / 2, "\(car.name): a tread outside the rail head")
            XCTAssertLessThan(wheels.max() ?? 0, gauge / 2 + 0.2, "\(car.name): wheels on the gauge")
        }
    }

    /// The triangles the studio delivered, none dropped as degenerate.
    func testTheStudiosTriangles() throws {
        let expected: [String: Int] = [
            "osaka-metro-400-cab": 3_888, "osaka-metro-400-cab-far": 1_908,
            "osaka-metro-400-mid": 3_212, "osaka-metro-400-mid-far": 1_420,
            "osaka-metro-66-cab": 4_478, "osaka-metro-66-cab-far": 1_918,
            "osaka-metro-66-mid": 3_744, "osaka-metro-66-mid-far": 1_432,
            "osaka-metro-66-mid-panto": 4_200, "osaka-metro-66-mid-panto-far": 1_744,
        ]
        for car in Self.cars() {
            XCTAssertEqual(try XCTUnwrap(car.model, car.name).triangleCount, expected[car.name], car.name)
        }
    }

    /// Decision 420: a far car has fewer than half its near car's
    /// triangles, and the same outline.
    func testTheFarCarsAreLighter() throws {
        let cars = Self.cars()
        let near = Dictionary(uniqueKeysWithValues: cars.filter { !$0.name.hasSuffix("-far") }.map { ($0.name, $0.model) })
        for car in cars where car.name.hasSuffix("-far") {
            let far = try XCTUnwrap(car.model)
            let whole = try XCTUnwrap(near[String(car.name.dropLast(4))] ?? nil)
            XCTAssertLessThan(far.triangleCount * 2, whole.triangleCount, car.name)
            XCTAssertEqual(far.length, whole.length, accuracy: 0.01, car.name)
            XCTAssertEqual(far.maximum.z, whole.maximum.z, accuracy: 0.01, car.name)
        }
    }

    /// Only the passenger glass marks itself glass: the cab's glass stays
    /// dark, and every car has some.
    func testOnlyThePassengerGlassIsGlass() throws {
        for car in Self.cars() {
            let model = try XCTUnwrap(car.model, car.name)
            let glass = model.vertices.filter { $0.layer == Map3DVertex.trainGlass }
            XCTAssertFalse(glass.isEmpty, car.name)
            XCTAssertTrue(glass.allSatisfy { $0.color == Map3DTrainStyle.glass }, car.name)
        }
    }

    /// The two sets: fixed formations, the cab leading with its white
    /// lamps lit and the cab turned round at the back with its red ones;
    /// the 400's six cars with no pantograph (third rail), the 66's eight
    /// with its pantograph cars second and seventh.
    func testTheSetsAreTheRealFormations() throws {
        let sets: [(Map3DTrainSet, Int, Set<Int>)] = [(.osakaMetro400(), 6, []), (.osakaMetro66(), 8, [1, 6])]
        for (set, count, pantographs) in sets {
            XCTAssertEqual(set.fixedCars, count, set.key)
            XCTAssertEqual(set.pantographCars, pantographs, set.key)
            XCTAssertTrue(set.centreCars.isEmpty, set.key)
            XCTAssertEqual(set.far, set.key + "Far")
            let cars = set.build()
            XCTAssertNotNil(cars.middle, set.key)
            let tail = try XCTUnwrap(cars.tail, set.key)
            XCTAssertEqual(tail.name, cars.head.name, "\(set.key): the same cab car at each end")
            XCTAssertEqual(tail.minimum.x, -cars.head.maximum.x, accuracy: 0.001, "\(set.key): the tail turned round")
            let headGlow = cars.head.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(headGlow.isEmpty, set.key)
            XCTAssertTrue(headGlow.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 8 }, "\(set.key): white at the front")
            let tailGlow = tail.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(tailGlow.isEmpty, set.key)
            XCTAssertTrue(tailGlow.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -8 }, "\(set.key): red at the back")
        }
        // The 400 on the third rail: nothing above its roof's air
        // conditioners. The 66's pantograph cars, their pantographs up,
        // above its cab car's roof.
        let chuo = Map3DTrainSet.osakaMetro400().build()
        XCTAssertNil(chuo.pantograph)
        XCTAssertEqual(try XCTUnwrap(chuo.middle).maximum.z, 3.90, accuracy: 0.01)
        let sakaisuji = Map3DTrainSet.osakaMetro66().build()
        let pantograph = try XCTUnwrap(sakaisuji.pantograph)
        XCTAssertEqual(pantograph.name, Map3DOsakaMetro66.Unit.middlePantograph.rawValue)
        XCTAssertGreaterThan(pantograph.maximum.z, sakaisuji.head.maximum.z + 0.5)
        XCTAssertEqual(try XCTUnwrap(sakaisuji.middle).name, Map3DOsakaMetro66.Unit.middle.rawValue)
        // The far sets draw the far cars.
        XCTAssertEqual(Map3DTrainSet.osakaMetro400(far: true).build().head.name, "osaka-metro-400-cab-far")
        XCTAssertEqual(Map3DTrainSet.osakaMetro66(far: true).build().pantograph?.name, "osaka-metro-66-mid-panto-far")
    }

    /// Their showcase rows: Japan's, fixed, the standard gauge.
    func testTheirShowcaseRows() throws {
        for (key, cars, japanese) in [(Map3DOsakaMetro400.key, 6, "Osaka Metro 400系"), (Map3DOsakaMetro66.key, 8, "Osaka Metro 66系")] {
            let entry = try XCTUnwrap(Map3DShowcase.entry(key), key)
            XCTAssertEqual(entry.category, .japan, key)
            XCTAssertEqual(entry.defaultCars, cars, key)
            XCTAssertEqual(entry.fewestCars, cars, "\(key): a fixed formation")
            XCTAssertEqual(entry.mostCars, cars, key)
            XCTAssertEqual(entry.gauge, 1.435, key)
            XCTAssertEqual(entry.name(in: .japanese), japanese, key)
        }
        XCTAssertEqual(Map3DShowcase.entry(Map3DOsakaMetro400.key)?.name(in: .english), "Osaka Metro 400 series")
        XCTAssertEqual(Map3DShowcase.entry(Map3DOsakaMetro66.key)?.name(in: .traditionalChinese), "大阪地鐵 66 系")
    }

    /// The Chuo Line runs the 400, the Sakaisuji Line the 66, the Midosuji
    /// Line the 30000 as before; another Osaka Metro line none of them.
    func testTheOsakaMetroLinesRunThem() {
        XCTAssertEqual(Map3DRealTrains.formation(system: "osakametro", id: "C", name: "中央線").key, Map3DOsakaMetro400.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "osakametro", id: "C", name: "").cars, 6)
        XCTAssertEqual(Map3DRealTrains.formation(system: "osakametro", id: "K", name: "堺筋線").key, Map3DOsakaMetro66.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "osakametro", id: "K", name: "").cars, 8)
        XCTAssertEqual(Map3DRealTrains.formation(system: "osakametro", id: "M", name: "御堂筋線").key, Map3DOsakaMetro30000.key)
        XCTAssertNotEqual(Map3DRealTrains.formation(system: "osakametro", id: "T", name: "谷町線").key, Map3DOsakaMetro400.key)
        XCTAssertNotEqual(Map3DRealTrains.formation(system: "osakametro", id: "T", name: "谷町線").key, Map3DOsakaMetro66.key)
    }

    /// Each set's name in all three languages (``RealLineStock``).
    func testTheirNames() {
        let names: [(String, String, String, String)] = [
            (Map3DOsakaMetro400.key, "Series 400", "400 系", "400系"),
            (Map3DOsakaMetro66.key, "Series 66", "66 系", "66系"),
        ]
        for (key, english, chinese, japanese) in names {
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .english), english)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .traditionalChinese), chinese)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .japanese), japanese)
        }
    }
}
