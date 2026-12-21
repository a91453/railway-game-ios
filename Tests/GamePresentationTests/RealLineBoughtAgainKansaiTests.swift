import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 528 on Kansai's map (decision 1262): each of its lines on sale
/// removed in its panel and bought again. A class of its own, as
/// ``RealLineBoughtAgainKyushuTests``.
@MainActor
final class RealLineBoughtAgainKansaiTests: XCTestCase {
    /// Each standalone line on sale is sold, removed and bought again by
    /// itself; the bundled Sanyo + Tokaido Shinkansen (decision 1301) and
    /// Hanwa + Kansai Airport + Haruka (decision 1303) and Hanshin + Kintetsu (decision 1333) are tested in their
    /// dedicated suites because their lines share tracks across the bundle;
    /// Keihan's two lines and Nankai's two (decision 1349), each sold
    /// together, in `KansaiWave2BKeihanNankaiTests`.
    func testKansaisLinesAreBoughtAgain() throws {
        let bundled: Set<String> = ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:R", "jrwest:S", "jrwest:HRK", "hanshin:HS", "hanshin:HSN", "kintetsu:A",
                                    "keihan:KH", "keihan:KHN", "nankai:NK", "nankai:NKA"]
        for id in KansaiRailwaysTests.onSale where !bundled.contains(id) {
            try RealLineBoughtAgainTests.boughtAgain([id]) { try KansaiRailwaysTests.kansai() }
        }
    }

    /// Decision 1350: the Nozomi and Hikari through service (decision
    /// 1301) removed gives the Sanyo Shinkansen back the 36 runs it took
    /// (18 each way): its 244 are its 280 again, each run as bought, the
    /// ones given back first sent on the day a line bought now would be.
    /// Then the Tokaido Shinkansen removed and bought again plans the
    /// through service again, which takes the same 36 (244 + 36).
    /// (Decision 1723: Shin-Kobe's 06:00 and 06:07:30 are not run, two
    /// runs fewer than before.)
    func testTheShinkansenThroughServiceRemovedGivesTheSanyoRunsBack() throws {
        let sanyo = KansaiShinkansenThroughTests.sanyo, tokaido = KansaiShinkansenThroughTests.tokaido
        let session = try KansaiRailwaysTests.kansai(flat: false, rules: .realistic)
        let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == [sanyo, tokaido] })
        let offer = session.realLineBundleOffer(for: bundle)
        let plans = try XCTUnwrap(offer.acquisitions)
        let sanyoPlan = try XCTUnwrap(plans.first { $0.realLine == sanyo })
        let taken = try XCTUnwrap(plans.first { $0.realLine == tokaido }?.through?.takesRuns)
        let bought = sanyoPlan.runs.map { RealLineLaying.turned($0, last: sanyoPlan.stops.count - 1) }
        XCTAssertEqual(bought.count, 280)
        XCTAssertEqual(taken.count, 2 * KansaiShinkansenThroughRuns.runsEachWay)
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")

        let sanyoLine = try XCTUnwrap(session.world.acquisition(of: sanyo)?.line)
        let kept = Set(taken)
        XCTAssertEqual(session.world.line(id: sanyoLine)?.runs, bought.indices.filter { !kept.contains($0) }.map { bought[$0] })
        let through = try XCTUnwrap(session.world.acquisition(of: KansaiShinkansenThroughRuns.realLineID)?.line)
        XCTAssertNil(session.lineRemovalRefusal(through))
        session.selectLine(through)
        session.removeSelectedLine()
        XCTAssertNil(session.world.line(id: through), session.message?.text ?? "")
        XCTAssertNil(session.world.acquisition(of: KansaiShinkansenThroughRuns.realLineID))

        let restored = try XCTUnwrap(session.world.line(id: sanyoLine))
        XCTAssertEqual(restored.runs.count, 280)
        func counted(_ runs: [LineRun]) -> [LineRun: Int] { runs.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
        XCTAssertEqual(counted(restored.runs), counted(bought), "every run as bought")
        let done = LineAcquisition.firstServiceDay(at: session.world.clock.now) - 1
        for run in taken.map({ bought[$0] }) {
            let index = try XCTUnwrap(restored.runs.firstIndex(of: run))
            XCTAssertEqual(restored.runDays[index], done >= 0 ? done : nil)
        }
        // The through service gone, there is nothing more to give back.
        XCTAssertNil(KansaiShinkansenThroughRuns.runsGivenBack(removing: through, in: session.world))

        // The Tokaido Shinkansen removed and bought again: the through
        // service again, on the same 36 runs.
        let tokaidoLine = try XCTUnwrap(session.world.acquisition(of: tokaido)?.line)
        XCTAssertNil(session.lineRemovalRefusal(tokaidoLine))
        session.selectLine(tokaidoLine)
        session.removeSelectedLine()
        XCTAssertNil(session.world.line(id: tokaidoLine), session.message?.text ?? "")
        let listed = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == tokaido } })
        XCTAssertEqual(listed.lines.map(\.id), [tokaido])
        let again = session.realLineBundleOffer(for: listed)
        XCTAssertNil(again.problemText(in: .traditionalChinese), again.problemText(in: .traditionalChinese) ?? "")
        XCTAssertTrue(session.acquireRealLines(again), session.message?.text ?? "")
        let world = session.world
        let throughAgain = try XCTUnwrap(world.acquisition(of: KansaiShinkansenThroughRuns.realLineID)?.line.flatMap { world.line(id: $0) })
        XCTAssertEqual(throughAgain.runs.count, 2 * KansaiShinkansenThroughRuns.runsEachWay)
        let sanyoAgain = try XCTUnwrap(world.line(id: sanyoLine))
        XCTAssertEqual(sanyoAgain.runs.count, 280 - 2 * KansaiShinkansenThroughRuns.runsEachWay)
        XCTAssertEqual(counted(sanyoAgain.runs), counted(bought.indices.filter { !kept.contains($0) }.map { bought[$0] }))
    }
}
