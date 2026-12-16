@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1640. Measure the actual stations after building on Taiwan's
/// terrain, independently of the coordinates used to lay the yards.
@MainActor
enum MetroDepotChecks {
    static func buy(
        _ id: String, names: [String], stock: String, stockNames: [String], type: TrainType, cars: Int,
        overnight: [String: Int], yards: [(name: String, end: String, latitude: Double, longitude: Double)]
    ) throws {
        let session = try RealLineAcquisitionTests.game(round: id, side: 1 << 21, heights: true)
        session.water = try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json"))
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id })
        let languages: [DisplayLanguage] = [.traditionalChinese, .english, .japanese]
        XCTAssertEqual(languages.map { line.name(in: $0) }, names)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: id), stock)
        XCTAssertEqual(languages.map { RealLineStock.lineName(ofRealLine: id, in: $0) }, stockNames)
        XCTAssertEqual(session.realLineBundle(of: line).lines.map(\.id), [id])
        let runs = try XCTUnwrap(session.railways?.metroRuns[id])
        XCTAssertEqual(runs.overnight, overnight)
        let published = runs.runs.filter { !$0.positioning && !$0.train.hasPrefix("出庫") }
        XCTAssertEqual(published.count, id == "trtc:Y" ? 587 : 955)
        XCTAssertEqual(runs.runs.filter(\.positioning).count, id == "trtc:Y" ? 14 : 4)
        if id == "trtc:Y" {
            let pullOuts = runs.runs.filter { $0.train.hasPrefix("出庫") }
            XCTAssertEqual(pullOuts.count, 9)
            XCTAssertEqual(pullOuts.filter { $0.calls.first?.station == "十四張" }.count, 5)
            XCTAssertEqual(pullOuts.filter { $0.calls.last?.station == "十四張" }.count, 4)
        }
        let offer = session.realLineOffer(for: line)
        let purchase = try XCTUnwrap(offer.acquisition, offer.problem ?? id)
        XCTAssertEqual(purchase.trainType, type)
        XCTAssertEqual(purchase.cars, cars)
        XCTAssertEqual(purchase.trains.count, overnight.values.reduce(0, +))
        let price = try XCTUnwrap(offer.price)
        XCTAssertGreaterThan(price.total, .zero)
        print("\(id) price \(price.total.moneyText)")
        let balance = session.world.economy.balance
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        XCTAssertEqual(session.world.economy.balance, balance - price.total)
        let card = try XCTUnwrap(session.lastLineAcquired)
        XCTAssertEqual(card.ends.from, runs.stops.first)
        XCTAssertEqual(card.ends.to, runs.stops.last)
        XCTAssertEqual(card.trains, purchase.trains.count)
        let world = session.world
        let bought = try XCTUnwrap(world.lines.first)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let sites = RealLineDepotSite.sites(of: id)
        XCTAssertEqual(sites.count, yards.count)
        XCTAssertEqual(bought.depots.count, yards.count)
        var expected = overnight
        for yard in yards {
            let site = try XCTUnwrap(sites.first { $0.chinese == yard.name })
            XCTAssertNil(site.beyond)
            XCTAssertTrue(site.compact)
            XCTAssertTrue(site.standsClearOfItsCrossover)
            XCTAssertEqual(site.stablesFor, yard.end)
            XCTAssertNotEqual(site.name(in: .japanese), site.name(in: .english))
            let depot = try XCTUnwrap(world.stations.first { $0.isDepot && $0.name == yard.name })
            XCTAssertTrue(bought.depots.contains(depot.id))
            expected[yard.name] = expected.removeValue(forKey: yard.end)
            XCTAssertEqual(world.network.platforms(of: depot.id).count, expected[yard.name])
            let real = WorldVector(frame.worldPosition(latitude: yard.latitude, longitude: yard.longitude))
            let away = (WorldVector(depot.location) - real).length / RealLineAcquisition.metre
            print("\(yard.name) \(away) m")
            XCTAssertLessThan(away, 300)
        }
        let standing = world.trains.flatMap { world.stationsStoppedAt(by: $0.id) }.compactMap { world.station(id: $0)?.name }
        XCTAssertEqual(Dictionary(grouping: standing, by: { $0 }).mapValues(\.count), expected)
    }

    static func interchanges(_ id: String, _ other: String, _ third: String, shared: String) throws {
        for order in [[id, other, third], [third, other, id]] {
            let session = try RealLineAcquisitionTests.game(round: id, balance: Money(1_000_000_000_000), side: 1 << 23, heights: true)
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            var world = session.world
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: world), [], "\(order)")
            let stations = world.stations.filter { $0.name == shared }
            XCTAssertEqual(stations.count, 1, "\(order)")
            let station = try XCTUnwrap(stations.first)
            let gap = try XCTUnwrap(SharedStationLayoutTests.between(id, other, at: station.id, in: laid))
            XCTAssertGreaterThanOrEqual(gap.distance, 4)
            if id == "trtc:Y" {
                let terminal = world.stations.filter { $0.name == "新北產業園區" || $0.name == "新北產業園區站" }
                XCTAssertEqual(terminal.count, 1, "\(order)")
                let airport = try XCTUnwrap(SharedStationLayoutTests.between(id, third, at: try XCTUnwrap(terminal.first).id, in: laid))
                XCTAssertGreaterThanOrEqual(airport.distance, 4)
            } else {
                // The Red Line and the light rail have separate, nearby
                // stops. stacked() only compares one station's platforms.
                for (red, tram) in [("凱旋", "前鎮之星"), ("凹子底", "愛河之心")] {
                    let a = try XCTUnwrap(world.stations.first { $0.name == red })
                    let b = try XCTUnwrap(world.stations.first { $0.name == tram })
                    let first = laid.filter { $0.station == a.id && $0.line == id }.flatMap(\.points)
                    let second = laid.filter { $0.station == b.id && $0.line == third }.flatMap(\.points)
                    let distances = first.flatMap { p in second.map { q in (WorldVector(p.plan) - WorldVector(q.plan)).length } }
                    let metres = try XCTUnwrap(distances.min()) / RealLineAcquisition.metre
                    XCTAssertGreaterThanOrEqual(metres, 4, red)
                    XCTAssertLessThan(metres, 300, red)
                }
            }
            for _ in 0..<8 { try world.advance(ticks: 60) }
            for key in order {
                let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: key)?.line, key)))
                XCTAssertEqual(line.depots.count, RealLineDepotSite.sites(of: key).count, key)
                XCTAssertTrue(line.runDays.contains { $0 != nil }, "\(order) \(key)")
            }
        }
    }
}

@MainActor
final class KaohsiungRedLineTests: XCTestCase {
    func testRedLineDepots() throws {
        try MetroDepotChecks.buy(
            "krtc:KR", names: ["高雄捷運紅線", "Kaohsiung Metro Red Line", "高雄メトロレッドライン"],
            stock: "kaohsiung", stockNames: ["高雄捷運列車", "Kaohsiung Metro train", "高雄メトロ車両"], type: .a, cars: 3,
            overnight: ["小港": 13, "岡山車站": 12, "三多商圈": 1, "楠梓科技園區": 1],
            yards: [("高雄捷運南機廠", "小港", 22.583887, 120.3321905), ("高雄捷運北機廠", "岡山車站", 22.7737285, 120.3039945)]
        )
    }

    func testInterchanges() throws {
        try MetroDepotChecks.interchanges("krtc:KR", "krtc:KO", "krtc:C", shared: "美麗島")
    }

    func testTwoDays() throws {
        for rules in [NewGameRules.simple, .realistic] {
            try RealLineAcquisitionTests.buyAndRunRealDay("krtc:KR", type: .a, tier: .metro, rules: rules, checkFirstDay: true)
        }
    }
}
