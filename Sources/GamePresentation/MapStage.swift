import Foundation
import GameCore

/// Decision 1866 (UI-E): the map a game is played on. The 3D map is the main
/// one; the 2D map under it is the tutorial's, and the way out for a device or
/// a player that does without 3D. Only here is it decided: the app asks as a
/// game opens and as the settings change, and never works it out for itself.
///
/// To go back to games opening in 2D, turn
/// ``Map3DPlayableSettings/defaultStartIn3D`` off; for blank maps alone,
/// ``opensBlankMapIn3D``.
public enum MapStage: Equatable, Hashable, Sendable {
    case scene3D
    case flat(Reason)

    /// Why a game is played on the 2D map.
    public enum Reason: String, CaseIterable, Equatable, Hashable, Sendable {
        /// The tutorial or a lesson, whose steps point at the 2D map's
        /// controls.
        case tutorial
        /// The device could not make the 3D picture.
        case no3DDevice
        /// 3D Quality is Off (as an older device starts,
        /// ``Map3DQuality/startingChoice(gpuFamily:)``).
        case quality3DOff
        /// A UI test, a screenshot run or a benchmark, which opens the 3D
        /// map itself (``isAutomatedTest(arguments:)``).
        case automatedTest
        /// The player turned "Start Games in 3D" off.
        case playerPrefers2D
        /// A blank map, while ``opensBlankMapIn3D`` is off.
        case blankMap
    }

    /// Whether a blank map opens in 3D as a real-world one does: a switch of
    /// its own.
    public static let opensBlankMapIn3D = true

    /// The map a game is played on. A game with no line yet is no exception
    /// (before, decision 1782 kept it in 2D): its first line is laid, picked
    /// and opened on the 3D map, and the station master is there to say how.
    public static func resolve(
        prefers3D: Bool,
        shows3D: Bool,
        isTutorialOrLesson: Bool,
        isRealWorldMap: Bool = true,
        canDraw3D: Bool = true,
        isAutomatedTest: Bool = false,
        opensBlankMapIn3D: Bool = MapStage.opensBlankMapIn3D
    ) -> MapStage {
        if isTutorialOrLesson { return .flat(.tutorial) }
        if !canDraw3D { return .flat(.no3DDevice) }
        if !shows3D { return .flat(.quality3DOff) }
        if isAutomatedTest { return .flat(.automatedTest) }
        if !prefers3D { return .flat(.playerPrefers2D) }
        if !isRealWorldMap, !opensBlankMapIn3D { return .flat(.blankMap) }
        return .scene3D
    }

    /// Whether the 3D map, opened while the stage was `opened`, gives way to
    /// the 2D map now that it is `self`: the player has just chosen 2D in the
    /// settings. Not when it was opened from the 2D map as it still is.
    public func closes3D(openedAs opened: MapStage) -> Bool {
        self != .scene3D && self != opened
    }

    // MARK: The UI tests' own launch arguments

    /// Makes a UI test's games open as a player's do (``scene3D`` too),
    /// where a test's otherwise stay in 2D.
    public static let playersStageArgument = "-stage-3d"

    /// Whether the app was launched with `arguments` by a UI test, a
    /// screenshot run or a profile, whose games stay in 2D until the test
    /// opens the 3D map; not with ``playersStageArgument``.
    public static func isAutomatedTest(arguments: [String]) -> Bool {
        !arguments.contains(playersStageArgument) && arguments.contains {
            $0.hasPrefix("-ui-test") || $0.hasPrefix("-screenshot") || $0.hasPrefix("-profile-")
        }
    }
}

extension GameSession {
    /// Decision 1866: the map this game is played on (``MapStage``).
    public func mapStage(prefers3D: Bool, quality: Map3DQuality, canDraw3D: Bool = true, isAutomatedTest: Bool = false) -> MapStage {
        MapStage.resolve(
            prefers3D: prefers3D,
            shows3D: quality.shows3D,
            isTutorialOrLesson: tutorial != nil || lesson != nil,
            isRealWorldMap: Map3DPlayableSettings.isRealWorldMap(world),
            canDraw3D: canDraw3D,
            isAutomatedTest: isAutomatedTest
        )
    }

    /// Decision 1866: says why the 2D map came up in place of the 3D one,
    /// which this device could not draw.
    public func noteNo3DOnThisDevice() {
        message = StatusMessage(kind: .failure, text: language.text(
            "3D isn't available on this device, so you're on the 2D map.",
            "這台裝置無法顯示 3D，已改用 2D 地圖。"
        ))
    }
}

