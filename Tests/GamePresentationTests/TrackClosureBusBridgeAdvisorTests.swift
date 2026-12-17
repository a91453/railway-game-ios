import GameCore
@testable import GamePresentation
import XCTest

final class TrackClosureBusBridgeAdvisorTests: XCTestCase {
    private typealias Advisor = TrackClosureBusBridgeAdvisor
    private let track = TestLine(tiles: 15)

    /// Four calls with unplatformed track between them, so a closure
    /// between B and C leaves a real round trip at either end.
    private func corridor(trains: Int = 0) throws -> GameWorld {
        var world = try makeWorld(width: 15_360, height: 2_048, balance: 2_000_000)
        try track.build(in: &world)
        var stops: [StationID] = []
        for (index, name) in ["A", "B", "C", "D"].enumerated() {
            let station = try track.buildStation(named: name, beside: 1 + 4 * index, at: 0, in: &world)
            try world.setStationDemand(station, to: StationDemand(kind: .residential, dailyTrips: 2_401))
            stops.append(station)
        }
        let line = try world.createLine(named: "Local", stops: stops).id
        for index in 0..<trains {
            let train = try world.purchaseTrain(named: "Train \(index)")
            try world.assignTrain(train.id, to: line)
        }
        return world
    }

    func testHiddenWithoutPassengerLines() throws {
        XCTAssertNil(Advisor(world: try makeWorld(), language: .english))
        var freight = try corridor()
        freight.enableFreight()
        let line = try XCTUnwrap(freight.lines.first)
        try freight.setLineFreight(line.id, to: true)
        XCTAssertNil(Advisor(world: freight, language: .english))
        try freight.closeTrack(track.edge(7))
        XCTAssertNil(Advisor(world: freight, language: .english))
    }

    func testDrillUsesFenglinYuliAndFirstHourCharter() throws {
        let world = try corridor()
        let before = world
        let advisor = try XCTUnwrap(Advisor(world: world, language: .traditionalChinese))
        XCTAssertTrue(advisor.isDrill)
        let example = try XCTUnwrap(advisor.estimates.first)
        XCTAssertTrue(example.corridor.contains("鳳林 ↔ 玉里"))
        XCTAssertEqual(example.bridge.fleet.requiredBuses, 8)
        XCTAssertEqual(example.bridge.fleet.hourlyCapacityPax, 168)
        XCTAssertEqual(example.bridge.guidance, .busBridgeOnly)
        XCTAssertEqual(example.bridge.afterDrainMin, 77)
        XCTAssertEqual(example.turnback?.north.trainsetsAssigned, 4)
        XCTAssertEqual(example.turnback?.south?.trainsetsAssigned, 6)
        XCTAssertEqual(example.turnback?.spareTrainsets, 2)
        // 8 emergency dispatches and 8 one-way trips of 48.4 km.
        XCTAssertEqual(example.settlement.payableNtd, 87_488)
        XCTAssertEqual(example.settlement.passengerExtraFareNtd, 0)
        XCTAssertEqual(world, before)
    }

    func testHighSpeedDrillUsesShortFleetAndProportionalAllocation() throws {
        var world = try corridor()
        let line = try XCTUnwrap(world.lines.first)
        try world.setLinePerformance(line.id, to: .highSpeed)
        let advisor = try XCTUnwrap(Advisor(world: world, language: .english))
        XCTAssertTrue(advisor.isDrill)
        let example = try XCTUnwrap(advisor.estimates.first)
        XCTAssertTrue(example.corridor.contains("Miaoli ↔ Taichung"))
        XCTAssertEqual(example.bridge.fleet.requiredBuses, 22)
        XCTAssertEqual(example.bridge.fleet.dispatchedBuses, 12)
        XCTAssertEqual(example.bridge.fleet.shortfallBuses, 10)
        XCTAssertEqual(example.bridge.guidance, .rerouteViaOtherTrunk)
        XCTAssertEqual(example.turnback?.north.trainsetsAssigned, 9)
        XCTAssertEqual(example.turnback?.south?.trainsetsAssigned, 13)
        XCTAssertEqual(example.turnback?.north.pairsPerHour, 4)
        XCTAssertEqual(example.turnback?.south?.pairsPerHour, 5)
    }

