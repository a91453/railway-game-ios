import Foundation
import XCTest
@testable import GameCore

/// Decision 1479: ``MultiRegionLedgerEngine`` (the money, the border trains
/// and the trains on the line of a region the player is not on),
/// ``MultiRegionPortalHandoverEngine`` (trains handed between regions, once
/// each, turning back in figures at a locked neighbour) and
/// ``SeamlessTunnelTransitionState`` (the change of map round a followed
/// train in a tunnel, the old region's scenery gone before the next one's
/// comes).
final class MultiRegionEngineTests: XCTestCase {
    private typealias Ledger = MultiRegionLedgerEngine
    private typealias Portals = MultiRegionPortalHandoverEngine
    private typealias Tunnel = SeamlessTunnelTransitionState

    private let hour = GameTime.secondsPerHour
    private let day = GameTime.secondsPerDay

    // MARK: Helpers

    private func roundTrip<T: Codable & Equatable>(_ value: T, file: StaticString = #filePath, line: UInt = #line) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(value)
        XCTAssertEqual(try JSONDecoder().decode(T.self, from: data), value, file: file, line: line)
        XCTAssertEqual(try encoder.encode(JSONDecoder().decode(T.self, from: data)), data, "the same bytes again", file: file, line: line)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private func json<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try XCTUnwrap(String(data: encoder.encode(value), encoding: .utf8))
    }

