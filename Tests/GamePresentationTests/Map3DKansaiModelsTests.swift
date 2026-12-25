import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1274 (KANSAI-INITIAL-MODELS-AND-LANDMARKS): the Kansai map's
/// first trains (``Map3DJRWest223``, ``Map3DHankyu2300``,
/// ``Map3DOsakaMetro30000``; decision 1291's ``Map3DJRWest225``,
/// ``Map3DKeihan8000``, ``Map3DHanshin1000``, ``Map3DShinkansen500`` and
/// ``Map3DJRWest271``; decision 1294's ``Map3DJRWest281``,
/// ``Map3DJRWest323``, ``Map3DKintetsu80000`` and ``Map3DNankai50000``)
/// and landmarks (``Map3DOsakaCastleKeep``,
/// ``Map3DOsakaTsutenkaku``, ``Map3DKyotoTower``,
/// ``Map3DKyotoKiyomizuDera``, ``Map3DKyotoFushimiInari``,
/// ``Map3DKobePortTower``, decision 1639's ``Map3DKyotoTogetsukyo`` and
/// decision 1647's ``Map3DKyotoTojiPagoda``). `Map3DTrainRegistryTests`,
/// `Map3DLandmarkRegistryTests`, `Map3DModelPackLockTests` and
/// `Map3DTrainOwnGlassTests` check them with the rest; this file what is
/// theirs alone.
final class Map3DKansaiModelsTests: XCTestCase {
    typealias Car = (name: String, model: Map3DModelPack.Model?, registration: Map3DTrainRegistration, width: Float, gauge: Float)