/// Decision 1833 (UI-A): Which presentation layer currently owns session-driven
/// modal cards (monthly/year-end reports, challenge and lesson results,
/// real-line and real-station offers, new-line confirmation, career goal
/// celebration, island rebuild prompt, and route hint).
///
/// Exactly one host owns session cards at any instant so a sheet on the 2D
/// root underneath the 3D full-screen cover never competes with or dismisses
/// the 3D map, and a card triggered from inside a panel opened over 3D stacks
/// cleanly above that panel instead of colliding with it on the 3D root.
public enum SheetHost: String, CaseIterable, Equatable, Hashable, Sendable {
    /// The 2D root (`ContentView`) owns session cards when the 3D map is closed.
    case flat2D
    /// The 3D full-screen map (`Map3DPreviewScreen`) owns session cards when 3D
    /// is open without an inner panel sheet covering it.
    case scene3D
    /// An inner panel sheet opened over 3D (for example Lines or Station) owns
    /// session cards so offers and confirmations present cleanly over it.
    case in3DPanel

    /// The host that matches the current stage layout when no active card locks
    /// ownership to an existing presenter.
    public static func desired(is3DOpen: Bool, hasIn3DPanel: Bool) -> SheetHost {
        guard is3DOpen else { return .flat2D }
        return hasIn3DPanel ? .in3DPanel : .scene3D
    }

    /// Resolves the single authoritative host, keeping ownership pinned to
    /// `locked` while a card is active (`hasActiveCard == true`) so rapid panel
    /// or 3D transitions cannot mount the same card twice or drop it
    /// mid-dismissal.
    public static func resolve(
        is3DOpen: Bool,
        hasIn3DPanel: Bool,
        hasActiveCard: Bool,
        locked: SheetHost?
    ) -> SheetHost {
        if hasActiveCard, let locked {
            return locked
        }
        return desired(is3DOpen: is3DOpen, hasIn3DPanel: hasIn3DPanel)
    }

    /// Which map stage renders non-blocking session overlays (the new train
    /// arrival card, bought-line opening banner, and high-speed guardrail
    /// banner): over the 3D map while it is open, otherwise over the 2D map.
    public static func overlayHost(is3DOpen: Bool) -> SheetHost {
        is3DOpen ? .scene3D : .flat2D
    }
}

/// Pure state machine tracking which ``SheetHost`` currently owns modal session
/// cards and locking ownership until the active card closes or the locked host
/// finishes dismissing.
public struct SheetHostState: Equatable, Hashable, Sendable {
    /// The single host currently allowed to present modal session cards.
    public private(set) var activeHost: SheetHost
    /// Non-nil while a session card is presented: holds ownership on the host
    /// that started presenting it until the card closes.
    public private(set) var lockedHost: SheetHost?

    public init(is3DOpen: Bool = false, hasIn3DPanel: Bool = false) {
        self.activeHost = SheetHost.desired(is3DOpen: is3DOpen, hasIn3DPanel: hasIn3DPanel)
        self.lockedHost = nil
    }

    /// Updates the active host from the latest stage flags and card activity.
    ///
    /// - While `hasActiveCard` is `true`, ownership stays pinned to the first
    ///   host that took the card (`lockedHost`) until `hasActiveCard` becomes
    ///   `false` (preventing duplicate sheets or dropped presentations when an
    ///   in-3D panel closes right after tapping Acquire / Open Line).
    /// - Once `hasActiveCard` is `false`, any lock clears and ownership moves
    ///   to `SheetHost.desired(is3DOpen:hasIn3DPanel:)`.
    @discardableResult
    public mutating func update(
        is3DOpen: Bool,
        hasIn3DPanel: Bool,
        hasActiveCard: Bool
    ) -> SheetHost {
        let nextDesired = SheetHost.desired(is3DOpen: is3DOpen, hasIn3DPanel: hasIn3DPanel)
        if hasActiveCard {
            if let lockedHost {
                activeHost = lockedHost
            } else {
                lockedHost = nextDesired
                activeHost = nextDesired
            }
        } else {
            lockedHost = nil
            activeHost = nextDesired
        }
        return activeHost
    }

