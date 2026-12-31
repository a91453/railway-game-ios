import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2463: the Alishan Forest Railway's real trains before the player
/// buys it, from its own timetable (`afr-schedule.json`): on the map, on the
/// 3D map and on the station card, along the whole line to Alishan.
final class RealForestRailwayTests: XCTestCase {
    private let day = RealServiceDay(weekday: 3), dayBefore = RealServiceDay(weekday: 2)
    private static let main = RealForestRailway.mainLine, shenmu = RealForestRailway.shenmuLine, zhaoping = RealForestRailway.zhaopingLine
    private static let operations = Map3DRealTrainsTests.railways?.operations
    /// Its lines with trains, with none bought.
    private static let lines: [RealTrainTraffic.Line] = operations.map { operations in
        operations.runningLines(inSystem: "afr").compactMap { RealTrainTraffic.line($0, of: "afr", in: operations) }
    } ?? []

    private func operations() throws -> RealRailwayOperations { try XCTUnwrap(Self.operations) }
    private func line(_ id: String) throws -> RealTrainTraffic.Line { try XCTUnwrap(Self.lines.first { $0.line.id == id }, id) }

    private func runs(_ line: RealTrainTraffic.Line) throws -> [String: RealTrainRun] {
        guard case .daily(let runs) = line.schedule else { throw XCTSkip("no day of trains") }
        return Dictionary(uniqueKeysWithValues: runs.runs.indices.map { (runs.key($0), runs.runs[$0]) })
    }

    private func km(_ name: String, on line: RealTrainTraffic.Line) throws -> Double {
        line.stationKm[try XCTUnwrap(line.line.stations.firstIndex { $0.name == name }, name)]
    }

    private static func metres(_ a: RealRailways.Coordinate, _ b: RealRailways.Coordinate) -> Double { RealLineShape.haversineKm(a, b) * 1_000 }

    // MARK: - The timetable and its lines

    /// Every train of the day on the one line all its stops are on: the main
    /// line's four, the Zhaoping Line's and the Shenmu Line's; none on the
    /// Zhushan Line, whose trains go by the sunrise.
    func testEachTrainRunsOnItsOwnLine() throws {
        let schedule = try XCTUnwrap(try operations().schedule(forSystem: "afr"))
        XCTAssertEqual(schedule.trains.count, 50)
        XCTAssertEqual(Set(schedule.trains.map(\.number)).count, 50)
        XCTAssertEqual(Self.lines.map(\.line.id), [Self.main, Self.zhaoping, Self.shenmu].sorted { a, b in
            let order = (try? operations())?.runningLines(inSystem: "afr").map(\.id) ?? []
            return (order.firstIndex(of: a) ?? 0) < (order.firstIndex(of: b) ?? 0)
        })
        XCTAssertEqual(Set(try runs(line(Self.main)).keys), ["1", "2", "5", "8"])
        XCTAssertEqual(Set(try runs(line(Self.zhaoping)).keys), Set((31...54).map(String.init)))
        XCTAssertEqual(Set(try runs(line(Self.shenmu)).keys), Set((100...121).map(String.init)))
        let names = Set(try operations().lines(inSystem: "afr").flatMap(\.stations).map(\.name))
        XCTAssertTrue(schedule.trains.flatMap(\.stops).allSatisfy { names.contains($0.name) }, "every stop a station of the file's")
    }

    /// The lines as they are drawn and sold are as the file has them.
    func testTheFilesOwnLinesAreAsTheyWere() throws {
        let own = try operations().lines(inSystem: "afr"), running = try operations().runningLines(inSystem: "afr")
        XCTAssertEqual(own.map(\.id), running.map(\.id))
        XCTAssertEqual(own.first { $0.id == Self.main }?.stations.last?.name, "神木")
        XCTAssertEqual(running.first { $0.id == Self.main }?.stations.last?.name, "阿里山")
        XCTAssertTrue(own.allSatisfy(\.turnsBackAt.isEmpty))
        // Any other system's run as the file has them.
        XCTAssertEqual(try operations().runningLines(inSystem: "thsr"), try operations().lines(inSystem: "thsr"))
    }

