import Foundation
@testable import GameCore
import XCTest

/// Fare classes and load limits (decision 1138): each train type has what
/// its riders pay against the trip's fare and how full a train of it gets
/// against its rating; a train takes its type's when it is bought or
/// changes type, a train saved before keeps the fare itself and what it
/// took, and fewer set out on a line of dearer trains. Every expectation is
/// worked out by hand from the rules.
final class TrainFareClassTests: XCTestCase {
    private let a = StationID(rawValue: 1), b = StationID(rawValue: 2)
    private let line = LineID(rawValue: 1)

    // MARK: - The catalog

    func testEachTypesFareClassAndLoadLimit() {
        let expected: [String: (fareClass: Int64, loadLimit: Int64)] = [
            // The reference's types, the era's steam train, Taipei Metro's
            // C381 and the high-speed set are as they were.
            "A": (1_000, 1_100), "B": (1_000, 1_100), "C": (1_000, 1_100), "L": (1_000, 1_100), "D": (1_000, 1_100),
            "APM": (1_000, 1_100), "MAGLEV": (1_000, 1_100), "SKYRAIL": (1_000, 1_100), "MONORAIL": (1_000, 1_100),
            "STEAM": (1_000, 1_100), "C381": (1_000, 1_100), "HSR": (1_000, 1_000),
            // The railway's commuter trains crowd.
            "EMU800": (1_000, 1_500), "KEIKYU1000": (1_000, 1_500), "DR1000": (1_000, 1_500), "JREAST20": (1_000, 1_500),
            // The Chu-Kuang's fare, with standing tickets.
            "E200CK": (1_200, 1_100), "E500CK": (1_200, 1_100), "R100CK": (1_200, 1_100), "R200CK": (1_200, 1_100),
            // The Tze-Chiang's fare: with standing tickets, and all reserved.
            "EMU100": (1_550, 1_100), "PUSHPULL": (1_550, 1_100), "DR3100": (1_550, 1_100),
            "EMU3000": (1_550, 1_000), "TAROKO": (1_550, 1_000), "PUYUMA": (1_550, 1_000),
            // The sightseeing and mountain trains sell their seats, dear.
            "HAIFENG": (1_800, 1_000), "SHANLAN": (1_800, 1_000), "BLUE": (1_800, 1_000),
            "STAR": (2_000, 1_000), "SUMMER": (2_000, 1_000), "ALISHAN": (2_000, 1_000), "MINGRI": (2_500, 1_000),
        ]
        XCTAssertEqual(Set(TrainType.allCases.map(\.rawValue)), Set(expected.keys), "every type is listed here")
        for type in TrainType.allCases {
            XCTAssertEqual(type.fareClass, expected[type.rawValue]?.fareClass, type.rawValue)
            XCTAssertEqual(type.loadLimit, expected[type.rawValue]?.loadLimit, type.rawValue)
            XCTAssertTrue(Train.fareClasses.contains(type.fareClass) && Train.loadLimits.contains(type.loadLimit), type.rawValue)
        }
        // 1.75 and 2.27 over the local train's 1.46 a kilometre, to the
        // nearest twentieth.
        XCTAssertEqual((1_750 * 1_000 / 1_460 + 25) / 50 * 50, 1_200)
        XCTAssertEqual((2_270 * 1_000 / 1_460 + 25) / 50 * 50, 1_550)
        XCTAssertEqual(Train.fareClass(of: nil), 1_000)
        XCTAssertEqual(Train.loadLimit(of: nil), 1_100)
    }

    // MARK: - A train's own

    private func plain() throws -> GameWorld {
        try GameWorld(bounds: WorldBounds(width: 1_000_000, height: 200_000), economy: fixtureEconomy(balance: 1_000_000_000_000, costs: testCosts),
                      clock: GameClock(speed: .normal))
    }