    /// Releases `host` after its SwiftUI presentation finishes dismissing
    /// (`onDismiss`), so a card that is still pending (such as a real-line
    /// offer still preparing after the player closed the 3D panel) transfers
    /// cleanly to the remaining live host instead of being stranded.
    @discardableResult
    public mutating func hostDidDismiss(
        _ host: SheetHost,
        is3DOpen: Bool,
        hasIn3DPanel: Bool,
        hasActiveCard: Bool
    ) -> SheetHost {
        if lockedHost == host {
            lockedHost = nil
        }
        return update(is3DOpen: is3DOpen, hasIn3DPanel: hasIn3DPanel, hasActiveCard: hasActiveCard)
    }

    /// Returns `true` for the single host that currently owns modal session
    /// cards.
    public func ownsSheets(_ candidate: SheetHost) -> Bool {
        activeHost == candidate
    }
}

/// Priority-ordered modal session cards coordinated through ``SheetHost``.
/// Presenting at most one card at a time guarantees a single SwiftUI presenter
/// never collides two `.sheet` modifiers simultaneously.
public enum SessionCardKind: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case realLineAcquisition
    case realStationOffer
    case lineConfirmation
    case lessonResult
    case scenarioEnd
    case yearEnd
    case monthEnd
    case careerGoal
    case islandRebuild

    public var id: Self { self }

    /// Chooses the single modal session card eligible to present right now, or
    /// `nil` if none should present.
    ///
    /// - Parameters:
    ///   - blocksAutoReports: `true` when an open side panel on 2D defers
    ///     auto-triggered reports (`scenarioEnd`, `yearEnd`, `monthEnd`) until
    ///     the panel closes, while still allowing player-triggered acquisition
    ///     and line-confirmation cards.
    ///   - blocksAllSheets: `true` when the active host already presents an
    ///     unrelated modal sheet or full-screen cover (such as Settings on 2D
    ///     or Camera Spots / Snapshot on 3D) or is itself dismissing.
    public static func active(
        hasRealLineCard: Bool,
        hasRealStationOffer: Bool,
        hasLineConfirmation: Bool,
        hasLessonResult: Bool,
        hasScenarioEnd: Bool,
        hasYearEnd: Bool,
        hasMonthEnd: Bool,
        hasCareerGoalCelebration: Bool,
        hasIslandRebuildList: Bool,
        blocksAutoReports: Bool,
        blocksAllSheets: Bool = false
    ) -> SessionCardKind? {
        guard !blocksAllSheets else { return nil }
        if hasRealLineCard { return .realLineAcquisition }
        if hasRealStationOffer { return .realStationOffer }
        if hasLineConfirmation { return .lineConfirmation }
        if hasLessonResult { return .lessonResult }
        if !blocksAutoReports {
            if hasScenarioEnd { return .scenarioEnd }
            if hasYearEnd { return .yearEnd }
            if hasMonthEnd { return .monthEnd }
        }
        if hasCareerGoalCelebration { return .careerGoal }
        if hasIslandRebuildList { return .islandRebuild }
        return nil
    }
}

/// Decision 1840 (UI-B): how the 3D map lays its controls out on a screen, so
/// the company can be run there without going back to the 2D map. The same
/// breakpoints as the Android app's `AdaptiveHudPolicy` (680 and 480 points,
/// a side panel of at most 380 points and 45 % of the width), but a low
/// window is looked at first: an iPhone on its side is a phone however wide.
public struct MapStageHUD: Equatable, Hashable, Sendable {
    public enum Mode: String, CaseIterable, Equatable, Hashable, Sendable {
        /// A narrow, tall window (an iPhone upright, an unfolded Duo, an
        /// iPad's narrow Split View): the tools in a row at the bottom, every
        /// panel a sheet that rises to half the screen and pulls up.
        case portraitPhone
        /// A low window (an iPhone on its side): the tools in a column down
        /// the trailing edge, the small map at the bottom leading corner.
        case landscapePhone
        /// An iPad or another wide window: the tools in a floating bar at the
        /// bottom, the panels used with the map at its trailing side.
        case wide
    }

    /// From this width a panel stands beside the map
    /// (``SidePanelWidth/trailingMinimumWidth``).
    public static let wideMinimumWidth = SidePanelWidth.trailingMinimumWidth
    /// Under this height a window is a phone on its side.
    public static let regularMinimumHeight: Double = 480

    public let mode: Mode

    public init(mode: Mode) {
        self.mode = mode
    }

    /// The layout of a window `width` by `height` points, its safe area
    /// included.
    public init(width: Double, height: Double) {
        mode = Self.mode(width: width, height: height)
    }

    public static func mode(width: Double, height: Double) -> Mode {
        if height < regularMinimumHeight { return .landscapePhone }
        return width < wideMinimumWidth ? .portraitPhone : .wide
    }

