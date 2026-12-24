import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1138's words (`TrainFareClassText`): a type's fare class and
/// load limit on the showroom's card and the line's page, and the purchase
/// estimate's fleet (`LineFleet`) counting them.
final class TrainFareClassTextTests: XCTestCase {
    func testTheFareClassAndLoadLimitAsFigures() {
        XCTAssertEqual(TrainFareClassText.timesText(1_000, in: .english), "1×")
        XCTAssertEqual(TrainFareClassText.timesText(1_200, in: .english), "1.2×")
        XCTAssertEqual(TrainFareClassText.timesText(1_550, in: .english), "1.55×")
        XCTAssertEqual(TrainFareClassText.timesText(2_050, in: .english), "2.05×")
        XCTAssertEqual(TrainFareClassText.timesText(1_550, in: .traditionalChinese), "1.55 倍")
        XCTAssertEqual(TrainFareClassText.timesText(2_500, in: .japanese), "2.5×")
        XCTAssertEqual(TrainFareClassText.percentText(1_000), "100%")
        XCTAssertEqual(TrainFareClassText.percentText(1_500), "150%")
    }

    func testTheCardsLine() {
        // The ordinary fare and the ordinary room: nothing to say.
        for type in [nil, TrainType.a, .c381, .highSpeed, .steam] as [TrainType?] {
            XCTAssertNil(TrainFareClassText.cardText(type, in: .english), type?.rawValue ?? "standard")
        }
        XCTAssertEqual(TrainFareClassText.cardText(.emu800, in: .english), "At busy hours it crowds to 150% of its room, at the ordinary fare.")
        XCTAssertEqual(TrainFareClassText.cardText(.emu800, in: .traditionalChinese), "尖峰時最多可以擠到定員的 150%，票價照一般算。")
        XCTAssertEqual(TrainFareClassText.cardText(.e500ChuKuang, in: .english), "Riders pay 1.2× the fare and fewer ride: best where its seats fill anyway.")
        XCTAssertEqual(
            TrainFareClassText.cardText(.emu3000, in: .english),
            "Riders pay 1.55× the fare and fewer ride. It sells only its seats: best where they fill anyway."
        )
        XCTAssertEqual(TrainFareClassText.cardText(.mingRi, in: .traditionalChinese), "乘客付 2.5 倍票價，搭的人會少一些。只賣座位，不能多擠：適合本來就坐得滿的線。")
        // Every type's line has Japanese of its own.
        for type in TrainType.allCases {
            guard let english = TrainFareClassText.cardText(type, in: .english) else { continue }
            XCTAssertNotEqual(TrainFareClassText.cardText(type, in: .japanese), english, type.rawValue)
        }
    }

    func testTheCardCarriesTheTypes() {
        let world = GameWorld.newGame()
        XCTAssertEqual(world.trainTypeCard(.taroko).fareClass, 1_550)
        XCTAssertEqual(world.trainTypeCard(.taroko).loadLimit, 1_000)
        XCTAssertEqual(world.trainTypeCard(nil).fareClass, 1_000)
        XCTAssertEqual(world.trainTypeCard(nil).loadLimit, 1_100)
    }

    /// The riders who pay a train's fixed cost each pay its class times
    /// the fare: 1.55 times the fare, 1,000 riders become 646.
    func testTheBreakEvenRidersPayTheClass() throws {
        let world = GameWorld.newGame()
        let fare = 15.0
        for type in [TrainType.emu3000, .mingRi, .emu800] {
            let cost = Double(world.dailyRunningCost(of: type, cars: 4).amount) / 100
            let expected = Int64((cost / (fare * Double(type.fareClass) / 1_000)).rounded(.up))
            XCTAssertEqual(world.breakEvenRiders(of: type, cars: 4, fare: fare), expected, type.rawValue)
        }
        let plain = Double(world.dailyRunningCost(of: .emu800, cars: 4).amount) / 100
        XCTAssertEqual(world.breakEvenRiders(of: .emu800, cars: 4, fare: fare), Int64((plain / fare).rounded(.up)))
    }

