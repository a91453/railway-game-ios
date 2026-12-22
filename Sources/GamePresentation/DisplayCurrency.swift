import Foundation
import GameCore

// Decision 1079 (LOCAL-CURRENCY, stage 1): display-layer currency conversion
// by map region (Taiwan NT$, Hong Kong HK$, Japan ¥, Finland €) at fixed
// reference rates. GameCore, saves, fares and economy balance stay in New
// Taiwan dollar cents; only how amounts are formatted for the player changes,
// and Settings offers switching between automatic map currency and always NT$.

/// The currency in which amounts of money are formatted for display.
public enum DisplayCurrency: String, CaseIterable, Hashable, Sendable {
    /// New Taiwan dollars (default, 1.0×): whole dollars for standard display,
    /// two decimals for exact fares/cents.
    case twd = "TWD"
    /// Hong Kong dollars (1 HKD = 4.0 TWD, i.e. TWD / 4.0): 1–2 decimals for
    /// small amounts under 100, whole units or compact 萬/億 for large amounts.
    case hkd = "HKD"
    /// Japanese yen (1 TWD = 4.8 JPY, i.e. TWD * 4.8): always whole yen.
    case jpy = "JPY"
    /// Euros for Finland maps (1 EUR = 35.0 TWD, i.e. TWD / 35.0): 1–2
    /// decimals for small amounts under 100, whole units or compact 萬/億 for
    /// large amounts.
    case eur = "EUR"

    /// The currency sign written before formatted amounts.
    public var symbol: String {
        switch self {
        case .twd: "NT$"
        case .hkd: "HK$"
        case .jpy: "¥"
        case .eur: "€"
        }
    }

    /// Fixed reference rate as an exact rational (`numerator / denominator`)
    /// multiplying TWD cents into this currency's minor units (1/100 of one
    /// major unit).
    var rateRatio: (numerator: Int64, denominator: Int64) {
        switch self {
        case .twd: (1, 1)
        case .hkd: (1, 4)
        case .jpy: (24, 5)
        case .eur: (1, 35)
        }
    }

    /// Fixed reference rate: how many major units of this currency equal 1 TWD.
    public var ratePerTWD: Double {
        let ratio = rateRatio
        return Double(ratio.numerator) / Double(ratio.denominator)
    }

    /// Whether small amounts (under 100 major units) show 1–2 fractional digits
    /// when non-integer (`HK$` and `€`).
    public var usesDecimalsForSmallAmounts: Bool {
        switch self {
        case .hkd, .eur: true
        case .twd, .jpy: false
        }
    }

    /// Whether `centsText` shows two fractional digits (false for yen, which
    /// is always shown as whole units).
    public var supportsFractionalCents: Bool {
        self != .jpy
    }

    /// Threshold (in converted minor units, i.e. 100.00 major units) below
    /// which ``usesDecimalsForSmallAmounts`` currencies keep 1–2 decimals.
    static let smallAmountLimitCents: UInt64 = 10_000

    /// Localized currency name (for notes and accessibility).
    public func displayName(in language: DisplayLanguage) -> String {
        switch self {
        case .twd: language.text("New Taiwan dollars", "新台幣")
        case .hkd: language.text("Hong Kong dollars", "港幣")
        case .jpy: language.text("Japanese yen", "日圓")
        case .eur: language.text("euros", "歐元")
        }
    }

    /// Converts an underlying TWD-cents amount into this currency's minor units
    /// (1/100 of a major unit), rounded half away from zero without overflow.
    public func convertedCents(from twdCents: Int64) -> Int64 {
        guard self != .twd else { return twdCents }
        let (num, den) = rateRatio
        let quotient = twdCents / den
        let remainder = twdCents % den
        let (scaledQuotient, overflow) = quotient.multipliedReportingOverflow(by: num)
        if overflow {
            return twdCents < 0 ? .min : .max
        }
        let numeratorPart = remainder * num
        let half = den / 2
        let roundedRemainder: Int64
        if numeratorPart >= 0 {
            roundedRemainder = (numeratorPart + half) / den
        } else {
            roundedRemainder = -((-numeratorPart + half) / den)
        }
        let (total, addOverflow) = scaledQuotient.addingReportingOverflow(roundedRemainder)
        if addOverflow {
            return twdCents < 0 ? .min : .max
        }
        return total
    }

