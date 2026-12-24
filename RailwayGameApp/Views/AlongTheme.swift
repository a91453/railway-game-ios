import GamePresentation
import SwiftUI
import UIKit

/// Theme appearance mode matching Android's ``AlongTheme`` options:
/// adaptive system appearance, Daylight Transit (light), or Slate Cockpit (dark).
enum AlongAppearance: String, CaseIterable, Sendable {
    case system
    case daylightTransit
    case slateCockpit
}

/// Colour tokens bridging the deep Slate Cockpit hierarchy (`#0A121A`–`#182B3E`)
/// with AlongTheLine's signature railway identity (`#262C57` ink, `#0D766A`/`#45D3C0`
/// railway teal, `#FFC86B` warm station gold, and `#EEF1F6`/`#FAFBFD` daylight paper).
///
/// Semantic discipline:
/// - Gold (`accentGoldCta`): strictly primary action CTAs and active construction mode.
/// - Railway Teal (`accentTeal`): selected states, active tab underlines, and focused toggles.
/// - Status colours (`statusGreen`, `statusOrange`, `statusRed`, `statusNeutral`) pair
///   text tokens with dedicated tinted pill backgrounds keeping WCAG AA contrast.
///
/// Decision 1945: ``Theme``'s dark colours are these, token for token, and the dark
/// teal is the app's own tint (the `AccentColor` asset, the icon's and the map's track
/// teal), so a screen that uses both shows one dark palette. `ThemeContrastTests` holds
/// the two together and every text colour to 4.5:1 on every surface here.
struct AlongColors: Sendable {
    let canvasBackdrop: Color
    let surfaceHud: Color
    let surfaceCard: Color
    let surfaceInset: Color
    let surfaceChip: Color
    let borderSubtle: Color
    let borderStrong: Color
    let divider: Color
    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    let accentTeal: Color
    let onAccentTeal: Color
    let accentAmber: Color
    let onAccentAmber: Color
    let accentGoldCta: Color
    let onAccentGoldCta: Color
    let statusGreen: Color
    let statusGreenBg: Color
    let statusRed: Color
    let statusRedBg: Color
    let statusOrange: Color
    let statusOrangeBg: Color
    let statusNeutral: Color
    let statusNeutralBg: Color
    let badgeStationGold: Color
    let badgeStationInk: Color

    /// Adaptive palette resolving between Daylight Transit (light) and Slate Cockpit (dark)
    /// via system interface traits.
    static let dynamic = AlongColors { light, dark in
        Color.alongDynamic(light: light, dark: dark)
    }

    /// Fixed dark palette: Android's ``SlateCockpitDarkColors``, but for the teal, the
    /// red and the tertiary text decision 1945 changed.
    static let slateCockpitDark = AlongColors { _, dark in
        Color.along(argb: dark)
    }

    /// Fixed light palette: Android's ``DaylightTransitLightColors``, but for the
    /// tertiary text decision 1945 darkened to 4.5:1.
    static let daylightTransitLight = AlongColors { light, _ in
        Color.along(argb: light)
    }

    private init(resolve: (_ lightArgb: UInt32, _ darkArgb: UInt32) -> Color) {
        canvasBackdrop = resolve(0xFFEEF1F6, 0xFF0A121A)
        surfaceHud = resolve(0xFAFAFBFD, 0xF5111F2C)
        surfaceCard = resolve(0xFFFAFBFD, 0xFC111F2C)
        surfaceInset = resolve(0xFFF2F5FA, 0xFF182B3E)
        surfaceChip = resolve(0xFFE6EBF3, 0xFF22384E)
        borderSubtle = resolve(0xFFD5DCE6, 0x99465565)
        borderStrong = resolve(0xFFB7C3D4, 0xFF5E6F80)
        divider = resolve(0xFFE0E6EE, 0x66465565)
        textPrimary = resolve(0xFF262C57, 0xFFFFFFFF)
        textSecondary = resolve(0xFF4A517B, 0xFFD3DEE9)
        textTertiary = resolve(0xFF5F6790, 0xFF92A3B5)
        accentTeal = resolve(0xFF0D766A, 0xFF45D3C0)
        onAccentTeal = resolve(0xFFFFFFFF, 0xFF0A121A)
        accentAmber = resolve(0xFFFFC86B, 0xFFFFC86B)
        onAccentAmber = resolve(0xFF262C57, 0xFF111F2C)
        accentGoldCta = resolve(0xFFD49B00, 0xFFE9BB00)
        onAccentGoldCta = resolve(0xFF181E38, 0xFF0D1822)
        statusGreen = resolve(0xFF1E7334, 0xFF60DC99)
        statusGreenBg = resolve(0xFFDDF5E4, 0xFF105B33)
        statusRed = resolve(0xFFC62828, 0xFFFF8080)
        statusRedBg = resolve(0xFFFDE5E5, 0xFF6B1E22)
        statusOrange = resolve(0xFF9A5200, 0xFFFEBB7E)
        statusOrangeBg = resolve(0xFFFFEBD6, 0xFF5A3718)
        statusNeutral = resolve(0xFF4D576A, 0xFFC2CEDB)
        statusNeutralBg = resolve(0xFFE6EBF3, 0xFF223242)
        badgeStationGold = resolve(0xFFFFC86B, 0xFFFFC86B)
        badgeStationInk = resolve(0xFF262C57, 0xFF262C57)
    }
}

