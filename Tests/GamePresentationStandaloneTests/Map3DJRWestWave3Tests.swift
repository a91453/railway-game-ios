import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1442 (JRWEST-207-321-INTEGRATE): JR West's 321 series
/// (``Map3DJRWest321``) and 207 series refurbished (``Map3DJRWest207``),
/// the JR Takarazuka, Gakkentoshi and Tozai Lines' trains.
/// `Map3DTrainRegistryTests`, `Map3DModelPackLockTests` and
/// `Map3DTrainMaterialTests` check them with the rest; this file what is
/// theirs alone.
final class Map3DJRWestWave3Tests: XCTestCase {
    typealias Car = (name: String, model: Map3DModelPack.Model?, registration: Map3DTrainRegistration)

    /// Every car of the two trains, near and far.
    static func cars() -> [Car] {
        var cars: [Car] = []
        for far in [false, true] {
            let suffix = far ? "-far" : ""
            cars += Map3DJRWest321.Unit.allCases.map { ($0.rawValue + suffix, Map3DJRWest321.model($0, far: far), Map3DJRWest321.registration) }
            cars += Map3DJRWest207.Unit.allCases.map { ($0.rawValue + suffix, Map3DJRWest207.model($0, far: far), Map3DJRWest207.registration) }
        }
        return cars
    }

