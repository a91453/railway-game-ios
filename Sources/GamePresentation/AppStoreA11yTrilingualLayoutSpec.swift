import Foundation

// Decision 1513: the App Store 1.0 accessibility and trilingual layout
// contract. Before release, every one of the twelve representative controls
// below is laid out on four window widths, at seven Dynamic Type sizes, in
// Traditional Chinese, Japanese and English, and must neither be cut off,
// nor be smaller than a finger, nor be too faint to read. Lengths are whole
// centipoints (cpt, 1 pt = 100 cpt) and ratios whole permille, so the same
// numbers come out on every platform and in the Python audit
// (`tools/ui-checks/a11y_trilingual_layout_audit.py`), which reads this file.
// The engine is `AppStoreA11yTrilingualLayoutEngine`.

/// Where a number of this contract comes from.
public enum AppStoreA11yProvenance: String, Sendable, Equatable, Codable, CaseIterable {
    /// A published Apple Human Interface Guidelines or WCAG 2.1 value.
    case publicStandard
    /// Follows from arithmetic alone (a rounding rule, a lookup table).
    case exactMath
    /// The game's own choice; listed by `--pending` until measured on devices.
    case gameDefault
}

/// The four window widths the release is checked on.
public enum AppStoreViewportTier: String, Sendable, Equatable, Codable, CaseIterable {
    /// iPhone SE and mini, 375 pt.
    case iphoneCompact
    /// The standard iPhone, 393 pt.
    case iphoneStandard
    /// The largest iPhone, 430 pt.
    case iphoneLarge
    /// iPad Slide Over or a one-third split, 320 pt: the narrowest window.
    case ipadSplitCompact

    /// The window's width, in centipoints.
    public var widthCPT: Int {
        switch self {
        case .iphoneCompact: 37_500
        case .iphoneStandard: 39_300
        case .iphoneLarge: 43_000
        case .ipadSplitCompact: 32_000
        }
    }
}

/// The seven Dynamic Type sizes the release is checked at. The smaller
/// sizes (xSmall, small, medium) only shrink text, so a control that fits
/// at the default size fits there too.
public enum AppStoreDynamicTypeLevel: String, Sendable, Equatable, Codable, CaseIterable {
    case defaultLarge
    case xLarge
    case xxLarge
    case xxxLarge
    case accessibility1
    case accessibility2
    case accessibility3

    /// The text size against the default size, in permille.
    public var scalePermille: Int {
        switch self {
        case .defaultLarge: 1_000
        case .xLarge: 1_120
        case .xxLarge: 1_240
        case .xxxLarge: 1_350
        case .accessibility1: 1_600
        case .accessibility2: 1_900
        case .accessibility3: 2_250
        }
    }

    /// Whether this is one of the larger accessibility sizes.
    public var isAccessibilitySize: Bool {
        scalePermille >= AppStoreA11yTrilingualLayoutRegistry.stackThresholdPermille
    }
}

/// The three languages the game ships in.
public enum AppStoreLayoutLanguage: String, Sendable, Equatable, Codable, CaseIterable {
    case zhHant = "zh-Hant"
    case ja
    case en
}

/// Which WCAG 2.1 AA contrast minimum a text applies.
public enum AppStoreTextContrastClass: String, Sendable, Equatable, Codable, CaseIterable {
    /// Body text: at least 4.5 : 1.
    case normalText
    /// Large text (18 pt, or 14 pt bold) and icons: at least 3 : 1.
    case largeTextOrIcon
}

/// What the layout does with a label that does not fit, in the order tried.
public enum AppStoreLayoutDisposition: String, Sendable, Equatable, Codable, CaseIterable {
    case fitsSingleLine
    case wrapsWithinLineLimit
    case switchToVerticalStack
    case useShortLabelFallback
    /// Even the short label overflows its lines: blocks the release.
    case truncatedViolation
}

/// A label's full text and the shorter one used when the full one does not fit.
public struct AppStoreTrilingualLabel: Sendable, Equatable, Codable {
    public let full: String
    public let short: String
}

