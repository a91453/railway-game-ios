import XCTest

/// Decision 434: the train showcase (decision 492: the garage) opens from
/// the settings, and "Hide Buttons" leaves only the trains until the
/// picture is tapped. In the full lane only (decision 199).
@MainActor
final class TrainShowcaseUITests: XCTestCase {
    func testTheShowcaseHidesItsButtonsUntilThePictureIsTapped() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        let settings = app.buttons["start.settings"]
        XCTAssertTrue(settings.appears(within: 30), "Missing start.settings")
        settings.tap()
        XCTAssertTrue(app.buttons["settings.done"].appears(within: 10), "Missing the settings")

        // Decision 492: the garage's row, for every player.
        let showcase = app.buttons["settings.trainGarage"]
        XCTAssertTrue(app.scrollSettings(to: showcase), "Missing the garage row")
        showcase.tap()

        let hide = app.buttons["trainShowcase.hide"]
        XCTAssertTrue(hide.appears(within: 60), "The showcase did not open")
        XCTAssertTrue(app.descendants(matching: .any)["trainShowcase.controls"].firstMatch.appears(within: 10), "Missing the controls")
        // The picture itself, not its spinner, takes the taps below.
        let picture = app.descendants(matching: .any)["trainShowcase.view"].firstMatch
        XCTAssertTrue(picture.appears(within: 180), "The trains' models were not made")
        XCTAssertTrue(hide.becomesHittable(within: 5))
        hide.tap()
        XCTAssertTrue(hide.disappears(within: 10), "Hide Buttons left the buttons")
        XCTAssertTrue(app.descendants(matching: .any)["trainShowcase.controls"].firstMatch.disappears(within: 10), "The controls stayed")
        XCTAssertFalse(app.buttons["trainShowcase.close"].exists)
        let reveal = app.buttons["trainShowcase.reveal"]
        XCTAssertTrue(reveal.appears(within: 10), "Nothing to tap to bring the buttons back")

        // The owner, 2026-12-03: hidden, a finger still turns the camera,
        // so nothing covers the picture, and a drag is not a tap.
        XCTAssertTrue(picture.becomesHittable(within: 5), "Something covers the picture while the buttons are hidden")
        picture.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: picture.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        XCTAssertFalse(hide.appears(within: 2), "A drag brought the buttons back")

        // A tap on the picture brings them back.
        picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(hide.appears(within: 10), "A tap did not bring the buttons back")