    // MARK: - The line's page

    private func line(_ type: TrainType?, more: [TrainType?] = []) throws -> (GameWorld, LineID) {
        var world = try GameWorld(bounds: WorldBounds(width: 131_072, height: 65_536), economy: GameEconomy(balance: 1_000_000_000_000))
        world.setEconomyMode(.management)
        try world.buildStation(named: "A", at: PlanPoint(x: 10_000, y: 32_768))
        try world.buildStation(named: "B", at: PlanPoint(x: 90_000, y: 32_768))
        let line = try world.createLine(named: "Line", stops: [StationID(rawValue: 1), StationID(rawValue: 2)]).id
        for type in [type] + more {
            let train = try world.purchaseTrain(named: "T").id
            try world.setTrainType(train, to: type)
            try world.setTrainCars(train, to: 4)
            try world.assignTrain(train, to: line)
        }
        return (world, line)
    }

    func testTheLinesPageSaysItsTrainsFaresAndRoom() throws {
        // Ordinary trains: nothing.
        for type in [nil, TrainType.a, .highSpeed] as [TrainType?] {
            let (world, id) = try line(type)
            XCTAssertNil(world.lineFareClassText(id, in: .english))
        }
        var (world, id) = try line(.emu3000)
        XCTAssertEqual(world.lineFareClassText(id, in: .english), "Riders of this line's trains pay 1.55× the fare · the trains fill to 100% of their room")
        XCTAssertEqual(world.lineFareClassText(id, in: .traditionalChinese), "這條線的列車收 1.55 倍票價 · 最多載到定員的 100%")
        XCTAssertNotEqual(world.lineFareClassText(id, in: .japanese), world.lineFareClassText(id, in: .english))
        (world, id) = try line(.emu800)
        XCTAssertEqual(world.lineFareClassText(id, in: .english), "Riders of this line's trains pay 1× the fare · the trains fill to 150% of their room")
        // Mixed: the mean class, and the room over the rating. An EMU3000
        // (180 of 180) and an EMU800 (900 of 600): 1,080 of 780.
        (world, id) = try line(.emu3000, more: [.emu800])
        XCTAssertEqual(world.lineFareClassText(id, in: .english), "Riders of this line's trains pay 1.28× the fare · the trains fill to 138% of their room")
        // A company that keeps no books has no fares to say.
        world.setEconomyMode(.free)
        XCTAssertNil(world.lineFareClassText(id, in: .english))
    }

    // MARK: - The estimate's fleet

    func testTheFleetCountsRoomAndClass() throws {
        var fleet = LineFleet()
        XCTAssertEqual(fleet.meanFareClass, 1_000)
        fleet.add(type: .emu3000, cars: 4, economics: true)
        XCTAssertEqual(fleet.room, 180)
        XCTAssertEqual(fleet.meanFareClass, 1_550)
        fleet.add(type: .emu800, cars: 4, economics: true)
        XCTAssertEqual(fleet.room, 180 + 900)
        XCTAssertEqual(fleet.meanFareClass, 1_275)
        XCTAssertEqual(TrainPurchaseModel.room(of: nil, cars: 4), 1_408)
        XCTAssertEqual(TrainPurchaseModel.room(of: .a, cars: 6), 2_046)
        XCTAssertEqual(TrainPurchaseModel.room(of: .highSpeed, cars: 8), 640)
        // A train the line has counts as it is.
        let (world, id) = try line(.emu3000)
        var own = LineFleet()
        for train in try XCTUnwrap(world.line(id: id)).assignedTrains.compactMap({ world.train(id: $0) }) { own.add(train, economics: true) }
        XCTAssertEqual(own.room, 180)
        XCTAssertEqual(own.meanFareClass, 1_550)
    }
}
