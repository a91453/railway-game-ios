import CoreLocation
import XCTest

/// Stage E2: a real-world game starts from a place in the list and is
/// played over Apple's map. The map's tiles need the network, so nothing
/// here looks at them: only that the game starts on a real-world map,
/// that its style can be changed, and that its save says what it is.
@MainActor
final class RealWorldMapUITests: XCTestCase {
    func testARealWorldGameStartsFromAPlaceAndIsSavedAsOne() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        // Decision 316: New Game, then its real-world map.
        tappable(app.buttons.matching(identifier: "start.newGame"), name: "start.newGame").tap()
        tappable(app.buttons.matching(identifier: "newGame.realWorld"), name: "newGame.realWorld").tap()
        // Decision 335: "Use my location" is there and a finger reaches it;
        // not tapped, so no location is asked for on the Simulator.
        let myLocation = app.buttons.matching(identifier: "realWorld.myLocation").firstMatch
        XCTAssertTrue(myLocation.appears(within: 10), "Missing button: realWorld.myLocation")
        XCTAssertTrue(myLocation.becomesHittable(within: 5), "realWorld.myLocation cannot be tapped")

        // Decision 262 put Taiwan's places under a group heading, so on a
        // landscape iPhone Taipei's row starts below the screen (and the
        // list makes rows only as they come near): scroll to it first.
        let taipei = app.buttons.matching(identifier: "place.tra-taipei").firstMatch
        XCTAssertTrue(app.scrollUntilShown(taipei, in: app.collectionViews["realWorld.places"]), "Missing button: place.tra-taipei")
        taipei.waitUntilSettled()
        XCTAssertEqual(taipei.label, "Taipei", "The references' places are listed")
        app.tapMiddle(of: taipei)

        let start = tappable(app.buttons.matching(identifier: "realWorld.start"), name: "realWorld.start")
        start.waitUntilSettled()
        start.tap()
        let confirm = tappable(app.alerts.buttons.matching(NSPredicate(format: "label == %@", "Start")), name: "Confirm first map")
        let startedAt = Date()
        confirm.tap()
        let tapReturnedAfter = Date().timeIntervalSince(startedAt)

        let map = app.descendants(matching: .any)["map"].firstMatch
        let mapAppeared = map.appears(within: 15)
        let mapAppearedAfter = Date().timeIntervalSince(startedAt)
        print("Real-world start timing: tap returned in \(tapReturnedAfter)s; map appeared=\(mapAppeared) in \(mapAppearedAfter)s from first map confirmation")
        XCTAssertTrue(mapAppeared, "The game starts after Build Here")
        XCTAssertTrue(start.disappears(within: 5), "The place picker closes after Build Here")
        XCTAssertTrue(app.buttons["Zoom in"].appears(within: 10))

        // Keep the live clock from rebuilding the native menus (the map
        // style's and the game's) while XCTest targets their actions, as in
        // the start and save flow: pause before opening either.
        tappable(app.buttons.matching(NSPredicate(format: "label == %@", "Pause")), name: "Pause").tap()
        // Decision 226, step 3: the map style is the layer list's first
        // section, only for a real-world map.
        chooseSatellite(in: app)
        XCTAssertTrue(map.appears(within: 10))

        tappable(app.buttons.matching(identifier: "hud.menu"), name: "hud.menu").tap()
        tappable(app.buttons.matching(identifier: "menu.backToStart"), name: "menu.backToStart").tap()

