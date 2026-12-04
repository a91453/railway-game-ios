import XCTest

/// Full lane only. Linux's FeedbackSeventyThreeTests,
/// DoubleTrackPlatformTests and TourismSessionTests own the rules; these
/// checks own the iPhone's text, scrolling and touches. Launch worlds are
/// Debug-only, paused, and loaded from the app's isolated testing library.
@MainActor
final class Feature284To286UITests: XCTestCase {
    private var app: XCUIApplication!

    func testSeparateTracksExplainTheMissingCrossoverInTheLineDraft() {
        defer { app?.terminate() }
        checkDraft(in: "separate-tracks", containing:
            "海岸 和 山邊 的月台在兩條不相連的軌道上（例如複線的兩條之間沒有渡線）")
    }

    func testTheLineDraftNamesTheStationWithoutAPlatform() {
        defer { app?.terminate() }
        checkDraft(in: "missing-platform", containing: "山邊 還沒有月台：")
    }

    func testConfirmingADoubleTrackPlatformShowsBothPlatformsAtTheStation() {
        defer { app?.terminate() }
        launch("double-platform")
        tap(app.buttons["dock.build"])
        // The track tool opens the details card by itself. On a slow
        // runner the toggle's label was read before the app had drawn the
        // track tool, still the Select tool's ("展開控制項"), and the
        // toggle then folded the open card (main 30e3492's full lane, run
        // 40076217572). So the card's own mode first, the toggle only when
        // the card stays folded.
        let platformMode = app.networkModeInTheCard("車站", folded: "展開控制項", within: 10)
        tap(platformMode)
        coordinate(stationPoint()).tap()

        let summary = element("inspector.status")
        XCTAssertTrue(summary.appears(within: 10))
        XCTAssertTrue(summary.becomesHittable(within: 5))
        XCTAssertTrue(summary.label.contains("在這裡設 64 公尺 的月台（兩條軌道）"), summary.label)
        tap(app.buttons["map.build.confirm"])
        XCTAssertTrue(app.buttons["map.build.confirm"].disappears(within: 10))

        tap(app.buttons["tool.select"])
        coordinate(stationPoint()).press(forDuration: 1)
        XCTAssertTrue(element("station.operations").appears(within: 10))
        for index in 0...1 {
            let platform = app.buttons["station.platformTrack.\(index)"]
            // Decision 911: the platforms' tracks stand in the operations
            // page's trailing column where the screen is wide.
            reveal(platform, in: app.stationPanelList(trailing: true))
            XCTAssertTrue(platform.becomesHittable(within: 5), "Platform \(index + 1) must be on screen")
            XCTAssertTrue(platform.label.contains("第 \(index + 1) 月台"), platform.label)
        }
    }

    func testBlueTrainAndHaiFengHaveAReachableSightseeingNoteAndChoice() {
        defer { app?.terminate() }
        launch("catalog")
        tap(app.buttons["entry.lines"])
        // Decision 481: the line's trains are on its own page.
        app.openLinePage()
        // Decision 779: the trains to start with are on the Trains page.
        app.showLinePage("Trains", "列車")
        let catalog = app.buttons["line.staff.catalog"]
        openCatalog(catalog)
        tap(app.segmentedControls.buttons["鐵路"].firstMatch)
        showCatalogType("藍皮解憂號")
        // Report of 2026-12-03: a line with no trains is started from the
        // showroom, which says so, not only chosen for.
        checkCatalogType("藍皮解憂號", choice: "購買")

        // Once it runs, Choose this closes the showroom and retains the
        // selected type. A line with trains has no staffing section, so
        // the showroom is the refit's (DEBUG-161: since #3053 the full
        // lane, run 47185714975, looked for line.staff.catalog here and
        // never found it).
        openCatalog(app.buttons["line.refit.catalog"])
        showCatalogType("海風號")
        checkCatalogType("海風號", choice: "選這款")
    }

