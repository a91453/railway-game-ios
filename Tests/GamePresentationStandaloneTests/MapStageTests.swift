import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1833 (UI-A): tests the single-owner ``SheetHost`` state machine,
/// the anti-duplicate / anti-drop lock when an in-3D panel closes while a card
/// is active, ``SessionCardKind`` priority/blocking rules, and the source
/// contract ensuring session cards (`shownRealLineOffer`, `lineConfirmation`,
/// `monthEndReport`, etc.) are owned exclusively by `GameSessionSheets`.
final class MapStageTests: XCTestCase {
    // MARK: - SheetHost desired / resolve

    func testSheetHostDesiredCoversAllStageCombinations() {
        XCTAssertEqual(SheetHost.desired(is3DOpen: false, hasIn3DPanel: false), .flat2D)
        XCTAssertEqual(SheetHost.desired(is3DOpen: false, hasIn3DPanel: true), .flat2D,
                       "When 3D is closed, ownership always returns to 2D even if a stale panel flag is true")
        XCTAssertEqual(SheetHost.desired(is3DOpen: true, hasIn3DPanel: false), .scene3D)
        XCTAssertEqual(SheetHost.desired(is3DOpen: true, hasIn3DPanel: true), .in3DPanel)
    }

    func testSheetHostResolveCoversAll32Combinations() {
        let lockedChoices: [SheetHost?] = [nil, .flat2D, .scene3D, .in3DPanel]
        for is3DOpen in [false, true] {
            for hasIn3DPanel in [false, true] {
                let desired = SheetHost.desired(is3DOpen: is3DOpen, hasIn3DPanel: hasIn3DPanel)
                for hasActiveCard in [false, true] {
                    for locked in lockedChoices {
                        let resolved = SheetHost.resolve(
                            is3DOpen: is3DOpen,
                            hasIn3DPanel: hasIn3DPanel,
                            hasActiveCard: hasActiveCard,
                            locked: locked
                        )
                        let expected = (hasActiveCard ? locked : nil) ?? desired
                        XCTAssertEqual(
                            resolved,
                            expected,
                            "is3D=\(is3DOpen) in3DPanel=\(hasIn3DPanel) active=\(hasActiveCard) locked=\(String(describing: locked))"
                        )
                    }
                }
            }
        }
    }

    func testOverlayHostFollows3DStage() {
        XCTAssertEqual(SheetHost.overlayHost(is3DOpen: false), .flat2D)
        XCTAssertEqual(SheetHost.overlayHost(is3DOpen: true), .scene3D)
    }

    // MARK: - SheetHostState transitions & anti-duplicate lock

    private func assertSingleOwner(_ state: SheetHostState, expected: SheetHost, file: StaticString = #filePath, line: UInt = #line) {
        let owners = SheetHost.allCases.filter { state.ownsSheets($0) }
        XCTAssertEqual(owners, [expected], "Exactly one SheetHost may own sheets at a time", file: file, line: line)
        XCTAssertEqual(state.activeHost, expected, file: file, line: line)
    }

    func testSheetHostStateTransitionsWithoutActiveCardMaintainSingleOwner() {
        var state = SheetHostState()
        assertSingleOwner(state, expected: .flat2D)
        XCTAssertNil(state.lockedHost)

        // Open 3D -> scene3D owns sheets.
        state.update(is3DOpen: true, hasIn3DPanel: false, hasActiveCard: false)
        assertSingleOwner(state, expected: .scene3D)
        XCTAssertNil(state.lockedHost)

        // Open Lines/Station panel over 3D -> in3DPanel owns sheets.
        state.update(is3DOpen: true, hasIn3DPanel: true, hasActiveCard: false)
        assertSingleOwner(state, expected: .in3DPanel)
        XCTAssertNil(state.lockedHost)

        // Close in-3D panel -> back to scene3D.
        state.update(is3DOpen: true, hasIn3DPanel: false, hasActiveCard: false)
        assertSingleOwner(state, expected: .scene3D)
        XCTAssertNil(state.lockedHost)

        // Return to 2D -> back to flat2D.
        state.update(is3DOpen: false, hasIn3DPanel: false, hasActiveCard: false)
        assertSingleOwner(state, expected: .flat2D)
        XCTAssertNil(state.lockedHost)
    }

