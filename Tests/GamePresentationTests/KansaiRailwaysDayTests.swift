import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Kansai's map pack (decision 1262), each bundle bought and run a day,
/// with the helpers of ``KansaiRailwaysTests``. Decision 1452 (CIOPT-35):
/// a class of its own, as its time grows with every Kansai line on sale.
@MainActor
final class KansaiRailwaysDayTests: XCTestCase {
    // MARK: - Bought

    /// Each bundle on sale is offered on the map, bought with its
    /// trains, and runs a whole day with no train in a deadlock.
    func testEachLineIsBoughtAndRunsADay() throws {
        let realistic = try KansaiRailwaysTests.kansai(rules: .realistic)
        XCTAssertEqual(realistic.buyableRealLines.map(\.id).sorted(), KansaiRailwaysTests.onSale)
        for bundle in realistic.realLineBundles {
            let ids = bundle.lines.map(\.id)
            let needsBlocks = ids.contains { RealBranchLine.onSaleInBlockSectionsOnly.contains($0) }
            let session = try KansaiRailwaysTests.kansai(rules: needsBlocks ? .realistic : nil)
            let match = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == ids }, ids.joined(separator: "+"))
            let offer = session.realLineBundleOffer(for: match)
            XCTAssertNil(offer.problemText(in: .traditionalChinese), ids.joined(separator: "+"))
            XCTAssertTrue(session.acquireRealLines(offer), "\(ids.joined(separator: "+")): \(session.message?.text ?? "")")
            let ranLines = try ids.map { id -> ServiceLine in
                let bought = try XCTUnwrap(session.world.acquisition(of: id), id)
                let ran = try XCTUnwrap(session.world.line(id: try XCTUnwrap(bought.line)), id)
                XCTAssertGreaterThan(ran.assignedTrains.count, 0, id)
                return ran
            }
            var played = session.world
            var stuck = 0
            for _ in 0..<(24 * 60) {
                try played.advance(ticks: 1)
                if !played.deadlockedTrains().isEmpty { stuck += 1 }
            }
            XCTAssertEqual(stuck, 0, "\(ids.joined(separator: "+")): minutes of the day with a deadlock")
            for ran in ranLines {
                let after = try XCTUnwrap(played.line(id: ran.id))
                XCTAssertGreaterThan(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, 0, ran.name)
            }
        }
    }
}
