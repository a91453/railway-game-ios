import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1159: on the Alishan Forest Railway the locomotive stays at one
/// end of its train, pushing where the real one pushes
/// (`afr-push-pull-0913.md`); every other line's trains are drawn first car
/// first as before.
@MainActor
final class Map3DPushPullTests: XCTestCase {
    private var pack: Map3DModelPack { .standard }

    /// The reference's table, leg by leg: 18 stops, the zigzags at 5, 7
    /// and 16 from Chiayi.
    func testTheTable() {
        let line = Map3DPushPull.Line(places: [:], zigzags: [5, 7, 16])
        // Chiayi to Dijiu Fendao: pushed up, pulled down.
        XCTAssertEqual(line.locomotiveLeads(from: 0, to: 1), false)
        XCTAssertEqual(line.locomotiveLeads(from: 4, to: 5), false)
        XCTAssertEqual(line.locomotiveLeads(from: 5, to: 4), true)
        // Dijiu Fendao to Dier Fendao: pulled up, pushed down.
        XCTAssertEqual(line.locomotiveLeads(from: 5, to: 6), true)
        XCTAssertEqual(line.locomotiveLeads(from: 6, to: 7), true)
        XCTAssertEqual(line.locomotiveLeads(from: 7, to: 6), false)
        XCTAssertEqual(line.locomotiveLeads(from: 6, to: 5), false)
        // Dier Fendao by Erwanping to Shenmu: pushed up, pulled down.
        XCTAssertEqual(line.locomotiveLeads(from: 7, to: 8), false)
        XCTAssertEqual(line.locomotiveLeads(from: 15, to: 16), false)
        XCTAssertEqual(line.locomotiveLeads(from: 16, to: 15), true)
        XCTAssertEqual(line.locomotiveLeads(from: 8, to: 7), true)
        // Shenmu to Alishan: pulled up though it climbs, pushed down.
        XCTAssertEqual(line.locomotiveLeads(from: 16, to: 17), true)
        XCTAssertEqual(line.locomotiveLeads(from: 17, to: 16), false)
        // A run that passes stops between its calls, within one leg.
        XCTAssertEqual(line.locomotiveLeads(from: 0, to: 5), false)
        XCTAssertEqual(line.locomotiveLeads(from: 15, to: 8), true)
        XCTAssertNil(line.locomotiveLeads(from: 3, to: 3))
    }

    /// The leg a train between two of the line's stations is on, by the
    /// stations' names, and whether the real locomotive leads there going
    /// up: written out here from the reference's table, not worked out as
    /// ``Map3DPushPull`` does.
    private static let legs: [(stops: [String], pulledUp: Bool)] = [
        (["嘉義", "北門", "鹿麻產", "竹崎", "樟腦寮", "獨立山", "梨園寮", "交力坪", "水社寮", "奮起湖", "多林", "十字路", "屏遮那", "第一分道"], false),
        (["第一分道", "第二分道"], true),
        (["第二分道", "二萬平", "神木"], false),
        (["神木", "阿里山"], true),
    ]

    /// A whole day of the bought line, minute by minute: every train
    /// between two calls has its locomotive where the table puts it, a
    /// train standing at a call has it where it had it coming in, and the
    /// ends swap only as GameCore turns the train back.
    func testADayOfTheAlishanLine() throws {
        let session = try AlishanSaleTests.game()
        let sale = try XCTUnwrap(session.buyableRealLines.first { $0.id == AlishanSaleTests.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: sale)), session.message?.text ?? "")
        var world = session.world
        let bought = try XCTUnwrap(world.acquisition(of: AlishanSaleTests.id))
        let (line, stops) = try XCTUnwrap(Map3DPushPull.line(of: bought, in: world))
        let names = line.stops.map { world.station(id: $0)?.name ?? "" }
        XCTAssertEqual(stops.zigzags.map { place in names[line.stops.firstIndex { stops.places[$0] == place } ?? 0] }, AlishanSaleTests.zigzags)
        let order = Array(Set(Self.legs.flatMap(\.stops)))
        XCTAssertEqual(Set(order), Set(names), "the table names every stop of the line")

