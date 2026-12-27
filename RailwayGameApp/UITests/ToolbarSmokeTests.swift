import XCTest
import GamePresentation

@MainActor
final class ToolbarSmokeTests: XCTestCase {
    func testEnglishToolbar() {
        checkToolbar(language: "en", locale: "en_US", queries: [
            "Construction", "Track network tool", "Train tool", "Building tool", "Done building",
        ])
    }

    func testTraditionalChineseToolbar() {
        // Identifiers, not translated text: the wording is the localization
        // check's (localization.yml), not this test's.
        checkToolbar(language: "zh-Hant", locale: "zh_TW", queries: [
            "dock.build", "tool.network", "tool.train", "tool.building", "tool.select",
        ])
    }

    /// The app has no Korean interface: someone who reads Korean first and
    /// Traditional Chinese second gets the Chinese one, not English. (This
    /// was Japanese first until the Japanese interface, #2815; main
    /// 550e1377's full lane, run 46018530736, then showed 鉄道ゲーム.)
    func testKoreanThenTraditionalChineseGetsChinese() {
        checkStartBrand(languages: "(ko, zh-Hant)", locale: "ko_KR", expected: BuiltBrand.current.chinese)
    }

    /// Japanese first gets the Japanese interface (#2815), even with
    /// Traditional Chinese second.
    func testJapaneseThenTraditionalChineseGetsJapanese() {
        checkStartBrand(languages: "(ja, zh-Hant)", locale: "ja_JP", expected: BuiltBrand.current.name(in: .japanese))
    }

    private func checkStartBrand(languages: String, locale: String, expected: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", languages, "-AppleLocale", locale]
        app.launch()
        defer { app.terminate() }
        let brand = app.staticTexts["start.brand"]
        XCTAssertTrue(brand.appears(within: 10))
        XCTAssertEqual(brand.label, expected)
        XCTAssertTrue(app.buttons["start.newGame"].exists)
    }

    private func checkToolbar(language: String, locale: String, queries: [String]) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        defer { app.terminate() }

        let brand = app.staticTexts["start.brand"]
        XCTAssertTrue(brand.appears(within: 10))
        XCTAssertEqual(brand.label, language == "en" ? BuiltBrand.current.english : BuiltBrand.current.chinese)

        // The app opens on the start screen; start a new game from it.
        let newGame = app.buttons["start.newGame"]
        guard newGame.appears(within: 10) else {
            XCTFail("Missing start screen button: New Game")
            return
        }
        newGame.tap()
        app.chooseBlankMap()

        // Decision 114: Build opens the tools at the map's edge, and Done
        // closes them; so each is tapped in this order.
        for query in queries {
            let button = app.buttons[query]
            guard button.appears(within: 10) else {
                XCTFail("Missing toolbar button: \(query)")
                return
            }
            XCTAssertTrue(button.becomesHittable(), "Toolbar button cannot be tapped: \(query)")
            button.tap()
        }
    }
}

