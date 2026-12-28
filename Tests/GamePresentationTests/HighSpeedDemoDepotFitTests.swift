@testable import GamePresentation
import XCTest

/// Decision 661 (review L13-10): a timetable whose night sets the depots
/// cannot hold, or a depot that keeps a line the spec does not have, makes
/// a demo's layout throw rather than stop the app; and a depot names the
/// lines it keeps, so the kinds' order does not move them. On the TRA
/// demo's spec, the one ``HighSpeedDemo/Layout`` lays out since decision
/// 2354.
final class HighSpeedDemoDepotFitTests: XCTestCase {
    /// Every depot one siding: the sets at night fit nowhere.
    func testDepotsTooSmallForTheNightSetsThrow() throws {
        var spec = TRADemo.spec
        spec.depots = spec.depots.map { var depot = $0; depot.sidings = 1; return depot }
        XCTAssertThrowsError(try HighSpeedDemo.Layout(railways: TRADemoTests.railways(), spec: spec)) { error in
            XCTAssertEqual(error as? HighSpeedDemo.Failure, .depotsDoNotFit)
        }
    }

    /// A depot keeping a line no kind of the spec is.
    func testADepotKeepingAnUnknownLineThrows() throws {
        var spec = TRADemo.spec
        spec.depots[0].lines = ["THSR Seven Stops"]
        XCTAssertThrowsError(try HighSpeedDemo.Layout(railways: TRADemoTests.railways(), spec: spec)) { error in
            XCTAssertEqual(error as? HighSpeedDemo.Failure, .depotsDoNotFit)
        }
    }

    /// The lines a depot keeps follow the kinds' names wherever they stand.
    func testADepotsLinesFollowTheKindsNamesNotTheirOrder() {
        let kinds = Array(TRADemo.kinds.prefix(3))
        var (first, second) = (TRADemo.depots[0], TRADemo.depots[1])
        first.lines = kinds.prefix(2).map(\.english)
        second.lines = [kinds[2].english]
        XCTAssertEqual(first.lineIndices(in: kinds), [0, 1])
        XCTAssertEqual(second.lineIndices(in: kinds), [2])
        let reversed = Array(kinds.reversed())
        XCTAssertEqual(first.lineIndices(in: reversed), [2, 1])
        XCTAssertEqual(second.lineIndices(in: reversed), [0])
        XCTAssertNil(TRADemo.depots[2].lineIndices(in: kinds), "a depot that names none keeps every line's sets")
    }
}