    // MARK: Geometry quantization

    /// Decision 1857: rounds a measured UI length to whole points (`0` for
    /// non-finite or negative values) so sub-pixel floating-point drift (such
    /// as `466.0` vs `466.0000000000001` on 3× screens) cannot bounce an
    /// `onGeometryChange` state back and forth.
    public static func quantizedLength(_ value: Double) -> Double {
        guard value.isFinite, value > 0 else { return 0 }
        return value.rounded()
    }

    /// Decision 1857: whole-point quantized width and height.
    public static func quantizedSize(width: Double, height: Double) -> (width: Double, height: Double) {
        (quantizedLength(width), quantizedLength(height))
    }

    /// Decision 1857: whole-point quantized edge insets, clamped to `>= 0`.
    public static func quantizedInsets(
        top: Double, leading: Double, bottom: Double, trailing: Double
    ) -> (top: Double, leading: Double, bottom: Double, trailing: Double) {
        (
            quantizedLength(top),
            quantizedLength(leading),
            quantizedLength(bottom),
            quantizedLength(trailing)
        )
    }

    // MARK: The five tools

    /// The dock's five tools, in their order: the Android app's (decision
    /// D7). Finance is the cash at the top.
    public enum Tool: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
        case lines
        case stations
        case build
        case trains
        case camera

        public var id: Self { self }

        /// Stable for the UI tests.
        public var accessibilityIdentifier: String { "map3D.manage.\(rawValue)" }