        let continueButton = tappable(app.buttons.matching(identifier: "start.continue"), name: "start.continue")
        XCTAssertTrue(continueButton.label.contains("Real-world map"), "The autosave is a real-world map's: \(continueButton.label)")
        continueButton.tap()
        // Apple's map under the game's, as satellite was chosen.
        XCTAssertTrue(app.descendants(matching: .any)["map.base"].firstMatch.appears(within: 15), "Continuing keeps the real-world map")
    }

    /// TestFlight 86.1 (iPad Air, Wi-Fi): "Use my location" did not find
    /// the device and the square moved to the top right instead: the tap
    /// on the button reached the map behind it too, and the line saying
    /// why there was no fix went as that map settled. Tapped near the
    /// circle's edge, away from its glyph, the button answers (here with a
    /// failed fix, `-ui-test-location`, not the Simulator's location), the
    /// map stays where it was, and the line stays, press after press. Full lane only (decision
    /// 199): when the line goes is `MyLocationStartTests` on Linux.
    /// Decision 2594: the picker opens at Taiwan's tab, its places under
    /// the guidance and the whole of Taiwan, which counts no achievements,
    /// nowhere near the top (decision 477 had it first). A tab outside
    /// Taiwan lists that region's start, where Build Here waits, and the
    /// whole map below it; back at Taiwan, Build Here is there again. What
    /// each tab lists, and in which order, is `RealWorldPickerSectionsTests`
    /// on Linux.
    func testTheRegionsAreTabsAndTheWholeMapsComeLast() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        tappable(app.buttons.matching(identifier: "start.newGame"), name: "start.newGame").tap()
        tappable(app.buttons.matching(identifier: "newGame.realWorld"), name: "newGame.realWorld").tap()
        let firstMap = app.staticTexts["realWorld.firstMapHint"]
        let placement = app.staticTexts["realWorld.placementHint"]
        XCTAssertTrue(firstMap.appears(within: 15))
        XCTAssertTrue(placement.appears(within: 5))
        XCTAssertLessThan(firstMap.frame.minY, placement.frame.minY)
        XCTAssertFalse(app.buttons["realWorld.wholeTaiwan"].exists, "The whole of Taiwan is not among the first rows")
        let taiwan = app.buttons["realWorld.tab.taiwan"]
        XCTAssertTrue(taiwan.isSelected, "The picker opens at Taiwan")
        XCTAssertGreaterThanOrEqual(taiwan.frame.height, 44)
        let start = app.buttons.matching(identifier: "realWorld.start").firstMatch
        XCTAssertTrue(start.isEnabled)

        let hongKong = tappable(app.buttons.matching(identifier: "realWorld.tab.hongKong"), name: "realWorld.tab.hongKong")
        hongKong.tap()
        let kowloon = app.buttons["realWorld.overseas.hongKong"]
        XCTAssertTrue(kowloon.appears(within: 10), "Hong Kong's start is listed")
        XCTAssertTrue(hongKong.isSelected)
        XCTAssertFalse(start.isEnabled, "Hong Kong starts from its list, not from the square")
        XCTAssertFalse(placement.exists)
        let whole = app.buttons["realWorld.overseas.hongKong.whole"]
        if whole.exists {
            XCTAssertLessThan(kowloon.frame.maxY, whole.frame.minY, "The whole map is below the start")
        }

        taiwan.tap()
        XCTAssertTrue(firstMap.appears(within: 10), "Taiwan's list is back")
        XCTAssertTrue(start.isEnabled, "Build Here is back with the square")
    }

    /// 2026-11-27 (TestFlight, an iPhone held sideways): a station found
    /// by name moved the map there, but Build Here stayed hidden under the
    /// search until its close button was tapped. A tap on what was found
    /// now leaves the search, and Build Here is there to tap. The city's
    /// row is tapped: sideways the keyboard covers the stations' rows
    /// under it, and both move the map the same way (`show(_:)`).
    func testAStationFoundByNameCanBeBuiltAtOnce() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        tappable(app.buttons.matching(identifier: "start.newGame"), name: "start.newGame").tap()
        tappable(app.buttons.matching(identifier: "newGame.realWorld"), name: "newGame.realWorld").tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.appears(within: 30), "The picker opens")
        search.tap()
        search.typeText("Banqiao")
        let banqiao = app.buttons.matching(identifier: "match.tra-banqiao").firstMatch
        XCTAssertTrue(banqiao.appears(within: 30), "Banqiao is found")
        banqiao.waitUntilSettled()
        app.tapMiddle(of: banqiao)
        let start = app.buttons.matching(identifier: "realWorld.start").firstMatch
        XCTAssertTrue(start.appears(within: 5), "Build Here is back once the station is chosen")
        XCTAssertTrue(start.becomesHittable(within: 5), "Build Here can be tapped without closing the search")
    }

    func testUseMyLocationLeavesTheMapAndSaysWhyItFoundNothing() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ui-test-location", "failed", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        tappable(app.buttons.matching(identifier: "start.newGame"), name: "start.newGame").tap()
        tappable(app.buttons.matching(identifier: "newGame.realWorld"), name: "newGame.realWorld").tap()
        let myLocation = tappable(app.buttons.matching(identifier: "realWorld.myLocation"), name: "realWorld.myLocation")
        myLocation.waitUntilSettled()
        let middle = app.descendants(matching: .any)["realWorld.middle"].firstMatch
        XCTAssertTrue(middle.appears(within: 10), "Missing the map's middle")
        let before = middle.label

        // Near the circle's top edge, where the glyph is not.
        myLocation.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        let message = app.descendants(matching: .any)["realWorld.locationMessage"].firstMatch
        XCTAssertTrue(message.appears(within: 5), "Use my location must say why it found nothing")
        // Long enough for a map moved by the tap to have come to rest.
        XCTAssertFalse(message.disappears(within: 3), "The line must stay while the map settles")
        XCTAssertEqual(middle.label, before, "The button must not move the map")

        // The owner's video (86.1, an iPhone on its side): each press after
        // the first moved the map further to the north-east. A second
        // press leaves it where it was too, and answers again.
        myLocation.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(message.appears(within: 5), "A second press must answer too")
        XCTAssertFalse(message.disappears(within: 3), "and its line must stay")
        XCTAssertEqual(middle.label, before, "A second press must not move the map either")
    }

    /// The owner's video (86.1, an iPhone on its side, location already
    /// allowed): the first press found the device, each press after it
    /// moved the map further to the north-east. With location allowed and
    /// the Simulator at Kaohsiung, every press brings the map back there,
    /// also after the map was moved away. Full lane only (decision 199).
    func testUseMyLocationReturnsToTheDeviceOnEveryPress() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 22.6273, longitude: 120.3014))
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        tappable(app.buttons.matching(identifier: "start.newGame"), name: "start.newGame").tap()
        tappable(app.buttons.matching(identifier: "newGame.realWorld"), name: "newGame.realWorld").tap()
        let myLocation = tappable(app.buttons.matching(identifier: "realWorld.myLocation"), name: "realWorld.myLocation")
        myLocation.waitUntilSettled()
        let middle = app.descendants(matching: .any)["realWorld.middle"].firstMatch
        XCTAssertTrue(middle.appears(within: 10), "Missing the map's middle")

        func press() {
            myLocation.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            // The first ask may show the system's question.
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow While Using App"]
            if allow.waitForExistence(timeout: 3) { allow.tap() }
        }
        func isAtTheDevice() -> Bool {
            let parts = middle.label.split(separator: ",").compactMap { Double($0) }
            return parts.count == 2 && abs(parts[0] - 22.63) < 0.02 && abs(parts[1] - 120.30) < 0.02
        }
        func reachesTheDevice(within timeout: TimeInterval) -> Bool {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if isAtTheDevice() { return true }
                Thread.sleep(forTimeInterval: 0.25)
            }
            return isAtTheDevice()
        }

        press()
        XCTAssertTrue(reachesTheDevice(within: 30), "The first press must find the device: \(middle.label)")
        // A tap on the map's left moves the square away.
        let map = app.descendants(matching: .any)["realWorld.map"].firstMatch
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6)).tap()
        let moved = Date().addingTimeInterval(5)
        while isAtTheDevice(), Date() < moved { Thread.sleep(forTimeInterval: 0.25) }
        XCTAssertFalse(isAtTheDevice(), "A tap on the map must move the square away: \(middle.label)")
        press()
        XCTAssertTrue(reachesTheDevice(within: 30), "The second press must bring the map back: \(middle.label)")
        press()
        XCTAssertTrue(reachesTheDevice(within: 30), "and the third: \(middle.label)")
        // Settled there, it stays (no tap reached the map behind the button).
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(isAtTheDevice(), "The map must stay at the device: \(middle.label)")
    }

    /// Stage V4e: the real-world demo runs under traffic control, and the
    /// map's traffic key appears and reads out the movement authority its
    /// trains take. Decision 191: the short credit in the real-world map's
    /// corner is always there and opens the data sources page. Decision
    /// 640: one test, as both opened the same demo. Full lane only (not in
    /// the pull request gate).
    func testTheRealWorldDemoShowsMovementAuthorityAndItsCreditOpensTheDataSources() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        app.openDemo("demo.realWorld")

        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 60), "The demo starts")
        let authority = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "map.traffic", "cleared to run")).firstMatch
        XCTAssertTrue(authority.appears(within: 60), "The demo's trains take their routes under traffic control")

        let credit = app.descendants(matching: .any)["map.credit"].firstMatch
        XCTAssertTrue(credit.appears(within: 30), "The map's corner credits its sources")
        XCTAssertTrue(credit.label.contains("© OpenMapTiles © OpenStreetMap"), credit.label)
        credit.tap()
        XCTAssertTrue(app.navigationBars["Data Sources"].appears(within: 10), "Tapping the credit opens the data sources")
    }

    /// Decision 170: the High Speed Rail demo is built off the main actor (a
    /// few seconds on a device, minutes in the Simulator's unoptimised
    /// build), the demo sheet saying so, and opens on the map with the
    /// clock running. Full lane only (not in the pull request gate).
    func testTheHighSpeedDemoOpensOnTheMapAndRuns() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        app.openDemo("demo.highSpeed")

        // The demo is built off the main thread (some 2 to 3 minutes on the
        // Simulator); then the app draws the whole line's map for the first
        // time, and on the CI runner it answered nothing for 28 s (main
        // a2f0ef9's full lane, run 40160679685) to 58 s (c4fc5b6's, run
        // 40192919013, its trace: "longest gap 57540 ms"). A look for the
        // map sent then is XCTest's "Timed out while evaluating UI query",
        // a failure of the look, not an answer: it is noted and the wait
        // goes on, to the same 10 minutes. Nothing else is let through.
        let map = app.descendants(matching: .any)["map"].firstMatch
        let deadline = Date().addingTimeInterval(600)
        toleratesStalledQueries = true
        while !map.appears(within: 20), Date() < deadline {}
        toleratesStalledQueries = false
        print("The high-speed demo's map: \(stalledQueries) look(s) timed out while the app drew it")
        XCTAssertTrue(map.exists, "The demo is built and opens")
        // It runs at once, like the other demos: a pause button, not a play one.
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", "Pause")).firstMatch.appears(within: 30))
    }

    /// Decision 473: while the High Speed Rail is built (minutes in the
    /// Simulator), the loading screen shows its step and a button back to
    /// the start screen, which goes there at once; no game opens. Full lane
    /// only (not in the pull request gate).
    func testTheLoadingScreenGoesBackToTheStartScreen() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        app.openDemo("demo.highSpeed")
        let cancel = app.buttons["loading.cancel"]
        // On iOS 27.2 each look takes seconds while the app builds, and the
        // build can end in about half a minute: the button is tapped as soon
        // as the screen is up, with no look between (the tap itself waits
        // for it to be hittable), or the loading screen is gone first.
        XCTAssertTrue(app.descendants(matching: .any)["loading.progress"].appears(within: 30),
                      "The loading screen says which step it is on")
        cancel.tap()
        XCTAssertTrue(cancel.disappears(within: 10), "The loading screen goes")
        XCTAssertTrue(app.buttons["start.newGame"].appears(within: 10), "back on the start screen")
        // The build that was running is thrown away: no game opens later.
        XCTAssertFalse(app.descendants(matching: .any)["map"].firstMatch.appears(within: 5))
    }

    /// Decision 2560: held sideways at the largest text size, the button
    /// that stops the loading is whole on the screen and takes a tap. Full
    /// lane only (not in the pull request gate).
    func testTheLoadingScreensButtonShowsAtTheLargestText() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        defer { app.terminate() }

        // Not `openDemo`: at this size the start screen's button is only
        // partly in sight, which XCTest cannot ask about (see
        // `scrollUntilShown`). The sheet's card it scrolls to itself.
        let demos = app.buttons["start.demoMap"]
        XCTAssertTrue(app.scrollUntilShown(demos), "Missing button: start.demoMap")
        app.tapMiddle(of: demos)
        let highSpeed = app.buttons["demo.highSpeed"]
        XCTAssertTrue(highSpeed.appears(within: 10), "Missing demo: demo.highSpeed")
        highSpeed.waitUntilStill()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: highSpeed)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 15), .completed, "The demo never became enabled")
        highSpeed.tap()
        let cancel = app.buttons["loading.cancel"]
        XCTAssertTrue(cancel.appears(within: 30), "The button is there with the screen")
        let (screen, frame) = (app.windows.firstMatch.frame, cancel.frame)
        XCTAssertTrue(screen.contains(frame), "\(frame) is whole on the screen \(screen)")
        // The whole screen, once the loading screen has faded in.
        Thread.sleep(forTimeInterval: 1)
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "loading-largest-text"
        picture.lifetime = .keepAlways
        add(picture)
        cancel.tap()
        XCTAssertTrue(cancel.disappears(within: 10), "The loading screen goes")
        XCTAssertTrue(app.buttons["start.newGame"].appears(within: 10), "back on the start screen")
    }

    /// Whether ``record(_:)`` lets a timed-out look go, and how many it has.
    /// Set and read on the main thread, where a look's issue is recorded.
    nonisolated(unsafe) private var toleratesStalledQueries = false
    nonisolated(unsafe) private var stalledQueries = 0

    nonisolated override func record(_ issue: XCTIssue) {
        if toleratesStalledQueries, issue.compactDescription.contains("Timed out while evaluating UI query") {
            stalledQueries += 1
            print("Let through while the app was not answering: \(issue.compactDescription)")
            return
        }
        super.record(issue)
    }

    /// TestFlight 56.1: changing from OpenStreetMap to satellite imagery,
    /// the player's route no longer lay on the map. After the change, and
    /// zoomed in as far as the map goes, Apple's map shows what the game's
    /// camera shows, straight down and north up (decision 50); the map
    /// reads this out under UI tests (`map.base`). Full lane only (not in
    /// the pull request gate): it needs Apple's tiles over the network.
    func testAppleMapLinesUpAfterChangingToSatellite() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        app.openDemo("demo.realWorld")
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 60), "The demo starts")
        // Paused, so the live clock does not rebuild the style menu.
        tappable(app.buttons.matching(NSPredicate(format: "label == %@", "Pause")), name: "Pause").tap()
        chooseSatellite(in: app)

        let base = app.descendants(matching: .any)["map.base"].firstMatch
        XCTAssertTrue(base.appears(within: 30), "Apple's map is under the game's")
        assertLinesUp(base, "after changing to satellite")

        let zoomIn = app.buttons["Zoom in"]
        for _ in 0..<12 where zoomIn.isEnabled {
            zoomIn.tap()
        }
        assertLinesUp(base, "zoomed in as far as it goes")
    }

    /// Waits for Apple's map to show what the game's camera shows: MapKit
    /// settles a few seconds after it loads.
    private func assertLinesUp(_ base: XCUIElement, _ when: String, file: StaticString = #filePath, line: UInt = #line) {
        let follows = NSPredicate(format: "value == %@", "follows")
        let found = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: follows, object: base)], timeout: 30)
        // Still so a few seconds on: MapKit did not move it again.
        Thread.sleep(forTimeInterval: 5)
        XCTAssertTrue(found == .completed && (base.value as? String) == "follows",
                      "Apple's map does not line up \(when): \(String(describing: base.value))", file: file, line: line)
    }

    /// A blank new game has no Apple map and no style menu.
    func testABlankGameHasNoMapStyle() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        newGame.tap()
        app.chooseBlankMap()
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 10))
        XCTAssertTrue(app.buttons["Zoom in"].appears(within: 10))
        // Decision 226, step 3: the style is in the layer list, and not
        // there for a blank map.
        let more = app.buttons["map.quickLayer.more"]
        XCTAssertTrue(more.appears(within: 10))
        more.tap()
        XCTAssertTrue(app.switches["layer.stationNames"].appears(within: 10), "The layer list opens")
        XCTAssertFalse(app.buttons["map.style"].exists)
    }

    /// Opens the layer list (the strip's More), chooses Satellite as the
    /// map style, its first section on a real-world map (decision 226,
    /// step 3), and closes the list.
    private func chooseSatellite(in app: XCUIApplication) {
        tappable(app.buttons.matching(identifier: "map.quickLayer.more"), name: "map.quickLayer.more").tap()
        tappable(app.buttons.matching(identifier: "map.style"), name: "map.style").tap()
        tappable(app.buttons.matching(NSPredicate(format: "label == %@", "Satellite")), name: "Satellite").tap()
        tappable(app.buttons.matching(identifier: "layer.done"), name: "layer.done").tap()
        XCTAssertTrue(app.buttons["layer.done"].disappears(within: 5), "The layer list closes")
    }

    /// The start screen scrolls (decision 106), so with any text size,
    /// up to the largest accessibility size, each of its buttons can be
    /// reached; the real-world map's (runs 38281750910 and 38285956099
    /// could not bring it into sight, but they dragged down the middle of
    /// the screen, on a phone on its side the edge between the title and
    /// the buttons, and wanted the button wholly inside a band shorter
    /// than it). With the largest text a real-world game is started from
    /// the start screen and the place list (a phone is held on its side
    /// only). Full lane only (not in the pull request gate).
    func testTheRealWorldMapIsReachedWithTheLargestText() {
        continueAfterFailure = false
        // Allow for slow accessibility queries on the hosted Simulator.
        executionTimeAllowance = 600
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        defer { app.terminate() }
        // 60, not 40: the guidance above the maps (decision 1426) is some
        // screens of the largest text more to drag past (decision 1454).
        // A drag is a few seconds, well within the allowance.
        startARealWorldGameFromTaipei(in: app, placeDrags: 60)
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 15), "The game starts")
    }

    /// Decision 190's report (TestFlight 54.1): on a real-world map, a
    /// phone on its side, a tall banner under the top controls (here the
    /// largest accessibility text, which makes the banner tall) left no
    /// room between it and the dock, and the platform's ✓ went half under
    /// the dock. Here a platform is put on a stretch, then asked for again
    /// on the same place: GameCore refuses it (the platforms would
    /// overlap), the refusal stays in the banner for some seconds, and the
    /// ✓ and ✕ stay whole and above the dock meanwhile. Full lane only
    /// (not in the pull request gate).
    func testThePlatformConfirmStaysAboveTheDockUnderATallBanner() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        defer { app.terminate() }

        startARealWorldGameFromTaipei(in: app)
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 15), "The game starts")
        tappable(app.buttons.matching(NSPredicate(format: "label == %@", "Pause")), name: "Pause").tap()
        // The map opens on the whole place, some 48 m a point: the stretch
        // below would run 10 km, onto land not owned (run 38289886049).
        // Five steps, each halving it, make it some 330 m. Before a tool is
        // chosen, while the zoom buttons show beside the map.
        let zoomIn = app.buttons["Zoom in"]
        XCTAssertTrue(zoomIn.appears(within: 10))
        for _ in 0..<5 where zoomIn.isEnabled {
            zoomIn.tap()
        }

        let build = app.buttons["dock.build"]
        tappable(app.buttons.matching(identifier: "dock.build"), name: "dock.build").tap()
        let network = app.buttons["tool.network"]
        network.waitUntilSettled()
        network.tap()

        // A stretch across the middle of the map between the top controls
        // and the dock, its ends tapped and built with the map's ✓ (or, where
        // the details card stays open, its Build Track button).
        let hudBottom = app.buttons["hud.menu"].frame.maxY
        let dockTop = build.frame.minY
        let middle = (hudBottom + dockTop) / 2
        let frame = map.frame.intersection(app.frame)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func point(_ fraction: CGFloat) -> XCUICoordinate {
            origin.withOffset(CGVector(dx: frame.minX + frame.width * fraction, dy: middle))
        }
        // From 0.25 to 0.6, its middle at 0.425 where the platform goes.
        // Decision 226 put the tools in a column on a phone on its side,
        // and the middle line moved with them; the stretch from 0.3 to 0.55
        // then crossed a cutting, its middle climbing 11‰, and its platform
        // was not built (main bf12187's full lane, run 38641908091). The
        // longer stretch spreads that climb.
        point(0.25).tap()
        point(0.6).tap()
        let confirm = app.buttons["map.build.confirm"]
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Build Track'")).firstMatch
        let builder = confirm.appears(within: 10) ? confirm : card
        XCTAssertTrue(builder.appears(within: 10), "No way to build the stretch")
        XCTAssertTrue(builder.becomesHittable(), "The ✓ cannot be tapped: \(builder.frame), dock top \(dockTop)")
        builder.tap()
        let banner = { (text: String) in
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        // "Built Track #N: …" since decision 201 named a stretch a track.
        if !banner("Built Track").appears(within: 10) {
            let problem = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Problem'")).firstMatch
            XCTFail("The stretch was not built: \(problem.exists ? problem.label : "no banner")")
            return
        }

        // The platform mode, from the details card (opened if folded).
        let platform = app.networkModeInTheCard("Station")
        XCTAssertTrue(platform.appears(within: 10), "No Station mode")
        platform.waitUntilSettled()
        platform.tap()
        // Beside the open details card the 3D map and zoom buttons stand in
        // the middle of the map, on the stretch's line since the game menu
        // moved into the top row (#697): a tap there zoomed out, and the
        // next one fell on a climb (main 84a792e's full lane, run
        // 38861445072). The taps below keep off them. The station coverage
        // shortcut (#839) stands left of the 3D map button, and the step
        // left of that button landed on it (main 614375c's full lane, run
        // 39438209091); a real station's pin (#844) can stand on the line too.
        let mapButtons = ["map.coverageShortcut", "map.open3D", "Zoom out", "Zoom in"].map { app.buttons[$0] }
        let pins = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'map.realStation.'"))
        func mapButton(at x: CGFloat) -> CGRect? {
            (mapButtons.filter(\.exists) + pins.allElementsBoundByIndex).lazy
                .map { $0.frame.insetBy(dx: -4, dy: -4) }
                .first { $0.contains(CGPoint(x: x, y: middle)) }
        }
        // A platform on the track, levelled first where it climbs; on the
        // near side of the buttons there, with room to tap beside it below.
        var siteX = frame.minX + frame.width * 0.425
        while let covering = mapButton(at: siteX) { siteX = covering.minX - 40 }
        let site = origin.withOffset(CGVector(dx: siteX, dy: middle))
        site.tap()
        XCTAssertTrue(confirm.appears(within: 10), "No ✓ for the platform")
        // Four cars, 80 m, as the steps below count. On an iPad on its side
        // the map shows more of Taipei and the site takes Taipei station's
        // name, so the platform took its real length, 16 cars, 320 m: the
        // whole 254 m stretch, which climbs 17‰ and cannot be levelled
        // (main 71a3807, run 39765719731). Set by hand, the length stays for
        // the second platform too.
        let cars = app.steppers.matching(NSPredicate(format: "label BEGINSWITH 'Platform for'")).firstMatch
        if cars.appears(within: 5), !cars.label.hasPrefix("Platform for 4 cars") {
            // Since the stepper has an identifier of its own (decision
            // 510), its buttons are "network.platformCars-Decrement",
            // labelled with the stepper's label and ", Decrement"; the
            // bare "Decrement" matched nothing (main 447891f's full lane,
            // run 41187572538).
            let fewer = cars.buttons.matching(NSPredicate(format: "identifier ENDSWITH '-Decrement' OR identifier == 'Decrement' OR label ENDSWITH 'Decrement'")).firstMatch
            for _ in 0..<20 where !cars.label.hasPrefix("Platform for 4 cars") {
                // On a phone on its side, with this text, the stepper is
                // below the details card's fold (run 39812583222).
                XCTAssertTrue(app.scrollUntilShown(fewer), "The platform length cannot be scrolled to: \(fewer.frame)")
                XCTAssertTrue(fewer.becomesHittable(within: 5), "The platform length cannot be shortened: \(cars.label)")
                fewer.tap()
            }
            XCTAssertTrue(cars.label.hasPrefix("Platform for 4 cars"), "The platform is not 4 cars: \(cars.label)")
        }
        XCTAssertTrue(confirm.appears(within: 5), "No ✓ for the platform of 4 cars")
        confirm.waitUntilSettled()
        confirm.tap()
        XCTAssertTrue(banner("Built station").appears(within: 10), "The platform was not built")
        // Asked for again on the same level stretch: refused, the refusal in
        // the banner, the pill still there. The new station's tag stands
        // over the site (run 38291939056), so the tap moves a little along
        // the platform until it reaches the track. The platform is 4 cars,
        // 80 m: 60 points away the second one did not overlap and was built
        // (run 39451668395), so the steps stay short.
        for offset: CGFloat in [10, 15, -10, 20, -15] where !confirm.exists && mapButton(at: siteX + offset) == nil {
            site.withOffset(CGVector(dx: offset, dy: 0)).tap()
            _ = confirm.appears(within: 3)
        }
        XCTAssertTrue(confirm.appears(within: 5), "No ✓ for the second platform")
        confirm.waitUntilSettled()
        confirm.tap()
        XCTAssertTrue(banner("overlap").appears(within: 5), "No refusal in the banner")
        XCTAssertTrue(confirm.appears(within: 5), "The pill went with the refusal")
        // Decision 226: on a phone held sideways the tools are a column
        // down the leading edge, and while building it holds the building
        // tools, not Build; with no dock along the bottom there is none to
        // go under.
        let buildEntry = app.buttons["dock.build"]
        let dock = buildEntry.exists ? buildEntry.frame : CGRect(x: 0, y: app.frame.maxY, width: app.frame.width, height: 0)
        for (name, button) in [("✓", confirm), ("✕", app.buttons["map.build.cancel"])] {
            XCTAssertTrue(button.becomesHittable(), "The platform's \(name) cannot be tapped: \(button.frame)")
            XCTAssertLessThanOrEqual(button.frame.maxY, dock.minY, "The platform's \(name) goes under the dock: \(button.frame), dock \(dock)")
        }
    }

    /// TestFlight 67.1's report ("字會一直被面板擋住"): a phone on its side,
    /// the track card open, and the map's pill for the track's upgrade
    /// with a long line of words, which ran from the tools to under the
    /// card and was cut off there. Here a stretch is built, picked, and
    /// made double from its card, at a large text size so the pill's words
    /// are long: the pill stays left of the card, its words wrap, and its
    /// ✓ and ✕ can be tapped. Full lane only (not in the pull request
    /// gate).
    func testTheUpgradePillStaysBesideTheTrackCard() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        defer { app.terminate() }

        startARealWorldGameFromTaipei(in: app)
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 15), "The game starts")
        tappable(app.buttons.matching(NSPredicate(format: "label == %@", "Pause")), name: "Pause").tap()
        // Some 330 m a point, as in the platform test above, so the stretch
        // stays on land the game owns.
        let zoomIn = app.buttons["Zoom in"]
        XCTAssertTrue(zoomIn.appears(within: 10))
        for _ in 0..<5 where zoomIn.isEnabled {
            zoomIn.tap()
        }

        let build = app.buttons["dock.build"]
        tappable(app.buttons.matching(identifier: "dock.build"), name: "dock.build").tap()
        let network = app.buttons["tool.network"]
        network.waitUntilSettled()
        network.tap()

        // The platform test's stretch, built with the map's ✓ (or the
        // details card's Build Track).
        let hudBottom = app.buttons["hud.menu"].frame.maxY
        let dockTop = build.frame.minY
        let middle = (hudBottom + dockTop) / 2
        let frame = map.frame.intersection(app.frame)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func point(_ fraction: CGFloat) -> XCUICoordinate {
            origin.withOffset(CGVector(dx: frame.minX + frame.width * fraction, dy: middle))
        }
        point(0.25).tap()
        point(0.6).tap()
        let confirm = app.buttons["map.build.confirm"]
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Build Track'")).firstMatch
        let builder = confirm.appears(within: 10) ? confirm : card
        XCTAssertTrue(builder.appears(within: 10), "No way to build the stretch")
        XCTAssertTrue(builder.becomesHittable(), "The ✓ cannot be tapped: \(builder.frame)")
        builder.tap()
        let built = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Built Track")).firstMatch
        if !built.appears(within: 10) {
            let problem = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Problem'")).firstMatch
            XCTFail("The stretch was not built: \(problem.exists ? problem.label : "no banner")")
            return
        }

        // The tools put away, the stretch picked: its card opens beside
        // the map. Off the map's own buttons in the middle, as above.
        let done = app.buttons["tool.select"]
        XCTAssertTrue(done.appears(within: 5), "No way to put the tools away")
        done.waitUntilSettled()
        done.tap()
        let mapButtons = ["map.open3D", "Zoom out", "Zoom in"].map { app.buttons[$0] }
        var trackX = frame.minX + frame.width * 0.425
        if let covering = mapButtons.lazy.filter(\.exists).map({ $0.frame.insetBy(dx: -4, dy: -4) })
            .first(where: { $0.contains(CGPoint(x: trackX, y: middle)) }) {
            trackX = covering.minX - 1
        }
        origin.withOffset(CGVector(dx: trackX, dy: middle)).tap()
        let double = app.buttons["inspector.track.double"]
        if !double.appears(within: 5) {
            let controls = app.buttons["controls.toggle"]
            if controls.exists { controls.tap() }
        }
        XCTAssertTrue(double.appears(within: 10), "No Make double track on the track card")
        double.waitUntilSettled()
        // Decision 1904: whole in the card, nothing of the map's own on it.
        let details = app.descendants(matching: .any)["details.card"].firstMatch
        XCTAssertTrue(details.frame.contains(double.frame), "Make double track is cut off: \(double.frame), card \(details.frame)")
        for name in ["stationMaster", "stationMaster.title", "map.nextStep"] {
            let button = app.buttons[name]
            if button.exists {
                XCTAssertFalse(button.frame.intersects(details.frame), "\(name) stands on the track card: \(button.frame), card \(details.frame)")
            }
        }
        double.tap()

        let words = app.staticTexts["map.build.catchment"]
        XCTAssertTrue(words.appears(within: 10), "No words on the upgrade's pill")
        XCTAssertTrue(details.appears(within: 5), "The track card closed")
        for name in ["inspector.track.doubleSide", "inspector.track.doubleRun"] {
            let choice = app.segmentedControls[name]
            XCTAssertTrue(choice.appears(within: 5), "No \(name) on the track card")
            XCTAssertTrue(details.frame.contains(choice.frame), "\(name) is cut off: \(choice.frame), card \(details.frame)")
        }
        let cardEdge = details.frame.minX
        let cancel = app.buttons["map.build.cancel"]
        for (name, element) in [("words", words), ("✓", confirm), ("✕", cancel)] {
            XCTAssertTrue(element.appears(within: 5), "No \(name) on the pill")
            XCTAssertLessThanOrEqual(
                element.frame.maxX, cardEdge,
                "The pill's \(name) runs under the track card: \(element.frame), card \(details.frame)"
            )
        }
        for (name, button) in [("✓", confirm), ("✕", cancel)] {
            XCTAssertTrue(button.becomesHittable(), "The pill's \(name) cannot be tapped: \(button.frame)")
        }
    }

    /// A player's report (a phone held sideways, a real-world map, in
    /// Chinese): the track tool's buttons, with "沿真實鐵路" (decision 213)
    /// added, did not fit the side panel, and "進階選項" and "沿真實鐵路"
    /// stood one character to a line, as tall as a column; the population
    /// grid's tooltip covered the map's ✓, and the layer and map buttons
    /// stood under the ✕ and ✓. Here each button keeps its words on one
    /// line, and the ✓ of a stretch is whole, uncovered, and clear of the
    /// round buttons. Full lane only (not in the pull request gate).
    func testTheTrackButtonsKeepTheirWordsOnALineAndTheConfirmIsClear() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing", "-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW", "-map-layer", "population",
        ]
        app.launch()
        defer { app.terminate() }

        startARealWorldGameFromTaipei(in: app)
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 15), "The game starts")
        tappable(app.buttons.matching(NSPredicate(format: "label == %@", "暫停")), name: "暫停").tap()
        // Some 330 m a point, as in the platform test above, so the stretch
        // stays on land the game owns.
        let zoomIn = app.buttons["放大"]
        XCTAssertTrue(zoomIn.appears(within: 10))
        for _ in 0..<5 where zoomIn.isEnabled {
            zoomIn.tap()
        }

        let build = app.buttons["dock.build"]
        tappable(app.buttons.matching(identifier: "dock.build"), name: "dock.build").tap()
        let network = app.buttons["tool.network"]
        network.waitUntilSettled()
        network.tap()

        // One line of footnote text in a bordered button: "複線"'s height.
        let double = app.descendants(matching: .any)["network.double"].firstMatch
        XCTAssertTrue(double.appears(within: 10), "No 複線 button")
        // NETWORK-PANEL-SIMPLE: snapping is among the folded options.
        for name in ["network.advanced", "network.trace", "network.snap"] {
            if name == "network.snap" {
                let more = app.descendants(matching: .any)["network.advanced"].firstMatch
                XCTAssertTrue(more.becomesHittable(within: 5))
                more.tap()
            }
            let button = app.descendants(matching: .any)[name].firstMatch
            XCTAssertTrue(button.appears(within: 5), "No \(name) button")
            XCTAssertLessThanOrEqual(
                button.frame.height, double.frame.height * 1.5,
                "\(name)'s words do not stand on one line: \(button.frame), 複線 \(double.frame)"
            )
            XCTAssertGreaterThan(button.frame.width, button.frame.height, "\(name) is a column: \(button.frame)")
        }
        // Folded again, as the stretch below was drawn before.
        app.descendants(matching: .any)["network.advanced"].firstMatch.tap()

        // A stretch across the middle of the map, as in the platform test.
        let hudBottom = app.buttons["hud.menu"].frame.maxY
        let dockTop = build.frame.minY
        let middle = (hudBottom + dockTop) / 2
        let frame = map.frame.intersection(app.frame)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: frame.minX + frame.width * 0.3, dy: middle)).tap()
        origin.withOffset(CGVector(dx: frame.minX + frame.width * 0.55, dy: middle)).tap()
        let confirm = app.buttons["map.build.confirm"]
        XCTAssertTrue(confirm.appears(within: 10), "No ✓ for the stretch")
        confirm.waitUntilSettled()
        XCTAssertTrue(confirm.becomesHittable(), "The ✓ cannot be tapped: \(confirm.frame)")
        XCTAssertFalse(
            app.descendants(matching: .any)["map.populationTooltip"].exists,
            "The population grid's tooltip stays over the ✕ and ✓"
        )
        // The map's own buttons: the layer strip's (decision 226, #644)
        // or, where it does not show, the round layers button. Map style
        // moved into the layer list (#645). At least one is there, so the
        // check is never empty (the PR #627–#646 review).
        let rounds = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'map.quickLayer.' OR identifier == 'map.layers'"))
            .allElementsBoundByIndex.filter(\.exists)
        XCTAssertFalse(rounds.isEmpty, "No layer buttons on the map")
        for (name, button) in [("✓", confirm), ("✕", app.buttons["map.build.cancel"])] {
            for other in rounds {
                XCTAssertFalse(
                    button.frame.intersects(other.frame),
                    "The \(name) is over \(other.identifier): \(button.frame), \(other.frame)"
                )
            }
        }
    }

    /// Start screen, New Game, Real-World Map (decision 316), Taipei, Build
    /// Here: each scrolled to first, as the largest text needs, and the
    /// new game's page tapped once it has slid up.
    private func startARealWorldGameFromTaipei(in app: XCUIApplication, placeDrags: Int = 90) {
        // Keep the list by its own identifier as it recycles the first
        // map's row. Taipei need not exist until it scrolls into view.
        for (identifier, holder) in [
            ("start.newGame", nil), ("newGame.realWorld", nil),
            ("place.tra-taipei", app.collectionViews["realWorld.places"]), ("realWorld.start", nil),
        ] as [(String, XCUIElement?)] {
            let button = app.buttons.matching(identifier: identifier).firstMatch
            // The new game's page, once it has slid up, tapped by the button,
            // which XCTest scrolls into view itself. Dragged as the screens
            // are, it never came into view on an iPad, and on an iPhone the
            // drags closed the sheet (run 39574256715). Still, not settled:
            // with this text on a phone on its side the card is below the
            // screen, not hittable, until the tap scrolls it (run 39581442596).
            if identifier == "newGame.realWorld" {
                XCTAssertTrue(button.appears(within: 10), "Missing button: newGame.realWorld")
                button.waitUntilStill()
                let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: button)
                XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 15), .completed, "newGame.realWorld never became enabled")
                button.tap()
                continue
            }
            // Measure the drag band only once the picker has replaced New
            // Game and stopped moving. At accessibility sizes the overseas
            // summaries start folded (90 drags fell short in run
            // 48993306277 before they did).
            // Decision 1454: the list's first row is the guidance (decision
            // 1426), so it is what says the list is there. The whole of
            // Taiwan's row comes after it: with large text on a phone on
            // its side the guidance fills the list, and that row is not
            // made until the list is dragged (run 49172023997). Dragging
            // to Taipei passes it.
            if let holder {
                XCTAssertTrue(app.staticTexts["realWorld.firstMapHint"].appears(within: 15), "Missing the first map hint")
                XCTAssertTrue(holder.appears(within: 15), "Missing the place list")
                holder.waitUntilStill()
                XCTAssertGreaterThanOrEqual(holder.frame.intersection(app.frame).height, 44, "No room to drag the place list")
            }
            XCTAssertTrue(
                app.scrollUntilShown(button, in: holder, drags: holder == nil ? 40 : placeDrags),
                "\(identifier) cannot be scrolled to: \(button.exists ? "\(button.frame)" : "missing"), list \(String(describing: holder?.frame)), app \(app.frame)"
            )
            if holder != nil { button.waitUntilSettled() }
            app.tapMiddle(of: button)
        }
        let confirm = app.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Start", "開始"]))
        tappable(confirm, name: "Confirm first map").tap()
    }

    /// The copy of a button the player can touch. Existence can come before
    /// a menu or screen transition ends, and `ViewThatFits` can also expose
    /// an unplaced copy of a menu action, so `firstMatch` alone may not be
    /// hittable (the start and save flow's rule, `StartSaveFlowSmokeTests`).
    /// It is waited for until enabled too: the new game's real-world map
    /// (decision 316) is disabled until the real-world data, read in the
    /// background at launch, is there.
    private func tappable(_ query: XCUIElementQuery, name: String) -> XCUIElement {
        XCTAssertTrue(query.firstMatch.appears(within: 10), "Missing button: \(name)")
        let deadline = Date().addingTimeInterval(10)
        var disabled: XCUIElement?
        repeat {
            if let button = query.allElementsBoundByIndex.first(where: { $0.isHittable }) {
                if button.isEnabled {
                    return button
                }
                disabled = button
            }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < deadline
        if let disabled {
            XCTFail("Button is disabled: \(name)")
            return disabled
        }
        XCTFail("Button cannot be tapped: \(name)")
        return query.firstMatch
    }
}

