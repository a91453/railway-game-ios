import Foundation

// ARCHITECTURE decision 381: the start screen's six buttons and two
// capsules. Saved Games and Import a Save became one Saves button, which
// always shows (importing is in its list); Challenges moved into New Game,
// Language into Settings, and Data Sources into Help (and the foot of
// Settings).

/// A button on the start screen, in the order it lists them.
public enum StartMenuEntry: String, CaseIterable, Sendable {
    /// The latest autosave, when there is one.
    case continueGame
    /// The new game's page: a blank map, a real place or a challenge.
    case newGame
    /// The lessons (decision 266).
    case lessons
    /// The demos (decision 135).
    case demoMap
    /// The saves, and importing one from a file.
    case saves
    /// What the player has done across games (decision 181).
    case achievements

    /// The buttons the start screen shows: Continue only with an autosave
    /// to continue; every other one always.
    public static func entries(hasAutosave: Bool) -> [StartMenuEntry] {
        allCases.filter { $0 != .continueGame || hasAutosave }
    }

    /// The buttons in two columns, where the start screen is wide enough
    /// (decision 643, the iPad playtest's A6: on an iPad on its side one
    /// column took the middle third): the ways into a game on the left,
    /// the lesson among them, and the demos, the saves and the
    /// achievements on the right, each in the order of ``entries(hasAutosave:)``.
    public static func columns(hasAutosave: Bool) -> [[StartMenuEntry]] {
        let entries = entries(hasAutosave: hasAutosave)
        let play: Set<StartMenuEntry> = [.continueGame, .newGame, .lessons]
        return [entries.filter { play.contains($0) }, entries.filter { !play.contains($0) }]
    }

    /// The button's identifier, the same in every language, for the UI
    /// tests.
    public var identifier: String {
        switch self {
        case .continueGame: "start.continue"
        case .newGame: "start.newGame"
        case .lessons: "start.lessons"
        case .demoMap: "start.demoMap"
        case .saves: "start.saves"
        case .achievements: "start.achievements"
        }
    }

    /// The Saves button's title.
    public static func savesTitle(in language: DisplayLanguage) -> String {
        language.text("Saves", "存檔")
    }

    /// What the Saves button says under its title: how many saves there
    /// are (the player's own and the earlier autosaves), or, with none,
    /// that one can be imported.
    public static func savesDetail(count: Int, in language: DisplayLanguage) -> String {
        switch count {
        case ...0:
            language.text("Import a save from Files or another device", "從檔案或另一台裝置匯入存檔")
        case 1:
            language.text("1 save, or import one from a file", "1 個存檔，也可以從檔案匯入")
        default:
            language.text("\(count) saves, or import one from a file", "\(count) 個存檔，也可以從檔案匯入")
        }
    }
}

/// Where the start screen's menu (its title, buttons and capsules) stands
/// in the screen's height (decision 643, later: IPAD-HOME-HALF, the AI
/// playtest of 2026-11-23). On an iPad, upright or on its side, and on a
/// Mac, the menu is shorter than the screen and stood at the top, the lower
/// half left empty; there it stands a little above the middle, which reads
/// as the middle. An iPhone keeps it at the top, as it was: the menu all
/// but fills a phone held upright, and one on its side has its own layout.
public enum StartMenuPlacement {
    /// The room above and below the menu at the least, in points: the
    /// start screen's padding.
    public static let margin: Double = 40
    /// The share of the free height above the menu, the rest below: a
    /// little less than half, so the menu sits at the optical middle.
    public static let shareAbove: Double = 0.42

    /// Whether the menu is stood in the screen's height on `device`.
    public static func centres(on device: DeviceFamily) -> Bool {
        device != .iPhone
    }

    /// Whether the menu is stood in the screen's height in `layout`
    /// (decision 1194): wide windows (iPads, Macs, and an unfolded iPhone
    /// Duo) centre the menu optically; narrow windows keep it at the top.
    public static func centres(in layout: WindowLayout) -> Bool {
        layout == .wide
    }