    func testATrainTakesItsTypesWhenBoughtAndWhenItChangesType() throws {
        var world = try plain()
        let standard = try world.purchaseTrain(named: "S")
        XCTAssertEqual([standard.fareClass, standard.loadLimit, standard.capacity], [1_000, 1_100, 352])
        let express = try world.purchaseTrain(named: "E", as: .emu3000)
        XCTAssertEqual([express.fareClass, express.loadLimit], [1_550, 1_000])
        try world.setTrainCars(express.id, to: 12)
        XCTAssertEqual(world.train(id: express.id)?.capacity, 540, "its seats: 12 cars of 45")
        try world.setTrainType(standard.id, to: .emu800)
        try world.setTrainCars(standard.id, to: 8)
        let commuter = try XCTUnwrap(world.train(id: standard.id))
        XCTAssertEqual([commuter.fareClass, commuter.loadLimit, commuter.capacity], [1_000, 1_500, 1_800], "8 cars of 150, half as many again")
        try world.setTrainType(standard.id, to: .mingRi)
        XCTAssertEqual(world.train(id: standard.id).map { [$0.fareClass, $0.loadLimit, $0.capacity] }, [2_500, 1_000, 208])
        try world.setTrainType(standard.id, to: nil)
        XCTAssertEqual(world.train(id: standard.id).map { [$0.fareClass, $0.loadLimit, $0.capacity] }, [1_000, 1_100, 8 * 352])
        // As they were: a six-car A train, and a high-speed set.
        XCTAssertEqual(Train.capacity(rated: 6 * 310, loadLimit: TrainType.a.loadLimit), 2_046)
        XCTAssertEqual(Train.capacity(rated: 8 * 80, loadLimit: TrainType.highSpeed.loadLimit), 640)
    }

    // MARK: - Saves

