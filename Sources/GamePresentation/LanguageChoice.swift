/// The start screen's language menu (ARCHITECTURE decision 257): follow the
/// iPhone's languages, or always English, Traditional Chinese or Japanese
/// (decision 1034).
///
/// iOS shows an app's language row in Settings only when the device lists
/// two or more languages, so the game offers the choice itself. The choice
/// is the app's own `AppleLanguages` override, the same value iOS Settings
/// writes there; iOS reads it when the app launches, so it takes effect from
/// the next launch.
public enum LanguageChoice: CaseIterable, Hashable, Sendable {
    case system
    case english
    case traditionalChinese
    case japanese

    /// The choice an app's `AppleLanguages` override (nil when it has none)
    /// stands for.
    public init(appleLanguages: [String]?) {
        guard let first = appleLanguages?.first else {
            self = .system
            return
        }
        switch DisplayLanguage(localization: first) {
        case .english: self = .english
        case .traditionalChinese: self = .traditionalChinese
        case .japanese: self = .japanese
        }
    }

    /// The app's `AppleLanguages` override for this choice; nil removes it,
    /// so the app follows the iPhone again.
    public var appleLanguages: [String]? {
        switch self {
        case .system: nil
        case .english: ["en"]
        case .traditionalChinese: ["zh-Hant"]
        case .japanese: ["ja"]
        }
    }

    /// The menu's name for the choice: each language in itself, so a player
    /// who cannot read the current one still finds theirs.
    /// The first choice names the device the game runs on (decision 643).
    public func title(in language: DisplayLanguage, on device: DeviceFamily) -> String {
        switch self {
        case .system: language.text("Same as \(device.name)", "跟隨 \(device.name)")
        case .english: "English"
        case .traditionalChinese: "繁體中文"
        case .japanese: "日本語"
        }
    }

    /// Whether choosing this, in place of `current` while the game shows
    /// `shown`, may change the language, so the player is told to reopen
    /// the game.
    public func needsRestart(from current: LanguageChoice, showing shown: DisplayLanguage) -> Bool {
        guard self != current else { return false }
        switch self {
        case .system: return true
        case .english: return shown != .english
        case .traditionalChinese: return shown != .traditionalChinese
        case .japanese: return shown != .japanese
        }
    }

    /// What the player is told after choosing this: the game changes
    /// language the next time it opens. The note on reopening is in the
    /// shown language (decision 1416: Japanese read it in English).
    public func restartNote(in language: DisplayLanguage, on device: DeviceFamily) -> String {
        // Decision 1423: how to reopen it, in the language shown. Written
        // `in: .english` inside the English sentence, Japanese put the
        // English words into its own sentence.
        let reopen = device.reopenNote(in: language)
        switch self {
        case .system:
            return language.text(
                "The game will use the \(device.name)'s language the next time it opens. \(reopen)",
                "下次開啟遊戲時會跟隨 \(device.name) 的語言。\(reopen)"
            )
        case .english, .traditionalChinese, .japanese:
            return language.text(
                "The game will be in \(title(in: language, on: device)) the next time it opens. \(reopen)",
                "下次開啟遊戲時會換成\(title(in: language, on: device))。\(reopen)"
            )
        }
    }
}
