@testable import GamePresentation
import XCTest

/// Decision 1890: one tap into a followed train's cab and one back out.
final class Map3DCabShortcutTests: XCTestCase {
    private typealias View = Map3DFollow.View

    /// The follow bar as the screen holds it: the view, and the way out,
    /// kept as the view changes.
    private struct Bar {
        var view: Map3DFollow.View
        var outside: Map3DFollow.View = .back

        mutating func tap(_ option: Map3DFollow.View) {
            let old = view
            view[leavingCabTo: outside] = option
            note(from: old)
        }

        /// A train's tag, its Cab end.
        mutating func tapCabTag() {
            let old = view
            view = .cab
            note(from: old)
        }

        private mutating func note(from old: Map3DFollow.View) {
            guard old != view else { return }
            outside = Map3DFollow.View.wayOutOfCab(kept: outside, from: old, to: view)
        }
    }

    func testCabGoesInAndBackOutToTheViewBefore() {
        for before in View.allCases where before != .cab && before != .station {
            var bar = Bar(view: before)
            bar.tap(.cab)
            XCTAssertEqual(bar.view, .cab, "\(before)")
            bar.tap(.cab)
            XCTAssertEqual(bar.view, before)
            bar.tap(.cab)
            XCTAssertEqual(bar.view, .cab, "and in again")
        }
    }

    func testAnyOtherChoiceIsTakenAsItIs() {
        for before in View.allCases {
            for option in View.allCases where option != .cab {
                var bar = Bar(view: before, outside: .side)
                bar.tap(option)
                XCTAssertEqual(bar.view, option, "\(before) → \(option)")
            }
        }
    }

    /// The next stop may be too far for the platform's view by then.
    func testOutOfTheCabIsNeverThePlatform() {
        var bar = Bar(view: .station)
        bar.tap(.cab)
        bar.tap(.cab)
        XCTAssertEqual(bar.view, .back)
    }

    func testATagGoesStraightIntoTheCabAndTheBarBackOut() {
        var bar = Bar(view: .aboveBack)
        bar.tapCabTag()
        XCTAssertEqual(bar.view, .cab)
        bar.tap(.cab)
        XCTAssertEqual(bar.view, .aboveBack)
    }

    /// The view is kept on the device: a train may be followed from the cab
    /// from the start, with no view before it.
    func testFollowedFromTheCabFromTheStartTheWayOutIsBehindTheTrain() {
        var bar = Bar(view: .cab)
        bar.tapCabTag()
        bar.tap(.cab)
        XCTAssertEqual(bar.view, .back)
    }

    func testTheTagsWordsAreTheFollowBars() {
        XCTAssertEqual(View.cab.text(in: .traditionalChinese), "駕駛室")
        XCTAssertEqual(View.cab[leavingCabTo: .side], .cab, "the bar shows the view as it is")
    }
}