    /// Whole major units for `twdCents`.
    /// For `.twd`, keeps `Math.round`-compatible half-up rounding (`-1.5 -> -1`)
    /// so all existing tests and statements match byte-for-byte.
    /// For converted currencies, rounds half away from zero symmetrically.
    public func wholeUnits(from twdCents: Int64) -> Int64 {
        if self == .twd {
            let remainder = twdCents % 100 + 50
            return twdCents / 100 + (remainder >= 100 ? 1 : remainder < 0 ? -1 : 0)
        }
        let cents = convertedCents(from: twdCents)
        let wholeMag = (cents.magnitude + 50) / 100
        if wholeMag == 0 { return 0 }
        let clamped = min(wholeMag, UInt64(Int64.max))
        return cents < 0 ? -Int64(clamped) : Int64(clamped)
    }

    /// Formats the signed numeric portion (without currency symbol) for
    /// `moneyText` and `wholeText`.
    func formattedNumber(from twdCents: Int64) -> String {
        if usesDecimalsForSmallAmounts {
            let cents = convertedCents(from: twdCents)
            let mag = cents.magnitude
            if mag > 0, mag < Self.smallAmountLimitCents, mag % 100 != 0 {
                return (cents < 0 ? "-" : "") + Money.decimalText(mag, places: 2)
            }
        }
        return wholeUnits(from: twdCents).groupedText
    }

    /// Formats the unsigned numeric portion and sign flag for `signedText`.
    func formattedUnsignedNumber(from twdCents: Int64) -> (isNegative: Bool, text: String) {
        if self == .twd {
            let dollars = wholeUnits(from: twdCents)
            return (dollars < 0 || twdCents < 0, dollars.magnitude.groupedText)
        }
        let cents = convertedCents(from: twdCents)
        let isNegative = cents < 0 || twdCents < 0
        if usesDecimalsForSmallAmounts {
            let mag = cents.magnitude
            if mag > 0, mag < Self.smallAmountLimitCents, mag % 100 != 0 {
                return (isNegative, Money.decimalText(mag, places: 2))
            }
        }
        return (isNegative, wholeUnits(from: twdCents).magnitude.groupedText)
    }

    // MARK: - Map Detection

    /// The local currency of `world`'s map; defaults to `.twd` for generated
    /// or Taiwan maps.
    public static func forMap(of world: GameWorld) -> DisplayCurrency {
        world.geoAnchor.map(Self.forAnchor(_:)) ?? .twd
    }

    /// The local currency at a geographic anchor.
    public static func forAnchor(_ anchor: GeoAnchor) -> DisplayCurrency {
        switch Map3DRegionLook(anchor: anchor).streets {
        case .hongKong: return .hkd
        case .finland: return .eur
        case .japan: return .jpy
        case .taiwan:
            switch CountryLookup.country(at: anchor) {
            case "HK": return .hkd
            case "JP": return .jpy
            case "FI": return .eur
            default: return .twd
            }
        }
    }

    /// The local currency of an overseas map pack.
    public static func forOverseasMap(_ map: OverseasMap) -> DisplayCurrency {
        switch map {
        case .hongKong: .hkd
        case .rovaniemi: .eur
        case .fukuoka, .kansai, .tokyo: .jpy
        }
    }

    /// The local currency for a map or region identifier string (such as
    /// `"taiwan"`, `"hongkong"`, `"japan"`, `"fukuoka"`, `"kyushu"`,
    /// `"finland"`, `"helsinki"`, `"rovaniemi"`).
    public static func forMapIdentifier(_ identifier: String) -> DisplayCurrency {
        let normalized = identifier
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
        switch normalized {
        case "hongkong", "hk", "hkmtr":
            return .hkd
        case "japan", "jp", "fukuoka", "kyushu", "kumamoto", "tokyo", "osaka",
             "fksubway", "jrkyushu", "kyushushinkansen", "sanyoshinkansen", "kumamotocity",
             "nagasaki", "nagasakitram", "kagoshima", "kagoshimatram", "kitakyushu", "kitakyushumonorail",
             "kansai", "kyoto", "kobe", "osakametro", "tokaidoshinkansen", "jrwest", "hankyu", "hanshin", "kintetsu", "keihan", "nankai", "jreast":
            return .jpy
        case "finland", "fi", "helsinki", "rovaniemi", "vr":
            return .eur
        default:
            return .twd
        }
    }