/// This class is absent from ios-build.yml's PR gate selection.
@MainActor
final class LineRoutePreferenceUITests: XCTestCase {
    /// Decision 61: a new UI test stays in the full lane. Decision 196,
    /// later: the lines panel's "Advanced" switch folds the tracks each leg
    /// takes on a phone and shows them again when turned on; decision 481:
    /// the service day is on the network's own page. Then the leg's menu
    /// binds a platform to a real-world demo leg and can restore automatic
    /// routing. Decision 640: one test, as both opened the same demo's
    /// Lines panel (some three minutes each on the runners).
    func testTheAdvancedSwitchShowsTheTracksAndALegCanSelectAPhysicalPlatform() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.realWorld")
        openLinesPanel(in: app)
        setAdvanced(false, in: app)
        // Decision 481: the switch, and the service day behind "Whole
        // network", on the list; the tracks on the line's own page.
        XCTAssertTrue(app.buttons["lines.network"].appears(within: 10))
        XCTAssertFalse(app.buttons["Split the Longest Band"].exists)
        app.openLinePage()
        app.showLinePage("Stops", "停靠站", trailing: true)
        XCTAssertFalse(app.buttons["line.route.-1.0.1"].exists)
        app.closeLinePage()
        setAdvanced(true, in: app)
        app.openLinePage()
        // Decision 779: the stopping patterns are on the Stops page.
        app.showLinePage("Stops", "停靠站", trailing: true)
        let route = app.buttons["line.route.-1.0.1"]
        bringIntoView(route, in: app)
        recordRouteUI("before opening route menu", in: app)
        route.tap()
        recordRouteUI("after opening route menu", in: app)
        let platform = app.buttons["line.route.choice.-1.0.1.0"]
        // "Platform on track #N · route chosen automatically" since decision
        // 201 (RoutePreview.choiceText).
        chooseMenuAction(platform, of: route, showing: "Platform on track #", in: app)
        // Choosing a path posts a status message, pinned to the bottom of
        // the sheet over the row at the bottom of the screen: the next tap
        // landed on it and the menu never opened (main, 56dae15). Dismiss
        // it, then bring the row clear before opening the menu again.
        dismissMessage(in: app)
        bringIntoView(route, in: app)
        route.tap()
        chooseMenuAction(app.buttons["Automatic route"], of: route, showing: "Automatic route", in: app)
    }

    /// Pauses the game and opens the Lines panel, tapping again while it
    /// has not. On main 308c019's full lane (run 39676381575) the Pause tap
    /// found no hit point ({-1, -1}), the Simulator brought up Settings
    /// during the Lines tap, and the panel never opened: the test then
    /// dragged the map for the switch until its 8 minutes ran out. The
    /// runs before and after on the same code passed.
    private func openLinesPanel(in app: XCUIApplication) {
        let pause = app.buttons["Pause"].firstMatch
        let resume = app.buttons["Resume"].firstMatch
        XCTAssertTrue(pause.appears(within: 15))
        pause.waitUntilSettled()
        pause.tap()
        if !resume.appears(within: 5), pause.exists {
            pause.waitUntilSettled()
            pause.tap()
        }
        XCTAssertTrue(resume.appears(within: 5), "Pause must pause the game")
        let lines = app.buttons["Lines"].firstMatch
        let bar = app.navigationBars["Lines"].firstMatch
        XCTAssertTrue(lines.appears(within: 10))
        lines.waitUntilSettled()
        lines.tap()
        if !bar.appears(within: 10), lines.exists {
            lines.waitUntilSettled()
            lines.tap()
        }
        XCTAssertTrue(bar.appears(within: 10), "Lines must open the lines panel")
    }

    /// Turns the lines panel's "Advanced" switch on or off: the choice is
    /// kept between launches, so a test sets the one it needs.
    private func setAdvanced(_ shown: Bool, in app: XCUIApplication) {
        let toggle = app.switches["lines.advanced"]
        // Decision 481: back from a line's page the list stands at that
        // line, below the switch, and a list builds no row off screen; the
        // drags in `bringIntoView` only go down while the switch does not
        // exist (run 40835715436), so the list goes back up first, to its
        // first row (the network's), which lies just over the switch. On a
        // phone on its side the pinned search, filter and sort leave the
        // rows some 130 points under the bar, and a list's middle lies on
        // them: `swipeDown()` on the list began on the sort button every
        // time and never moved it (run 40855808395: 8 swipes at
        // (667, 206), the sort at 195 to 213, the list at its end), so
        // each drag here begins on the rows. From the top the long drags
        // in `bringIntoView` carried the switch past the rows (run
        // 40844553127): short drags down to it instead.
        // Decision 498: on a phone held sideways the switch is under the
        // lines instead, where `bringIntoView` reaches it going down.
        let bar = app.navigationBars["Lines"].firstMatch
        if !toggle.exists, bar.exists, UIDevice.current.userInterfaceIdiom != .phone,
           let list = app.collectionViews.allElementsBoundByIndex.first(where: { $0.frame.midX >= bar.frame.minX && $0.frame.midX <= bar.frame.maxX }) {
            let top = app.linesListTop(under: bar)
            let rows = CGRect(x: list.frame.minX, y: top, width: list.frame.width, height: list.frame.maxY - 8 - top)
            let first = app.buttons["lines.network"]
            let x = (list.frame.minX + 8 - app.frame.minX) / app.frame.width
            func point(_ y: CGFloat) -> XCUICoordinate {
                app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: (rows.minY + rows.height * y - app.frame.minY) / app.frame.height))
            }
            // Down the rows, each drag shorter than them and held before
            // lifting, so the list moves by the drag and does not fling;
            // until the first row is clear of the pinned controls, not only
            // until the switch exists: coming up the list, the switch is
            // made under them, where a drag to bring it out would begin on
            // them and move nothing.
            for _ in 0..<24 where !(first.exists && first.frame.minY >= top) {
                point(0.15).press(forDuration: 0.1, thenDragTo: point(0.85), withVelocity: .slow, thenHoldForDuration: 0.3)
            }
            for _ in 0..<16 where !toggle.exists {
                point(0.85).press(forDuration: 0.1, thenDragTo: point(0.55), withVelocity: .slow, thenHoldForDuration: 0.3)
            }
        }
        // The switch control itself where SwiftUI exposes it (below): the
        // whole row, some 115 points high in the 270-point panel, is
        // taller than the rows' band under the pinned controls.
        bringIntoView(toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle, in: app)
        guard (toggle.value as? String == "1") != shown else { return }
        // The switch itself sits at the row's trailing edge, some 51 points
        // wide inside a margin of about 16: a fixed 42 points in lands on
        // it whether the element's frame takes the margin in or not. At 95%
        // of the row the touch fell in the margin once the panel narrowed
        // to 270 points (#499; main's full lane, run 38404565525).
        // The switch control inside the row, where SwiftUI exposes it, at
        // its own activation point: since the tools became a column on a
        // phone on its side (#626), the row's frame no longer reached the
        // drawn switch, and 42 points in from it tapped the row three times
        // (main bf12187's full lane, run 38641908091: (540, 314), the switch
        // drawn at about 735).
        let control = toggle.switches.firstMatch
        let wanted = shown ? "1" : "0"
        // Up to three presses, each only while the switch still reads the
        // old value: main e6e8f5a's full lane (run 39781136910) pressed the
        // right point of the drawn switch, (759, 245) in {709, 231, 63, 28},
        // and the app's trace shows the touch begin and then be cancelled
        // 181 ms later, the main thread busy 186 ms meanwhile, so the switch
        // never turned; the same press in the test before ended in 58 ms
        // and turned it. A cancelled touch is no press at all, so it is
        // pressed again, as a finger would; the value is read first each
        // time, so a press that did turn it is never undone.
        for attempt in 1...3 {
            // Once the list has stopped: a tap on a list still moving after
            // the drags only stops it, and the switch, under the finger
            // 350 ms, did not turn (PR #659's run 38729482700 and run
            // 38863791023, the app's trace: both a second after a short
            // last drag; the five launches without one each turned it at
            // once).
            (control.exists ? control : toggle).waitUntilSettled()
            if control.exists {
                // A center tap landed on the iOS 26 switch's glass thumb but
                // left its value at 0 in full lane run 39094300227. Press
                // the destination side of the track, as a finger turning it
                // would.
                control.coordinate(withNormalizedOffset: CGVector(dx: shown ? 0.8 : 0.2, dy: 0.5)).tap()
            } else {
                toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -42, dy: 0)).tap()
            }
            // Twenty seconds for the last press: as a job's first test, on
            // a cold Simulator with the real-world demo, one lookup took 10
            // to 20 seconds, and the switch's value was first read 17
            // seconds after the tap (run 38441429093); the same steps in
            // the next test took a second. A slow lookup only delays the
            // read below, which still sees a press that turned it.
            let flipped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", wanted), object: toggle)
            if XCTWaiter.wait(for: [flipped], timeout: attempt < 3 ? 8 : 20) == .completed { return }
            if toggle.value as? String == wanted { return }
            recordRouteUI("Advanced switch still \(shown ? "off" : "on") after press \(attempt)", in: app)
        }
        XCTFail("The Advanced switch did not turn \(shown ? "on" : "off")")
    }

    /// Dismisses the status message the sheet shows at its bottom, if
    /// any: the lowest "Dismiss message" button, the sheet's own (the map's
    /// lies under the sheet), and waits for it to go. A success clears
    /// itself 4 s after it appears (#182), so it is waited out rather than
    /// tapped: on a slow runner the banner went between finding the button
    /// and tapping it, and the tap failed on an element that no longer
    /// existed. Only a message still there after that wait is tapped. Each
    /// button's place is read from a snapshot, which a button that has gone
    /// meanwhile simply lacks: reading `frame` from one failed the test
    /// (main f833a6e, d46734a: the message cleared between the query and
    /// the read).
    private func dismissMessage(in app: XCUIApplication) {
        let buttons = app.buttons.matching(NSPredicate(format: "label == %@", "Dismiss message")).allElementsBoundByIndex
        let placed = buttons.compactMap { button in (try? button.snapshot()).map { (button: button, top: $0.frame.minY) } }
        guard let lowest = placed.max(by: { $0.top < $1.top })?.button else { return }
        if lowest.disappears(within: 8) { return }
        lowest.tap()
        XCTAssertTrue(lowest.disappears(within: 5), "The status message stayed over the list")
    }

    /// Scrolls the Lines panel until `row` lies wholly on screen
    /// (``XCUIApplication/dragUntilWhollyOnScreen(_:in:)``). A fixed number
    /// of `swipeUp()` calls did not: one run stopped with the row's top
    /// 1 pt above the bottom of the screen (main a383f27: "hittable", but
    /// the tap at its centre opened no menu) and a slow one never brought
    /// it into existence (main 11c511f). Since decision 106 the panel is
    /// beside the map, not a sheet: a drag down the middle of the screen
    /// began on the dock or the map and never moved the list (main
    /// e48285f), so the drag is made on the panel's own list.
    private func bringIntoView(_ row: XCUIElement, in app: XCUIApplication) {
        // Decision 481: a line's page has its own list, under a bar named
        // for the line.
        // Decision 779: the column of its page the route is in.
        let page = app.linePageList(trailing: true)
        let bar = page.exists ? app.navigationBars.firstMatch : app.navigationBars["Lines"].firstMatch
        let list = page.exists ? page : bar.exists
            ? app.collectionViews.allElementsBoundByIndex.first { $0.frame.midX >= bar.frame.minX && $0.frame.midX <= bar.frame.maxX }
            : nil
        // On the list, clear of its pinned search, filter and sort too: a
        // row under them is covered, and a touch there lands on them.
        let below = page.exists ? bar.frame.maxY : bar.exists ? app.linesListTop(under: bar) : nil
        guard app.dragUntilWhollyOnScreen(row, in: list, below: below) else {
            recordRouteUI("row never came into view", in: app)
            XCTFail("\(row) never lay wholly on screen")
            return
        }
    }

    /// Touches `button`, an action of the route menu `route` opened, until
    /// the route's label shows `text`. A touch the app cancels is no touch
    /// at all: on main aa2fc49 (run 40855808395) the touch on Automatic
    /// route, at the right place in the open menu, began and was cancelled
    /// 164 ms later (the app's trace), the menu stayed open and the route
    /// stayed as it was. So the action is touched again while the menu is
    /// still open, as a finger would, or the menu opened again when the
    /// touch closed it without choosing; the label is read first each
    /// time, so a touch that did choose is never repeated.
    private func chooseMenuAction(_ button: XCUIElement, of route: XCUIElement, showing text: String, in app: XCUIApplication) {
        let chosen = NSPredicate(format: "label CONTAINS %@", text)
        for attempt in 1...3 {
            if attempt > 1, !button.exists {
                bringIntoView(route, in: app)
                route.tap()
            }
            tapMenuAction(button, in: app)
            let shown = XCTNSPredicateExpectation(predicate: chosen, object: route)
            if XCTWaiter.wait(for: [shown], timeout: attempt < 3 ? 6 : 10) == .completed { return }
            if route.exists, route.label.contains(text) { return }
            recordRouteUI("\(text) not chosen after touch \(attempt)", in: app)
        }
        XCTFail("The route menu's \(button) did not choose \(text): \(route.exists ? route.label : "no route row")")
    }

    private func tapMenuAction(_ button: XCUIElement, in app: XCUIApplication) {
        guard button.appears(within: 10) else {
            recordRouteUI("missing menu action", in: app)
            XCTFail("Missing route menu action; see the attached accessibility hierarchy")
            return
        }
        XCTAssertTrue(button.isEnabled)
        XCTAssertTrue(button.becomesHittable())
        let frame = button.frame
        XCTAssertGreaterThan(frame.width, 0)
        XCTAssertGreaterThan(frame.height, 0)
        let center = CGPoint(x: frame.midX, y: frame.midY)
        XCTAssertTrue(app.frame.contains(center))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: center.x - app.frame.minX, dy: center.y - app.frame.minY)).tap()
    }

    private func recordRouteUI(_ phase: String, in app: XCUIApplication) {
        // Keep the actual AX frames in the full-lane log, including when a
        // native menu fails to expose the expected SwiftUI identifier.
        let hierarchy = app.debugDescription
        print("Route menu diagnostics (\(phase)):\n\(hierarchy)")
        let attachment = XCTAttachment(string: hierarchy)
        attachment.name = "Route menu — \(phase)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

@MainActor
extension XCUIElement {
    /// Whether the element exists within `timeout` seconds, as
    /// `waitForExistence(timeout:)` says, but at once when it is already
    /// there: XCTest's wait first looks a second after it starts. In the
    /// pull request runs of 2026-10-13 every one of a run's some 160 waits
    /// found its element at that first look: about 2.7 of the gate's 8.5
    /// minutes of tests (decision 199).
    func appears(within timeout: TimeInterval) -> Bool {
        exists || waitForExistence(timeout: timeout)
    }

    /// Whether the element is gone within `timeout` seconds, at once when
    /// it already is: `waitForNonExistence(timeout:)` waits that first
    /// second too.
    func disappears(within timeout: TimeInterval) -> Bool {
        !exists || waitForNonExistence(timeout: timeout)
    }

    /// `isHittable`, but false rather than a failed test when the element
    /// is made anew while XCTest asks about it. A row of a panel or menu
    /// that the running clock redraws can be gone between the query that
    /// found it and the read of its frame ({inf, inf},
    /// kAXErrorInvalidUIElement), and `isHittable` then fails the test
    /// outright ("Failed to determine hittability … Activation point
    /// invalid"; FLANE7: main 1b3712f's full lane, run 41530938433,
    /// `station.materials` 5 times at {548, 310.7} then gone in the 6th
    /// look, and main efb9652's, run 41556631784, the performance menu's
    /// "Local EMU" just after it opened). A copy whose snapshot has no
    /// frame is not asked at all; for one that goes after its snapshot,
    /// that one failure is expected, and the next look asks again.
    var isHittableNow: Bool {
        guard let frame = try? snapshot().frame, !frame.isNull, !frame.isEmpty else { return false }
        var hittable = false
        Self.forgivingHittabilityFailure { hittable = isHittable }
        return hittable
    }

    /// Runs `body`, taking XCTest's "Failed to determine hittability" as
    /// expected, not as the test's failure; any other failure still fails
    /// the test. `HittabilityHelperUITests` checks that the test goes on
    /// after it with `continueAfterFailure` false.
    static func forgivingHittabilityFailure(_ body: () -> Void) {
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        options.issueMatcher = { $0.compactDescription.contains("Failed to determine hittability") }
        XCTExpectFailure("The element was made anew while XCTest asked where to touch it", options: options, failingBlock: body)
    }

    /// Whether the element can be touched within `timeout` seconds, looking
    /// every tenth of a second. An element that slides in, turns with the
    /// screen or is uncovered exists before it comes to rest, and
    /// `isHittable` asked at once answers for where it is on its way: the
    /// second `waitForExistence(timeout:)` waited before it looked used to
    /// hide that (PR #493's run 38360304931, the tutorial's Skip right after
    /// the phone turned). One look after the deadline still counts: a
    /// single look can take longer than the whole wait while the app is
    /// busy (main 0ecdedc's full lane, run 45416414975: on the iPad, after
    /// lesson 1 opened, one look at Build took some 40 s and said "not
    /// yet", and the wait gave up without looking again).
    func becomesHittable(within timeout: TimeInterval = 2) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !(exists && isHittableNow) {
            guard Date() < deadline else { return exists && isHittableNow }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return true
    }

    /// Waits until the element is hittable and in the same place twice in
    /// a row, a quarter of a second apart. Waiting for the app to idle does
    /// not wait for a turning layout or tools sliding in, and a tap found
    /// while they move lands where the element was (PR #326's runs: on the
    /// map beside the overview, and 5 pt left of the train tool).
    ///
    /// The frame must hold for half a second before `isHittable` is asked.
    /// A screen turned from one side to the other keeps every frame where
    /// it was in the app's own coordinates while the turn is still drawn:
    /// two frames a quarter of a second apart agreed, and `isHittable`
    /// asked mid-turn failed the test outright ("Activation point invalid";
    /// the tutorial's Skip on an iPad, main 2ec70b2's full lane, run
    /// 38720199489).
    func waitUntilSettled(timeout: TimeInterval = 5) {
        XCTAssertTrue(appears(within: timeout), "Missing \(self)")
        var last = frame
        var steady = 0
        for _ in 0..<Int(timeout * 4) {
            Thread.sleep(forTimeInterval: 0.25)
            let now = frame
            steady = now == last ? steady + 1 : 0
            if steady >= 2, isHittableNow { return }
            last = now
        }
        XCTFail("\(self) did not settle")
    }

    /// Waits until the element's frame is the same twice in a row, a
    /// quarter of a second apart, for an element that is not itself a
    /// control (a card, a panel): what a fixed second's sleep used to wait
    /// for after something slid in.
    func waitUntilStill(timeout: TimeInterval = 5) {
        var last = frame
        for _ in 0..<Int(timeout * 4) {
            Thread.sleep(forTimeInterval: 0.25)
            let now = frame
            if now == last { return }
            last = now
        }
        XCTFail("\(self) did not stop moving")
    }

    /// Touches the button that opens a Menu until `item`, one of the
    /// menu's rows, exists; whether it does. A touch can go by without the
    /// menu opening, when the screen is being laid out again as it lands
    /// (full lane run 40450049689, `testBackToStartWorksWithLargeTextWhileTheClockRuns`:
    /// the touch was sent, the app went idle, and `menu.saveGame` was in
    /// none of ten reads over ten seconds, each answered in about a second;
    /// the run's re-run passed). So a menu that has not opened within
    /// `timeout` seconds is touched again, up to `attempts` times; a menu
    /// that opened late and is closed by the second touch is opened by the
    /// third.
    func openMenu(showing item: XCUIElement, timeout: TimeInterval = 10, attempts: Int = 3) -> Bool {
        for _ in 0..<attempts {
            tap()
            if item.appears(within: timeout) { return true }
        }
        return false
    }
}

@MainActor
extension XCUIApplication {
    /// Waits for the status banner over the top of the map to clear itself
    /// (a message clears in 4 to 10 s, ``StatusMessage/autoDismissDelay``):
    /// it takes a touch on the map under it. Not its ✕, which can go as
    /// the touch is sent and leave it on the map.
    func waitForTheBannerToGo(file: StaticString = #filePath, line: UInt = #line) {
        let banner = buttons["banner.dismiss"]
        XCTAssertTrue(banner.disappears(within: 12), "The status banner stayed over the map", file: file, line: line)
    }

    /// The app's accessibility tree in the test's log, headed `XC27-TREE
    /// why`, for a failure only a Simulator can show (pull request #2453:
    /// the run's result bundle cannot be read where the failure is fixed).
    /// Returns `why`, to end the failure's message with.
    @discardableResult
    func logTree(_ why: String) -> String {
        print("XC27-TREE \(why)\n\(debugDescription)\nXC27-TREE-END")
        return why
    }

    /// A native menu's items `identifier`. The iOS 27.2 Simulator drops
    /// the identifier of an item in a ``ControlGroup`` (the game menu's
    /// shortcuts side by side) and of a nested menu's items, which then
    /// show only their label (pull request #2453): an item with no
    /// identifier whose label begins with `label` is that item too.
    func menuItems(_ identifier: String, label: String) -> XCUIElementQuery {
        buttons.matching(NSPredicate(
            format: "identifier == %@ OR (identifier == '' AND label BEGINSWITH %@)", identifier, label
        ))
    }

    /// The network tool's mode `name` as it shows: a segment where the six
    /// modes fit, else a chip in the row that scrolls sideways
    /// (`network.modeRow`, decision 574). Not slid into view: for asking
    /// whether a mode is there.
    func networkModeElement(_ name: String) -> XCUIElement {
        let chip = scrollViews["network.modeRow"].firstMatch.buttons[name].firstMatch
        return chip.exists ? chip : segmentedControls.buttons[name].firstMatch
    }

    /// The transit tool's mode `name` (decision 2303): a segment where the
    /// four fit, else a chip.
    func feederMode(_ name: String) -> XCUIElement {
        let chip = scrollViews["bus.modeRow"].firstMatch.buttons[name].firstMatch
        return chip.exists ? chip : segmentedControls.buttons[name].firstMatch
    }

    /// The network tool's mode `name`, slid into view to be touched. Where
    /// the modes do not fit, the row scrolls sideways and the modes past
    /// its edge cannot be touched (the 112.1 full lane, run 41817301541:
    /// "Depot" in two tests); so, as a player would, it swipes the row
    /// toward the one wanted until that one can be touched.
    func networkMode(_ name: String) -> XCUIElement {
        let row = scrollViews["network.modeRow"].firstMatch
        let chip = row.buttons[name].firstMatch
        let segment = segmentedControls.buttons[name].firstMatch
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline, !chip.exists, !segment.exists {
            Thread.sleep(forTimeInterval: 0.2)
        }
        guard chip.exists else { return segment }
        bringModeRowIntoTheCard(row)
        for attempt in 0..<8 where !chip.becomesHittable(within: 1) {
            print("networkMode \(name) attempt \(attempt): chip \(chip.frame) row \(row.frame)")
            // Dragged by its place on the screen, not swiped as an
            // element: in the card that scrolls, XCTest found the row's
            // "visible frame is empty" with the row wholly in the card
            // (y 146 in a card from 70 to 266, LessonUITests
            // `testDepotModeStartsInTheSeventhLesson`, run 41986973589).
            let place = row.frame
            let origin = coordinate(withNormalizedOffset: .zero)
            func at(_ fraction: CGFloat) -> XCUICoordinate {
                origin.withOffset(CGVector(dx: place.minX + place.width * fraction - frame.minX, dy: place.midY - frame.minY))
            }
            let (from, to): (CGFloat, CGFloat) = chip.frame.midX < place.midX ? (0.2, 0.85) : (0.8, 0.15)
            at(from).press(forDuration: 0.1, thenDragTo: at(to))
            chip.waitUntilStill()
        }
        return chip
    }

    /// Drags the details card's scrolling part until the mode row lies in
    /// it. Decision 588 pins only the card's foot on a phone, and the head
    /// and the options above it scroll; after a stretch was built under a
    /// tall banner the row lay below what the card shows (y 310 to 354),
    /// and every sideways swipe on it failed with "visible frame is empty"
    /// (`testThePlatformConfirmStaysAboveTheDockUnderATallBanner`, run
    /// 41975633745). Where the card does not scroll there is nothing to do.
    private func bringModeRowIntoTheCard(_ row: XCUIElement) {
        let holder = ["details.scroll.foot", "details.scroll.middle", "details.card"].lazy
            .map { self.descendants(matching: .any).matching(identifier: $0)
                .containing(.scrollView, identifier: "network.modeRow").firstMatch }
            .first { $0.exists }
        guard let holder else { return }
        holder.waitUntilStill()
        for _ in 0..<10 {
            let shown = holder.frame.intersection(frame)
            guard !shown.isEmpty, row.exists else { return }
            let middle = row.frame.midY
            if shown.minY + 4 <= row.frame.minY, row.frame.maxY <= shown.maxY - 4 { return }
            print("mode row \(row.frame) outside the card's scrolling part \(shown)")
            // The row below what shows: the content goes up; above: down.
            if middle > shown.midY {
                drag(in: shown, at: shown.minX + 12, from: 0.75, to: 0.25, clearOf: .button)
            } else {
                drag(in: shown, at: shown.minX + 12, from: 0.25, to: 0.75, clearOf: .button)
            }
            // The content, not the holder, moves on after the drag.
            row.waitUntilStill()
        }
    }

    /// ``networkMode(_:)`` in the details card, which is opened first when
    /// it is folded (a phone folds it while track is drawn, decision 136).
    /// The mode is looked up only once the card is open: looked up while
    /// it was folded, neither the chip nor the segment was there, so
    /// ``networkMode(_:)`` gave the segment, and the card that then opened
    /// showed chips ("Missing "Station" Button" and "No Station mode", main
    /// 72f8b469's and 240daaf8's full lanes, runs 41935318468 and
    /// 41959689553, since the chips of decision 574's next step). `folded`
    /// is the toggle's label while the card is folded; `seconds` how long
    /// the card is given to open by itself first.
    func networkModeInTheCard(_ name: String, folded: String = "Show Controls", within seconds: TimeInterval = 5) -> XCUIElement {
        let chip = scrollViews["network.modeRow"].firstMatch.buttons[name].firstMatch
        let segment = segmentedControls.buttons[name].firstMatch
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline, !chip.exists, !segment.exists {
            Thread.sleep(forTimeInterval: 0.2)
        }
        if !chip.exists, !segment.exists {
            // Only a folded card is opened: a toggle read while the app
            // still drew another tool's card would fold the open one (main
            // 30e3492's full lane, run 40076217572).
            let controls = buttons["controls.toggle"]
            if controls.appears(within: 5), controls.label == folded { controls.tap() }
        }
        return networkMode(name)
    }

    /// Chooses the speed `name` (a row's label, as `GameSpeed.accessibilityName`
    /// spells it: "6000 times real time, fast forward") in the status bar's
    /// speed menu, and fails with what it saw when it cannot.
    ///
    /// The open menu's rows are made anew while a busy runner is still
    /// asking about them: the row a query found was gone by the time its
    /// hit point was asked ({inf, inf}, kAXErrorInvalidUIElement), which a
    /// tap retried for four minutes (main 96c39095, run 40232525406) and
    /// isHittable failed outright (main 9717ab9, c801920 and 1b40e4f, runs
    /// 40300085655, 40337189127 and 40413958561; the new row lay where the
    /// old one had). So the row's place is read from fresh snapshots until
    /// it holds, that place is touched, and the speed button's label shows
    /// the row was chosen. One snapshot took up to 4 s on a by-hand runner
    /// (run 40429077102) and three are needed, so the row gets 30 s to
    /// hold.
    ///
    /// A touch can also be cancelled on the row: in the 135 full lane (run
    /// 43936559208, `testTheStatusBarKeepsItsWidthAsTheDaysGoBy`) the app
    /// stalled for two seconds at a time as the demo ran on, the app's
    /// own trace logged the touch on the row as began and then cancelled,
    /// and the speed stayed at 600×. A player taps again; so does this,
    /// up to `attempts` times, opening the menu again when it closed.
    func chooseSpeed(_ name: String, attempts: Int = 3, file: StaticString = #filePath, line: UInt = #line) {
        let speed = buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Speed:")).firstMatch
        let row = buttons[name].firstMatch
        XCTAssertTrue(speed.appears(within: 10), "Missing the speed button", file: file, line: line)
        XCTAssertTrue(speed.becomesHittable(within: 10), "The speed button is covered: \(speed)", file: file, line: line)
        speed.waitUntilSettled()
        let screen = frame
        let chosen = NSPredicate(format: "label == %@", "Speed: \(name)")
        for attempt in 1...attempts {
            guard row.exists || speed.openMenu(showing: row) else {
                return XCTFail("The speed menu never showed \(name): \(speed.label)", file: file, line: line)
            }
            var place = CGRect.null
            var held = 0
            let settle = Date().addingTimeInterval(30)
            while held < 2, Date() < settle {
                Thread.sleep(forTimeInterval: 0.25)
                let now = (try? row.snapshot())?.frame ?? .null
                let shown = now.width > 0 && now.height > 0 && screen.contains(CGPoint(x: now.midX, y: now.midY))
                held = shown && now == place ? held + 1 : 0
                place = now
            }
            guard held == 2 else {
                return XCTFail("The \(name) row never held still: \(place)", file: file, line: line)
            }
            coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: place.midX - screen.minX, dy: place.midY - screen.minY)).tap()
            // The waiter's look can be its only one: on main 447891f's full
            // lane (run 41187572538) 6000× was chosen, the app stalled for
            // seconds as the demo ran into midnight at it, and the one look,
            // begun before the label changed, took 9 of the 10 seconds; the
            // label read for the message said 6000×. So the label is read once
            // more, as `chooseMenuAction` does, before the touch counts as lost.
            let waited = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: chosen, object: speed)], timeout: 10)
            if waited == .completed || speed.label == "Speed: \(name)" {
                XCTAssertTrue(row.disappears(within: 10), "The speed menu stayed open after \(name) was chosen", file: file, line: line)
                return
            }
            print("chooseSpeed \(name): touch \(attempt) at \(place) did not choose it, \(speed.label), menu \(row.exists ? "open" : "closed")")
        }
        XCTFail("The touch did not choose \(name): \(speed.label)", file: file, line: line)
    }

    /// Drags a list until `element` lies wholly on screen; whether it does
    /// within 16 drags. A sheet's list (`list` `nil`): clear of the
    /// navigation bar at the top and the home indicator and a status
    /// banner at the bottom, dragged down the middle of the screen; a sheet
    /// at its middle height grows first, as a swipe would grow it. A panel
    /// beside the map (decision 106): within `list`, dragged down its
    /// leading margin beside the rows, so the drag starts on the list and
    /// not on the map or the dock beside it, nor on a row that is a
    /// control. A full-width Menu row (Add Stop Where It Fits) took the
    /// press of every drag begun on it and the list did not move: a branch
    /// run (38130205989) lost two drags to the app's stalls, so its fixed
    /// starting point fell on that row and the last 22 drags moved nothing.
    /// How far a `swipeUp()` flings a list depends on the synthesized
    /// event's timing; each drag here holds before lifting, so the list
    /// moves by the drag's length and does not fling.
    /// `below`: the bottom of a bar the list scrolls under, which the
    /// element must clear too. The Lines panel's list runs on under its
    /// navigation bar: a row "wholly on screen" there lay behind the bar,
    /// and the tap went to its one uncovered corner and opened no menu
    /// (main 2ec70b2's full lane, run 38720199489).
    /// `drags`: how many drags before giving up, for a list longer than
    /// the default reaches.
    /// `clearOf`: a kind of control a drag must not start on, as the
    /// settings' volume sliders: a drag begun on one moved its slider, not
    /// the list, and every drag after began on it again (main fcf0697's
    /// full lane, run 40176501060: 24 drags at (437, 301) on the chimes
    /// slider). `at`: the x the drags run down instead, where a list's
    /// left edge is not its content (a sheet centred on a phone on its
    /// side, whose edge is the safe area: run 40208393295).
    func dragUntilWhollyOnScreen(_ element: XCUIElement, in list: XCUIElement? = nil, below: CGFloat? = nil, drags: Int? = nil,
                                 at column: CGFloat? = nil, clearOf controls: XCUIElement.ElementType? = nil) -> Bool {
        let area = list.map(\.frame) ?? frame
        let top = max(list == nil ? frame.minY + 140 : area.minY + 8, (below ?? -.infinity) + 8)
        let bottom = list == nil ? frame.maxY - 120 : area.maxY - 8
        // A form's rows are inset 16 pt from the list's sides.
        let x = column ?? (list == nil ? area.midX : area.minX + 8)
        // A panel beside the map on a phone on its side is short, and a
        // line's list there runs to some 23 screens (main's e48285f): long
        // drags until the row exists, then short ones that cannot carry it
        // past the band. The settings reached the report's attach switch
        // after 15 of 16 drags (main c4134e8's full lane), and a later run
        // lost 5 of its 16 to the list's bottom edge, where the touch fell
        // on the scroll edge's own view and nothing moved (main 27b1dde,
        // run 38773737363): 24 leaves room for both.
        for _ in 0..<(drags ?? (list == nil ? 24 : 40)) {
            if element.exists {
                let place = element.frame
                if place.minY >= top, place.maxY <= bottom, element.isHittable { return true }
                // Above the band: move the list down. Each drag is shorter
                // than the band less a row, so a row cannot jump over it.
                if place.minY < top {
                    drag(in: area, at: x, from: 0.45, to: 0.65, clearOf: controls)
                    continue
                }
                drag(in: area, at: x, from: 0.75, to: 0.5, clearOf: controls)
            } else {
                drag(in: area, at: x, from: list == nil ? 0.75 : 0.9, to: list == nil ? 0.5 : 0.15, clearOf: controls)
            }
        }
        return false
    }

    /// Drags vertically down `area` at `x` between two heights given as
    /// fractions of it, and holds before lifting, so a list does not fling.
    /// Both heights move together, a tenth of `area` at a time, until the
    /// drag starts clear of every control of the kind `controls`, read
    /// from one snapshot (a row the list drops between two reads would
    /// fail the second).
    private func drag(in area: CGRect, at x: CGFloat, from: CGFloat, to: CGFloat, clearOf controls: XCUIElement.ElementType? = nil) {
        var (from, to) = (from, to)
        let dragX = clearOfScreenEdges(x)
        if let controls {
            // A drag that starts on a segmented control never scrolls the
            // list (the settings' collection picker held the ferry
            // screenshot's 24 drags in place, run 41867792873), so it is
            // kept clear of as well as the controls asked for. Query the
            // matching descendants directly (root `app.snapshot()` returned
            // empty children, letting drags grab the Music Volume slider
            // repeatedly in runs 48222971417 and 48244713441) and read each
            // frame via `try? snapshot()` so a recycled row cannot throw.
            let types: [XCUIElement.ElementType] = controls == .segmentedControl ? [controls] : [controls, .segmentedControl]
            var frames = types.flatMap { type in
                descendants(matching: type).allElementsBoundByIndex.compactMap { try? $0.snapshot().frame }
            }
            if frames.isEmpty, let tree = try? snapshot() {
                func controlFrames(in element: any XCUIElementSnapshot) -> [CGRect] {
                    ([controls, .segmentedControl].contains(element.elementType) ? [element.frame] : [])
                        + element.children.flatMap(controlFrames(in:))
                }
                frames = controlFrames(in: tree)
            }
            let shifts: [CGFloat] = [0, -0.1, 0.1, -0.2, 0.2, -0.3, 0.3, -0.4, 0.4]
            let startBounds: ClosedRange<CGFloat> = 0.08...0.95
            let endBounds: ClosedRange<CGFloat> = 0.05...0.95
            let originalDelta = to - from
            if let chosen = shifts.lazy.compactMap({ shift -> (CGFloat, CGFloat)? in
                let candidateFrom = from + shift
                guard startBounds.contains(candidateFrom) else { return nil }
                let candidateTo = min(max(to + shift, endBounds.lowerBound), endBounds.upperBound)
                let delta = candidateTo - candidateFrom
                guard delta * originalDelta > 0, abs(delta) >= 0.15 else { return nil }
                let start = CGPoint(x: dragX, y: area.minY + area.height * candidateFrom)
                guard !frames.contains(where: { $0.insetBy(dx: -16, dy: -24).contains(start) }) else { return nil }
                return (candidateFrom, candidateTo)
            }).first {
                (from, to) = chosen
            }
        }
        let origin = coordinate(withNormalizedOffset: .zero)
        let localX = dragX - frame.minX
        let start = origin.withOffset(CGVector(dx: localX, dy: area.minY - frame.minY + area.height * from))
        let end = origin.withOffset(CGVector(dx: localX, dy: area.minY - frame.minY + area.height * to))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// `x` moved at least 60 pt in from either side of the screen. A drag
    /// begun nearer the edge never scrolls a list there: the edge's own
    /// gesture (a pushed page's swipe back) takes it. Decisions 745 and
    /// 746 put a line's page and the station panel over the whole screen,
    /// their lists' leading edge the screen's, and every drag at the list's
    /// edge plus 8 left it where it was (TestFlight 131's full lane, main
    /// 4cff950, run 43599067177; on the Simulator a drag at x 8 or 24 did
    /// not move the line's page, one at 44 did). 44 was still too near: a
    /// phone on its side has its Dynamic Island at that side, about 11 to
    /// 48 pt in and over the middle third of the height, and a drag begun
    /// on it goes to the system, not the app. The station panel's short
    /// drags from 0.45 of its height began at (44, 181), on the island,
    /// and the list stayed put for 37 drags (TestFlight 135's full lane,
    /// main 89ed04b, run 43936559208: its screen recording shows the
    /// platform row just under the panel's title the whole time). 60 is
    /// clear of the island and still left of the rows' cards (about 78).
    /// Beside a panel at the trailing side the x is unchanged.
    func clearOfScreenEdges(_ x: CGFloat) -> CGFloat {
        min(max(x, frame.minX + 60), frame.maxX - 60)
    }

    /// Scrolls the start screen's buttons until `button` can be tapped. A
    /// phone on its side shows them in a column of their own beside the
    /// title (decision 106): a `swipeUp()` at the middle of the screen
    /// lands on the edge between the two and may scroll the title instead.
    func bringStartButtonIntoView(_ button: XCUIElement) {
        guard button.appears(within: 10), !button.becomesHittable(within: 1) else { return }
        let column = scrollViews.containing(.button, identifier: button.identifier).firstMatch
        for _ in 0..<6 where column.exists && !button.isHittable {
            // Slowly, so the column does not fling past the button.
            if button.frame.midY < column.frame.midY {
                column.swipeDown(velocity: .slow)
            } else {
                column.swipeUp(velocity: .slow)
            }
        }
    }

    /// Decision 316: the start screen's New Game opens the new game's
    /// page; taps its blank map, which starts the game, once the page has
    /// slid up.
    func chooseBlankMap(file: StaticString = #filePath, line: UInt = #line) {
        let blank = buttons["newGame.blank"]
        XCTAssertTrue(blank.appears(within: 10), "Missing the new game's blank map", file: file, line: line)
        XCTAssertTrue(blank.becomesHittable(within: 5), "The new game's blank map cannot be tapped", file: file, line: line)
        blank.tap()
    }

    /// Scrolls `holder`, or whatever holds `button` (a scroll view, or a
    /// `List`'s collection view), until the middle of `button` shows in
    /// it; whether it does. Drags on the holder itself, not at the
    /// middle of the screen, which on a phone on its side is the edge
    /// between the start screen's title and its buttons, or the map beside
    /// a sheet's list. With the largest accessibility text one start
    /// screen button is taller than the band
    /// ``dragUntilWhollyOnScreen(_:in:)`` wants it wholly inside. A `List`
    /// makes its rows only as they come near, so a `holder` is dragged up
    /// with long drags until the row is there. Nothing here asks XCTest
    /// whether the button can be touched: of a start screen button
    /// scrolled partly into sight it failed the test, its middle on screen
    /// or not (runs 38335812150 and 38339333769), so ``tapMiddle(of:)``
    /// touches it. Slow swipes flung the start screen's column past the
    /// band every time, the button's middle below it and then above it
    /// for 20 swipes (main's full lane, run 38345123226): each drag here
    /// holds before lifting and is shorter than the band, so the middle
    /// cannot jump over it.
    func scrollUntilShown(_ button: XCUIElement, in holder: XCUIElement? = nil, drags: Int = 40) -> Bool {
        if holder == nil, !button.appears(within: 10) { return false }
        guard let holder = holder ?? [scrollViews, collectionViews, tables]
            .map({ $0.containing(.button, identifier: button.identifier).firstMatch })
            .first(where: \.exists) else {
            return button.exists && frame.contains(CGPoint(x: button.frame.midX, y: button.frame.midY))
        }
        _ = holder.appears(within: 10)
        let onScreen = holder.frame.intersection(frame)
        let area = onScreen.isEmpty ? holder.frame : onScreen
        // Clear of the holder's edges, where a navigation or home bar can
        // lie over it.
        var band = area.insetBy(dx: 0, dy: 24)
        // Where a drag can start and end without touching the search bar.
        var pullArea = area
        // And clear of a search field in the navigation bar's drawer: the
        // rows scroll under the glass bar, and a touch on a row lying there
        // opens the search instead (main 550e1377's full lane, run
        // 46018530736: the real-world picker's Taipei row stopped at y 179
        // under its field, larger text, a phone on its side; the touch
        // opened the keyboard and Build Here went).
        let search = searchFields.firstMatch
        if search.exists, search.frame.intersects(area) {
            // The bar's glass takes touches below the field's own frame:
            // main 6151c3b's full lane (run 46703392159) and DEBUG-157's
            // run 46727656090 stopped Taipei's row with its middle at
            // y 210.3, 8 points under the field, and the touch went to
            // the search bar's container (the app's touch trace), which
            // opened the search and hid Build Here. So the band starts
            // under the navigation bar that holds the field, which
            // reaches some 10 points lower, and never less than 24
            // points under the field.
            let bar = navigationBars.containing(.searchField, identifier: nil).firstMatch
            // A bar as tall as the screen (as the toolbar reads) says
            // nothing of where the field's glass ends.
            let barBottom = bar.exists && bar.frame.maxY < band.maxY - 44 ? bar.frame.maxY + 8 : 0
            let top = max(band.minY, search.frame.maxY + 24, barBottom)
            if top < band.maxY - 44 {
                band = CGRect(x: band.minX, y: top, width: band.width, height: band.maxY - top)
                // A drag that starts on the bar does not move the list
                // (this branch's run 46037972531: 50 drags from y 141,
                // on the field, left Taipei above it), so they are made
                // in the rows below, each 0.3 of the band, too short to
                // step over it.
                pullArea = band
            }
        }
        // The middle of the button, or nil while the list holds no such
        // row, asked once a drag: each query of a long list with the
        // largest text took some 2.7 s on the Mac, and asking twice a
        // drag held 44 drags over the 8 minutes (this branch's run
        // 46049155329).
        func middle() -> CGFloat? {
            button.exists ? button.frame.midY : nil
        }
        func inBand(_ y: CGFloat?) -> Bool {
            guard let y else { return false }
            return band.minY <= y && y <= band.maxY
        }
        // A `where !inBand(middle())` keeps querying for every remaining iteration
        // after the row is visible (about 63 s in run 38996792440).
        for _ in 0..<drags {
            let y = middle()
            if inBand(y) { return true }
            if let y {
                // Above the band: bring it down; below: push it up.
                let down = y < band.minY
                drag(in: pullArea, at: area.midX, from: down ? 0.35 : 0.65, to: down ? 0.65 : 0.35)
            } else {
                // A lazy row can pass right through the visible band
                // between queries if we drag across the search drawer too.
                drag(in: pullArea, at: area.midX, from: 0.85, to: 0.15)
            }
        }
        return inBand(middle())
    }

    /// Touches the middle of `element`'s frame, once it is enabled.
    func tapMiddle(of element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 15), .completed, "\(element) never became enabled", file: file, line: line)
        let place = element.frame
        coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: place.midX - frame.minX, dy: place.midY - frame.minY))
            .tap()
    }

    /// Decision 481: where the lines panel's rows show, under its bar
    /// `bar` and the search, filter and sort pinned below it (each only
    /// when the list has enough lines for it). Decision 486: a phone held
    /// sideways has them in a row of the list instead, nothing pinned.
    func linesListTop(under bar: XCUIElement) -> CGFloat {
        let pinned = otherElements["lines.controls.pinned"].firstMatch
        guard pinned.exists, pinned.frame.midX >= bar.frame.minX, pinned.frame.midX <= bar.frame.maxX else { return bar.frame.maxY }
        return max(bar.frame.maxY, pinned.frame.maxY)
    }

    /// Decision 746: the station panel's list, once it has come and
    /// stopped, or nil when none comes within `timeout`. The panel covers
    /// the whole screen (beside the map only in the tutorial), so it is
    /// found by its rows, whose identifiers begin "station.", not by
    /// lying right of the screen's middle as when it stood beside the map
    /// (TestFlight 131's full lane, run 43599067177). It is held by its
    /// place among the lists: a query by its rows finds nothing once they
    /// scroll away.
    ///
    /// Decision 911: over the whole screen the panel is in pages, a page in
    /// two columns where the screen is wide: the trailing column's list
    /// when `trailing` and the page stands in two, else the leading (or
    /// only) one.
    func stationPanelList(trailing: Bool = false, within timeout: TimeInterval = 5) -> XCUIElement? {
        let panel = collectionViews.containing(NSPredicate(format: "identifier BEGINSWITH %@", "station.")).firstMatch
        guard panel.appears(within: timeout) else { return nil }
        panel.waitUntilStill()
        let page = collectionViews["station.page"].firstMatch
        if page.exists {
            let own = collectionViews["station.page.trailing"].firstMatch
            let list = trailing && own.exists ? own : page
            list.waitUntilStill()
            return list
        }
        let place = panel.frame
        return collectionViews.allElementsBoundByIndex.first { $0.exists && $0.frame == place }
    }

    /// Decision 911: picks a page of the station panel by its name on the
    /// control over it, in either language, and returns the list its
    /// sections are in (``stationPanelList(trailing:within:)``).
    @discardableResult
    func showStationPage(_ english: String, _ chinese: String, trailing: Bool = false,
                         file: StaticString = #filePath, line: UInt = #line) -> XCUIElement? {
        let pages = segmentedControls["station.pages"].firstMatch
        XCTAssertTrue(pages.appears(within: 10), "The station's panel has no pages", file: file, line: line)
        let page = pages.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", english, chinese)).firstMatch
        XCTAssertTrue(page.becomesHittable(within: 10), "No page \(english) on the station's panel", file: file, line: line)
        if !page.isSelected { page.tap() }
        return stationPanelList(trailing: trailing)
    }

    /// Decision 481: opens a line's own page from the lines panel's list
    /// (line `id`'s row, or the first row) and returns the page's list once
    /// it has come to rest. The panel must be open on its list.
    @discardableResult
    func openLinePage(_ id: Int? = nil, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let page = collectionViews["line.detail"].firstMatch
        if page.exists {
            _ = descendants(matching: .any)["line.detail.preparing"].firstMatch.disappears(within: 10)
            return page
        }
        // The panel's bar, in either language.
        let bar = navigationBars.firstMatch
        XCTAssertTrue(bar.appears(within: 10), "The lines panel is not open", file: file, line: line)
        bar.waitUntilSettled()
        let list = collectionViews.allElementsBoundByIndex.first { $0.frame.midX >= bar.frame.minX && $0.frame.midX <= bar.frame.maxX }
        let row = id.map { descendants(matching: .any)["line.trainsRow.\($0)"].firstMatch }
            ?? descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "line.trainsRow.")).firstMatch
        // Decision 498: on a phone the rows under the lines (Advanced, the
        // network's) can be in view, the lines above them unmade; the
        // drags below only look further down for a row that does not
        // exist, so the list goes back up until one does.
        if let list, !row.exists {
            // Below the bar the list runs under.
            let top = max(list.frame.minY, bar.frame.maxY)
            let area = CGRect(x: list.frame.minX, y: top, width: list.frame.width, height: list.frame.maxY - top)
            for _ in 0..<30 where !row.exists {
                drag(in: area, at: area.minX + 8, from: 0.2, to: 0.8)
            }
        }
        XCTAssertTrue(dragUntilWhollyOnScreen(row, in: list, below: bar.frame.maxY), "The line's row must come into reach", file: file, line: line)
        // A tap on a list still moving after the drags only stops it.
        row.waitUntilSettled()
        row.tap()
        XCTAssertTrue(page.appears(within: 10), "The line's page did not open", file: file, line: line)
        // Mac playtest C2: what the page reads, worked out off the main actor.
        XCTAssertTrue(descendants(matching: .any)["line.detail.preparing"].firstMatch.disappears(within: 10),
                      "The line's page stayed waiting", file: file, line: line)
        page.waitUntilStill()
        return page
    }

    /// Decision 779: picks a page of a line's own page by its name on the
    /// control over it, in either language, and returns the list the page's
    /// sections are in: the trailing column's when `trailing` and the page
    /// stands in two, else the leading (or only) one.
    @discardableResult
    func showLinePage(_ english: String, _ chinese: String, trailing: Bool = false,
                      file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let pages = segmentedControls["line.pages"].firstMatch
        XCTAssertTrue(pages.appears(within: 10), "The line's page has no pages", file: file, line: line)
        let page = pages.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", english, chinese)).firstMatch
        XCTAssertTrue(page.becomesHittable(within: 10), "No page \(english) on the line's page", file: file, line: line)
        if !page.isSelected { page.tap() }
        _ = descendants(matching: .any)["line.detail.preparing"].firstMatch.disappears(within: 10)
        let list = linePageList(trailing: trailing)
        list.waitUntilStill()
        return list
    }

    /// Decision 779: a column of the line's page shown, the leading one
    /// (the only one where the window is narrow or the text large), or the
    /// trailing one.
    func linePageList(trailing: Bool = false) -> XCUIElement {
        let own = collectionViews["line.detail.trailing"].firstMatch
        return trailing && own.exists ? own : collectionViews["line.detail"].firstMatch
    }

    /// Decision 481: back from a line's page to the lines panel's list.
    func closeLinePage(file: StaticString = #filePath, line: UInt = #line) {
        let page = collectionViews["line.detail"].firstMatch
        guard page.exists else { return }
        // The bar's first button: titled "Lines", or only "Back" or its
        // arrow on a narrow panel.
        let back = navigationBars.firstMatch.buttons.element(boundBy: 0)
        XCTAssertTrue(back.becomesHittable(within: 10), "Missing Back to the lines", file: file, line: line)
        back.tap()
        XCTAssertTrue(page.disappears(within: 10), "The line's page stayed", file: file, line: line)
    }

    /// Decision 303: under simple rules a new line's ✓ (or Create Line)
    /// raises the line's card, and its Open Line makes the line. Taps Open
    /// Line once the card is up; with `required` false, a game whose ✓
    /// makes the line at once (realistic rules) shows no card and nothing
    /// is tapped.
    func openNewLineFromItsCard(required: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        let open = buttons["line.confirm.done"]
        guard open.appears(within: required ? 10 : 5) else {
            if required {
                let up = buttons["line.confirm.back"].exists
                XCTFail(up ? "The new line's card rose without Open Line" : "The new line's card did not rise", file: file, line: line)
            }
            return
        }
        XCTAssertTrue(open.becomesHittable(within: 10), "Open Line on the new line's card is covered", file: file, line: line)
        open.waitUntilSettled()
        open.tap()
        XCTAssertTrue(open.disappears(within: 10), "The new line's card stayed up", file: file, line: line)
    }

    /// Opens one of the start screen's demos (decision 135): the Demo Map
    /// button, then `identifier`'s row in its sheet (`demo.realWorld`,
    /// `demo.highSpeed` or `demo.simple`) once it is enabled: the
    /// real-world demos wait for the real-world data, read in the
    /// background at launch.
    func openDemo(_ identifier: String, timeout: TimeInterval = 15) {
        let button = buttons["start.demoMap"]
        XCTAssertTrue(button.appears(within: 10), "Missing button: start.demoMap")
        bringStartButtonIntoView(button)
        button.tap()
        let demo = buttons[identifier]
        // A tap while the app is still busy after launch can be lost: one
        // accessibility query took 9 s, the tap was sent and the sheet never
        // opened (PR run 38208781302 on 8b08998, which changed no app code
        // and passed on its re-run). Tap again while the button is still
        // there to tap and the sheet is not.
        for _ in 0..<2 where !demo.appears(within: 10) && button.isHittable {
            button.tap()
        }
        XCTAssertTrue(demo.appears(within: 10), "Missing demo: \(identifier)")
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: demo)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: timeout), .completed, "The demo never became enabled: \(identifier)")
        demo.tap()
    }

    /// Waits, on the 2D map, for the 3D map's train models an app launched
    /// with `-ui-test-3d-models-first` makes at launch (some 30 s of the
    /// Simulator's CPU), before a test opens the 3D map. Made over the open
    /// 3D map instead, they kept every UI query unanswered for 50 to 90 s,
    /// and XCTest gives one up at 100 s (main 6ebf8c7's full lane, run
    /// 41354792858: the pinch test failed at its first look for Close).
    func waitForThreeDModels(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(descendants(matching: .any)["debug.map3DModelsReady"].firstMatch.appears(within: 240),
                      "The 3D map's train models are made", file: file, line: line)
    }
}