    /// The main line as its trains run it: on to Alishan, its stations in
    /// order and each by its own place, no gap in it, and no corner but the
    /// three dead ends.
    func testTheMainLineRunsOnToAlishan() throws {
        let line = try line(Self.main)
        XCTAssertEqual(line.line.stations.count, 18)
        XCTAssertEqual(line.stationKm, line.stationKm.sorted())
        XCTAssertEqual(line.stationKm.last ?? 0, line.shape.lengthKm, accuracy: 0.001)
        XCTAssertEqual(line.shape.lengthKm, 71.5, accuracy: 0.5)
        XCTAssertEqual(line.line.turnsBackAt, try RealForestRailway.turnbacks.map { try km($0, on: line) })
        for (station, km) in zip(line.line.stations, line.stationKm) {
            if station.name == "嘉義" { continue }
            let off = Self.metres(line.shape.coordinate(atKm: km), .init(latitude: station.latitude, longitude: station.longitude))
            XCTAssertLessThan(off, RealForestRailway.turnbacks.contains(station.name) ? 200 : 60, station.name)
        }
        for line in Self.lines {
            for index in line.shape.points.indices.dropFirst().dropLast() {
                let points = line.shape.points, km = line.shape.cumulativeKm[index]
                let turn = RealForestRailway.turn(points[index - 1], points[index], points[index + 1])
                if line.line.turnsBackAt.contains(where: { abs($0 - km) < 1e-9 }) {
                    XCTAssertGreaterThan(turn, 150, "\(line.line.id) \(km) turns back")
                } else {
                    guard Self.metres(points[index - 1], points[index]) > 1, Self.metres(points[index], points[index + 1]) > 1 else { continue }
                    XCTAssertLessThan(turn, 60, "\(line.line.id) \(km)")
                }
            }
            XCTAssertLessThan(zip(line.shape.points, line.shape.points.dropFirst()).map { Self.metres($0, $1) }.max() ?? 0, 800, line.line.id)
        }
    }

    // MARK: - Where they are

    /// Through each train's run, from its first stop to its last (the main
    /// line's four second by second): never faster over the ground than the
    /// railway's 45 km/h, so no jump at a turnback or between Shenmu and
    /// Alishan.
    func testNoTrainJumps() throws {
        for line in Self.lines {
            let step = line.line.id == Self.main ? 1 : 3
            for (number, run) in try runs(line) {
                var last: RealRailways.Coordinate?, fastest = 0.0
                for second in stride(from: run.start, through: run.end, by: step) {
                    guard let place = run.place(at: Double(second)) else {
                        XCTAssertTrue(run.yieldsAtEnd && second == run.end, "\(number) \(second)")
                        continue
                    }
                    let at = line.shape.coordinate(atKm: place.km)
                    if let last { fastest = max(fastest, Self.metres(last, at) / Double(step)) }
                    last = at
                }
                XCTAssertGreaterThan(fastest, 3, "\(line.line.id) \(number) m/s")
                XCTAssertLessThan(fastest * 3.6, RealTrainPerformance.forest.topSpeed, "\(line.line.id) \(number) km/h")
            }
        }
    }

