import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 339: the real timetables' trains on the 3D map, on real track
/// of their own.
final class Map3DRealTrainsTests: XCTestCase {
    static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Resources")

    static let railways: RealRailways? = RealRailways.load(pack: HongKongRailwaysTests.pack) { name, ext in
        try Data(contentsOf: resources.appendingPathComponent("RealRailways/\(name).\(ext)"))
    }.railways

    private let weekday = RealServiceDay(weekday: 3)
    private let tuesday = RealServiceDay(weekday: 2)

    /// A real-world game round (`latitude`, `longitude`), and its scene
    /// there with the real railways.
    private func scene(latitude: Double, longitude: Double) throws -> (GameWorld, Map3DScene) {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: latitude, longitude: longitude)
        // A line 10 km across, so the scene reaches its widest
        // (``Map3DScene/reach``), as a game's built network does.
        let across = Int64(5_000 * WorldCoordinate.unitsPerMetre)
        let middle = (x: Int64(at.x), y: Int64(at.y))
        let built = try LineBuilder.line(through: [PlanPoint(x: middle.x - across, y: middle.y + across / 2),
                                                   PlanPoint(x: middle.x, y: middle.y + across / 3),
                                                   PlanPoint(x: middle.x + across, y: middle.y + across / 2)], in: world)
        return (built, Map3DScene(world: built, focus: (at.x, at.y), railways: try XCTUnwrap(Self.railways)))
    }

    private func line(_ system: String, _ id: String) throws -> RealOperationLine {
        try XCTUnwrap(Self.railways?.operations?.system(id: system)?.lines.first { $0.id == id }, "\(system) \(id)")
    }

    /// Each line's trains are its own stock, as many cars as they have.
    func testEachLineHasItsStock() throws {
        func formation(_ system: String, _ id: String) throws -> Map3DRealTrains.Formation {
            Map3DRealTrains.formation(system: system, line: try line(system, id))
        }
        XCTAssertEqual(try formation("thsr", "THSR"), .init(key: "highSpeed", cars: 12))
        XCTAssertEqual(try formation("tra", "縱貫線北段"), .init(key: "emu800", cars: 8))
        XCTAssertEqual(try formation("tra", "PINGXI"), .init(key: "dieselRailcar", cars: 3))
        // Decision 461: each Taipei Metro line its own fleet; the other
        // cities' metros the generic car.
        XCTAssertEqual(try formation("trtc", "BL"), .init(key: "metroC341", cars: 6))
        XCTAssertEqual(try formation("trtc", "R"), .init(key: "metroC381", cars: 6))
        XCTAssertEqual(try formation("trtc", "G"), .init(key: "metroC381", cars: 6, alternate: "metroC371"))
        XCTAssertEqual(try formation("trtc", "O_XINZHUANG"), .init(key: "metroC371", cars: 6))
        XCTAssertEqual(try formation("trtc", "O_LUZHOU"), .init(key: "metroC371", cars: 6))
        XCTAssertEqual(try formation("trtc", "R_XBT"), .init(key: "metroC371", cars: 3))
        XCTAssertEqual(try formation("trtc", "G_XBT"), .init(key: "metroC371", cars: 3))
        XCTAssertEqual(try formation("trtc", "Y"), .init(key: "circular610", cars: 4))
        XCTAssertEqual(try formation("trtc", "BR"), .init(key: "wenhu370", cars: 4))
        // Decision 466: the Sanying line its own two cars.
        XCTAssertEqual(try formation("sanying", "LB"), .init(key: "sanying", cars: 2))
        // Decision 483: Kaohsiung's and Taichung's their own trains.
        XCTAssertEqual(try formation("krtc", "KR"), .init(key: "kaohsiung", cars: 3))
        XCTAssertEqual(try formation("krtc", "KO"), .init(key: "kaohsiung", cars: 3))
        XCTAssertEqual(try formation("tmrt", "TG"), .init(key: "taichungGreen", cars: 2))
        // Decision 496: the light rails their own five-module trains, two cars.
        XCTAssertEqual(try formation("ntdlrt", "V"), .init(key: "danhaiLRT", cars: 2))
        XCTAssertEqual(try formation("ntalrt", "K"), .init(key: "ankengLRT", cars: 2))
        XCTAssertEqual(try formation("krtc", "C"), .init(key: "klrtCitadis", cars: 2))
        // Decision 531: the forest railway its DL-38 and five coaches;
        // decision 2450: and Evi, the main line's odd-numbered trains.
        for line in try XCTUnwrap(Self.railways?.operations?.system(id: "afr")).lines {
            XCTAssertEqual(Map3DRealTrains.formation(system: "afr", line: line),
                           .init(key: "ALISHAN", cars: 6, alternate: line.id == "AFR_MAIN" ? Map3DAlishanEvi.key : nil), line.id)
        }
        // Every set is one the game has.
        for system in try XCTUnwrap(Self.railways?.operations).orderedSystems {
            for line in system.lines {
                let key = Map3DRealTrains.formation(system: system.id, line: line).key
                XCTAssertNotNil(Map3DModelPack.standard.models(forType: key), "\(system.id) \(line.id)")
            }
        }
    }

    /// Decision 781: the MTR's trains borrow the generic metro car, with
    /// as many cars as each line's real trains, and are never boxes.
    func testHongKongLinesBorrowAMetroCar() throws {
        // Decision 780: the Airport Express and the Tung Chung Line their own.
        XCTAssertEqual(Map3DRealTrains.formation(system: "hkmtr", id: "AEL", name: "AEL"), .init(key: Map3DMTRAirportLine.expressKey, cars: 8))
        XCTAssertEqual(Map3DRealTrains.formation(system: "hkmtr", id: "TCL", name: "TCL"), .init(key: Map3DMTRAirportLine.tungChungKey, cars: 8))
        // Decision 786: the four urban lines theirs.
        for id in ["TWL", "ISL", "KTL", "TKL", "TKL_LHP"] {
            XCTAssertEqual(Map3DRealTrains.formation(system: "hkmtr", id: id, name: id), .init(key: Map3DMTRUrbanLine.key, cars: 8), id)
        }
        // Decision 839: the Tuen Ma line its own.
        XCTAssertEqual(Map3DRealTrains.formation(system: "hkmtr", id: "TML", name: "TML"), .init(key: Map3DMTRTuenMaLine.key, cars: 8))
        // Decision 843: the East Rail line, its Lok Ma Chau branch too, its own.
        for id in ["EAL", "EAL_LMC"] {
            XCTAssertEqual(Map3DRealTrains.formation(system: "hkmtr", id: id, name: id), .init(key: Map3DMTREastRailLine.key, cars: 9), id)
        }
        // Decision 864: Rovaniemi's two lines, the Sr2 and six double-deck coaches.
        for id in ["KJA", "MUL"] {
            XCTAssertEqual(Map3DRealTrains.formation(system: "vr", id: id, name: id), .init(key: Map3DFinlandSr2.key, cars: 7), id)
        }
        // Decision 893 & decision 1843: Fukuoka's Airport line pairs its six-car
        // subway stock with JR Kyushu's 305 series on odd runs; Hakozaki stays
        // Airport line stock only; Nanakuma runs its own four cars.
        XCTAssertEqual(Map3DRealTrains.formation(system: "fksubway", id: "K", name: "K"),
                       .init(key: Map3DFukuokaAirportLine.key, cars: 6, alternate: Map3DKyushu305.key))
        XCTAssertEqual(Map3DRealTrains.formation(system: "fksubway", id: "H", name: "H"),
                       .init(key: Map3DFukuokaAirportLine.key, cars: 6))
        XCTAssertEqual(Map3DRealTrains.formation(system: "fksubway", id: "N", name: "N"), .init(key: Map3DFukuokaNanakumaLine.key, cars: 4))
        // Decision 977: the Kyushu Shinkansen the N700 series' eight cars.
        // Decision 978: its odd-numbered trains the 800 series' six.
        let kyushu = Map3DRealTrains.formation(system: "kyushushinkansen", id: "KS", name: "KS")
        XCTAssertEqual(kyushu, .init(key: Map3DKyushuN700.key, cars: 8, alternate: Map3DKyushu800.key))
        XCTAssertEqual(Map3DRealTrains.formation(of: kyushu, system: "kyushushinkansen", number: 2), .init(key: Map3DKyushuN700.key, cars: 8))
        XCTAssertEqual(Map3DRealTrains.formation(of: kyushu, system: "kyushushinkansen", number: 3), .init(key: Map3DKyushu800.key, cars: 6))
        // Decision 851: the South Island line its own.
        XCTAssertEqual(Map3DRealTrains.formation(system: "hkmtr", id: "SIL", name: "SIL"), .init(key: Map3DMTRSouthIslandLine.key, cars: 3))
        // Decision 852: the Disneyland Resort line its own.
        XCTAssertEqual(Map3DRealTrains.formation(system: "hkmtr", id: "DRL", name: "DRL"), .init(key: Map3DMTRDisneylandLine.key, cars: 4))
        // Decision 1294 & 1300: the Osaka Loop Line's 323 series, eight cars.
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "O", name: "大阪環狀線"), .init(key: Map3DJRWest323.key, cars: 8))
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "jrwest:O"), Map3DJRWest323.key)
        XCTAssertNotNil(Map3DModelPack.standard.models(forType: Map3DJRWest323.key))
        // Decision 1301, 1755 & 1843: Kansai Sanyo (16-car N700S / N700A +
        // 8-car Kyushu N700 & 500 series background runs) and Tokaido /
        // through Shinkansen (16-car N700S / N700A); the retired 700 series
        // is never drawn.
        let syk = Map3DRealTrains.formation(system: "sanyoshinkansen", id: "SYK", name: "SYK")
        XCTAssertEqual(syk.key, Map3DN700S.key)
        XCTAssertEqual(syk.cars, 16)
        XCTAssertEqual(syk.alternate, Map3DN700A.key)
        XCTAssertEqual(Map3DRealTrains.formation(of: syk, system: "sanyoshinkansen", number: 2), .init(key: Map3DKyushuN700.key, cars: Map3DKyushuN700.cars))
        XCTAssertEqual(Map3DRealTrains.formation(of: syk, system: "sanyoshinkansen", number: 6), .init(key: Map3DShinkansen500.key, cars: Map3DShinkansen500.cars))
        XCTAssertEqual(Map3DRealTrains.formation(system: "tokaidoshinkansen", id: "TK", name: "TK"), .init(key: Map3DN700S.key, cars: 16, alternate: Map3DN700A.key))
        XCTAssertEqual(Map3DRealTrains.formation(system: "tokaidoshinkansen", id: "THROUGH", name: "THROUGH"), .init(key: Map3DN700S.key, cars: 16, alternate: Map3DN700A.key))
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: KansaiShinkansenThroughRuns.realLineID), Map3DN700S.key)
        // Decision 1303: JR Hanwa Line and Kansai Airport Line (223/225 8-car)
        // and Limited Express Haruka (281/271 6-car).
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "R", name: "R"), .init(key: Map3DJRWest223.key, cars: Map3DJRWest223.cars, alternate: Map3DJRWest225.key))
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "S", name: "S"), .init(key: Map3DJRWest223.key, cars: Map3DJRWest223.cars, alternate: Map3DJRWest225.key))
        XCTAssertEqual(Map3DRealTrains.formation(system: "jrwest", id: "HRK", name: "HRK"), .init(key: Map3DJRWest281.key, cars: Map3DJRWest281.cars, alternate: Map3DJRWest271.key))
        // Every MTR line the game sells is in the table, drawn by a set the game has.
        for line in RealBranchLine.overseasLines where line.system == "hkmtr" {
            XCTAssertNotNil(Map3DRealTrains.hongKongCars[line.network], line.network)
            let key = try XCTUnwrap(RealLineStock.setKey(ofRealLine: "hkmtr:\(line.network)"), line.network)
            XCTAssertNotNil(Map3DModelPack.standard.models(forType: key), line.network)
        }
        // And every MTR line of the timetables, when the pack is here.
        for line in Self.railways?.operations?.system(id: "hkmtr")?.lines ?? [] {
            let formation = Map3DRealTrains.formation(system: "hkmtr", line: line)
            XCTAssertNotNil(Map3DModelPack.standard.models(forType: formation.key), line.id)
            XCTAssertEqual(formation.cars, Map3DRealTrains.hongKongCars[line.id], line.id)
        }
    }

    /// A stretch's rails at a place along the line, but where a car does
    /// not show.
    func testATracksRails() {
        let track = Map3DRealTrains.Track(km: [0, 0.01, 0.02, 0.03], points: (0..<4).map { Map3DPoint(Float($0) * 10, 1, 0) },
                                          shown: [true, true, false, false])
        XCTAssertEqual(track.point(atKm: 0.005), Map3DPoint(5, 1, 0))
        XCTAssertNil(track.point(atKm: 0.015))
        XCTAssertNil(track.point(atKm: 0.04))
        XCTAssertNil(track.point(atKm: -0.001))
    }

    /// Laid along the line, but in its tunnel and beside the player's
    /// track; cars show only where it is laid.
    func testTheRealTrackKeepsClearOfThePlayers() throws {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: 25.0478, longitude: 121.5170)
        var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y,
                                         region: WorldRegion(minX: origin.x - 3_000 * metre, minY: origin.y - 3_000 * metre,
                                                             maxX: origin.x + 3_000 * metre, maxY: origin.y + 3_000 * metre),
                                         world: world)
        // The player's track across the real line at x 0.
        builder.state.track.trackLines = [(stride(from: Float(-200), through: 200, by: 4).map { Map3DPoint(0, Map3DScene.railLift, $0) }, .surface)]
        let player = Map3DRealTrains.PlayerTrack(builder.state.track.trackLines.map(\.points))
        // The real line along x, 2 km, its km from 0.
        let stretch = stride(from: -1_000.0, through: 1_000, by: 50).map { x in
            (point: WorldVector(x: origin.x + x * metre, y: origin.y), km: (x + 1_000) / 1_000)
        }
        let track = try XCTUnwrap(builder.realTrack(.init(points: stretch, core: 0...2), system: "tra_sched", structures: nil, frame: frame, clearOf: player))
        XCTAssertEqual(try XCTUnwrap(track.km.first), 0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(track.km.last), 2, accuracy: 1e-6)
        XCTAssertEqual(track.lanes[0].count, 251, "every 8 m")
        XCTAssertEqual(track.lanes[0], track.lanes[1], "one track both ways")
        for (point, shown) in zip(track.lanes[0], track.shown[0]) {
            XCTAssertEqual(shown, abs(point.x) >= Map3DRealTrains.playerClearance, "\(point.x)")
        }
        XCTAssertNotNil(track.point(atKm: 0.5))
        XCTAssertNil(track.point(atKm: 1))
        XCTAssertFalse(builder.meshes.isEmpty, "laid")
        XCTAssertFalse(builder.state.realTrains.realTrackCells.isEmpty)
        let laid = builder.meshes.values.flatMap(\.vertices)
        XCTAssertFalse(laid.contains { abs($0.x) < Map3DRealTrains.playerClearance - 4 && abs($0.z) < 3 }, "none over the player's")
    }

    /// In Taipei: the High Speed Rail and Taiwan Railway underground, so
    /// none of theirs drawn; the elevated Wenhu line's are.
    func testTaipeisTrains() throws {
        let (_, scene) = try scene(latitude: 25.0478, longitude: 121.5170)
        let real = try XCTUnwrap(scene.realTrains)
        let lines = real.traffic.lines.map { "\($0.system) \($0.line.id)" }
        XCTAssertTrue(lines.contains("trtc BR"))
        XCTAssertTrue(lines.contains("thsr THSR"))
        // From afar, boxes; close by, models.
        var far = Map3DTrains.Frame()
        real.add(to: &far, second: 8 * 3_600, day: weekday, dayBefore: tuesday, models: .standard, eye: nil)
        XCTAssertTrue(far.instances.isEmpty)
        XCTAssertFalse(far.boxes.vertices.isEmpty)
        XCTAssertFalse(far.shadows.vertices.isEmpty)
        XCTAssertTrue(far.heads.isEmpty, "no label, follow or ring")
        let car = try XCTUnwrap(far.boxes.vertices.first)
        var near = Map3DTrains.Frame()
        real.add(to: &near, second: 8 * 3_600, day: weekday, dayBefore: tuesday, models: .standard, eye: Map3DPoint(car.x, car.y, car.z))
        XCTAssertFalse(near.instances.isEmpty)
        XCTAssertLessThan(near.boxes.vertices.count, far.boxes.vertices.count)
        // Under Taipei Main Station, nothing of the High Speed Rail's.
        let thsr = try XCTUnwrap(real.traffic.lines.firstIndex { $0.system == "thsr" })
        let taipeiKm = real.traffic.lines[thsr].stationKm[1]
        let underMain = real.tracks[thsr].flatMap { zip($0.km, $0.shown[0]) }.filter { abs($0.0 - taipeiKm) < 1 }
        XCTAssertFalse(underMain.isEmpty)
        XCTAssertTrue(underMain.allSatisfy { !$0.1 }, "underground through Taipei")
        // The Wenhu line on its viaduct, over the ground.
        let wenhu = try XCTUnwrap(real.traffic.lines.firstIndex { $0.line.id == "BR" })
        XCTAssertGreaterThan(real.tracks[wenhu].flatMap { $0.shown[0] }.filter { $0 }.count, 100)
    }

    // MARK: - Decision 2275: a straight stretch past the scene

    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// A line due north through `latitudes`, and the frame of a map there.
    private func northward(_ latitudes: [Double]) throws -> (line: RealTrainTraffic.Line, frame: RealWorldFrame) {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitudes[0], longitudeDegrees: 120.65)))
        let points = latitudes.map { RealRailways.Coordinate(latitude: $0, longitude: 120.65) }
        let shape = try XCTUnwrap(RealLineShape(points))
        let line = RealTrainTraffic.Line(system: "thsr", line: RealOperationLine(id: "T", name: "T", shape: points), color: .init(red: 0, green: 0, blue: 0),
                                         shape: shape, stationKm: [], ringKm: nil, schedule: .daily(.init([])))
        return (line, try XCTUnwrap(RealWorldFrame(world: world)))
    }

    /// The square `half` metres either side of a place.
    private func region(_ frame: RealWorldFrame, _ latitude: Double, _ longitude: Double, half: Double = 700) -> WorldRegion {
        let at = frame.worldPosition(latitude: latitude, longitude: longitude), half = half * Self.metre
        return WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
    }

    private func windows(_ line: RealTrainTraffic.Line, _ frame: RealWorldFrame, _ region: WorldRegion) -> [Int] {
        Map3DRealTrains.stretches(of: line, frame: frame, region: region).map { Int(($0.core.lowerBound / Map3DRealTrains.window).rounded()) }
    }

    /// Kilometres along a meridian, as the shape's own are.
    private static let kmPerDegree = 6_371 * Double.pi / 180

    /// Two points far either side of the scene, in windows next to each
    /// other, in one, and (decision 2244) further apart: what crosses it is
    /// laid; what passes it by is not.
    func testAStraightStretchBetweenFarPointsIsLaid() throws {
        func at(_ km: Double) -> Double { 24 + km / Self.kmPerDegree }
        let (next, frame) = try northward([at(0), at(1), at(6.5)])
        XCTAssertEqual(windows(next, frame, region(frame, at(3.5), 120.65)), [0, 1], "windows 0 and 1")
        XCTAssertEqual(windows(next, frame, region(frame, at(2.5), 120.65)), [0], "only the window it crosses in")
        let (one, _) = try northward([at(0), at(0.2), at(3.8)])
        XCTAssertEqual(windows(one, frame, region(frame, at(2), 120.65)), [0], "one window")
        let (far, _) = try northward([at(0), at(1), at(21)])
        XCTAssertEqual(windows(far, frame, region(frame, at(14), 120.65)), [3], "three windows apart or more")
        XCTAssertEqual(windows(next, frame, region(frame, at(3.5), 120.68)), [], "3 km to the side")
    }

    /// The real shapes have points twice in the same place (the Airport
    /// MRT's 35 times): no length to share out, and no crash.
    func testAPointTwiceInOnePlace() throws {
        func at(_ km: Double) -> Double { 24 + km / Self.kmPerDegree }
        let (line, frame) = try northward([at(0), at(2), at(2), at(6.5)])
        XCTAssertEqual(windows(line, frame, region(frame, at(2), 120.65)), [0, 1])
        XCTAssertEqual(windows(line, frame, region(frame, at(4), 120.65)), [0, 1], "past them")
    }

    /// Every window the rules before decision 2275 laid is laid still, at
    /// 50 places along the High Speed Rail, and at some of them more.
    func testWindowsAreOnlyAdded() throws {
        let operations = try XCTUnwrap(Self.railways?.operations)
        let line = try XCTUnwrap(RealTrainTraffic(operations: operations) { _ in true }.lines.first { $0.system == "thsr" })
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 24.1, longitudeDegrees: 120.6)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let points = line.shape.points.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
        let window = line.shape.cumulativeKm.map { Int(($0 / Map3DRealTrains.window).rounded(.down)) }
        let margin = Map3DRealTrains.margin * Self.metre
        var added = 0
        for step in 0..<50 {
            let middle = line.shape.coordinate(atKm: line.shape.lengthKm * (Double(step) + 0.5) / 50)
            let region = region(frame, middle.latitude, middle.longitude)
            var before = Set<Int>()
            for index in points.indices where points[index].x >= region.minX - margin && points[index].x <= region.maxX + margin
                && points[index].y >= region.minY - margin && points[index].y <= region.maxY + margin {
                before.formUnion(window[max(0, index - 1)...min(points.count - 1, index + 1)])
            }
            let now = Set(windows(line, frame, region))
            XCTAssertTrue(before.isSubset(of: now), "\(step): \(before) not all in \(now)")
            XCTAssertFalse(now.isEmpty, "\(step): the line runs through its middle")
            added += now.subtracting(before).count
        }
        XCTAssertGreaterThan(added, 0)
    }

    /// A line with neither a point nor a station near is kept when a
    /// straight stretch of it crosses there, and only when asked to be.
    func testALineCrossingWithNoPointNear() throws {
        let operations = try XCTUnwrap(Self.railways?.operations)
        // Xinshi's TRA station, the High Speed Rail 209 m from it.
        func near(_ c: RealRailways.Coordinate) -> Bool { abs(c.latitude - 23.068223) < 0.01 && abs(c.longitude - 120.289721) < 0.01 }
        func systems(_ crosses: ((RealRailways.Coordinate, RealRailways.Coordinate) -> Bool)?) -> Set<String> {
            Set(RealTrainTraffic(operations: operations, bought: [], mayBeNear: { _, _ in true },
                                 made: { RealTrainTraffic.line($0, of: $1, in: operations) }, isNear: near, crossesNear: crosses).lines.map(\.system))
        }
        let box = Map3DBaseMap.Bounds(minX: 120.279721, minZ: 23.058223, maxX: 120.299721, maxZ: 23.078223)
        XCTAssertEqual(systems(nil), ["tra"])
        XCTAssertEqual(systems { a, b in
            Map3DScene.Builder.clipSegment(.init(x: a.longitude, z: a.latitude), .init(x: b.longitude, z: b.latitude), to: box) != nil
        }, ["tra", "thsr"])
        XCTAssertEqual(systems { _, _ in false }, ["tra"])
    }

    /// Nothing bought: the High Speed Rail's track is laid through the
    /// scene 700 m round each of its stations its shape has no point near,
    /// and round the two stations of other lines it passes.
    func testTheHighSpeedLineAtStationsItsShapeHasNoPointNear() throws {
        let railways = try XCTUnwrap(Self.railways)
        let places: [(name: String, latitude: Double, longitude: Double, away: Float, underground: Bool)] = [
            ("桃園", 25.012861, 121.214729, 60, true), ("新竹", 24.808441, 121.040260, 60, false),
            ("苗栗", 24.605448, 120.825272, 60, false), ("彰化", 23.874327, 120.574608, 100, false),
            ("雲林", 23.736231, 120.416512, 100, false), ("台南", 22.925077, 120.286201, 60, false),
            ("新市", 23.068223, 120.289721, 260, false), ("A19", 25.001990, 121.203490, 100, true),
        ]
        for place in places {
            let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: place.latitude, longitudeDegrees: place.longitude)))
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
            var builder = Map3DScene.Builder(originX: at.x.rounded(), originY: at.y.rounded(), region: region(frame, place.latitude, place.longitude), world: world)
            let trains = try XCTUnwrap(Map3DScene.realTrains(world: world, railways: railways, snapshot: world.railwaySnapshot(), builder: &builder))
            let index = trains.traffic.lines.firstIndex { $0.system == "thsr" }
            XCTAssertNotNil(index, "\(place.name): the line")
            guard let index else { continue }
            let samples = trains.tracks[index].flatMap { zip($0.lanes, $0.shown) }.flatMap { zip($0, $1) }.filter { hypot($0.0.x, $0.0.z) < place.away }
            XCTAssertFalse(samples.isEmpty, "\(place.name): its track")
            // Underground at Taoyuan's, so no car shows and no lane is.
            XCTAssertEqual(samples.contains { $0.1 }, !place.underground, "\(place.name): seen")
            let shown = Set(trains.shownLanes.joined().map { SIMD3($0.x, $0.y, $0.z) })
            XCTAssertTrue(samples.allSatisfy { !$0.1 || shown.contains(SIMD3($0.0.x, $0.0.y, $0.0.z)) }, "\(place.name): in the lanes shown")
        }
    }

    /// Without the real railways, or off the real world, none.
    func testNoneWithoutTheRealWorld() throws {
        XCTAssertNil(Map3DScene(world: GameWorld.newGame(), railways: Self.railways).realTrains)
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        XCTAssertNil(Map3DScene(world: world).realTrains)
    }

    /// What the real trains cost (decision 339): the scene's build time and
    /// the real track's triangles, and the trains drawn at the busiest
    /// hour from close by and from far out, round Taipei, Kaohsiung and
    /// Taichung Stations. Only on request: `MAP3D_FRAME_REPORT=1`.
    func testTheCost() throws {
        guard ProcessInfo.processInfo.environment["MAP3D_FRAME_REPORT"] != nil else { throw XCTSkip("Set MAP3D_FRAME_REPORT=1.") }
        let models = Map3DModelPack.standard
        for key in ["highSpeed", "emu800", "dieselRailcar", "metroC381", "wenhu", "greenTram"] {
            let index = try XCTUnwrap(models.modelIndex(forType: key, carIndex: 1, count: 3))
            print("\(key): \(models.models[index].triangleCount) triangles a middle car")
        }
        for (name, latitude, longitude) in [("Taipei", 25.0478, 121.5170), ("Kaohsiung", 22.6394, 120.3025), ("Taichung", 24.1369, 120.6850)] {
            let (world, scene) = try self.scene(latitude: latitude, longitude: longitude)
            let start = Date()
            let plain = Map3DScene(world: world, focus: (scene.originX, scene.originY))
            let plainTime = Date().timeIntervalSince(start)
            let built = Date()
            _ = Map3DScene(world: world, focus: (scene.originX, scene.originY), railways: try XCTUnwrap(Self.railways))
            let time = Date().timeIntervalSince(built)
            let real = try XCTUnwrap(scene.realTrains)
            let samples = real.tracks.flatMap { $0 }.flatMap { $0.shown[0] }
            // Decision 600: and those drawn at every distance (a chunk not
            // in detail draws its first ``Map3DScene/Chunk/baseIndexCount``).
            func base(_ scene: Map3DScene) -> Int { scene.chunks.reduce(0) { $0 + $1.baseIndexCount / 3 } }
            print("\(name): \(real.traffic.lines.count) lines; scene built in \(String(format: "%.2f", time)) s (\(String(format: "%.2f", plainTime)) s without);"
                  + " real track \(scene.triangleCount - plain.triangleCount) triangles, \(base(scene) - base(plain)) at every distance"
                  + " (of the scene's \(base(scene)) at every distance, \(scene.triangleCount) in all);"
                  + " \(samples.filter { $0 }.count) of \(samples.count) samples shown")
            for (view, eye) in [("close", Map3DPoint(0, 200, 0)), ("far", Map3DPoint(0, 8_000, 0))] {
                var worst = (second: 0, instances: 0, triangles: 0, boxes: 0, cost: 0.0)
                var total = 0.0, frames = 0
                for hour in stride(from: 6.0, through: 22, by: 0.25) {
                    var drawn = Map3DTrains.Frame()
                    let clock = Date()
                    real.add(to: &drawn, second: hour * 3_600, day: weekday, dayBefore: tuesday, models: models, eye: eye)
                    let cost = Date().timeIntervalSince(clock)
                    total += cost
                    frames += 1
                    let triangles = drawn.instances.reduce(0) { $0 + models.models[$1.model].triangleCount }
                    if triangles + drawn.boxes.triangleCount > worst.triangles + worst.boxes {
                        worst = (Int(hour * 3_600), drawn.instances.count, triangles, drawn.boxes.triangleCount, cost)
                    }
                }
                print("  \(view): busiest \(worst.second / 3_600):\(String(format: "%02d", worst.second % 3_600 / 60)) —"
                      + " \(worst.instances) cars as models (\(worst.triangles) triangles), \(worst.boxes) box triangles,"
                      + " \(String(format: "%.2f", worst.cost * 1_000)) ms; \(String(format: "%.2f", total / Double(frames) * 1_000)) ms a frame on average")
            }
        }
    }

    /// Decision 2418 & 2460: round Qiaohe the Circular Line's two tracks lie
    /// one over the other. There a train up the line's km (to New Taipei
    /// Industrial Park) runs on the lower and one down it on the upper,
    /// keeping at least 5.5 m vertical clearance and no > 3 m jump between
    /// adjacent samples along the stacked corridor.
    func testTheCircularLinesTrainsKeepToTheirDecks() throws {
        let (_, scene) = try scene(latitude: 25.0046, longitude: 121.4902)
        let real = try XCTUnwrap(scene.realTrains)
        let index = try XCTUnwrap(real.traffic.lines.firstIndex { $0.system == "trtc" && $0.line.id == "Y" })
        var stacked = 0
        for track in real.tracks[index] {
            var prev: (up: Map3DPoint, down: Map3DPoint)?
            for sample in track.km.indices {
                let up = track.lanes[0][sample], down = track.lanes[1][sample]
                let inRange = up.x * up.x + up.z * up.z < 1_500 * 1_500
                guard inRange, track.shown[0][sample], track.shown[1][sample] else {
                    prev = nil
                    continue
                }
                if let last = prev {
                    XCTAssertLessThanOrEqual(abs(up.y - last.up.y), 3.0, "lower deck jump at \(track.km[sample]) km")
                    XCTAssertLessThanOrEqual(abs(down.y - last.down.y), 3.0, "upper deck jump at \(track.km[sample]) km")
                }
                prev = (up, down)
                guard Map3DRealTrains.Laid.across(up, down) <= Map3DRealTrains.stackAcross,
                      abs(up.y - down.y) > Map3DRealTrains.stackRise else { continue }
                XCTAssertGreaterThanOrEqual(down.y - up.y, 5.5, "\(track.km[sample]) km")
                stacked += 1
            }
        }
        XCTAssertGreaterThan(stacked, 15)
    }
}
