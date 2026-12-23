import UIKit
import XCTest

@MainActor
final class MapInteractionTests: XCTestCase {
    /// Assert what is under the camera, rather than only the session's target
    /// ID: this fails if MapView stops reacting to target changes while paused.
    func testSwitchingFollowTargetWhilePausedCentersTheCamera() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-demo-layout", "-ui-testing-paused",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        XCTAssertTrue(app.buttons["Resume"].exists, "The demo must stay paused throughout this test")

        for name in ["Train 1", "Train 2"] {
            // Decision 114: the tools show once Build is pressed; Select
            // (Done) below closes them again.
            app.buttons["dock.build"].tap()
            // The tools slide in from the side: a tap found while they
            // moved landed 5 pt left of Train on the map, which, with the
            // network tool chosen, picked a track start and folded the
            // card (PR #326's run on 6d23fab).
            let trainTool = app.buttons["tool.train"]
            trainTool.waitUntilSettled()
            trainTool.tap()
            let fleet = app.buttons["train.fleetOverview"]
            XCTAssertTrue(fleet.appears(within: 5))
            if !fleet.becomesHittable(within: 1) { app.swipeUp() }
            fleet.tap()
            let follow = app.buttons["fleet.follow.\(name)"]
            // The overview's list makes a row only once it scrolls into
            // view, and since the summary card's roster button (#615) Train
            // 2's row starts below the screen of a phone on its side, where
            // `swipeUp()` left the list where it was (this branch's run
            // 38619859987): drag it until the row is made and wholly shown.
            XCTAssertTrue(app.dragUntilWhollyOnScreen(follow), "The overview's \(name) row never came into reach")
            follow.tap()
            XCTAssertTrue(app.buttons["train.unfollow"].appears(within: 5))
            let speed = app.descendants(matching: .any)["train.speed"].firstMatch
            XCTAssertTrue(speed.appears(within: 5))
            XCTAssertTrue(speed.label.contains("km/h"), "Train controls must show physical speed")
            XCTAssertFalse(app.steppers.containing(NSPredicate(format: "label BEGINSWITH 'Rate '")).firstMatch.exists,
                           "The obsolete per-minute rate must not remain a second speed control")
            app.buttons["tool.select"].tap()
            map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue((map.value as? String)?.hasPrefix("Train · \(name) ·") == true,
                          "The actual camera center must pick \(name); value: \(String(describing: map.value))")
            XCTAssertTrue(app.buttons["Resume"].exists)
        }
    }

    /// Decision 246 (a player's report: no guide to where a city's request
    /// is): the status bar's button opens the requests, and "Show on map"
    /// takes the camera to where one points, flagged, with its card.
    func testARequestShownOnTheMapIsFlaggedThere() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-demo-layout", "-city-requests", "-ui-testing-paused",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        let requests = app.buttons["hud.requests"]
        XCTAssertTrue(requests.appears(within: 5), "the status bar's requests button")
        requests.tap()
        let show = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'requests.show.'")).firstMatch
        XCTAssertTrue(app.buttons["goals.done"].appears(within: 5), "the requests open")
        XCTAssertTrue(app.dragUntilWhollyOnScreen(show), "a request's Show on map never came into reach")
        show.tap()
        let flag = app.buttons["map.request.focus"]
        XCTAssertTrue(flag.appears(within: 5), "the request is flagged on the map")
        XCTAssertTrue(flag.becomesHittable(within: 5))
        // The camera went there: the flag stands near the map's middle.
        let middle = CGPoint(x: map.frame.midX, y: map.frame.midY)
        XCTAssertLessThan(abs(flag.frame.midX - middle.x), map.frame.width * 0.3, "flag at \(flag.frame), map \(map.frame)")
        XCTAssertLessThan(abs(flag.frame.midY - middle.y), map.frame.height * 0.3, "flag at \(flag.frame), map \(map.frame)")
        let card = app.descendants(matching: .any)["map.request.card"].firstMatch
        XCTAssertTrue(card.appears(within: 5), "its card says how far it has come")
        app.buttons["map.request.card.close"].tap()
        XCTAssertTrue(card.disappears(within: 5))
    }

    /// TestFlight 56.1: a train tapped with no tool chosen can be followed
    /// from the details card, as from the train tool.
    func testTheDetailsCardFollowsATappedTrain() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-demo-layout", "-ui-testing-paused",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        XCTAssertTrue(app.buttons["Resume"].exists, "The demo must stay paused throughout this test")

        // Bring Train 1 under the camera: follow it from the fleet list,
        // then let go; paused, it stays in the middle of the map.
        app.buttons["dock.build"].tap()
        let trainTool = app.buttons["tool.train"]
        trainTool.waitUntilSettled()
        trainTool.tap()
        let fleet = app.buttons["train.fleetOverview"]
        XCTAssertTrue(fleet.appears(within: 5))
        if !fleet.becomesHittable(within: 1) { app.swipeUp() }
        fleet.tap()
        let fleetFollow = app.buttons["fleet.follow.Train 1"]
        XCTAssertTrue(fleetFollow.appears(within: 5))
        for _ in 0..<3 where !fleetFollow.becomesHittable(within: 1) { app.swipeUp() }
        fleetFollow.tap()
        let unfollow = app.buttons["train.unfollow"]
        XCTAssertTrue(unfollow.appears(within: 5))
        unfollow.tap()
        XCTAssertTrue(unfollow.disappears(within: 5))
        app.buttons["tool.select"].tap()

        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue((map.value as? String)?.hasPrefix("Train · Train 1 ·") == true,
                      "The tap must pick Train 1; value: \(String(describing: map.value))")
        let follow = app.buttons["inspector.train.follow"]
        XCTAssertTrue(follow.appears(within: 5))
        XCTAssertTrue(follow.becomesHittable(), "The follow button shows without scrolling the card")
        // Decision 383: the card turns the train round too.
        XCTAssertTrue(app.buttons["inspector.train.reverse"].exists, "The card's Reverse")
        follow.tap()
        XCTAssertTrue(unfollow.appears(within: 5), "Following shows the follow bar")
        XCTAssertTrue(follow.label.contains("Following"), "label: \(follow.label)")
        follow.tap()
        XCTAssertTrue(unfollow.disappears(within: 5), "A second tap stops following")
        XCTAssertTrue(app.buttons["Resume"].exists)
    }

    func testDemoMapOpensOnItsNetwork() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")
        // A new game starts with no tool chosen: a tap selects (decision
        // 114: there is no Select button outside building).
        XCTAssertTrue(app.buttons["dock.build"].appears(within: 10))
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))

        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue((map.value as? String)?.contains("Central") == true,
                      "The opening camera must put Central at the map view's center; value: \(String(describing: map.value))")
    }

    /// #593 (a player's report, an iPhone on its side): the demo opened
    /// with a station under the zoom buttons. The opening camera keeps
    /// every station clear of the buttons in the map's corners.
    func testTheOpeningKeepsTheStationsClearOfTheCornerButtons() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        let stations = app.descendants(matching: .any)["map.stations"].firstMatch
        XCTAssertTrue(stations.appears(within: 10))
        // The layer strip's More, where the round layers button was until
        // decision 226 (2026-10-15) left the list one way in.
        let buttons = [app.buttons["Zoom in"], app.buttons["Zoom out"], app.buttons["map.quickLayer.more"]]
        for button in buttons { XCTAssertTrue(button.appears(within: 10), "\(button)") }
        // The buttons are measured after the first layout, and the camera
        // opens again clear of them: give it the time.
        func covered() -> [String] {
            let origin = map.frame.origin
            let points = ((stations.value as? String) ?? "").split(separator: ";").compactMap { pair -> CGPoint? in
                let xy = pair.split(separator: ",").compactMap { Double($0) }
                return xy.count == 2 ? CGPoint(x: origin.x + xy[0], y: origin.y + xy[1]) : nil
            }
            XCTAssertFalse(points.isEmpty, "The demo has stations")
            return points.flatMap { point in
                buttons.filter { $0.frame.insetBy(dx: -4, dy: -4).contains(point) }.map { "\(point) under \($0.label)" }
            }
        }
        let deadline = Date().addingTimeInterval(5)
        while !covered().isEmpty && Date() < deadline { Thread.sleep(forTimeInterval: 0.25) }
        XCTAssertEqual(covered(), [], "No station opens under a corner button")
    }

    /// Decision 220: holding a station opens its panel (decision 119) and
    /// the map traces its busiest trips, which the map's value reads out
    /// (the arcs are drawn, not elements).
    func testHoldingAStationTracesItsBusiestTrips() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        // The camera opens again clear of the corner buttons once they are
        // measured (#593): a hold at the map's middle three seconds in found
        // no station under it, and the map does not start a hold off a
        // station (main a0acef1's full lane, run 38798340562: held 756 ms
        // at (437, 201), no panel). The stations' places, once they stand
        // still half a second, give the one nearest the middle: Central.
        let stations = app.descendants(matching: .any)["map.stations"].firstMatch
        XCTAssertTrue(stations.appears(within: 10))
        func places() -> [CGPoint] {
            ((stations.value as? String) ?? "").split(separator: ";").compactMap { pair in
                let xy = pair.split(separator: ",").compactMap { Double($0) }
                return xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil
            }
        }
        // The opening camera may still move clear of the corner buttons
        // for two seconds after the map opens (`MapView.openingSettles`):
        // places that stood still for half a second inside that time could
        // still move (main 878adaf's full lane and its run 38888973282:
        // held at (437, 201) two seconds in, no panel). So they are read
        // once that time is over, and once they stand still for a second.
        let opened = Date()
        var last = places()
        let settle = opened.addingTimeInterval(12)
        while Date() < settle {
            Thread.sleep(forTimeInterval: 1)
            let now = places()
            if !now.isEmpty, now == last, Date().timeIntervalSince(opened) > 3 { break }
            last = now
        }
        let middle = CGPoint(x: map.frame.width / 2, y: map.frame.height / 2)
        guard let central = last.min(by: { hypot($0.x - middle.x, $0.y - middle.y) < hypot($1.x - middle.x, $1.y - middle.y) }) else {
            XCTFail("The demo has stations")
            return
        }
        // Held long enough for the 0.45 s hold to begin while the finger is
        // still down when the app draws a few frames a second: held 0.8 s,
        // the touch counted as a tap, picked Central and opened no panel
        // (main e255b0a's full lane, run 39482364298: 8 frames in 2 s, no
        // hold asked for).
        map.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: central.x, dy: central.y)).press(forDuration: 1.5)
        XCTAssertTrue(app.navigationBars["Central"].appears(within: 5), "The hold opens Central's panel")
        func traces() -> Bool { (map.value as? String)?.contains("Busiest trips:") == true }
        let deadline = Date().addingTimeInterval(10)
        while !traces() && Date() < deadline { Thread.sleep(forTimeInterval: 0.25) }
        XCTAssertTrue(traces(), "The map traces Central's trips; value: \(String(describing: map.value))")
    }

    /// TestFlight 60.1: renaming a station took three taps before a letter
    /// could be typed. The station tag's pencil puts up the rename alert
    /// with its field ready, while the clock runs and redraws the panel.
    func testTheStationTagsPencilRenamesAtOnce() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let pencil = app.buttons["map.stationTag.edit"]
        XCTAssertTrue(pencil.appears(within: 5), "A tap on Central picks it and shows its tag")
        XCTAssertTrue(pencil.becomesHittable())
        pencil.tap()

        let alert = app.alerts["Rename Station"]
        XCTAssertTrue(alert.appears(within: 5), "The pencil puts up the rename alert")
        // The alert's UIKit field does not carry SwiftUI's identifier
        // (`rename.field`): run 38525633704 found it only by its kind.
        let field = alert.textFields.firstMatch
        XCTAssertTrue(field.appears(within: 5))
        // No tap on the field: the keyboard is already its. It comes to the
        // field a moment after the alert does: typed at once, the letters
        // went nowhere and the name stayed "Central" (main 3b45ba3's full
        // lane, run 38831761775). So the test waits, still without a tap,
        // until the field has the keyboard; a field that never gets it is
        // the regression this test is for. A slow runner reads the field
        // once in about 4 s (main 584bddd's full lane, run 40051175469: one
        // look in 5 s, at 33.1 s, and none after), so the wait is long
        // enough for several looks; the field still gets no tap.
        // One look can itself outlast a wait: in main 1b3712f's full lane
        // (run 41530938433) and FLANE7's run 41575317899 the first look
        // found nothing for 19 s and 35 s and the 20 s wait ended with that
        // one look; where the test passed, the first look already found the
        // keyboard. So the wait starts again, each time with a new look,
        // for up to 90 s.
        //
        // FLANE8: main 5dfb97a's full lane (run 41761810864) left the field
        // without the keyboard for all of 160 s while the alert, the field
        // and the app (10–20 frames per 2 s) were plainly there, and the
        // app's log showed the keyboard's own window loaded; two earlier
        // runs did the same. It is all or nothing per presentation: a
        // presentation that has the keyboard has it at the first look. So
        // a presentation without it after 25 s is put away with Cancel and
        // the pencil is pressed again, at most twice; still no keyboard on
        // the third presentation, and the field never taking it by itself
        // is the regression, found as before. Still no tap on the field.
        var hasKeyboard = false
        var presentation = 1
        func waitForKeyboard(upTo seconds: TimeInterval) -> Bool {
            let deadline = Date().addingTimeInterval(seconds)
            repeat {
                let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
                if XCTWaiter.wait(for: [focused], timeout: 15) == .completed { return true }
            } while Date() < deadline
            return false
        }
        while !hasKeyboard {
            hasKeyboard = waitForKeyboard(upTo: presentation < 3 ? 25 : 90)
            if hasKeyboard || presentation >= 3 { break }
            presentation += 1
            let cancel = alert.buttons["Cancel"]
            XCTAssertTrue(cancel.appears(within: 10), "The rename alert has its Cancel button")
            cancel.tap()
            XCTAssertTrue(alert.disappears(within: 10), "Cancel puts the rename alert away")
            // The pencil opened Central's panel under the alert, and Cancel
            // leaves the panel open; the tag stands over the map only while
            // no panel is (`MapStationTagView.tag`), so the pencil was not
            // there at all, however long it was waited for (FLAKY-1106:
            // main 4e244db0's full lane, run 42130736583, ten looks in 10 s
            // and no pencil; runs 41935318468 and 41959689553 the same).
            // So the panel is closed with Done first, as a player would.
            let done = app.buttons["station.done"]
            XCTAssertTrue(done.becomesHittable(within: 10), "Central's panel is open under the alert, with its Done button")
            done.tap()
            XCTAssertTrue(app.navigationBars["Central"].disappears(within: 10), "Done closes Central's panel")
            XCTAssertTrue(pencil.becomesHittable(within: 10), "The tag's pencil can be pressed again")
            pencil.tap()
            XCTAssertTrue(alert.appears(within: 10), "The pencil puts up the rename alert again")
            XCTAssertTrue(field.appears(within: 10))
        }
        XCTAssertTrue(hasKeyboard, "The rename field takes the keyboard by itself")
        // A letter at a time, each waited for in the field. Typed at once
        // into an app drawing some 5 frames a second, the last letters
        // were lost and the field held "Central Pl" (main c4fc5b6's full
        // lane, run 40192919013, read 24 s after typing). A letter the
        // field still lacks after 10 s, the field otherwise unchanged, is
        // typed once more, as a player would.
        func shows(_ text: String) -> Bool {
            let value = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
            return XCTWaiter.wait(for: [value], timeout: 10) == .completed
        }
        var typed = "Central"
        for letter in " Plaza" {
            let before = typed
            typed.append(letter)
            app.typeText(String(letter))
            if !shows(typed), field.value as? String == before {
                app.typeText(String(letter))
                XCTAssertTrue(shows(typed), "The field shows \"\(typed)\"; it has \(String(describing: field.value))")
            }
            XCTAssertEqual(field.value as? String, typed)
        }
        alert.buttons["Rename"].tap()
        XCTAssertTrue(alert.disappears(within: 5))
        XCTAssertTrue(app.navigationBars["Central Plaza"].appears(within: 5),
                      "The station panel shows the new name")
    }

    func testZoomingOutShowsTheWholeLargeMap() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")
        // A new game starts with no tool chosen: a tap selects (decision
        // 114: there is no Select button outside building).
        XCTAssertTrue(app.buttons["dock.build"].appears(within: 10))
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        let zoomOut = app.buttons["Zoom out"]
        let zoomIn = app.buttons["Zoom in"]
        XCTAssertTrue(zoomOut.appears(within: 10))
        XCTAssertTrue(zoomIn.appears(within: 10))

        for _ in 0..<12 {
            if !zoomOut.isEnabled { break }
            zoomOut.tap()
        }
        XCTAssertFalse(zoomOut.isEnabled, "The whole 1024 × 1024 map must fit within 12 zoom-out taps")
        XCTAssertTrue(zoomIn.isEnabled)
        XCTAssertTrue(zoomIn.becomesHittable())

        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue((map.value as? String)?.contains("Central") == true,
                      "Tapping the whole map's center must still select Central; value: \(String(describing: map.value))")
    }

    /// A drag or pinch must not become the first/second tap of a new
    /// construction. After navigation, ordinary taps must still build.
    func testNavigationDoesNotChooseConstructionPoints() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        newGame.tap()
        app.chooseBlankMap()
        // The blank map opens on its whole first town, some steps out (Mac
        // playtest A9, #1955): the zoom buttons bring it to within a step of
        // the maximum zoom, where it had opened, so the pinch below passes
        // the maximum as it did. Done before the tools are out, while the
        // buttons show on a phone.
        XCTAssertTrue(app.zoomIn(until: { $0 >= 32.0 / 1_024 * 0.999 }), "Zoom in must come within a step of the maximum zoom")
        // Decision 114: Build opens the tools, starting with the network.
        let buildEntry = app.buttons["dock.build"]
        XCTAssertTrue(buildEntry.appears(within: 10))
        buildEntry.tap()
        let network = app.buttons["tool.network"]
        XCTAssertTrue(network.appears(within: 10))
        // The tools slide in from the side: a point read mid-slide falls on
        // the map, which under the network tool chooses a track start (as
        // #326 found for the train tool).
        network.waitUntilSettled()
        network.tap()
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        // NETWORK-PANEL-SIMPLE: Clear shows once a start is picked.
        let clear = app.buttons["Clear"]
        let card = app.buttons["network.system"].firstMatch
        XCTAssertTrue(card.appears(within: 10), "The network tool's card opens")
        XCTAssertFalse(clear.exists)

        // In the map's leading half: the details card floats over its
        // trailing side while a tool is chosen (decision 106).
        let start = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = map.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertFalse(clear.exists, "Dragging must not pick a track anchor")
        map.pinch(withScale: 3, velocity: 1)
        XCTAssertFalse(clear.exists, "Pinching must not pick a track anchor")
        // Decision 123: on a phone the zoom buttons give way beside the
        // details card, which a chosen tool keeps open. Fold the card to
        // read them, then open it again for the tool's buttons. Each tap is
        // tried twice, like the anchor's below: a touch can be lost after
        // the pinch to the closest zoom.
        let zoomIn = app.buttons["Zoom in"]
        let zoomHidden = !zoomIn.exists
        // Decision 136: a phone on its side (a compact height) folds the
        // card when a track starts. Not read from the zoom buttons: beside
        // the narrower card of decision 106's later fix they stay. A phone on
        // its side is under 500 points tall, an iPad never.
        let cardFolds = app.frame.height < 500
        let controls = app.buttons["controls.toggle"]
        func toggleControls(to label: String) {
            func labelled() -> Bool {
                XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: controls)],
                                 timeout: 10) == .completed
            }
            controls.tap()
            if !labelled() { controls.tap() }
            XCTAssertTrue(labelled(), "The details card did not change to \(label)")
        }
        if zoomHidden { toggleControls(to: "Show Controls") }
        XCTAssertTrue(zoomIn.appears(within: 10))
        XCTAssertFalse(zoomIn.isEnabled, "A pinch past 2× must reach the camera's maximum zoom")
        XCTAssertTrue(app.buttons["Zoom out"].isEnabled)
        if zoomHidden {
            toggleControls(to: "Hide Controls")
            XCTAssertTrue(card.appears(within: 10))
            XCTAssertFalse(clear.exists)
        }

        // After a pinch to the closest zoom an accessibility query can hold
        // the app's main thread for seconds (run 37161734560's recording),
        // and a touch held across that is failed by the tap recognizer: wait
        // for the anchor, and tap once more if the first touch was lost.
        // Decision 136: on a phone (where the card folded above) the
        // start folds the card, so the map's track gives the room to draw
        // in, and the map's ✓ builds; elsewhere the card's Clear and Build
        // Track stay.
        let anchor = map.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.35))
        func anchored() -> Bool {
            let signal = cardFolds
                ? XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Show Controls"), object: controls)
                : XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"), object: clear)
            return XCTWaiter().wait(for: [signal], timeout: 10) == .completed
        }
        anchor.tap()
        if !anchored() { anchor.tap() }
        XCTAssertTrue(anchored(), "Taps after navigating must still reach the network tool")
        // The far end, tried twice like the anchor: the same lost touch.
        let far = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        let build = cardFolds
            ? app.buttons["map.build.confirm"]
            : app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Build Track'")).firstMatch
        func previewed() -> Bool {
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: build)],
                             timeout: 10) == .completed
        }
        far.tap()
        if !previewed() { far.tap() }
        XCTAssertTrue(previewed(), "Two taps after a pinch must make a buildable preview")
        build.tap()
        // Built track disables the card's button for good (its end starts
        // the next stretch), and takes the map's ✓ away with the preview;
        // the "Built …" banner clears itself after 4 s (#182), within one
        // slow accessibility query.
        let built = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: cardFolds ? "exists == false" : "isEnabled == false"), object: build
        )
        XCTAssertEqual(XCTWaiter().wait(for: [built], timeout: 10), .completed, "Build Track did not build")
    }

    func testZoomButtonsRemainUsableWithoutPinching() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        newGame.tap()
        app.chooseBlankMap()
        let zoomIn = app.buttons["Zoom in"]
        let zoomOut = app.buttons["Zoom out"]
        XCTAssertTrue(zoomIn.appears(within: 10))
        // A step doubles the size (Stage E1), up to 64 points per 16 m, the
        // maximum zoom; a blank map opens on its whole first town, some
        // steps out (Mac playtest A9, #1955; it had opened at 32, one step
        // from the maximum). On a slow Simulator a touch was lost and the map
        // never moved (full lane run 38458089903, its screen recording):
        // the tap is tried again only when the camera's zoom (`map.camera`)
        // has not changed, so a step that grows less than double is not
        // made up by a second one (the PR #526–#626 review, C6).
        let zoom = app.descendants(matching: .any)["map.camera"].firstMatch
        XCTAssertTrue(zoom.appears(within: 10))
        // The opening camera may frame the game again as its layout
        // settles: read the zoom once it has kept still for two seconds.
        var settled = zoom.value as? String
        for _ in 0..<10 {
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", settled ?? ""), object: zoom)
            guard XCTWaiter().wait(for: [changed], timeout: 2) == .completed else { break }
            settled = zoom.value as? String
        }
        let before = try XCTUnwrap(settled.flatMap(Double.init))
        func moved() -> Bool {
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", settled ?? ""), object: zoom)],
                             timeout: 10) == .completed
        }
        zoomIn.tap()
        if !moved() { zoomIn.tap() }
        XCTAssertTrue(moved(), "Zoom in did not move the camera")
        let after = try XCTUnwrap((zoom.value as? String).flatMap(Double.init))
        XCTAssertEqual(after / before, 2, accuracy: 0.001, "A step doubles the size: \(before) to \(after)")
        // The steps after it end at the maximum zoom, where the button
        // turns off.
        XCTAssertTrue(app.zoomInToClosest(), "Zoom in must reach the maximum zoom")
        let closest = try XCTUnwrap(app.cameraZoom)
        XCTAssertEqual(closest, 64.0 / 1_024, accuracy: 1e-9, "64 points per 16 m is the maximum zoom")
        XCTAssertTrue(zoomOut.isEnabled)
        zoomOut.tap()
        XCTAssertTrue(zoomIn.isEnabled)
    }

    /// TestFlight 56.1: the button to expand the map was tapped by mistake
    /// beside the building tools' Done, and buying a tile then looked like
    /// building. It is not shown while the tools are out; choosing a tile
    /// says so on the button; the pill buys in words, not with a build's ✓.
    func testTheMapExpansionIsNotMistakenForBuilding() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        app.bringStartButtonIntoView(newGame)
        newGame.tap()
        app.chooseBlankMap()
        let expansion = app.buttons["map.expansion"]
        XCTAssertTrue(expansion.appears(within: 30), "A blank map can be expanded")

        let buildEntry = app.buttons["dock.build"]
        XCTAssertTrue(buildEntry.appears(within: 10))
        buildEntry.tap()
        let network = app.buttons["tool.network"]
        XCTAssertTrue(network.appears(within: 10))
        network.waitUntilSettled()
        XCTAssertTrue(expansion.disappears(within: 5), "No Expand the Map beside the building tools")
        let done = app.buttons["tool.select"]
        XCTAssertTrue(done.appears(within: 5))
        done.tap()
        XCTAssertTrue(expansion.appears(within: 5), "Back once the tools are put away")

        expansion.tap()
        XCTAssertEqual(expansion.label, "Stop expanding the map")
        // The tile below the one owned: on a phone
        // on its side the expansion's pill (with its Done) stood over it
        // since the tools became a column (#626; main bf12187's full lane,
        // run 38641908091, tapped Done at (437, 301)). The camera now
        // shows the tiles for sale above the pill (the PR #627–#646
        // review), so a tap there chooses the tile.
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        let tiles = app.descendants(matching: .any)["map.expansion.tiles"].firstMatch
        XCTAssertTrue(tiles.appears(within: 10))
        let centres = ((tiles.value as? String) ?? "").split(separator: ";").compactMap { pair -> CGPoint? in
            let xy = pair.split(separator: ",").compactMap { Double($0) }
            return xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil
        }
        XCTAssertFalse(centres.isEmpty, "Tiles for sale: \(String(describing: tiles.value))")
        // The lowest; in a row of several, the middle one (the land's
        // column). Run 38672710744: one tile below, at (437, 281).
        let bottom = try XCTUnwrap(centres.map(\.y).max())
        let row = centres.filter { abs($0.y - bottom) < 1 }.sorted { $0.x < $1.x }
        let below = row[row.count / 2]
        let origin = map.frame.origin
        let target = CGPoint(x: origin.x + below.x, y: origin.y + below.y)
        XCTAssertFalse(expansion.frame.contains(target), "The tile below the land is under the pill: \(target), \(expansion.frame)")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: target.x, dy: target.y)).tap()
        let buy = app.buttons["map.expansion.buy"]
        XCTAssertTrue(buy.appears(within: 5), "A pill to buy the tile chosen")
        XCTAssertTrue(buy.label.hasPrefix("Buy tile, NT$"), "The pill says what it buys: \(buy.label)")
        XCTAssertFalse(app.buttons["map.build.confirm"].exists, "Not a build's ✓")

        expansion.tap()
        XCTAssertTrue(buy.disappears(within: 5), "Done leaves the expansion")
        XCTAssertEqual(expansion.label, "Expand the map")
    }

    func testRotationKeepsTheCameraZoom() {
        continueAfterFailure = false
        // Decision 106: a phone plays on its side, so it turns from one
        // side to the other.
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer {
            XCUIDevice.shared.orientation = .landscapeLeft
            app.terminate()
        }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        newGame.tap()
        app.chooseBlankMap()
        let zoomIn = app.buttons["Zoom in"]
        XCTAssertTrue(zoomIn.appears(within: 10))
        // The blank map opens several steps out (Mac playtest A9).
        XCTAssertTrue(app.zoomInToClosest(), "Zoom in must reach the camera's closest zoom")

        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertFalse(zoomIn.isEnabled, "Changing the layout must keep the camera's maximum zoom")
        // Waiting for the app to idle does not wait for the turn: a tap
        // found 0.5 s after it took the button's place in the turning
        // window, landed on the map beside the overview, which moved the
        // camera and left the zoom alone (the branch run of PR #326; the
        // passing runs tapped a second after the turn). Tap once the
        // button stays put.
        let zoomOut = app.buttons["Zoom out"]
        zoomOut.waitUntilSettled()
        zoomOut.tap()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: zoomIn)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed, "Zoom out did not leave room to zoom in")
    }

    /// TestFlight 59.1: building on a phone on its side opens and folds the
    /// details card again and again (the tool, a start tapped, Clear, done);
    /// each change zoomed the map out to the whole selected line. Building
    /// leaves the camera where the player zoomed it.
    func testBuildingKeepsTheCameraZoom() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        newGame.tap()
        app.chooseBlankMap()
        let zoomIn = app.buttons["Zoom in"]
        XCTAssertTrue(zoomIn.appears(within: 10))
        // A slow Simulator can lose a tap (main 81f3d4f's full lane): each
        // step the camera did not take is tapped once more. The blank map
        // opens several steps out (Mac playtest A9).
        XCTAssertTrue(app.zoomInToClosest(), "Zoom in must reach the camera's closest zoom")
        let zoom = app.descendants(matching: .any)["map.camera"].firstMatch
        XCTAssertTrue(zoom.appears(within: 5))
        let zoomed = zoom.value as? String
        XCTAssertNotNil(zoomed)
        // The card moves in and out with a transition: read the zoom once
        // it has had time to move the camera, as the bug did at once.
        func keepsZoom(_ step: String) {
            let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", zoomed ?? ""), object: zoom)
            XCTAssertNotEqual(XCTWaiter().wait(for: [moved], timeout: 2), .completed,
                              "\(step) must keep the camera's zoom; was \(zoomed ?? "nil"), now \(String(describing: zoom.value))")
        }

        let buildEntry = app.buttons["dock.build"]
        XCTAssertTrue(buildEntry.appears(within: 10))
        buildEntry.tap()
        let network = app.buttons["tool.network"]
        XCTAssertTrue(network.appears(within: 10))
        network.waitUntilSettled()
        keepsZoom("Opening the network tool")

        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        let hud = app.otherElements["map.constructionHUD"]
        // The banner saying the game paused takes the start's touch while
        // it shows (see testConstructionHUDAppearsDuringTrackPreview).
        app.waitForTheBannerToGo()
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.35)).tap()
        keepsZoom("Tapping a track start")
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        XCTAssertTrue(hud.appears(within: 5), "Two taps must preview a stretch")
        keepsZoom("Previewing a stretch")

        let cancel = app.buttons["map.build.cancel"]
        XCTAssertTrue(cancel.appears(within: 5))
        cancel.tap()
        XCTAssertTrue(hud.disappears(within: 5))
        keepsZoom("Clearing the stretch")

        buildEntry.waitUntilSettled()
        buildEntry.tap()
        XCTAssertTrue(network.disappears(within: 5), "Build pressed again must close the tools")
        keepsZoom("Closing the tools")
    }

    func testMapLayersSheetTogglesAndDismisses() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")

        // The status pill lays itself out again just after the demo opens,
        // and a tap found before then lands where the pause button was: on
        // the map, leaving the clock running (main 7eb3892's full lane, run
        // 38599636375: found at (555, 35), drawn at (425, 44)). Wait until
        // it stays put, and tap again while the game has not paused.
        let pause = app.buttons["Pause"].firstMatch
        let resume = app.buttons["Resume"].firstMatch
        XCTAssertTrue(pause.appears(within: 10))
        pause.waitUntilSettled()
        pause.tap()
        if !resume.appears(within: 5) {
            pause.waitUntilSettled()
            pause.tap()
        }
        XCTAssertTrue(resume.appears(within: 5), "Pause must pause the game")

        // The layer strip's More opens the list (decision 226, 2026-10-15:
        // the round layers button only while the strip does not show).
        let layersButton = app.buttons["map.quickLayer.more"]
        XCTAssertTrue(layersButton.appears(within: 10), "The layer strip's More must be visible over the map")
        layersButton.tap()

        let stationNamesToggle = app.switches["layer.stationNames"]
        XCTAssertTrue(stationNamesToggle.appears(within: 5), "Station names toggle must exist in MapLayerSheet")

        let waitingCountsToggle = app.switches["layer.waitingCounts"]
        XCTAssertTrue(waitingCountsToggle.appears(within: 5), "Waiting counts toggle must exist in MapLayerSheet")

        let catchmentRingsToggle = app.switches["layer.catchmentRings"]
        XCTAssertTrue(catchmentRingsToggle.appears(within: 5), "Catchment rings toggle must exist in MapLayerSheet")

        // Decision 310 added a row above, and on a phone the heatmap's
        // section now starts below the sheet's medium height, where the
        // form has not made it (main 1e23a2c, a166cbc, 308c019's full
        // lanes): scroll until the row lies wholly on screen.
        let heatmapRow = app.switches["layer.populationHeatmap"]
        XCTAssertTrue(app.dragUntilWhollyOnScreen(heatmapRow), "Population heatmap row must exist")
        // SwiftUI exposes a labelled wrapper and its actual UISwitch as
        // separate switches. Use the control's activation point; tapping
        // the wrapper or coordinates in its frame can leave it unchanged.
        let heatmapToggle = heatmapRow.switches.firstMatch
        XCTAssertTrue(heatmapToggle.appears(within: 5), "Population heatmap control must exist")
        XCTAssertTrue(heatmapToggle.isEnabled, "The implemented population overlay must be available")
        // The sheet may still be presenting when the switch first exists,
        // and a tap then can be lost (the value stays "0"): wait until it
        // can be hit, and tap again while it is still off.
        for _ in 0..<3 where heatmapToggle.value as? String != "1" {
            let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: heatmapToggle)
            _ = XCTWaiter.wait(for: [hittable], timeout: 5)
            heatmapToggle.tap()
            let switched = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: heatmapToggle)
            _ = XCTWaiter.wait(for: [switched], timeout: 3)
        }
        XCTAssertEqual(heatmapToggle.value as? String, "1", "Population heatmap must be on before dismissing")

        let doneButton = app.buttons["layer.done"]
        XCTAssertTrue(doneButton.appears(within: 5))
        doneButton.tap()

        // The layers button exists under the sheet too: what shows the
        // sheet closed is its Done button gone. With the heatmap just
        // drawn the app can be slow: one query took 30 s there and the
        // sheet was still up 5 s after Done (PR run 38064937060 on
        // 1ee3676, which touched no map or layer code). Allow it longer,
        // and tap Done again only if it is still there to tap.
        if !doneButton.disappears(within: 15), doneButton.isHittable {
            doneButton.tap()
        }
        XCTAssertTrue(doneButton.disappears(within: 15), "Map must be restored after dismissing sheet")
        let legend = app.descendants(matching: .any)["map.populationLegend"].firstMatch
        XCTAssertTrue(legend.appears(within: 5))
        let value = legend.value as? String ?? ""
        // The reference's 1 km grid legend: a gradient from 0 to 10000+.
        for end in ["0", "10000+"] {
            XCTAssertTrue(value.contains(end), "Legend must expose the gradient's end \(end); value: \(value)")
        }
        app.buttons["Close population legend"].tap()
        // The legend leaves with a transition (glass on iOS 26), which the
        // idle wait does not always cover: wait for it to go.
        XCTAssertTrue(legend.disappears(within: 5), "Closing the legend must remove it")
    }

    /// Phase 6d (ARCHITECTURE decision 76): the land value layer shows its
    /// legend, and a tapped cell its tooltip. Full lane only.
    func testLandValueLayerShowsItsLegendAndATappedCellsTooltip() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        newGame.tap()
        app.chooseBlankMap()

        let pause = app.buttons["Pause"].firstMatch
        XCTAssertTrue(pause.appears(within: 10))
        pause.tap()

        let layersButton = app.buttons["map.quickLayer.more"]
        XCTAssertTrue(layersButton.appears(within: 10))
        layersButton.tap()

        let row = app.switches["layer.landValue"]
        // The city's section is below the others: grow the sheet and
        // scroll until the row lies wholly on screen. A `swipeUp()` could
        // fling it to the screen's bottom edge, "hittable" but not tapped
        // (as LineRoutePreferenceUITests' row on main a383f27).
        XCTAssertTrue(app.dragUntilWhollyOnScreen(row), "The land value row must come into view")
        let toggle = row.switches.firstMatch
        XCTAssertTrue(toggle.appears(within: 5))
        for _ in 0..<3 where toggle.value as? String != "1" {
            let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: toggle)
            _ = XCTWaiter.wait(for: [hittable], timeout: 5)
            toggle.tap()
            let switched = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: toggle)
            _ = XCTWaiter.wait(for: [switched], timeout: 3)
        }
        XCTAssertEqual(toggle.value as? String, "1", "The land value layer must be on before dismissing")
        app.buttons["layer.done"].tap()

        let legend = app.descendants(matching: .any)["map.landValueLegend"].firstMatch
        XCTAssertTrue(legend.appears(within: 5), "The land value legend must show")

        // The new game opens on its first town, in the middle of the map.
        // On a phone the legend covers much of the map's trailing half,
        // and takes a tap there: tap the map halfway to the legend.
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        let panel = app.descendants(matching: .any)["map.populationLegend"].firstMatch
        let clear = max(24, ((panel.exists ? panel : legend).frame.minX - map.frame.minX) / 2)
        map.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: clear, dy: map.frame.height * 0.45)).tap()
        let tooltip = app.descendants(matching: .any)["map.cityTooltip"].firstMatch
        XCTAssertTrue(tooltip.appears(within: 5), "A tapped cell must show its tooltip")
        XCTAssertTrue((tooltip.label).contains("Land value"), "The tooltip must say the land value; label: \(tooltip.label)")
    }

    func testConstructionHUDAppearsDuringTrackPreview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        newGame.tap()
        app.chooseBlankMap()

        // Decision 114: Build opens the tools, starting with the network.
        let buildEntry = app.buttons["dock.build"]
        XCTAssertTrue(buildEntry.appears(within: 10))
        buildEntry.tap()
        let network = app.buttons["tool.network"]
        XCTAssertTrue(network.appears(within: 10))
        // The tools slide in from the side: a point read mid-slide falls on
        // the map, which under the network tool chooses a track start (as
        // #326 found for the train tool).
        network.waitUntilSettled()
        network.tap()

        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))

        let hud = app.otherElements["map.constructionHUD"]
        XCTAssertFalse(hud.exists, "HUD must not exist before track is previewed")

        // Tap start anchor and end anchor to trigger track preview, in the
        // map's leading half: the details card floats over its trailing
        // side while a tool is chosen (decision 106).
        // The details card slides in when the tool is chosen: on the iOS
        // 27.2 Simulator two touches 0.6 s after Network reached the app
        // and picked no track start (pull request #2480, full lane: the
        // card still asked where the track starts). They wait for the card
        // to rest.
        // Choosing Network pauses the running game and says so in a banner
        // across the top of the map for 4 s; on a phone on its side it
        // reaches 0.35 of the map's height, so a start touched there in
        // those seconds landed on the banner and was lost, and the end
        // became the start: 3 of the 4 full lanes from 2026-11-23
        // (559162f, 2816b43, 0ecdedc; the screen recording of this
        // branch's run 45442778222 shows it). The touches wait for it to go.
        app.waitForTheBannerToGo()
        let card = app.descendants(matching: .any)["details.card"].firstMatch
        if card.exists { card.waitUntilStill() }
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.35)).tap()
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        if !hud.appears(within: 5) {
            app.logTree("no construction HUD after the first two touches")
            // A third point, not the start again, which would forget it:
            // with either touch lost, the start and this make a stretch.
            map.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
        }

        if !hud.appears(within: 5) { app.logTree("no construction HUD") }
        XCTAssertTrue(hud.exists, "MapConstructionHUD must appear when preview is active")

        // Cancelling construction removes preview and HUD: the map's ✕
        // beside the track, which a phone shows with the details card
        // folded (decision 136), as the card's Clear does.
        let cancel = app.buttons["map.build.cancel"]
        XCTAssertTrue(cancel.appears(within: 5))
        cancel.tap()

        // It leaves with a transition (move and fade, 0.2 s), which the
        // idle wait does not always cover, as the legend's (#198).
        XCTAssertTrue(hud.disappears(within: 5), "MapConstructionHUD must disappear when preview is cleared")
    }

    /// TestFlight 54.1: the track options are switches that say whether
    /// they are on (decision 107, later). Snapping starts on, and a tap
    /// turns it off.
    func testTheTrackOptionsShowWhetherTheyAreOn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        newGame.tap()
        app.chooseBlankMap()
        let buildEntry = app.buttons["dock.build"]
        XCTAssertTrue(buildEntry.appears(within: 10))
        buildEntry.tap()
        let network = app.buttons["tool.network"]
        XCTAssertTrue(network.appears(within: 10))
        network.waitUntilSettled()
        network.tap()

        // NETWORK-PANEL-SIMPLE: among the folded options, first. A toggle
        // with its own style: a toggle (value 1 or 0) or a selected
        // button, as the system reads it.
        let more = app.descendants(matching: .any)["network.advanced"].firstMatch
        XCTAssertTrue(more.appears(within: 10))
        XCTAssertTrue(more.becomesHittable(within: 5))
        more.tap()
        let snap = app.descendants(matching: .any)["network.snap"].firstMatch
        XCTAssertTrue(snap.appears(within: 10))
        // The options open below the fold of the details card, which
        // scrolls on its own: a swipe up from the middle of the screen
        // began on the zoom buttons, never moved the card, and twice opened
        // the weather forecast instead (main 1678c8a's full lane, run
        // 38812528962: the switch stayed out of reach). The drag is made
        // on the card itself, down its leading margin beside the rows: its
        // scroll view is not exposed as one (a lookup of details.scroll.*
        // found nothing in PR #686's run 38820870840), the card is.
        let card = app.descendants(matching: .any)["details.card"].firstMatch
        XCTAssertTrue(card.appears(within: 5), "No details card")
        // Decision 588: where only the card's foot stays put, the drags go
        // in what scrolls above it (`details.scroll.foot`, found as a
        // scroll view in those runs' snapshots): a drag that begins on the
        // foot moves nothing (main 72f8b469's and 240daaf8's full lanes).
        // Before, the whole card scrolled there, and a drag anywhere on it
        // moved it.
        // NETWORK-PANEL-SIMPLE folded the switch away, below More options,
        // and the card there pins its head and foot and scrolls only the
        // options between (`details.scroll.middle`): with the whole card as
        // the place to drag, every drag began on Build Track, which never
        // moves (main 415a771b's and f1da01c's full lanes, runs 45737940783
        // and 45805119006).
        let scrolled = ["details.scroll.foot", "details.scroll.middle"].lazy
            .map { app.scrollViews[$0].firstMatch }
            .first { $0.exists }
        XCTAssertTrue(app.dragUntilWhollyOnScreen(snap, in: scrolled ?? card), "Snap to track never came into reach")
        func isOn() -> Bool { snap.isSelected || (snap.value as? String) == "1" }
        XCTAssertTrue(isOn(), "Snapping starts on, and says so; value: \(String(describing: snap.value))")
        snap.tap()
        for _ in 0..<10 where isOn() { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
        XCTAssertFalse(isOn(), "A tap turns snapping off, and says so; value: \(String(describing: snap.value))")
    }

    /// TestFlight 54.1: the news log is the bell's alone (decision 175,
    /// later). Tapping the station master, talking or not, never opens it.
    func testTheStationMasterDoesNotOpenTheNewsLog() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-demo-layout", "-ui-testing-paused",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 10))
        let stationMaster = app.buttons["stationMaster"]
        XCTAssertTrue(stationMaster.appears(within: 10))
        let news = app.navigationBars["News"].firstMatch
        for _ in 0..<3 {
            stationMaster.tap()
            XCTAssertFalse(news.appears(within: 2), "Only the bell opens the news log")
        }
    }

    /// A panel beside the map (Lines) takes the details card's place: the
    /// dock's toggle for the card has nothing to change then, and on a
    /// phone the panel's edge lay over the station master beside the dock
    /// (bug hunt 3, domain D).
    func testASidePanelLeavesNoDeadToggleAndCoversNoStationMaster() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-demo-layout", "-ui-testing-paused",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 10))
        let toggle = app.buttons["controls.toggle"]
        let stationMaster = app.buttons["stationMaster"]
        XCTAssertTrue(toggle.appears(within: 10))
        XCTAssertTrue(stationMaster.appears(within: 10))
        XCTAssertTrue(toggle.isEnabled)
        let cardBefore = toggle.label

        let lines = app.buttons["entry.lines"]
        lines.waitUntilSettled()
        lines.tap()
        let bar = app.navigationBars["Lines"].firstMatch
        XCTAssertTrue(bar.appears(within: 10), "The lines panel opens")
        bar.waitUntilSettled()
        XCTAssertFalse(toggle.isEnabled, "With a panel beside the map the details card's toggle has nothing to change")
        // A tap then used to change only what showed after the panel closed.
        toggle.tap()
        if stationMaster.exists {
            XCTAssertTrue(stationMaster.becomesHittable(),
                          "The station master \(stationMaster.frame) shows only where the panel \(bar.frame) leaves it room")
            XCTAssertLessThanOrEqual(stationMaster.frame.maxX, bar.frame.minX,
                                     "The station master \(stationMaster.frame) must not lie under the panel \(bar.frame)")
        }

        bar.buttons["Done"].tap()
        XCTAssertTrue(bar.disappears(within: 10), "The lines panel closes")
        XCTAssertTrue(stationMaster.appears(within: 10))
        XCTAssertTrue(toggle.isEnabled)
        XCTAssertEqual(toggle.label, cardBefore, "Closing the panel must leave the details card as it was")
    }

    /// The details card keeps its status at its head and its action
    /// button at its foot, and scrolls only the options between: in a
    /// phone's card held on its side, the platform mode's options pushed
    /// Add Platform below the card's edge, and scrolling to it took the
    /// status, with its grade warning, away (TestFlight 54.1).
    func testPlatformModeKeepsItsStatusAndActionInTheCard() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        newGame.tap()
        app.chooseBlankMap()
        let buildEntry = app.buttons["dock.build"]
        XCTAssertTrue(buildEntry.appears(within: 10))
        buildEntry.tap()
        let network = app.buttons["tool.network"]
        network.waitUntilSettled()
        network.tap()
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))

        // A stretch of track in the map's leading half, clear of the card
        // (decision 106); a phone folds the card while drawing and builds
        // with the map's ✓ (decision 136).
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4)).tap()
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        let confirm = app.buttons["map.build.confirm"]
        let buildTrack = app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Build Track'")).firstMatch
        let build = confirm.appears(within: 5) ? confirm : buildTrack
        XCTAssertTrue(build.appears(within: 5))
        build.tap()

        let platform = app.networkModeInTheCard("Station")
        platform.waitUntilSettled()
        platform.tap()

        // Before a track is picked, what to tap stands among the station's
        // options, not in the card's pinned head (report of 2026-12-03).
        XCTAssertTrue(app.descendants(matching: .any)["network.stationHint"].firstMatch.appears(within: 5))
        let status = app.descendants(matching: .any)["inspector.status"].firstMatch
        // An expectation is waited on once: a new one for each wait.
        func placed() -> Bool {
            let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "m platform here"), object: status)
            return XCTWaiter().wait(for: [expectation], timeout: 5) == .completed
        }
        let mid = map.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.4))
        mid.tap()
        // Asked once after each tap: a second wait on a status already
        // seen placed failed when one lookup of it took four seconds of
        // its five (full lane run 38362099969, the status then reading
        // "… units along").
        var isPlaced = placed()
        if !isPlaced {
            mid.tap()
            isPlaced = placed()
        }
        XCTAssertTrue(isPlaced, "A tap on the track must place a platform; status: \(status.label)")

        let card = app.descendants(matching: .any)["details.card"].firstMatch
        XCTAssertTrue(card.appears(within: 5))
        card.waitUntilStill()
        let action = app.buttons["panel.action"]
        XCTAssertTrue(action.appears(within: 5))
        XCTAssertTrue(action.becomesHittable(), "Add Platform \(action.frame) must be in reach without scrolling the card \(card.frame)")
        assertWhollyInside(status, card, "before scrolling")
        assertWhollyInside(action, card, "before scrolling")

        // Scrolling the options leaves the status and the button in place;
        // the status only where the card pins its head (decision 588).
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            .press(forDuration: 0.1, thenDragTo: card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
        if pinsItsHead(app) { assertWhollyInside(status, card, "after scrolling the options") }
        XCTAssertTrue(action.becomesHittable(), "Add Platform must stay in reach after scrolling the options")
    }

    /// The train tool's card keeps its head (the selection) whole while
    /// its options scroll: an iPad's train tool card showed only the lower
    /// half of its head (TestFlight 54.1).
    func testTrainToolCardKeepsItsHead() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-demo-layout", "-ui-testing-paused",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 10))
        app.buttons["dock.build"].tap()
        let trainTool = app.buttons["tool.train"]
        trainTool.waitUntilSettled()
        trainTool.tap()

        let card = app.descendants(matching: .any)["details.card"].firstMatch
        XCTAssertTrue(card.appears(within: 5))
        card.waitUntilStill()
        let status = app.descendants(matching: .any)["inspector.status"].firstMatch
        XCTAssertTrue(status.appears(within: 5))
        assertWhollyInside(status, card, "when the train tool opens")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            .press(forDuration: 0.1, thenDragTo: card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        if pinsItsHead(app) { assertWhollyInside(status, card, "after scrolling the options") }
    }

    /// The status pill's pause button, news bell and game menu are drawn
    /// 32 to 40 points tall but touched over 44 by 44 (PR #440, found and
    /// not fixed): each is tapped beyond its drawn edge, between it and the
    /// pill's edge, where a tap used to miss it. From the touched element's
    /// centre, so the test does not depend on the frame XCTest reports.
    /// Full lane only (not in the pull request gate).
    /// TestFlight 59.1: on a phone held sideways the layer's legend starts
    /// folded to its title and colour bar; the title opens it with its
    /// opacity and timeline, and it stays as the player left it.
    func testTheLegendFoldsOnAPhoneOnItsSide() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "a phone's short screen")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-demo-layout", "-map-layer", "travel", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let legend = app.descendants(matching: .any)["map.populationLegend"].firstMatch
        XCTAssertTrue(legend.appears(within: 15), "The travel layer's legend must show")
        let fold = app.buttons["map.legend.fold"]
        let opacity = app.descendants(matching: .any)["map.popTravel.opacity"].firstMatch
        XCTAssertTrue(fold.appears(within: 5))
        XCTAssertFalse(opacity.exists, "Folded, the legend hides its opacity")
        XCTAssertTrue(fold.becomesHittable(within: 5))
        fold.tap()
        XCTAssertTrue(opacity.appears(within: 5), "Opened, the legend shows its opacity")
        XCTAssertTrue(app.descendants(matching: .any)["map.popTravel.hour"].firstMatch.exists, "and its timeline")
        fold.tap()
        XCTAssertTrue(opacity.disappears(within: 5), "Folded again")
    }

    /// TestFlight 83.1 (iPhone 17 on its side): the opened legend reached
    /// up behind the status bar and the row under it. Opened, it ends
    /// below them, and what does not fit scrolls. Full lane only (decision
    /// 199): its height is `HUDMarginsTests` on Linux.
    func testTheOpenedLegendStaysUnderTheStatusBarOnAPhoneOnItsSide() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "a phone's short screen")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        // The report's legend: where people are while building (potential
        // or coverage), whose open key, with its line and hours, is the
        // tallest; the travel layer's fitted on main too.
        app.launchArguments = ["-ui-testing", "-demo-layout", "-ui-testing-paused", "-show-building-layer", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 30), "The demo map opens")
        let build = app.buttons["dock.build"]
        XCTAssertTrue(build.appears(within: 10))
        build.tap()
        let network = app.buttons["tool.network"]
        XCTAssertTrue(network.appears(within: 5))
        network.waitUntilSettled()
        if !network.isSelected { network.tap() }
        let legend = app.descendants(matching: .any)["map.populationLegend"].firstMatch
        XCTAssertTrue(legend.appears(within: 30), "Where people are shows as building begins")
        let line = app.descendants(matching: .any)["map.potentialLine"].firstMatch
        let fold = app.buttons["map.legend.fold"]
        if !line.exists {
            XCTAssertTrue(fold.becomesHittable(within: 5))
            fold.tap()
        }
        XCTAssertTrue(line.appears(within: 5), "Opened, the legend says what its colours mean")
        legend.waitUntilSettled()
        let menu = app.buttons["hud.menu"]
        XCTAssertTrue(menu.appears(within: 5))
        var above = [menu.frame]
        for element in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "map.quickLayer.")).allElementsBoundByIndex {
            above.append(element.frame)
        }
        let chip = app.buttons["map.nextStep"]
        if chip.exists { above.append(chip.frame) }
        for frame in above where frame.maxX > legend.frame.minX {
            XCTAssertGreaterThanOrEqual(legend.frame.minY, frame.maxY, "The legend \(legend.frame) must start under \(frame)")
        }
        XCTAssertTrue(fold.isHittable, "The legend's title must be reached")
        fold.tap()
    }

    func testTheStatusPillsButtonsAreTouchedBeyondTheirIcons() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-demo-layout", "-ui-testing-paused",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 10))
        func tap(_ element: XCUIElement, below dy: CGFloat) {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .withOffset(CGVector(dx: 0, dy: dy))
                .tap()
        }

        // The pause button, 40 points tall with its padding: 21 from its
        // centre, below and then above it.
        let resume = app.buttons["Resume"].firstMatch
        XCTAssertTrue(resume.appears(within: 10), "The demo opens paused")
        resume.waitUntilSettled()
        tap(resume, below: 21)
        let pause = app.buttons["Pause"].firstMatch
        XCTAssertTrue(pause.appears(within: 5), "A tap 1 point below the drawn pause button resumes the game")
        // Tried twice, like the network tool's taps: this one, about a
        // second after the game resumed and some 12 points from the top of
        // a phone on its side, left the game running twice in the full
        // lane (runs 38430642081 and 38479608720; that run's recording shows
        // the button in place at the tap). A second tap comes only after
        // five seconds without a pause, so it cannot undo a slow first one.
        pause.waitUntilSettled()
        tap(pause, below: -21)
        if !resume.appears(within: 5) { tap(pause, below: -21) }
        XCTAssertTrue(resume.appears(within: 5), "A tap 1 point above the drawn pause button pauses the game")

        // The bell, 32 points tall: 20 below its centre.
        let bell = app.buttons["hud.news"]
        XCTAssertTrue(bell.appears(within: 5))
        bell.waitUntilSettled()
        tap(bell, below: 20)
        let news = app.navigationBars["News"]
        XCTAssertTrue(news.appears(within: 5), "A tap 4 points below the drawn bell opens the news")
        // Done is touched once the sheet has come to rest, and again if the
        // sheet stays: on main 6ff5ffe (run 40866617267) Done was touched
        // as the sheet slid up and the app's trace shows the touch on it
        // cancelled 182 ms later, so the news never closed. Only Done is
        // retried; the touches beside the icons this test is about are not.
        let done = app.buttons["news.done"]
        done.waitUntilSettled()
        done.tap()
        if !news.disappears(within: 5), done.exists { done.tap() }
        XCTAssertTrue(news.disappears(within: 5), "Done closes the news")

        // The menu, 32 points tall: 20 above its centre.
        let menu = app.buttons["hud.menu"]
        XCTAssertTrue(menu.appears(within: 5))
        menu.waitUntilSettled()
        tap(menu, below: -20)
        XCTAssertTrue(app.buttons["menu.backToStart"].appears(within: 5), "A tap 4 points above the drawn menu button opens the game menu")
    }

    /// The details card keeps one layout for one subject while the clock
    /// runs. A train's summary at the card's head takes a line more when it
    /// stops ("Stopped at …") than when it runs; near the card's height that
    /// switched the card between its two layouts (the head and foot pinned,
    /// or the whole card scrolling), which put its options back at their
    /// top and closed an open menu (TestFlight 56.1). On a phone on its
    /// side at the demo's 600 times real time the demo's trains stop and
    /// start several times a minute.
    func testTheTrainToolCardKeepsItsLayoutWhileTheTrainStopsAndStarts() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        // At 06:30, its trains running: opened at midnight, Train 1 set off
        // only some 36 seconds into the test, of the 60 it watches for.
        app.launchArguments = ["-ui-testing", "-demo-layout", "-demo-at", "06:30", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        // The demo runs on to 06:30 before the map opens.
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 60))
        XCTAssertTrue(app.buttons["Pause"].appears(within: 10), "The clock must run")
        app.buttons["dock.build"].tap()
        let trainTool = app.buttons["tool.train"]
        trainTool.waitUntilSettled()
        trainTool.tap()
        // Follow Train 1, so that it stays under the map's middle, and tap
        // it there: the card's head shows its summary.
        let fleet = app.buttons["train.fleetOverview"]
        XCTAssertTrue(fleet.appears(within: 15))
        if !fleet.becomesHittable(within: 1) { app.swipeUp() }
        fleet.tap()
        // The demo's tree is large and its clock runs: the list can take
        // longer than a paused demo's (run 38332921819).
        let fleetFollow = app.buttons["fleet.follow.Train 1"]
        XCTAssertTrue(fleetFollow.appears(within: 20), "The fleet list must offer to follow Train 1")
        for _ in 0..<3 where !fleetFollow.becomesHittable(within: 1) { app.swipeUp() }
        fleetFollow.tap()
        XCTAssertTrue(app.buttons["train.unfollow"].appears(within: 15))
        let map = app.descendants(matching: .any)["map"].firstMatch
        let status = app.descendants(matching: .any)["inspector.status"].firstMatch
        XCTAssertTrue(status.appears(within: 5))
        for _ in 0..<5 where !status.label.contains("Train 1") {
            map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(status.label.contains("Train 1"), "The tap must pick Train 1: \(status.label)")
        let card = app.descendants(matching: .any)["details.card"].firstMatch
        XCTAssertTrue(card.appears(within: 5))

        // The layout and the head's summary, a few times a second.
        // A snapshot that finds neither layout's mark keeps the marks it did
        // find, for the failure message.
        var layouts: [String: Int] = [:]
        var summaries = Set<String>()
        var samples: [String] = []
        // Until the train has been seen stopped and running three times
        // each: a snapshot of the demo's card takes a second or two, and in
        // one run 20 seconds held no stop (run 38332921819, the demo opened
        // at midnight then).
        var stopped = 0, running = 0
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline, stopped < 3 || running < 3 {
            guard let snapshot = try? card.snapshot() else {
                Thread.sleep(forTimeInterval: 0.1)
                continue
            }
            var layout = "none", summary = "", marks: [String] = []
            var queue = [snapshot]
            while let next = queue.popLast() {
                if next.identifier.hasPrefix("details.scroll.") { layout = next.identifier }
                if next.identifier == "inspector.status" { summary = next.label }
                if !next.identifier.isEmpty { marks.append(next.identifier) }
                queue.append(contentsOf: next.children)
            }
            // In the whole layout the card's only child is its ScrollView,
            // and the card's own identifier ("details.card") takes the place
            // of "details.scroll.whole": the element found is the scroll view
            // itself (main 45fcde4's full lane, run 38933058668: all 24
            // snapshots of type 46, scrollView). The layout is then the
            // card's type; what it holds (the "On time" capsule's checkmark,
            // the stop button) comes and goes with the train, and is kept
            // for the failure message only.
            if layout == "none" {
                layout = snapshot.elementType == .scrollView ? "details.card(scrollView)" : "none(\(snapshot.elementType.rawValue))"
            }
            layouts[layout, default: 0] += 1
            let kind = summary.contains("Stopped at") ? "stopped" : summary.contains("running") ? "running" : "other"
            if kind == "stopped" { stopped += 1 }
            if kind == "running" { running += 1 }
            samples.append("\(layout.prefix(24))/\(kind)/\(Int(snapshot.frame.height))/\(marks.prefix(4).joined(separator: ","))")
            summaries.insert(summary.replacingOccurrences(of: "[0-9]+", with: "#", options: .regularExpression))
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTAssertTrue(app.buttons["Pause"].exists, "The clock must keep running")
        XCTAssertTrue(summaries.contains { $0.contains("Stopped at") } && summaries.contains { !$0.contains("Stopped at") },
                      "The train must both stop and run while watched: \(summaries)")
        XCTAssertEqual(layouts.count, 1, "The card switched layouts while its train stopped and started: \(layouts); summaries: \(summaries); samples: \(samples)")
    }

    /// Whether the details card keeps its head put while the options
    /// scroll. Decision 588: where the head leaves the options too little
    /// room (a phone on its side), only the foot stays put
    /// (`details.scroll.foot`) and the head scrolls away with the options,
    /// as it should: the status 287 pt above the card after a drag (main
    /// 72f8b469's and 240daaf8's full lanes, runs 41935318468 and
    /// 41959689553) is that layout, not TestFlight 54.1's half-cut head.
    private func pinsItsHead(_ app: XCUIApplication) -> Bool {
        !app.scrollViews["details.scroll.foot"].firstMatch.exists
    }

    /// Waits until `element` is in the same place twice in a row, a
    /// quarter of a second apart: the card slides in, and grows as its
    /// content arrives. Unlike ``XCUIElement/waitUntilSettled(timeout:)``
    /// it asks nothing of hit testing, which a card is not made for.

    private func assertWhollyInside(_ element: XCUIElement, _ card: XCUIElement, _ when: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        // Half a point either way for rounding.
        XCTAssertTrue(card.frame.insetBy(dx: -0.5, dy: -0.5).contains(element.frame),
                      "\(element.identifier) \(element.frame) must lie wholly in the details card \(card.frame) \(when)",
                      file: file, line: line)
    }

    /// Decision 221: the line panel lists a line's depots with a tick
    /// each, within reach of a finger, and a tap ticks or unticks one. The
    /// depots scene (`ScreenshotScene.depots`) is the demo map with two
    /// depots, Line 1 at the west one. Full lane only (decision 199): what
    /// the list holds and what a tap does is `DepotToolsTests` on Linux.
    func testTheLinePanelTicksALinesDepot() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-screenshot-scene", "depots", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 60), "The scene opens")

        let lines = app.buttons["entry.lines"]
        XCTAssertTrue(lines.appears(within: 10))
        lines.waitUntilSettled()
        lines.tap()
        let lists = app.navigationBars["Lines"].firstMatch
        XCTAssertTrue(lists.appears(within: 10), "The lines panel opens")
        lists.waitUntilSettled()
        // Decision 481: line 1's own page, with its own list.
        app.openLinePage(1)
        // Decision 779: the depots are on the Trains page, beside the trains.
        let list = app.showLinePage("Trains", "列車", trailing: true)
        // The list runs on under the bar (#659): a row counts as in reach only below it.
        let bar = app.navigationBars.firstMatch

        let depots = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "line.depot."))
        let depot = depots.firstMatch
        XCTAssertTrue(app.dragUntilWhollyOnScreen(depot, in: list, below: bar.frame.maxY), "The line's depots must come into reach")
        XCTAssertTrue(depot.becomesHittable(within: 10))
        XCTAssertEqual(depots.count, 2, "Both depots are listed")
        let ticked = depot.isSelected
        depot.tap()
        let flipped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == %@", NSNumber(value: !ticked)), object: depot)
        XCTAssertEqual(XCTWaiter.wait(for: [flipped], timeout: 10), .completed, "A tap must \(ticked ? "untick" : "tick") the depot")
    }

    /// Decision 214: the network tool's fifth mode, Depot, shows how many
    /// sidings to lay, within reach of a finger on a phone. Full lane only
    /// (decision 199): the tool's logic is `DepotToolsTests` on Linux.
    func testTheDepotModeOffersItsSidings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        app.bringStartButtonIntoView(newGame)
        newGame.tap()
        app.chooseBlankMap()
        let buildEntry = app.buttons["dock.build"]
        XCTAssertTrue(buildEntry.appears(within: 10))
        buildEntry.tap()
        let network = app.buttons["tool.network"]
        XCTAssertTrue(network.appears(within: 10))
        network.waitUntilSettled()
        network.tap()
        let depot = app.networkMode("Depot")
        XCTAssertTrue(depot.appears(within: 10))
        XCTAssertTrue(depot.becomesHittable(within: 10))
        depot.tap()
        let sidings = app.descendants(matching: .any)["network.depotSidings"].firstMatch
        XCTAssertTrue(sidings.appears(within: 10), "The number of sidings")
        XCTAssertTrue(sidings.becomesHittable(within: 10))
    }

    /// Decision 574's next step (the owner on 112.1: the mode row slid
    /// only now and then, and once the panel had been closed it stood at
    /// its start, the chosen Cable car half cut off): Cable car can be
    /// reached, and with the panel closed and opened again it is still
    /// chosen and in view, without sliding the row.
    func testTheChosenModeIsInViewWhenTheToolOpensAgain() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        app.bringStartButtonIntoView(newGame)
        newGame.tap()
        app.chooseBlankMap()
        func openNetwork() {
            let buildEntry = app.buttons["dock.build"]
            XCTAssertTrue(buildEntry.appears(within: 10))
            buildEntry.tap()
            let network = app.buttons["tool.network"]
            XCTAssertTrue(network.appears(within: 10))
            network.waitUntilSettled()
            if !network.isSelected { network.tap() }
        }
        openNetwork()
        let cable = app.networkMode("Cable car")
        XCTAssertTrue(cable.becomesHittable(within: 10), "Cable car can be reached")
        cable.tap()
        XCTAssertTrue(app.descendants(matching: .any)["network.cablewayAngle"].firstMatch.appears(within: 10), "The cable car's options")
        let done = app.buttons["tool.select"]
        XCTAssertTrue(done.becomesHittable(within: 10))
        done.tap()
        XCTAssertTrue(cable.disappears(within: 10), "The panel closes")
        openNetwork()
        // Not slid: the row itself brings the chosen mode into view.
        let chosen = app.networkModeElement("Cable car")
        XCTAssertTrue(chosen.appears(within: 10))
        XCTAssertTrue(chosen.becomesHittable(within: 10), "The chosen mode is in view when the panel opens again")
        XCTAssertTrue(chosen.isSelected, "Cable car is still chosen")
    }

    /// Decision 250 (a player's report): a sight tapped on the map opens the
    /// sights panel at its row, not at the top. Full lane only (decision
    /// 199): which row it opens at is `SightFocus` on Linux; this asks only
    /// whether the row is there to reach.
    func testASightTappedOnTheMapOpensItsRow() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // A random map's sights can all lie off the middle of the screen
        // through five steps out (main bc6611d's full lane, run 39680748935;
        // on Linux, seeds 36 and 43 of 60): seed 1 has one there by the
        // third step on a phone held either way.
        app.launchArguments = ["-ui-testing", "-ui-test-seed", "1", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        app.bringStartButtonIntoView(newGame)
        newGame.tap()
        app.chooseBlankMap()
        // A new blank map has three to five sights in each tile, anywhere
        // in it: the opening, framed on the towns, may show none (main
        // 878adaf's full lane, run 38878787559), so the map is drawn back
        // until one is marked.
        let marks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'map.sight.'"))
        let zoomOut = app.buttons["Zoom out"]
        XCTAssertTrue(zoomOut.appears(within: 30))
        for _ in 0..<5 where !marks.firstMatch.appears(within: 3) && zoomOut.isEnabled {
            zoomOut.tap()
        }
        XCTAssertTrue(marks.firstMatch.appears(within: 10), "No sight is marked on the map")
        let mark = marks.element(boundBy: marks.count - 1)
        let id = mark.identifier.replacingOccurrences(of: "map.sight.", with: "")
        XCTAssertTrue(mark.becomesHittable(within: 10))
        mark.tap()
        XCTAssertTrue(app.buttons["tourism.done"].appears(within: 10), "The sights did not open")
        // The row's name: its star, which carries the row's identifier too,
        // is hidden from VoiceOver and never hittable (PR #713's run).
        let row = app.staticTexts.matching(identifier: "tourism.row.\(id)").firstMatch
        XCTAssertTrue(row.appears(within: 10), "The sight's row is not in the panel")
        XCTAssertTrue(row.becomesHittable(within: 10), "The panel did not open at the sight's row")
    }

    /// Decision 269: the map tilts as it comes closer. Decision 313: a
    /// pinch on past the 2D map's closest zoom, let go, hands it over to
    /// the 3D map. Decision 1866: a pinch out to the end does not hand it
    /// back: the 3D map stays and lights the way to the network overview. In
    /// the full lane's build job (decision 754), not the pull request gate.
    func testPinchingCloseOpensTheThreeDMapAndPinchingOutStaysThere() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        // The train models made at launch and waited for on the 2D map, as
        // the other 3D tests do (FLANE5): since decision 546 the pinch that
        // rests near the 3D map starts them, and made over the open 3D map
        // they kept each look 7 to 15 s and the scene unbuilt, so both
        // pinches out came before there was a scene to pinch
        // (main 68a4cfc's full lane, run 41432636112; a48121b's, run
        // 41406244046).
        //
        // Launched as the other two 3D tests are, without
        // OS_ACTIVITY_DT_MODE=NO (FLAKY-1106): with it, the models took
        // 66 to 268 s in each of 13 full lanes on main (one past the 240 s
        // wait), the other two tests' 23 to 54 s; without it, 58 s and 48 s
        // (runs 42171303204 and 42173934715). Why is not known; the app
        // does not read the variable.
        app.launchArguments = ["-ui-testing", "-ui-test-3d-models-first", "-overview-cue-ms", "120000",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")
        app.waitForThreeDModels()
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 10))
        let close = app.buttons["map3D.close"]
        // Two pinches: the first may only bring the demo to the closest
        // zoom (a pinch is let go as it ends).
        map.pinch(withScale: 6, velocity: 3)
        if !close.appears(within: 5) { map.pinch(withScale: 6, velocity: 3) }
        XCTAssertTrue(close.appears(within: 20), "A pinch past the closest zoom, let go, hands the 2D map over to the 3D map")
        let view = app.descendants(matching: .any)["map3D.view"].firstMatch
        XCTAssertTrue(view.appears(within: 10))
        // Pinched out from the scene shown, not from its spinner.
        XCTAssertTrue(app.descendants(matching: .any)["map3D.loading"].firstMatch.disappears(within: 60), "The 3D scene is shown")
        let overview = app.buttons["networkOverview.open"]
        XCTAssertTrue(overview.appears(within: 20), "The small map's button of the whole network")
        XCTAssertFalse(overview.isSelected, "Not lit before the map is pinched out")
        // From some 300 m to the end, 12 km, in one pinch: a second one's
        // finger comes down on the small map, which moves down as the hint
        // goes, and takes the camera there instead.
        view.pinch(withScale: 0.02, velocity: -3)
        let lit = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: overview)
        _ = XCTWaiter().wait(for: [lit], timeout: 10)
        XCTAssertTrue(overview.isSelected, "Pinched all the way out, the button of the whole network is lit")
        XCTAssertTrue(close.exists, "The map stays 3D")
        attach(app, named: "pinched all the way out")
        XCTAssertTrue(overview.becomesHittable(within: 10))
        overview.tap()
        XCTAssertTrue(app.descendants(matching: .any)["networkOverview.page"].firstMatch.appears(within: 10), "It opens the whole network")
    }

    /// Decision 1866: a player's game, not a UI test's (`-stage-3d`), opens
    /// on the 3D map by itself, a new blank one with no line too: the station
    /// master is there, the button at the top opens the network overview, and
    /// turning "Start Games in 3D" off in the settings goes to the 2D map.
    func testANewGameOpensOnTheThreeDMap() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-stage-3d", "-ui-test-3d-models-first", "-map3D.quality", "saving",
                               "-show-first-line-offer", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 15))
        app.bringStartButtonIntoView(newGame)
        newGame.tap()
        app.chooseBlankMap()

        let top = app.buttons["map3D.close"]
        XCTAssertTrue(top.appears(within: 60), "A new game opens on the 3D map")
        XCTAssertEqual(top.label, "Open the network overview")
        XCTAssertTrue(app.descendants(matching: .any)["map3D.loading"].firstMatch.disappears(within: 120), "The 3D scene is shown")
        let stationMaster = app.buttons["stationMaster"]
        XCTAssertTrue(stationMaster.becomesHittable(within: 60), "The station master is on the 3D map")
        XCTAssertTrue(app.buttons["map3D.build"].isHittable)
        attach(app, named: "a new game in 3D")
        // Decision 508's first word, and the steps it names. In December
        // the week's mission comes first (decision 884); a tap puts it away.
        if app.descendants(matching: .any)["storyCard"].firstMatch.appears(within: 3) { stationMaster.tap() }
        let alone = app.buttons["stationMaster.offer.self"]
        XCTAssertTrue(alone.becomesHittable(within: 10), "The station master offers the tutorial")
        alone.tap()
        let names = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS 'Build'"), object: stationMaster)
        XCTAssertEqual(XCTWaiter().wait(for: [names], timeout: 15), .completed, "And names the first step: \(stationMaster.value ?? "")")
        attach(app, named: "the first step in 3D")

        top.tap()
        let done = app.buttons["networkOverview.done"]
        XCTAssertTrue(done.appears(within: 20), "The button at the top opens the whole network")
        done.tap()
        XCTAssertTrue(done.disappears(within: 10))
        XCTAssertTrue(top.exists, "And closing it stays on the 3D map")

        // This map's, not the one of the 2D map under it.
        let menu = app.descendants(matching: .any)["map3D.company"].firstMatch.buttons["hud.menu"].firstMatch
        XCTAssertTrue(menu.becomesHittable(within: 10))
        menu.tap()
        let settings = app.menuItems("menu.settings", label: "Settings").firstMatch
        XCTAssertTrue(settings.appears(within: 30))
        settings.tap()
        let start = app.switches["settings.startIn3D"].firstMatch
        XCTAssertTrue(app.scrollSettings(to: start), "The settings have the switch")
        XCTAssertTrue(turnOff(start), "The switch turns off: \(start.value ?? "")")
        attach(app, named: "Start Games in 3D turned off")
        app.buttons["settings.done"].tap()
        XCTAssertTrue(top.disappears(within: 20), "Turned off, the game goes on on the 2D map")
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 10))
    }

    /// Decision 1866: a device that cannot draw the 3D map gets the 2D one
    /// by itself, and is told why.
    func testADeviceWithoutThreeDPlaysOnThe2DMap() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-stage-3d", "-ui-test-no-3d", "-map3D.quality", "saving",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")
        let said = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'on the 2D map'")).firstMatch
        XCTAssertTrue(said.appears(within: 30), "The 2D map says why")
        XCTAssertTrue(app.buttons["dock.build"].becomesHittable(within: 10), "The 2D map is in reach")
        XCTAssertFalse(app.buttons["map3D.close"].exists)
    }

    /// Decision 1920: turns a settings switch off and says whether it reads
    /// off. The press goes to the side of the track the thumb slides to, as
    /// the lines panel's Advanced switch is pressed (ToolbarSmokeTests): a
    /// tap on the middle lands on the glass thumb, and over a busy 3D map
    /// it reached the thumb, began and ended there, and turned nothing
    /// (full lane 51337884671, twice). Pressed again only while the switch
    /// still reads on, so a press that did turn it is never undone.
    private func turnOff(_ row: XCUIElement) -> Bool {
        for attempt in 1...3 {
            let inner = row.switches.firstMatch
            let control = inner.exists ? inner : row
            control.waitUntilSettled()
            if row.value as? String == "0" { return true }
            if inner.exists {
                inner.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
            } else {
                // The switch is drawn 63 points wide, 16 in from the row's
                // trailing edge: its leading end.
                row.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -66, dy: 0)).tap()
            }
            let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: row)
            if XCTWaiter().wait(for: [turned], timeout: 10) == .completed { return true }
            XCTContext.runActivity(named: "The switch still reads on after press \(attempt)") { _ in }
        }
        return row.value as? String == "0"
    }


    // TEMPORARY (decision 1920): how often each kind of press turns a
    // settings switch, over a running 3D map, a paused one and the 2D map.
    func testProbeSwitchOver3DRunning() { probe(["-stage-3d", "-ui-test-3d-models-first", "-map3D.quality", "saving"], paused: false) }
    func testProbeSwitchOver3DPaused() { probe(["-stage-3d", "-ui-test-3d-models-first", "-map3D.quality", "saving"], paused: true) }
    func testProbeSwitchOver2D() { probe([], paused: false) }

    private func probe(_ more: [String], paused: Bool) {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + more
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 15))
        app.bringStartButtonIntoView(newGame)
        newGame.tap()
        app.chooseBlankMap()
        let on3D = more.contains("-stage-3d")
        if on3D {
            XCTAssertTrue(app.buttons["map3D.close"].appears(within: 60))
            XCTAssertTrue(app.descendants(matching: .any)["map3D.loading"].firstMatch.disappears(within: 120))
        }
        let menu = on3D ? app.descendants(matching: .any)["map3D.company"].firstMatch.buttons["hud.menu"].firstMatch : app.buttons["hud.menu"].firstMatch
        if paused {
            let pause = app.buttons.matching(NSPredicate(format: "label == 'Pause'")).allElementsBoundByIndex.first { $0.isHittable }
            print("PROBE pause button \(pause != nil)")
            pause?.tap()
        }
        XCTAssertTrue(menu.becomesHittable(within: 20))
        menu.tap()
        let settings = app.menuItems("menu.settings", label: "Settings").firstMatch
        XCTAssertTrue(settings.appears(within: 30))
        settings.tap()
        XCTAssertTrue(app.scrollSettings(to: app.switches["settings.startIn3D"].firstMatch))
        let row = app.switches["settings.pinchOpens3D"].firstMatch
        let inner = row.switches.firstMatch
        print("PROBE frames row \(row.frame) inner exists \(inner.exists) \(inner.exists ? inner.frame : .zero)")
        let kinds = ["rowCenter", "innerTap", "farSide", "press100"]
        for round in 0..<6 {
            for kind in kinds {
                let before = row.value as? String ?? "?"
                switch kind {
                case "rowCenter": row.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
                case "innerTap": inner.tap()
                case "farSide": inner.coordinate(withNormalizedOffset: CGVector(dx: before == "1" ? 0.2 : 0.8, dy: 0.5)).tap()
                default: inner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1)
                }
                let begun = Date()
                var after = before
                while Date().timeIntervalSince(begun) < 4 {
                    after = row.value as? String ?? "?"
                    if after != before { break }
                    Thread.sleep(forTimeInterval: 0.2)
                }
                print("PROBE \(on3D ? "3D" : "2D") \(paused ? "paused" : "running") \(kind) #\(round) \(before) -> \(after) \(after != before ? "turned" : "LOST") in \(Int(Date().timeIntervalSince(begun) * 1000)) ms")
            }
        }
    }

    private func attach(_ app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The owner, 2026-10-22: the 3D map covers the status pill, so a game
    /// paused before it opened stood still there. It has the same pause
    /// and speeds.
    func testAGamePausedBeforeTheThreeDMapResumesThere() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-demo-layout", "-ui-testing-paused", "-ui-test-3d-models-first",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.descendants(matching: .any)["map"].firstMatch.appears(within: 30), "The demo map opens")
        app.waitForThreeDModels()

        let open3D = app.buttons["map.open3D"]
        XCTAssertTrue(open3D.appears(within: 10))
        XCTAssertTrue(open3D.becomesHittable(within: 10))
        open3D.tap()
        // Touched again when the 3D map has not opened: the touch was
        // cancelled while the app's main thread stood still ("touch
        // cancelled at (679, 350)", 26d5fca's full lane, run 42010048718;
        // decision 604).
        if !app.buttons["map3D.close"].appears(within: 10), open3D.isHittable { open3D.tap() }
        XCTAssertTrue(app.buttons["map3D.close"].appears(within: 20), "The 3D map opens")

        let speed = app.descendants(matching: .any)["map3D.speed"].firstMatch
        XCTAssertTrue(speed.appears(within: 10), "The 3D map has the pause and speeds")
        let resume = speed.buttons["Resume"]
        XCTAssertTrue(resume.appears(within: 5), "Paused as the 2D map left it")
        XCTAssertTrue(resume.becomesHittable(within: 10), "The play button is covered: \(resume.frame)")
        resume.tap()
        // The touch on Resume can be cancelled while the 3D map keeps the
        // main thread busy, and the game stays paused (main cd93d78's full
        // lane, run 40802613854: the app's trace has "touch cancelled at
        // (618, 34)" 0.1 s after it began and no resume; cca7013's, run
        // 40696835983, failed here too; d657300's, run 40780780288, has
        // "touch ended" at the same point and passed). Tap once more if it
        // is still Resume.
        let pause = speed.buttons["Pause"]
        if !pause.appears(within: 5), resume.exists, resume.becomesHittable(within: 2) {
            resume.tap()
        }
        XCTAssertTrue(pause.appears(within: 5), "The game runs again")
        XCTAssertTrue(speed.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Speed'")).firstMatch.exists, "The speeds' menu")
    }

    /// Decision 269, later fix (71.1, the owner: "3D 一放大就跳回 2D"): a
    /// 3D map the button opened stays 3D as it is pinched closer; since
    /// decision 1866 none goes back to the 2D map by a pinch.
    /// Decision 1848: Build there builds on the 3D map; decision 1859: so
    /// do the tools of its More menu, a bus stop placed and let go of
    /// without the 2D map; Build started on the 2D map stays there.
    func testTheButtonsThreeDMapStaysThreeDWhenPinchedCloser() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Battery Saver's 30 frames and fewer pixels: the question is where
        // a pinch leaves the map, not how it looks, and the Simulator draws
        // the 3D map without a GPU. At 60 frames and every pixel the app
        // had no time left to take the pinch (main d657300's full lane:
        // "Timed out while synthesizing event" at the first pinch).
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-map3D.quality", "saving", "-ui-test-3d-models-first"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")
        app.waitForThreeDModels()
        let open3D = app.buttons["map.open3D"]
        XCTAssertTrue(open3D.appears(within: 10))
        XCTAssertTrue(open3D.becomesHittable(within: 10))
        open3D.tap()
        let close = app.buttons["map3D.close"]
        XCTAssertTrue(close.appears(within: 20), "The 3D button opens the 3D map")
        let view = app.descendants(matching: .any)["map3D.view"].firstMatch
        XCTAssertTrue(view.appears(within: 10))
        view.pinch(withScale: 3, velocity: 2)
        view.pinch(withScale: 3, velocity: 2)
        // One look at the app can miss the button while it draws the city
        // close up at 2 to 8 frames a second: the look after the pinches
        // found no Close, yet the screen recording shows the 3D map with
        // its 2D and Build buttons to the end (main 8c7b8e6's full lane,
        // run 39810708037). Look again; back on the 2D map it stays gone.
        if close.disappears(within: 3) {
            XCTAssertTrue(close.appears(within: 10), "Pinching closer must not go back to the 2D map")
        }
        // Decision 1848: Build builds here, on the 3D map.
        let build = app.buttons["map3D.build"]
        XCTAssertTrue(build.becomesHittable(within: 10))
        build.tap()
        let buildDone = app.buttons["map3D.buildBar.done"]
        XCTAssertTrue(buildDone.appears(within: 10), "Build opens the building bar on the 3D map")
        XCTAssertTrue(close.exists, "Build stays on the 3D map")
        // Decision 1859: the bus tool, of the bar's More menu, opens here.
        let more = app.buttons["map3D.buildBar.more"]
        XCTAssertTrue(more.becomesHittable(within: 10))
        more.tap()
        let bus = app.buttons["map3D.buildBar.bus"]
        XCTAssertTrue(bus.becomesHittable(within: 10), "More lists the bus tool")
        bus.tap()
        XCTAssertTrue(buildDone.appears(within: 10))
        XCTAssertTrue(close.exists, "The bus tool stays on the 3D map")
        // A stop placed with a finger, then let go of with ✕.
        let cancel = app.buttons["map3D.buildBar.cancel"]
        for y in [0.42, 0.5, 0.36] where !cancel.exists {
            view.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)).tap()
            _ = cancel.appears(within: 10)
        }
        XCTAssertTrue(cancel.becomesHittable(within: 10), "A tap on the 3D map places a stop")
        XCTAssertTrue(close.exists, "Placing a stop stays on the 3D map")
        cancel.tap()
        XCTAssertTrue(cancel.disappears(within: 10), "The stop is let go of")
        XCTAssertTrue(close.exists)
        XCTAssertTrue(buildDone.becomesHittable(within: 10), "The bus tool is still out")
        buildDone.tap()
        XCTAssertTrue(buildDone.disappears(within: 10), "Done puts the tools away")
        XCTAssertTrue(close.exists, "Building ends on the 3D map")
        // Back to the 2D map with its button: building started there ends there.
        close.tap()
        XCTAssertTrue(close.disappears(within: 10))
        let dockBuild = app.buttons["dock.build"]
        XCTAssertTrue(dockBuild.becomesHittable(within: 10))
        dockBuild.tap()
        let done = app.buttons["tool.select"]
        XCTAssertTrue(done.appears(within: 10))
        XCTAssertTrue(done.becomesHittable(within: 10))
        done.tap()
        XCTAssertTrue(done.disappears(within: 10), "Done puts the tools away")
        XCTAssertFalse(close.appears(within: 3), "Building started on the 2D map stays there")
    }

    /// Decision 384 (TestFlight 85.1): on a phone on its side the new
    /// line's station pair drawer covered the map's ✓ beside the last
    /// station, and the line could not be opened. A line started from a
    /// station and its last station tapped: the ✓ is clear of the drawer,
    /// folded and with its bars open, a finger reaches it, and it opens the
    /// line. Where the drawer and the ✓
    /// go is `StationPairDrawerLayoutTests` on Linux. Full lane only
    /// (decision 199); by hand with only_testing.
    func testTheNewLinesCheckIsClearOfTheStationPairDrawer() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "a phone held on its side")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-demo-layout", "-ui-testing-paused", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 30), "The demo map opens")
        let stations = app.descendants(matching: .any)["map.stations"].firstMatch
        XCTAssertTrue(stations.appears(within: 10))
        func places() -> [CGPoint] {
            ((stations.value as? String) ?? "").split(separator: ";").compactMap { pair in
                let xy = pair.split(separator: ",").compactMap { Double($0) }
                return xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil
            }
        }
        // Once the opening camera has settled (as the hold's test above).
        let opened = Date()
        var last = places()
        while Date() < opened.addingTimeInterval(12) {
            Thread.sleep(forTimeInterval: 1)
            let now = places()
            if !now.isEmpty, now == last, Date().timeIntervalSince(opened) > 3 { break }
            last = now
        }
        let middle = CGPoint(x: map.frame.width / 2, y: map.frame.height / 2)
        let nearest = last.sorted { hypot($0.x - middle.x, $0.y - middle.y) < hypot($1.x - middle.x, $1.y - middle.y) }
        guard nearest.count >= 2 else {
            XCTFail("The demo has stations")
            return
        }
        func tap(_ point: CGPoint) {
            map.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
        }
        tap(nearest[0])
        let card = app.descendants(matching: .any)["details.card"].firstMatch
        if !card.appears(within: 5) {
            app.buttons["controls.toggle"].tap()
        }
        let newLine = app.buttons["station.newLine"]
        XCTAssertTrue(newLine.appears(within: 10), "The station's card offers a new line")
        // The card slides in after Show Controls: a touch read mid-slide
        // went by New Line on the iOS 27.2 Simulator, no line was started,
        // and the second station was only selected (pull request #2453).
        newLine.waitUntilSettled()
        newLine.tap()
        // The line has started when the game says where it starts. If not,
        // New Line is touched once more, and what the screen held is logged.
        let started = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "The line starts at")).firstMatch
        if !started.appears(within: 5) {
            app.logTree("no line started after New Line")
            if newLine.exists, newLine.isHittable { newLine.tap() }
        }
        // As on the owner's screenshot: the card folded, the map open.
        if card.exists {
            app.buttons["controls.toggle"].tap()
            XCTAssertTrue(card.disappears(within: 10), "The card folds")
        }
        app.logTree("before touching the second station at \(nearest[1])")
        tap(nearest[1])
        let drawer = app.descendants(matching: .any)["map.stationPair"].firstMatch
        // A touch on the map just after the card folded went by on the
        // iOS 27.2 Simulator (pull request #2453: the second station was
        // never picked, the first still selected); a cancelled touch is no
        // pick, so the second station is touched once more, as #1951 does.
        if !drawer.appears(within: 5) {
            app.logTree("no station pair drawer after the first touch on \(nearest[1])")
            tap(nearest[1])
        }
        if !drawer.appears(within: 10) { app.logTree("no station pair drawer, tapped \(nearest[0]) and \(nearest[1]) twice") }
        XCTAssertTrue(drawer.exists, "The two stations are compared")
        let confirm = app.buttons["map.build.confirm"]
        XCTAssertTrue(confirm.appears(within: 10))
        XCTAssertTrue(confirm.becomesHittable(within: 10), "A finger reaches the ✓: \(confirm.frame), drawer \(drawer.frame)")
        drawer.waitUntilSettled()
        XCTAssertFalse(confirm.frame.intersects(drawer.frame), "The ✓ \(confirm.frame) is clear of the drawer \(drawer.frame)")
        for id in ["Zoom in", "Zoom out", "map.open3D"] where app.buttons[id].exists {
            XCTAssertFalse(app.buttons[id].frame.intersects(drawer.frame), "\(id) is clear of the drawer \(drawer.frame)")
        }
        // Its bars opened, as a player compares the two: the ✓ stays clear.
        let fold = app.buttons["map.stationPair.fold"]
        XCTAssertTrue(fold.appears(within: 10), "The comparison opens")
        fold.tap()
        drawer.waitUntilSettled()
        XCTAssertTrue(confirm.becomesHittable(within: 10), "A finger reaches the ✓ with the bars open: \(confirm.frame), drawer \(drawer.frame)")
        XCTAssertFalse(confirm.frame.intersects(drawer.frame), "Open, the ✓ \(confirm.frame) is clear of the drawer \(drawer.frame)")
        confirm.tap()
        // Decision 303: the line's card, where the game runs its trains,
        // or the line made at once.
        let lineCard = app.descendants(matching: .any)["line.confirm.name"].firstMatch
        let deadline = Date().addingTimeInterval(10)
        while drawer.exists && !lineCard.exists && Date() < deadline { Thread.sleep(forTimeInterval: 0.25) }
        XCTAssertTrue(!drawer.exists || lineCard.exists, "The ✓ opens the line")
    }

    /// Decision 477: the fleet list scrolls from a drag that starts on a
    /// train's card. On a phone on its side the sheet stands full height,
    /// and a drag there resized the sheet (to the larger height it already
    /// had) instead of moving the list: the website's screenshots never
    /// reached the fifth train (runs 40812436549, 40819608742).
    func testTheFleetListScrollsFromADragOnACard() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-screenshot-scene", "freight", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let map = app.descendants(matching: .any)["map"].firstMatch
        XCTAssertTrue(map.appears(within: 120), "The freight scene opens")
        // As the screenshots went: a bubble opens its station's panel,
        // closed again before the fleet.
        let alerts = app.buttons.matching(identifier: "map.alert")
        XCTAssertTrue(alerts.firstMatch.appears(within: 30), "The stations short of materials show")
        alerts.allElementsBoundByIndex.first(where: \.isHittable)?.tap()
        let panel = app.descendants(matching: .any).matching(identifier: "station.materials").firstMatch
        XCTAssertTrue(panel.appears(within: 10), "A tap on a bubble opens its station's panel")
        let done = app.buttons["Done"].firstMatch
        if done.appears(within: 3), done.isHittable {
            done.tap()
            XCTAssertTrue(panel.disappears(within: 10), "The station's panel closes")
        }
        app.buttons["dock.build"].tap()
        let trainTool = app.buttons["tool.train"]
        trainTool.waitUntilSettled()
        trainTool.tap()
        let fleet = app.buttons["train.fleetOverview"]
        XCTAssertTrue(fleet.appears(within: 10))
        if !fleet.becomesHittable(within: 1) { app.swipeUp() }
        fleet.tap()
        let first = app.buttons["fleet.follow.Train 1"]
        XCTAssertTrue(first.appears(within: 20), "The fleet list shows Train 1")
        first.waitUntilSettled()
        let before = first.frame
        // On Train 1's card, left of its Follow button, well clear of it.
        let window = app.windows.firstMatch.frame
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.width * 0.3, dy: before.midY + 30))
        let end = start.withOffset(CGVector(dx: 0, dy: -160))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 0.5)
        // The app's main thread can stall for seconds on the Simulator and
        // the drag is cancelled: the list does not move a point (run
        // 42044357168). Drag once more then; a drag that reaches the sheet
        // instead still fails below.
        if first.exists, first.frame.minY == before.minY {
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
            Thread.sleep(forTimeInterval: 0.5)
        }
        let after = first.exists ? first.frame.minY : -.infinity
        XCTAssertLessThan(after, before.minY - 60, "A drag up on a card moves the list up (from \(before.minY) to \(after))")
    }

    /// Decision 1833 (UI-A): a monthly report triggered while the 3D map is
    /// open presents directly over 3D and, once closed, leaves the player on
    /// the 3D map (`map3D.close` still present) instead of dropping back to 2D.
    func testMonthlyReportOverThreeDMapKeepsThreeDOpenAfterDismiss() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-map3D.quality", "saving", "-ui-test-3d-models-first",
                               "-ui-test-3d-month-end"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")
        app.waitForThreeDModels()
        let open3D = app.buttons["map.open3D"]
        XCTAssertTrue(open3D.appears(within: 10))
        XCTAssertTrue(open3D.becomesHittable(within: 10))
        open3D.tap()
        let close = app.buttons["map3D.close"]
        if !close.appears(within: 10), open3D.isHittable { open3D.tap() }
        XCTAssertTrue(close.appears(within: 20), "The 3D map opens")

        let monthDone = app.buttons["monthEnd.done"]
        XCTAssertTrue(monthDone.appears(within: 30), "The monthly report presents over the 3D map")
        XCTAssertTrue(app.staticTexts["monthEnd.headline"].appears(within: 5), "The monthly report shows its headline")
        XCTAssertTrue(monthDone.becomesHittable(within: 10), "Done on the monthly report is reachable")
        monthDone.tap()
        XCTAssertTrue(monthDone.disappears(within: 10), "The monthly report closes")

        XCTAssertTrue(close.appears(within: 10), "Closing the monthly report keeps the 3D map open")
        XCTAssertTrue(close.becomesHittable(within: 10), "The 3D close button stays reachable after dismissing the report")
    }

    /// Decision 1847: the network overview opened from the 3D map's corner
    /// takes the player to a station of its list, which gets its tag there,
    /// without leaving the 3D map.
    func testNetworkOverviewTakesThe3DMapToAStationOfItsList() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-map3D.quality", "saving", "-ui-test-3d-models-first"]
        app.launch()
        defer { app.terminate() }
        app.openDemo("demo.simple")
        app.waitForThreeDModels()
        let open3D = app.buttons["map.open3D"]
        XCTAssertTrue(open3D.appears(within: 10))
        XCTAssertTrue(open3D.becomesHittable(within: 10))
        open3D.tap()
        let close = app.buttons["map3D.close"]
        if !close.appears(within: 10), open3D.isHittable { open3D.tap() }
        XCTAssertTrue(close.appears(within: 20), "The 3D map opens")

        let expand = app.buttons["networkOverview.open"]
        XCTAssertTrue(expand.appears(within: 30), "The corner map has the overview's button")
        XCTAssertTrue(expand.becomesHittable(within: 10))
        XCTAssertGreaterThanOrEqual(expand.frame.width, 43.5)
        XCTAssertGreaterThanOrEqual(expand.frame.height, 43.5)
        expand.tap()
        XCTAssertTrue(app.descendants(matching: .any)["networkOverview.map"].firstMatch.appears(within: 10), "It opens on its map")

        let stations = app.segmentedControls.buttons["Stations"]
        XCTAssertTrue(stations.becomesHittable(within: 10))
        stations.tap()
        let first = app.buttons["networkOverview.station"].firstMatch
        XCTAssertTrue(first.becomesHittable(within: 10), "The stations are listed")
        first.tap()
        XCTAssertTrue(app.buttons["map3D.stationTag"].appears(within: 20), "The station picked gets its tag on the 3D map")
        XCTAssertTrue(close.exists, "The 3D map is still open")
    }

    /// Decision 1859: land is bought from the 3D map on the network
    /// overview: a tile tapped there says its price, and the 3D map comes
    /// back with it chosen. In the full lane (decision 199).
    func testLandIsChosenOnTheOverviewFromThe3DMap() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-map3D.quality", "saving", "-ui-test-3d-models-first"]
        app.launch()
        defer { app.terminate() }
        let newGame = app.buttons["start.newGame"]
        XCTAssertTrue(newGame.appears(within: 10))
        app.bringStartButtonIntoView(newGame)
        newGame.tap()
        app.chooseBlankMap()
        let open3D = app.buttons["map.open3D"]
        XCTAssertTrue(open3D.appears(within: 30))
        XCTAssertTrue(open3D.becomesHittable(within: 10))
        open3D.tap()
        let close = app.buttons["map3D.close"]
        if !close.appears(within: 10), open3D.isHittable { open3D.tap() }
        XCTAssertTrue(close.appears(within: 20), "The 3D map opens")

        let build = app.buttons["map3D.build"]
        XCTAssertTrue(build.becomesHittable(within: 20))
        build.tap()
        let more = app.buttons["map3D.buildBar.more"]
        XCTAssertTrue(more.becomesHittable(within: 10))
        more.tap()
        let land = app.buttons["map3D.buildBar.expandMap"]
        XCTAssertTrue(land.becomesHittable(within: 10), "More lists buying land")
        land.tap()

        let map = app.descendants(matching: .any)["networkOverview.map"].firstMatch
        XCTAssertTrue(map.appears(within: 10), "Land is bought on the overview")
        map.waitUntilSettled()
        let text = app.staticTexts["networkOverview.land.text"]
        XCTAssertTrue(text.appears(within: 5), "It says what to tap")
        // The land owned is in the middle, and the tiles for sale round it.
        let side = min(map.frame.width, map.frame.height) / 3
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: side, dy: 0)).tap()
        let buy = app.buttons["networkOverview.land.buy"]
        XCTAssertTrue(buy.appears(within: 5), "A tile tapped has its price and a button to buy it")
        XCTAssertFalse(buy.isEnabled, "Locked until enough people ride")
        app.buttons["networkOverview.done"].tap()

        XCTAssertTrue(app.buttons["map3D.buildBar.overview"].becomesHittable(within: 10), "The 3D map is back, still buying land")
        XCTAssertTrue(app.buttons["map3D.buildBar.confirm"].exists, "The tile is still chosen")
        XCTAssertTrue(close.exists, "The 3D map was open all along")
    }
}

