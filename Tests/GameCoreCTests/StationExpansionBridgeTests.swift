import Foundation
@testable import GameCore
import GameCoreC
import GamePresentation
import XCTest

/// Decision 2515: a station expanded through the C interface is what GameCore's
/// own command makes of it, the offer says beforehand what the command will
/// answer, and a refusal leaves the world as it was.
final class StationExpansionBridgeTests: XCTestCase {
    private struct Site {
        let handle: UnsafeMutableRawPointer
        let station: Int64
        let depot: Int64
        let signal: Int64
        var id: StationID { StationID(rawValue: Int(station)) }
    }

    private func save(_ handle: UnsafeMutableRawPointer) -> Data {
        let count = Int(worldSave(handle, nil, 0))
        var bytes = [UInt8](repeating: 0, count: count)
        XCTAssertEqual(Int(worldSave(handle, &bytes, Int64(count))), count)
        return Data(bytes)
    }

    private func world(_ handle: UnsafeMutableRawPointer) throws -> GameWorld {
        try JSONDecoder().decode(SavedGame.self, from: save(handle)).world
    }

    private func load(_ world: GameWorld) throws -> UnsafeMutableRawPointer {
        try XCTUnwrap(JSONEncoder().encode(SavedGame(world: world)).withUnsafeBytes { bytes in
            worldLoad(bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), nil, 0)
        })
    }

    /// A managed Taiwan game on its fifth day with the money for both
    /// expansions, a depot, a signal station and the station "Main", through
    /// which `trips` people set out a day and which was full on the days of
    /// `fullDays` (bit 0 today); changed by `change` before the bridge opens it.
    private func site(
        trips: Int64 = 1_000_000, fullDays: Int64 = 0b1111, _ change: (inout GameWorld, StationID) throws -> Void = { _, _ in }
    ) throws -> Site {
        let made = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(made) }
        var world = try world(made)
        let middle = PlanPoint(x: world.bounds.width / 2, y: world.bounds.height / 2)
        let ids = try ["Main", "Yard", "Signal"].enumerated().map { index, name in
            try world.buildStation(named: name, at: PlanPoint(x: middle.x + Int64(index) * 20_000, y: middle.y)).id
        }
        try world.setStationDepot(ids[1], to: true)
        try world.setStationSignal(ids[2], to: true)
        world.setLandDemand(false)
        // The stations' own counts of people, not the trains'.
        world.setLineAccounts(false)
        try world.setStationDemand(ids[0], to: StationDemand(kind: .residential, dailyTrips: trips))
        world.economy.earn(StationExpansion.allCases.map(\.price).reduce(.zero, +))
        world.setSpeed(.fast)
        // .fast is ten minutes a tick.
        while world.clock.now.seconds < 4 * 86_400 { try world.advance(ticks: 1) }
        world.setSpeed(.paused)
        if fullDays != 0 {
            let index = try XCTUnwrap(world.passengers.firstIndex { $0.station == ids[0] })
            // One came and was turned away: only such a station has a full day.
            world.passengers[index].released += 1
            world.passengers[index].overflowed += 1
            world.passengers[index].lastFullDay = world.clock.now.seconds / 86_400
            world.passengers[index].fullDays = fullDays
        }
        try change(&world, ids[0])
        return Site(handle: try load(world), station: Int64(ids[0].rawValue), depot: Int64(ids[1].rawValue), signal: Int64(ids[2].rawValue))
    }

    private func offer(_ handle: UnsafeMutableRawPointer?, _ station: Int64) -> [Int64]? {
        var out = [Int64](repeating: -9, count: stationExpansionOfferStride)
        let written = worldStationExpansionOffer(handle, station, &out, Int32(out.count))
        return written == Int32(stationExpansionOfferStride) ? out : nil
    }

    /// The offer's status is the command's own answer, and refused, nothing changes.
    private func assertRefused(_ site: Site, _ status: Int32, line: UInt = #line) throws {
        let before = save(site.handle)
        XCTAssertEqual(offer(site.handle, site.station)?[6], Int64(status), line: line)
        XCTAssertEqual(save(site.handle), before, "asking changes nothing", line: line)
        var level: Int64 = -1, paid: Int64 = -1
        XCTAssertEqual(worldExpandStation(site.handle, site.station, &level, &paid), status, line: line)
        XCTAssertEqual([level, paid], [-1, -1], line: line)
        XCTAssertEqual(save(site.handle), before, line: line)
    }

    func testAStationIsExpandedToTheLargest() throws {
        let site = try site()
        defer { worldFree(site.handle) }
        var expected = try world(site.handle)
        let people = expected.stationExpansionPeople(of: site.id)
        XCTAssertGreaterThanOrEqual(people, StationExpansion.hall.threshold)

        for next in StationExpansion.allCases {
            XCTAssertEqual(offer(site.handle, site.station), [
                Int64(next.rawValue - 1), expected.stationCapacity(of: site.id), Int64(next.rawValue), next.capacity,
                next.price.amount, 1, Int64(rgStatusOk), people, next.threshold, 4, 4, 7,
            ])
            var level: Int64 = -1, paid: Int64 = -1
            XCTAssertEqual(worldExpandStation(site.handle, site.station, &level, &paid), rgStatusOk)
            XCTAssertEqual([level, paid], [Int64(next.rawValue), next.price.amount])
            let before = expected.economy.balance
            try expected.expandStation(at: site.id)
            let after = try world(site.handle)
            XCTAssertEqual(after, expected, "the save is the changed world's, and it is GameCore's own")
            XCTAssertEqual(after.economy.balance, before - next.price)
            XCTAssertEqual(after.stationCapacity(of: site.id), next.capacity)
        }

        XCTAssertEqual(offer(site.handle, site.station), [2, 16_000, 0, 0, 0, 0, Int64(rgStatusExpansionMaxedOut), people, 0, 4, 4, 7])
        try assertRefused(site, rgStatusExpansionMaxedOut)
    }

    func testAQuietOrRarelyFullStationIsNotExpanded() throws {
        let quiet = try site(trips: 100)
        defer { worldFree(quiet.handle) }
        XCTAssertLessThan(try XCTUnwrap(offer(quiet.handle, quiet.station))[7], StationExpansion.concourse.threshold)
        try assertRefused(quiet, rgStatusStationTooQuiet)

        // Full on three days of the seven.
        let roomy = try site(fullDays: 0b1011)
        defer { worldFree(roomy.handle) }
        XCTAssertEqual(offer(roomy.handle, roomy.station)?[9], 3)
        try assertRefused(roomy, rgStatusStationNotFull)
    }

    func testWithoutTheMoneyNothingIsExpanded() throws {
        for balance in [StationExpansion.concourse.price - Money(1), .zero, Money(-5)] {
            let poor = try site { world, _ in world.economy.settle(balance - world.economy.balance) }
            defer { worldFree(poor.handle) }
            XCTAssertEqual(try world(poor.handle).economy.balance, balance)
            XCTAssertEqual(offer(poor.handle, poor.station)?[4], StationExpansion.concourse.price.amount, "the price stays in sight")
            XCTAssertEqual(offer(poor.handle, poor.station)?[5], 0)
            try assertRefused(poor, rgStatusInsufficientFunds)
        }
        // To the cent.
        let exact = try site { world, _ in world.economy.settle(StationExpansion.concourse.price - world.economy.balance) }
        defer { worldFree(exact.handle) }
        XCTAssertEqual(worldExpandStation(exact.handle, exact.station, nil, nil), rgStatusOk, "the answers may be left out")
        XCTAssertEqual(try world(exact.handle).economy.balance, .zero)
        try assertRefused(exact, rgStatusInsufficientFunds)
    }

    /// The price is this world's (decision 1800), as iOS's card shows it: at half
    /// the cost, free in the red, and with unlimited funds in the red.
    func testThePriceIsWhatThisWorldsRulesCharge() throws {
        let rules: [(inout GameWorld) -> Void] = [
            { $0.setRuleModifiers(WorldRuleModifiers(constructionCostMultiplierPermille: 500)) },
            { world in
                world.economy.settle(Money(-5) - world.economy.balance)
                world.setRuleModifiers(WorldRuleModifiers(noCosts: true))
            },
            { world in
                world.economy.settle(Money(-5) - world.economy.balance)
                world.setUnlimitedFunds(true)
            },
        ]
        for (index, rule) in rules.enumerated() {
            let site = try site { world, _ in rule(&world) }
            defer { worldFree(site.handle) }
            let before = try world(site.handle)
            let card = try XCTUnwrap(StationExpansionCard(station: site.id, in: before))
            let shown = try XCTUnwrap(card.offer)
            XCTAssertTrue(card.canExpand, "\(index)")
            XCTAssertEqual(offer(site.handle, site.station), [
                0, card.capacity, Int64(shown.expansion.rawValue), shown.expansion.capacity, shown.price.amount,
                shown.affordable ? 1 : 0, Int64(rgStatusOk), card.people, shown.threshold, card.fullDays, 4, 7,
            ], "\(index)")
            var paid: Int64 = -1
            XCTAssertEqual(worldExpandStation(site.handle, site.station, nil, &paid), rgStatusOk, "\(index)")
            XCTAssertEqual(paid, shown.price.amount, "\(index)")
            let after = try world(site.handle)
            XCTAssertEqual(after.station(id: site.id)?.expansion, .concourse, "\(index)")
            XCTAssertEqual(after.economy.balance.amount, before.economy.balance.amount - (before.economy.unlimitedFunds ? 0 : paid), "\(index)")
        }
    }

    func testOnlyAPassengerStationOfTheWorldIsATarget() throws {
        var gone: Int64 = 0
        let site = try site { world, _ in
            let other = try world.buildStation(named: "Gone", at: PlanPoint(x: world.bounds.width / 4, y: world.bounds.height / 4)).id
            try world.removeStation(other)
            gone = Int64(other.rawValue)
        }
        defer { worldFree(site.handle) }
        let before = save(site.handle)
        for id in [site.depot, site.signal, gone, 0, -1, 999_999, Int64.max, Int64.min] {
            XCTAssertNil(offer(site.handle, id), "\(id)")
            XCTAssertEqual(worldExpandStation(site.handle, id, nil, nil), rgStatusInvalidTarget, "\(id)")
        }
        XCTAssertNil(offer(nil, site.station))
        XCTAssertEqual(worldExpandStation(nil, site.station, nil, nil), rgStatusInvalidTarget)
        // No more is written than there is room for.
        var short: [Int64] = [-9, -9, -9]
        XCTAssertEqual(worldStationExpansionOffer(site.handle, site.station, &short, 2), 2)
        XCTAssertEqual(short, [0, 4_000, -9])
        XCTAssertEqual(worldStationExpansionOffer(site.handle, site.station, nil, 12), 0)
        XCTAssertEqual(worldStationExpansionOffer(site.handle, site.station, &short, 0), 0)
        XCTAssertEqual(save(site.handle), before)
    }
}