/// A foreground colour over a background colour, each 0xRRGGBB, opaque.
public struct AppStoreColorPair: Sendable, Equatable, Codable {
    public let foregroundRGB: Int
    public let backgroundRGB: Int
}

/// One control of the app, with its geometry and its label in the three languages.
public struct AppStoreA11yLayoutSlot: Sendable, Equatable, Codable {
    public let id: String
    public let nameZhHant: String
    /// The share of the window's width the control's row takes, permille.
    public let widthPermille: Int
    /// The row's margins, both sides together, cpt.
    public let horizontalInsetCPT: Int
    /// How many such controls share the row side by side.
    public let itemsPerRow: Int
    /// The space between two neighbouring controls, cpt.
    public let itemGapCPT: Int
    /// The padding inside a control on each side of its label, cpt.
    public let itemPaddingCPT: Int
    /// The text style's size at the default Dynamic Type size, cpt.
    public let baseFontSizeCPT: Int
    /// The most lines the label may take.
    public let maxLines: Int
    /// Whether the row may turn into a column when the labels do not fit.
    public let stackable: Bool
    /// Whether the control is tapped (and so needs a 44 pt target).
    public let tappable: Bool
    /// The control's height, cpt.
    public let controlHeightCPT: Int
    public let contrastClass: AppStoreTextContrastClass
    public let light: AppStoreColorPair
    public let dark: AppStoreColorPair
    public let zhHant: AppStoreTrilingualLabel
    public let ja: AppStoreTrilingualLabel
    public let en: AppStoreTrilingualLabel

    public func label(for language: AppStoreLayoutLanguage) -> AppStoreTrilingualLabel {
        switch language {
        case .zhHant: zhHant
        case .ja: ja
        case .en: en
        }
    }
}

/// What a standard case checks.
public enum AppStoreA11yCaseInput: Sendable, Equatable, Codable {
    /// A registry control's own label.
    case layout(slot: String, language: AppStoreLayoutLanguage, viewport: AppStoreViewportTier, level: AppStoreDynamicTypeLevel)
    /// A registry control's geometry with a label that is not (yet) in the registry.
    case layoutOverride(slot: String, viewport: AppStoreViewportTier, level: AppStoreDynamicTypeLevel, full: String, short: String)
    /// A registry control's tap targets, as laid out.
    case touchRow(slot: String, viewport: AppStoreViewportTier, level: AppStoreDynamicTypeLevel, language: AppStoreLayoutLanguage)
    /// A row of `count` identical tap targets.
    case touchFrame(widthCPT: Int, heightCPT: Int, count: Int, gapCPT: Int)
    case contrast(foregroundRGB: Int, backgroundRGB: Int, textClass: AppStoreTextContrastClass)
    case hygiene(language: AppStoreLayoutLanguage, text: String)
}

/// A worked case whose expected result is written out in full, compared
/// character for character by the tests, by the audit and with the decision.
public struct AppStoreA11yStandardCase: Sendable, Equatable, Codable {
    public let id: String
    public let input: AppStoreA11yCaseInput
    public let expected: String
}

/// One number of the contract and where it comes from.
public struct AppStoreA11yConstant: Sendable, Equatable, Codable {
    public let key: String
    public let value: Int
    public let provenance: AppStoreA11yProvenance
}

/// The contract's numbers, controls and worked cases.
public enum AppStoreA11yTrilingualLayoutRegistry {
    /// Apple HIG: the smallest tap target, 44 × 44 pt.
    public static let minTouchTargetCPT = 4_400
    /// The smallest space between two neighbouring tap targets, 8 pt.
    public static let minTouchGapCPT = 800
    /// A CJK ideograph, kana or full-width sign: 1 em.
    public static let cjkCharWidthPermille = 1_000
    /// A Latin letter, digit or other character: 0.58 em, with margin.
    public static let latinCharWidthPermille = 580
    /// An ASCII space or punctuation mark: 0.32 em.
    public static let spaceWidthPermille = 320
    /// From this Dynamic Type scale up a stackable row always becomes a column.
    public static let stackThresholdPermille = 1_600
    /// WCAG 2.1 AA, normal text: 4.50 : 1, × 100.
    public static let normalTextMinContrastX100 = 450
    /// WCAG 2.1 AA, large text and icons: 3.00 : 1, × 100.
    public static let largeTextMinContrastX100 = 300
    /// The FNV-1a 64 digest of `AppStoreA11yTrilingualLayoutEngine.matrixLines()`.
    public static let matrixDigest: UInt64 = 0x13C6_49DE_93B7_F5C9

