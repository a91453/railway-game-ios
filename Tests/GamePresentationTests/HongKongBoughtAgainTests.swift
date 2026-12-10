import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 528 on Hong Kong's map (`HongKongMapTests`): a line of the
/// three sold together (decision 862) removed and bought again. A class
/// of its own so the CI shards can deal it apart from the other Hong
/// Kong tests.
@MainActor
final class HongKongBoughtAgainTests: XCTestCase {
    /// The Airport Express, the Tung Chung Line and the Disneyland Resort
    /// Line bought together, the Airport Express is removed in its panel:
    /// it is on sale again alone and is bought again, taking up the track
    /// it left, which no train of the other two runs onto. It was refused
    /// (「這裡不能建軌道…」): at Hong Kong, Kowloon and Tsing Yi, which the
    /// other lines still call at, the platforms on the lane left counted
    /// as theirs, were kept, and the line laid again came onto them.
    ///
    /// Decision 1289: the Airport Express is laid onto the Tung Chung
    /// Line's track west of Tsing Yi (decision 1281), so what it leaves
    /// is joined to that line's track and still is none of its; and the
    /// Tung Chung Line is not removed while the Airport Express runs on
    /// its track (it was removed and bought again here before).
    func testALineOfTheAirportThreeRemovedIsBoughtAgain() throws {
        let ids = ["hkmtr:AEL", "hkmtr:TCL", "hkmtr:DRL"]
        let session = try HongKongMapTests.hongKong()
        // Decision 1058: the Tung Chung Line and the Airport Express
        // together, the Disneyland Resort Line by itself.
        try TimetableCheckupAllBoughtTests.buyAsSold(["hkmtr:TCL", "hkmtr:AEL", "hkmtr:DRL"], in: session)

        let local = try XCTUnwrap(session.world.acquisition(of: "hkmtr:TCL")?.line)
        let refusal = try XCTUnwrap(session.lineRemovalRefusal(local), "the Airport Express runs on the Tung Chung Line's track")
        session.selectLine(local)
        session.removeSelectedLine()
        XCTAssertNotNil(session.world.line(id: local))
        XCTAssertEqual(session.message?.text, refusal)

        for id in ["hkmtr:AEL"] {
            let others = ids.filter { $0 != id }
            let theirs = Set(others.flatMap { session.world.acquisition(of: $0)?.track ?? [] })
            XCTAssertFalse(theirs.isEmpty, id)
            func theirPlatforms() -> [String] {
                session.world.network.platforms.filter { theirs.contains($0.edge) }.map { "\($0.station) \($0.edge) \($0.start)" }
            }
            let platforms = theirPlatforms()
            let stations = session.world.stations.count
            let trains = session.world.trains.count

            let removed = try XCTUnwrap(session.world.acquisition(of: id)?.line, id)
            session.selectLine(removed)
            session.removeSelectedLine()
            XCTAssertNil(session.world.line(id: removed), "\(id): \(session.message?.text ?? "")")
            let left = Set(session.world.trackLeft(by: id))
            XCTAssertFalse(left.isEmpty, "\(id): its track stays")
            XCTAssertTrue(left.isDisjoint(with: theirs), "\(id): track of its own")
            // The stations it shared are still called at, but by trains
            // that cannot get onto the lane it left.
            let used = RealLineClearing.edgesInUse(in: session.world)
            XCTAssertTrue(left.isDisjoint(with: used), "\(id): \(left.intersection(used).count) of the \(left.count) pieces it left count as in use")
            XCTAssertTrue(theirs.isSubset(of: used.union(theirs.filter { session.world.network.platforms(on: $0).isEmpty })), "\(id): the others' platforms are in use")

            let listed = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == id } }, "\(id) on sale again")
            XCTAssertEqual(listed.lines.map(\.id), [id], "alone: the other two are the company's")
            let offer = session.realLineBundleOffer(for: listed)
            XCTAssertNil(offer.problemText(in: .traditionalChinese), "\(id): \(offer.problemText(in: .traditionalChinese) ?? "")")
            let clearing = try XCTUnwrap(offer.acquisitions?.first?.clearing, "\(id): the lane it left taken up")
            XCTAssertEqual(Set(clearing.edges.map(TrackEdgeID.edge)), left, "\(id): all it left, and only that")
            XCTAssertNil(clearing.shared, id)
            XCTAssertTrue(session.acquireRealLines(offer), "\(id): \(session.message?.text ?? "")")

            XCTAssertEqual(session.world.trackLeft(by: id), [], "\(id): bought again, nothing is left")
            XCTAssertEqual(session.world.stations.count, stations, "\(id): its stations are the ones it left")
            XCTAssertEqual(session.world.trains.count, trains, "\(id): with its trains")
            XCTAssertTrue(theirs.allSatisfy { session.world.network.edge($0) != nil }, "\(id): the other lines' track stays")
            XCTAssertEqual(theirPlatforms(), platforms, "\(id): and their platforms")
            for line in ids {
                let bought = try XCTUnwrap(session.world.acquisition(of: line)?.line, "\(id) \(line)")
                XCTAssertFalse(try XCTUnwrap(session.world.line(id: bought)).assignedTrains.isEmpty, "\(id) \(line)")
            }
        }
        XCTAssertNotNil(session.lineRemovalRefusal(local), "bought again, the Airport Express is on the Tung Chung Line's track again")
    }
}