    func testActiveCardOnScene3DLocksHostUntilClosed() {
        var state = SheetHostState(is3DOpen: true, hasIn3DPanel: false)
        assertSingleOwner(state, expected: .scene3D)

        // Month-end report opens over 3D.
        state.update(is3DOpen: true, hasIn3DPanel: false, hasActiveCard: true)
        assertSingleOwner(state, expected: .scene3D)
        XCTAssertEqual(state.lockedHost, .scene3D)

        // Even if stage flags flap while the report is open, host stays locked to scene3D.
        state.update(is3DOpen: true, hasIn3DPanel: true, hasActiveCard: true)
        assertSingleOwner(state, expected: .scene3D)
        state.update(is3DOpen: false, hasIn3DPanel: false, hasActiveCard: true)
        assertSingleOwner(state, expected: .scene3D)

        // Dismissing the report unlocks and moves to the current stage.
        state.update(is3DOpen: true, hasIn3DPanel: false, hasActiveCard: false)
        assertSingleOwner(state, expected: .scene3D)
        XCTAssertNil(state.lockedHost)
    }

    /// Decision 1833 fallback: tapping Acquire in 3D's Lines panel and
    /// immediately closing the panel must not switch hosts mid-dismissal
    /// (which would either mount the offer twice or drop it on `.scene3D`).
    func testClosingIn3DPanelImmediatelyAfterAcquireDoesNotSwitchUntilDismiss() {
        var state = SheetHostState(is3DOpen: true, hasIn3DPanel: true)
        assertSingleOwner(state, expected: .in3DPanel)

        // Player taps "Buy real line..." inside 3D's Lines panel.
        state.update(is3DOpen: true, hasIn3DPanel: true, hasActiveCard: true)
        assertSingleOwner(state, expected: .in3DPanel)
        XCTAssertEqual(state.lockedHost, .in3DPanel)

        // Panel begins closing while card is still active -> stay pinned on in3DPanel!
        state.update(is3DOpen: true, hasIn3DPanel: false, hasActiveCard: true)
        assertSingleOwner(state, expected: .in3DPanel)
        XCTAssertEqual(state.lockedHost, .in3DPanel)

        // Unrelated host dismissal must not break the active lock on in3DPanel.
        state.hostDidDismiss(.flat2D, is3DOpen: true, hasIn3DPanel: false, hasActiveCard: true)
        assertSingleOwner(state, expected: .in3DPanel)

        // Case 1: card dismissed cleanly alongside the panel -> unlocks to scene3D.
        var dismissedTogether = state
        dismissedTogether.hostDidDismiss(.in3DPanel, is3DOpen: true, hasIn3DPanel: false, hasActiveCard: false)
        assertSingleOwner(dismissedTogether, expected: .scene3D)
        XCTAssertNil(dismissedTogether.lockedHost)

        // Case 2: card is still pending (e.g. preparingRealLine) once panel
        // finishes dismissing (`onDismiss`) -> hands off cleanly to scene3D.
        var stillPending = state
        stillPending.hostDidDismiss(.in3DPanel, is3DOpen: true, hasIn3DPanel: false, hasActiveCard: true)
        assertSingleOwner(stillPending, expected: .scene3D)
        XCTAssertEqual(stillPending.lockedHost, .scene3D)
    }

