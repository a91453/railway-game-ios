import Foundation
@testable import GameCore
import GamePresentation
import XCTest

/// What the player reads of selling outside and storage rent (decision
/// 1151): the station panel's rows, the line panel's, the freight totals,
/// the ledger's names and the income statement's two notes, in the three
/// languages.
final class FreightExportTextTests: XCTestCase {
    private let inland = StationID(rawValue: 1)
    private let edge = StationID(rawValue: 2)
    private let line = LineID(rawValue: 1)

    /// Inland (400,000, 100,000) and Edge (960,000, 100,000), by the east
    /// edge of a world 1,000,000 by 200,000 units, a yard at each sending
    /// building materials and a freight line between them, in a company
    /// that keeps books, with outside connections.
    private func world(mode: EconomyMode = .management, outside: Bool = true) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 1_000_000, height: 200_000), economy: GameEconomy(balance: 1_000_000_000_000, costs: testCosts)
        )
        let nodes = try [Int64(400_000), 960_000].map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: 100_000)) }
        let track = try world.buildTrackEdge(from: nodes[0], to: nodes[1])
        try world.buildStation(named: "Inland", at: PlanPoint(x: 400_000, y: 100_000))
        try world.buildStation(named: "Edge", at: PlanPoint(x: 960_000, y: 100_000))
        try world.addTrackPlatform(inland, on: track, from: 0, to: 8_192)
        try world.addTrackPlatform(edge, on: track, from: 560_000 - 8_192, to: 560_000)
        world.setEconomyMode(mode)
        world.setOutsideConnections(outside)
        world.enableBuildingMaterials()
        for station in [inland, edge] {
            try world.buildFreightFacility(at: station)
            try world.setFreightProduct(at: station, to: .materials)
        }
        try world.createLine(named: "Goods", stops: [inland, edge])
        try world.setLineFreight(line, to: true)
        return world
    }

    /// NT$120 a ton and NT$12,000 a day, as sentences write them.
    private let price = Freight.exportPricePerTon.wholeText
    private let rent = Money(1_200_000).wholeText

    func testAnOutsideConnectionsYardSaysWhatItSells() throws {
        var world = try world()
        XCTAssertNil(world.freightExportText(at: inland, in: .english), "Inland is no outside connection")
        XCTAssertEqual(
            world.freightExportText(at: edge, in: .english),
            "Cargo that trains bring here is sold outside: \(price) a ton on top of its fare. Cargo from another outside connection is not bought.\n"
                + "The outside buys 800 t more today (800 t a day from the whole company)."
        )
        XCTAssertEqual(
            world.freightExportText(at: edge, in: .traditionalChinese),
            "火車運到這站的貨會賣到外地：運費之外，每噸再收 \(price)。從別的外地連絡站運來的不收。\n外地今天還收 800 噸（全公司每天 800 噸）。"
        )
        world.freight?.exportedToday = 800
        XCTAssertEqual(
            world.freightExportText(at: edge, in: .traditionalChinese)?.split(separator: "\n").last.map(String.init),
            "外地今天的 800 噸收滿了；午夜前再運來的只算運費。"
        )
        for language in DisplayLanguage.allCases {
            XCTAssertNotNil(world.freightExportText(at: edge, in: language))
        }
        XCTAssertNotEqual(world.freightExportText(at: edge, in: .japanese), world.freightExportText(at: edge, in: .english))
        // Not without books, nor without outside connections.
        XCTAssertNil(try self.world(mode: .free).freightExportText(at: edge, in: .english))
        XCTAssertNil(try self.world(outside: false).freightExportText(at: edge, in: .english))
        // The yard's help says so where it can happen.
        XCTAssertTrue(world.freightYardHelp(in: .traditionalChinese).hasSuffix("在外地連絡站的貨運場卸下的貨還會賣到外地，每天最多 800 噸。"))
        XCTAssertFalse(try self.world(outside: false).freightYardHelp(in: .traditionalChinese).contains("外地"))
    }

    func testAStationSaysWhyItPaysRent() throws {
        var world = try world()
        XCTAssertNil(world.storageRentText(at: inland, in: .english), "nothing stored")
        world.freight?.count(4_200, in: \.materialsReceived)
        _ = world.freight?.storeMaterials(4_200, at: inland, byTrain: true)
        XCTAssertEqual(
            world.storageRentText(at: inland, in: .english),
            "Storage rent \(rent) a day: trains have brought 4200 t of building materials that lie here, and each ton beyond 3000 t pays rent.\n"
                + "The town is not using them as fast as they come: send fewer here, or send them to an outside connection's yard to sell."
        )
        XCTAssertEqual(
            world.storageRentText(at: inland, in: .traditionalChinese),
            "倉租每天 \(rent)：火車運來的建材還有 4200 噸放在這裡，超過 3000 噸的部分要付倉租。\n這裡的城市用得沒有運得快：少送一點來，或改送到外地連絡站的貨運場賣掉。"
        )
        XCTAssertNotEqual(world.storageRentText(at: inland, in: .japanese), world.storageRentText(at: inland, in: .english))
        XCTAssertNil(world.storageRentText(at: edge, in: .english))
        // Without outside connections there is nowhere to sell them.
        var inner = try self.world(outside: false)
        inner.freight?.count(4_200, in: \.materialsReceived)
        _ = inner.freight?.storeMaterials(4_200, at: inland, byTrain: true)
        XCTAssertEqual(
            inner.storageRentText(at: inland, in: .traditionalChinese)?.split(separator: "\n").last.map(String.init),
            "這裡的城市用得沒有運得快：少送一點來。"
        )
        // The line that calls there says what its stations pay, and that
        // it sells at Edge.
        XCTAssertEqual(
            world.freightLineText(line, in: .traditionalChinese),
            "0 列列車載運中：0 噸／0 噸。\n這條線停靠外地連絡站的貨運場：在那裡卸下的貨每噸再賣 \(price)；外地今天還收 800 噸。\n沿線車站放著沒用的建材，每天付倉租 \(rent)。"
        )
        XCTAssertEqual(inner.freightLineText(line, in: .english),
                       "Carrying 0 t of 0 t on 0 trains.\nIts stations pay \(rent) a day in storage rent for building materials nobody is using.")
        XCTAssertNotEqual(world.freightLineText(line, in: .japanese), world.freightLineText(line, in: .english))
    }

    func testTheTotalsSayWhatWasSold() throws {
        var world = try world()
        XCTAssertFalse(try XCTUnwrap(world.freightTotalsText(in: .english)).contains("Sold outside"))
        world.freight?.produced = 1_000
        world.freight?.delivered = 1_000
        world.freight?.exported = 900
        world.freight?.exportedToday = 100
        XCTAssertTrue(try XCTUnwrap(world.freightTotalsText(in: .english)).hasSuffix("Sold outside: 900 t (100 t today)."))
        XCTAssertTrue(try XCTUnwrap(world.freightTotalsText(in: .traditionalChinese)).hasSuffix("賣到外地：累計 900 噸（今天 100 噸）。"))
    }

    func testTheLedgerNamesAndTheIncomeStatementsNotes() throws {
        XCTAssertEqual(LedgerItem.exportRevenue.displayName(in: .traditionalChinese), "外銷收入")
        XCTAssertEqual(LedgerItem.storageRent.displayName(in: .traditionalChinese), "倉租")
        XCTAssertEqual(LedgerEntry.Kind.hourlyExport.displayName(in: .english), "Sold outside (hourly)")
        XCTAssertEqual(LedgerEntry.Kind.dailyStorage.displayName(in: .english), "Storage rent (daily)")
        for name in [LedgerItem.exportRevenue.displayName, LedgerItem.storageRent.displayName,
                     LedgerEntry.Kind.hourlyExport.displayName, LedgerEntry.Kind.dailyStorage.displayName] {
            XCTAssertNotEqual(name(.japanese), name(.english))
        }
        XCTAssertTrue(CompanyAccounts.incomeItems.contains(.exportRevenue))
        XCTAssertFalse(CompanyAccounts.incomeItems.contains(.storageRent))

        // A day that sold NT$96,000 outside of NT$300,000 of freight, and
        // paid NT$12,000 of rent in NT$50,000 of upkeep.
        var summary = FinanceSummary(index: 0, fareRevenue: .zero, operatingCost: .zero, maintenanceCost: Money(5_000_000),
                                     energyCost: .zero, staffCost: .zero, interestCost: .zero)
        summary.freightRevenue = Money(30_000_000)
        summary.exportRevenue = Money(9_600_000)
        summary.storageRent = Money(1_200_000)
        let rows = summary.incomeStatementRows(previous: nil, in: .traditionalChinese)
        let titles = rows.map(\.title)
        let freight = try XCTUnwrap(titles.firstIndex(of: "貨運收入"))
        XCTAssertEqual(titles[freight + 1], "其中外銷收入")
        XCTAssertEqual(rows[freight + 1].current, Money(9_600_000))
        XCTAssertEqual(rows[freight + 1].style, .note)
        let upkeep = try XCTUnwrap(titles.firstIndex(of: "維護成本"))
        XCTAssertEqual(titles[upkeep + 1], "其中倉租")
        XCTAssertEqual(rows[upkeep + 1].current, Money(-1_200_000))
        // The notes add nothing to the profit: freight in, upkeep out.
        XCTAssertEqual(summary.operatingProfit, Money(30_000_000 - 5_000_000))
        // A period with neither shows neither.
        var plain = summary
        plain.exportRevenue = .zero
        plain.storageRent = .zero
        let plainTitles = plain.incomeStatementRows(previous: nil, in: .traditionalChinese).map(\.title)
        XCTAssertFalse(plainTitles.contains("其中外銷收入") || plainTitles.contains("其中倉租"))
        XCTAssertTrue(plain.incomeStatementRows(previous: summary, in: .traditionalChinese).map(\.title).contains("其中倉租"), "the period before had some")
    }
}