    /// The room above the menu, in points, on a screen `screenHeight`
    /// tall with a menu `menuHeight` tall: ``margin`` on an iPhone and
    /// where the menu fills the screen (it scrolls then, from the top);
    /// otherwise ``margin`` and ``shareAbove`` of the free height, so the
    /// menu and its two margins fill the screen without scrolling.
    public static func roomAbove(screenHeight: Double, menuHeight: Double, on device: DeviceFamily) -> Double {
        roomAbove(screenHeight: screenHeight, menuHeight: menuHeight, in: centres(on: device) ? .wide : .narrow)
    }

    /// The room above the menu, in points, on a screen `screenHeight`
    /// tall with a menu `menuHeight` tall in `layout` (decision 1194).
    public static func roomAbove(screenHeight: Double, menuHeight: Double, in layout: WindowLayout) -> Double {
        guard centres(in: layout) else { return margin }
        let free = screenHeight - menuHeight - 2 * margin
        guard free > 0 else { return margin }
        return margin + free * shareAbove
    }
}

/// A capsule under the start screen's buttons.
public enum StartMenuChip: String, CaseIterable, Sendable {
    /// The help guide, with the data sources and licences in it.
    case help
    /// The settings, with the language at the top.
    case settings

    /// The capsule's identifier, for the UI tests.
    public var identifier: String {
        "start.\(rawValue)"
    }
}