    /// The timetable has a train pass Dier Fendao 192 seconds before it calls
    /// at Erwanping, 2.5 km on: the turnbacks between its calls share the
    /// time there is. Shenmu's, which it can keep, is kept, but where a train
    /// of the Shenmu Line still stands there.
    func testTurnbacksATrainCanReachInTime() throws {
        let line = try line(Self.main), runs = try runs(line), schedule = try XCTUnwrap(try operations().schedule(forSystem: "afr"))
        func passes(_ number: String, _ name: String) throws -> (run: Int, timetable: Int) {
            let turn = try km(name, on: line), run = try XCTUnwrap(runs[number])
            let stop = try XCTUnwrap(run.stops.first { abs(abs($0.km - turn) - RealForestRailway.halfTrain) < 1e-9 })
            return (stop.arrival, try XCTUnwrap(schedule.trains.first { $0.number == number }?.stops.first { $0.name == name }).arrivalSecond)
        }
        XCTAssertEqual(try passes("5", "第二分道").timetable, 52_128)
        XCTAssertEqual(try passes("5", "第二分道").run, 51_789, accuracy: 2)
        XCTAssertEqual(try passes("8", "第二分道").run, 44_243, accuracy: 2)
        XCTAssertEqual(try passes("8", "神木").run, try passes("8", "神木").timetable)
        XCTAssertEqual(try passes("5", "神木").run, 53_460, "a minute after train 116 has gone")
        // Its calls are to the second.
        for number in ["1", "2", "5", "8"] {
            let train = try XCTUnwrap(schedule.trains.first { $0.number == number }), run = try XCTUnwrap(runs[number])
            for stop in train.stops.dropLast() where stop.stops {
                XCTAssertTrue(run.stops.contains { $0.arrival == stop.arrivalSecond && $0.departure == stop.departureSecond }, "\(number) \(stop.name)")
            }
        }
    }

    /// Trains 5 and 8 run all the way between Chiayi and Alishan; 1 and 2
    /// turn round at Shizilu.
    func testTheMainLinesTrainsEnds() throws {
        let line = try line(Self.main), runs = try runs(line), half = RealForestRailway.halfTrain
        for (number, from, to) in [("1", "嘉義", "十字路"), ("2", "十字路", "嘉義"), ("5", "嘉義", "阿里山"), ("8", "阿里山", "嘉義")] {
            let run = try XCTUnwrap(runs[number])
            XCTAssertEqual(run.stops[0].km, try km(from, on: line), accuracy: half + 0.01, number)
            XCTAssertEqual(run.stops[run.stops.count - 1].km, try km(to, on: line), accuracy: half + 0.01, number)
        }
        // Turned back at all three on the way up and on the way down, and on
        // the Shenmu to Alishan stretch for as long as the timetable gives.
        let shenmu = try km("神木", on: line)
        for number in ["5", "8"] {
            let run = try XCTUnwrap(runs[number])
            for turn in line.line.turnsBackAt {
                XCTAssertEqual(run.stops.filter { abs(abs($0.km - turn) - half) < 1e-9 }.count, 2, "\(number) \(turn)")
            }
            let seconds = (run.start...run.end).filter { second in run.place(at: Double(second)).map { $0.km > shenmu + half + 0.05 } ?? false }
            XCTAssertGreaterThan(seconds.count, 180, number)
        }
    }

    /// Between stations no two trains meet: single track, so one waits at a
    /// station while the other passes.
    func testTrainsMeetAtStationsAlone() throws {
        let whole = try Self.lines.map { (line: $0, runs: try runs($0)) }
        for second in stride(from: 8 * 3_600, through: 17 * 3_600, by: 20) {
            var found: [(String, RealRailways.Coordinate)] = []
            for (line, runs) in whole {
                for (number, run) in runs {
                    guard let place = run.place(at: Double(second)), !line.stationKm.contains(where: { abs($0 - place.km) < 0.3 }) else { continue }
                    found.append((number, line.shape.coordinate(atKm: place.km)))
                }
            }
            for i in found.indices {
                for j in found.indices where j > i {
                    XCTAssertGreaterThan(Self.metres(found[i].1, found[j].1), 150, "\(found[i].0) \(found[j].0) \(second)")
                }
            }
        }
    }

    // MARK: - What they are

    /// The main line's odd trains are Evi and its even ones the classic
    /// train; the branches' all the classic train; six cars each.
    func testOddTrainsAreEviOnTheMainLine() throws {
        for line in Self.lines {
            let formation = Map3DRealTrains.formation(system: "afr", line: line.line)
            for number in try runs(line).keys {
                let drawn = Map3DRealTrains.formation(of: formation, system: "afr", place: number, train: number, locked: [])
                let evi = line.line.id == Self.main && (Int(number) ?? 0) % 2 == 1
                XCTAssertEqual(drawn.key, evi ? Map3DAlishanEvi.key : "ALISHAN", "\(line.line.id) \(number)")
                XCTAssertEqual(drawn.cars, 6)
            }
        }
    }

