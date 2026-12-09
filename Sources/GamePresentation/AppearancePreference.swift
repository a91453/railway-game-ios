import Foundation

/// Decision 1261: the game's colours, chosen in the settings and in the new
/// game's options, as the Android version's appearance setting: the light
/// Daylight Route Map, the dark Night Control Room, or the device's own
/// light or dark. Kept on the device for every game (`@AppStorage`), never
/// in a save. The raw values are the app's `AlongAppearance` cases.
public enum AppearancePreference: String, CaseIterable, Hashable, Sendable {
    case system
    case daylightTransit
    case slateCockpit

    /// `UserDefaults` / `@AppStorage` key.
    public static let key = "alongAppearance"

    /// A device that never chose follows its own light or dark, as before.
    public static let standard = AppearancePreference.system

    /// The order the cards stand in: the two looks, then the device's own.
    public static let shownOrder: [AppearancePreference] = [.daylightTransit, .slateCockpit, .system]

    /// The saved choice in `defaults`, or ``standard``.
    public static func saved(in defaults: UserDefaults = .standard) -> AppearancePreference {
        defaults.string(forKey: key).flatMap(AppearancePreference.init(rawValue:)) ?? standard
    }

    /// `accessibilityIdentifier` of the choice's card: `<screen>.appearance.<raw value>`.
    public func identifier(on screen: String) -> String {
        "\(screen).appearance.\(rawValue)"
    }

    /// Whether the choice forces the dark look (`nil`: the device decides).
    public var isDark: Bool? {
        switch self {
        case .system: nil
        case .daylightTransit: false
        case .slateCockpit: true
        }
    }

    public var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .daylightTransit: "sun.max.fill"
        case .slateCockpit: "moon.stars.fill"
        }
    }

    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .system: language.text("Match Device", "跟隨系統")
        case .daylightTransit: language.text("Daylight Route Map", "日光路線圖")
        case .slateCockpit: language.text("Night Control Room", "夜間行控")
        }
    }

    public func detail(in language: DisplayLanguage) -> String {
        switch self {
        case .system: language.text("Light or dark with your device.", "隨裝置的淺色或深色切換。")
        case .daylightTransit: language.text("Light, like a printed route map.", "淺色，像印好的路線圖。")
        case .slateCockpit: language.text("Dark, easy on the eyes at night.", "深色，夜裡看不刺眼。")
        }
    }

    public static func settingTitle(in language: DisplayLanguage) -> String {
        language.text("Appearance", "外觀")
    }

    public static func footer(in language: DisplayLanguage) -> String {
        language.text(
            "Changes the game's colours at once, for every game on this device.",
            "立即套用，這台裝置上的每一局都一樣。"
        )
    }
}