    /// A train of a save before version 119 holds neither: it charges the
    /// fare itself and takes what it took, whatever its type; set to the
    /// type it already is it keeps them, and to another it takes that
    /// type's.
    func testATrainSavedBeforeKeepsWhatItHad() throws {
        var world = try plain()
        let id = try world.purchaseTrain(named: "E", as: .emu3000).id
        let high = try world.purchaseTrain(named: "H", as: .highSpeed).id
        let metro = try world.purchaseTrain(named: "M", as: .a).id
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(SavedGame(world: world))) as? [String: Any])
        var saved = try XCTUnwrap(object["world"] as? [String: Any])
        var trains = try XCTUnwrap(saved["trains"] as? [[String: Any]])
        XCTAssertEqual(trains[0]["fareClass"] as? Int, 1_550)
        XCTAssertEqual(trains[0]["loadLimit"] as? Int, 1_000)
        XCTAssertNil(trains[1]["fareClass"], "the high-speed set's are what they were: not written")
        XCTAssertNil(trains[1]["loadLimit"])
        XCTAssertNil(trains[2]["fareClass"], "and a metro train's")
        XCTAssertNil(trains[2]["loadLimit"])
        // The current save reads back as it is.
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world, world)

        trains[0]["fareClass"] = nil
        trains[0]["loadLimit"] = nil
        saved["trains"] = trains
        object["world"] = saved
        object["saveVersion"] = 118
        var old = try JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: object)).world
        XCTAssertEqual(old.train(id: id).map { [$0.fareClass, $0.loadLimit] }, [1_000, 1_100], "an EMU3000 of before: the fare itself, 1.1 times its rating")
        XCTAssertEqual(old.train(id: high).map { [$0.fareClass, $0.loadLimit] }, [1_000, 1_000])
        XCTAssertEqual(old.train(id: metro).map { [$0.fareClass, $0.loadLimit] }, [1_000, 1_100])
        // Written again, it still holds neither, and reads the same.
        let again = try JSONEncoder().encode(SavedGame(world: old))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: again).world, old)
        try old.setTrainType(id, to: .emu3000)
        XCTAssertEqual(old.train(id: id).map { [$0.fareClass, $0.loadLimit] }, [1_000, 1_100], "the type it is: nothing changes")
        try old.setTrainType(id, to: .taroko)
        XCTAssertEqual(old.train(id: id).map { [$0.fareClass, $0.loadLimit] }, [1_550, 1_000])
    }

    func testAFareClassOrLoadLimitOutOfRangeIsRefused() throws {
        var world = try plain()
        try world.purchaseTrain(named: "E", as: .emu3000)
        for (key, value) in [("fareClass", 99), ("fareClass", 10_001), ("loadLimit", 999), ("loadLimit", 2_001)] {
            var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(SavedGame(world: world))) as? [String: Any])
            var saved = try XCTUnwrap(object["world"] as? [String: Any])
            var trains = try XCTUnwrap(saved["trains"] as? [[String: Any]])
            trains[0][key] = value
            saved["trains"] = trains
            object["world"] = saved
            XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: object)), "\(key) \(value)")
        }
    }

    /// The fixture: an EMU3000 bought under version 119 and one as a save
    /// before held it, on one line, run a day and a little.
    func testTheVersion119SaveKeepsItsFareClasses() throws {
        var world = try demandWorld(.emu3000)
        let old = try world.purchaseTrain(named: "Old", as: .emu3000).id
        try world.setTrainCars(old, to: 4)
        let index = try XCTUnwrap(world.trains.firstIndex { $0.id == old })
        world.trains[index].fareClass = Train.standardFareClass
        world.trains[index].loadLimit = Train.legacyLoadLimit(of: .emu3000)
        try world.assignTrain(old, to: line)
        try world.advance(ticks: 1_442)

        // The file is version 119's, whatever this build writes: never
        // written again under a later version's name.
        let url = SavedGameTests.fixtures.appendingPathComponent("v119-fare-class.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["FARE_CLASS_SAVE_NEW"] != nil, SavedGame.currentVersion == 119 {
            try encoder.encode(SavedGame(world: world)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"saveVersion\" : 119"), "the fixture is a version 119 save")
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded.trains.map(\.type), [.emu3000, .emu3000])
        XCTAssertEqual(loaded.trains.map(\.fareClass), [1_550, 1_000])
        XCTAssertEqual(loaded.trains.map(\.loadLimit), [1_000, 1_100])
        XCTAssertEqual(loaded.trains.map(\.capacity), [180, 198])
        XCTAssertEqual(loaded.fareClass(ofLine: line), 1_275)
        XCTAssertGreaterThan(loaded.financeReport(.day).previous.fareRevenue, .zero)
        // It runs on as the game it was saved from.
        try loaded.advance(ticks: 1_440)
        try world.advance(ticks: 1_440)
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(try encoder.encode(SavedGame(world: loaded)), try encoder.encode(SavedGame(world: world)))
    }

    // MARK: - Fares at boarding

    /// A and B, 6 km apart on 1,067 mm track, a line between them and a
    /// train of `type` standing at A with its doors about to open, in a
    /// company that keeps books.
    private func boardingWorld(_ type: TrainType?, cars: Int = 4, legacy: Bool = false) throws -> GameWorld {
        var world = try plain()
        let y: Int64 = 100_000
        let x: [Int64] = [100_000, 100_000 + 6_000 * WorldCoordinate.unitsPerMetre]
        let nodes = try x.map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: y)) }
        let edge = try world.buildTrackEdge(from: nodes[0], to: nodes[1], gauge: .cape)
        try world.buildStation(named: "A", at: PlanPoint(x: x[0], y: y))
        try world.buildStation(named: "B", at: PlanPoint(x: x[1], y: y))
        try world.addTrackPlatform(a, on: edge, from: 0, to: 8_192)
        try world.addTrackPlatform(b, on: edge, from: x[1] - x[0] - 8_192, to: x[1] - x[0])
        let line = try world.createLine(named: "Line", stops: [a, b]).id
        XCTAssertEqual(line, self.line)
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineTargetHeadways(line, to: TargetHeadways(peak: 10, offPeak: 10, low: 10))
        let train = try world.purchaseTrain(named: "T").id
        try world.setTrainType(train, to: type)
        try world.setTrainCars(train, to: cars)
        if legacy {
            // As a save before version 119 read it.
            let index = try XCTUnwrap(world.trains.firstIndex { $0.id == train })
            world.trains[index].fareClass = Train.standardFareClass
            world.trains[index].loadLimit = Train.legacyLoadLimit(of: type)
        }
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 8_192))
        try world.setTrainContinuation(train, along: [], stoppingAt: 8_192)
        try world.setTrainMovementRate(train, to: 1024)
        try world.assignTrain(train, to: line)
        world.setEconomyMode(.management)
        return world
    }

    private func release(_ count: Int64, in world: inout GameWorld) throws {
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 0))
        let index = try XCTUnwrap(world.passengers.firstIndex { $0.station == a })
        world.passengers[index].release(count, to: b, along: PassengerTrip(line: line, direction: .outbound), at: .zero)
    }

    func testRidersPayTheClassOfTheTrainTheyBoard() throws {
        // 20 riders at the network's NT$15.
        var fares: [String: Money] = [:]
        for (name, type) in [("standard", nil), ("A", TrainType.a), ("EMU800", .emu800), ("E500CK", .e500ChuKuang), ("EMU3000", .emu3000),
                             ("BLUE", .blueTrain), ("MINGRI", .mingRi)] as [(String, TrainType?)] {
            var world = try boardingWorld(type)
            try release(20, in: &world)
            try world.advance(ticks: 5)
            XCTAssertEqual(world.accounts.pending.fareTrips, 20, name)
            fares[name] = world.accounts.pending.fareRevenue
        }
        XCTAssertEqual(fares["standard"], 30_000)
        XCTAssertEqual(fares["A"], 30_000)
        XCTAssertEqual(fares["EMU800"], 30_000)
        XCTAssertEqual(fares["E500CK"], 36_000, "1.2 times")
        XCTAssertEqual(fares["EMU3000"], 46_500, "1.55 times")
        XCTAssertEqual(fares["BLUE"], 54_000, "1.8 times")
        XCTAssertEqual(fares["MINGRI"], 75_000, "2.5 times")
    }

    func testATrainSavedBeforeChargesTheFareItself() throws {
        var world = try boardingWorld(.emu3000, legacy: true)
        try release(20, in: &world)
        try world.advance(ticks: 5)
        XCTAssertEqual(world.accounts.pending.fareRevenue, 30_000)
    }

    /// The group's fares are rounded to whole dollars together, as before:
    /// 3 riders at NT$15 × 1.55 are NT$69.75, NT$70.
    func testTheClassedFareIsRoundedToWholeDollars() throws {
        var world = try boardingWorld(.emu3000)
        try release(3, in: &world)
        try world.advance(ticks: 5)
        XCTAssertEqual(world.accounts.pending.fareRevenue, 7_000)
        XCTAssertEqual(GameWorld.classed(4_500, fareClass: 1_550), 6_975)
        XCTAssertEqual(GameWorld.classed(4_500, fareClass: 1_000), 4_500)
        XCTAssertEqual(GameWorld.classed(1, fareClass: 1_550), 2, "1.55 rounds half up")
        // The largest amount and class overflow nothing.
        XCTAssertEqual(GameWorld.classed(.max, fareClass: 10_000), GameWorld.maximumHourly * 10)
    }

    func testATrainFillsToItsLoadLimit() throws {
        // Four cars: the EMU3000's 180 seats, where one of before took 198;
        // the EMU800's 600 rated, 900 crowded.
        for (type, legacy, room) in [(TrainType.emu3000, false, 180), (.emu3000, true, 198), (.emu800, false, 900), (.emu800, true, 660)] as [(TrainType, Bool, Int64)] {
            var world = try boardingWorld(type, legacy: legacy)
            try release(1_000, in: &world)
            let train = try XCTUnwrap(world.trains.first)
            XCTAssertEqual(train.capacity, room)
            var fullest: Int64 = 0
            for _ in 0..<30 {
                try world.advance(ticks: 1)
                fullest = max(fullest, world.riderCount(of: train.id))
                XCTAssertNil(world.passengerProblem())
            }
            XCTAssertEqual(fullest, room, "\(type.rawValue) legacy \(legacy)")
        }
    }

    // MARK: - Demand

    func testTheFareCurveAtEachClass() {
        XCTAssertEqual([1_000, 1_200, 1_550, 1_800, 2_000, 2_500].map(GameWorld.fareClassKeep), [1_000, 921, 725, 587, 487, 288])
        XCTAssertEqual(GameWorld.meanFareClass([]), 1_000)
        XCTAssertEqual(GameWorld.meanFareClass([1_550]), 1_550)
        XCTAssertEqual(GameWorld.meanFareClass([1_000, 1_550]), 1_275)
        XCTAssertEqual(GameWorld.meanFareClass([1_000, 1_000, 1_550]), 1_183, "1,183.3")
    }

    private func demandWorld(_ type: TrainType?, legacy: Bool = false) throws -> GameWorld {
        var world = try boardingWorld(type, legacy: legacy)
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 4_000))
        try world.setStationDemand(b, to: StationDemand(kind: .office, dailyTrips: 4_000))
        return world
    }

    func testFewerSetOutOnALineOfDearerTrains() throws {
        let standard = try demandWorld(nil)
        let whole = standard.dailyDemand(from: a, to: b)
        XCTAssertGreaterThan(whole, 0)
        XCTAssertEqual(standard.fareClass(ofLine: line), 1_000)
        for (type, keep) in [(TrainType.emu800, 1_000), (.e500ChuKuang, 921), (.emu3000, 725), (.blueTrain, 587), (.mingRi, 288)] as [(TrainType, Int64)] {
            let world = try demandWorld(type)
            XCTAssertEqual(world.fareClass(ofLine: line), type.fareClass)
            XCTAssertEqual(world.dailyDemand(from: a, to: b), (whole * keep + 500) / 1_000, type.rawValue)
            // The plan releases what the query says.
            let plan = try XCTUnwrap(world.makePassengerPlan())
            let flow = try XCTUnwrap(plan.flows.firstIndex { $0.origin == a && $0.destination == b })
            XCTAssertEqual(plan.hourly[(flow * 24)..<((flow + 1) * 24)].reduce(0, +), world.dailyDemand(from: a, to: b), type.rawValue)
        }
        // A train saved before, and a company that keeps no books: all of them.
        XCTAssertEqual(try demandWorld(.emu3000, legacy: true).dailyDemand(from: a, to: b), whole)
        var free = try demandWorld(.emu3000)
        free.setEconomyMode(.free)
        XCTAssertEqual(free.dailyDemand(from: a, to: b), whole)
    }

    func testTheNetworkPlanKeepsTheSame() throws {
        var standard = try demandWorld(nil)
        standard.setPassengerRoutingMode(.network)
        var express = try demandWorld(.emu3000)
        express.setPassengerRoutingMode(.network)
        let whole = standard.dailyDemand(from: a, to: b)
        let kept = express.dailyDemand(from: a, to: b)
        XCTAssertGreaterThan(whole, 0)
        XCTAssertLessThan(kept, whole)
        // The curve is applied before the minutes of the way thin the
        // trips, and the EMU3000 is no slower: 725 in a thousand of at
        // least the standard train's, less the rounding.
        XCTAssertGreaterThanOrEqual(kept * 1_000, whole * 720)
        let plan = try XCTUnwrap(express.makePassengerPlan())
        let flow = try XCTUnwrap(plan.flows.firstIndex { $0.origin == a && $0.destination == b })
        XCTAssertEqual(plan.hourly[(flow * 24)..<((flow + 1) * 24)].reduce(0, +), kept)
    }

    /// A plan kept is worked out again when a train's class changes.
    func testThePlanKeyReadsTheFareClasses() throws {
        let world = try demandWorld(.emu3000)
        let legacy = try demandWorld(.emu3000, legacy: true)
        XCTAssertNotEqual(world.passengerPlanKey().trainFareClasses, legacy.passengerPlanKey().trainFareClasses)
        XCTAssertNotEqual(world.passengerPlanKey(), legacy.passengerPlanKey())
    }
}

extension GameWorld {
    /// Its trains as a save of before decision 1138 holds them: the fare
    /// itself and the load they took then. For the tests that compare a
    /// world this build makes with an older version's fixture, whose
    /// trains read back so.
    mutating func keepTrainsAsBeforeFareClasses() {
        for index in trains.indices {
            trains[index].fareClass = Train.standardFareClass
            trains[index].loadLimit = Train.legacyLoadLimit(of: trains[index].type)
        }
    }
}