    /// The locomotive stays at one end: behind up to Diyi Fendao, ahead to
    /// Dier Fendao, behind to Shenmu, ahead to Alishan, behind to Zhaoping;
    /// each the other way going down.
    func testTheLocomotiveStaysAtItsEnd() throws {
        let main = try line(Self.main), turns = main.line.turnsBackAt
        for (km, pushed) in [(10, true), (turns[0] - 0.1, true), (turns[0] + 0.1, false), (turns[1] - 0.1, false),
                             (turns[1] + 0.1, true), (turns[2] - 0.1, true), (turns[2] + 0.1, false), (main.shape.lengthKm - 0.1, false)] {
            XCTAssertEqual(Map3DRealTrains.isPushed(main, km: km, way: 1), pushed, "up \(km)")
            XCTAssertEqual(Map3DRealTrains.isPushed(main, km: km, way: -1), !pushed, "down \(km)")
        }
        XCTAssertFalse(Map3DRealTrains.isPushed(try line(Self.shenmu), km: 0.5, way: 1))
        XCTAssertTrue(Map3DRealTrains.isPushed(try line(Self.zhaoping), km: 0.5, way: 1))
        let thsr = try XCTUnwrap(try operations().lines(inSystem: "thsr").first)
        let other = try XCTUnwrap(RealTrainTraffic.line(thsr, of: "thsr", in: operations()))
        XCTAssertFalse(Map3DRealTrains.isPushed(other, km: 1, way: 1))
        XCTAssertFalse(Map3DRealTrains.isPushed(other, km: 1, way: -1))
    }

    /// Last car first over the same length; none of none.
    func testLastCarFirst() {
        let cars = [Map3DRealTrains.LaidCar(start: 0, length: 0.010, model: 4), .init(start: 0.0105, length: 0.013, model: 5)]
        let turned = Map3DRealTrains.lastFirst(cars)
        XCTAssertEqual(turned.map(\.model), [5, 4])
        XCTAssertEqual(turned[0].start, 0, accuracy: 1e-12)
        XCTAssertEqual(turned[1].start + turned[1].length, 0.0235, accuracy: 1e-12)
        XCTAssertTrue(Map3DRealTrains.lastFirst([]).isEmpty)
    }

    // MARK: - The station card

    func testTheStationCardsNextTrains() throws {
        func next(_ station: String, after hour: Double) throws -> [RealNextTrain] {
            try operations().service(atStationNamed: station, siteSystem: "afr_sched", after: Int(hour * 3_600), on: day, dayBefore: dayBefore).flatMap { service in
                if case .next(let trains) = service { return trains }
                return []
            }
        }
        let schedule = try XCTUnwrap(try operations().schedule(forSystem: "afr"))
        func leaves(_ number: String, _ station: String) throws -> Int {
            try XCTUnwrap(schedule.trains.first { $0.number == number }?.stops.first { $0.name == station }).departureSecond
        }
        let chiayi = try next("嘉義", after: 6)
        XCTAssertEqual(Dictionary(chiayi.map { ($0.destination, $0.second) }, uniquingKeysWith: min),
                       ["十字路": try leaves("1", "嘉義"), "阿里山": try leaves("5", "嘉義")])
        XCTAssertEqual(Set(chiayi.map(\.lineName)), ["阿里山林鐵本線"])
        let fenqihu = try next("奮起湖", after: 6)
        XCTAssertEqual(Set(fenqihu.map(\.destination)), ["十字路", "阿里山", "嘉義"])
        // At Alishan the main line's train and both branches' trains.
        XCTAssertEqual(Set(try next("阿里山", after: 9).map(\.line)), [Self.main, Self.zhaoping, Self.shenmu])
        // The main line's trains pass Shenmu; the branch's call there.
        XCTAssertEqual(Set(try next("神木", after: 9).map(\.line)), [Self.shenmu])
        XCTAssertEqual(Set(try next("沼平", after: 9).map(\.destination)), ["阿里山"])
        XCTAssertEqual(try next("第一分道", after: 9), [])
        XCTAssertEqual(try next("祝山", after: 9), [])
    }