    /// Each car decodes at the real car's size, 20.00 m by 2.95 m, on the
    /// rail, within its registration's triangles; the wheels stand on the
    /// 1,067 mm gauge.
    func testEveryCarDecodesAtTheRealSize() throws {
        let cars = Self.cars()
        XCTAssertEqual(cars.count, 16)
        for car in cars {
            let model = try XCTUnwrap(car.model, car.name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, 2.95, accuracy: 0.02, "\(car.name) width")
            XCTAssertEqual(model.length, 20.0, accuracy: 0.02, "\(car.name) length")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, "\(car.name) on the rail")
            XCTAssertTrue((3.9...4.55).contains(model.maximum.z), "\(car.name): \(model.maximum.z) m tall")
            XCTAssertTrue(car.registration.triangles.contains(model.triangleCount), "\(car.name): \(model.triangleCount)")
            XCTAssertTrue(car.registration.length.contains(model.length), "\(car.name): \(model.length)")
            let wheels = model.vertices.filter { $0.z < 0.05 }.map { abs($0.y) }
            XCTAssertGreaterThan(wheels.max() ?? 0, 1.067 / 2, "\(car.name): wheels outside the rails' gauge")
            XCTAssertLessThan(wheels.max() ?? 0, 1.067 / 2 + 0.15, "\(car.name): wheels on the gauge")
            // Only the saloon's glass is lit at night: the cab's glass, the
            // same colour, stays plain.
            XCTAssertTrue(Map3DTrainMaterial.marksOwnGlass(model), car.name)
            XCTAssertTrue(model.vertices.contains { $0.color == Map3DTrainStyle.glass && $0.layer == Map3DVertex.plain },
                          "\(car.name): its dark cab glass and dividers")
        }
    }

    /// Decision 420: a far car has fewer than half its near car's
    /// triangles.
    func testTheFarCarsAreUnderHalf() throws {
        let cars = Self.cars()
        let near = Dictionary(uniqueKeysWithValues: cars.filter { !$0.name.hasSuffix("-far") }.map { ($0.name, $0.model) })
        for car in cars where car.name.hasSuffix("-far") {
            let far = try XCTUnwrap(car.model).triangleCount
            let whole = try XCTUnwrap(near[String(car.name.dropLast(4))] ?? nil).triangleCount
            XCTAssertLessThan(far * 2, whole, car.name)
        }
    }

    /// The model names of a fixed set's cars from the front, by its
    /// ``Map3DTrainSet/cycle`` (decision 541's ``cycleFromFront``).
    static func order(of cars: Map3DTrainSet.Cars, _ set: Map3DTrainSet) throws -> [Map3DModelPack.Model] {
        let between = try set.cycle.map { slot -> Map3DModelPack.Model in
            switch slot {
            case .middle: try XCTUnwrap(cars.middle)
            case .pantograph: try XCTUnwrap(cars.pantograph)
            case .centre: try XCTUnwrap(cars.centre)
            case .fourth: try XCTUnwrap(cars.fourth)
            case .fifth: try XCTUnwrap(cars.fifth)
            case .sixth: try XCTUnwrap(cars.sixth)
            }
        }
        return [cars.head] + between + [try XCTUnwrap(cars.tail)]
    }

    /// The two sets laid car by car from the front, near and far: the
    /// 321's pantographs on cars 2, 5 and 7, the 207's on cars 2, 4 and 7;
    /// the 207's car 4 turned round nose to nose with car 5.
    func testTheSetsAreTheRealFormations() throws {
        for far in [false, true] {
            let suffix = far ? "-far" : ""
            let sets: [(Map3DTrainSet, [String], [Int])] = [
                (.jrWest321(far: far), ["cab", "mid-panto", "mid", "mid", "mid-panto", "mid", "cab-panto"].map { "jr-west-321-" + $0 + suffix },
                 [2, 5, 7]),
                (.jrWest207(far: far), ["cab", "mid-panto", "mid", "cab-panto", "cab", "mid", "cab-panto"].map { "jr-west-207-" + $0 + suffix },
                 [2, 4, 7]),
            ]
            for (set, names, pantographs) in sets {
                XCTAssertTrue(set.cycleFromFront, set.key)
                XCTAssertEqual(set.fixedCars, 7, set.key)
                XCTAssertTrue(set.ownLengths, set.key)
                XCTAssertEqual(set.far, far ? nil : set.key + "Far")
                let cars = try Self.order(of: set.build(), set)
                XCTAssertEqual(cars.map(\.name), names, set.key)
                let raised = cars.indices.filter { cars[$0].maximum.z > 4.3 }.map { $0 + 1 }
                XCTAssertEqual(raised, pantographs, "\(set.key): the pantograph cars")
            }
            // The 207's car 4 is the four-car set's pantograph cab car
            // turned round, its cab at −x; car 5 the three-car set's cab
            // car, its cab at +x: nose to nose.
            let cars207 = Map3DTrainSet.jrWest207(far: far).build()
            let car4 = try XCTUnwrap(cars207.centre), car5 = try XCTUnwrap(cars207.fourth)
            let cabPantograph = try XCTUnwrap(Map3DJRWest207.model(.cabPantograph, far: far))
            XCTAssertEqual(car4.minimum.x, -cabPantograph.maximum.x, accuracy: 0.001, "car 4 turned")
            let lamps: Set<UInt32> = [Map3DTrainStyle.headlamp, Map3DPalette.lantern]
            XCTAssertTrue(car4.vertices.filter { lamps.contains($0.color) }.allSatisfy { $0.x < -9 }, "car 4's cab at the coupling")
            XCTAssertTrue(car5.vertices.filter { lamps.contains($0.color) }.allSatisfy { $0.x > 9 }, "car 5's cab at the coupling")
        }
    }

    /// Only the train's ends light their lamps: white at the front of car
    /// 1, red at the back of car 7; the 207's cars 4 and 5, where its two
    /// sets couple, keep every lamp dark, and no middle car has one lit.
    func testOnlyTheEndsAreLit() throws {
        for far in [false, true] {
            for set in [Map3DTrainSet.jrWest321(far: far), .jrWest207(far: far)] {
                let built = set.build()
                let headGlow = built.head.vertices.filter { $0.layer == Map3DVertex.glowing }
                XCTAssertFalse(headGlow.isEmpty, set.key)
                XCTAssertTrue(headGlow.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 9 }, "\(set.key): white at the front")
                let tailGlow = try XCTUnwrap(built.tail).vertices.filter { $0.layer == Map3DVertex.glowing }
                XCTAssertFalse(tailGlow.isEmpty, set.key)
                XCTAssertTrue(tailGlow.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -9 }, "\(set.key): red at the back")
                for car in try Self.order(of: built, set).dropFirst().dropLast() {
                    XCTAssertFalse(car.vertices.contains(where: \.glows), "\(set.key): \(car.name) lit")
                }
            }
            // The 207's inner cab cars have their lamps, unlit.
            let cars207 = Map3DTrainSet.jrWest207(far: far).build()
            for car in [try XCTUnwrap(cars207.centre), try XCTUnwrap(cars207.fourth)] {
                XCTAssertTrue(car.vertices.contains { $0.color == Map3DTrainStyle.headlamp }, car.name)
                XCTAssertTrue(car.vertices.contains { $0.color == Map3DPalette.lantern }, car.name)
                XCTAssertFalse(car.vertices.contains(where: \.glows), "\(car.name): dark where the sets couple")
            }
        }
    }

    /// The JR Takarazuka (G), Gakkentoshi (H) and Tozai (HZ) Lines run the
    /// 321, their odd-numbered trains the 207; the other JR West lines as
    /// they were.
    func testTheLinesRunThem() {
        for id in ["G", "H", "HZ"] {
            let formation = Map3DRealTrains.formation(system: "jrwest", id: id, name: "")
            XCTAssertEqual(formation.key, Map3DJRWest321.key, id)
            XCTAssertEqual(formation.cars, 7, id)
            XCTAssertEqual(formation.alternate, Map3DJRWest207.key, id)
        }
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "A", name: "").key, Map3DJRWest223.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "R", name: "").key, Map3DJRWest223.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "S", name: "").key, Map3DJRWest223.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "O", name: "").key, Map3DJRWest323.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "HRK", name: "").key, Map3DJRWest281.key)
    }

    /// Each set's name in all three languages, and its showcase row's.
    func testTheirNames() {
        let names: [(String, String, String, String)] = [
            (Map3DJRWest321.key, "Series 321", "321 系", "321系"),
            (Map3DJRWest207.key, "Series 207 refurbished", "207 系體質改善車", "207系体質改善車"),
        ]
        for (key, english, chinese, japanese) in names {
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .english), english)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .traditionalChinese), chinese)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .japanese), japanese)
        }
        let rows: [(String, String, Int)] = [
            (Map3DJRWest321.key, "JR西日本 321系", 7), (Map3DJRWest207.key, "JR西日本 207系体質改善車", 7),
        ]
        for (key, japanese, cars) in rows {
            let entry = Map3DShowcase.entry(key)
            XCTAssertEqual(entry?.name(in: .japanese), japanese)
            XCTAssertEqual(entry?.category, .japan)
            XCTAssertEqual(entry?.defaultCars, cars)
            XCTAssertEqual(entry?.fewestCars, cars)
            XCTAssertEqual(entry?.gauge, 1.067)
        }
        XCTAssertTrue(Map3DTrainRegistry.trains.contains { $0.id == Map3DJRWest321.key })
        XCTAssertTrue(Map3DTrainRegistry.trains.contains { $0.id == Map3DJRWest207.key })
    }
}