/// Decision 367 (§22.2 25a; TestFlight 83.1: the whole High Speed Rail at
/// 600×, 5 fps, 200 ms of a frame in "other"): the flat map's frame readout
/// on the High Speed Rail demo, which runs at 600×, printed every five
/// seconds for two commits to be compared. Run by hand only
/// (`ios-build.yml`'s `only_testing`); the Simulator's unoptimised build is
/// slower than a phone, so only the two runs' difference says anything.
@MainActor
final class FastForwardFrameUITests: XCTestCase {
    func testTheFrameReadoutOnTheHighSpeedDemo() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-map.showsFrameRate", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        app.openDemo("demo.highSpeed")

        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 600), "The demo is built and opens")
        let readout = app.buttons["map.frameRate"]
        XCTAssertTrue(readout.appears(within: 30), "No frame readout")
        readout.tap()
        for second in 1...6 {
            Thread.sleep(forTimeInterval: 5)
            print("[frame-cost] high-speed demo, 600×, at \(second * 5) s: \(readout.label)")
        }
    }

    /// Decision 377 (TestFlight 84.1: 3 fps at 6000×, "track and lines"
    /// 329 ms a second, twice a second): the same readout at 6000×, with
    /// the railway and the traffic and stations canvases on lines of
    /// their own.
    func testTheFrameReadoutOnTheHighSpeedDemoAt6000Times() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-map.showsFrameRate", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        app.openDemo("demo.highSpeed")

        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 600), "The demo is built and opens")
        app.chooseSpeed("6000 times real time, fast forward")
        if app.buttons["Resume"].exists { tap(app.buttons["Resume"]) }
        let readout = app.buttons["map.frameRate"]
        XCTAssertTrue(readout.appears(within: 30), "No frame readout")
        readout.tap()
        for second in 1...6 {
            Thread.sleep(forTimeInterval: 5)
            print("[frame-cost] high-speed demo, 6000×, at \(second * 5) s: \(readout.label)")
        }
    }

    private func tap(_ control: XCUIElement) {
        XCTAssertTrue(control.appears(within: 10), "Missing \(control)")
        XCTAssertTrue(control.becomesHittable(within: 10), "Covered \(control)")
        control.waitUntilSettled()
        control.tap()
    }
}