    /// A line of several's day of trains tells no headway, as before.
    func testNoHeadwayFromSeveralLinesTrains() throws {
        for line in try operations().lines(inSystem: "afr") where line.peakHeadwaySec == nil && line.offpeakHeadwaySec == nil {
            XCTAssertNil(try operations().headway(forLine: line.id, inSystem: "afr", peak: true), line.id)
        }
        XCTAssertNotNil(try operations().headway(forLine: "THSR", inSystem: "thsr", peak: true))
    }

    // MARK: - Bought

    /// Bought, the main line's and the Shenmu Line's real trains are gone
    /// (the player's run there); the Zhaoping Line's, not sold with it, run on.
    func testBoughtItsTrainsAreThePlayers() throws {
        func lines(_ bought: Set<String>) throws -> [String] {
            RealTrainTraffic(operations: try operations(), bought: bought) { $0.latitude > 23.4 && $0.latitude < 23.6 && $0.longitude > 120.4 }
                .lines.filter { $0.system == "afr" }.map(\.line.id).sorted()
        }
        XCTAssertEqual(try lines([]), [Self.main, Self.shenmu, Self.zhaoping].sorted())
        XCTAssertEqual(try lines(["afr:AFR_ALISHAN"]), [Self.zhaoping])
        XCTAssertEqual(RealTrainTraffic.realLines(ofBought: ["trtc:BR"]), ["trtc:BR"])
        XCTAssertEqual(RealTrainTraffic.realLines(ofBought: []), [])
    }

    // MARK: - Out of shape

    /// Files with less in them: the lines as they are, and no trains, never
    /// a crash.
    func testLessThanTheWholeFile() throws {
        XCTAssertTrue(RealForestRailway.runningLines([]).isEmpty)
        let own = try operations().lines(inSystem: "afr")
        let bare = own.filter { !$0.id.hasPrefix("AFR_YARD") }
        XCTAssertEqual(RealForestRailway.runningLines(bare), bare)
        let main = try XCTUnwrap(RealForestRailway.runningLines(own).first)
        XCTAssertNil(RealForestRailway.runs(of: [], among: [], on: main, stationKm: [], lengthKm: 0))
        let one = RealDailySchedule.Train(number: "9", stops: [])
        XCTAssertTrue(RealForestRailway.trains(of: main, among: own, in: [one]).isEmpty)
        XCTAssertTrue(RealForestRailway.passingTimes(of: one, among: [one]).isEmpty)
    }

    // MARK: - The track assignment

    /// Every train of the day by its own plan, every stretch of it.
    func testEveryTrainIsBound() throws {
        let dispatch = try XCTUnwrap(Map3DRealTrainsTests.railways?.tracks?.dispatch)
        let traffic = RealTrainTraffic(operations: try operations()) { _ in true }
        var bound = 0
        for line in Self.lines {
            let legs = Map3DRealTrains.legs(of: line, traffic: traffic, dispatch: dispatch, operations: try operations())
            for (number, run) in try runs(line) {
                let own = try XCTUnwrap(legs[number], "\(line.line.id) \(number)")
                bound += 1
                for second in stride(from: run.start, to: run.end, by: 20) {
                    guard let place = run.place(at: Double(second)) else { continue }
                    XCTAssertTrue(own.contains { $0.km.contains(place.km) }, "\(number) \(second) \(place.km)")
                }
            }
        }
        XCTAssertEqual(bound, 50)
    }

    // MARK: - The 3D map

    private struct Seen { let real: Map3DRealTrains; let scene: Map3DScene; let builder: Map3DScene.Builder; let frame: RealWorldFrame }