/// Standard Taiwan rail network brand accents used in badges and map tracks.
enum TransitLineColors {
    static let airportPurple = Color.along(argb: 0xFF8E44AD)
    static let bannanBlue = Color.along(argb: 0xFF0070BD)
    static let tamsuiRed = Color.along(argb: 0xFFD92B3A)
    static let songshanGreen = Color.along(argb: 0xFF008659)
    static let traNavy = Color.along(argb: 0xFF2A589C)
    static let thsrOrange = Color.along(argb: 0xFFEB6834)
    static let trackTealDark = Color.along(argb: 0xFF45D3C0)
    static let trackTealLight = Color.along(argb: 0xFF0D766A)
    /// Dynamic railway track teal resolving between light `#0D766A` and dark `#45D3C0`.
    static let trackTeal = AlongColors.dynamic.accentTeal
}

/// Dynamic Type typography tokens aligned to Android's ``AlongTypography``.
/// Numeric HUD, metric, and chip styles apply `.monospacedDigit()` to prevent jitter.
struct AlongTypography: Sendable {
    static let microLabelTracking: CGFloat = 0.25

    let hudClock: Font
    let panelTitle: Font
    let cardTitle: Font
    let metricValue: Font
    let metricValueLarge: Font
    let bodyCompact: Font
    let microLabel: Font
    let chipLabel: Font

    init(
        hudClock: Font = .subheadline.weight(.bold).monospacedDigit(),
        panelTitle: Font = .headline.weight(.bold),
        cardTitle: Font = .subheadline.weight(.semibold),
        metricValue: Font = .subheadline.weight(.bold).monospacedDigit(),
        metricValueLarge: Font = .title3.weight(.heavy).monospacedDigit(),
        bodyCompact: Font = .caption.weight(.medium).monospacedDigit(),
        microLabel: Font = .caption2.weight(.medium),
        chipLabel: Font = .caption2.weight(.semibold).monospacedDigit()
    ) {
        self.hudClock = hudClock
        self.panelTitle = panelTitle
        self.cardTitle = cardTitle
        self.metricValue = metricValue
        self.metricValueLarge = metricValueLarge
        self.bodyCompact = bodyCompact
        self.microLabel = microLabel
        self.chipLabel = chipLabel
    }
}

/// Corner radii, touch target minimums, and edge spacing tokens aligned to ``AlongDimens``.
struct AlongDimens: Sendable {
    let cornerCard: CGFloat
    let cornerControl: CGFloat
    let cornerChip: CGFloat
    let touchTargetMin: CGFloat
    let hudEdgePadding: CGFloat
    let cardPadding: CGFloat
    let hairlineWidth: CGFloat

    init(
        cornerCard: CGFloat = 16,
        cornerControl: CGFloat = 12,
        cornerChip: CGFloat = 8,
        touchTargetMin: CGFloat = 44,
        hudEdgePadding: CGFloat = 12,
        cardPadding: CGFloat = 14,
        hairlineWidth: CGFloat = 1
    ) {
        self.cornerCard = cornerCard
        self.cornerControl = cornerControl
        self.cornerChip = cornerChip
        self.touchTargetMin = touchTargetMin
        self.hudEdgePadding = hudEdgePadding
        self.cardPadding = cardPadding
        self.hairlineWidth = hairlineWidth
    }
}

/// Environment bundle carrying the active AlongTheLine design tokens.
struct AlongThemeValues: Sendable {
    let appearance: AlongAppearance
    let colors: AlongColors
    let typography: AlongTypography
    let dimens: AlongDimens