    func testTheSightShowsTheSightseeingTrainBonus() {
        defer { app?.terminate() }
        launch("sightseeing")
        tap(app.buttons["hud.menu"])
        // Decision 383: under More only in a game with goals too.
        // On iOS 27.2 the menu's side-by-side items and a nested menu's
        // items show only their labels (pull request #2453).
        let tourism = app.menuItems("menu.tourism", label: "觀光景點").firstMatch
        if !tourism.appears(within: 3) {
            tap(app.menuItems("menu.more", label: "更多").firstMatch)
        }
        tap(tourism)
        XCTAssertTrue(app.buttons["tourism.done"].appears(within: 10))
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.appears(within: 10))
        let sight = app.staticTexts.matching(identifier: "tourism.row.1").firstMatch
        XCTAssertTrue(app.scrollUntilShown(sight, in: list))
        sight.waitUntilSettled()
        XCTAssertTrue(sight.label.contains("海岸老街"), sight.label)
        let bonus = app.staticTexts["有觀光列車停靠（+0.5★）"]
        // This sheet fills the phone. Its leading edge lies outside the
        // landscape safe area; scroll through the text in its middle.
        XCTAssertTrue(app.scrollUntilShown(bonus, in: list))
        bonus.waitUntilSettled()
        XCTAssertTrue(bonus.becomesHittable(within: 5))
        tap(app.buttons["tourism.done"])
        XCTAssertTrue(app.buttons["tourism.done"].disappears(within: 10))
    }

    private func checkDraft(in world: String, containing text: String) {
        launch(world)
        tap(app.buttons["entry.lines"])
        let gap = app.staticTexts["line.draft.gap"]
        reveal(gap)
        XCTAssertTrue(gap.becomesHittable(within: 5))
        XCTAssertTrue(gap.label.contains(text), gap.label)

        // The draft's actual buttons are reachable, and the warning follows
        // their edits rather than being static text in the launch scene.
        let remove = app.buttons["移除最後一站"]
        reveal(remove)
        tap(remove)
        XCTAssertTrue(gap.disappears(within: 5))
        let add = app.buttons["加入選取的車站"]
        reveal(add)
        tap(add)
        reveal(gap)
        XCTAssertTrue(gap.appears(within: 5))
        XCTAssertTrue(gap.label.contains(text), gap.label)
    }

    /// Decision 915: the type is touched in the catalog's list, found by
    /// its name, so adding another train type does not change the test.
    private func showCatalogType(_ name: String) {
        let row = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "catalog.row", "\(name) ·")).firstMatch
        let list = app.scrollViews.containing(.button, identifier: "catalog.row").firstMatch
        XCTAssertTrue(list.appears(within: 10), "The catalog's list is missing")
        XCTAssertTrue(app.scrollUntilShown(row, in: list), "The list never showed \(name)")
        tap(row)
        XCTAssertTrue(catalogHeading(name).appears(within: 5), "The catalog never showed \(name)")
    }

    /// The scroll view of the type shown, beside (or over) the list.
    private var catalogDetail: XCUIElement {
        app.scrollViews.containing(.button, identifier: "catalog.choose").firstMatch
    }

    private func catalogHeading(_ name: String) -> XCUIElement {
        // TRAIN-IDENTITY (#2576) made the showroom's board the name alone
        // (what a car carries is in the figures under the train), so it is
        // found by its own identifier and the whole name (REVIEW-L32: the
        // full lane of main 4915b01, run 44960546431, still looked for
        // the name followed by " ·").
        app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", "catalog.name", name)).firstMatch
    }

    private func checkCatalogType(_ name: String, choice: String) {
        let heading = catalogHeading(name)
        XCTAssertTrue(heading.appears(within: 5))
        XCTAssertTrue(heading.becomesHittable(within: 5), "The showroom must show \(name)")
        let note = app.staticTexts["觀光列車：停靠景點 800 公尺內的車站時，景點加 0.5 星，觀光客會變多。"]
        let scroll = catalogDetail
        XCTAssertTrue(app.scrollUntilShown(note, in: scroll))
        XCTAssertTrue(note.becomesHittable(within: 5))
        let choose = app.buttons["catalog.choose"]
        XCTAssertTrue(app.scrollUntilShown(choose, in: scroll))
        XCTAssertTrue(choose.label.hasPrefix(choice), "The showroom's choice reads \(choose.label)")
        tap(choose)
        // Touched again when the showroom stays: the touch was lost while
        // the app's main thread stood still (the full lane of decision 604's
        // branch, run 42044357168: catalog.cancel still there 10 s later).
        let cancel = app.buttons["catalog.cancel"]
        if !cancel.disappears(within: 10), choose.exists, choose.isHittable { choose.tap() }
        XCTAssertTrue(cancel.disappears(within: 10))
    }

    private func launch(_ world: String) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ui-test-world", world,
                               "-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW"]
        app.launch()
        XCTAssertTrue(element("map").appears(within: 30))
        element("map").waitUntilSettled()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ control: XCUIElement) {
        XCTAssertTrue(control.appears(within: 10), "Missing \(control)")
        XCTAssertTrue(control.becomesHittable(within: 10), "Covered \(control)")
        control.waitUntilSettled()
        control.tap()
    }

    /// Opens the train types from the line's page. On a slow runner the
    /// touch on the button went by without the showroom opening (run
    /// 41975633745: 9 s to check what lay over the button, then no
    /// "鐵路" for 20 s; the same test passed in the full lane, run
    /// 41959689553), so a showroom that has not opened is asked for again,
    /// once, from the button brought back into reach.
    private func openCatalog(_ catalog: XCUIElement) {
        let opened = app.buttons["catalog.cancel"]
        for _ in 0..<2 {
            reveal(catalog)
            tap(catalog)
            if opened.appears(within: 15) { return }
        }
        XCTFail("The train types did not open")
    }

    private func reveal(_ control: XCUIElement, in panel: XCUIElement? = nil) {
        let list = panel ?? app.collectionViews.firstMatch
        XCTAssertTrue(list.appears(within: 10))
        // Measured while the panel still slides in, the list's place is its
        // trailing edge, and every drag there misses it (main e255b0a's full
        // lane, run 39482364298: 40 drags at x 804; decision 299, later).
        list.waitUntilStill()
        let bar = app.navigationBars.firstMatch
        // Drag beside menu rows, and below the panel's navigation bar.
        XCTAssertTrue(app.dragUntilWhollyOnScreen(control, in: list, below: bar.frame.maxY), "Cannot reveal \(control)")
        control.waitUntilSettled()
    }

    /// Existing debug readout locates a gesture only; it never supplies the
    /// expected UI result. Wait for the opening camera and tool layout to
    /// settle before touching the station on the main track.
    private func stationPoint() -> CGPoint {
        let readout = element("map.stations")
        XCTAssertTrue(readout.appears(within: 10))
        var previous = ""
        var since = Date()
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let value = readout.value as? String ?? ""
            if value != previous { previous = value; since = Date(); return false }
            return !value.isEmpty && Date().timeIntervalSince(since) >= 0.5
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 20), .completed)
        let xy = previous.split(separator: ";")[0].split(separator: ",").compactMap { Double($0) }
        XCTAssertEqual(xy.count, 2)
        let map = element("map").frame
        return CGPoint(x: map.minX + xy[0], y: map.minY + xy[1])
    }

    private func coordinate(_ point: CGPoint) -> XCUICoordinate {
        XCTAssertTrue(element("map").frame.contains(point))
        return app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: point.x - app.frame.minX, dy: point.y - app.frame.minY))
    }
}