    private func seen(at name: String) throws -> Seen {
        let station = try XCTUnwrap(try operations().lines(inSystem: "afr").flatMap(\.stations).first { $0.name == name })
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: station.latitude, longitudeDegrees: station.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: station.latitude, longitude: station.longitude)
        let scene = Map3DScene(world: world, focus: (at.x, at.y), railways: try XCTUnwrap(Map3DRealTrainsTests.railways))
        return Seen(real: try XCTUnwrap(scene.realTrains), scene: scene,
                    builder: Map3DScene.Builder(originX: scene.originX, originY: scene.originY, region: scene.region, world: world), frame: frame)
    }

    /// At each station named, the trains in view on the 3D map: on their
    /// assigned track, by the place the 2D map has them, in one piece,
    /// the right train the right way round.
    func testOnThe3DMapAtChiayi() throws { try checkOnThe3DMap("嘉義", ["1", "2", "5", "8"]) }
    func testOnThe3DMapAtFenqihu() throws { try checkOnThe3DMap("奮起湖", ["1", "2", "5", "8"]) }
    func testOnThe3DMapAtDiyiFendao() throws { try checkOnThe3DMap("第一分道", ["5", "8"]) }
    func testOnThe3DMapAtDierFendao() throws { try checkOnThe3DMap("第二分道", ["5", "8"]) }
    func testOnThe3DMapAtErwanping() throws { try checkOnThe3DMap("二萬平", ["5", "8"]) }
    func testOnThe3DMapAtShenmu() throws { try checkOnThe3DMap("神木", ["5", "8", "110", "111"]) }
    func testOnThe3DMapAtAlishan() throws { try checkOnThe3DMap("阿里山", ["5", "8", "110", "41"]) }
    func testOnThe3DMapAtZhaoping() throws { try checkOnThe3DMap("沼平", ["41", "42"]) }

    private func checkOnThe3DMap(_ name: String, _ sets: [String]) throws {
        let pack = Map3DModelPack.standard
        let seen = try seen(at: name), real = seen.real
        for (index, line) in real.traffic.lines.enumerated() where line.system == "afr" {
            for (number, run) in try runs(line) where sets.contains(number) {
                guard let stationKm = try? km(name, on: line) else { continue }
                var shown = 0, asked = 0, routed = 0, farthest: Float = 0, gap: Float = 0, step: Float = 0, stepAt = 0.0, turning: Float = 0
                var last: [Map3DPoint]?
                let cars = Map3DRealTrains.cars(of: .init(key: number == "1" || number == "5" ? Map3DAlishanEvi.key : "ALISHAN", cars: 6), hasModels: true, models: pack)
                for second in run.start...run.end {
                    guard let place = run.place(at: Double(second)), abs(place.km - stationKm) < 0.45 else { last = nil; continue }
                    let way = place.towardKm >= place.km ? 1.0 : -1.0
                    let laid = Map3DRealTrains.isPushed(line, km: place.km, way: way) ? Map3DRealTrains.lastFirst(cars.cars) : cars.cars
                    let front = min(max(place.km + way * cars.length / 2, 0), line.shape.lengthKm)
                    let legs = real.legs[index][number]
                    let middles = laid.compactMap { car -> Map3DPoint? in
                        let km = front - way * (car.start + car.length / 2)
                        asked += 1
                        let point = real.railPoint(line: index, atKm: km, way: way, ring: nil, bound: legs)
                        if let point {
                            shown += 1
                            let c = line.shape.coordinate(atKm: km), at = seen.frame.worldPosition(latitude: c.latitude, longitude: c.longitude)
                            farthest = max(farthest, Map3DRealTrains.Laid.across(point, seen.builder.point(x: at.x, y: at.y, height: 0)))
                            if let path = legs?.first(where: { $0.km.contains(km) })?.path,
                               real.tracks[index].contains(where: { t in t.km.lastIndex { $0 <= km }.map { t.routes[path]?.at($0) != nil } ?? false }) { routed += 1 }
                        }
                        return point
                    }
                    if middles.count == laid.count {
                        // The locomotive first, whichever way it goes.
                        let order = Map3DRealTrains.isPushed(line, km: place.km, way: way) ? middles.reversed() : middles
                        for (a, b) in zip(order, order.dropFirst()) { gap = max(gap, (a - b).length) }
                        if let last { 
                            // In one second; its far end stands where the
                            // tail's two tracks have parted, so it changes
                            // track as it turns back.
                            let turns = line.line.turnsBackAt.contains { abs($0 - place.km) < 0.1 }
                            for (a, b) in zip(order, last) {
                                let moved = (a - b).length
                                if turns { turning = max(turning, moved) } else if moved > step { (step, stepAt) = (moved, Double(second)) }
                            }
                        }
                        last = order
                    } else { last = nil }
                }
                XCTAssertGreaterThan(asked, 6 * 60, "\(name) \(number)")
                XCTAssertEqual(shown, asked, "\(name) \(number): every car of it drawn")
                XCTAssertEqual(routed, asked, "\(name) \(number): on its assigned track")
                // A coach is 13 m and the locomotive 10.4.
                XCTAssertLessThan(gap, 13.8, "\(name) \(number): in one piece")
                XCTAssertLessThan(step, 7.5, "\(name) \(number) \(stepAt): no jump")
                XCTAssertLessThan(turning, 11, "\(name) \(number): where it turns back")
                XCTAssertLessThan(farthest, 60, "\(name) \(number): by the 2D map's place")
            }
        }
    }

    /// Drawn: near Shenmu train 5 is Evi, six cars, its driving trailer first
    /// while the locomotive pushes up to Shenmu, and its locomotive first on
    /// to Alishan; lamps at its two ends; where the follow camera has it.
    func testEviPushedAndPulledAtShenmu() throws {
        let seen = try seen(at: "神木"), real = seen.real, pack = Map3DModelPack.standard
        let line = try line(Self.main), run = try XCTUnwrap(try runs(line)["5"]), turn = try km("神木", on: line)
        let id = RealTrainID(system: "afr", line: Self.main, place: "5")
        func second(_ km: Double) throws -> Double {
            Double(try XCTUnwrap((run.start...run.end).first { run.place(at: Double($0)).map { $0.km >= km } ?? false }))
        }
        for (at, first) in [(try second(turn - 0.2), "tail"), (try second(turn + 0.2), "head")] {
            let pose = try XCTUnwrap(real.pose(of: id, second: at, day: day, dayBefore: dayBefore, models: pack))
            var frame = Map3DTrains.Frame()
            real.add(to: &frame, second: at, day: day, dayBefore: dayBefore, models: pack, eye: pose.nose)
            let cars = frame.instances.map { pack.models[$0.model].name }.filter { $0.hasPrefix("set-\(Map3DAlishanEvi.key)-") }
            XCTAssertEqual(cars, first == "tail" ? ["tail", "car", "car", "car", "car", "head"].map { "set-\(Map3DAlishanEvi.key)-\($0)" }
                : ["head", "car", "car", "car", "car", "tail"].map { "set-\(Map3DAlishanEvi.key)-\($0)" })
            XCTAssertEqual(pose.length, 75.4, accuracy: 0.1)
            let lead = try XCTUnwrap(frame.instances.first { pack.models[$0.model].name.hasSuffix("-\(first)") })
            let place = Map3DPoint(lead.transform[12], lead.transform[13], lead.transform[14])
            XCTAssertLessThan((place - pose.nose).length, 14, "its first car at the front")
            // The first car's own front, +x of a head and -x of a turned tail.
            let ends = frame.ends.filter { pack.models[frame.instances[$0.instance].model].name.hasPrefix("set-\(Map3DAlishanEvi.key)") }
            XCTAssertEqual(ends.map(\.isTail), [false, true])
            let forward = Map3DPoint(lead.transform[0], 0, lead.transform[2]).normalized ?? pose.forward
            let along = forward.x * pose.forward.x + forward.z * pose.forward.z
            XCTAssertEqual(ends[0].atFront, along > 0, "its white lamps ahead")
            // The free end of either set's end car faces out: a trailer's is
            // its -x end (``Map3DTrainSet``), so it runs that end first.
            XCTAssertGreaterThan(abs(along), 0.99)
        }
        // The narrow gauge under it, and on the ground or its viaducts.
        XCTAssertEqual(Map3DTrackGauge.drawn(realLine: "afr_sched", map: 1.067).map { Double($0) }, [0.762].map { Double(Float($0)) })
        let index = try XCTUnwrap(real.traffic.lines.firstIndex { $0.line.id == Self.main })
        for km in stride(from: turn - 0.4, through: turn + 0.4, by: 0.02) {
            let point = try XCTUnwrap(real.railPoint(line: index, atKm: km, way: 1, ring: nil, bound: real.legs[index]["5"]))
            XCTAssertGreaterThan(point.y, 0, "\(km)")
            XCTAssertLessThan(point.y, 40, "\(km)")
        }
    }

    /// The idle mode's words for its trains.
    func testTheIdleModesCaption() throws {
        let railways = try XCTUnwrap(Map3DRealTrainsTests.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 23.5, longitudeDegrees: 120.8)))))
        let trains = AmbientRealTrains(traffic: RealTrainTraffic(operations: try operations()) { $0.latitude > 23.4 && $0.latitude < 23.6 && $0.longitude > 120.4 },
                                       operations: try operations(), frame: frame, railways: railways)
        func caption(_ line: String, _ number: String, _ second: Double, _ language: DisplayLanguage) -> String? {
            trains.caption(of: RealTrainID(system: "afr", line: line, place: number), at: second, on: day, dayBefore: dayBefore, language: language)
        }
        XCTAssertEqual(caption(Self.main, "5", 53_000, .traditionalChinese), "阿里山林鐵本線 往阿里山")
        XCTAssertEqual(caption(Self.main, "8", 42_700, .traditionalChinese), "阿里山林鐵本線 往嘉義")
        XCTAssertEqual(caption(Self.main, "1", 40_000, .traditionalChinese), "阿里山林鐵本線 往十字路")
        XCTAssertEqual(caption(Self.main, "5", 53_000, .english)?.hasSuffix("to Alishan"), true)
        XCTAssertNil(caption(Self.main, "5", 3_600, .english))
        let line = try XCTUnwrap(trains.traffic.lines.first { $0.line.id == Self.main })
        XCTAssertEqual(trains.traffic.number(of: line, place: "5"), "5", "its own number, not its place in the day")
    }

    /// The Android app's port (`RealForestRailwayEngineTest`) makes the same
    /// lines and runs of the same files.
    func testTheSameAsAndroid() throws {
        func micro(_ value: Double) -> String { String(Int64((value * 1_000_000).rounded())) }
        var text = ""
        for line in Self.lines {
            text += "L|\(line.line.id)|\(line.line.name)|\(micro(line.shape.lengthKm))|\(line.shape.points.count)\n"
            for (station, km) in zip(line.line.stations, line.stationKm) { text += "S|\(station.name)|\(micro(km))\n" }
            text += "T|" + line.line.turnsBackAt.map(micro).joined(separator: ",") + "\n"
            for km in stride(from: 0, through: line.shape.lengthKm, by: 0.25) {
                let at = line.shape.coordinate(atKm: km)
                text += "P|\(micro(at.latitude))|\(micro(at.longitude))\n"
            }
            guard case .daily(let runs) = line.schedule else { return XCTFail("no day of trains") }
            for index in runs.runs.indices {
                let run = runs.runs[index]
                text += "R|\(runs.key(index))|\(run.yieldsAtEnd)|" + run.stops.map { "\(micro($0.km)),\($0.arrival),\($0.departure)" }.joined(separator: ";") + "\n"
            }
        }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        XCTAssertEqual(String(hash, radix: 16), "8cba6185f34e4eac", "\(text.count) characters")
    }
}
