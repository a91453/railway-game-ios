import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1617: the Kaohsiung Metro Orange Line (`krtc:KO`) on sale with
/// its Daliao Depot past Daliao. All 12 trainsets stand in the depot
/// overnight (`STABLED_AT`) and spare evening sets at Hamasen go straight
/// back (`BACK_EARLY`). It meets the Circular Light Rail only at Hamasen,
/// so it is sold by itself (`RealLineBundle.interchangeOnly`).
@MainActor
final class KaohsiungOrangeLineTests: XCTestCase {
    func testTheLineIsBoughtWithDaliaoDepotAndTwelveTrainsets() throws {
        let session = try RealLineAcquisitionTests.game(round: "krtc:KO", side: 1 << 21, heights: true)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "krtc:KO" }, "krtc:KO on sale")
        XCTAssertEqual(line.name(in: .traditionalChinese), "高雄捷運橘線")
        XCTAssertEqual(line.name(in: .english), "Kaohsiung Metro Orange Line")
        XCTAssertEqual(line.name(in: .japanese), "高雄メトロオレンジライン")
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "krtc:KO"), "kaohsiung")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "krtc:KO", in: .traditionalChinese), "高雄捷運列車")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "krtc:KO", in: .english), "Kaohsiung Metro train")
        XCTAssertEqual(session.realLineBundle(of: line).lines.map(\.id), ["krtc:KO"], "sold by itself")

        let offer = session.realLineOffer(for: line)
        let acquisition = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
        XCTAssertEqual(acquisition.depot?.platforms.count, RealLineDepotSite.daliao.sidings)
        XCTAssertEqual(acquisition.depot?.platforms.count, 12)
        XCTAssertEqual(acquisition.trains.count, 12)
        XCTAssertEqual(acquisition.cars, 3)
        XCTAssertEqual(acquisition.trainType, .a, "the heavy metro, as the demo's Orange Line")
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")

        let world = session.world
        let depotStation = try XCTUnwrap(world.stations.first(where: \.isDepot))
        XCTAssertEqual(depotStation.name, "大寮機廠")
        let bought = try XCTUnwrap(world.lines.first)
        XCTAssertEqual(bought.depots, [depotStation.id])

        // Within 300 m of the middle of the real Daliao Depot's stabling
        // tracks (``RealLineDepotSite/yard``'s two ends).
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let real = WorldVector(frame.worldPosition(latitude: 22.615228, longitude: 120.395858))
        let away = (WorldVector(depotStation.location) - real).length / RealLineAcquisition.metre
        FileHandle.standardError.write(Data("Daliao depot \(Int(away)) m from the real stabling tracks' middle\n".utf8))
        XCTAssertLessThan(away, 300)

        func standing(at id: StationID) -> Int { world.trains.count { world.stationsStoppedAt(by: $0.id).contains(id) } }
        XCTAssertEqual(standing(at: depotStation.id), 12)
        for stop in bought.stops {
            XCTAssertEqual(standing(at: stop), 0, world.station(id: stop)?.name ?? "")
        }
    }

    /// Decision 1058's rule for a line sold by itself: bought before and
    /// after the line it meets (the Circular Light Rail, at Hamasen), both
    /// are laid cleanly around one shared Hamasen station without stacked
    /// platforms (the Orange Line runs underground below the street-level
    /// light rail), and both pull trains out of their depots and dispatch
    /// morning runs.
    func testBoughtBeforeAndAfterTheCircularLightRail() throws {
        for order in [["krtc:C", "krtc:KO"], ["krtc:KO", "krtc:C"]] {
            let session = try RealLineAcquisitionTests.game(round: order[0], side: 1 << 21, heights: true, rules: .realistic)
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            var world = session.world
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(world.stations.filter { $0.name == "哈瑪星" }.count, 1, "\(order): one Hamasen station")
            for _ in 0..<8 { try world.advance(ticks: 60) }
            for id in order {
                let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line, id)), id)
                XCTAssertFalse(line.assignedTrains.isEmpty, "\(order) \(id): trains assigned")
                XCTAssertTrue(line.runDays.contains { $0 != nil }, "\(order) \(id): runs dispatched")
            }
        }
    }

    func testTheKaohsiungMetroOrangeLineIsBoughtAndRunsTwoRealDays() throws {
        for rules in [NewGameRules.simple, .realistic] {
            try RealLineAcquisitionTests.buyAndRunRealDay("krtc:KO", type: .a, tier: .metro, rules: rules)
        }
    }
}
