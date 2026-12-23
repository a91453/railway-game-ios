import Foundation
@testable import GameCore
import XCTest

/// Train types (the reference's `TRAIN_TYPES`): what each car carries and
/// how many doors it has.
final class TrainTypeTests: XCTestCase {
    func testTheReferenceTableAndItsCapacities() {
        XCTAssertEqual(TrainType.allCases.map(\.rawValue), ["A", "B", "C", "L", "D", "APM", "MAGLEV", "SKYRAIL", "MONORAIL", "STEAM", "HSR", "EMU3000", "EMU100", "E200CK", "E500CK", "R100CK", "R200CK", "HAIFENG", "BLUE", "SHANLAN", "MINGRI", "STAR", "SUMMER", "ALISHAN", "TAROKO", "PUYUMA", "EMU800", "PUSHPULL", "DR3100", "DR1000", "C381", "KEIKYU1000", "JREAST20"])
        XCTAssertEqual(TrainType.allCases.map(\.ratedCapacityPerCar), [310, 260, 200, 243, 230, 138, 240, 140, 224, 50, 80, 45, 45, 50, 50, 50, 50, 44, 50, 44, 26, 29, 50, 40, 47, 47, 150, 52, 52, 120, 310, 128, 157])
        // Decision 153: the reference's nine, and this project's steam train;
        // decision 168: and the high-speed set, which a world without an
        // era offers as well; decision 169: and the EMU3000; decision 252:
        // and more of the Taiwan Railway's; decision 286: and the Blue Train,
        // the Shan-Lan, the Ming-Ri, the Formosa Star and the Midsummer
        // Formosa; decision 515: and the Alishan Forest Railway's; decision
        // 961: and the seven real models that were only a performance;
        // decision 986: and the Keikyu New 1000; decision 1855: and JR
        // East's commuter EMU.
        XCTAssertEqual(TrainType.reference, Array(TrainType.allCases.prefix(9)))
        XCTAssertEqual(TrainType.offered, TrainType.reference + [.highSpeed, .emu3000, .emu100, .e200ChuKuang, .e500ChuKuang, .r100ChuKuang, .r200ChuKuang, .haiFeng, .blueTrain, .shanLan, .mingRi, .formosaStar, .midsummerFormosa, .alishan,
                                               .taroko, .puyuma, .emu800, .pushPull, .dr3100, .dr1000, .c381, .keikyuNew1000])
        XCTAssertEqual(TrainType.main, [.a, .b, .c])
        XCTAssertEqual(TrainType.referenceDefault, .b)

        var train = Train(id: TrainID(rawValue: 1), name: "T")
        // The standard car, as before types: 320 rated, 352 taken.
        XCTAssertNil(train.type)
        XCTAssertEqual(train.ratedCapacity, 320)
        XCTAssertEqual(train.capacity, 352)
        train.cars = 16
        XCTAssertEqual(train.capacity, 16 * Train.capacityPerCar)
        // The reference's B × 6: 1,560 rated, round(1,560 × 1.1) = 1,716.
        train.cars = 6
        train.type = .b
        XCTAssertEqual(train.ratedCapacity, 1_560)
        XCTAssertEqual(train.capacity, 1_716)
        // A × 8: 2,480 and 2,728; L × 3: 729 and round(801.9) = 802;
        // APM × 1: 138 and round(151.8) = 152; L × 5: 1,215 and
        // round(1,336.5) = 1,337 (half up).
        train.cars = 8
        train.type = .a
        XCTAssertEqual([train.ratedCapacity, train.capacity], [2_480, 2_728])
        train.cars = 3
        train.type = .l
        XCTAssertEqual([train.ratedCapacity, train.capacity], [729, 802])
        train.cars = 1
        train.type = .apm
        XCTAssertEqual([train.ratedCapacity, train.capacity], [138, 152])
        train.cars = 5
        train.type = .l
        XCTAssertEqual([train.ratedCapacity, train.capacity], [1_215, 1_337])
        // No type carries more than the standard car, which bounds a riding
        // group in a save.
        XCTAssertTrue(TrainType.allCases.allSatisfy { $0.ratedCapacityPerCar <= Train.ratedCapacityPerCar })
    }

