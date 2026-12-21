import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1607: the Taichung Metro Green Line (`tmrt:TG`) on sale with its
/// Beitun Depot past Beitun Main Station (`way 343357875`). Its 18 trainsets
/// stand at Beitun overnight (`STABLED_AT`) and excess evening sets at
/// THSR Taichung return directly (`BACK_EARLY`). Decision 1714: the depot
/// on its real tracks (``RealLineDepotSite/beitunOnRealTracks``), which
/// take 16 of them, a train to a real track; the other two stand at
/// Beitun Main's platforms.
@MainActor
final class TaichungGreenLineTests: XCTestCase {
    func testTheLineIsBoughtWithBeitunDepotAndEighteenTrainsets() throws {
        let session = try RealLineAcquisitionTests.game(round: "tmrt:TG", side: 1 << 21, heights: true)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "tmrt:TG" }, "tmrt:TG on sale")
        XCTAssertEqual(line.name(in: .traditionalChinese), "臺中捷運綠線")
        XCTAssertEqual(line.name(in: .english), "Taichung Metro Green Line")
        XCTAssertEqual(line.name(in: .japanese), "台中MRTグリーンライン")
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "tmrt:TG"), "taichungGreen")
        XCTAssertEqual(RealLineStock.lineName(ofRealLine: "tmrt:TG", in: .traditionalChinese), "臺中捷運綠線列車")

        let offer = session.realLineOffer(for: line)
        let acquisition = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
        XCTAssertEqual(acquisition.depot?.platforms.count, RealLineDepotSite.beitunOnRealTracks.sidings)
        XCTAssertEqual(acquisition.depot?.platforms.count, 16)
        XCTAssertEqual(acquisition.trains.count, 18)
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")

        let world = session.world
        let depotStation = try XCTUnwrap(world.stations.first(where: \.isDepot))
        XCTAssertEqual(depotStation.name, "北屯機廠")
        let bought = try XCTUnwrap(world.lines.first)
        XCTAssertEqual(bought.depots, [depotStation.id])

        // Within 300 m of the real Beitun Depot stabling tracks' midpoint
        // (ways 506315946 to 506315965, OSM way 343357875).
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let real = WorldVector(frame.worldPosition(latitude: 24.189587, longitude: 120.710444))
        let away = (WorldVector(depotStation.location) - real).length / RealLineAcquisition.metre
        FileHandle.standardError.write(Data("Beitun depot \(Int(away)) m from the real stabling tracks' middle\n".utf8))
        XCTAssertLessThan(away, 300)

        func standing(at id: StationID) -> Int { world.trains.count { world.stationsStoppedAt(by: $0.id).contains(id) } }
        // Decision 1740: all eighteen in the depot, two and more to a
        // track (decision 1725's tandem stabling).
        XCTAssertEqual(standing(at: depotStation.id), 18)
        for stop in bought.stops {
            let name = world.station(id: stop)?.name ?? ""
            XCTAssertEqual(standing(at: stop), 0, name)
        }
    }

    func testTheTaichungMetroGreenLineIsBoughtAndRunsTwoRealDays() throws {
        for rules in [NewGameRules.simple, .realistic] {
            try RealLineAcquisitionTests.buyAndRunRealDay("tmrt:TG", type: .b, tier: .metro, rules: rules)
        }
    }
}