    // MARK: - Active Display State

    private final class ActiveState: @unchecked Sendable {
        private let lock = NSLock()
        private var mapCurrency: DisplayCurrency = .twd
        private var mode: CurrencyDisplayMode = .automatic

        var active: DisplayCurrency {
            lock.withLock { mode.resolved(for: mapCurrency) }
        }

        var currentMapCurrency: DisplayCurrency {
            lock.withLock { mapCurrency }
        }

        var currentMode: CurrencyDisplayMode {
            lock.withLock { mode }
        }

        func set(mapCurrency: DisplayCurrency, mode: CurrencyDisplayMode) {
            lock.withLock {
                self.mapCurrency = mapCurrency
                self.mode = mode
            }
        }

        func setMode(_ mode: CurrencyDisplayMode) {
            lock.withLock {
                self.mode = mode
            }
        }

        func reset() {
            lock.withLock {
                self.mapCurrency = .twd
                self.mode = .automatic
            }
        }
    }

    private static let state = ActiveState()

    /// The currency currently used by parameterless `Money` formatting helpers.
    /// Defaults to `.twd` unless an active map session sets a local currency.
    public static var active: DisplayCurrency {
        state.active
    }

    /// The map currency currently registered with the display layer.
    public static var activeMapCurrency: DisplayCurrency {
        state.currentMapCurrency
    }

    /// The display mode currently registered with the display layer.
    public static var activeMode: CurrencyDisplayMode {
        state.currentMode
    }

    /// Updates the active map currency and display mode together.
    public static func setActive(mapCurrency: DisplayCurrency, mode: CurrencyDisplayMode) {
        state.set(mapCurrency: mapCurrency, mode: mode)
    }

    /// Updates only the display mode while keeping the current map currency.
    public static func setMode(_ mode: CurrencyDisplayMode) {
        state.setMode(mode)
    }

    /// Resets the active display currency state back to Taiwan default (`.twd`,
    /// `.automatic`).
    public static func resetToDefault() {
        state.reset()
    }
}

/// Player preference in Settings: show local currency per map (default) or
/// always show New Taiwan dollars.
public enum CurrencyDisplayMode: String, CaseIterable, Hashable, Sendable {
    /// Automatically convert displayed amounts to the active map's currency.
    case automatic = "automatic"
    /// Always display amounts in New Taiwan dollars (`NT$`).
    case alwaysTWD = "alwaysTWD"

    /// `UserDefaults` / `@AppStorage` key for this preference.
    public static let key = "displayCurrencyMode"

    /// Reads the saved preference from `defaults`, defaulting to `.automatic`.
    public static func saved(in defaults: UserDefaults = .standard) -> CurrencyDisplayMode {
        defaults.string(forKey: key).flatMap(CurrencyDisplayMode.init(rawValue:)) ?? .automatic
    }

    /// The saved preference in `UserDefaults.standard`.
    public static var saved: CurrencyDisplayMode {
        saved(in: .standard)
    }

    /// Persists this preference to `defaults`.
    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.key)
    }

    /// Resolves the effective ``DisplayCurrency`` for a given map's local currency.
    public func resolved(for mapCurrency: DisplayCurrency) -> DisplayCurrency {
        switch self {
        case .automatic: mapCurrency
        case .alwaysTWD: .twd
        }
    }

    /// Localized title for each option in Settings.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .automatic:
            language.text("Match map (auto)", "依地圖自動")
        case .alwaysTWD:
            language.text(
                "Always \(DisplayCurrency.twd.symbol)",
                "統一新台幣（\(DisplayCurrency.twd.symbol)）"
            )
        }
    }

    /// Localized section / picker label in Settings.
    public static func settingTitle(in language: DisplayLanguage) -> String {
        language.text("Display Currency", "金錢顯示幣別")
    }

    /// Localized explanation shown in Settings footer.
    public static func footerNote(in language: DisplayLanguage) -> String {
        language.text(
            "Automatically shows local currency on Hong Kong, Japan and Finland maps at fixed reference rates. Underlying prices and game balance stay unchanged.",
            "在香港、日本與芬蘭地圖依固定參考匯率自動顯示當地幣別；底層物價與遊戲平衡不變。"
        )
    }
}