        public var symbolName: String {
            switch self {
            case .lines: "point.topleft.down.to.point.bottomright.curvepath"
            case .stations: "building.columns.fill"
            case .build: "hammer.fill"
            case .trains: "tram.fill"
            case .camera: "camera.fill"
            }
        }

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .lines: language.text("Lines", "路線")
            case .stations: language.text("Stations", "車站")
            case .build: language.text("Build", "建造")
            case .trains: language.text("Trains", "列車")
            case .camera: language.text("View", "鏡頭")
            }
        }

        /// Whether it unfolds a row of its own controls instead of opening a
        /// panel.
        public var unfolds: Bool { self == .build || self == .camera }
    }

    /// A finger's target, in points.
    public static let minimumTouchTarget: Double = 44
    /// From this much larger text the tools show their icons alone.
    public static let iconOnlyTextScale: Double = 1.3

    /// Whether the tools show icons alone, their names said by VoiceOver and
    /// the Large Content Viewer: at the accessibility text sizes, or once the
    /// text is ``iconOnlyTextScale`` times its usual size.
    public static func showsIconsOnly(isAccessibilitySize: Bool, textScale: Double) -> Bool {
        isAccessibilitySize || textScale >= iconOnlyTextScale
    }

    /// The tools stand in a column down the trailing edge, not in a row.
    public var toolsInColumn: Bool { mode == .landscapePhone }

    /// The small map stands at the leading side, clear of the tools' column.
    public var miniMapLeads: Bool { mode == .landscapePhone }

    /// The cash, the requests, the news and the menu get a row of their own
    /// under the clock, which a narrow window has no room beside.
    public var companyBarHasOwnRow: Bool { mode == .portraitPhone }

    /// Decision 2572: and where it does not fit between the corners: on a
    /// small phone on its side with larger text, the row was wider than the
    /// screen and both its ends were cut off. `safeWidth` is the map's,
    /// `bar` and `corner` what the bar and the clock's corner take
    /// (`bar` is `0` before it is measured).
    public func companyBarHasOwnRow(safeWidth: Double, bar: Double, corner: Double) -> Bool {
        if companyBarHasOwnRow { return true }
        guard bar > 0, safeWidth > 0 else { return false }
        return 2 * HUDMargins.edge + Self.mapButtonWidth + Self.topRowGap + bar + Self.topRowGap + corner > safeWidth
    }

    /// The least between the top row's three parts.
    public static let topRowGap: Double = 8
    /// The button back to the 2D map at the usual text size (measured on an
    /// iPhone SE on its side, decision 2572: 80.5, and 96 at the largest).
    public static let mapButtonWidth: Double = 80
    /// The least the clock's corner takes at the usual text size: its words
    /// on two lines (measured there: 160 with some room, 205 on one line);
    /// and beside the speed while a vehicle is followed.
    public static let clockCornerWidth: Double = 150
    public static let joinedClockCornerWidth: Double = 280

    // MARK: The top middle (decision 2558)

    /// Where the place the map looks towards ("往○○") is named.
    public enum AheadLabelPlace: Equatable, Sendable {
        /// At the top edge, in the middle.
        case topEdge
        /// Hung under the company bar, which has the top middle.
        case underCompanyBar
    }

    /// One thing at a time in the top middle: the label was drawn under the
    /// company bar at the same height, and its words showed through the glass
    /// (an iPad, the owner's report). `nil`: not at all, while something else
    /// has the middle (`middleIsTaken`), or a message stands where the label
    /// would hang.
    public static func aheadLabelPlace(hasCompanyBar: Bool, middleIsTaken: Bool, showsMessage: Bool) -> AheadLabelPlace? {
        if middleIsTaken { return nil }
        guard hasCompanyBar else { return .topEdge }
        return showsMessage ? nil : .underCompanyBar
    }

    // MARK: The top leading corner (decision 2303)

    /// Whether Build stands in the corner too: only where there are no five
    /// tools to build with, and it leads to the 2D map's (the tutorial, or a
    /// map only looked at). Beside the dock it was a second Build under
    /// another name.
    public static func cornerHasBuild(canManage: Bool, isTutorial: Bool) -> Bool {
        !canManage || isTutorial
    }

    /// Whether the photo mode and what goes with it stand in the corner: not
    /// while the dock holds them under its camera, nor while building, when
    /// the dock is away: on a phone on its side their column pushed the
    /// messages down onto the building bar's words.
    public static func cornerHasLookButtons(offersThem: Bool, showsDock: Bool, isBuilding: Bool) -> Bool {
        offersThem && !showsDock && !isBuilding
    }

    /// `text`, in `language`, with the 2D map's Build, 「建設」, named as the
    /// dock names its own, 「建造」. In English and Japanese the two have one
    /// name (in Japanese 「建設」).
    public static func namingTheDocksBuild(_ text: String, in language: DisplayLanguage) -> String {
        guard language == .traditionalChinese else { return text }
        return text.replacing("「建設」", with: "「\(Tool.build.title(in: .traditionalChinese))」")
    }

    // MARK: Following and driving (decision 1903)

    /// Decision 1903: which of the map's own controls stay while the camera
    /// follows a vehicle or the player drives: those that build, mark places
    /// or change the picture are put away, so the view out of the train is
    /// clear, and are back as soon as it is let go.
    public struct OwnControls: Equatable, Hashable, Sendable {
        /// Build, the photo mode, the camera spots, the overview style and
        /// the Spotter TV, and the network overview's round button by the
        /// small map, which the button at the top does too.
        public let showsTools: Bool
        /// The clock and the place stand in one card beside the speed, the
        /// frame rate small under them: one low row on a phone on its side.
        public let joinsClockToSpeed: Bool
    }

    public func ownControls(isFollowing: Bool, isDriving: Bool) -> OwnControls {
        let rides = isFollowing || isDriving
        return OwnControls(showsTools: !rides, joinsClockToSpeed: rides && mode == .landscapePhone)
    }

    /// Decision 1903: the followed train's speed and limits stand in its
    /// follow bar, not over it. An upright phone's bar has no room for them.
    public var joinsSpeedToBar: Bool { mode != .portraitPhone }

    // MARK: The compass (decision 1997)

    /// Where the compass stands in the top leading corner. It comes and goes
    /// as the map is turned, so in none of them does it push the map's other
    /// buttons.
    public enum CompassPlace: CaseIterable, Equatable, Hashable, Sendable {
        /// Under the network overview and Build, whose column nothing stands
        /// under.
        case underButtons
        /// Beside the photo mode and the camera spots, while the dock is away
        /// and they stand in that column: under them it would be far down.
        case besideLookButtons
        /// A row of its own under the company bar, which is right under the
        /// column on an upright phone.
        case ownRow
    }

    /// Decision 1997: the compass is on the map itself whenever the map is
    /// turned from north, with the dock or without; `nil` while it is not
    /// there: facing north, while a vehicle is followed or driven, whose
    /// camera keeps its own way round, and in a clean screenshot.
    /// `hasLookButtons`: the photo mode and what goes with it stand in the
    /// top leading corner, not in the dock.
    public func compassPlace(
        facesNorth: Bool, isFollowing: Bool, isDriving: Bool, hasLookButtons: Bool, isScreenshotClean: Bool
    ) -> CompassPlace? {
        guard !facesNorth, !isFollowing, !isDriving, !isScreenshotClean else { return nil }
        // A phone on its side has them beside the column, not in it.
        if mode == .landscapePhone { return .underButtons }
        if hasLookButtons { return .besideLookButtons }
        return companyBarHasOwnRow ? .ownRow : .underButtons
    }

    /// What the stations tool opens.
    public enum StationsAction: Equatable, Sendable {
        /// The station panel: the picked station's, or its list to choose
        /// one from.
        case panel
        /// No station yet: the building tools, so no empty page opens.
        case build
    }

    public static func stationsAction(stationCount: Int) -> StationsAction {
        stationCount > 0 ? .panel : .build
    }

    // MARK: Panels

    /// The panels as the layout sees them.
    public enum PanelKind: CaseIterable, Equatable, Sendable {
        /// The list of lines.
        case linesList
        /// One line's own page (decision 745: too much for a narrow panel).
        case linePage
        case station
        /// Every other panel, which the map is not used with.
        case other
    }

    /// Whether a panel stands at the trailing side, the map in sight beside
    /// it, rather than over the map as a sheet.
    public func standsBeside(_ panel: PanelKind) -> Bool {
        switch (mode, panel) {
        case (.portraitPhone, _), (_, .linePage), (_, .other): false
        case (.wide, .linesList), (.wide, .station): true
        case (.landscapePhone, .linesList): true
        // Decision 746: a station's figures need more than a phone's panel.
        case (.landscapePhone, .station): false
        }
    }

    /// How wide a panel beside the map is, for a safe area `safeWidth`
    /// points wide (``SidePanelWidth/panel(screenWidth:compactHeight:)``).
    public func sidePanelWidth(safeWidth: Double) -> Double {
        SidePanelWidth.panel(screenWidth: safeWidth, compactHeight: mode == .landscapePhone)
    }
}