    /// Apple's text style sizes at the default (Large) size, cpt: caption 2,
    /// caption 1, footnote, subheadline, callout, body, title 3, title 2,
    /// title 1, large title.
    public static let appleTextStyleSizesCPT: [Int] = [1_100, 1_200, 1_300, 1_500, 1_600, 1_700, 2_000, 2_200, 2_800, 3_400]

    /// Words a Chinese or Japanese label may keep in Latin letters.
    public static let latinAllowlist: [String] = ["JR", "MRT", "LRT", "BRT", "km", "iPad", "iPhone", "iOS", "App", "Store", "VoiceOver"]

    /// Words that mark a string nobody finished.
    public static let placeholderMarkers: [String] = ["TODO", "FIXME", "TBD", "XXX"]

    /// The sRGB channel 0…255 turned linear, × 10 000, rounded half up
    /// (IEC 61966-2-1, as WCAG 2.1's relative luminance).
    public static let sRGBLinearPermyriad: [Int] = [
        0, 3, 6, 9, 12, 15, 18, 21, 24, 27, 30, 33, 37, 40, 44, 48,
        52, 56, 60, 65, 70, 75, 80, 86, 91, 97, 103, 110, 116, 123, 130, 137,
        144, 152, 160, 168, 176, 185, 194, 203, 212, 222, 232, 242, 252, 262, 273, 284,
        296, 307, 319, 331, 343, 356, 369, 382, 395, 409, 423, 437, 452, 467, 482, 497,
        513, 529, 545, 561, 578, 595, 612, 630, 648, 666, 685, 704, 723, 742, 762, 782,
        802, 823, 844, 865, 887, 908, 931, 953, 976, 999, 1022, 1046, 1070, 1095, 1119, 1144,
        1170, 1195, 1221, 1248, 1274, 1301, 1329, 1356, 1384, 1413, 1441, 1470, 1500, 1529, 1559, 1590,
        1620, 1651, 1683, 1714, 1746, 1779, 1812, 1845, 1878, 1912, 1946, 1981, 2016, 2051, 2086, 2122,
        2159, 2195, 2232, 2270, 2307, 2346, 2384, 2423, 2462, 2502, 2542, 2582, 2623, 2664, 2705, 2747,
        2789, 2831, 2874, 2918, 2961, 3005, 3050, 3095, 3140, 3185, 3231, 3278, 3325, 3372, 3419, 3467,
        3515, 3564, 3613, 3663, 3712, 3763, 3813, 3864, 3916, 3968, 4020, 4072, 4125, 4179, 4233, 4287,
        4342, 4397, 4452, 4508, 4564, 4621, 4678, 4735, 4793, 4851, 4910, 4969, 5029, 5089, 5149, 5210,
        5271, 5333, 5395, 5457, 5520, 5583, 5647, 5711, 5776, 5841, 5906, 5972, 6038, 6105, 6172, 6240,
        6308, 6376, 6445, 6514, 6584, 6654, 6724, 6795, 6867, 6939, 7011, 7084, 7157, 7231, 7305, 7379,
        7454, 7529, 7605, 7682, 7758, 7835, 7913, 7991, 8070, 8148, 8228, 8308, 8388, 8469, 8550, 8632,
        8714, 8796, 8879, 8963, 9047, 9131, 9216, 9301, 9387, 9473, 9560, 9647, 9734, 9823, 9911, 10000,
    ]

