import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1274 (KANSAI-INITIAL-MODELS-AND-LANDMARKS): the Kansai map's
/// first trains (``Map3DJRWest223``, ``Map3DHankyu2300``,
/// ``Map3DOsakaMetro30000``) and landmarks (``Map3DOsakaCastleKeep``,
/// ``Map3DOsakaTsutenkaku``, ``Map3DKyotoTower``,
/// ``Map3DKyotoKiyomizuDera``, ``Map3DKyotoFushimiInari``,
/// ``Map3DKobePortTower``). `Map3DTrainRegistryTests`,
/// `Map3DLandmarkRegistryTests`, `Map3DModelPackLockTests` and
/// `Map3DTrainOwnGlassTests` check them with the rest; this file what is
/// theirs alone.
final class Map3DKansaiModelsTests: XCTestCase {
    typealias Car = (name: String, model: Map3DModelPack.Model?, registration: Map3DTrainRegistration, width: Float, gauge: Float)

    /// Every car of the three trains, near and far.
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
        }
        return cars
    }

    /// Each car decodes at the real car's width and length, on the rail,
    /// within its registration's triangles; the wheels stand on its gauge.
    func testEveryCarDecodesAtTheRealSize() throws {
        let cars = Self.cars()
        XCTAssertEqual(cars.count, 20)
        for car in cars {
            let model = try XCTUnwrap(car.model, car.name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, car.width, accuracy: 0.02, "\(car.name) width")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, "\(car.name) on the rail")
            XCTAssertTrue(car.registration.triangles.contains(model.triangleCount), "\(car.name): \(model.triangleCount)")
            XCTAssertTrue(car.registration.length.contains(model.length), "\(car.name): \(model.length)")
            let wheels = model.vertices.filter { $0.z < 0.05 }.map { abs($0.y) }
            XCTAssertGreaterThan(wheels.max() ?? 0, car.gauge / 2, "\(car.name): wheels outside the rails' gauge")
            XCTAssertLessThan(wheels.max() ?? 0, car.gauge / 2 + 0.15, "\(car.name): wheels on the gauge")
        }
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
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "O", name: "大阪環狀線").key, "")
        XCTAssertEqual(Map3DRealTrains.formation(system: "sanyoshinkansen", id: "SYK", name: "").key, Map3DN700S.key)
    }

    /// Each set's name in all three languages, and its showcase row's.
    func testTheirNames() {
        let names: [(String, String, String, String)] = [
            (Map3DJRWest223.key, "Series 223-2000", "223 系 2000 番台", "223系2000番台"),
            (Map3DHankyu2300.key, "Hankyu Series 2300", "阪急 2300 系", "阪急2300系"),
            (Map3DOsakaMetro30000.key, "Series 30000", "30000 系", "30000系"),
        ]
        for (key, english, chinese, japanese) in names {
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .english), english)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .traditionalChinese), chinese)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .japanese), japanese)
        }
        let rows: [(String, String)] = [
            (Map3DJRWest223.key, "JR西日本 223系2000番台"), (Map3DHankyu2300.key, "阪急 2300系"),
            (Map3DOsakaMetro30000.key, "Osaka Metro 30000系"),
        ]
        for (key, japanese) in rows {
            XCTAssertEqual(Map3DShowcase.entry(key)?.name(in: .japanese), japanese)
            XCTAssertEqual(Map3DShowcase.entry(key)?.category, .japan)
        }
    }

    static let landmarks = [
        Map3DOsakaCastleKeep.registration, Map3DOsakaTsutenkaku.registration, Map3DKyotoTower.registration,
        Map3DKyotoKiyomizuDera.registration, Map3DKyotoFushimiInari.registration, Map3DKobePortTower.registration,
    ]

    /// They are the Kansai map's, and each model faces the way its
    /// OpenStreetMap outline does: the Fushimi Inari gate's torii run east
    /// up the hill behind it, Kiyomizu's stage reaches out south of its
    /// hall, Osaka Castle's base is longer north to south.
    func testTheyFaceTheirOutlines() {
        for landmark in Self.landmarks {
            XCTAssertEqual(landmark.map, "kansai", landmark.id)
            XCTAssertTrue(landmark.id.hasPrefix("kansai-"), landmark.id)
        }
        // The torii (their vermilion) run from the gate's foot some 36 m
        // east; the gate, its red and its bark roof, the tallest part, is
        // at the west end.
        let fushimi = Map3DKyotoFushimiInari.registration.model(full: true).vertices
        let torii = fushimi.filter { $0.color == Map3DPalette.terracottaTile }.map(\.x)
        XCTAssertGreaterThan(torii.max()! - torii.min()!, 33)
        XCTAssertGreaterThan(torii.max()!, 15, "the torii east of the middle")
        let gate = fushimi.filter { $0.z > 10 }.map(\.x)
        XCTAssertLessThan(gate.max()!, -5, "the gate west of the middle")
        // Kiyomizu's stage (its deck) and the stone footings of its posts
        // south of the hall's middle.
        let kiyomizu = Map3DKyotoKiyomizuDera.registration.model(full: true).vertices
        for colour in [Map3DPalette.trackSlab, Map3DPalette.granite] {
            let ys = kiyomizu.filter { $0.color == colour }.map(\.y)
            XCTAssertLessThan(ys.reduce(0, +) / Float(ys.count), -5, "the stage south of the hall")
        }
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
            let near = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 25 }.map(\.y)
            XCTAssertGreaterThan((near.max() ?? 0) - (near.min() ?? 0), landmark.size.z - 6, "\(landmark.id) stands up")
        }
    }
}