    /// Decision 168: a high-speed set never takes more than it is rated
    /// for (the reference's `metroTrainUsesOperationalOverload` is false on
    /// a high-speed line), 80 persons a car: 640 for the reference's
    /// 8 cars (its 650), 960 for the 12 of a real Taiwan High Speed Rail
    /// set (989 seats) and 1,280 for 16 (its 1,200 and 1,283).
    func testAHighSpeedSetNeverOverloads() {
        var train = Train(id: TrainID(rawValue: 1), name: "T")
        train.type = .highSpeed
        XCTAssertFalse(TrainType.highSpeed.overloads)
        XCTAssertTrue(TrainType.allCases.filter { $0 != .highSpeed }.allSatisfy(\.overloads))
        for (cars, rated) in [(1, 80), (8, 640), (12, 960), (16, 1_280)] {
            train.cars = cars
            XCTAssertEqual(train.ratedCapacity, Int64(rated))
            XCTAssertEqual(train.capacity, Int64(rated), "\(cars) cars take what they are rated for")
        }
        // The others keep the 1.1.
        train.type = .a
        XCTAssertEqual(train.capacity, (train.ratedCapacity * 11 + 5) / 10)
        // It runs as the reference's `PERF_HSR`.
        XCTAssertEqual(TrainType.highSpeed.performance, .highSpeed)
        XCTAssertNil(TrainType.a.performance)
        // Two doors a car, as the other long-distance types have.
        XCTAssertEqual(TrainType.highSpeed.doorsPerCar, 2)
        train.type = .highSpeed
        train.cars = 8
        XCTAssertEqual(train.passengersPerSecond, 32)
    }

    /// Decision 169: the Taiwan Railway's EMU3000, twelve cars rated 538
    /// seats in all (the type's Wikipedia page, repeated by Taiwan News):
    /// 538 ÷ 12 = 44.8, so 45 a car and 540 for a set, and the 1.1 every
    /// type but the high-speed set takes: round(540 × 1.1) = 594. Two doors
    /// a car side, as the owner's fleet catalogue counts and the 3D city
    /// view draws them: 2 × 2 × 12 = 48 a second.
    func testTheEMU3000IsTheTaiwanRailwaysExpress() {
        XCTAssertEqual(TrainType.emu3000.rawValue, "EMU3000")
        XCTAssertEqual(TrainType.emu3000.ratedCapacityPerCar, 45)
        XCTAssertEqual(TrainType.emu3000.doorsPerCar, 2)
        XCTAssertTrue(TrainType.emu3000.overloads)
        XCTAssertEqual(TrainType.emu3000.performance, .emu3000, "It runs as the reference's EMU3000 expresses: 135 km/h")
        XCTAssertEqual(TrainPerformance.emu3000.topSpeed, 135)
        XCTAssertFalse(TrainType.reference.contains(.emu3000))
        XCTAssertTrue(TrainType.offered.contains(.emu3000))
        var train = Train(id: TrainID(rawValue: 1), name: "T")
        train.type = .emu3000
        train.cars = 12
        XCTAssertEqual(train.ratedCapacity, 540)
        // Decision 1138: all reserved, it takes its seats; one saved
        // before took 1.1 times them.
        XCTAssertEqual(train.capacity, 540)
        var old = train
        old.loadLimit = Train.legacyLoadLimit(of: .emu3000)
        XCTAssertEqual(old.capacity, 594)
        XCTAssertEqual(train.passengersPerSecond, 48)
        XCTAssertEqual(train.exchangeSeconds(100), 3)
        XCTAssertLessThanOrEqual(train.capacity, Int64(train.cars) * Train.capacityPerCar, "A riding group in a save still fits")
    }