    /// Every number of the contract with its source. The slots' geometry and
    /// line limits are `gameDefault` too (``pendingKeys``).
    public static let constants: [AppStoreA11yConstant] = [
        AppStoreA11yConstant(key: "viewport.iphoneCompact", value: 37_500, provenance: .publicStandard),
        AppStoreA11yConstant(key: "viewport.iphoneStandard", value: 39_300, provenance: .publicStandard),
        AppStoreA11yConstant(key: "viewport.iphoneLarge", value: 43_000, provenance: .publicStandard),
        AppStoreA11yConstant(key: "viewport.ipadSplitCompact", value: 32_000, provenance: .publicStandard),
        AppStoreA11yConstant(key: "dynamicType.defaultLarge", value: 1_000, provenance: .publicStandard),
        AppStoreA11yConstant(key: "dynamicType.xLarge", value: 1_120, provenance: .gameDefault),
        AppStoreA11yConstant(key: "dynamicType.xxLarge", value: 1_240, provenance: .gameDefault),
        AppStoreA11yConstant(key: "dynamicType.xxxLarge", value: 1_350, provenance: .gameDefault),
        AppStoreA11yConstant(key: "dynamicType.accessibility1", value: 1_600, provenance: .gameDefault),
        AppStoreA11yConstant(key: "dynamicType.accessibility2", value: 1_900, provenance: .gameDefault),
        AppStoreA11yConstant(key: "dynamicType.accessibility3", value: 2_250, provenance: .gameDefault),
        AppStoreA11yConstant(key: "touch.minTouchTargetCPT", value: 4_400, provenance: .publicStandard),
        AppStoreA11yConstant(key: "touch.minTouchGapCPT", value: 800, provenance: .gameDefault),
        AppStoreA11yConstant(key: "width.cjkCharWidthPermille", value: 1_000, provenance: .gameDefault),
        AppStoreA11yConstant(key: "width.latinCharWidthPermille", value: 580, provenance: .gameDefault),
        AppStoreA11yConstant(key: "width.spaceWidthPermille", value: 320, provenance: .gameDefault),
        AppStoreA11yConstant(key: "layout.stackThresholdPermille", value: 1_600, provenance: .gameDefault),
        AppStoreA11yConstant(key: "contrast.normalTextMinContrastX100", value: 450, provenance: .publicStandard),
        AppStoreA11yConstant(key: "contrast.largeTextMinContrastX100", value: 300, provenance: .publicStandard),
        AppStoreA11yConstant(key: "contrast.luminanceRedPermyriad", value: 2_126, provenance: .publicStandard),
        AppStoreA11yConstant(key: "contrast.luminanceGreenPermyriad", value: 7_152, provenance: .publicStandard),
        AppStoreA11yConstant(key: "contrast.luminanceBluePermyriad", value: 722, provenance: .publicStandard),
        AppStoreA11yConstant(key: "contrast.flareOffsetScaled", value: 5_000_000, provenance: .publicStandard),
        AppStoreA11yConstant(key: "math.sRGBLinearTableEntries", value: 256, provenance: .exactMath),
        AppStoreA11yConstant(key: "math.textWidthCeilingDivisor", value: 1_000, provenance: .exactMath),
        AppStoreA11yConstant(key: "math.contrastFloorScale", value: 100, provenance: .exactMath),
        AppStoreA11yConstant(key: "math.matrixDigestBits", value: 64, provenance: .exactMath),
    ]