    private func assertLedgerRefuses<T>(
        _ expected: MultiRegionLedgerEngine.Failure, _ body: @autoclosure () throws -> T, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try body(), file: file, line: line) { error in
            XCTAssertEqual(error as? MultiRegionLedgerEngine.Failure, expected, file: file, line: line)
        }
    }

    private func assertTunnelRefuses<T>(
        _ expected: SeamlessTunnelTransitionState.Refusal, _ body: @autoclosure () throws -> T, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try body(), file: file, line: line) { error in
            XCTAssertEqual(error as? SeamlessTunnelTransitionState.Refusal, expected, file: file, line: line)
        }
    }

    private func metrics(
        _ period: ServicePeriod, headway: Int64, onTime: Int = 1000, averageDelay: Int64 = 0,
        delays: RegionStatisticalSnapshot.DelaySpread = .empty
    ) throws -> RegionStatisticalSnapshot.PeriodMetrics {
        try XCTUnwrap(RegionStatisticalSnapshot.PeriodMetrics(
            period: period, headwaySeconds: headway, seatsPerHour: 10_000, onTimePerMille: onTime, averageDelaySeconds: averageDelay,
            delays: delays
        ))
    }

    private func line(_ lineID: String, _ periods: [RegionStatisticalSnapshot.PeriodMetrics]) throws -> RegionStatisticalSnapshot.LineMetrics {
        try XCTUnwrap(RegionStatisticalSnapshot.LineMetrics(lineID: lineID, periods: periods))
    }

    /// A portal's flow; each headway is a part of the day, seconds out and
    /// seconds in.
    private func flow(
        _ portalID: String, outbound: Int64 = 0, inbound: Int64 = 0, headways: [(ServicePeriod, Int64, Int64)] = []
    ) throws -> RegionStatisticalSnapshot.PortalFlow {
        let parts = try headways.map { part in
            try XCTUnwrap(RegionStatisticalSnapshot.PortalHeadway(period: part.0, outboundHeadwaySeconds: part.1, inboundHeadwaySeconds: part.2))
        }
        return try XCTUnwrap(RegionStatisticalSnapshot.PortalFlow(
            portalID: portalID, outboundPassengers: outbound, inboundPassengers: inbound, headways: parts
        ))
    }

    private func snapshot(
        _ region: RegionID, capturedAt: Int64 = 0, revenue: Money = 52_000_000, cost: Money = 31_000_000, growth: Int64 = -4,
        lines: [RegionStatisticalSnapshot.LineMetrics] = [], flows: [RegionStatisticalSnapshot.PortalFlow] = []
    ) throws -> RegionStatisticalSnapshot {
        try XCTUnwrap(RegionStatisticalSnapshot(
            regionID: region, capturedAtSeconds: capturedAt, dailyRevenue: revenue, dailyOperatingCost: cost, cityGrowthRate: growth,
            lineMetrics: lines, portalFlows: flows
        ))
    }

    /// Nagoya while the player is in Kansai: the Tokaido Shinkansen every
    /// five minutes in the morning peak and every ten off-peak, always on
    /// time unless `delays` says how late, and 108,000 passengers a day out
    /// through the portal toward Kansai on 108 trains.
    private func nagoya(delays: RegionStatisticalSnapshot.DelaySpread = .empty) throws -> RegionStatisticalSnapshot {
        try snapshot(.jpNagoya, lines: [
            line("tokaido-shinkansen", [
                metrics(.morningPeak, headway: 300, delays: delays), metrics(.offPeak, headway: 600, delays: delays),
            ]),
        ], flows: [
            flow("portal-tokaido-central", outbound: 108_000, inbound: 100_000, headways: [(.morningPeak, 300, 300), (.offPeak, 600, 720)]),
        ])
    }

    private func service(
        _ portalID: String = "portal-tokaido-central", name: String = "Nozomi", tier: String = "nozomi",
        direction: PortalHandover.Direction = .down
    ) throws -> MultiRegionLedgerEngine.BoundaryService {
        try XCTUnwrap(Ledger.BoundaryService(
            portalID: portalID, lineID: "tokaido-shinkansen", trainName: name, serviceTier: tier, rollingStockID: "n700s", carCount: 16,
            direction: direction
        ))
    }

    private func handover(
        _ portalID: String, _ from: RegionID, _ to: RegionID, _ direction: PortalHandover.Direction, train: String = "Nozomi 1",
        tier: String = "nozomi", cars: Int = 16, at second: Int64 = 30_000, passengers: Int64 = 0, token: String? = nil,
        throttle: Int? = nil, speed: Int64? = nil
    ) throws -> PortalHandover {
        try XCTUnwrap(PortalHandover(
            portalID: portalID, fromRegion: from, toRegion: to, direction: direction, trainNumber: train, serviceTier: tier,
            rollingStockID: "n700s", carCount: cars, crossingTimeSeconds: second, delaySeconds: 0,
            aboardPassengers: try XCTUnwrap(PortalHandover.AboardPassengers(total: passengers, byHub: [])),
            cameraFollowToken: token, manualDriveThrottle: throttle, brakeStep: nil, speedKmh: speed
        ))
    }

    private func portal(_ id: String) throws -> BorderPortalSpec {
        try XCTUnwrap(BorderPortalCatalog.portal(id: id))
    }

    /// Every region open and every through route bought.
    private var everything: MultiRegionPortalHandoverEngine.Access {
        Portals.Access(openRegions: Set(RegionID.allCases), throughPortalIDs: Set(BorderPortalCatalog.japan.map(\.id)))
    }

    // MARK: The ledger: a day and many days

    func testADaysSettlementIsTakingsLessCostsAndInterest() throws {
        let kansai = try snapshot(.jpKansai)
        let plain = try Ledger.settle(kansai)
        XCTAssertEqual(plain.regionID, .jpKansai)
        XCTAssertEqual(plain.days, 1)
        XCTAssertEqual(plain.revenue, 52_000_000)
        XCTAssertEqual(plain.operatingCost, 31_000_000)
        XCTAssertEqual(plain.loanInterest, .zero)
        XCTAssertEqual(plain.netCashFlow, 21_000_000)
        XCTAssertEqual(plain.cityGrowth, -4)

        // NT$3,600,000 owed at 5 % over 360 days is NT$500 a day.
        let owing = try Ledger.settle(kansai, loanOwed: 360_000_000)
        XCTAssertEqual(owing.loanInterest, 50_000)
        XCTAssertEqual(owing.loanInterest, GameWorld.dailyLoanInterest(on: 360_000_000), "the game's own interest")
        XCTAssertEqual(owing.netCashFlow, 20_950_000)

        let loss = try Ledger.settle(try snapshot(.jpSanyo, revenue: 0, cost: 10))
        XCTAssertEqual(loss.netCashFlow, -10, "a loss is settled, not refused")
    }

    func testManyDaysAreEachDayAdded() throws {
        let kansai = try snapshot(.jpKansai)
        let week = try Ledger.settle(kansai, days: 7, loanOwed: 360_000_000)
        XCTAssertEqual(week.days, 7)
        XCTAssertEqual(week.revenue, 364_000_000)
        XCTAssertEqual(week.operatingCost, 217_000_000)
        XCTAssertEqual(week.loanInterest, 350_000)
        XCTAssertEqual(week.netCashFlow, 146_650_000)
        XCTAssertEqual(week.cityGrowth, -28)

        let one = try Ledger.settle(kansai, days: 1, loanOwed: 360_000_000)
        XCTAssertEqual(week.netCashFlow.amount, 7 * one.netCashFlow.amount, "a week at once is seven days one by one")
        XCTAssertEqual(try Ledger.settle(kansai, days: 3).netCashFlow.amount + (try Ledger.settle(kansai, days: 4)).netCashFlow.amount,
                       try Ledger.settle(kansai, days: 7).netCashFlow.amount)

        let none = try Ledger.settle(kansai, days: 0, loanOwed: 360_000_000)
        XCTAssertEqual(none.netCashFlow, .zero)
        XCTAssertEqual(none.revenue, .zero)
        XCTAssertEqual(none.cityGrowth, 0)
    }

    func testASettlementThatDoesNotFitIsRefused() throws {
        let kansai = try snapshot(.jpKansai)
        assertLedgerRefuses(.daysBelowZero, try Ledger.settle(kansai, days: -1))
        assertLedgerRefuses(.loanBelowZero(.jpKansai), try Ledger.settle(kansai, loanOwed: -1))
        assertLedgerRefuses(.overflow, try Ledger.settle(kansai, loanOwed: Money(Int64.max)))
        XCTAssertNoThrow(try Ledger.settle(kansai, loanOwed: Ledger.maximumLoanOwed))
        let rich = try snapshot(.jpKansai, revenue: Money(Int64.max / 2), cost: 0)
        XCTAssertNoThrow(try Ledger.settle(rich, days: 2))
        assertLedgerRefuses(.overflow, try Ledger.settle(rich, days: 3))
        let growing = try snapshot(.jpKansai, growth: Int64.max / 2)
        assertLedgerRefuses(.overflow, try Ledger.settle(growing, days: 3))

        XCTAssertNil(Ledger.Settlement(regionID: .jpKansai, days: -1, revenue: 0, operatingCost: 0, loanInterest: 0, cityGrowth: 0))
        XCTAssertNil(Ledger.Settlement(regionID: .jpKansai, days: 1, revenue: -1, operatingCost: 0, loanInterest: 0, cityGrowth: 0))
        XCTAssertNil(Ledger.Settlement(regionID: .jpKansai, days: 1, revenue: 0, operatingCost: -1, loanInterest: 0, cityGrowth: 0))
        XCTAssertNil(Ledger.Settlement(regionID: .jpKansai, days: 1, revenue: 0, operatingCost: 0, loanInterest: -1, cityGrowth: 0))
        XCTAssertNil(Ledger.Settlement(
            regionID: .jpKansai, days: 1, revenue: 0, operatingCost: Money(Int64.max), loanInterest: Money(Int64.max), cityGrowth: 0
        ), "a net below what fits")
    }

    func testARecordOutOfShapeIsRefused() throws {
        XCTAssertNoThrow(try Ledger.validate(try nagoya()))
        XCTAssertNoThrow(try Ledger.validate(RegionStatisticalSnapshot(emptyLedgerFor: .taiwan)))

        let unknown = try snapshot(.jpKansai, flows: [flow("portal-seikan")])
        assertLedgerRefuses(.unknownPortal("portal-seikan"), try Ledger.validate(unknown))
        assertLedgerRefuses(.unknownPortal("portal-seikan"), try Ledger.settle(unknown))

        let elsewhere = try snapshot(.jpTokyo, flows: [flow("portal-kanmon")])
        assertLedgerRefuses(.portalNotOfRegion("portal-kanmon"), try Ledger.settle(elsewhere))

        let crowded = try snapshot(.jpTokyo, lines: [line("yamanote", [metrics(.morningPeak, headway: 10)])])
        assertLedgerRefuses(.headwayTooShort("yamanote"), try Ledger.settle(crowded))
        XCTAssertNoThrow(try Ledger.settle(try snapshot(.jpTokyo, lines: [line("yamanote", [metrics(.morningPeak, headway: 30)])])))
        XCTAssertNoThrow(try Ledger.settle(try snapshot(.jpTokyo, lines: [line("yamanote", [metrics(.lateNight, headway: 0)])])),
                         "no train at all is a timetable")

        let rushed = try snapshot(.jpTokyo, flows: [flow("portal-tokaido-east", headways: [(.offPeak, 600, 20)])])
        assertLedgerRefuses(.headwayTooShort("portal-tokaido-east"), try Ledger.settle(rushed))
        assertLedgerRefuses(.headwayTooShort("portal-tokaido-east"), try Ledger.materialize(rushed, at: .zero, tables: []))
    }

    func testTheRegionsThePlayerIsNotOnSettleIntoOneAddition() throws {
        let kansai = try snapshot(.jpKansai)
        let nagoya = try snapshot(.jpNagoya, revenue: 20_000_000, cost: 26_000_000, growth: 3)
        let loans: [RegionID: Money] = [.jpNagoya: 360_000_000]

        let delta = try Ledger.settleInactiveRegions([nagoya, kansai], activeRegion: .fukuoka, days: 2, loansOwed: loans)
        XCTAssertEqual(delta.settlements.map(\.regionID), [.jpKansai, .jpNagoya], "in the regions' order, however they were given")
        XCTAssertEqual(delta, try Ledger.settleInactiveRegions([kansai, nagoya], activeRegion: .fukuoka, days: 2, loansOwed: loans))
        XCTAssertEqual(delta.revenue, 144_000_000)
        XCTAssertEqual(delta.operatingCost, 114_000_000)
        XCTAssertEqual(delta.loanInterest, 100_000)
        XCTAssertEqual(delta.netCashFlow, 29_900_000)
        XCTAssertEqual(delta.settlements.last?.netCashFlow, -12_100_000, "Nagoya's loss is in the sum")
        XCTAssertEqual(delta.balance(after: 1_000), 29_901_000)
        XCTAssertNil(delta.balance(after: Money(Int64.max)))

        XCTAssertEqual(try Ledger.settleInactiveRegions([], activeRegion: .fukuoka), .empty)
        assertLedgerRefuses(.regionIsActive(.jpKansai), try Ledger.settleInactiveRegions([nagoya, kansai], activeRegion: .jpKansai))
        assertLedgerRefuses(.regionTwice(.jpKansai), try Ledger.settleInactiveRegions([kansai, nagoya, kansai], activeRegion: .fukuoka))
        assertLedgerRefuses(.daysBelowZero, try Ledger.settleInactiveRegions([kansai], activeRegion: .fukuoka, days: -2))
        assertLedgerRefuses(.loanBelowZero(.jpNagoya), try Ledger.settleInactiveRegions(
            [kansai, nagoya], activeRegion: .fukuoka, loansOwed: [.jpNagoya: -5]
        ))
        let rich = try snapshot(.jpKansai, revenue: Money(Int64.max / 2), cost: 0)
        let alsoRich = try snapshot(.jpNagoya, revenue: Money(Int64.max / 2), cost: 0)
        assertLedgerRefuses(.overflow, try Ledger.settleInactiveRegions([rich, alsoRich], activeRegion: .fukuoka, days: 2))

        let first = try XCTUnwrap(delta.settlements.first), last = try XCTUnwrap(delta.settlements.last)
        XCTAssertNil(Ledger.CompanyLedgerDelta(settlements: [last, first]), "out of the regions' order")
        XCTAssertNil(Ledger.CompanyLedgerDelta(settlements: [first, first]), "a region once")
    }

    func testEachMidnightIsSettledOnce() throws {
        func midnights(_ from: Int64, _ to: Int64) -> Int64 {
            Ledger.midnights(after: GameTime(seconds: from), through: GameTime(seconds: to))
        }
        XCTAssertEqual(midnights(0, day), 1)
        XCTAssertEqual(midnights(day - 1, day), 1)
        XCTAssertEqual(midnights(day, day + 1), 0, "the midnight it starts at is the day before's")
        XCTAssertEqual(midnights(0, day - 1), 0)
        XCTAssertEqual(midnights(0, 3 * day + 5), 3)

        let kansai = try snapshot(.jpKansai)
        func settled(_ snapshot: RegionStatisticalSnapshot, _ from: Int64, _ to: Int64) throws -> MultiRegionLedgerEngine.CompanyLedgerDelta {
            try Ledger.settleInactiveRegions([snapshot], activeRegion: .fukuoka, from: GameTime(seconds: from), to: GameTime(seconds: to))
        }
        XCTAssertEqual(try settled(kansai, 0, 3 * day).settlements.first?.days, 3)
        XCTAssertEqual(try settled(kansai, 0, 3 * day).netCashFlow, 63_000_000)
        XCTAssertEqual(try settled(kansai, 0, day - 1).netCashFlow, .zero)

        // Two stretches end to end are the whole.
        let whole = try settled(kansai, 0, 3 * day)
        let halves = try settled(kansai, 0, 36 * hour).netCashFlow.amount + (try settled(kansai, 36 * hour, 3 * day)).netCashFlow.amount
        XCTAssertEqual(halves, whole.netCashFlow.amount)

        // Taken at the second midnight, when its region still ran for
        // real: only the third is settled in figures.
        let leftLater = try snapshot(.jpKansai, capturedAt: 2 * day)
        XCTAssertEqual(try settled(leftLater, 0, 3 * day).settlements.first?.days, 1)

        assertLedgerRefuses(.snapshotFromTheFuture(.jpKansai), try settled(try snapshot(.jpKansai, capturedAt: 3 * day + 1), 0, 3 * day))
        assertLedgerRefuses(.windowOutOfOrder, try settled(kansai, day, 0))
    }

    func testTheDayIsCutIntoItsParts() {
        let segments = Ledger.daySegments
        XCTAssertEqual(segments.first?.startSecond, 0)
        XCTAssertEqual(segments.last?.endSecond, day)
        for (segment, next) in zip(segments, segments.dropFirst()) {
            XCTAssertEqual(segment.endSecond, next.startSecond, "no gap and no overlap")
            XCTAssertLessThan(segment.startSecond, segment.endSecond)
        }
        func period(_ second: Int64) -> ServicePeriod { Ledger.period(at: GameTime(seconds: second)) }
        XCTAssertEqual(period(0), .lateNight)
        XCTAssertEqual(period(5 * hour - 1), .lateNight)
        XCTAssertEqual(period(5 * hour), .offPeak)
        XCTAssertEqual(period(7 * hour), .morningPeak)
        XCTAssertEqual(period(10 * hour - 1), .morningPeak)
        XCTAssertEqual(period(10 * hour), .offPeak)
        XCTAssertEqual(period(17 * hour), .eveningPeak)
        XCTAssertEqual(period(20 * hour), .offPeak)
        XCTAssertEqual(period(23 * hour), .lateNight)
        XCTAssertEqual(period(day + 7 * hour), .morningPeak, "the next day the same")
        XCTAssertEqual(period(-1), .lateNight, "also before second 0")
        XCTAssertEqual(Set(segments.map(\.period)), Set(ServicePeriod.allCases))
    }

    // MARK: The ledger: trains through a portal

    func testAnHoursTrainsThroughAPortal() throws {
        let trains = try Ledger.injections(
            from: try nagoya(), into: .jpKansai, services: [try service()], fromSecond: 10 * hour, toSecond: 11 * hour, seed: 7
        )
        // Off-peak from 10:00, every ten minutes; the train due at 11:00
        // is the next hour's.
        XCTAssertEqual(trains.map(\.crossingTimeSeconds), [36_000, 36_600, 37_200, 37_800, 38_400, 39_000])
        // The day's 49th train (12 before the peak, 36 in it), down: odd.
        XCTAssertEqual(trains.map(\.trainNumber), ["Nozomi 97", "Nozomi 99", "Nozomi 101", "Nozomi 103", "Nozomi 105", "Nozomi 107"])
        for train in trains {
            XCTAssertEqual(train.portalID, "portal-tokaido-central")
            XCTAssertEqual(train.fromRegion, .jpNagoya)
            XCTAssertEqual(train.toRegion, .jpKansai)
            XCTAssertEqual(train.direction, .down)
            XCTAssertEqual(train.serviceTier, "nozomi")
            XCTAssertEqual(train.rollingStockID, "n700s")
            XCTAssertEqual(train.carCount, 16)
            XCTAssertEqual(train.delaySeconds, 0, "a line always on time")
            XCTAssertEqual(train.aboardPassengers.total, 1_000, "108,000 a day on 108 trains")
            XCTAssertFalse(train.isFollowed)
            XCTAssertNil(Portals.validate(train), "what the ledger sends, the portal takes")
        }
    }

    func testAPortalsServicesTakeItsTrainsInTurn() throws {
        let services = [try service(), try service(), try service(name: "Hikari", tier: "hikari")]
        let trains = try Ledger.injections(
            from: try nagoya(), into: .jpKansai, services: services, fromSecond: 10 * hour, toSecond: 11 * hour, seed: 7
        )
        XCTAssertEqual(trains.map(\.trainNumber), ["Nozomi 97", "Nozomi 99", "Hikari 101", "Nozomi 103", "Nozomi 105", "Hikari 107"])
        XCTAssertEqual(trains.map(\.serviceTier), ["nozomi", "nozomi", "hikari", "nozomi", "nozomi", "hikari"])

        let up = try Ledger.injections(
            from: try nagoya(), into: .jpKansai, services: [try service(direction: .up)], fromSecond: 10 * hour, toSecond: 10 * hour + 1, seed: 7
        )
        XCTAssertEqual(up.map(\.trainNumber), ["Nozomi 98"], "up trains are even")
    }

    func testLateTrainsAreTheSameWhicheverStretchIsAsked() throws {
        let delays = try XCTUnwrap(RegionStatisticalSnapshot.DelaySpread(
            withinOneMinute: 60, withinFiveMinutes: 25, withinFifteenMinutes: 10, overFifteenMinutes: 5
        ))
        let late = try nagoya(delays: delays)
        let services = [try service()]
        func trains(_ from: Int64, _ to: Int64, seed: UInt32 = 20_261_214) throws -> [PortalHandover] {
            try Ledger.injections(from: late, into: .jpKansai, services: services, fromSecond: from, toSecond: to, seed: seed)
        }
        let whole = try trains(9 * hour, 13 * hour)
        XCTAssertEqual(whole, try trains(9 * hour, 13 * hour), "the same again")
        XCTAssertFalse(whole.isEmpty)
        XCTAssertTrue(whole.contains { $0.delaySeconds > 0 }, "some train is late")

        for train in whole {
            XCTAssertTrue((9 * hour..<13 * hour).contains(train.crossingTimeSeconds))
            XCTAssertTrue((0..<Ledger.maximumInjectedDelaySeconds).contains(train.delaySeconds))
            // Due on a timetable second: every five minutes from 07:00 in
            // the peak, every ten from 10:00.
            XCTAssertEqual((train.crossingTimeSeconds - train.delaySeconds - 7 * hour) % 300, 0)
            XCTAssertNil(Portals.validate(train))
        }
        for (train, next) in zip(whole, whole.dropFirst()) {
            XCTAssertLessThanOrEqual(train.crossingTimeSeconds, next.crossingTimeSeconds, "in the order they cross")
        }
        let keys = whole.map { Portals.CrossingKey($0) }
        XCTAssertEqual(Set(keys).count, keys.count, "no crossing twice")

        // Two stretches end to end, cut anywhere, are the whole.
        for cut in [9 * hour + 1, 10 * hour, 40_123, 12 * hour + 1_799, 13 * hour - 1] {
            XCTAssertEqual(try trains(9 * hour, cut) + (try trains(cut, 13 * hour)), whole, "cut at \(cut)")
        }
        // Minute by minute, as a running game asks.
        var minuteByMinute: [PortalHandover] = []
        for start in stride(from: 9 * hour, to: 13 * hour, by: 60) {
            minuteByMinute += try trains(start, start + 60)
        }
        XCTAssertEqual(minuteByMinute, whole)

        // A line with no count of late trains: on time as often as its
        // share says, as late as its average otherwise.
        let neverOnTime = try snapshot(.jpNagoya, lines: [
            line("tokaido-shinkansen", [metrics(.offPeak, headway: 600, onTime: 0, averageDelay: 240)]),
        ], flows: [flow("portal-tokaido-central", outbound: 10, headways: [(.offPeak, 600, 600)])])
        let allLate = try Ledger.injections(
            from: neverOnTime, into: .jpKansai, services: services, fromSecond: 11 * hour, toSecond: 12 * hour, seed: 1
        )
        XCTAssertEqual(allLate.map(\.delaySeconds), [240, 240, 240, 240, 240, 240])
        XCTAssertEqual(allLate.map(\.crossingTimeSeconds), [39_840, 40_440, 41_040, 41_640, 42_240, 42_840])
        XCTAssertEqual(allLate.first?.aboardPassengers.total, 0, "ten passengers a day on 72 trains is none each")
    }

    func testAStretchOrAServiceOutOfShapeIsRefused() throws {
        let region = try nagoya()
        let services = [try service()]
        func trains(
            _ from: Int64, _ to: Int64, into active: RegionID = .jpKansai, _ services: [MultiRegionLedgerEngine.BoundaryService]
        ) throws -> [PortalHandover] {
            try Ledger.injections(from: region, into: active, services: services, fromSecond: from, toSecond: to, seed: 7)
        }
        XCTAssertEqual(try trains(36_000, 36_000, services), [], "no time, no train")
        XCTAssertEqual(try trains(36_000, 39_600, []), [], "no service, no train")
        assertLedgerRefuses(.windowOutOfOrder, try trains(39_600, 36_000, services))
        assertLedgerRefuses(.timeOutOfRange, try trains(-1, 36_000, services))
        assertLedgerRefuses(.timeOutOfRange, try trains(0, Ledger.maximumSecond + 1, services))
        assertLedgerRefuses(.windowTooLong, try trains(0, 7 * day + 1, services))
        XCTAssertNoThrow(try trains(0, 7 * day, services))
        assertLedgerRefuses(.regionIsActive(.jpNagoya), try trains(36_000, 39_600, into: .jpNagoya, services))
        assertLedgerRefuses(.unknownPortal("portal-seikan"), try trains(36_000, 39_600, [try service("portal-seikan")]))
        assertLedgerRefuses(.portalNotOfRegion("portal-kanmon"), try trains(36_000, 39_600, [try service("portal-kanmon")]))
        XCTAssertEqual(try trains(36_000, 39_600, [try service("portal-tokaido-east")]), [],
                       "Nagoya's portal toward Tokyo sends nothing into Kansai")
        XCTAssertEqual(try trains(36_000, 39_600, into: .jpTokyo, [try service("portal-tokaido-east")]), [],
                       "and nothing into Tokyo while its record has no flow there")

        XCTAssertNil(Ledger.BoundaryService(
            portalID: "", lineID: "l", trainName: "n", serviceTier: "t", rollingStockID: "r", carCount: 1, direction: .up
        ))
        XCTAssertNil(Ledger.BoundaryService(
            portalID: "p", lineID: "l", trainName: "", serviceTier: "t", rollingStockID: "r", carCount: 1, direction: .up
        ))
        XCTAssertNil(Ledger.BoundaryService(
            portalID: "p", lineID: "l", trainName: "n", serviceTier: "t", rollingStockID: "r", carCount: 0, direction: .up
        ))
    }

    // MARK: The ledger: trains on the line when the player comes back

    private func tokaidoTable(run: Int64 = 1_800) throws -> MultiRegionLedgerEngine.LineHeadwayTable {
        let line = try XCTUnwrap(try nagoya().lineMetrics.first)
        return try XCTUnwrap(Ledger.LineHeadwayTable(line: line, oneWayRunSeconds: run))
    }

    /// A line with a train every half hour late at night and none by day.
    private func nightRegion() throws -> RegionStatisticalSnapshot {
        try snapshot(.jpKansai, lines: [line("night-line", [metrics(.lateNight, headway: 1_800)])])
    }

    func testTrainsStandWhereTheTimetablePutsThem() throws {
        // 10:15, a half-hour run: the 09:50 and 09:55 of the peak and the
        // 10:00 and 10:10 off-peak are on the line; the 09:45 arrives this
        // second and is gone.
        let trains = try Ledger.materialize(try nagoya(), at: GameTime(seconds: 36_900), tables: [try tokaidoTable()])
        XCTAssertEqual(trains.count, 8)
        let down = trains.filter { $0.direction == .down }, up = trains.filter { $0.direction == .up }
        XCTAssertEqual(Array(trains.prefix(4)), down, "down trains first")
        XCTAssertEqual(down.map(\.departedAtSeconds), [35_400, 35_700, 36_000, 36_600])
        XCTAssertEqual(down.map(\.progressPerMille), [833, 666, 500, 166])
        XCTAssertEqual(up.map(\.departedAtSeconds), down.map(\.departedAtSeconds), "both ways leave together")
        XCTAssertEqual(up.map(\.progressPerMille), down.map(\.progressPerMille))
        XCTAssertTrue(trains.allSatisfy { $0.lineID == "tokaido-shinkansen" })
    }

    func testATrainLeavingIsAtTheStartAndOneArrivingIsGone() throws {
        let trains = try Ledger.materialize(try nagoya(), at: GameTime(seconds: 36_000), tables: [try tokaidoTable()])
        let down = trains.filter { $0.direction == .down }
        XCTAssertEqual(down.map(\.departedAtSeconds), [34_500, 34_800, 35_100, 35_400, 35_700, 36_000])
        XCTAssertEqual(down.last?.progressPerMille, 0, "the 10:00 is just leaving")
        XCTAssertEqual(down.first?.progressPerMille, 833)
        XCTAssertFalse(trains.contains { $0.departedAtSeconds == 34_200 }, "the 09:30 has arrived")

        // A second before the 10:00 leaves it is not on the line yet.
        let before = try Ledger.materialize(try nagoya(), at: GameTime(seconds: 35_999), tables: [try tokaidoTable()])
        XCTAssertEqual(before.filter { $0.direction == .down }.map(\.departedAtSeconds), [34_200, 34_500, 34_800, 35_100, 35_400, 35_700])
        XCTAssertEqual(before.first?.progressPerMille, 999, "a second from arriving")
    }

    func testTrainsRunOnOverMidnightAndFromSecondZero() throws {
        let region = try nightRegion()
        let table = try XCTUnwrap(Ledger.LineHeadwayTable(lineID: "night-line", oneWayRunSeconds: 3_600, headwaySeconds: [.lateNight: 1_800]))
        // 00:10 on the second day: last night's 23:30 and today's 00:00.
        let trains = try Ledger.materialize(region, at: GameTime(seconds: day + 600), tables: [table])
        XCTAssertEqual(trains.filter { $0.direction == .down }.map(\.departedAtSeconds), [84_600, 86_400])
        XCTAssertEqual(trains.filter { $0.direction == .down }.map(\.progressPerMille), [666, 166])
        XCTAssertEqual(trains.count, 4)

        // Second 0 of the game: the first train of all, each way.
        let first = try Ledger.materialize(region, at: .zero, tables: [table])
        XCTAssertEqual(first.map(\.departedAtSeconds), [0, 0])
        XCTAssertEqual(first.map(\.progressPerMille), [0, 0])
        XCTAssertEqual(first.map(\.direction), [.down, .up])

        // By day the line is empty.
        XCTAssertEqual(try Ledger.materialize(region, at: GameTime(seconds: 12 * hour), tables: [table]), [])
    }

    func testNothingIsRunForwardToFindTheTrains() throws {
        let region = try nagoya()
        let table = try tokaidoTable(run: 5_400)
        // From the second day: on the first, no train left the night
        // before, so the hour after midnight is emptier than any later one.
        for second in stride(from: day, to: 3 * day, by: 977) {
            let trains = try Ledger.materialize(region, at: GameTime(seconds: second), tables: [table])
            XCTAssertEqual(trains.filter { $0.direction == .down }.count, trains.filter { $0.direction == .up }.count)
            for train in trains {
                XCTAssertTrue((0...1000).contains(train.progressPerMille))
                XCTAssertLessThanOrEqual(train.departedAtSeconds, second)
                XCTAssertGreaterThan(train.departedAtSeconds, second - 5_400)
                XCTAssertEqual(Int64(train.progressPerMille), (second - train.departedAtSeconds) * 1000 / 5_400)
            }
            // A month away or a minute: the same trains at the same
            // places for the same time of day.
            let later = try Ledger.materialize(region, at: GameTime(seconds: second + 30 * day), tables: [table])
            XCTAssertEqual(later.map(\.progressPerMille), trains.map(\.progressPerMille), "second \(second)")
            XCTAssertEqual(later.map(\.direction), trains.map(\.direction))
            XCTAssertEqual(later.map(\.departedAtSeconds), trains.map { $0.departedAtSeconds + 30 * self.day })
        }
    }

    func testATableOrATimeOutOfShapeIsRefused() throws {
        let region = try nagoya()
        let table = try tokaidoTable()
        XCTAssertEqual(try Ledger.materialize(region, at: GameTime(seconds: 36_000), tables: []), [], "no table, no train")
        assertLedgerRefuses(.timeOutOfRange, try Ledger.materialize(region, at: GameTime(seconds: -1), tables: [table]))
        assertLedgerRefuses(.timeOutOfRange, try Ledger.materialize(region, at: GameTime(seconds: Ledger.maximumSecond + 1), tables: [table]))
        assertLedgerRefuses(.lineTwice("tokaido-shinkansen"), try Ledger.materialize(region, at: .zero, tables: [table, table]))
        let ghost = try XCTUnwrap(Ledger.LineHeadwayTable(lineID: "ghost", oneWayRunSeconds: 60, headwaySeconds: [:]))
        assertLedgerRefuses(.unknownLine("ghost"), try Ledger.materialize(region, at: .zero, tables: [ghost]))
        let leftLater = try snapshot(.jpNagoya, capturedAt: 500)
        assertLedgerRefuses(.snapshotFromTheFuture(.jpNagoya), try Ledger.materialize(leftLater, at: GameTime(seconds: 499), tables: []))
        XCTAssertNoThrow(try Ledger.materialize(leftLater, at: GameTime(seconds: 500), tables: []))

        XCTAssertNil(Ledger.LineHeadwayTable(lineID: "", oneWayRunSeconds: 60, headwaySeconds: [:]))
        XCTAssertNil(Ledger.LineHeadwayTable(lineID: "l", oneWayRunSeconds: 0, headwaySeconds: [:]))
        XCTAssertNil(Ledger.LineHeadwayTable(lineID: "l", oneWayRunSeconds: day + 1, headwaySeconds: [:]))
        XCTAssertNotNil(Ledger.LineHeadwayTable(lineID: "l", oneWayRunSeconds: day, headwaySeconds: [.offPeak: 0]))
        XCTAssertNil(Ledger.LineHeadwayTable(lineID: "l", oneWayRunSeconds: 60, headwaySeconds: [.offPeak: 29]))
        XCTAssertNil(Ledger.LineHeadwayTable(lineID: "l", oneWayRunSeconds: 60, headwaySeconds: [.offPeak: -1]))
        XCTAssertEqual(table.headwaySeconds, [.morningPeak: 300, .offPeak: 600])

        XCTAssertNil(Ledger.MaterializedTrain(lineID: "l", direction: .up, departedAtSeconds: 0, progressPerMille: 1001))
        XCTAssertNil(Ledger.MaterializedTrain(lineID: "l", direction: .up, departedAtSeconds: 0, progressPerMille: -1))
        XCTAssertNil(Ledger.MaterializedTrain(lineID: "l", direction: .up, departedAtSeconds: -1, progressPerMille: 0))
        XCTAssertNil(Ledger.MaterializedTrain(lineID: "", direction: .up, departedAtSeconds: 0, progressPerMille: 0))
        XCTAssertNotNil(Ledger.MaterializedTrain(lineID: "l", direction: .up, departedAtSeconds: 0, progressPerMille: 1000))
    }

    func testTheLedgersAnswersReadBackWhatTheyWrote() throws {
        let kansai = try snapshot(.jpKansai)
        let nagoya = try snapshot(.jpNagoya, revenue: 20_000_000, cost: 26_000_000)
        let settlement = try Ledger.settle(kansai, days: 7, loanOwed: 360_000_000)
        try roundTrip(settlement)
        let delta = try Ledger.settleInactiveRegions([kansai, nagoya], activeRegion: .fukuoka, days: 2, loansOwed: [.jpNagoya: 360_000_000])
        try roundTrip(delta)
        try roundTrip(Ledger.CompanyLedgerDelta.empty)
        for train in try Ledger.materialize(try self.nagoya(), at: GameTime(seconds: 36_900), tables: [try tokaidoTable()]) {
            try roundTrip(train)
        }

        let read = try decode(Ledger.Settlement.self, #"{"regionID":"jp-kansai","days":1,"revenue":10,"operatingCost":4,"loanInterest":1}"#)
        XCTAssertEqual(read.netCashFlow, 5, "the net is worked out when left out")
        XCTAssertEqual(read.cityGrowth, 0)
        XCTAssertThrowsError(try decode(
            Ledger.Settlement.self, #"{"regionID":"jp-kansai","days":1,"revenue":10,"operatingCost":4,"loanInterest":1,"netCashFlow":99}"#
        ), "a net that is not its parts'")
        XCTAssertThrowsError(try decode(Ledger.Settlement.self, #"{"regionID":"jp-kansai","days":-1,"revenue":10,"operatingCost":4}"#))
        XCTAssertThrowsError(try decode(Ledger.Settlement.self, #"{"regionID":"jp-osaka","days":1,"revenue":10,"operatingCost":4}"#))

        let written = try json(delta)
        XCTAssertThrowsError(try decode(
            Ledger.CompanyLedgerDelta.self, written.replacingOccurrences(of: #""revenue":144000000"#, with: #""revenue":144000001"#)
        ), "a sum that is not its settlements'")
        XCTAssertTrue(written.contains(#""revenue":144000000"#))
        XCTAssertThrowsError(try decode(
            Ledger.MaterializedTrain.self, #"{"lineID":"l","direction":"up","departedAtSeconds":0,"progressPerMille":1001}"#
        ))
    }

    // MARK: Portals: both ways, once each

    func testAHandoverIsTakenOnce() throws {
        var engine = Portals()
        let up = try handover("portal-sanyo-kansai", .jpSanyo, .jpKansai, .up, train: "Nozomi 2")
        XCTAssertEqual(engine.submit(up, access: everything), .forwarded(up))
        XCTAssertEqual(engine.pending(into: .jpKansai), [up])
        XCTAssertEqual(engine.seen, [Portals.CrossingKey(up)])

        let once = engine
        XCTAssertEqual(engine.submit(up, access: everything), .duplicate(Portals.CrossingKey(up)))
        XCTAssertEqual(engine.submit(up, access: .gameDefault), .duplicate(Portals.CrossingKey(up)), "whatever is open by then")
        XCTAssertEqual(engine, once, "nothing changed")

        // The same train at another time, or another train at the same
        // time, is another crossing.
        let nextDay = try handover("portal-sanyo-kansai", .jpSanyo, .jpKansai, .up, train: "Nozomi 2", at: 30_000 + day)
        let other = try handover("portal-sanyo-kansai", .jpSanyo, .jpKansai, .up, train: "Nozomi 4")
        XCTAssertEqual(engine.submit(nextDay, access: everything), .forwarded(nextDay))
        XCTAssertEqual(engine.submit(other, access: everything), .forwarded(other))
        XCTAssertEqual(engine.pending(into: .jpKansai), [up, other, nextDay], "in the order they cross")
    }

    func testEachWayHasItsOwnQueue() throws {
        var engine = Portals()
        let laterUp = try handover("portal-sanyo-kansai", .jpSanyo, .jpKansai, .up, train: "Nozomi 4", at: 31_000)
        let up = try handover("portal-sanyo-kansai", .jpSanyo, .jpKansai, .up, train: "Nozomi 2", at: 30_000)
        let down = try handover("portal-sanyo-kansai", .jpKansai, .jpSanyo, .down, train: "Nozomi 1", at: 30_100)
        let east = try handover("portal-tokaido-central", .jpNagoya, .jpKansai, .down, train: "Hikari 501", tier: "hikari", at: 30_050)
        for train in [laterUp, up, down, east] {
            XCTAssertEqual(engine.submit(train, access: everything), .forwarded(train))
        }
        XCTAssertEqual(engine.pending(into: .jpKansai), [up, east, laterUp])
        XCTAssertEqual(engine.pending(into: .jpKansai, portalID: "portal-sanyo-kansai"), [up, laterUp])
        XCTAssertEqual(engine.pending(into: .jpSanyo), [down])
        XCTAssertEqual(engine.pending(into: .jpTokyo), [])

        XCTAssertEqual(engine.dequeue(into: .jpKansai, upTo: 29_999), [], "none has crossed yet")
        XCTAssertEqual(engine.dequeue(into: .jpKansai, upTo: 30_500), [up, east])
        XCTAssertEqual(engine.dequeue(into: .jpKansai, upTo: 30_500), [], "taken once")
        XCTAssertEqual(engine.pending(into: .jpKansai), [laterUp])
        XCTAssertEqual(engine.dequeue(into: .jpSanyo, upTo: 40_000, portalID: "portal-kanmon"), [], "not through that portal")
        XCTAssertEqual(engine.dequeue(into: .jpSanyo, upTo: 40_000), [down])
        XCTAssertEqual(engine.dequeue(into: .jpKansai, upTo: 31_000), [laterUp], "at its second")
        XCTAssertEqual(engine.queued, [])

        // Taken out of the queue is still taken: it does not come in
        // again.
        XCTAssertEqual(engine.submit(up, access: everything), .duplicate(Portals.CrossingKey(up)))
        XCTAssertEqual(engine.queued, [])
    }

    // MARK: Portals: a locked neighbour

    func testATrainForALockedRegionTurnsBackInFigures() throws {
        var engine = Portals()
        let onlyKyushu = Portals.Access(openRegions: [.fukuoka], throughPortalIDs: [])
        let out = try handover(
            "portal-kanmon", .fukuoka, .jpSanyo, .up, train: "Sakura 550", tier: "sakura", cars: 8, at: 40_000, passengers: 400,
            token: "follow-7"
        )
        let outcome = engine.submit(out, access: onlyKyushu)
        guard case let .virtualTurnback(externalRevenue, turnback) = outcome else {
            return XCTFail("a locked neighbour is a turnback, not \(outcome)")
        }
        XCTAssertEqual(externalRevenue, 4_000_000, "NT$100 for each of 400 passengers")
        XCTAssertEqual(turnback.key, Portals.CrossingKey(out))
        XCTAssertEqual(turnback.lockedRegion, .jpSanyo)
        XCTAssertEqual(turnback.reason, .regionNotOpen)
        XCTAssertEqual(turnback.passengers, 400)
        XCTAssertEqual(turnback.releasedFollowToken, "follow-7", "the camera stays on this side")

        let back = turnback.returning
        XCTAssertEqual(back.portalID, "portal-kanmon")
        XCTAssertEqual(back.fromRegion, .jpSanyo)
        XCTAssertEqual(back.toRegion, .fukuoka)
        XCTAssertEqual(back.direction, .down)
        XCTAssertEqual(back.trainNumber, "Sakura 549")
        XCTAssertEqual(back.serviceTier, "sakura")
        XCTAssertEqual(back.carCount, 8)
        XCTAssertEqual(back.crossingTimeSeconds, 41_800, "half an hour away")
        XCTAssertEqual(back.delaySeconds, 0)
        XCTAssertEqual(back.aboardPassengers.total, 400)
        XCTAssertFalse(back.isFollowed)
        XCTAssertNil(Portals.validate(back), "the train coming back is a handover like any other")

        // The game goes on in the one region: the train is waiting to
        // come back, and nothing waits for the locked one.
        XCTAssertEqual(engine.pending(into: .fukuoka), [back])
        XCTAssertEqual(engine.pending(into: .jpSanyo), [])
        XCTAssertEqual(engine.dequeue(into: .fukuoka, upTo: 41_799), [])
        XCTAssertEqual(engine.dequeue(into: .fukuoka, upTo: 41_800), [back])

        // Handed in again it is not paid for again.
        let once = engine
        XCTAssertEqual(engine.submit(out, access: onlyKyushu), .duplicate(Portals.CrossingKey(out)))
        XCTAssertEqual(engine.submit(back, access: onlyKyushu), .duplicate(Portals.CrossingKey(back)), "nor does its return come in twice")
        XCTAssertEqual(engine, once)
    }

    func testARegionOpenWithoutItsThroughRouteIsLockedToo() throws {
        func reason(_ access: MultiRegionPortalHandoverEngine.Access) throws -> MultiRegionPortalHandoverEngine.LockReason? {
            var engine = Portals()
            let out = try handover("portal-kanmon", .fukuoka, .jpSanyo, .up, train: "Sakura 550", tier: "sakura", cars: 8)
            var turnedBack: MultiRegionPortalHandoverEngine.LockReason?
            if case let .virtualTurnback(_, turnback) = engine.submit(out, access: access) { turnedBack = turnback.reason }
            XCTAssertEqual(access.lockReason(for: out), turnedBack, "the engine turns it back for the reason the access gives")
            return access.lockReason(for: out)
        }
        XCTAssertEqual(try reason(Portals.Access(openRegions: [.fukuoka, .jpSanyo], throughPortalIDs: [])), .throughRouteNotBought)
        XCTAssertEqual(try reason(Portals.Access(openRegions: [.fukuoka], throughPortalIDs: ["portal-kanmon"])), .regionNotOpen)
        XCTAssertEqual(try reason(Portals.Access(openRegions: [.fukuoka, .jpSanyo], throughPortalIDs: ["portal-sanyo-kansai"])),
                       .throughRouteNotBought, "another portal's route is not this one's")
        XCTAssertNil(try reason(Portals.Access(openRegions: [.fukuoka, .jpSanyo], throughPortalIDs: ["portal-kanmon"])))
        XCTAssertEqual(try reason(.gameDefault), .regionNotOpen, "today only Kyushu of Japan is open")
        XCTAssertEqual(Portals.Access.gameDefault.openRegions, [.taiwan, .hongKong, .rovaniemi, .fukuoka])
        XCTAssertEqual(Portals.Access.gameDefault.throughPortalIDs, [])

        // Once the region is opened and the route bought, the next train
        // goes through.
        var engine = Portals()
        let first = try handover("portal-kanmon", .fukuoka, .jpSanyo, .up, train: "Sakura 550", tier: "sakura", cars: 8, at: 40_000)
        let second = try handover("portal-kanmon", .fukuoka, .jpSanyo, .up, train: "Sakura 552", tier: "sakura", cars: 8, at: 43_600)
        guard case .virtualTurnback = engine.submit(first, access: .gameDefault) else { return XCTFail("locked") }
        XCTAssertEqual(engine.submit(second, access: everything), .forwarded(second))
        XCTAssertEqual(engine.pending(into: .jpSanyo), [second])
    }

    func testATurnbacksPaymentNeverOverflows() throws {
        var engine = Portals()
        let full = try handover("portal-kanmon", .fukuoka, .jpSanyo, .up, tier: "sakura", cars: 8, passengers: Int64.max)
        guard case let .virtualTurnback(externalRevenue, _) = engine.submit(full, access: .gameDefault) else { return XCTFail("locked") }
        XCTAssertEqual(externalRevenue, Money(Int64.max))

        // A portal's own rate and time away.
        let rule = try XCTUnwrap(Portals.PortalRule(
            portalID: "portal-kanmon", downInto: .fukuoka, serviceTiers: ["sakura"], maximumCarCount: 8, externalRevenuePerPassenger: 250,
            turnbackSeconds: 600
        ))
        var other = Portals()
        let out = try handover("portal-kanmon", .fukuoka, .jpSanyo, .up, tier: "sakura", cars: 8, at: 1_000, passengers: 3)
        guard case let .virtualTurnback(revenue, turnback) = other.submit(out, access: .gameDefault, rules: [rule]) else {
            return XCTFail("locked")
        }
        XCTAssertEqual(revenue, 750)
        XCTAssertEqual(turnback.returning.crossingTimeSeconds, 1_600)
        let never = try XCTUnwrap(Portals.PortalRule(
            portalID: "portal-kanmon", downInto: .fukuoka, serviceTiers: ["sakura"], maximumCarCount: 8, turnbackSeconds: Int64.max
        ))
        XCTAssertEqual(other.submit(try handover("portal-kanmon", .fukuoka, .jpSanyo, .up, train: "Sakura 2", tier: "sakura", cars: 8),
                                    access: .gameDefault, rules: [never]), .rejected(.timeOutOfRange))
    }

    // MARK: Portals: checking a handover

    func testAHandoverOutOfShapeIsRejectedAndChangesNothing() throws {
        var engine = Portals()
        func rejection(_ handover: PortalHandover) -> MultiRegionPortalHandoverEngine.Rejection? {
            let checked = Portals.validate(handover)
            XCTAssertEqual(engine.submit(handover, access: everything), checked.map(Portals.Outcome.rejected) ?? .forwarded(handover))
            return checked
        }
        XCTAssertEqual(rejection(try handover("portal-seikan", .jpTokyo, .jpNagoya, .down)), .unknownPortal)
        XCTAssertEqual(rejection(try handover("portal-kanmon", .jpKansai, .jpNagoya, .down)), .portalDoesNotJoinRegions)
        XCTAssertEqual(rejection(try handover("portal-tokaido-east", .jpTokyo, .jpNagoya, .down, tier: "mizuho")), .serviceNotThroughPortal,
                       "Mizuho does not run east of Shin-Osaka")
        XCTAssertEqual(rejection(try handover("portal-tokaido-east", .jpTokyo, .jpNagoya, .down, cars: 17)),
                       .formationTooLong(maximumCarCount: 16))
        XCTAssertEqual(rejection(try handover("portal-hokuriku-south", .jpKansai, .jpHokuriku, .up, tier: "kagayaki", cars: 16)),
                       .formationTooLong(maximumCarCount: 12))
        XCTAssertEqual(rejection(try handover("portal-tokaido-east", .jpTokyo, .jpNagoya, .up)), .againstPortalDirection)
        XCTAssertEqual(rejection(try handover("portal-tokaido-east", .jpNagoya, .jpTokyo, .down)), .againstPortalDirection)
        XCTAssertEqual(rejection(try handover("portal-tokaido-east", .jpTokyo, .jpNagoya, .down, token: "t", speed: 290)),
                       .overPortalSpeed(limitKmh: 285))
        XCTAssertEqual(rejection(try handover("portal-tokaido-east", .jpTokyo, .jpNagoya, .down, at: Portals.maximumCrossingSecond + 1)),
                       .timeOutOfRange)
        XCTAssertEqual(engine, Portals(), "nothing was taken")

        // One region on both sides cannot even be written down.
        XCTAssertNil(PortalHandover(
            portalID: "portal-kanmon", fromRegion: .fukuoka, toRegion: .fukuoka, direction: .up, trainNumber: "1", serviceTier: "sakura",
            rollingStockID: "r", carCount: 8, crossingTimeSeconds: 0, delaySeconds: 0, aboardPassengers: .empty
        ))

        XCTAssertNil(rejection(try handover("portal-hokuriku-south", .jpKansai, .jpHokuriku, .up, train: "Kagayaki 502", tier: "kagayaki", cars: 12)))
        XCTAssertNil(rejection(try handover("portal-kanmon", .jpSanyo, .fukuoka, .down, train: "Nozomi 3", token: "t", speed: 290)),
                     "290 km/h is within the Sanyo's 300")
    }

    func testATrainDrivenTooFastIsSlowedToThePortalsSpeed() throws {
        let east = try portal("portal-tokaido-east")
        let fast = try handover("portal-tokaido-east", .jpTokyo, .jpNagoya, .down, passengers: 900, token: "t", throttle: 4, speed: 290)
        let slowed = Portals.limited(fast, to: east)
        XCTAssertEqual(slowed.speedKmh, 285)
        XCTAssertNil(Portals.validate(slowed))
        XCTAssertEqual(slowed.cameraFollowToken, "t")
        XCTAssertEqual(slowed.manualDriveThrottle, 4)
        XCTAssertEqual(slowed.aboardPassengers, fast.aboardPassengers)
        XCTAssertEqual(slowed.trainNumber, fast.trainNumber)
        XCTAssertEqual(slowed.crossingTimeSeconds, fast.crossingTimeSeconds)

        let steady = try handover("portal-tokaido-east", .jpTokyo, .jpNagoya, .down, token: "t", speed: 280)
        XCTAssertEqual(Portals.limited(steady, to: east), steady)
        let ridden = try handover("portal-tokaido-east", .jpTokyo, .jpNagoya, .down, token: "t")
        XCTAssertEqual(Portals.limited(ridden, to: east), ridden)
    }

    func testTheFivePortalsOfJapanEachHaveARuleBothWays() throws {
        XCTAssertEqual(Portals.standardRules.map(\.portalID), BorderPortalCatalog.japan.map(\.id))
        XCTAssertEqual(Portals.standardRules.map(\.portalID), [
            "portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east", "portal-hokuriku-south",
        ])
        var engine = Portals()
        for spec in BorderPortalCatalog.japan {
            let rule = try XCTUnwrap(Portals.rule(for: spec.id), spec.id)
            let upInto = try XCTUnwrap(spec.region(across: rule.downInto), "\(spec.id): down runs into one of its two regions")
            XCTAssertLessThanOrEqual(rule.maximumCarCount, Portals.standardMaximumCarCount)
            XCTAssertEqual(rule.externalRevenuePerPassenger, Portals.standardExternalRevenuePerPassenger)
            XCTAssertEqual(rule.turnbackSeconds, Portals.standardTurnbackSeconds)
            for tier in rule.serviceTiers {
                let down = try handover(spec.id, upInto, rule.downInto, .down, train: "\(tier) 1", tier: tier, cars: rule.maximumCarCount)
                let up = try handover(spec.id, rule.downInto, upInto, .up, train: "\(tier) 2", tier: tier, cars: rule.maximumCarCount)
                XCTAssertEqual(engine.submit(down, access: everything), .forwarded(down), "\(spec.id) \(tier) down")
                XCTAssertEqual(engine.submit(up, access: everything), .forwarded(up), "\(spec.id) \(tier) up")
                XCTAssertEqual(engine.submit(down, access: everything), .duplicate(Portals.CrossingKey(down)))
            }
        }
        XCTAssertEqual(Portals.rule(for: "portal-kanmon")?.downInto, .fukuoka, "down is away from Shin-Osaka")
        XCTAssertEqual(Portals.rule(for: "portal-sanyo-kansai")?.downInto, .jpSanyo)
        XCTAssertEqual(Portals.rule(for: "portal-tokaido-central")?.downInto, .jpKansai, "down is away from Tokyo")
        XCTAssertEqual(Portals.rule(for: "portal-tokaido-east")?.downInto, .jpNagoya)
        XCTAssertEqual(Portals.rule(for: "portal-hokuriku-south")?.downInto, .jpKansai, "down is toward Tsuruga")
        XCTAssertEqual(Portals.rule(for: "portal-hokuriku-south")?.serviceTiers, ["kagayaki", "hakutaka", "tsurugi"])
        XCTAssertNil(Portals.rule(for: "portal-seikan"))

        XCTAssertNil(Portals.PortalRule(portalID: "", downInto: .fukuoka, serviceTiers: ["a"], maximumCarCount: 1))
        XCTAssertNil(Portals.PortalRule(portalID: "p", downInto: .fukuoka, serviceTiers: [], maximumCarCount: 1))
        XCTAssertNil(Portals.PortalRule(portalID: "p", downInto: .fukuoka, serviceTiers: ["a", "a"], maximumCarCount: 1))
        XCTAssertNil(Portals.PortalRule(portalID: "p", downInto: .fukuoka, serviceTiers: [""], maximumCarCount: 1))
        XCTAssertNil(Portals.PortalRule(portalID: "p", downInto: .fukuoka, serviceTiers: ["a"], maximumCarCount: 0))
        XCTAssertNil(Portals.PortalRule(portalID: "p", downInto: .fukuoka, serviceTiers: ["a"], maximumCarCount: 1, externalRevenuePerPassenger: -1))
        XCTAssertNil(Portals.PortalRule(portalID: "p", downInto: .fukuoka, serviceTiers: ["a"], maximumCarCount: 1, turnbackSeconds: 0))
    }

    func testAPortalWithNoRuleTakesAnyServiceEitherWay() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitude: 250_000_000, longitude: 1_210_000_000))
        let strait = try XCTUnwrap(BorderPortalSpec(
            id: "portal-test", fromRegion: .taiwan, toRegion: .hongKong, position: anchor, headingDegrees: 240, systemIDs: ["test"],
            tunnelSectionID: nil, handoverSpeedLimitKmh: 160
        ))
        var engine = Portals()
        let access = Portals.Access(openRegions: [.taiwan, .hongKong], throughPortalIDs: ["portal-test"])
        let down = try handover("portal-test", .taiwan, .hongKong, .down, train: "Express 1", tier: "express")
        let alsoDown = try handover("portal-test", .hongKong, .taiwan, .down, train: "Express 3", tier: "express")
        XCTAssertEqual(engine.submit(down, access: access, portals: [strait]), .forwarded(down))
        XCTAssertEqual(engine.submit(alsoDown, access: access, portals: [strait]), .forwarded(alsoDown))
        XCTAssertEqual(Portals.validate(try handover("portal-test", .taiwan, .hongKong, .down, cars: 17), portals: [strait]),
                       .formationTooLong(maximumCarCount: 16))
        XCTAssertEqual(Portals.validate(down), .unknownPortal, "not in the game's own catalog")

        let locked = try handover("portal-test", .taiwan, .hongKong, .up, train: "Express 8", tier: "express", passengers: 10)
        guard case let .virtualTurnback(revenue, turnback) = engine.submit(locked, access: .gameDefault, portals: [strait]) else {
            return XCTFail("no through route bought")
        }
        XCTAssertEqual(revenue, 100_000)
        XCTAssertEqual(turnback.reason, .throughRouteNotBought)
        XCTAssertEqual(turnback.returning.trainNumber, "Express 7")
        XCTAssertEqual(turnback.returning.crossingTimeSeconds, 31_800)
    }

    func testATrainComesBackUnderItsPairedNumber() {
        XCTAssertEqual(Portals.returnTrainNumber("Nozomi 1"), "Nozomi 2")
        XCTAssertEqual(Portals.returnTrainNumber("Nozomi 2"), "Nozomi 1")
        XCTAssertEqual(Portals.returnTrainNumber("Sakura 550"), "Sakura 549")
        XCTAssertEqual(Portals.returnTrainNumber("Kodama 0"), "Kodama 1")
        XCTAssertEqual(Portals.returnTrainNumber("Tsurugi"), "Tsurugi R")
        XCTAssertEqual(Portals.returnTrainNumber("9001A"), "9001A R")
        XCTAssertEqual(Portals.returnTrainNumber("12345678901"), "12345678901 R", "too long to be a number")
        XCTAssertEqual(Portals.returnTrainNumber("のぞみ 225"), "のぞみ 226")
    }

    // MARK: Portals: Tokyo to Kyushu

    func testATrainIsRelayedFromTokyoToKyushuThroughFourPortals() throws {
        var engine = Portals()
        let token = "follow-nozomi-1"
        let leaving = try handover(
            "portal-tokaido-east", .jpTokyo, .jpNagoya, .down, train: "Nozomi 1", at: 24_000, passengers: 1_100, token: token, throttle: 2,
            speed: 270
        )
        // Tokyo → Nagoya → Kansai → Sanyo → Kyushu.
        let onward = [("portal-tokaido-central", Int64(27_600)), ("portal-sanyo-kansai", 33_000), ("portal-kanmon", 39_000)]
        var current = leaving
        var entered: [RegionID] = []
        var crossed: [String] = []
        for step in 0...onward.count {
            XCTAssertEqual(engine.submit(current, access: everything), .forwarded(current), current.portalID)
            XCTAssertEqual(engine.submit(current, access: everything), .duplicate(Portals.CrossingKey(current)))
            XCTAssertEqual(engine.dequeue(into: current.toRegion, upTo: current.crossingTimeSeconds), [current])
            entered.append(current.toRegion)
            crossed.append(current.portalID)
            XCTAssertEqual(current.trainNumber, "Nozomi 1", "one train number on every map")
            XCTAssertEqual(current.direction, .down)
            XCTAssertEqual(current.cameraFollowToken, token, "the camera goes with it")
            XCTAssertEqual(current.manualDriveThrottle, 2)
            XCTAssertEqual(current.speedKmh, 270)
            XCTAssertEqual(current.aboardPassengers.total, 1_100)
            XCTAssertEqual(current.carCount, 16)
            guard step < onward.count else { break }
            current = try XCTUnwrap(Portals.onward(from: current, through: try portal(onward[step].0), crossingTimeSeconds: onward[step].1))
        }
        XCTAssertEqual(entered, [.jpNagoya, .jpKansai, .jpSanyo, .fukuoka])
        XCTAssertEqual(crossed, ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"])
        XCTAssertEqual(engine.queued, [])
        XCTAssertEqual(engine.seen.count, 4)
        XCTAssertEqual(engine.seen.map(\.crossingTimeSeconds), [24_000, 27_600, 33_000, 39_000])

        // And back up the same four, Kyushu to Tokyo.
        var back = try handover("portal-kanmon", .fukuoka, .jpSanyo, .up, train: "Nozomi 2", at: 50_000)
        var returned: [RegionID] = [back.toRegion]
        XCTAssertEqual(engine.submit(back, access: everything), .forwarded(back))
        for (portalID, second) in [("portal-sanyo-kansai", Int64(56_000)), ("portal-tokaido-central", 61_400), ("portal-tokaido-east", 65_000)] {
            back = try XCTUnwrap(Portals.onward(from: back, through: try portal(portalID), crossingTimeSeconds: second))
            XCTAssertEqual(engine.submit(back, access: everything), .forwarded(back), portalID)
            returned.append(back.toRegion)
        }
        XCTAssertEqual(returned, [.jpSanyo, .jpKansai, .jpNagoya, .jpTokyo])
    }

    func testTheRelayStopsAtALockedRegionAndTheGameGoesOn() throws {
        var engine = Portals()
        let eastOnly = Portals.Access(
            openRegions: [.jpTokyo, .jpNagoya, .jpKansai], throughPortalIDs: ["portal-tokaido-east", "portal-tokaido-central"]
        )
        let first = try handover("portal-tokaido-east", .jpTokyo, .jpNagoya, .down, at: 24_000, passengers: 800, token: "follow-1")
        XCTAssertEqual(engine.submit(first, access: eastOnly), .forwarded(first))
        let second = try XCTUnwrap(Portals.onward(from: first, through: try portal("portal-tokaido-central"), crossingTimeSeconds: 27_600))
        XCTAssertEqual(engine.submit(second, access: eastOnly), .forwarded(second))
        let third = try XCTUnwrap(Portals.onward(from: second, through: try portal("portal-sanyo-kansai"), crossingTimeSeconds: 33_000))
        guard case let .virtualTurnback(revenue, turnback) = engine.submit(third, access: eastOnly) else {
            return XCTFail("Sanyo is not open")
        }
        XCTAssertEqual(revenue, 8_000_000)
        XCTAssertEqual(turnback.lockedRegion, .jpSanyo)
        XCTAssertEqual(turnback.reason, .regionNotOpen)
        XCTAssertEqual(turnback.releasedFollowToken, "follow-1")
        XCTAssertEqual(turnback.returning.trainNumber, "Nozomi 2")
        XCTAssertEqual(turnback.returning.direction, .up)
        XCTAssertEqual(turnback.returning.toRegion, .jpKansai)
        XCTAssertNil(Portals.validate(turnback.returning))
        XCTAssertEqual(engine.pending(into: .jpSanyo), [], "nothing waits for a region that is not there")
        XCTAssertEqual(engine.pending(into: .jpKansai), [second, turnback.returning])

        // The train that came back goes on up toward Tokyo.
        let home = try XCTUnwrap(Portals.onward(
            from: turnback.returning, through: try portal("portal-tokaido-central"), crossingTimeSeconds: 38_000
        ))
        XCTAssertEqual(home.toRegion, .jpNagoya)
        XCTAssertEqual(engine.submit(home, access: eastOnly), .forwarded(home))
    }

    func testTheNextPortalMustBeOnTheWay() throws {
        let arrived = try handover("portal-tokaido-east", .jpTokyo, .jpNagoya, .down, at: 24_000, passengers: 5)
        XCTAssertNil(Portals.onward(from: arrived, through: try portal("portal-kanmon"), crossingTimeSeconds: 30_000), "not Nagoya's portal")
        XCTAssertNil(Portals.onward(from: arrived, through: try portal("portal-tokaido-east"), crossingTimeSeconds: 30_000), "the way it came")
        XCTAssertNil(Portals.onward(from: arrived, through: try portal("portal-tokaido-central"), crossingTimeSeconds: 23_999), "before it came")
        let hub = try XCTUnwrap(PortalHandover.HubCount(hubID: "shin-osaka", passengers: 3))
        let aboard = try XCTUnwrap(PortalHandover.AboardPassengers(total: 4, byHub: [hub]))
        let next = try XCTUnwrap(Portals.onward(
            from: arrived, through: try portal("portal-tokaido-central"), crossingTimeSeconds: 24_000, delaySeconds: 90, aboardPassengers: aboard
        ))
        XCTAssertEqual(next.fromRegion, .jpNagoya)
        XCTAssertEqual(next.toRegion, .jpKansai)
        XCTAssertEqual(next.delaySeconds, 90)
        XCTAssertEqual(next.aboardPassengers, aboard)
    }

    // MARK: Portals: forgetting and coding

    func testForgottenCrossingsAreNeverTakenAgain() throws {
        var engine = Portals()
        let early = try handover("portal-sanyo-kansai", .jpSanyo, .jpKansai, .up, train: "Nozomi 2", at: 30_000)
        let late = try handover("portal-sanyo-kansai", .jpSanyo, .jpKansai, .up, train: "Nozomi 4", at: 60_000)
        XCTAssertEqual(engine.submit(early, access: everything), .forwarded(early))
        XCTAssertEqual(engine.submit(late, access: everything), .forwarded(late))

        engine.forget(before: 10)
        XCTAssertEqual(engine.seen.count, 2, "nothing is that old")
        engine.forget(before: 50_000)
        XCTAssertEqual(engine.forgottenBeforeSeconds, 50_000)
        XCTAssertEqual(engine.seen, [Portals.CrossingKey(late)])
        XCTAssertEqual(engine.pending(into: .jpKansai), [early, late], "a train still waiting stays waiting")
        XCTAssertEqual(engine.submit(early, access: everything), .rejected(.stale), "not taken twice")
        XCTAssertEqual(engine.submit(late, access: everything), .duplicate(Portals.CrossingKey(late)))
        XCTAssertEqual(engine.pending(into: .jpKansai), [early, late])

        engine.forget(before: 40_000)
        XCTAssertEqual(engine.forgottenBeforeSeconds, 50_000, "it does not remember again")
        let atTheLine = try handover("portal-sanyo-kansai", .jpSanyo, .jpKansai, .up, train: "Nozomi 6", at: 50_000)
        XCTAssertEqual(engine.submit(atTheLine, access: everything), .forwarded(atTheLine))
    }

    func testAHandoverEngineReadsBackWhatItWrote() throws {
        var engine = Portals()
        try roundTrip(engine)
        XCTAssertEqual(try decode(Portals.self, "{}"), engine, "all of it may be left out")
        let trains = [
            try handover("portal-sanyo-kansai", .jpSanyo, .jpKansai, .up, train: "Nozomi 2", at: 30_000, passengers: 700, token: "f", speed: 250),
            try handover("portal-sanyo-kansai", .jpKansai, .jpSanyo, .down, train: "Nozomi 1", at: 30_100),
            try handover("portal-kanmon", .fukuoka, .jpSanyo, .up, train: "Sakura 550", tier: "sakura", cars: 8, at: 40_000, passengers: 400),
        ]
        for train in trains {
            _ = engine.submit(train, access: Portals.Access(openRegions: [.jpKansai, .fukuoka], throughPortalIDs: ["portal-sanyo-kansai"]))
        }
        engine.forget(before: 30_050)
        XCTAssertEqual(engine.queued.count, 3, "one forwarded, two turned back and waiting to return")
        XCTAssertEqual(engine.queued.map(\.toRegion), [.jpKansai, .jpKansai, .fukuoka])
        XCTAssertEqual(engine.seen.count, 4, "the first crossing forgotten, the other two and their returns kept")
        try roundTrip(engine)
        try roundTrip(Portals.CrossingKey(trains[0]))

        XCTAssertThrowsError(try decode(Portals.self, """
            {"seen":[{"portalID":"b","trainNumber":"1","crossingTimeSeconds":5},{"portalID":"a","trainNumber":"1","crossingTimeSeconds":1}]}
            """), "crossings out of order")
        XCTAssertThrowsError(try decode(Portals.self, """
            {"seen":[{"portalID":"a","trainNumber":"1","crossingTimeSeconds":1},{"portalID":"a","trainNumber":"1","crossingTimeSeconds":1}]}
            """), "a crossing twice")
        XCTAssertThrowsError(try decode(Portals.self, """
            {"forgottenBeforeSeconds":10,"seen":[{"portalID":"a","trainNumber":"1","crossingTimeSeconds":1}]}
            """), "a crossing from before what it has forgotten")
        XCTAssertThrowsError(try decode(Portals.self, #"{"forgottenBeforeSeconds":-1}"#))
        let twice = try json([trains[0], trains[0]])
        XCTAssertThrowsError(try decode(Portals.self, "{\"queued\":\(twice)}"), "a train waiting twice")
    }

    // MARK: The tunnel

    /// Nozomi 1 into the Shin-Tanna Tunnel with the player driving at
    /// 270 km/h, power notch 3.
    private func followed(
        portalID: String = "portal-tokaido-east", token: String? = "follow-1", throttle: Int? = 3, speed: Int64? = 270
    ) throws -> PortalHandover {
        try handover(portalID, .jpTokyo, .jpNagoya, .down, at: 24_000, passengers: 900, token: token, throttle: throttle, speed: speed)
    }

    private func tunnel(
        upTo phase: SeamlessTunnelTransitionState.Phase, budget: SeamlessTunnelTransitionState.Budget = .standard
    ) throws -> SeamlessTunnelTransitionState {
        var state = Tunnel(budget: budget)
        if phase == .idle { return state }
        try state.begin(try followed(), through: try portal("portal-tokaido-east"), atSecond: 100)
        if phase == .preloading { return state }
        try state.enterTunnel(atSecond: 110)
        if phase == .insideTunnelReleasingOld { return state }
        try state.confirmOldRegionReleased(atSecond: 111)
        try state.beginLoadingTarget(atSecond: 111)
        if phase == .insideTunnelLoadingTarget { return state }
        try state.confirmTargetRegionLoaded(atSecond: 116)
        try state.beginExit(atSecond: 116)
        if phase == .exitingTunnel { return state }
        if phase == .aborted {
            try state.abort(.loadFailed, atSecond: 117)
            return state
        }
        try state.complete(arriving: Tunnel.FollowState(try followed()), atSecond: 120)
        return state
    }

    func testTheMapChangesStepByStepInTheTunnel() throws {
        let riding = try followed()
        var state = Tunnel()
        XCTAssertEqual(state.phase, .idle)
        XCTAssertNil(state.crossing)
        XCTAssertEqual(state.residentRegions, [])
        XCTAssertFalse(state.isTerminal)

        try state.begin(riding, through: try portal("portal-tokaido-east"), atSecond: 100)
        XCTAssertEqual(state.phase, .preloading)
        XCTAssertEqual(state.residentRegions, [.jpTokyo])
        XCTAssertEqual(state.crossing?.portalID, "portal-tokaido-east")
        XCTAssertEqual(state.crossing?.fromRegion, .jpTokyo)
        XCTAssertEqual(state.crossing?.toRegion, .jpNagoya)
        XCTAssertEqual(state.crossing?.trainNumber, "Nozomi 1")
        XCTAssertFalse(state.mayLoadTargetRegion)

        try state.enterTunnel(atSecond: 110)
        XCTAssertEqual(state.phase, .insideTunnelReleasingOld)
        XCTAssertEqual(state.residentRegions, [.jpTokyo], "still going")
        XCTAssertFalse(state.oldRegionReleased)
        XCTAssertFalse(state.mayLoadTargetRegion)

        try state.confirmOldRegionReleased(atSecond: 111)
        XCTAssertTrue(state.oldRegionReleased)
        XCTAssertEqual(state.residentRegions, [], "neither region's scenery for a moment, never both")
        XCTAssertFalse(state.mayLoadTargetRegion, "not until the step is taken")

        try state.beginLoadingTarget(atSecond: 111)
        XCTAssertEqual(state.phase, .insideTunnelLoadingTarget)
        XCTAssertTrue(state.mayLoadTargetRegion)
        XCTAssertEqual(state.residentRegions, [.jpNagoya])
        XCTAssertFalse(state.targetRegionLoaded)

        try state.confirmTargetRegionLoaded(atSecond: 116)
        XCTAssertTrue(state.targetRegionLoaded)
        try state.beginExit(atSecond: 116)
        XCTAssertEqual(state.phase, .exitingTunnel)
        XCTAssertEqual(state.residentRegions, [.jpNagoya])
        XCTAssertFalse(state.mayLoadTargetRegion, "loaded already")

        try state.complete(arriving: Tunnel.FollowState(riding), atSecond: 120)
        XCTAssertEqual(state.phase, .completed)
        XCTAssertTrue(state.isTerminal)
        XCTAssertEqual(state.residentRegions, [.jpNagoya])
        XCTAssertEqual(state.extendedCruiseSeconds, 0, "a second to let go and five to load are within the budget")
        XCTAssertFalse(state.isCruiseExtended)
        XCTAssertFalse(state.isPastHardLimit)
        XCTAssertEqual(state.cruiseSpeedKmh, 270)
        XCTAssertEqual(state.crossing?.follow, Tunnel.FollowState(riding))
        XCTAssertEqual(state.phaseEnteredAtSeconds, 120)
        XCTAssertNil(state.abortReason)

        try state.reset()
        XCTAssertEqual(state, Tunnel(), "ready for the next tunnel")
        XCTAssertEqual(Tunnel.Phase.allCases.map(\.rawValue), [
            "idle", "preloading", "insideTunnelReleasingOld", "insideTunnelLoadingTarget", "exitingTunnel", "completed", "aborted",
        ])
    }

    func testTheNextRegionIsNeverLoadedBeforeTheOldOneIsGone() throws {
        var state = try tunnel(upTo: .insideTunnelReleasingOld)
        let waiting = state
        assertTunnelRefuses(.oldRegionStillResident, try state.beginLoadingTarget(atSecond: 112))
        XCTAssertEqual(state, waiting, "a refusal changes nothing")
        XCTAssertFalse(state.mayLoadTargetRegion)
        XCTAssertEqual(state.residentRegions, [.jpTokyo])
        // Nor by saying the next one is in, or running out, without the
        // step in between.
        assertTunnelRefuses(.illegalTransition(from: .insideTunnelReleasingOld), try state.confirmTargetRegionLoaded(atSecond: 112))
        assertTunnelRefuses(.illegalTransition(from: .insideTunnelReleasingOld), try state.beginExit(atSecond: 112))
        assertTunnelRefuses(.illegalTransition(from: .insideTunnelReleasingOld),
                            try state.complete(arriving: Tunnel.FollowState(try followed()), atSecond: 112))
        XCTAssertEqual(state, waiting)

        try state.confirmOldRegionReleased(atSecond: 113)
        try state.beginLoadingTarget(atSecond: 113)
        XCTAssertTrue(state.mayLoadTargetRegion)
        assertTunnelRefuses(.targetRegionNotLoaded, try state.beginExit(atSecond: 114))
        assertTunnelRefuses(.illegalTransition(from: .insideTunnelLoadingTarget), try state.confirmOldRegionReleased(atSecond: 114))
        assertTunnelRefuses(.illegalTransition(from: .insideTunnelLoadingTarget),
                            try state.complete(arriving: Tunnel.FollowState(try followed()), atSecond: 114))
        XCTAssertEqual(state.phase, .insideTunnelLoadingTarget)

        // At every step of a whole change, and of one given up at any
        // step, at most one region's scenery is there.
        for phase in Tunnel.Phase.allCases {
            let reached = try tunnel(upTo: phase)
            XCTAssertLessThanOrEqual(reached.residentRegions.count, 1, "\(phase)")
            XCTAssertTrue(reached.oldRegionReleased || !reached.targetRegionLoaded, "\(phase)")
            XCTAssertTrue(!reached.mayLoadTargetRegion || reached.oldRegionReleased, "\(phase)")
        }
    }

    /// Decision 2183: a state told the time while idle does not begin at an
    /// earlier one, as no other step does.
    func testAChangeDoesNotBeginBeforeTheLastTimeTold() throws {
        let east = try portal("portal-tokaido-east")
        var state = Tunnel()
        try state.observe(atSecond: 100)
        let told = state
        assertTunnelRefuses(.timeWentBackwards, try state.begin(try followed(), through: east, atSecond: 99))
        assertTunnelRefuses(.timeWentBackwards, try state.begin(try followed(), through: east, atSecond: -1))
        XCTAssertEqual(state, told)
        try state.begin(try followed(), through: east, atSecond: 100)
        XCTAssertEqual(state.lastObservedSeconds, 100)

        // One set back begins anew, at any time from 0.
        var ended = try tunnel(upTo: .completed)
        try ended.reset()
        XCTAssertNoThrow(try ended.begin(try followed(), through: east, atSecond: 0))
    }

    /// Decision 2183: a state read with nearly the most extra seconds an
    /// `Int64` holds stays at the most, where the sum stopped the program.
    func testTheExtraSecondsStopAtTheMost() throws {
        func read(_ kept: Int64) throws -> Tunnel {
            let text = String(decoding: try JSONEncoder().encode(try tunnel(upTo: .insideTunnelReleasingOld)), as: UTF8.self)
            let most = text.replacingOccurrences(of: "\"settledExtensionSeconds\":0", with: "\"settledExtensionSeconds\":\(kept)")
            XCTAssertNotEqual(most, text)
            return try JSONDecoder().decode(Tunnel.self, from: Data(most.utf8))
        }
        // Entered at 110, expected to take 2 seconds: 5 over by 117.
        for (kept, extra) in [(Int64.max - 6, Int64.max - 1), (.max - 5, .max), (.max - 4, .max), (.max, .max)] {
            var state = try read(kept)
            XCTAssertEqual(state.extendedCruiseSeconds, kept)
            try state.observe(atSecond: 117)
            XCTAssertEqual(state.extendedCruiseSeconds, extra)
            XCTAssertTrue(state.isPastHardLimit)
            try state.confirmOldRegionReleased(atSecond: 117)
            try state.beginLoadingTarget(atSecond: 117)
            XCTAssertEqual(state.settledExtensionSeconds, extra)
            // Expected to take 8 seconds: one more over by 126.
            try state.observe(atSecond: 126)
            XCTAssertEqual(state.extendedCruiseSeconds, .max)
        }
    }

    func testAStepOutOfTurnIsRefused() throws {
        let arriving = Tunnel.FollowState(try followed())
        let east = try portal("portal-tokaido-east")

        var idle = Tunnel()
        assertTunnelRefuses(.illegalTransition(from: .idle), try idle.enterTunnel(atSecond: 1))
        assertTunnelRefuses(.illegalTransition(from: .idle), try idle.confirmOldRegionReleased(atSecond: 1))
        assertTunnelRefuses(.illegalTransition(from: .idle), try idle.beginLoadingTarget(atSecond: 1))
        assertTunnelRefuses(.illegalTransition(from: .idle), try idle.confirmTargetRegionLoaded(atSecond: 1))
        assertTunnelRefuses(.illegalTransition(from: .idle), try idle.beginExit(atSecond: 1))
        assertTunnelRefuses(.illegalTransition(from: .idle), try idle.complete(arriving: arriving, atSecond: 1))
        assertTunnelRefuses(.illegalTransition(from: .idle), try idle.abort(.loadFailed, atSecond: 1))
        assertTunnelRefuses(.illegalTransition(from: .idle), try idle.reset())
        XCTAssertEqual(idle, Tunnel())

        var preloading = try tunnel(upTo: .preloading)
        assertTunnelRefuses(.illegalTransition(from: .preloading), try preloading.begin(try followed(), through: east, atSecond: 105))
        assertTunnelRefuses(.illegalTransition(from: .preloading), try preloading.confirmOldRegionReleased(atSecond: 105))
        // No skipping the release.
        assertTunnelRefuses(.illegalTransition(from: .preloading), try preloading.beginLoadingTarget(atSecond: 105))
        assertTunnelRefuses(.illegalTransition(from: .preloading), try preloading.reset())
        XCTAssertEqual(preloading, try tunnel(upTo: .preloading))

        var exiting = try tunnel(upTo: .exitingTunnel)
        assertTunnelRefuses(.illegalTransition(from: .exitingTunnel), try exiting.enterTunnel(atSecond: 118))
        assertTunnelRefuses(.illegalTransition(from: .exitingTunnel), try exiting.beginLoadingTarget(atSecond: 118))
        assertTunnelRefuses(.illegalTransition(from: .exitingTunnel), try exiting.confirmTargetRegionLoaded(atSecond: 118))

        for ended in [Tunnel.Phase.completed, .aborted] {
            var state = try tunnel(upTo: ended)
            let before = state
            assertTunnelRefuses(.illegalTransition(from: ended), try state.begin(try followed(), through: east, atSecond: 200))
            assertTunnelRefuses(.illegalTransition(from: ended), try state.enterTunnel(atSecond: 200))
            assertTunnelRefuses(.illegalTransition(from: ended), try state.confirmOldRegionReleased(atSecond: 200))
            assertTunnelRefuses(.illegalTransition(from: ended), try state.beginLoadingTarget(atSecond: 200))
            assertTunnelRefuses(.illegalTransition(from: ended), try state.confirmTargetRegionLoaded(atSecond: 200))
            assertTunnelRefuses(.illegalTransition(from: ended), try state.beginExit(atSecond: 200))
            assertTunnelRefuses(.illegalTransition(from: ended), try state.complete(arriving: arriving, atSecond: 200))
            assertTunnelRefuses(.illegalTransition(from: ended), try state.abort(.memoryPressure, atSecond: 200))
            XCTAssertEqual(state, before)
            XCTAssertNoThrow(try state.reset())
            XCTAssertEqual(state.phase, .idle)
        }
    }

    func testASlowDeviceCruisesOnAndKeepsThePlayerOnTheTrain() throws {
        let budget = try XCTUnwrap(Tunnel.Budget(releaseSeconds: 2, loadSeconds: 8, hardLimitSeconds: 60))
        let riding = try followed()
        var state = Tunnel(budget: budget)
        try state.begin(riding, through: try portal("portal-tokaido-east"), atSecond: 0)
        try state.observe(atSecond: 9)
        XCTAssertEqual(state.extendedCruiseSeconds, 0, "not in the tunnel yet")
        try state.enterTunnel(atSecond: 10)
        try state.observe(atSecond: 12)
        XCTAssertEqual(state.extendedCruiseSeconds, 0, "within the two seconds")
        try state.observe(atSecond: 15)
        XCTAssertEqual(state.extendedCruiseSeconds, 3)
        XCTAssertTrue(state.isCruiseExtended)
        XCTAssertEqual(state.phase, .insideTunnelReleasingOld, "waiting does not change the step")

        try state.confirmOldRegionReleased(atSecond: 15)
        try state.beginLoadingTarget(atSecond: 15)
        XCTAssertEqual(state.extendedCruiseSeconds, 3, "what the last step ran over is kept")
        try state.observe(atSecond: 23)
        XCTAssertEqual(state.extendedCruiseSeconds, 3, "eight seconds to load are expected")
        try state.observe(atSecond: 30)
        XCTAssertEqual(state.extendedCruiseSeconds, 10)
        XCTAssertFalse(state.isPastHardLimit)

        try state.observe(atSecond: 100)
        XCTAssertEqual(state.extendedCruiseSeconds, 80)
        XCTAssertTrue(state.isPastHardLimit, "told, but nothing is done about it")
        XCTAssertEqual(state.phase, .insideTunnelLoadingTarget)
        XCTAssertFalse(state.isTerminal)
        XCTAssertEqual(state.crossing?.follow, Tunnel.FollowState(riding), "the player is still on the train")
        XCTAssertEqual(state.cruiseSpeedKmh, 270, "at the speed it came in at")
        XCTAssertEqual(state.residentRegions, [.jpNagoya])

        try state.confirmTargetRegionLoaded(atSecond: 100)
        try state.beginExit(atSecond: 100)
        try state.observe(atSecond: 103)
        try state.complete(arriving: Tunnel.FollowState(riding), atSecond: 104)
        XCTAssertEqual(state.phase, .completed)
        XCTAssertEqual(state.extendedCruiseSeconds, 80, "running out is not counted")
        XCTAssertEqual(state.settledExtensionSeconds, 80)
    }

    func testTimeNeverGoesBack() throws {
        var state = Tunnel()
        assertTunnelRefuses(.timeWentBackwards, try state.begin(try followed(), through: try portal("portal-tokaido-east"), atSecond: -1))
        XCTAssertEqual(state, Tunnel())
        state = try tunnel(upTo: .preloading)
        assertTunnelRefuses(.timeWentBackwards, try state.enterTunnel(atSecond: 99))
        assertTunnelRefuses(.timeWentBackwards, try state.observe(atSecond: 99))
        assertTunnelRefuses(.timeWentBackwards, try state.abort(.loadFailed, atSecond: 99))
        XCTAssertEqual(state, try tunnel(upTo: .preloading))
        try state.observe(atSecond: 150)
        assertTunnelRefuses(.timeWentBackwards, try state.enterTunnel(atSecond: 149))
        XCTAssertNoThrow(try state.enterTunnel(atSecond: 150))
        XCTAssertEqual(state.lastObservedSeconds, 150)
    }

    func testThePlayersCameraAndCabArriveAsTheyLeft() throws {
        let east = try portal("portal-tokaido-east")
        var state = Tunnel()
        assertTunnelRefuses(.notFollowed, try state.begin(try followed(token: nil, throttle: nil, speed: nil), through: east, atSecond: 0))
        assertTunnelRefuses(.handoverDoesNotCrossPortal, try state.begin(try followed(), through: try portal("portal-kanmon"), atSecond: 0))
        assertTunnelRefuses(.overPortalSpeed(limitKmh: 285), try state.begin(try followed(speed: 290), through: east, atSecond: 0))
        XCTAssertEqual(state, Tunnel())
        // Riding only, with no cab, is followed too.
        XCTAssertNoThrow(try state.begin(try followed(throttle: nil, speed: nil), through: east, atSecond: 0))
        XCTAssertNil(state.cruiseSpeedKmh)

        var exiting = try tunnel(upTo: .exitingTunnel)
        let handed = Tunnel.FollowState(try followed())
        XCTAssertEqual(handed.cameraFollowToken, "follow-1")
        XCTAssertEqual(handed.direction, .down)
        XCTAssertEqual(handed.speedKmh, 270)
        XCTAssertEqual(handed.manualDriveThrottle, 3)
        XCTAssertNil(handed.brakeStep)
        XCTAssertTrue(handed.isFollowed)
        let changed = [
            Tunnel.FollowState(cameraFollowToken: "follow-1", direction: .down, speedKmh: 250, manualDriveThrottle: 3),
            Tunnel.FollowState(cameraFollowToken: "follow-2", direction: .down, speedKmh: 270, manualDriveThrottle: 3),
            Tunnel.FollowState(cameraFollowToken: "follow-1", direction: .up, speedKmh: 270, manualDriveThrottle: 3),
            Tunnel.FollowState(cameraFollowToken: "follow-1", direction: .down, speedKmh: 270, manualDriveThrottle: 2),
            Tunnel.FollowState(cameraFollowToken: "follow-1", direction: .down, speedKmh: 270, manualDriveThrottle: 0, brakeStep: 1),
            Tunnel.FollowState(cameraFollowToken: nil, direction: .down, speedKmh: 270, manualDriveThrottle: 3),
        ]
        for arriving in changed {
            assertTunnelRefuses(.followStateChanged, try exiting.complete(arriving: try XCTUnwrap(arriving), atSecond: 120))
        }
        XCTAssertEqual(exiting.phase, .exitingTunnel)
        let same = try XCTUnwrap(Tunnel.FollowState(cameraFollowToken: "follow-1", direction: .down, speedKmh: 270, manualDriveThrottle: 3))
        XCTAssertEqual(same, handed)
        XCTAssertNoThrow(try exiting.complete(arriving: same, atSecond: 120))
        XCTAssertEqual(exiting.phase, .completed)

        XCTAssertNil(Tunnel.FollowState(cameraFollowToken: "", direction: .up))
        XCTAssertNil(Tunnel.FollowState(cameraFollowToken: "t", direction: .up, manualDriveThrottle: 2, brakeStep: 1), "power and brake together")
        XCTAssertNil(Tunnel.FollowState(cameraFollowToken: "t", direction: .up, speedKmh: -1))
        XCTAssertNil(Tunnel.FollowState(cameraFollowToken: "t", direction: .up, speedKmh: LimitedRunningCurve.maximumSpeed + 1))
        XCTAssertNil(Tunnel.FollowState(cameraFollowToken: "t", direction: .up, manualDriveThrottle: -1))
        XCTAssertEqual(Tunnel.FollowState(cameraFollowToken: nil, direction: .up)?.isFollowed, false)
        XCTAssertNil(Tunnel.Crossing(portalID: "", fromRegion: .jpTokyo, toRegion: .jpNagoya, trainNumber: "1", follow: handed))
        XCTAssertNil(Tunnel.Crossing(portalID: "p", fromRegion: .jpTokyo, toRegion: .jpTokyo, trainNumber: "1", follow: handed))
        XCTAssertNil(Tunnel.Crossing(portalID: "p", fromRegion: .jpTokyo, toRegion: .jpNagoya, trainNumber: "", follow: handed))
    }

    func testAChangeMayBeGivenUpAtAnyStep() throws {
        var early = try tunnel(upTo: .preloading)
        try early.abort(.playerStoppedFollowing, atSecond: 105)
        XCTAssertEqual(early.phase, .aborted)
        XCTAssertEqual(early.abortReason, .playerStoppedFollowing)
        XCTAssertEqual(early.abortedFrom, .preloading)
        XCTAssertEqual(early.residentRegions, [.jpTokyo], "nothing was let go")
        XCTAssertTrue(early.isTerminal)

        var releasing = try tunnel(upTo: .insideTunnelReleasingOld)
        try releasing.abort(.targetRegionUnavailable, atSecond: 111)
        XCTAssertEqual(releasing.residentRegions, [.jpTokyo], "not confirmed gone, so still there")
        var released = try tunnel(upTo: .insideTunnelReleasingOld)
        try released.confirmOldRegionReleased(atSecond: 111)
        try released.abort(.memoryPressure, atSecond: 112)
        XCTAssertEqual(released.residentRegions, [], "gone, and nothing loaded")
        XCTAssertEqual(released.abortedFrom, .insideTunnelReleasingOld)

        var loading = try tunnel(upTo: .insideTunnelLoadingTarget)
        try loading.abort(.loadFailed, atSecond: 130)
        XCTAssertEqual(loading.residentRegions, [.jpNagoya])
        XCTAssertEqual(loading.abortedFrom, .insideTunnelLoadingTarget)
        XCTAssertEqual(loading.extendedCruiseSeconds, 11, "the eleven seconds over eight it waited are kept")

        let late = try tunnel(upTo: .aborted)
        XCTAssertEqual(late.abortedFrom, .exitingTunnel)
        XCTAssertEqual(late.abortReason, .loadFailed)
        XCTAssertEqual(late.residentRegions, [.jpNagoya])

        try early.reset()
        XCTAssertEqual(early, Tunnel())
        XCTAssertNoThrow(try early.begin(try followed(), through: try portal("portal-tokaido-east"), atSecond: 0), "and begun again")
    }

    func testATunnelChangeReadsBackWhatItWrote() throws {
        for phase in Tunnel.Phase.allCases {
            try roundTrip(try tunnel(upTo: phase))
        }
        var released = try tunnel(upTo: .insideTunnelReleasingOld)
        try released.confirmOldRegionReleased(atSecond: 140)
        try roundTrip(released)
        let budget = try XCTUnwrap(Tunnel.Budget(releaseSeconds: 1, loadSeconds: 4, hardLimitSeconds: 30))
        try roundTrip(try tunnel(upTo: .completed, budget: budget))
        try roundTrip(Tunnel.FollowState(try followed()))
        XCTAssertEqual(try decode(Tunnel.self, #"{"phase":"idle"}"#), Tunnel(), "an idle state needs nothing else")
        XCTAssertNil(Tunnel.Budget(releaseSeconds: -1, loadSeconds: 0, hardLimitSeconds: 0))
        XCTAssertNil(Tunnel.Budget(releaseSeconds: 0, loadSeconds: -1, hardLimitSeconds: 0))
        XCTAssertNil(Tunnel.Budget(releaseSeconds: 0, loadSeconds: 0, hardLimitSeconds: -1))
        XCTAssertEqual(Tunnel.Budget.standard, Tunnel.Budget(releaseSeconds: 2, loadSeconds: 8, hardLimitSeconds: 60))

        // The next region's scenery loading while the old region's is not
        // confirmed gone cannot be read back.
        let loading = try json(try tunnel(upTo: .insideTunnelLoadingTarget))
        XCTAssertTrue(loading.contains(#""oldRegionReleased":true"#))
        XCTAssertThrowsError(try decode(
            Tunnel.self, loading.replacingOccurrences(of: #""oldRegionReleased":true"#, with: #""oldRegionReleased":false"#)
        ), "both regions at once")
        let exiting = try json(try tunnel(upTo: .exitingTunnel))
        XCTAssertThrowsError(try decode(
            Tunnel.self, exiting.replacingOccurrences(of: #""oldRegionReleased":true"#, with: #""oldRegionReleased":false"#)
        ))
        XCTAssertThrowsError(try decode(
            Tunnel.self, exiting.replacingOccurrences(of: #""targetRegionLoaded":true"#, with: #""targetRegionLoaded":false"#)
        ), "running out before the next region is in")
        XCTAssertThrowsError(try decode(Tunnel.self, #"{"phase":"completed"}"#), "a change with no crossing")
        XCTAssertThrowsError(try decode(Tunnel.self, #"{"phase":"idle","oldRegionReleased":true}"#))
        XCTAssertThrowsError(try decode(Tunnel.self, #"{"phase":"idle","abortReason":"loadFailed"}"#))
        XCTAssertThrowsError(try decode(Tunnel.self, #"{"phase":"idle","lastObservedSeconds":-1}"#))
        XCTAssertThrowsError(try decode(Tunnel.self, #"{"phase":"tunnelling"}"#))
        XCTAssertThrowsError(try decode(Tunnel.self, #"{"phase":"idle","budget":{"releaseSeconds":-1,"loadSeconds":0,"hardLimitSeconds":0}}"#))
        XCTAssertThrowsError(try decode(Tunnel.FollowState.self, #"{"direction":"up","manualDriveThrottle":2,"brakeStep":1}"#))
        XCTAssertThrowsError(try decode(
            Tunnel.Crossing.self, #"{"portalID":"p","fromRegion":"jp-tokyo","toRegion":"jp-tokyo","trainNumber":"1","follow":{"direction":"up"}}"#
        ))
    }
}