        // And so does the small button left in the hide button's place.
        XCTAssertTrue(hide.becomesHittable(within: 5))
        hide.tap()
        XCTAssertTrue(reveal.appears(within: 10))
        XCTAssertTrue(reveal.becomesHittable(within: 5))
        reveal.tap()
        XCTAssertTrue(hide.appears(within: 10), "Show Buttons did not bring the buttons back")
        let close = app.buttons["trainShowcase.close"]
        XCTAssertTrue(close.becomesHittable(within: 5))
        close.tap()
        XCTAssertTrue(close.disappears(within: 10), "Close did not close the showcase")
    }

    /// The owner, 2026-12-03 (an iPhone held sideways): the story card,
    /// opened, pushed the top bar and the bottom buttons off the screen, so
    /// it could not be closed. Sideways it takes the controls' place, and
    /// both its own button and the top bar's close it again.
    func testTheStoryCardClosesAgainHeldSideways() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }

        let settings = app.buttons["start.settings"]
        XCTAssertTrue(settings.appears(within: 30), "Missing start.settings")
        settings.tap()
        XCTAssertTrue(app.buttons["settings.done"].appears(within: 10), "Missing the settings")
        let showcase = app.buttons["settings.trainGarage"]
        XCTAssertTrue(app.scrollSettings(to: showcase), "Missing the garage row")
        showcase.tap()

        let badge = app.buttons["trainShowcase.storyBadge"]
        XCTAssertTrue(badge.appears(within: 60), "The garage did not open")
        XCTAssertTrue(badge.becomesHittable(within: 5))
        let card = app.descendants(matching: .any)["trainShowcase.storyCard"].firstMatch
        let close = app.buttons["trainShowcase.close"]
        let storyClose = app.buttons["trainShowcase.storyClose"]

        // Opened by the top bar's badge, closed by the card's own button.
        badge.tap()
        XCTAssertTrue(card.appears(within: 10), "The story card did not open")
        XCTAssertTrue(storyClose.becomesHittable(within: 5), "The card's close is off the screen")
        XCTAssertTrue(close.isHittable, "The top bar was pushed off the screen")
        XCTAssertTrue(badge.isHittable, "The badge was pushed off the screen")
        storyClose.tap()
        XCTAssertTrue(card.disappears(within: 10), "The card's button did not close it")

        // Opened again, closed by the badge.
        XCTAssertTrue(badge.becomesHittable(within: 5))
        badge.tap()
        XCTAssertTrue(card.appears(within: 10))
        XCTAssertTrue(badge.becomesHittable(within: 5))
        badge.tap()
        XCTAssertTrue(card.disappears(within: 10), "The badge did not close the card")

        // Closed, the controls are wholly on the screen again.
        let pick = app.buttons["trainShowcase.pick"]
        XCTAssertTrue(pick.becomesHittable(within: 10), "The bottom buttons are cut off")
        XCTAssertLessThanOrEqual(pick.frame.maxY, app.frame.maxY, "The bottom buttons are cut off")
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(close.disappears(within: 10), "Close did not close the garage")
    }

    /// Decision 632: the collection's pages are Trains, Ferries and Cable
    /// Cars, the last reachable, and its button opens the cable cars' stage.
    func testTheCableCarPageOpensItsStage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        let settings = app.buttons["start.settings"]
        XCTAssertTrue(settings.appears(within: 30), "Missing start.settings")
        settings.tap()
        XCTAssertTrue(app.buttons["settings.done"].appears(within: 10), "Missing the settings")
        let garage = app.buttons["settings.trainGarage"]
        XCTAssertTrue(app.scrollSettings(to: garage), "Missing the garage row")
        for page in ["Trains", "Ferries", "Cable Cars"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", page)).firstMatch.appears(within: 10),
                          "Missing the \(page) page")
        }
        let cableCars = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Cable Cars")).firstMatch
        XCTAssertTrue(cableCars.becomesHittable(within: 10))
        cableCars.tap()
        let open = app.buttons["settings.collection.cableways"]
        XCTAssertTrue(open.appears(within: 10), "The cable car page")
        XCTAssertTrue(app.dragUntilWhollyOnScreen(open, clearOf: .slider))
        open.tap()
        let close = app.buttons["trainShowcase.close"]
        XCTAssertTrue(close.appears(within: 60), "The cable cars' stage did not open")
        XCTAssertFalse(app.buttons["trainShowcase.pick"].exists, "The stage offers no train picker")
        XCTAssertTrue(close.becomesHittable(within: 5))
        close.tap()
        XCTAssertTrue(close.disappears(within: 10), "Close did not close the stage")
    }

    /// Decision 701: the collection's Aircraft page is reachable, and an
    /// aircraft's card opens the stage.
    func testAnAircraftCardOpensItsStage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        let settings = app.buttons["start.settings"]
        XCTAssertTrue(settings.appears(within: 30), "Missing start.settings")
        settings.tap()
        XCTAssertTrue(app.buttons["settings.done"].appears(within: 10), "Missing the settings")
        let garage = app.buttons["settings.trainGarage"]
        XCTAssertTrue(app.scrollSettings(to: garage), "Missing the garage row")
        let aircraft = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Aircraft")).firstMatch
        XCTAssertTrue(aircraft.becomesHittable(within: 10), "Missing the Aircraft page")
        aircraft.tap()
        XCTAssertTrue(app.buttons["settings.collection.aircraft"].appears(within: 10), "The aircraft page")
        let card = app.descendants(matching: .any)["settings.aircraft.narrowJet"].firstMatch
        XCTAssertTrue(app.dragUntilWhollyOnScreen(card, clearOf: .slider), "The narrow-body jet's card")
        card.tap()
        let close = app.buttons["trainShowcase.close"]
        XCTAssertTrue(close.appears(within: 60), "The aircraft's stage did not open")
        XCTAssertFalse(app.buttons["trainShowcase.pick"].exists, "The stage offers no train picker")
        XCTAssertTrue(close.becomesHittable(within: 5))
        close.tap()
        XCTAssertTrue(close.disappears(within: 10), "Close did not close the stage")
    }
}
