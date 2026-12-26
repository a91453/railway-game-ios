import GameCore

/// The game menu's rows (☰, ``GameMenu`` in the app), in their order, and
/// what each shows. The view draws the rows this lists; which row stands
/// where is decided here, where a Linux test reads it.
///
/// Decision 226, later (2026-10-16): the tutorial, the postcard and the
/// achievements stand side by side in one row of the first level (a
/// compact control group), rather than the postcard under More and the
/// achievements under More → Goals. The first level keeps to six rows
/// (``rowsInReach``), with Back to Start third: on a phone on its side
/// the menu shows about six, and an eighth row put Settings out of reach.
public struct GameMenuLayout: Equatable, Sendable {
    /// A row of the menu's first level.
    public enum Row: String, CaseIterable, Sendable {
        case saveGame, saveOptions, backToStart
        /// The ``shortcuts``, side by side in one row.
        case shortcuts
        /// Decision 383: the ``helpRow``, side by side in one row, where
        /// More stood.
        case help
        /// Decision 414: the ``settingsRow``, side by side in one row.
        case settings
    }

    /// Decision 414: one of the last row's items side by side: the idle
    /// mode, then Settings.
    public enum SettingsItem: String, CaseIterable, Sendable {
        /// Decision 648: the train gallery and the 3D city preview, one
        /// tap from the menu rather than inside Settings.
        case ambient, explore, settings
    }

    /// One of the shortcuts side by side in the first level.
    public enum Shortcut: String, CaseIterable, Sendable {
        case tutorial, postcard, achievements
    }

    /// Decision 383: one of the second row's items side by side: Help and
    /// Report a Problem always, then the goals or the sights where the game
    /// has one of them, or More where it has both.
    public enum HelpItem: String, CaseIterable, Sendable {
        case help, report, goals, tourism, more
    }

    /// A row under More.
    public enum MoreRow: String, CaseIterable, Sendable {
        case goals, tourism
    }

    /// How many rows of the first level a phone on its side shows without
    /// scrolling (TestFlight 54.1).
    public static let rowsInReach = 6

    /// How many items one row side by side holds: the system's compact
    /// group shows three.
    public static let itemsInRow = 3

    /// Decision 498 (UI_AUDIT B2): how the rows side by side show their
    /// items.
    public enum ItemStyle: Sendable {
        /// An icon over its title (the system's medium items): where the
        /// screen is tall enough, so Settings, Help and the tutorial are
        /// read rather than guessed.
        case titled
        /// Icons alone (the compact group): on a phone on its side, where
        /// titled rows put the last of the six out of reach.
        case iconsOnly
    }

    /// Decision 498: titled items but at compact height (a phone on its
    /// side), where the menu has some 330 points under the status bar and
    /// the HUD and the titled rows need more (``height(itemStyle:)``).
    public static func itemStyle(compactHeight: Bool) -> ItemStyle {
        compactHeight ? .iconsOnly : .titled
    }

    /// The first level's height in points, near enough to tell where it
    /// fits: a row of one item 44, a row side by side 48 with icons alone
    /// and 72 with titles, 8 between two sections.
    public func height(itemStyle: ItemStyle) -> Double {
        let sideBySide: Set<Row> = [.shortcuts, .help, .settings]
        let rows = sections.joined().reduce(0.0) { height, row in
            height + (!sideBySide.contains(row) ? 44 : itemStyle == .titled ? 72 : 48)
        }
        return rows + Double(max(sections.count - 1, 0)) * 8
    }

    /// The first level, section by section (a divider between two).
    public let sections: [[Row]]
    /// The shortcuts' row, in order.
    public let shortcuts: [Shortcut]
    /// Decision 383: the help row, in order.
    public let helpRow: [HelpItem]
    /// The rows under More; empty when the help row has no More.
    public let moreRows: [MoreRow]
    /// Decision 414: the last row, in order. The idle mode stands beside
    /// Settings rather than in a row of its own, so the first level keeps
    /// its six rows.
    public let settingsRow: [SettingsItem]

    /// `showsGoals`: a game with a challenge or the city's requests
    /// (decisions 86 and 183); `showsTourism`: one with sights (decision
    /// 174).
    ///
    /// Decision 383: Help and Report a Problem were two taps down, under
    /// More; they stand in the first level now, side by side as the
    /// shortcuts do, so the first level keeps its six rows. What More held
    /// besides comes up beside them when it is one row, and stays under
    /// More when it is two.
    public init(showsGoals: Bool, showsTourism: Bool) {
        sections = [
            [.saveGame, .saveOptions, .backToStart],
            [.shortcuts, .help],
            [.settings],
        ]
        shortcuts = [.tutorial, .postcard, .achievements]
        settingsRow = [.ambient, .explore, .settings]
        var more: [MoreRow] = []
        if showsGoals { more.append(.goals) }
        if showsTourism { more.append(.tourism) }
        switch more {
        case []:
            helpRow = [.help, .report]
            moreRows = []
        case [.goals]:
            helpRow = [.help, .report, .goals]
            moreRows = []
        case [.tourism]:
            helpRow = [.help, .report, .tourism]
            moreRows = []
        default:
            helpRow = [.help, .report, .more]
            moreRows = more
        }
    }

    /// Decision 200: why a game with unlimited funds counts no
    /// achievements, at the top of their list; and since 2026-11-14 a game
    /// on the whole of Taiwan, since decision 992 a city's map opened
    /// whole; since decision 2257 one with easier money rules; `nil`
    /// otherwise.
    public static func achievementsNote(unlimitedFunds: Bool, easedRules: Bool = false, wholeTaiwan: Bool = false, wholeMap: Bool = false, in language: DisplayLanguage) -> String? {
        if unlimitedFunds { return language.text("Not counted with unlimited funds.", "資金無限的局不計成就。") }
        if easedRules { return language.text("Not counted while money rules are easier than standard.", "收支規則比標準輕鬆時不計成就。") }
        if wholeTaiwan { return language.text("Not counted on the whole of Taiwan.", "全台灣地圖不計成就。") }
        if wholeMap { return language.text("Not counted on a map opened whole.", "整張全開的地圖不計成就。") }
        return nil
    }
}

/// Decision 229, later (2026-10-16): the map's own button that opens this
/// game's 3D map, beside the zoom buttons, so it is one tap away rather
/// than in the settings.
public enum Map3DShortcut {
    /// Whether the button shows: with the zoom buttons (they give way
    /// beside a wide card on a phone, and it with them), and not while the
    /// tutorial runs, whose steps would be left behind under the 3D map.
    public static func isShown(zoomButtonsShow: Bool, tutorialRuns: Bool) -> Bool {
        zoomButtonsShow && !tutorialRuns
    }
}