extension CameraRequest {
    /// How much wider than ``region`` the 3D camera shows, so its ends are
    /// not at the screen's edges.
    static let regionRoom = 1.3

    /// Decision 1840: how far a 3D camera with a view `viewport` points stands
    /// to show ``region`` whole; `nil` for a place alone, which keeps the
    /// distance.
    public func distance3D(viewport: (width: Float, height: Float)) -> Float? {
        guard let region else { return nil }
        let units = Double(WorldCoordinate.unitsPerMetre)
        let across = (region.maxX - region.minX) / units
        let down = (region.maxY - region.minY) / units
        let shape = Double(max(viewport.height, 1)) / Double(max(viewport.width, 1))
        let shown = max(down, across * shape) * Self.regionRoom
        let distance = Float(shown / (2 * tan(Double(Map3DCamera.fieldOfView) / 2)))
        return min(max(distance, Map3DCamera.nearest), Map3DCamera.farthest)
    }
}

extension GameSession {
    /// Decision 1840: tells the panels open over the 3D map, which read
    /// ``world``, that it changed since they were last told. The 2D map's
    /// views are otherwise told only as the 3D map closes
    /// (``setMap3DOpen(_:)``), and a panel would keep the figures it opened
    /// with. Called while a panel is open: after a command, and about once a
    /// second as the game runs.
    public func refreshPanelsOverMap3D() {
        guard isMap3DOpen, panelsOverMap3DRevision != worldRevision else { return }
        panelsOverMap3DRevision = worldRevision
        notifyWorldChanged()
    }

    /// Decision 1866: the game's hour, for the station master's advice over
    /// the 3D map (``stationMasterRefreshKey``), which the 2D map's marks
    /// otherwise keep and which waits under it.
    public func refreshAdviceOverMap3D() {
        guard isMap3DOpen else { return }
        let hour = world.clock.now.seconds / GameTime.secondsPerHour
        if hour != adviceHour { adviceHour = hour }
    }
}

#if DEBUG
extension GameSession {
    /// Decision 1833 (UI-A): UI test helper that populates ``monthEndReport``
    /// on the current world (including demo maps where `closeMonth` normally
    /// suppresses automatic popups) and pauses the clock, exercising the full
    /// `GameSessionSheets` presentation flow over 3D.
    public func triggerMonthEndReportForUITest() {
        let today = world.clock.now.seconds / GameTime.secondsPerDay
        let month = max(0, GameCalendar.monthIndex(ofDay: today))
        guard let report = MonthlyReport.make(month: month, in: world, baseline: news.baseline) else { return }
        lastMonthReport = report
        monthEndReport = report
        pauseForEvent()
    }
}
#endif