/// TestFlight, 2026-10-16: the phone's tools column and the station card on
/// a phone held sideways, at the largest text the app takes
/// (`dynamicTypeSize(...xxxLarge)`), where they were squeezed. In the full
/// lane (decision 199).
@MainActor
final class ShellLayoutUITests: XCTestCase {
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            // Straight into the demo: at this size the start screen's Demo
            // Map button has no activation point XCTest can ask about (the
            // first run, 38844484023).
            "-ui-testing", "-demo-layout", "-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL",
        ] + extra
        app.launch()
        return app
    }

    /// Every button of the column one size, chosen or not, looking at the
    /// map and while building; and the column a gap below the layer strip.
    func testTheToolsColumnsButtonsAreOneSize() {
        continueAfterFailure = false
        let app = launch()
        defer { app.terminate() }
        let toggle = app.buttons["controls.toggle"]
        toggle.waitUntilSettled(timeout: 15)
        let more = app.buttons["map.quickLayer.more"]
        XCTAssertTrue(more.appears(within: 10))
        assertOneSize(["controls.toggle", "entry.economy", "entry.lines", "dock.build"], in: app, while: "looking at the map")
        // The strip's glass ends 3 points under its buttons, the column's 4
        // above its first; between them the screen's gap of 10, as from the
        // board to the strip. The toggle is touched 2 above what it draws
        // (decision 509).
        XCTAssertGreaterThanOrEqual(touchFrame(toggle).minY - more.frame.maxY, 3 + 10 + 4 - 2 - 0.5,
                                    "The column stops a gap below the layer strip: toggle \(toggle.frame), strip \(more.frame)")

        let build = app.buttons["dock.build"]
        build.tap()
        app.buttons["tool.select"].waitUntilSettled(timeout: 10)
        // The card's toggle stands beside Build while building (98.1), and
        // Done too (100.1, decision 509): one size, beside it.
        assertOneSize(["tool.network", "tool.train", "tool.building", "tool.zoning", "tool.bus", "dock.build"],
                      in: app, while: "building")
        let done = app.buttons["tool.select"].frame
        XCTAssertEqual(done.size.width, build.frame.width, accuracy: 0.5, "Done is Build's size: \(done), \(build.frame)")
        XCTAssertEqual(done.size.height, build.frame.height, accuracy: 0.5, "Done is Build's size: \(done), \(build.frame)")
        XCTAssertEqual(done.midY, build.frame.midY, accuracy: 0.5, "Done beside Build: \(done), \(build.frame)")
    }

    /// A column button's touch area. On iOS 27 a button alone in its glass
    /// tile (``View/controlTile(vertical:)``: the details toggle, and Build
    /// and Done while building) reports the tile's frame, the tile's 4
    /// points of padding round it (pull request #2453: 56 by 48 where iOS
    /// 26 reported 48 by 44), not the area it is touched over, which
    /// reaches only 2 above and below what it draws (decision 509).
    private func touchFrame(_ button: XCUIElement) -> CGRect {
        let frame = button.frame
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27,
              abs(frame.width - 56) < 0.5 else { return frame }
        let padding = 4.0, reach = 2.0
        return frame.insetBy(dx: padding, dy: padding - reach)
    }

    private func assertOneSize(_ identifiers: [String], in app: XCUIApplication, while state: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        let frames = identifiers.map { id -> (String, CGRect) in
            let button = app.buttons[id]
            XCTAssertTrue(button.appears(within: 10), "Missing \(id) \(state)", file: file, line: line)
            return (id, touchFrame(button))
        }
        guard let first = frames.first?.1 else { return }
        if frames.contains(where: { $0.1.width != first.width }) || abs(first.width - 48) > 0.5 { app.logTree("column sizes \(state)") }
        // 66.1's width (TestFlight 67.1 beside 66.1, ``ToolColumn``).
        XCTAssertEqual(first.width, 48, accuracy: 0.5, "The column's buttons are 48 points wide \(state): \(frames)", file: file, line: line)
        for (id, frame) in frames {
            XCTAssertEqual(frame.width, first.width, accuracy: 0.5, "\(id) is as wide as the toggle \(state): \(frames)", file: file, line: line)
            XCTAssertEqual(frame.height, first.height, accuracy: 0.5, "\(id) is as tall as the toggle \(state): \(frames)", file: file, line: line)
            XCTAssertEqual(frame.midX, first.midX, accuracy: 0.5, "\(id) lines up with the toggle \(state): \(frames)", file: file, line: line)
        }
    }

    /// Decision 251: the status bar keeps one width while the days go by
    /// and the game is paused and resumed, at the largest text: the menu
    /// button and the date stay where they are (on main the date's width
    /// changed from day to day, a holiday added its name and pausing added
    /// a dot, and near a layout's edge the bar changed its layout).
    func testTheStatusBarKeepsItsWidthAsTheDaysGoBy() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            // Two minutes before midnight, so the first day goes by at once.
            "-ui-testing", "-demo-layout", "-demo-at", "23:58", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL",
        ]
        app.launch()
        defer { app.terminate() }
        let menu = app.buttons["hud.menu"]
        let time = app.buttons["hud.time"]
        // The demo runs on to 23:58 before the map opens.
        menu.waitUntilSettled(timeout: 60)
        XCTAssertTrue(time.appears(within: 10))
        // The fastest speed: a day in about 15 seconds where the device
        // keeps up.
        // The row is chosen where it holds still; see `chooseSpeed`.
        app.chooseSpeed("6000 times real time, fast forward")
        menu.waitUntilSettled()
        let start = (menu: menu.frame, time: time.frame, label: time.label)
        func same(_ a: CGRect, _ b: CGRect) -> Bool {
            abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5 && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5
        }
        var labels: Set<String> = []
        // Opened at 23:58, the next date comes at once; then watched for 20
        // seconds of the new day (the Simulator keeps up with about a day
        // and a half in 50: run 38866488755 saw two dates, the by-hand run
        // 38888496446 at 23:58 never a third).
        let watched = Date().addingTimeInterval(20)
        let deadline = Date().addingTimeInterval(50)
        while Date() < deadline, labels.count < 2 || Date() < watched {
            Thread.sleep(forTimeInterval: 0.5)
            guard let menuNow = try? menu.snapshot().frame, let timeNow = try? time.snapshot() else { continue }
            labels.insert(String(timeNow.label.prefix(while: { $0 != ")" })))
            XCTAssertTrue(same(menuNow, start.menu), "The menu button moved as the days went by: \(start.menu) then \(menuNow), \(timeNow.label)")
            XCTAssertEqual(timeNow.frame.width, start.time.width, accuracy: 0.5, "The date changed its width: \(start.label) then \(timeNow.label)")
        }
        // The Simulator keeps up with about a day and a half of it (run
        // 38866488755: Jan 1 to Jan 2).
        XCTAssertGreaterThanOrEqual(labels.count, 2, "No day went by: \(labels.sorted())")
        // Pausing and resuming move nothing either.
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.appears(within: 5))
        pause.tap()
        XCTAssertTrue(app.buttons["Resume"].appears(within: 5))
        XCTAssertTrue(same(menu.frame, start.menu), "Pausing moved the menu button: \(menu.frame)")
        app.buttons["Resume"].tap()
        XCTAssertTrue(pause.appears(within: 5))
        XCTAssertTrue(same(menu.frame, start.menu), "Resuming moved the menu button: \(menu.frame)")
    }

    /// The station's board in the panel beside the map: each train in two
    /// lines, its time and minutes never broken a character a line (the
    /// TestFlight report: "1／2:／5／5", "17／分").
    func testTheStationBoardsTimesKeepToOneLine() {
        continueAfterFailure = false
        // The demo opens at midnight; its trains set off at 06:00 and only
        // then come on the board. Waiting for the clock found none due at
        // 05:19, 07:20 and 16:07 (runs 38866705071, 38873835534,
        // 38861445072): the demo opens run on to 07:00 instead, paused, when
        // every station's board lists trains (DemoAtTests).
        let app = launch(["-demo-at", "07:00", "-ui-testing-paused"])
        defer { app.terminate() }
        let map = app.descendants(matching: .any)["map"].firstMatch
        // The demo runs on to 07:00 before the map opens.
        XCTAssertTrue(map.appears(within: 60))
        // As MapInteractionTests' hold: the station nearest the middle once
        // the stations stand still.
        let stations = app.descendants(matching: .any)["map.stations"].firstMatch
        XCTAssertTrue(stations.appears(within: 10))
        func places() -> [CGPoint] {
            ((stations.value as? String) ?? "").split(separator: ";").compactMap { pair in
                let xy = pair.split(separator: ",").compactMap { Double($0) }
                return xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil
            }
        }
        var last = places()
        let settle = Date().addingTimeInterval(10)
        while Date() < settle {
            Thread.sleep(forTimeInterval: 0.5)
            let now = places()
            if !now.isEmpty, now == last { break }
            last = now
        }
        let middle = CGPoint(x: map.frame.width / 2, y: map.frame.height / 2)
        guard let central = last.min(by: { hypot($0.x - middle.x, $0.y - middle.y) < hypot($1.x - middle.x, $1.y - middle.y) }) else {
            XCTFail("The demo has stations")
            return
        }
        let clock = app.descendants(matching: .any)["hud.time"].firstMatch
        XCTAssertTrue(clock.appears(within: 10))
        XCTAssertTrue((try? clock.snapshot().label)?.contains("07:00") ?? false, "Paused at 07:00: \(String(describing: try? clock.snapshot().label))")
        // The board's own identifier is carried by every row under it, so
        // each train is found by its time and its minutes, which keep theirs
        // (the fifth run's hierarchy: rows read "station.board").
        let time = app.staticTexts.matching(identifier: "station.board.row.time").firstMatch
        // The panel's list once it has come (the first run looked at once
        // and found none). With the clock running, a hold was once taken
        // for a tap: it picked the station and showed its tag, and no panel
        // came (run 38848806364). So it holds again, up to three times (the
        // clock is paused now). Decision 746: the panel covers the whole
        // screen, no longer beside the map on the trailing side, so its
        // list is the one holding the station's first section, not one
        // right of the screen's middle (TestFlight 131's full lane, run
        // 43599067177: none there after three holds).
        var list: XCUIElement?
        let panel = app.collectionViews.containing(.any, identifier: "station.operations").firstMatch
        for _ in 0..<3 where list == nil {
            map.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: central.x, dy: central.y)).press(forDuration: 1.2)
            if panel.appears(within: 5) {
                panel.waitUntilStill()
                // Held by its place among the lists: the query by the first
                // section finds nothing once the list scrolls it away (as
                // LessonUITests' `revealPastMenus` found).
                let place = panel.frame
                list = app.collectionViews.allElementsBoundByIndex.first { $0.frame == place }
            }
        }
        func attach(_ name: String) {
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = name
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
        }
        if list == nil { attach("No station panel after the hold") }
        XCTAssertNotNil(list, "The hold opens the station's panel")
        let board = app.buttons["station.board"].firstMatch
        let boardShown = app.dragUntilWhollyOnScreen(board, in: list)
        if !boardShown { attach("No board in the station's panel") }
        XCTAssertTrue(boardShown, "The station's panel has its board")
        // Its trains lie under its head and the way they go, which can be
        // all the panel shows of it (the eighth run: the head and "往 西站"
        // at the panel's foot, the trains below not yet made). One slow drag
        // brings the head up to the panel's top, the trains under it.
        if let list, boardShown, board.frame.minY > list.frame.minY + 80 {
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let x = app.clearOfScreenEdges(list.frame.minX + 8) - app.frame.minX
            let from = origin.withOffset(CGVector(dx: x, dy: board.frame.minY - app.frame.minY))
            let to = origin.withOffset(CGVector(dx: x, dy: list.frame.minY + 40 - app.frame.minY))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        // The clock is paused at 07:00, when every station's board lists
        // trains (DemoAtTests): the rows only have to be drawn. A row once
        // showed for a moment and was gone at the next look (#712), so one
        // sighting counts.
        var listed = false
        let due = Date().addingTimeInterval(5)
        repeat {
            if time.exists {
                listed = true
                break
            }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < due
        // Not dragged into view: a label inside a row read as one is never
        // hittable, and the drag would hunt for it (the sixth run). The
        // board's head is in view, and its first trains under it.
        if !listed { attach("No train on the station's board") }
        XCTAssertTrue(listed, "The board lists a train")
        // A time or a count of minutes on one line is wider than tall and a
        // line high (some 22 and 25 points at this size); broken a character
        // a line, "1／2:／5／5" stood four lines high.
        let times = app.staticTexts.matching(identifier: "station.board.row.time").allElementsBoundByIndex
        let aways = app.staticTexts.matching(identifier: "station.board.row.away").allElementsBoundByIndex
        // Their frames are laid out whether or not the list shows them yet.
        XCTAssertFalse(times.isEmpty)
        for label in times + aways where label.exists && label.frame.height > 0 {
            XCTAssertLessThan(label.frame.height, 40, "\(label.label) keeps to one line: \(label.frame)")
            XCTAssertGreaterThan(label.frame.width, label.frame.height, "\(label.label) keeps to one line: \(label.frame)")
        }
    }
}