    func testSwappingIn3DPanelFromStationToLinesKeepsIn3DPanelHost() {
        var state = SheetHostState(is3DOpen: true, hasIn3DPanel: true)
        state.update(is3DOpen: true, hasIn3DPanel: true, hasActiveCard: true)
        assertSingleOwner(state, expected: .in3DPanel)

        // StationPanel swaps directly to LinesPanel (`hasIn3DPanel` stays true).
        state.hostDidDismiss(.in3DPanel, is3DOpen: true, hasIn3DPanel: true, hasActiveCard: false)
        assertSingleOwner(state, expected: .in3DPanel)
        XCTAssertNil(state.lockedHost)
    }

    func testActiveCardOnFlat2DLocksUntilClosedEvenIf3DFlips() {
        var state = SheetHostState(is3DOpen: false, hasIn3DPanel: false)
        state.update(is3DOpen: false, hasIn3DPanel: false, hasActiveCard: true)
        assertSingleOwner(state, expected: .flat2D)
        XCTAssertEqual(state.lockedHost, .flat2D)

        state.update(is3DOpen: true, hasIn3DPanel: false, hasActiveCard: true)
        assertSingleOwner(state, expected: .flat2D)

        state.update(is3DOpen: true, hasIn3DPanel: false, hasActiveCard: false)
        assertSingleOwner(state, expected: .scene3D)
        XCTAssertNil(state.lockedHost)
    }

    // MARK: - SessionCardKind priority & blocking rules

    func testSessionCardKindPriorityAndBlockingRules() {
        // Real-line acquisition precedes career goal celebration and reports.
        XCTAssertEqual(
            SessionCardKind.active(
                hasRealLineCard: true,
                hasRealStationOffer: true,
                hasLineConfirmation: true,
                hasLessonResult: true,
                hasScenarioEnd: true,
                hasYearEnd: true,
                hasMonthEnd: true,
                hasCareerGoalCelebration: true,
                hasIslandRebuildList: true,
                blocksAutoReports: false
            ),
            .realLineAcquisition
        )

        // Report priority: lessonResult > scenarioEnd > yearEnd > monthEnd > careerGoal > islandRebuild.
        XCTAssertEqual(
            SessionCardKind.active(
                hasRealLineCard: false, hasRealStationOffer: false, hasLineConfirmation: false,
                hasLessonResult: false, hasScenarioEnd: true, hasYearEnd: true, hasMonthEnd: true,
                hasCareerGoalCelebration: true, hasIslandRebuildList: true, blocksAutoReports: false
            ),
            .scenarioEnd
        )
        XCTAssertEqual(
            SessionCardKind.active(
                hasRealLineCard: false, hasRealStationOffer: false, hasLineConfirmation: false,
                hasLessonResult: false, hasScenarioEnd: false, hasYearEnd: true, hasMonthEnd: true,
                hasCareerGoalCelebration: true, hasIslandRebuildList: true, blocksAutoReports: false
            ),
            .yearEnd
        )
        XCTAssertEqual(
            SessionCardKind.active(
                hasRealLineCard: false, hasRealStationOffer: false, hasLineConfirmation: false,
                hasLessonResult: false, hasScenarioEnd: false, hasYearEnd: false, hasMonthEnd: true,
                hasCareerGoalCelebration: true, hasIslandRebuildList: true, blocksAutoReports: false
            ),
            .monthEnd
        )

        // blocksAutoReports defers reports while still permitting player-triggered
        // acquisition / line confirmation cards from 2D side panels.
        XCTAssertNil(
            SessionCardKind.active(
                hasRealLineCard: false, hasRealStationOffer: false, hasLineConfirmation: false,
                hasLessonResult: false, hasScenarioEnd: true, hasYearEnd: true, hasMonthEnd: true,
                hasCareerGoalCelebration: false, hasIslandRebuildList: false, blocksAutoReports: true
            )
        )
        XCTAssertEqual(
            SessionCardKind.active(
                hasRealLineCard: true, hasRealStationOffer: false, hasLineConfirmation: false,
                hasLessonResult: false, hasScenarioEnd: true, hasYearEnd: true, hasMonthEnd: true,
                hasCareerGoalCelebration: true, hasIslandRebuildList: false, blocksAutoReports: true
            ),
            .realLineAcquisition
        )
        XCTAssertEqual(
            SessionCardKind.active(
                hasRealLineCard: false, hasRealStationOffer: false, hasLineConfirmation: true,
                hasLessonResult: false, hasScenarioEnd: true, hasYearEnd: true, hasMonthEnd: true,
                hasCareerGoalCelebration: false, hasIslandRebuildList: false, blocksAutoReports: true
            ),
            .lineConfirmation
        )

        // blocksAllSheets suppresses every modal card when another modal sheet is open.
        XCTAssertNil(
            SessionCardKind.active(
                hasRealLineCard: true, hasRealStationOffer: true, hasLineConfirmation: true,
                hasLessonResult: true, hasScenarioEnd: true, hasYearEnd: true, hasMonthEnd: true,
                hasCareerGoalCelebration: true, hasIslandRebuildList: true,
                blocksAutoReports: false, blocksAllSheets: true
            )
        )
    }