    /// The twelve representative controls of the app.
    public static let slots: [AppStoreA11yLayoutSlot] = [
        AppStoreA11yLayoutSlot(
            id: "toolbarDock", nameZhHant: "底部工具列（5 顆按鈕）",
            widthPermille: 1_000, horizontalInsetCPT: 3_200, itemsPerRow: 5, itemGapCPT: 800, itemPaddingCPT: 200,
            baseFontSizeCPT: 1_100, maxLines: 1, stackable: true, tappable: true, controlHeightCPT: 4_800,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0x3C3C43, backgroundRGB: 0xF2F2F7),
            dark: AppStoreColorPair(foregroundRGB: 0xEBEBF5, backgroundRGB: 0x2C2C2E),
            zhHant: AppStoreTrilingualLabel(full: "時刻表", short: "時刻"),
            ja: AppStoreTrilingualLabel(full: "時刻表", short: "時刻"),
            en: AppStoreTrilingualLabel(full: "Timetable", short: "Times")),
        AppStoreA11yLayoutSlot(
            id: "segmentedTabCapsule", nameZhHant: "分頁膠囊（4 個分頁）",
            widthPermille: 1_000, horizontalInsetCPT: 3_200, itemsPerRow: 4, itemGapCPT: 800, itemPaddingCPT: 400,
            baseFontSizeCPT: 1_300, maxLines: 1, stackable: true, tappable: true, controlHeightCPT: 4_400,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0x000000, backgroundRGB: 0xFFFFFF),
            dark: AppStoreColorPair(foregroundRGB: 0xFFFFFF, backgroundRGB: 0x1C1C1E),
            zhHant: AppStoreTrilingualLabel(full: "財務報表", short: "財務"),
            ja: AppStoreTrilingualLabel(full: "財務諸表", short: "財務"),
            en: AppStoreTrilingualLabel(full: "Finances", short: "Money")),
        AppStoreA11yLayoutSlot(
            id: "buyLineCardTitle", nameZhHant: "買線卡片標題",
            widthPermille: 1_000, horizontalInsetCPT: 3_200, itemsPerRow: 1, itemGapCPT: 0, itemPaddingCPT: 1_600,
            baseFontSizeCPT: 2_200, maxLines: 2, stackable: false, tappable: true, controlHeightCPT: 4_400,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0x000000, backgroundRGB: 0xF2F2F7),
            dark: AppStoreColorPair(foregroundRGB: 0xFFFFFF, backgroundRGB: 0x2C2C2E),
            zhHant: AppStoreTrilingualLabel(full: "購買京都市營地下鐵烏丸線", short: "購買烏丸線"),
            ja: AppStoreTrilingualLabel(full: "京都市営地下鉄烏丸線を購入", short: "烏丸線を購入"),
            en: AppStoreTrilingualLabel(full: "Buy Kyoto Municipal Subway Karasuma Line", short: "Buy Karasuma Line")),
        AppStoreA11yLayoutSlot(
            id: "lineStatusBadge", nameZhHant: "路線狀態徽章",
            widthPermille: 320, horizontalInsetCPT: 0, itemsPerRow: 1, itemGapCPT: 0, itemPaddingCPT: 800,
            baseFontSizeCPT: 1_300, maxLines: 2, stackable: false, tappable: false, controlHeightCPT: 2_800,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0xFFFFFF, backgroundRGB: 0xB3261E),
            dark: AppStoreColorPair(foregroundRGB: 0x000000, backgroundRGB: 0xFF9F0A),
            zhHant: AppStoreTrilingualLabel(full: "運轉延誤", short: "延誤"),
            ja: AppStoreTrilingualLabel(full: "運転見合わせ", short: "見合わせ"),
            en: AppStoreTrilingualLabel(full: "Delayed", short: "Late")),
        AppStoreA11yLayoutSlot(
            id: "timetableRow", nameZhHant: "時刻表行",
            widthPermille: 1_000, horizontalInsetCPT: 3_200, itemsPerRow: 1, itemGapCPT: 0, itemPaddingCPT: 800,
            baseFontSizeCPT: 1_700, maxLines: 2, stackable: false, tappable: true, controlHeightCPT: 4_400,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0x1C1C1E, backgroundRGB: 0xFFFFFF),
            dark: AppStoreColorPair(foregroundRGB: 0xF2F2F7, backgroundRGB: 0x1C1C1E),
            zhHant: AppStoreTrilingualLabel(full: "08:12 快速 往千里中央", short: "08:12 快速"),
            ja: AppStoreTrilingualLabel(full: "08:12 快速 千里中央行", short: "08:12 快速"),
            en: AppStoreTrilingualLabel(full: "08:12 Rapid for Senri-Chuo", short: "08:12 Rapid")),
        AppStoreA11yLayoutSlot(
            id: "financeFigureColumn", nameZhHant: "財務數字欄",
            widthPermille: 500, horizontalInsetCPT: 1_600, itemsPerRow: 1, itemGapCPT: 0, itemPaddingCPT: 400,
            baseFontSizeCPT: 1_500, maxLines: 2, stackable: false, tappable: false, controlHeightCPT: 4_400,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0x1D6B3A, backgroundRGB: 0xFFFFFF),
            dark: AppStoreColorPair(foregroundRGB: 0x30D158, backgroundRGB: 0x1C1C1E),
            zhHant: AppStoreTrilingualLabel(full: "本月營業利益", short: "營業利益"),
            ja: AppStoreTrilingualLabel(full: "今月の営業利益", short: "営業利益"),
            en: AppStoreTrilingualLabel(full: "Operating profit", short: "Profit")),
        AppStoreA11yLayoutSlot(
            id: "tutorialHintButton", nameZhHant: "教學提示鈕（2 顆並排）",
            widthPermille: 1_000, horizontalInsetCPT: 3_200, itemsPerRow: 2, itemGapCPT: 800, itemPaddingCPT: 800,
            baseFontSizeCPT: 1_700, maxLines: 2, stackable: true, tappable: true, controlHeightCPT: 4_400,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0xFFFFFF, backgroundRGB: 0x0064D2),
            dark: AppStoreColorPair(foregroundRGB: 0xFFFFFF, backgroundRGB: 0x0A5CC2),
            zhHant: AppStoreTrilingualLabel(full: "示範給我看", short: "示範"),
            ja: AppStoreTrilingualLabel(full: "やってみせて", short: "見本"),
            en: AppStoreTrilingualLabel(full: "Show me how", short: "Show me")),
        AppStoreA11yLayoutSlot(
            id: "lineNameNarrowCard", nameZhHant: "窄卡路線名（雙欄）",
            widthPermille: 500, horizontalInsetCPT: 1_600, itemsPerRow: 1, itemGapCPT: 0, itemPaddingCPT: 400,
            baseFontSizeCPT: 1_300, maxLines: 1, stackable: false, tappable: true, controlHeightCPT: 4_400,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0x3C3C43, backgroundRGB: 0xFFFFFF),
            dark: AppStoreColorPair(foregroundRGB: 0xEBEBF5, backgroundRGB: 0x1C1C1E),
            zhHant: AppStoreTrilingualLabel(full: "京都市營地下鐵烏丸線", short: "烏丸線"),
            ja: AppStoreTrilingualLabel(full: "京都市営地下鉄烏丸線", short: "烏丸線"),
            en: AppStoreTrilingualLabel(full: "Karasuma Line", short: "Karasuma")),
        AppStoreA11yLayoutSlot(
            id: "followTrainCard", nameZhHant: "跟車卡路線名",
            widthPermille: 600, horizontalInsetCPT: 1_600, itemsPerRow: 1, itemGapCPT: 0, itemPaddingCPT: 800,
            baseFontSizeCPT: 1_500, maxLines: 1, stackable: false, tappable: true, controlHeightCPT: 4_400,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0x000000, backgroundRGB: 0xFFFFFF),
            dark: AppStoreColorPair(foregroundRGB: 0xFFFFFF, backgroundRGB: 0x000000),
            zhHant: AppStoreTrilingualLabel(full: "北大阪急行電鐵南北線", short: "北急線"),
            ja: AppStoreTrilingualLabel(full: "北大阪急行電鉄南北線", short: "北急線"),
            en: AppStoreTrilingualLabel(full: "Kita-Osaka Kyuko Namboku Line", short: "Kitakyu")),
        AppStoreA11yLayoutSlot(
            id: "settingsToggleRow", nameZhHant: "設定開關列",
            widthPermille: 1_000, horizontalInsetCPT: 3_200, itemsPerRow: 1, itemGapCPT: 0, itemPaddingCPT: 1_600,
            baseFontSizeCPT: 1_700, maxLines: 3, stackable: false, tappable: true, controlHeightCPT: 4_400,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0x000000, backgroundRGB: 0xFFFFFF),
            dark: AppStoreColorPair(foregroundRGB: 0xFFFFFF, backgroundRGB: 0x1C1C1E),
            zhHant: AppStoreTrilingualLabel(full: "減少地圖動態效果", short: "減少動態"),
            ja: AppStoreTrilingualLabel(full: "地図の動きを減らす", short: "動きを減らす"),
            en: AppStoreTrilingualLabel(full: "Reduce map motion", short: "Less motion")),
        AppStoreA11yLayoutSlot(
            id: "alertActionButton", nameZhHant: "提示框動作鈕（2 顆並排）",
            widthPermille: 1_000, horizontalInsetCPT: 3_200, itemsPerRow: 2, itemGapCPT: 800, itemPaddingCPT: 800,
            baseFontSizeCPT: 1_700, maxLines: 2, stackable: true, tappable: true, controlHeightCPT: 4_400,
            contrastClass: .normalText,
            light: AppStoreColorPair(foregroundRGB: 0x0064D2, backgroundRGB: 0xFFFFFF),
            dark: AppStoreColorPair(foregroundRGB: 0x0A84FF, backgroundRGB: 0x1C1C1E),
            zhHant: AppStoreTrilingualLabel(full: "確認購買", short: "購買"),
            ja: AppStoreTrilingualLabel(full: "購入を確定", short: "購入"),
            en: AppStoreTrilingualLabel(full: "Confirm purchase", short: "Buy")),
        AppStoreA11yLayoutSlot(
            id: "whatsNewHeadline", nameZhHant: "新功能標題",
            widthPermille: 1_000, horizontalInsetCPT: 3_200, itemsPerRow: 1, itemGapCPT: 0, itemPaddingCPT: 1_600,
            baseFontSizeCPT: 2_200, maxLines: 3, stackable: false, tappable: false, controlHeightCPT: 4_400,
            contrastClass: .largeTextOrIcon,
            light: AppStoreColorPair(foregroundRGB: 0x6C6C70, backgroundRGB: 0xFFFFFF),
            dark: AppStoreColorPair(foregroundRGB: 0x8E8E93, backgroundRGB: 0x1C1C1E),
            zhHant: AppStoreTrilingualLabel(full: "新增名古屋與京阪神路線", short: "新路線"),
            ja: AppStoreTrilingualLabel(full: "名古屋と京阪神の路線を追加", short: "新しい路線"),
            en: AppStoreTrilingualLabel(full: "New lines in Nagoya and Kansai", short: "New lines")),
    ]

    /// The sixteen worked cases.
    public static let standardCases: [AppStoreA11yStandardCase] = [
        AppStoreA11yStandardCase(
            id: "C01-se-toolbar-touch",
            input: .touchRow(slot: "toolbarDock", viewport: .iphoneCompact, level: .defaultLarge, language: .zhHant),
            expected: "touchPass;width=6220;height=4800;gap=800"),
        AppStoreA11yStandardCase(
            id: "C02-se-toolbar-label-en",
            input: .layout(slot: "toolbarDock", language: .en, viewport: .iphoneCompact, level: .defaultLarge),
            expected: "fitsSingleLine;lines=1;text=5742;avail=5820"),
        AppStoreA11yStandardCase(
            id: "C03-ipad320-buyline-zh",
            input: .layout(slot: "buyLineCardTitle", language: .zhHant, viewport: .ipadSplitCompact, level: .defaultLarge),
            expected: "wrapsWithinLineLimit;lines=2;text=26400;avail=25600"),
        AppStoreA11yStandardCase(
            id: "C04-ipad320-buyline-ja",
            input: .layout(slot: "buyLineCardTitle", language: .ja, viewport: .ipadSplitCompact, level: .defaultLarge),
            expected: "wrapsWithinLineLimit;lines=2;text=28600;avail=25600"),
        AppStoreA11yStandardCase(
            id: "C05-ipad320-buyline-en-xxxl",
            input: .layout(slot: "buyLineCardTitle", language: .en, viewport: .ipadSplitCompact, level: .xxxLarge),
            expected: "useShortLabelFallback;lines=2;text=27740;avail=25600"),
        AppStoreA11yStandardCase(
            id: "C06-toolbar-ax2-stack",
            input: .layout(slot: "toolbarDock", language: .zhHant, viewport: .iphoneStandard, level: .accessibility2),
            expected: "switchToVerticalStack;lines=1;text=6270;avail=35700"),
        AppStoreA11yStandardCase(
            id: "C07-karasuma-narrow-card",
            input: .layout(slot: "lineNameNarrowCard", language: .ja, viewport: .iphoneCompact, level: .xxxLarge),
            expected: "useShortLabelFallback;lines=1;text=5265;avail=16350"),
        AppStoreA11yStandardCase(
            id: "C08-kitakyu-follow-card",
            input: .layout(slot: "followTrainCard", language: .ja, viewport: .ipadSplitCompact, level: .xLarge),
            expected: "useShortLabelFallback;lines=1;text=5040;avail=16000"),
        AppStoreA11yStandardCase(
            id: "C09-ipad320-unshortened-title-ax3",
            input: .layoutOverride(
                slot: "buyLineCardTitle", viewport: .ipadSplitCompact, level: .accessibility3,
                full: "Purchase the Kyoto Municipal Subway Karasuma Line", short: "Purchase the Karasuma Line"),
            expected: "truncatedViolation;lines=3;text=70785;avail=25600"),
        AppStoreA11yStandardCase(
            id: "C10-40pt-button",
            input: .touchFrame(widthCPT: 4_000, heightCPT: 4_000, count: 1, gapCPT: 0),
            expected: "touchTargetTooSmall;width=4000;height=4000;gap=0"),
        AppStoreA11yStandardCase(
            id: "C11-4pt-gap",
            input: .touchFrame(widthCPT: 4_400, heightCPT: 4_400, count: 3, gapCPT: 400),
            expected: "touchGapTooSmall;width=4400;height=4400;gap=400"),
        AppStoreA11yStandardCase(
            id: "C12-light-gray-on-white",
            input: .contrast(foregroundRGB: 0x98999A, backgroundRGB: 0xFFFFFF, textClass: .normalText),
            expected: "contrastViolation;ratio=285;min=450"),
        AppStoreA11yStandardCase(
            id: "C13-dark-mode-high-contrast",
            input: .contrast(foregroundRGB: 0xF2F2F7, backgroundRGB: 0x1C1C1E, textClass: .normalText),
            expected: "contrastPass;ratio=1525;min=450"),
        AppStoreA11yStandardCase(
            id: "C14-black-on-white",
            input: .contrast(foregroundRGB: 0x000000, backgroundRGB: 0xFFFFFF, textClass: .normalText),
            expected: "contrastPass;ratio=2100;min=450"),
        AppStoreA11yStandardCase(
            id: "C15-gray-767676-threshold",
            input: .contrast(foregroundRGB: 0x767676, backgroundRGB: 0xFFFFFF, textClass: .normalText),
            expected: "contrastPass;ratio=454;min=450"),
        AppStoreA11yStandardCase(
            id: "C16-ja-placeholder-leak",
            input: .hygiene(language: .ja, text: "%@を購入"),
            expected: "placeholderLeak"),
    ]

    /// The slot that has this id, if any.
    public static func slot(_ id: String) -> AppStoreA11yLayoutSlot? {
        slots.first { $0.id == id }
    }

    /// Every `gameDefault` number, which `--pending` lists until it is
    /// measured on devices: the constants so marked, then each slot's
    /// geometry and line limit.
    public static var pendingKeys: [String] {
        constants.filter { $0.provenance == .gameDefault }.map(\.key)
            + slots.flatMap { ["slot.\($0.id).geometry", "slot.\($0.id).maxLines"] }
    }
}
