import XCTest

/// ROSTERCRASH-2: the fleet's train roster opens its Arrange page from the
/// short rows. A player's report on 144 and again on 145: with many trains
/// and the phone on its side the roster shows its short rows, and Arrange
/// closed the app. The scene (`ScreenshotScene.rosterFleet`) has 24 trains
/// on sixteen lines and four on none; what the roster reads of it is
/// `TrainRosterTests` (Linux). This opens the roster as the player did,
/// from the fleet, and goes to Arrange and back.
@MainActor
final class TrainRosterArrangeUITests: XCTestCase {
    func testArrangeOpensFromShortRowsOnItsSide() {
        arrange(.landscapeLeft)
    }

    func testArrangeOpensFromShortRowsUpright() {
        arrange(.portrait)
    }

    private func arrange(_ orientation: UIDeviceOrientation) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ui-test-stall-stacks", "-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW", "-screenshot-scene", "rosterFleet"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 120), "The scene opens")

        // The fleet, from Build → Train, then its roster.
        let build = app.buttons["dock.build"]
        build.waitUntilSettled()
        build.tap()
        let trainTool = app.buttons["tool.train"]
        XCTAssertTrue(trainTool.appears(within: 10), "The train tool shows")
        trainTool.waitUntilSettled()
        trainTool.tap()
        let fleet = app.buttons["train.fleetOverview"]
        if !fleet.isHittable { app.swipeUp() }
        XCTAssertTrue(fleet.appears(within: 5), "The fleet's button shows")
        fleet.tap()
        let open = app.buttons["fleet.roster"]
        XCTAssertTrue(open.appears(within: 10), "The fleet opens")
        open.waitUntilSettled()
        open.tap()
        let summary = app.staticTexts["trainRoster.summary"]
        XCTAssertTrue(summary.appears(within: 10), "The roster opens")
        XCTAssertTrue(summary.label.contains("24 列"), "Every train has a row: \(summary.label)")

        let pages = app.segmentedControls["trainRoster.page"]
        let arrange = pages.buttons["編排"]
        let roster = pages.buttons["運用表"]
        let hint = app.staticTexts["trainRoster.arrangeHint"]
        let waiting = app.descendants(matching: .any)["trainRoster.waiting"].firstMatch
        XCTAssertTrue(arrange.appears(within: 5), "The roster's pages show")
        // To Arrange and back, three times: the rows grow to their full
        // height and the waiting trains come in beside them, while the
        // roster is built again every second.
        for round in 1...3 {
            arrange.tap()
            XCTAssertTrue(hint.appears(within: 10), "Arrange says how (round \(round)); the app is \(app.state.rawValue)")
            XCTAssertTrue(waiting.appears(within: 5), "The waiting trains show (round \(round))")
            Thread.sleep(forTimeInterval: 2.5)
            XCTAssertEqual(app.state, .runningForeground, "The app closed on Arrange (round \(round))")
            // The page fits the screen: the hint keeps its margin on the
            // left and the waiting trains theirs on the right. (Wider than
            // the screen, the page is centred, and both reach out.)
            let screen = app.windows.firstMatch.frame
            let frames = "hint \(hint.frame), waiting \(waiting.frame), screen \(screen)"
            XCTAssertGreaterThanOrEqual(hint.frame.minX - screen.minX, 15.5, "The hint keeps its left margin (round \(round)): \(frames)")
            XCTAssertGreaterThanOrEqual(screen.maxX - waiting.frame.maxX, 7.5, "The waiting trains keep their right margin (round \(round)): \(frames)")
            roster.tap()
            XCTAssertTrue(hint.disappears(within: 10), "Back to the roster (round \(round)); the app is \(app.state.rawValue)")
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertEqual(app.state, .runningForeground, "The app closed back on the roster (round \(round))")
        }

        // On Arrange: the rows scrolled, then a waiting train held and
        // dragged onto a line's row.
        arrange.tap()
        XCTAssertTrue(hint.appears(within: 10), "Arrange says how; the app is \(app.state.rawValue)")
        let table = app.descendants(matching: .any)["trainRoster"].firstMatch
        // The owner's report on 157: on Arrange the rows did not move at
        // all, while the roster's page scrolled. A row's name is followed
        // by its own identifier, so it is the same row before and after.
        let firstRow = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "trainRoster.row.")).firstMatch
        XCTAssertTrue(firstRow.appears(within: 5), "The rows show on Arrange")
        let row = app.descendants(matching: .any)[firstRow.identifier].firstMatch
        let before = row.frame.minY
        let middle = table.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
        middle.press(forDuration: 0.05, thenDragTo: table.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35)))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(app.state, .runningForeground, "The app closed as the rows scrolled")
        XCTAssertLessThan(row.frame.minY, before - 20, "The rows scroll on Arrange: the first row was at \(before), is at \(row.frame.minY)")
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "trainRoster.waiting.")).firstMatch
        XCTAssertTrue(card.appears(within: 5), "A waiting train shows")
        let held = app.descendants(matching: .any)[card.identifier].firstMatch
        held.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 1.2, thenDragTo: table.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)))
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertEqual(app.state, .runningForeground, "The app closed as a waiting train was dropped on a row")
        // Held, it was dragged: dropped on a line's row, it runs there
        // and leaves the waiting trains.
        XCTAssertTrue(held.disappears(within: 5), "The waiting train dropped on a row runs on its line; the note says \(hint.label)")
        XCTAssertTrue(arrange.exists, "The roster is still up")
    }
}