    func testClosureUsesRealGapDemandAndAssignedTrainsWithoutChangingWorld() throws {
        var world = try corridor(trains: 2)
        try world.closeTrack(track.edge(7))
        let before = world
        let advisor = try XCTUnwrap(Advisor(world: world, language: .english))
        XCTAssertFalse(advisor.isDrill)
        XCTAssertEqual(advisor.estimates.count, 1)
        let estimate = try XCTUnwrap(advisor.estimates.first)
        XCTAssertEqual(estimate.corridor, "Local · B ↔ C")
        XCTAssertEqual(estimate.request.arrivalRatePerHour, 101)
        XCTAssertEqual(estimate.bridge.fleet.requiredBuses, 2)
        XCTAssertEqual(estimate.bridge.fleet.hourlyCapacityPax, 252)
        let turnback = try XCTUnwrap(estimate.turnback)
        XCTAssertTrue(turnback.blockedCorridorGuard)
        XCTAssertEqual(turnback.north.trainsetsAssigned, 1)
        XCTAssertEqual(turnback.south?.trainsetsAssigned, 1)
        XCTAssertEqual(turnback.spareTrainsets, 0)
        XCTAssertEqual(estimate.settlement.totalBuses, 2)
        XCTAssertEqual(estimate.settlement.baseNtd, 18_000)
        XCTAssertGreaterThan(estimate.settlement.mileageNtd, 0)
        XCTAssertEqual(estimate.settlement.passengerExtraFareNtd, 0)
        XCTAssertEqual(Advisor(world: world, language: .english), advisor)
        XCTAssertEqual(world, before)
        try world.openTrack(track.edge(7))
        XCTAssertEqual(Advisor(world: world, language: .english)?.isDrill, true)
    }

    func testAdjacentCutsCombineAndOnlySurvivingSideGetsTrain() throws {
        var world = try corridor(trains: 1)
        try world.closeTrack([track.edge(3), track.edge(7)])
        let advisor = try XCTUnwrap(Advisor(world: world, language: .english))
        XCTAssertEqual(advisor.estimates.count, 1)
        let estimate = try XCTUnwrap(advisor.estimates.first)
        XCTAssertEqual(estimate.corridor, "Local · A ↔ C")
        XCTAssertEqual(estimate.firstStation, "C")
        XCTAssertEqual(estimate.turnback?.north.trainsetsAssigned, 1)
        XCTAssertNil(estimate.turnback?.south)
        try world.closeTrack(track.edge(11))
        let whole = try XCTUnwrap(Advisor(world: world, language: .english)?.estimates.first)
        XCTAssertEqual(whole.corridor, "Local · A ↔ D")
        XCTAssertNil(whole.turnback)
    }

    func testUnusedClosureDoesNotTriggerDrillOrInventInterruption() throws {
        var world = try corridor()
        let line = try XCTUnwrap(world.lines.first)
        try world.setLineStops(line.id, to: Array(line.stops.prefix(2)))
        try world.closeTrack(track.edge(11))
        XCTAssertNil(Advisor(world: world, language: .english))
    }

    func testHeavyDemandCanOutrunCoachesEvenAfterTicketSalesStop() throws {
        var world = try corridor()
        let station = try XCTUnwrap(world.stations.first { $0.name == "C" })
        try world.setStationDemand(station.id, to: StationDemand(kind: .office, dailyTrips: 24_000))
        try world.closeTrack(track.edge(7))
        let estimate = try XCTUnwrap(Advisor(world: world, language: .english)?.estimates.first)
        XCTAssertEqual(estimate.bridge.guidance, .suspendOriginTicketing)
        XCTAssertEqual(estimate.bridge.afterNetDrainPerHour, -48)
        XCTAssertNil(estimate.bridge.afterDrainMin)
        XCTAssertTrue(estimate.guidanceText(in: .traditionalChinese).contains("仍無法疏運完畢"))
    }

    func testTrilingualCopyInBothModes() throws {
        var world = try corridor()
        for closed in [false, true] {
            if closed { try world.closeTrack(track.edge(7)) }
            let before = world
            var titles: Set<String> = []
            for language in DisplayLanguage.allCases {
                let advisor = try XCTUnwrap(Advisor(world: world, language: language))
                let estimate = try XCTUnwrap(advisor.estimates.first)
                let title = advisor.title(in: language)
                titles.insert(title)
                let texts = [title, advisor.note(in: language), estimate.corridor, estimate.fleetText(in: language),
                             estimate.guidanceText(in: language), estimate.turnbackText(in: language),
                             estimate.settlementText(in: language)]
                for text in texts {
                    XCTAssertFalse(text.isEmpty)
                    XCTAssertFalse(text.contains("{0}"))
                }
                if language == .japanese {
                    XCTAssertTrue(estimate.turnbackText(in: language).contains("折り返し"))
                }
            }
            XCTAssertEqual(titles.count, 3)
            XCTAssertEqual(world, before)
        }
    }
}