        func name(_ station: StationID) -> String { world.station(id: station)?.name ?? "" }
        /// What the table says of a train from `from` to `to`.
        func table(from: String, to: String) -> Bool? {
            for leg in Self.legs {
                guard let a = leg.stops.firstIndex(of: from), let b = leg.stops.firstIndex(of: to), a != b else { continue }
                return (b > a) == leg.pulledUp
            }
            return nil
        }
        /// Where the train's head and its tail are on the map.
        func ends(_ train: Train) -> (head: WorldVector, tail: WorldVector)? {
            guard let head = train.position.flatMap({ world.location(of: $0) }), let (traversal, offset) = TrainTrackReach.tail(of: train, in: world),
                  let tail = world.location(of: .onEdge(traversal, offset: offset)) else { return nil }
            return (WorldVector(head.position.plan), WorldVector(tail.position.plan))
        }
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var seen: Set<String> = []
        var last: [TrainID: (leads: Bool, execution: TimetableExecution?, ends: (head: WorldVector, tail: WorldVector)?)] = [:]
        var checked = 0, swaps = 0, stood = 0, turned = 0
        for minute in 0..<(24 * 60) {
            try world.advance(ticks: 1)
            let pushed = Map3DPushPull.pushed(in: world)
            for id in line.assignedTrains {
                guard let train = world.train(id: id), train.position != nil else { last[id] = nil; continue }
                // A train with no run yet (standing in its depot before
                // its first, its timetable empty) is drawn as before.
                guard let leads = Map3DPushPull.locomotiveLeads(train, on: stops) else {
                    XCTAssertNil(train.execution, "minute \(minute) train \(id.rawValue): in service, \(train.timetable.count) calls")
                    XCTAssertFalse(pushed.contains(id))
                    last[id] = nil
                    continue
                }
                XCTAssertEqual(pushed.contains(id), !leads)
                let timetable = train.timetable
                if case .travellingToStop(let stop, _)? = train.execution, stop > 0,
                   let expected = table(from: name(timetable[stop - 1].station), to: name(timetable[stop].station)) {
                    XCTAssertEqual(leads, expected, "minute \(minute): \(name(timetable[stop - 1].station)) → \(name(timetable[stop].station))")
                    seen.insert("\(name(timetable[stop - 1].station))→\(name(timetable[stop].station)) \(leads ? "pulled" : "pushed")")
                    checked += 1
                }
                if let before = last[id], before.leads != leads {
                    // The ends swapped: the train left a call that turns it
                    // back since the minute before.
                    swaps += 1
                    XCTAssertNotEqual(before.execution, train.execution, "minute \(minute): swapped while nothing happened")
                    if case .waitingAtStop? = train.execution, case .waitingAtStop? = before.execution, before.execution?.stop == train.execution?.stop {
                        XCTFail("minute \(minute): swapped standing at a call")
                    }
                }
                // The locomotive is where it was on a train that has not
                // moved: the same end leads a train standing as it stood,
                // the other end one GameCore turned round where it stands.
                let now = ends(train)
                if let before = last[id], let was = before.ends, let now, (was.head - was.tail).length > 20 * metre {
                    if (now.head - was.head).length < metre, (now.tail - was.tail).length < metre {
                        stood += 1
                        XCTAssertEqual(leads, before.leads, "minute \(minute) train \(id.rawValue): standing, \(String(describing: train.execution))")
                    } else if (now.head - was.tail).length < metre, (now.tail - was.head).length < metre {
                        turned += 1
                        XCTAssertNotEqual(leads, before.leads, "minute \(minute) train \(id.rawValue): turned round, \(String(describing: train.execution))")
                    }
                }
                last[id] = (leads, train.execution, now)
            }
        }
        XCTAssertGreaterThan(checked, 500)
        XCTAssertGreaterThan(swaps, 20)
        XCTAssertGreaterThan(stood, 100)
        print("PUSHPULL checked \(checked) swaps \(swaps) stood \(stood) turned \(turned) seen \(seen.sorted())")
        // Every leg seen both ways, pushed and pulled as the table has it.
        for expected in ["嘉義→北門 pushed", "北門→嘉義 pulled", "第一分道→第二分道 pulled", "第二分道→第一分道 pushed", "第二分道→二萬平 pushed",
                         "二萬平→第二分道 pulled", "神木→阿里山 pulled", "阿里山→神木 pushed"] {
            XCTAssertTrue(seen.contains(expected), "\(expected) not seen in \(seen.sorted())")
        }
    }

    /// The Debug app's screenshots: a train found just short of Dijiu
    /// Fendao on its way in, pushed, and one just out of it, pulled.
    func testTheScreenshotsFindATrainIntoAndOutOfTheZigzag() async throws {
        for (leaving, pushed) in [(false, true), (true, false)] {
            let session = try AlishanSaleTests.game()
            XCTAssertTrue(session.buyForScreenshot(AlishanSaleTests.id), session.message?.text ?? "")
            let started = Date()
            let found = await session.followAtZigzagForScreenshot(on: AlishanSaleTests.id, stop: "第一分道", leaving: leaving)
            let train = try XCTUnwrap(found, "leaving \(leaving)")
            print("PUSHPULL shot leaving \(leaving): \(Date().timeIntervalSince(started)) s, at \(session.world.clock.now.seconds)")
            XCTAssertEqual(Map3DPushPull.pushed(in: session.world).contains(train), pushed, "leaving \(leaving)")
            XCTAssertEqual(session.world.clock.speed, .paused)
        }
    }

    /// A line whose foot or a zigzag the player renamed is drawn as before.
    func testARenamedLineIsLeftAlone() throws {
        let session = try AlishanSaleTests.game()
        let sale = try XCTUnwrap(session.buyableRealLines.first { $0.id == AlishanSaleTests.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: sale)), session.message?.text ?? "")
        var world = session.world
        let bought = try XCTUnwrap(world.acquisition(of: AlishanSaleTests.id))
        XCTAssertNotNil(Map3DPushPull.line(of: bought, in: world))
        let shenmu = try XCTUnwrap(world.stations.first { $0.name == "神木" })
        try world.renameStation(shenmu.id, to: "Sacred Tree")
        XCTAssertNil(Map3DPushPull.line(of: bought, in: world))
        XCTAssertEqual(Map3DPushPull.pushed(in: world), [])
    }

    /// A straight line from A to B with a six-car train of `type` on it.
    private func world(type: TrainType) throws -> (GameWorld, TrainID) {
        var world = try makeWorld(width: 128_000, height: 65_536, balance: 100_000_000)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 32_768))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 118_784, y: 32_768))
        // The forest railway's own track, as its trains need (decision 970).
        let edge = try world.buildTrackEdge(from: a, to: b, mountain: true, gauge: .forest)
        let alpha = try world.buildStation(named: "A", at: PlanPoint(x: 8_192, y: 33_280)).id
        try world.addTrackPlatform(alpha, on: edge, from: 0, to: 8_192)
        let beta = try world.buildStation(named: "B", at: PlanPoint(x: 110_592, y: 33_280)).id
        try world.addTrackPlatform(beta, on: edge, from: 106_000, to: 114_688)
        let line = try world.createLine(named: "Line", stops: [alpha, beta]).id
        let train = try world.purchaseTrain(named: "Train 1").id
        try world.setTrainType(train, to: type)
        try world.setTrainCars(train, to: 6)
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 64_000))
        try world.assignTrain(train, to: line)
        return (world, train)
    }

    private func frame(_ world: GameWorld, pushed: Set<TrainID> = []) throws -> Map3DTrains.Frame {
        let scene = Map3DScene(world: world), heights = Map3DTrains.Heights(world: world)
        let motion = TrainMotion(world: world, time: 0).pushing(pushed)
        let boxes = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil)
        let first = try XCTUnwrap(boxes.boxes.vertices.first?.position)
        return Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: first + Map3DPoint(0, 100, 0))
    }

    /// Pushed, the same train stands on the same track, its coaches ahead
    /// and its locomotive last, every car facing as it did: the first
    /// coach's lamps white ahead, the locomotive's red behind.
    func testAPushedTrainIsLaidLastCarFirst() throws {
        let (world, train) = try world(type: .alishan)
        // A train of no bought line is never pushed.
        XCTAssertEqual(Map3DPushPull.pushed(in: world), [])
        XCTAssertEqual(TrainMotion(world: world, time: 0).runs.map(\.pushed), [false])
        let pulled = try frame(world), pushed = try frame(world, pushed: [train])
        func names(_ frame: Map3DTrains.Frame) -> [String] { frame.instances.map { pack.models[$0.model].name } }
        XCTAssertEqual(names(pulled), ["set-ALISHAN-head"] + Array(repeating: "set-ALISHAN-car", count: 4) + ["set-ALISHAN-tail"])
        XCTAssertEqual(names(pushed), Array(names(pulled).reversed()))
        // Along the track: the train runs toward +x of the world.
        func x(_ instance: Map3DInstance) -> Float { instance.transform[12] }
        func facing(_ instance: Map3DInstance) -> Float { instance.transform[0] }
        let way = x(pulled.instances[0]) - x(pulled.instances[5])
        XCTAssertNotEqual(way, 0)
        for car in 0..<6 {
            // Every car of the pulled train faces the way it runs (the
            // last coach is a model of its own, not the head turned).
            XCTAssertGreaterThan(facing(pulled.instances[car]) * way, 0, "car \(car) pulled")
            // Pushed, each faces back: the train is the one that came in,
            // running out the other way.
            XCTAssertLessThan(facing(pushed.instances[car]) * way, 0, "car \(car) pushed")
        }
        // The locomotive behind every coach, the cars in order.
        let places = pushed.instances.map { x($0) * (way > 0 ? 1 : -1) }
        XCTAssertEqual(places, places.sorted(by: >), "front to back")
        // The same length of track under it.
        func span(_ frame: Map3DTrains.Frame) -> Float { abs(x(frame.instances[0]) - x(frame.instances[5])) }
        XCTAssertEqual(span(pushed), span(pulled), accuracy: 3)
        // The lamps: white at the leading coach's outer end, red at the
        // locomotive's nose.
        XCTAssertEqual(pulled.ends, [Map3DTrainLights.End(instance: 0, atFront: true, isTail: false),
                                     Map3DTrainLights.End(instance: 5, atFront: false, isTail: true)])
        XCTAssertEqual(pushed.ends, [Map3DTrainLights.End(instance: 0, atFront: false, isTail: false),
                                     Map3DTrainLights.End(instance: 5, atFront: true, isTail: true)])
        // The follow camera's head is the leading end either way.
        XCTAssertEqual(pushed.heads.map(\.train), [train])
        XCTAssertEqual(pushed.heads[0].forward.x, pulled.heads[0].forward.x, accuracy: 0.001)
    }

    /// A set whose last car is its head car turned round (a multiple
    /// unit), and a steam locomotive with its tender: laid last car first
    /// they are the same train seen from the other end.
    func testBackToFrontKeepsEachGap() {
        let cars = [Map3DModelPack.LaidCar(model: 1, length: 10, gap: 0), Map3DModelPack.LaidCar(model: 2, length: 6, gap: 0.6),
                    Map3DModelPack.LaidCar(model: 3, length: 20, gap: 0.6), Map3DModelPack.LaidCar(model: 4, length: 20, gap: 0)]
        XCTAssertEqual(Map3DTrains.backToFront(cars), [
            Map3DModelPack.LaidCar(model: 4, length: 20, gap: 0.6), Map3DModelPack.LaidCar(model: 3, length: 20, gap: 0.6),
            Map3DModelPack.LaidCar(model: 2, length: 6, gap: 0), Map3DModelPack.LaidCar(model: 1, length: 10, gap: 0),
        ])
        XCTAssertEqual(Map3DTrains.backToFront(Map3DTrains.backToFront(cars)), cars)
    }

    /// Only a line with a foot: no other real line, zigzag or not, and so
    /// no train of any other line, is pushed.
    func testOnlyTheAlishanLineHasAFoot() {
        XCTAssertEqual(RealBranchLine.zigzags.filter { $0.value.foot != nil }.map(\.key), ["afr:AFR_ALISHAN"])
        XCTAssertEqual(RealBranchLine.zigzags["afr:AFR_ALISHAN"]?.foot, "嘉義")
    }
}