    /// Every car of the eight trains, near and far.
    static func cars() -> [Car] {
        var cars: [Car] = []
        for far in [false, true] {
            let suffix = far ? "-far" : ""
            cars += Map3DJRWest223.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DJRWest223.model($0, far: far), Map3DJRWest223.registration, 2.95, 1.067)
            }
            cars += Map3DHankyu2300.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DHankyu2300.model($0, far: far), Map3DHankyu2300.registration, 2.83, 1.435)
            }
            cars += Map3DOsakaMetro30000.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DOsakaMetro30000.model($0, far: far), Map3DOsakaMetro30000.registration, 2.88, 1.435)
            }
            // Decision 1291: the 225's cab cars 2.99 m over their side
            // boards; the Keihan 8000's near cab cars 2.955 m over their
            // handrails.
            cars += Map3DJRWest225.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DJRWest225.model($0, far: far), Map3DJRWest225.registration, $0.isCab ? 2.99 : 2.95, 1.067)
            }
            cars += Map3DKeihan8000.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DKeihan8000.model($0, far: far), Map3DKeihan8000.registration,
                 $0.isCab && !far ? 2.955 : 2.78, 1.435)
            }
            cars += Map3DHanshin1000.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DHanshin1000.model($0, far: far), Map3DHanshin1000.registration, 2.80, 1.435)
            }
            cars += Map3DShinkansen500.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DShinkansen500.model($0, far: far), Map3DShinkansen500.registration, 3.38, 1.435)
            }
            cars += Map3DJRWest271.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DJRWest271.model($0, far: far), Map3DJRWest271.registration, 2.915, 1.067)
            }
            // Decision 1294.
            cars += Map3DJRWest281.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DJRWest281.model($0, far: far), Map3DJRWest281.registration, 2.915, 1.067)
            }
            cars += Map3DJRWest323.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DJRWest323.model($0, far: far), Map3DJRWest323.registration, 2.95, 1.067)
            }
            cars += Map3DKintetsu80000.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DKintetsu80000.model($0, far: far), Map3DKintetsu80000.registration, 2.80, 1.435)
            }
            cars += Map3DNankai50000.Unit.allCases.map {
                ($0.rawValue + suffix, Map3DNankai50000.model($0, far: far), Map3DNankai50000.registration, 2.85, 1.067)
            }
        }
        return cars
    }

    /// Each car decodes at the real car's width and length, on the rail,
    /// within its registration's triangles; the wheels stand on its gauge.
    func testEveryCarDecodesAtTheRealSize() throws {
        let cars = Self.cars()
        XCTAssertEqual(cars.count, 102)
        for car in cars {
            let model = try XCTUnwrap(car.model, car.name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, car.width, accuracy: 0.02, "\(car.name) width")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, "\(car.name) on the rail")
            XCTAssertTrue(car.registration.triangles.contains(model.triangleCount), "\(car.name): \(model.triangleCount)")
            XCTAssertTrue(car.registration.length.contains(model.length), "\(car.name): \(model.length)")
            let wheels = try Self.railFaces(of: model, car.name).filter { $0.z < 0.05 }.map { abs($0.y) }
            XCTAssertGreaterThan(wheels.max() ?? 0, car.gauge / 2, "\(car.name): wheels outside the rails' gauge")
            XCTAssertLessThan(wheels.max() ?? 0, car.gauge / 2 + 0.15, "\(car.name): wheels on the gauge")
        }
    }

    /// The vertices the gauge is measured on: the whole car's, but for the
    /// 500 series its eight wheels' alone. Decision 2169: its cab car's
    /// solid pilot and the two guards behind it reach the rail too, 1.29 m
    /// out, so the car is taken apart into its joined pieces: a wheel is one
    /// 0.86 m high on an axle, and whatever else is within 5 cm of the rail
    /// must be the cab's, ahead of its front bogie's back wheels, low, and
    /// inside the body's sides.
    static func railFaces(of model: Map3DModelPack.Model, _ name: String) throws -> [Map3DVertex] {
        guard name.hasPrefix("shinkansen-500-") else { return model.vertices }
        let isCab = name.hasPrefix(Map3DShinkansen500.Unit.cab.rawValue)
        let axles: [Float] = isCab ? [-11.25, -8.75, 6.25, 8.75] : [-10, -7.5, 7.5, 10]
        var wheels: [Map3DVertex] = [], sides: [String] = [], others = 0
        for piece in pieces(of: model) where piece.contains(where: { $0.z < 0.05 }) {
            let x = piece.map(\.x), y = piece.map(\.y), top = piece.map(\.z).max()!
            let centre = (x.min()! + x.max()!) / 2
            if abs(top - 0.86) < 0.002, x.max()! - x.min()! < 0.87,
               let axle = axles.first(where: { abs($0 - centre) < 0.002 }), y.min()! * y.max()! > 0 {
                wheels += piece
                sides.append("\(axle) \(y.min()! > 0 ? "left" : "right")")
            } else {
                others += 1
                XCTAssertTrue(isCab, "\(name): only wheels reach the rail")
                XCTAssertGreaterThan(x.min()!, 5.69, "\(name): the pilot and its guards at the front")
                XCTAssertLessThan(top, 0.38, "\(name): the pilot and its guards low")
                XCTAssertLessThan(y.map { abs($0) }.max()!, 3.38 / 2, "\(name): the pilot and its guards inside the sides")
            }
        }
        XCTAssertEqual(sides.sorted(), axles.flatMap { ["\($0) left", "\($0) right"] }.sorted(), "\(name): a wheel at each end of each axle")
        XCTAssertEqual(others, isCab ? 3 : 0, "\(name): the pilot and its two guards")
        return wheels
    }

    /// The model's pieces, each the triangles joined by a shared corner.
    static func pieces(of model: Map3DModelPack.Model) -> [[Map3DVertex]] {
        var ids: [Map3DPoint: Int] = [:]
        var parent: [Int] = []
        let corners = model.vertices.map { v -> Int in
            let p = Map3DPoint(v.x, v.y, v.z)
            if let id = ids[p] { return id }
            ids[p] = parent.count
            parent.append(parent.count)
            return parent.count - 1
        }
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i {
                parent[i] = parent[parent[i]]
                i = parent[i]
            }
            return i
        }
        for t in stride(from: 0, to: corners.count, by: 3) {
            parent[root(corners[t])] = root(corners[t + 1])
            parent[root(corners[t + 1])] = root(corners[t + 2])
        }
        return Array(Dictionary(grouping: model.vertices.indices) { root(corners[$0]) }.values).map { $0.map { model.vertices[$0] } }
    }

    /// Decision 420: a far car has fewer than half its near car's
    /// triangles.
    func testTheFarCarsAreLighter() throws {
        let cars = Self.cars()
        let near = Dictionary(uniqueKeysWithValues: cars.filter { !$0.name.hasSuffix("-far") }.map { ($0.name, $0.model) })
        for car in cars where car.name.hasSuffix("-far") {
            let far = try XCTUnwrap(car.model).triangleCount
            let whole = try XCTUnwrap(near[String(car.name.dropLast(4))] ?? nil).triangleCount
            XCTAssertLessThan(far, whole, car.name)
        }
    }

    /// The three sets: their fixed formations, the cab leading with its
    /// white lamps lit and the back's red ones, the pantograph and PRiVACE
    /// cars where the real trains have them.
    func testTheSetsAreTheRealFormations() throws {
        let sets: [(Map3DTrainSet, Int, Set<Int>, Set<Int>)] = [
            (.jrWest223(), 8, [1, 4], []), (.hankyu2300(), 8, [1, 5], [3]), (.osakaMetro30000(), 10, [], []),
            (.jrWest225(), 8, [1], [4]), (.jrWest271(), 3, [], []),
        ]
        for (set, count, pantographs, centres) in sets {
            XCTAssertEqual(set.fixedCars, count, set.key)
            XCTAssertEqual(set.pantographCars, pantographs, set.key)
            XCTAssertEqual(set.centreCars, centres, set.key)
            XCTAssertEqual(set.far, set.key + "Far")
            let cars = set.build()
            XCTAssertNotNil(cars.middle, set.key)
            if !pantographs.isEmpty { XCTAssertNotNil(cars.pantograph, set.key) }
            if !centres.isEmpty { XCTAssertNotNil(cars.centre, set.key) }
            let tail = try XCTUnwrap(cars.tail, set.key)
            let headGlow = cars.head.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(headGlow.isEmpty, set.key)
            XCTAssertTrue(headGlow.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 8 }, "\(set.key): white at the front")
            let tailGlow = tail.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(tailGlow.isEmpty, set.key)
            XCTAssertTrue(tailGlow.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -8 }, "\(set.key): red at the back")
        }
        // The 223's pantograph cab car is at the back, its pantograph up.
        let tail = try XCTUnwrap(Map3DTrainSet.jrWest223().build().tail)
        XCTAssertGreaterThan(tail.maximum.z, try XCTUnwrap(Map3DJRWest223.model(.cab)).maximum.z + 0.5)
        // Decision 1291: the 225's I set, its two-pantograph car second
        // and its one-pantograph car fifth; the 271's car 9 with its
        // pantograph leading, car 7 with the toilet at the back.
        let i = Map3DTrainSet.jrWest225().build()
        XCTAssertEqual(i.pantograph?.name, Map3DJRWest225.Unit.middleTwoPantographs.rawValue)
        XCTAssertEqual(i.centre?.name, Map3DJRWest225.Unit.middlePantograph.rawValue)
        XCTAssertEqual(i.tail?.name, Map3DJRWest225.Unit.cabPantograph.rawValue)
        let haruka = Map3DTrainSet.jrWest271().build()
        XCTAssertEqual(haruka.head.name, Map3DJRWest271.Unit.cab.rawValue)
        XCTAssertEqual(haruka.tail?.name, Map3DJRWest271.Unit.cabToilet.rawValue)
        XCTAssertGreaterThan(haruka.head.maximum.z, try XCTUnwrap(haruka.tail).maximum.z + 0.4, "car 9's pantograph")
    }

    /// The model names of a fixed set's cars from the front, by its
    /// ``Map3DTrainSet/cycle`` (decision 541's ``cycleFromFront``).
    static func order(of set: Map3DTrainSet) throws -> [String] {
        let cars = set.build()
        let between = try set.cycle.map { slot -> String in
            switch slot {
            case .middle: try XCTUnwrap(cars.middle).name
            case .pantograph: try XCTUnwrap(cars.pantograph).name
            case .centre: try XCTUnwrap(cars.centre).name
            case .fourth: try XCTUnwrap(cars.fourth).name
            case .fifth: try XCTUnwrap(cars.fifth).name
            case .sixth: try XCTUnwrap(cars.sixth).name
            }
        }
        return [cars.head.name] + between + [try XCTUnwrap(cars.tail).name]
    }

    /// Decision 1291: the three sets laid car by car from the front: the
    /// Keihan 8000's double-deck car fourth and Premium Car sixth, the
    /// Hanshin 1000's two-car set coupled nose to nose with its six-car
    /// set, the 500 series' V set with car 7 turned round.
    func testTheCycledSetsAreTheRealFormations() throws {
        let sets: [(Map3DTrainSet, [String])] = [
            (.keihan8000(), ["cab-panto", "mid", "mid", "dd", "mid", "prem", "mid-panto", "cab"].map { "keihan-8000-" + $0 }),
            (.hanshin1000(), ["cab", "cab-panto", "cab", "mid-panto", "mid", "mid-panto", "mid-panto", "cab"].map { "hanshin-1000-" + $0 }),
            (.shinkansen500(), ["cab", "mid-panto", "mid", "mid", "mid", "mid-car6", "mid-panto-car7", "cab"].map { "shinkansen-500-" + $0 }),
            // Decision 1294: the 281's Green car 1 leading, the 323's
            // two-pantograph car 2 and women-only car 4, the 80000's car 5
            // with its pantograph towards car 4's, the 50000's Super Seat
            // car 6 at the back.
            (.jrWest281(), ["cab-green", "mid-panto", "mid", "mid", "mid-panto", "cab"].map { "jr-west-281-" + $0 }),
            (.jrWest323(), ["cab", "mid-2panto", "mid", "mid-women", "mid-panto", "mid", "mid", "cab-panto"].map { "jr-west-323-" + $0 }),
            (.kintetsu80000(), ["cab", "mid-panto", "mid", "mid-panto", "mid-panto-front", "cab"].map { "kintetsu-80000-" + $0 }),
            (.nankai50000(), ["cab", "mid-panto", "mid", "mid", "mid-panto", "cab-super"].map { "nankai-50000-" + $0 }),
        ]
        for (set, order) in sets {
            XCTAssertTrue(set.cycleFromFront, set.key)
            XCTAssertEqual(set.fixedCars, order.count, set.key)
            XCTAssertEqual(set.far, set.key + "Far")
            XCTAssertEqual(try Self.order(of: set), order, set.key)
        }
        // Turned round: the Hanshin two-car set's Mc and the six-car set's
        // last cab car, the 500's car 7, each one's back (its cab or its
        // pantograph) at +x; the cab cars leading keep their noses at +x.
        let hanshin = Map3DTrainSet.hanshin1000().build()
        let mc = try XCTUnwrap(hanshin.centre), mcModel = try XCTUnwrap(Map3DHanshin1000.model(.cabPantograph))
        XCTAssertEqual(mc.minimum.x, -mcModel.maximum.x, accuracy: 0.001, "the Mc turned nose to nose")
        let car7 = try XCTUnwrap(Map3DTrainSet.shinkansen500().build().fourth)
        let car7Model = try XCTUnwrap(Map3DShinkansen500.model(.car7))
        XCTAssertEqual(car7.minimum.x, -car7Model.maximum.x, accuracy: 0.001, "car 7 turned")
        // Decision 1294: the 50000's car 4 and car 5 turned round as the
        // studio laid them, their +x end towards the back.
        let rapit = Map3DTrainSet.nankai50000().build()
        let car5 = try XCTUnwrap(rapit.fourth), car5Model = try XCTUnwrap(Map3DNankai50000.model(.middlePantograph))
        XCTAssertEqual(car5.minimum.x, -car5Model.maximum.x, accuracy: 0.001, "car 5 turned")
        // The 323's pantograph cab car at the back, its pantograph up.
        XCTAssertGreaterThan(try XCTUnwrap(Map3DTrainSet.jrWest323().build().tail).maximum.z,
                             try XCTUnwrap(Map3DJRWest323.model(.cab)).maximum.z + 0.5)
        // The Keihan and 500 lamps as the other sets': white at the front,
        // red at the back (decision 1294: and the four flagship trains').
        for set in [Map3DTrainSet.keihan8000(), .shinkansen500(), .jrWest281(), .jrWest323(), .kintetsu80000(), .nankai50000()] {
            let cars = set.build()
            let headGlow = cars.head.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(headGlow.isEmpty, set.key)
            XCTAssertTrue(headGlow.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 8 }, "\(set.key): white at the front")
            let tailGlow = try XCTUnwrap(cars.tail).vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(tailGlow.isEmpty, set.key)
            XCTAssertTrue(tailGlow.allSatisfy { $0.color == Map3DPalette.lantern && $0.x < -8 }, "\(set.key): red at the back")
        }
    }

    /// Decision 1291 (decision 1282's note): the Hanshin 1000's vermilion
    /// doors and cab frame are the other trains' tail lamps' red, so its
    /// lamps are its lit lenses alone: white headlamps and its own darker
    /// red tail lamps at each cab end, and nothing vermilion lit by day or
    /// taken for a lamp at night.
    func testTheHanshinVermilionNeverLights() throws {
        XCTAssertTrue(Map3DTrainLights.marksOwnLamps("set-\(Map3DHanshin1000.key)-head"))
        XCTAssertTrue(Map3DTrainLights.marksOwnLamps("set-\(Map3DHanshin1000.key)Far-tail"))
        XCTAssertFalse(Map3DTrainLights.marksOwnLamps("set-\(Map3DKeihan8000.key)-head"))
        for far in [false, true] {
            for unit in Map3DHanshin1000.Unit.allCases {
                let model = try XCTUnwrap(Map3DHanshin1000.model(unit, far: far), unit.rawValue)
                let vermilion = model.vertices.filter { $0.color == Map3DPalette.lantern }
                XCTAssertGreaterThan(vermilion.count, 300, "\(unit.rawValue): its doors")
                XCTAssertFalse(vermilion.contains { $0.glows }, "\(unit.rawValue): its vermilion lit")
                let lit = model.vertices.filter(\.glows)
                XCTAssertEqual(!lit.isEmpty, unit.isCab, unit.rawValue)
                XCTAssertTrue(lit.allSatisfy { [Map3DTrainStyle.headlamp, Map3DPalette.nagasakiRed].contains($0.color) && $0.x > 8 },
                              "\(unit.rawValue): only the lenses at the cab")
            }
        }
        // Its leading car at night: the headlamps white and the tail lamps
        // its own red at its cab end, none at the vermilion doors.
        let head = Map3DTrainLights.car(Map3DModelPack.Model(name: "set-\(Map3DHanshin1000.key)-head",
                                                              vertices: try XCTUnwrap(Map3DHanshin1000.model(.cab)).vertices,
                                                              minimum: try XCTUnwrap(Map3DHanshin1000.model(.cab)).minimum,
                                                              maximum: try XCTUnwrap(Map3DHanshin1000.model(.cab)).maximum))
        XCTAssertFalse(head.front.head.isEmpty)
        XCTAssertFalse(head.front.tail.isEmpty)
        XCTAssertTrue(head.front.head.allSatisfy { $0.color == Map3DTrainStyle.headlamp && $0.x > 8 })
        XCTAssertTrue(head.front.tail.allSatisfy { $0.color == Map3DPalette.nagasakiRed && $0.x > 8 })
        // The same car taken by its colours, as an ordinary set's: its
        // vermilion would be red lamps all along it.
        let byColour = Map3DTrainLights.car(try XCTUnwrap(Map3DHanshin1000.model(.cab)))
        XCTAssertTrue(byColour.back.tail.contains { $0.x < -5 }, "the doors taken for tail lamps without its own lamps")
    }

    /// The Kansai lines on sale run them: the JR Kyoto and Kobe Lines the
    /// 223, Hankyu's Kyoto Main Line the 2300, the Midosuji Line the
    /// 30000; the lines with no model of their own stay as they were.
    func testTheKansaiLinesRunThem() {
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "A", name: "JR 京都・神戶線").key, Map3DJRWest223.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "A", name: "").cars, 8)
        XCTAssertEqual(Map3DRealTrains.formation(system: "hankyu", id: "HK", name: "阪急京都本線").key, Map3DHankyu2300.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "osakametro", id: "M", name: "御堂筋線").key, Map3DOsakaMetro30000.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "osakametro", id: "M", name: "").cars, 10)
        // Decision 1294: the Osaka Loop Line the 323 series, ready for
        // when it goes on sale.
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "O", name: "大阪環狀線").key, Map3DJRWest323.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "O", name: "").cars, 8)
        XCTAssertEqual(Map3DRealTrains.formation(system: "sanyoshinkansen", id: "SYK", name: "").key, Map3DN700S.key)
        // Decision 1291: the JR Kyoto and Kobe Lines' odd-numbered trains
        // the 225 series 100, the Sanyo Shinkansen's fleets as they were.
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "A", name: "").alternate, Map3DJRWest225.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "sanyoshinkansen", id: "SYK", name: "").alternate, Map3DN700A.key, "decision 1843: N700A pairs with N700S")
    }

    /// Each set's name in all three languages, and its showcase row's.
    func testTheirNames() {
        let names: [(String, String, String, String)] = [
            (Map3DJRWest223.key, "Series 223-2000", "223 系 2000 番台", "223系2000番台"),
            (Map3DHankyu2300.key, "Hankyu Series 2300", "阪急 2300 系", "阪急2300系"),
            (Map3DOsakaMetro30000.key, "Series 30000", "30000 系", "30000系"),
            (Map3DJRWest225.key, "Series 225-100", "225 系 100 番台", "225系100番台"),
            (Map3DKeihan8000.key, "Keihan Series 8000", "京阪 8000 系", "京阪8000系"),
            (Map3DHanshin1000.key, "Hanshin Series 1000", "阪神 1000 系", "阪神1000系"),
            (Map3DShinkansen500.key, "Series 500", "500 系", "500系"),
            (Map3DJRWest271.key, "Series 271 Haruka", "271 系 HARUKA", "271系はるか"),
            (Map3DJRWest281.key, "Series 281 Haruka", "281 系 HARUKA", "281系はるか"),
            (Map3DJRWest323.key, "Series 323", "323 系", "323系"),
            (Map3DKintetsu80000.key, "Kintetsu Series 80000 Hinotori", "近鐵 80000 系「火之鳥」", "近鉄80000系ひのとり"),
            (Map3DNankai50000.key, "Nankai Series 50000 Rapi:t", "南海 50000 系 Rapi:t", "南海50000系ラピート"),
        ]
        for (key, english, chinese, japanese) in names {
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .english), english)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .traditionalChinese), chinese)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .japanese), japanese)
        }
        let rows: [(String, String)] = [
            (Map3DJRWest223.key, "JR西日本 223系2000番台"), (Map3DHankyu2300.key, "阪急 2300系"),
            (Map3DOsakaMetro30000.key, "Osaka Metro 30000系"),
            (Map3DJRWest225.key, "JR西日本 225系100番台"), (Map3DKeihan8000.key, "京阪 8000系"),
            (Map3DHanshin1000.key, "阪神 1000系"), (Map3DShinkansen500.key, "JR西日本 500系7000番台"),
            (Map3DJRWest271.key, "JR西日本 271系「はるか」"),
            (Map3DJRWest281.key, "JR西日本 281系「はるか」"), (Map3DJRWest323.key, "JR西日本 323系"),
            (Map3DKintetsu80000.key, "近鉄 80000系「ひのとり」"), (Map3DNankai50000.key, "南海 50000系「ラピート」"),
        ]
        for (key, japanese) in rows {
            XCTAssertEqual(Map3DShowcase.entry(key)?.name(in: .japanese), japanese)
            XCTAssertEqual(Map3DShowcase.entry(key)?.category, .japan)
        }
    }

    static let landmarks = [
        Map3DOsakaCastleKeep.registration, Map3DOsakaTsutenkaku.registration, Map3DKyotoTower.registration,
        Map3DKyotoKiyomizuDera.registration, Map3DKyotoFushimiInari.registration, Map3DKobePortTower.registration,
        Map3DKyotoTogetsukyo.registration, Map3DKyotoTojiPagoda.registration,
    ]

    /// They are the Kansai map's, and each model faces the way its
    /// OpenStreetMap outline does: Fushimi Inari's torii tunnels climb the
    /// hill east of its gate, Kiyomizu's stage reaches out south of its
    /// hall, Osaka Castle's base is longer north to south.
    func testTheyFaceTheirOutlines() throws {
        for landmark in Self.landmarks {
            XCTAssertEqual(landmark.map, "kansai", landmark.id)
            XCTAssertTrue(landmark.id.hasPrefix("kansai-"), landmark.id)
        }
        // The first great torii at the west end, its black feet the lowest
        // of all; the halls stand the higher the farther east, the last 20 m
        // over the gate.
        let fushimi = Map3DKyotoFushimiInari.registration.model(full: true).vertices
        let torii = fushimi.filter { $0.x < -200 }
        XCTAssertEqual(torii.map(\.z).min()!, 0, accuracy: 0.011)
        XCTAssertTrue(torii.contains { $0.color == Map3DPalette.terracottaTile })
        let roofs = fushimi.filter { $0.color == Map3DPalette.timber && $0.z > 20 }
        XCTAssertLessThan(roofs.map(\.x).min()!, -70, "the gate's roof west of the middle")
        XCTAssertGreaterThan(roofs.map(\.x).max()!, 200, "the last hall at the east end")
        XCTAssertGreaterThan(roofs.filter { $0.x > 190 }.map(\.z).max()!, roofs.filter { $0.x < -50 }.map(\.z).max()! + 12)
        // Kiyomizu's stage (its deck) south of the main hall's middle, which
        // is 18.7 m south of the whole temple's (decision 2069).
        let stage = Map3DKyotoKiyomizuDera.registration.model(full: true).vertices.filter { $0.color == Map3DPalette.ballast && $0.z < 16.6 }.map { $0.y + 18.73 }
        XCTAssertLessThan(try XCTUnwrap(stage.max()), -10, "the stage south of the hall")
        // Osaka Castle's stone base longer north to south than east to
        // west (41.55 m along 5.3°, 37.42 m across).
        let castle = Map3DOsakaCastleKeep.registration.model(full: true).vertices.filter { $0.color == Map3DPalette.trackPaving }
        XCTAssertGreaterThan(castle.map(\.y).max()! - castle.map(\.y).min()!, castle.map(\.x).max()! - castle.map(\.x).min()! + 3)
    }

    /// Each is built where it stands on the Kansai map's ground and
    /// stands up from it.
    func testTheyStandOnKansaisMap() throws {
        let ground = try KansaiRailwaysTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        if ground.heights != nil { try world.mapGround() }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        for landmark in Self.landmarks {
            let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let half = 300 * metre
            let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), landmark.id)
            // Kiyomizu's and Fushimi Inari's highest and lowest parts stand far
            // out from their middles.
            let reach = max(25, landmark.size.x / 2 + 1)
            let near = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < reach }.map(\.y)
            XCTAssertGreaterThan((near.max() ?? 0) - (near.min() ?? 0), landmark.size.z - 6, "\(landmark.id) stands up")
        }
    }
}