    // MARK: - Source contract tests

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    private func stripLineComments(_ text: String) -> String {
        text.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// Splits `text` into the body of `opening` (top-level declaration ending
    /// at a `}` in column 0) and everything outside that declaration.
    private func splitTopLevelType(_ opening: String, in text: String) throws -> (inside: String, outside: String) {
        let start = try XCTUnwrap(text.range(of: "\n" + opening), opening)
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: start.upperBound..<text.endIndex), opening)
        let inside = String(text[start.lowerBound..<end.upperBound])
        let outside = String(text[..<start.lowerBound]) + String(text[end.upperBound...])
        return (inside, outside)
    }

    /// Decision 1833 (UI-A) source contract:
    /// 1. `shownRealLineOffer`, `lineConfirmation`, and `monthEndReport` (plus
    ///    the other session-driven modal flags) are read ONLY inside
    ///    `GameSessionSheets` across `ContentView.swift` and
    ///    `Map3DPreviewScreen.swift`.
    /// 2. All three hosts (`.flat2D`, `.scene3D`, `.in3DPanel`) mount
    ///    `GameSessionSheets`, and both map stages (`.flat2D`, `.scene3D`)
    ///    mount `GameSessionBanners`.
    func testSessionCardsAreOwnedExclusivelyByGameSessionSheetsInSource() throws {
        let contentView = try source("RailwayGameApp/Views/ContentView.swift")
        let map3DScreen = try source("RailwayGameApp/Views/Map3D/Map3DPreviewScreen.swift")

        let (sheetsBody, outsideContentView) = try splitTopLevelType("struct GameSessionSheets: ViewModifier {", in: contentView)
        let cleanSheets = stripLineComments(sheetsBody)
        let cleanOutsideContentView = stripLineComments(outsideContentView)
        let cleanMap3DScreen = stripLineComments(map3DScreen)

        let sessionOwnedSymbols = [
            "shownRealLineOffer",
            "preparingRealLine",
            "lastLineAcquired",
            "shownRealStationOffer",
            "lineConfirmation",
            "monthEndReport",
            "yearEndYear",
            "scenarioJustEnded",
            "careerGoalCelebrationPending",
        ]

        for symbol in sessionOwnedSymbols {
            XCTAssertTrue(cleanSheets.contains(symbol), "GameSessionSheets must read \(symbol)")
            XCTAssertFalse(
                cleanOutsideContentView.contains(symbol),
                "ContentView outside GameSessionSheets must not read \(symbol) directly"
            )
            XCTAssertFalse(
                cleanMap3DScreen.contains(symbol),
                "Map3DPreviewScreen must not read \(symbol) directly; delegate to GameSessionSheets"
            )
        }

        // Verify no other screen-level view in RailwayGameApp/Views/ mounts or
        // reads shownRealLineOffer / lineConfirmation / monthEndReport outside
        // the card views themselves and MapBuildConfirm's post-confirm check.
        let viewsDir = Self.root.appendingPathComponent("RailwayGameApp/Views")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: viewsDir, includingPropertiesForKeys: nil))
        let allowedCardFiles: [String: Set<String>] = [
            "shownRealLineOffer": ["ContentView.swift"],
            "lineConfirmation": ["ContentView.swift", "LineConfirmationCard.swift", "MapBuildConfirm.swift"],
            "monthEndReport": ["ContentView.swift", "MonthlyReport.swift"],
        ]
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let fileName = url.lastPathComponent
            let clean = stripLineComments(try String(contentsOf: url, encoding: .utf8))
            for (symbol, allowed) in allowedCardFiles where !allowed.contains(fileName) {
                XCTAssertFalse(
                    clean.contains(symbol),
                    "\(fileName) must not read \(symbol); session sheets are hosted exclusively by GameSessionSheets"
                )
            }
        }

        // Verify all three SheetHosts mount GameSessionSheets and both stages mount GameSessionBanners.
        XCTAssertTrue(cleanOutsideContentView.contains(".modifier(GameSessionSheets("))
        XCTAssertTrue(cleanOutsideContentView.contains("host: .flat2D"))
        XCTAssertTrue(cleanOutsideContentView.contains(".modifier(GameSessionBanners("))

        XCTAssertTrue(cleanMap3DScreen.contains(".modifier(GameSessionSheets("))
        XCTAssertTrue(cleanMap3DScreen.contains("host: .scene3D"))
        XCTAssertTrue(cleanMap3DScreen.contains("host: .in3DPanel"))
        XCTAssertTrue(cleanMap3DScreen.contains(".modifier(GameSessionBanners("))
    }

    // MARK: Decision 1866: 3D or 2D

    /// Every combination: 3D only with nothing against it, and the reason
    /// given is the first that holds.
    func testTheStageOfEveryCombination() {
        let both = [false, true]
        var count = 0
        for tutorial in both { for draws in both { for shows in both { for automated in both { for prefers in both { for real in both { for blank in both {
            let stage = MapStage.resolve(prefers3D: prefers, shows3D: shows, isTutorialOrLesson: tutorial, isRealWorldMap: real,
                                         canDraw3D: draws, isAutomatedTest: automated, opensBlankMapIn3D: blank)
            let expected: MapStage = tutorial ? .flat(.tutorial)
                : !draws ? .flat(.no3DDevice)
                : !shows ? .flat(.quality3DOff)
                : automated ? .flat(.automatedTest)
                : !prefers ? .flat(.playerPrefers2D)
                : !real && !blank ? .flat(.blankMap)
                : .scene3D
            XCTAssertEqual(stage, expected)
            count += stage == .scene3D ? 1 : 0
        } } } } } } }
        XCTAssertEqual(count, 3, "a real map either way, a blank one with its switch on")
        XCTAssertTrue(MapStage.opensBlankMapIn3D)
        XCTAssertEqual(MapStage.resolve(prefers3D: true, shows3D: true, isTutorialOrLesson: false, isRealWorldMap: false), .scene3D)
    }

    /// A device whose quality starts at Off (before the A14) stays in 2D.
    func testAnOlderDeviceStaysIn2D() {
        for quality in [Map3DQuality.automatic, .saving, .high, .off] {
            XCTAssertEqual(MapStage.resolve(prefers3D: true, shows3D: quality.shows3D, isTutorialOrLesson: false),
                           quality == .off ? .flat(.quality3DOff) : .scene3D)
        }
    }

    /// `-stage-3d` has a UI test's games open as a player's.
    func testTheLaunchArgumentsOfAnAutomatedRun() {
        XCTAssertFalse(MapStage.isAutomatedTest(arguments: []))
        XCTAssertFalse(MapStage.isAutomatedTest(arguments: ["RailwayGame", "-AppleLanguages", "(en)"]))
        for argument in ["-ui-testing", "-ui-test-3d-models-first", "-screenshot-scene", "-profile-map"] {
            XCTAssertTrue(MapStage.isAutomatedTest(arguments: ["RailwayGame", argument]), argument)
            XCTAssertFalse(MapStage.isAutomatedTest(arguments: ["RailwayGame", argument, "-stage-3d"]), argument)
        }
        XCTAssertEqual(MapStage.playersStageArgument, "-stage-3d")
    }

    /// The 3D map gives way as the player turns 3D off over it, not where it
    /// was opened from a game played in 2D.
    func testTheOpen3DMapGivesWayOnlyToAChange() {
        XCTAssertFalse(MapStage.scene3D.closes3D(openedAs: .scene3D))
        XCTAssertTrue(MapStage.flat(.quality3DOff).closes3D(openedAs: .scene3D))
        XCTAssertTrue(MapStage.flat(.playerPrefers2D).closes3D(openedAs: .scene3D))
        XCTAssertFalse(MapStage.flat(.playerPrefers2D).closes3D(openedAs: .flat(.playerPrefers2D)))
        XCTAssertTrue(MapStage.flat(.quality3DOff).closes3D(openedAs: .flat(.playerPrefers2D)))
        XCTAssertFalse(MapStage.scene3D.closes3D(openedAs: .flat(.playerPrefers2D)))
        for reason in MapStage.Reason.allCases {
            XCTAssertFalse(MapStage.flat(reason).closes3D(openedAs: .flat(reason)))
        }
    }

    @MainActor
    func testADeviceWithout3DIsToldSo() {
        for (language, words) in [(DisplayLanguage.english, "2D map"), (.traditionalChinese, "已改用 2D 地圖"), (.japanese, "2D地図")] {
            let session = GameSession(world: GameWorld.newGame(), language: language)
            session.noteNo3DOnThisDevice()
            XCTAssertEqual(session.message?.kind, .failure)
            XCTAssertTrue(session.message?.text.contains(words) == true, session.message?.text ?? "")
            XCTAssertEqual(session.mapStage(prefers3D: true, quality: .automatic, canDraw3D: false), .flat(.no3DDevice))
        }
    }

    /// The station master's advice over the 3D map goes by the game's hour,
    /// which the 2D map's marks do not keep under it.
    @MainActor
    func testTheAdviceKeepsTheHourOver3D() throws {
        let session = GameSession(world: GameWorld.newGame())
        session.setMap3DOpen(true)
        let before = session.stationMasterRefreshKey
        session.refreshAdviceOverMap3D()
        XCTAssertEqual(session.stationMasterRefreshKey, before, "the same hour")
        try session.world.advance(ticks: 120)
        session.refreshAdviceOverMap3D()
        XCTAssertNotEqual(session.stationMasterRefreshKey, before)
    }

    /// The app asks ``MapStage`` alone, keeps the button's identifier, and
    /// has the station master on the 3D map.
    func testTheAppGoesByTheStage() throws {
        let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views")
        func view(_ file: String) throws -> String {
            try String(contentsOf: views.appendingPathComponent(file), encoding: .utf8)
        }
        let game = try view("ContentView.swift")
        XCTAssertTrue(game.contains("guard stage == .scene3D, !screen.showsMap3D else { return }"))
        XCTAssertTrue(game.contains("canManage: true"))
        XCTAssertFalse(game.contains("openStation:"))
        let screen = try view("Map3D/Map3DPreviewScreen.swift")
        XCTAssertFalse(screen.contains("handBack"))
        XCTAssertTrue(screen.contains("stationMaster: stationMaster(isShown: showsStationMaster)"))
        for file in ["Map3D/Map3DPreviewScreen.swift", "MiniMapView.swift"] {
            XCTAssertTrue(try view(file).contains(".accessibilityIdentifier(\"map3D.close\")"), file)
        }
    }
}