private extension XCUIApplication {
    /// The camera's zoom (`map.camera`): points per world unit; the
    /// closest zoom, 64 points per 16 m, is 0.0625.
    var cameraZoom: Double? {
        (descendants(matching: .any)["map.camera"].firstMatch.value as? String).flatMap(Double.init)
    }

    /// Mac playtest A9 (#1955): a blank map opens on its whole first town,
    /// some five zoom steps from the closest zoom on a phone, where it had
    /// opened one step from it. Taps Zoom in, a step at a time, until
    /// `reached` says so of the camera's zoom, or the button turns off at
    /// the closest zoom; whether `reached` came. A step whose camera did not
    /// move had its touch lost on a slow Simulator (full lane run
    /// 38458089903) and is tapped once more; a step that moved is never
    /// made up by another, so each tap is one step.
    @discardableResult
    func zoomIn(until reached: (Double) -> Bool = { _ in false }, steps: Int = 10) -> Bool {
        let button = buttons["Zoom in"]
        let readout = descendants(matching: .any)["map.camera"].firstMatch
        guard button.appears(within: 10), readout.appears(within: 10) else { return false }
        for _ in 0..<steps {
            guard let zoom = cameraZoom else { return false }
            if reached(zoom) { return true }
            guard button.isEnabled else { return false }
            let before = readout.value as? String ?? ""
            func moved() -> Bool {
                XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", before), object: readout)],
                                 timeout: 10) == .completed
            }
            button.tap()
            if !moved() { button.tap() }
            guard moved() else { return false }
        }
        return cameraZoom.map(reached) ?? false
    }

    /// Zooms in to the camera's closest zoom, where Zoom in turns off;
    /// whether it got there.
    func zoomInToClosest() -> Bool {
        zoomIn()
        let button = buttons["Zoom in"]
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == false"), object: button)],
                                timeout: 10) == .completed
    }
}