    func testDoorsSetHowFastPassengersGetOffAndOn() {
        XCTAssertEqual(TrainType.allCases.map(\.doorsPerCar), [5, 4, 4, 3, 5, 2, 3, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 3, 2, 3, 2, 2, 2, 2, 1, 1, 3, 2, 2, 2, 4, 3, 4])
        var train = Train(id: TrainID(rawValue: 1), name: "T")
        train.cars = 4
        // Standard: 4 doors × 2 a second × 4 cars, as before types.
        XCTAssertEqual(train.passengersPerSecond, 32)
        XCTAssertEqual(train.exchangeSeconds(100), ServiceDwell.exchangeSeconds(100, cars: 4))
        train.type = .a
        XCTAssertEqual(train.passengersPerSecond, 40)
        XCTAssertEqual(train.exchangeSeconds(100), 3)
        train.type = .monorail
        XCTAssertEqual(train.passengersPerSecond, 16)
        XCTAssertEqual(train.exchangeSeconds(100), 7)
        XCTAssertEqual(train.exchangeSeconds(0), 0)
    }

    func testTheTypeIsSetOffTheTrackAndSaved() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 1_000_000)
        let track = TestLine(tiles: 7)
        try track.build(in: &world)
        try track.buildStation(named: "A", beside: 1, at: 1, in: &world)
        let id = try world.purchaseTrain(named: "One").id
        let balance = world.economy.balance
        try world.setTrainType(id, to: .c)
        XCTAssertEqual(world.train(id: id)?.type, .c)
        XCTAssertEqual(world.economy.balance, balance, "Free")
        XCTAssertThrowsError(try world.setTrainType(TrainID(rawValue: 99), to: .a)) { error in
            XCTAssertEqual(error as? GameError, .unknownTrain(TrainID(rawValue: 99)))
        }

        let data = try JSONEncoder().encode(world)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""type":"C""#))
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: data), world)

        try world.placeTrain(id, at: track.at(1, facingEast: true))
        let placed = world
        XCTAssertThrowsError(try world.setTrainType(id, to: .a)) { error in
            XCTAssertEqual(error as? GameError, .trainAlreadyPlaced(id))
        }
        XCTAssertEqual(world, placed, "A refused change changes nothing")

        // A train of standard cars writes no type, as saves before types.
        try world.unplaceTrain(id)
        try world.setTrainType(id, to: nil)
        let standard = try JSONEncoder().encode(world)
        XCTAssertFalse(String(decoding: standard, as: UTF8.self).contains(#""type""#))
        XCTAssertNil(try JSONDecoder().decode(GameWorld.self, from: standard).train(id: id)?.type)
        let unknown = String(decoding: data, as: UTF8.self).replacingOccurrences(of: #""type":"C""#, with: #""type":"Z""#)
        XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: Data(unknown.utf8)))
    }

    func testATypedTrainTakesOnlyItsCapacity() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 1_000_000)
        let track = TestLine(tiles: 7)
        try track.build(in: &world)
        let a = try track.buildStation(named: "A", beside: 1, at: 1, in: &world)
        let b = try track.buildStation(named: "B", beside: 5, at: 1, in: &world)
        let line = try world.createLine(named: "L", stops: [a, b]).id
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let id = try world.purchaseTrain(named: "One").id
        try world.setTrainType(id, to: .apm)
        try world.placeTrain(id, at: track.at(1, facingEast: true))
        try world.setTrainMovementRate(id, to: 1024)
        try world.assignTrain(id, to: line)
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 0))
        let index = try XCTUnwrap(world.passengers.firstIndex { $0.station == a })
        world.passengers[index].release(500, to: b, along: PassengerTrip(line: line, direction: .outbound), at: GameTime(minutes: -1))
        world.setSpeed(.normal)
        try world.advance(ticks: 1)
        // An APM car takes round(138 × 1.1) = 152.
        XCTAssertEqual(world.riderCount(of: id), 152)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)), world)
    }

    /// Decision 225: the catalog's rows. Each code once, each type its own
    /// row, a high-speed set by its family and never overloaded (decision
    /// 168), and the families of decision 224's catalogue.
    func testTheCatalogsRows() throws {
        let codes = TrainTypeCatalog.builtIn.map(\.code)
        XCTAssertEqual(Set(codes).count, codes.count, "a code is listed once")
        XCTAssertEqual(TrainType.allCases.map(\.spec), TrainTypeCatalog.builtIn)
        for type in TrainType.allCases {
            XCTAssertEqual(try XCTUnwrap(TrainType(rawValue: type.rawValue)), type)
            XCTAssertEqual(type.isHighSpeed, type.family == .highSpeed)
            if type.isHighSpeed { XCTAssertFalse(type.overloads, "a high-speed set never overloads: \(type.rawValue)") }
        }
        XCTAssertEqual(TrainType.allCases.filter(\.isHighSpeed), [.highSpeed])
        XCTAssertEqual(TrainType.allCases.filter { !$0.overloads }, [.highSpeed])
        XCTAssertEqual(TrainFamily.allCases.map { family in TrainType.allCases.filter { $0.family == family }.map(\.rawValue) }, [
            ["A", "B", "C", "L", "D", "APM", "C381"],
            ["STEAM", "EMU3000", "EMU100", "E200CK", "E500CK", "R100CK", "R200CK", "HAIFENG", "BLUE", "SHANLAN", "MINGRI", "STAR", "SUMMER", "ALISHAN",
             "TAROKO", "PUYUMA", "EMU800", "PUSHPULL", "DR3100", "DR1000", "KEIKYU1000", "JREAST20"], ["HSR"], ["MAGLEV", "SKYRAIL", "MONORAIL"],
        ])
        XCTAssertEqual(TrainType.allCases.filter { $0.spec.offer == .eraOnly }, [.steam, .jrEastCommuter])
    }

    /// Decision 961: the seven real models that had a performance and no
    /// type are types, each bought running as it does.
    func testTheRealModelsAreTypesWithTheirOwnPerformance() throws {
        let own: [(TrainType, TrainPerformance)] = [
            (.taroko, .tiltingTaroko), (.puyuma, .tiltingPuyuma), (.emu800, .emu800), (.pushPull, .pushPull),
            (.dr3100, .dieselExpress), (.dr1000, .dieselRailcar), (.c381, .metroC381),
            // Decision 986.
            (.keikyuNew1000, .keikyuNew1000),
        ]
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 100_000_000)
        for (type, performance) in own {
            XCTAssertEqual(type.performance, performance, type.rawValue)
            XCTAssertTrue(TrainType.offered.contains(type), type.rawValue)
            let train = try world.purchaseTrain(named: type.rawValue, as: type)
            XCTAssertEqual(train.performance, performance, type.rawValue)
            XCTAssertFalse(train.hasCustomPerformance, type.rawValue)
        }
        XCTAssertEqual(TrainType.c381.family, .metro)
    }

    /// Decision 961: a train a save gave another performance than its
    /// type's runs as it was set and says so, until it is set back to its
    /// type's own; a train of a type without one has nothing to go back to.
    func testATrainGoesBackToItsTypesOwnPerformance() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 100_000_000)
        let id = try world.purchaseTrain(named: "Mixed", as: .emu100).id
        try world.setTrainPerformance(id, to: .haiFeng)
        XCTAssertEqual(world.train(id: id)?.factoryPerformance, .emu100)
        XCTAssertEqual(world.train(id: id)?.hasCustomPerformance, true)
        let balance = world.economy.balance
        try world.restoreTrainFactoryPerformance(id)
        XCTAssertEqual(world.train(id: id)?.performance, .emu100)
        XCTAssertEqual(world.train(id: id)?.hasCustomPerformance, false)
        XCTAssertEqual(world.economy.balance, balance, "Free")

        let generic = try world.purchaseTrain(named: "Generic", as: .b).id
        try world.setTrainPerformance(generic, to: .local)
        XCTAssertNil(world.train(id: generic)?.factoryPerformance)
        XCTAssertEqual(world.train(id: generic)?.hasCustomPerformance, false)
        try world.restoreTrainFactoryPerformance(generic)
        XCTAssertEqual(world.train(id: generic)?.performance, .local, "nothing to go back to")

        let untyped = try world.purchaseTrain(named: "Untyped").id
        XCTAssertEqual(world.train(id: untyped)?.hasCustomPerformance, false)

        XCTAssertThrowsError(try world.restoreTrainFactoryPerformance(TrainID(rawValue: 99))) { error in
            XCTAssertEqual(error as? GameError, .unknownTrain(TrainID(rawValue: 99)))
        }
    }
}