/// The saves' list: its title, and its row that imports a save file.
public enum SaveListText {
    /// The list's title.
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Saves", "存檔")
    }

    /// The import row's title.
    public static func importTitle(in language: DisplayLanguage) -> String {
        language.text("Import from Files", "從檔案匯入")
    }

    /// Under the import row: where a save file comes from, and that it
    /// opens at once.
    public static func importDetail(in language: DisplayLanguage) -> String {
        language.text(
            "A save exported from this or another device. It opens as soon as it is read.",
            "從這台或另一台裝置匯出的存檔，讀取後馬上開始。"
        )
    }

    /// The import row's identifier, for the UI tests.
    public static let importIdentifier = "saves.import"

    /// What VoiceOver says of a row's "⋯" button, which holds what the
    /// row's swipe and long press do.
    public static func rowMenuLabel(in language: DisplayLanguage) -> String {
        language.text("Save Options", "存檔選項")
    }

    /// The row menu's choices: rename (the player's own saves only),
    /// export, and delete, which asks first.
    public enum RowAction: CaseIterable, Sendable {
        case rename, export, delete

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .rename: language.text("Rename", "重新命名")
            case .export: language.text("Export", "匯出")
            case .delete: language.text("Delete", "刪除")
            }
        }

        /// The SF Symbol beside the title.
        public var systemImage: String {
            switch self {
            case .rename: "pencil"
            case .export: "square.and.arrow.up"
            case .delete: "trash"
            }
        }

        /// The choices for `entry`: a save that cannot be read can only be
        /// deleted; an autosave has no name of its own to change.
        public static func available(for entry: SaveLibrary.Entry) -> [RowAction] {
            if entry.problem != nil { return [.delete] }
            return entry.kind == .manual ? [.rename, .export, .delete] : [.export, .delete]
        }
    }

    /// A row's "⋯" button's identifier, for the UI tests.
    public static func rowMenuIdentifier(of entry: SaveLibrary.Entry) -> String {
        "saves.menu.\(entry.id)"
    }

    // MARK: Earlier versions (decision 502)

    /// The row menu's choice that goes back to an earlier version of the
    /// save, shown when it has one.
    public static func earlierVersionsTitle(in language: DisplayLanguage) -> String {
        language.text("Earlier Versions", "之前的版本")
    }

    /// The question over the earlier versions to choose from.
    public static func earlierVersionsQuestion(in language: DisplayLanguage) -> String {
        language.text("Go Back to an Earlier Version?", "回到之前的版本？")
    }

    /// Under the question.
    public static func earlierVersionsDetail(in language: DisplayLanguage) -> String {
        language.text(
            "Each save keeps the last \(SaveLibrary.versionsKept) times it was saved. Saving again keeps the newest too.",
            "每個存檔保留最近 \(SaveLibrary.versionsKept) 次存的內容。之後再存，現在最新的也會留著。"
        )
    }

    /// An earlier version as a choice: "12 min ago · Year 1 · Jan 3 (Wed)
    /// 14:20 · Funds $ 12,345", or why it cannot be loaded.
    public static func versionLabel(of entry: SaveLibrary.Entry, at now: Date, in language: DisplayLanguage) -> String {
        if let problem = entry.problem { return problem.playerMessage(in: language) }
        let ago = entry.savedAgoText(at: now, in: language)
        let game = entry.summary?.dateAndFundsText(in: language)
        return [ago, game].compactMap { $0 }.joined(separator: " · ")
    }

    /// An earlier version's identifier, for the UI tests.
    public static func versionIdentifier(of entry: SaveLibrary.Entry) -> String {
        "saves.version.\(entry.id)"
    }

    // MARK: Choosing several to delete (decision 502)

    /// The saves that can be chosen to delete: the player's own, not the
    /// autosaves of the game played last, which Continue goes on with.
    public static func selectable(_ entries: [SaveLibrary.Entry]) -> [SaveLibrary.Entry] {
        entries.filter { $0.kind == .manual }
    }

    /// The button that starts and ends choosing.
    public static func selectTitle(selecting: Bool, in language: DisplayLanguage) -> String {
        selecting ? language.text("Done", "完成") : language.text("Select", "選取")
    }

    /// Select All, or Deselect All once every one is chosen.
    public static func selectAllTitle(allSelected: Bool, in language: DisplayLanguage) -> String {
        allSelected ? language.text("Deselect All", "取消全選") : language.text("Select All", "全選")
    }

    /// The delete button, with how many are chosen.
    public static func deleteSelectedTitle(_ count: Int, in language: DisplayLanguage) -> String {
        count == 0 ? language.text("Delete", "刪除") : language.text("Delete (\(count))", "刪除（\(count)）")
    }

    /// The warning before they are deleted.
    public static func deleteSelectedQuestion(_ count: Int, in language: DisplayLanguage) -> String {
        count == 1
            ? language.text("Delete 1 save?", "要刪除 1 個存檔嗎？")
            : language.text("Delete \(count) saves?", "要刪除 \(count) 個存檔嗎？")
    }

    /// Under the warning.
    public static func deleteSelectedDetail(in language: DisplayLanguage) -> String {
        language.text(
            "Each one goes with its earlier versions. Deleted saves cannot be brought back.",
            "每個存檔連同之前的版本一起刪除，刪除後無法復原。"
        )
    }

    /// The identifiers, for the UI tests.
    public static let selectIdentifier = "saves.select"
    public static let selectAllIdentifier = "saves.selectAll"
    public static let deleteSelectedIdentifier = "saves.deleteSelected"
    public static let deleteSelectedConfirmIdentifier = "saves.deleteSelected.confirm"
}

/// The way to the data sources and licences (``DataSourceCredits``): a row
/// at the top of Help and one in Settings, since the start screen's Data
/// Sources capsule went (decision 381).
public enum DataSourcesEntry {
    /// The row's title.
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Data Sources and Licences", "資料來源與授權")
    }

    /// Under the row's title in Help.
    public static func detail(in language: DisplayLanguage) -> String {
        language.text(
            "Where the maps, railways and places come from, and the licences they are used under",
            "地圖、鐵路與地名從哪裡來，以及使用的授權"
        )
    }

    /// The row's identifier in Help, for the UI tests.
    public static let helpIdentifier = "help.dataSources"
    /// The row's identifier in Settings, for the UI tests.
    public static let settingsIdentifier = "settings.dataSources"

    /// Whether Help's search, `query`, shows the row: with no search, and
    /// with a search for one of its words in either language.
    public static func shows(matching query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
        guard !words.isEmpty else { return true }
        let haystack = [
            title(in: .english), title(in: .traditionalChinese), title(in: .japanese),
            detail(in: .english), detail(in: .traditionalChinese), detail(in: .japanese),
            "OpenStreetMap OSM ODbL credits copyright attribution 版權 出處 開放資料",
        ].joined(separator: "\n").lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }
}