    static let system = AlongThemeValues(
        appearance: .system,
        colors: .dynamic,
        typography: AlongTypography(),
        dimens: AlongDimens()
    )

    static let daylightTransit = AlongThemeValues(
        appearance: .daylightTransit,
        colors: .daylightTransitLight,
        typography: AlongTypography(),
        dimens: AlongDimens()
    )

    static let slateCockpit = AlongThemeValues(
        appearance: .slateCockpit,
        colors: .slateCockpitDark,
        typography: AlongTypography(),
        dimens: AlongDimens()
    )

    static func values(for appearance: AlongAppearance) -> AlongThemeValues {
        switch appearance {
        case .system: .system
        case .daylightTransit: .daylightTransit
        case .slateCockpit: .slateCockpit
        }
    }

    func isDark(in colorScheme: ColorScheme) -> Bool {
        switch appearance {
        case .system: colorScheme == .dark
        case .daylightTransit: false
        case .slateCockpit: true
        }
    }
}

/// Static accessors mirroring Android's `AlongTheme.colors / typography / dimens`.
enum AlongTheme {
    static let colors = AlongColors.dynamic
    static let darkColors = AlongColors.slateCockpitDark
    static let lightColors = AlongColors.daylightTransitLight
    static let typography = AlongTypography()
    static let dimens = AlongDimens()

    static func values(for appearance: AlongAppearance) -> AlongThemeValues {
        AlongThemeValues.values(for: appearance)
    }
}

extension EnvironmentValues {
    @Entry var alongTheme: AlongThemeValues = .system
}

// MARK: - The player's choice (decision 1261)

extension AlongAppearance {
    /// The look the player chose (``AppearancePreference``, kept on the
    /// device under ``AppearancePreference/key``).
    init(_ preference: AppearancePreference) {
        switch preference {
        case .system: self = .system
        case .daylightTransit: self = .daylightTransit
        case .slateCockpit: self = .slateCockpit
        }
    }

    /// The window's own light or dark: `.unspecified` follows the device.
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .daylightTransit: .light
        case .slateCockpit: .dark
        }
    }
}

extension View {
    /// Decision 1261: the look chosen in the settings or the new game's
    /// options, from the window's root, taking effect at once: the
    /// ``AlongThemeValues`` in the environment, and the window's light or
    /// dark, so the system's glass, sheets, the 2D map's colours and the
    /// 3D view follow it too. "Match Device" leaves the window to the device.
    func alongAppearanceFromSettings() -> some View {
        modifier(AlongAppearanceFromSettings())
    }
}

private struct AlongAppearanceFromSettings: ViewModifier {
    @AppStorage(AppearancePreference.key) private var preference: AppearancePreference = .standard

    func body(content: Content) -> some View {
        let appearance = AlongAppearance(preference)
        content
            .environment(\.alongTheme, AlongThemeValues.values(for: appearance))
            .onChange(of: preference, initial: true) { _, chosen in
                Self.apply(AlongAppearance(chosen).interfaceStyle)
            }
    }

    /// Every window of the app: a sheet or a second iPad window takes the
    /// look at once, and `.preferredColorScheme(nil)` is not relied on to
    /// give a window back to the device.
    @MainActor
    private static func apply(_ style: UIUserInterfaceStyle) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}

extension View {
    /// Applies an ``AlongAppearance`` palette via `@Environment(\.alongTheme)` and,
    /// for explicit light/dark choices, aligns `\.colorScheme` so native Liquid Glass matches.
    @ViewBuilder
    func alongTheme(_ appearance: AlongAppearance) -> some View {
        switch appearance {
        case .system:
            environment(\.alongTheme, .system)
        case .daylightTransit:
            environment(\.alongTheme, .daylightTransit)
                .environment(\.colorScheme, .light)
        case .slateCockpit:
            environment(\.alongTheme, .slateCockpit)
                .environment(\.colorScheme, .dark)
        }
    }
}

extension Color {
    static func along(argb: UInt32) -> Color {
        Color(uiColor: uiColor(argb: argb))
    }

    static func alongDynamic(light lightArgb: UInt32, dark darkArgb: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? uiColor(argb: darkArgb)
                : uiColor(argb: lightArgb)
        })
    }

    private static func uiColor(argb: UInt32) -> UIColor {
        UIColor(
            red: Double((argb >> 16) & 0xFF) / 255.0,
            green: Double((argb >> 8) & 0xFF) / 255.0,
            blue: Double(argb & 0xFF) / 255.0,
            alpha: Double((argb >> 24) & 0xFF) / 255.0
        )
    }
}
