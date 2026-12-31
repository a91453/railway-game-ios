package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AppStoreA11yCaseInput.Contrast
import io.github.a91453.railwaygame.AppStoreA11yCaseInput.Hygiene
import io.github.a91453.railwaygame.AppStoreA11yCaseInput.Layout
import io.github.a91453.railwaygame.AppStoreA11yCaseInput.LayoutOverride
import io.github.a91453.railwaygame.AppStoreA11yCaseInput.TouchFrame
import io.github.a91453.railwaygame.AppStoreA11yCaseInput.TouchRow
import io.github.a91453.railwaygame.AppStoreA11yProvenance.EXACT_MATH
import io.github.a91453.railwaygame.AppStoreA11yProvenance.GAME_DEFAULT
import io.github.a91453.railwaygame.AppStoreA11yProvenance.PUBLIC_STANDARD
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.ACCESSIBILITY_2
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.ACCESSIBILITY_3
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.DEFAULT_LARGE
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.XXX_LARGE
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.X_LARGE
import io.github.a91453.railwaygame.AppStoreLayoutLanguage.EN
import io.github.a91453.railwaygame.AppStoreLayoutLanguage.JA
import io.github.a91453.railwaygame.AppStoreLayoutLanguage.ZH_HANT
import io.github.a91453.railwaygame.AppStoreTextContrastClass.LARGE_TEXT_OR_ICON
import io.github.a91453.railwaygame.AppStoreTextContrastClass.NORMAL_TEXT
import io.github.a91453.railwaygame.AppStoreViewportTier.IPAD_SPLIT_COMPACT
import io.github.a91453.railwaygame.AppStoreViewportTier.IPHONE_COMPACT
import io.github.a91453.railwaygame.AppStoreViewportTier.IPHONE_STANDARD

/*
 * Decision 2103: the Android copy of iOS's decision 1513
 * (`Sources/GamePresentation/AppStoreA11yTrilingualLayoutSpec.swift`), the
 * App Store 1.0 accessibility and trilingual layout contract. Before release,
 * every one of the twelve representative controls below is laid out on four
 * window widths, at seven Dynamic Type sizes, in Traditional Chinese, Japanese
 * and English, and must neither be cut off, nor be smaller than a finger, nor
 * be too faint to read. Lengths are whole centipoints (cpt, 1 pt = 100 cpt)
 * and ratios whole permille, so the same numbers come out on every platform
 * and in the Python audit (`tools/ui-checks/a11y_trilingual_layout_audit.py`).
 * The engine is [AppStoreA11yTrilingualLayoutEngine].
 *
 * `AppStoreA11yTrilingualLayoutEngineTest` reads the Swift files as text and
 * locks every constant, enum, table row, worked case, digest and code hash to
 * iOS, so change both platforms together.
 */

/** Where a number of this contract comes from. */
internal enum class AppStoreA11yProvenance(val rawValue: String) {
    /** A published Apple Human Interface Guidelines or WCAG 2.1 value. */
    PUBLIC_STANDARD("publicStandard"),

    /** Follows from arithmetic alone (a rounding rule, a lookup table). */
    EXACT_MATH("exactMath"),

    /** The game's own choice; listed by `--pending` until measured on devices. */
    GAME_DEFAULT("gameDefault"),
}

/** The four window widths the release is checked on. */
internal enum class AppStoreViewportTier(
    val rawValue: String,
    /** The window's width, in centipoints. */
    val widthCPT: Int,
) {
    /** iPhone SE and mini, 375 pt. */
    IPHONE_COMPACT("iphoneCompact", 37_500),

    /** The standard iPhone, 393 pt. */
    IPHONE_STANDARD("iphoneStandard", 39_300),

    /** The largest iPhone, 430 pt. */
    IPHONE_LARGE("iphoneLarge", 43_000),

    /** iPad Slide Over or a one-third split, 320 pt: the narrowest window. */
    IPAD_SPLIT_COMPACT("ipadSplitCompact", 32_000),
}

/**
 * The seven Dynamic Type sizes the release is checked at. The smaller sizes
 * (xSmall, small, medium) only shrink text, so a control that fits at the
 * default size fits there too.
 */
internal enum class AppStoreDynamicTypeLevel(
    val rawValue: String,
    /** The text size against the default size, in permille. */
    val scalePermille: Int,
) {
    DEFAULT_LARGE("defaultLarge", 1_000),
    X_LARGE("xLarge", 1_120),
    XX_LARGE("xxLarge", 1_240),
    XXX_LARGE("xxxLarge", 1_350),
    ACCESSIBILITY_1("accessibility1", 1_600),
    ACCESSIBILITY_2("accessibility2", 1_900),
    ACCESSIBILITY_3("accessibility3", 2_250),
    ;

    /** Whether this is one of the larger accessibility sizes. */
    val isAccessibilitySize: Boolean
        get() = scalePermille >= AppStoreA11yTrilingualLayoutRegistry.STACK_THRESHOLD_PERMILLE
}

/** The three languages the game ships in. */
internal enum class AppStoreLayoutLanguage(val rawValue: String) {
    ZH_HANT("zh-Hant"),
    JA("ja"),
    EN("en"),
}

/** Which WCAG 2.1 AA contrast minimum a text applies. */
internal enum class AppStoreTextContrastClass(val rawValue: String) {
    /** Body text: at least 4.5 : 1. */
    NORMAL_TEXT("normalText"),

    /** Large text (18 pt, or 14 pt bold) and icons: at least 3 : 1. */
    LARGE_TEXT_OR_ICON("largeTextOrIcon"),
}

/** What the layout does with a label that does not fit, in the order tried. */
internal enum class AppStoreLayoutDisposition(val rawValue: String) {
    FITS_SINGLE_LINE("fitsSingleLine"),
    WRAPS_WITHIN_LINE_LIMIT("wrapsWithinLineLimit"),
    SWITCH_TO_VERTICAL_STACK("switchToVerticalStack"),
    USE_SHORT_LABEL_FALLBACK("useShortLabelFallback"),

    /** Even the short label overflows its lines: blocks the release. */
    TRUNCATED_VIOLATION("truncatedViolation"),
}

/** A label's full text and the shorter one used when the full one does not fit. */
internal data class AppStoreTrilingualLabel(
    val full: String,
    val short: String,
)

/** A foreground colour over a background colour, each 0xRRGGBB, opaque. */
internal data class AppStoreColorPair(
    val foregroundRGB: Int,
    val backgroundRGB: Int,
)

/** One control of the app, with its geometry and its label in the three languages. */
internal data class AppStoreA11yLayoutSlot(
    val id: String,
    val nameZhHant: String,
    /** The share of the window's width the control's row takes, permille. */
    val widthPermille: Int,
    /** The row's margins, both sides together, cpt. */
    val horizontalInsetCPT: Int,
    /** How many such controls share the row side by side. */
    val itemsPerRow: Int,
    /** The space between two neighbouring controls, cpt. */
    val itemGapCPT: Int,
    /** The padding inside a control on each side of its label, cpt. */
    val itemPaddingCPT: Int,
    /** The text style's size at the default Dynamic Type size, cpt. */
    val baseFontSizeCPT: Int,
    /** The most lines the label may take. */
    val maxLines: Int,
    /** Whether the row may turn into a column when the labels do not fit. */
    val stackable: Boolean,
    /** Whether the control is tapped (and so needs a 44 pt target). */
    val tappable: Boolean,
    /** The control's height, cpt. */
    val controlHeightCPT: Int,
    val contrastClass: AppStoreTextContrastClass,
    val light: AppStoreColorPair,
    val dark: AppStoreColorPair,
    val zhHant: AppStoreTrilingualLabel,
    val ja: AppStoreTrilingualLabel,
    val en: AppStoreTrilingualLabel,
) {
    fun label(language: AppStoreLayoutLanguage): AppStoreTrilingualLabel = when (language) {
        ZH_HANT -> zhHant
        JA -> ja
        EN -> en
    }
}

/** What a standard case checks. */
internal sealed interface AppStoreA11yCaseInput {
    /** A registry control's own label. */
    data class Layout(
        val slot: String,
        val language: AppStoreLayoutLanguage,
        val viewport: AppStoreViewportTier,
        val level: AppStoreDynamicTypeLevel,
    ) : AppStoreA11yCaseInput

    /** A registry control's geometry with a label that is not (yet) in the registry. */
    data class LayoutOverride(
        val slot: String,
        val viewport: AppStoreViewportTier,
        val level: AppStoreDynamicTypeLevel,
        val full: String,
        val short: String,
    ) : AppStoreA11yCaseInput

    /** A registry control's tap targets, as laid out. */
    data class TouchRow(
        val slot: String,
        val viewport: AppStoreViewportTier,
        val level: AppStoreDynamicTypeLevel,
        val language: AppStoreLayoutLanguage,
    ) : AppStoreA11yCaseInput

    /** A row of [count] identical tap targets. */
    data class TouchFrame(
        val widthCPT: Int,
        val heightCPT: Int,
        val count: Int,
        val gapCPT: Int,
    ) : AppStoreA11yCaseInput

    data class Contrast(
        val foregroundRGB: Int,
        val backgroundRGB: Int,
        val textClass: AppStoreTextContrastClass,
    ) : AppStoreA11yCaseInput

    data class Hygiene(
        val language: AppStoreLayoutLanguage,
        val text: String,
    ) : AppStoreA11yCaseInput
}

/**
 * A worked case whose expected result is written out in full, compared
 * character for character by the tests, by the audit and with the decision.
 */
internal data class AppStoreA11yStandardCase(
    val id: String,
    val input: AppStoreA11yCaseInput,
    val expected: String,
)

/** One number of the contract and where it comes from. */
internal data class AppStoreA11yConstant(
    val key: String,
    val value: Int,
    val provenance: AppStoreA11yProvenance,
)

/** The contract's numbers, controls and worked cases. */
internal object AppStoreA11yTrilingualLayoutRegistry {
    /** Apple HIG: the smallest tap target, 44 × 44 pt. */
    const val MIN_TOUCH_TARGET_CPT: Int = 4_400

    /** The smallest space between two neighbouring tap targets, 8 pt. */
    const val MIN_TOUCH_GAP_CPT: Int = 800

    /** A CJK ideograph, kana or full-width sign: 1 em. */
    const val CJK_CHAR_WIDTH_PERMILLE: Int = 1_000

    /** A Latin letter, digit or other character: 0.58 em, with margin. */
    const val LATIN_CHAR_WIDTH_PERMILLE: Int = 580

    /** An ASCII space or punctuation mark: 0.32 em. */
    const val SPACE_WIDTH_PERMILLE: Int = 320

    /** From this Dynamic Type scale up a stackable row always becomes a column. */
    const val STACK_THRESHOLD_PERMILLE: Int = 1_600

    /** WCAG 2.1 AA, normal text: 4.50 : 1, × 100. */
    const val NORMAL_TEXT_MIN_CONTRAST_X100: Int = 450

    /** WCAG 2.1 AA, large text and icons: 3.00 : 1, × 100. */
    const val LARGE_TEXT_MIN_CONTRAST_X100: Int = 300

    /** The FNV-1a 64 digest of [AppStoreA11yTrilingualLayoutEngine.matrixLines]. */
    const val MATRIX_DIGEST: ULong = 0x13C6_49DE_93B7_F5C9uL

    /**
     * Apple's text style sizes at the default (Large) size, cpt: caption 2,
     * caption 1, footnote, subheadline, callout, body, title 3, title 2,
     * title 1, large title.
     */
    val APPLE_TEXT_STYLE_SIZES_CPT: List<Int> = listOf(
        1_100, 1_200, 1_300, 1_500, 1_600, 1_700, 2_000, 2_200, 2_800, 3_400,
    )

    /** Words a Chinese or Japanese label may keep in Latin letters. */
    val LATIN_ALLOWLIST: List<String> = listOf(
        "JR", "MRT", "LRT", "BRT", "km", "iPad", "iPhone", "iOS", "App", "Store", "VoiceOver",
    )

    /** Words that mark a string nobody finished. */
    val PLACEHOLDER_MARKERS: List<String> = listOf("TODO", "FIXME", "TBD", "XXX")

    /**
     * The sRGB channel 0…255 turned linear, × 10 000, rounded half up
     * (IEC 61966-2-1, as WCAG 2.1's relative luminance).
     */
    val SRGB_LINEAR_PERMYRIAD: List<Int> = listOf(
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
    )

    /**
     * Every number of the contract with its source. The slots' geometry and
     * line limits are `gameDefault` too ([pendingKeys]).
     */
    val CONSTANTS: List<AppStoreA11yConstant> = listOf(
        AppStoreA11yConstant("viewport.iphoneCompact", 37_500, PUBLIC_STANDARD),
        AppStoreA11yConstant("viewport.iphoneStandard", 39_300, PUBLIC_STANDARD),
        AppStoreA11yConstant("viewport.iphoneLarge", 43_000, PUBLIC_STANDARD),
        AppStoreA11yConstant("viewport.ipadSplitCompact", 32_000, PUBLIC_STANDARD),
        AppStoreA11yConstant("dynamicType.defaultLarge", 1_000, PUBLIC_STANDARD),
        AppStoreA11yConstant("dynamicType.xLarge", 1_120, GAME_DEFAULT),
        AppStoreA11yConstant("dynamicType.xxLarge", 1_240, GAME_DEFAULT),
        AppStoreA11yConstant("dynamicType.xxxLarge", 1_350, GAME_DEFAULT),
        AppStoreA11yConstant("dynamicType.accessibility1", 1_600, GAME_DEFAULT),
        AppStoreA11yConstant("dynamicType.accessibility2", 1_900, GAME_DEFAULT),
        AppStoreA11yConstant("dynamicType.accessibility3", 2_250, GAME_DEFAULT),
        AppStoreA11yConstant("touch.minTouchTargetCPT", 4_400, PUBLIC_STANDARD),
        AppStoreA11yConstant("touch.minTouchGapCPT", 800, GAME_DEFAULT),
        AppStoreA11yConstant("width.cjkCharWidthPermille", 1_000, GAME_DEFAULT),
        AppStoreA11yConstant("width.latinCharWidthPermille", 580, GAME_DEFAULT),
        AppStoreA11yConstant("width.spaceWidthPermille", 320, GAME_DEFAULT),
        AppStoreA11yConstant("layout.stackThresholdPermille", 1_600, GAME_DEFAULT),
        AppStoreA11yConstant("contrast.normalTextMinContrastX100", 450, PUBLIC_STANDARD),
        AppStoreA11yConstant("contrast.largeTextMinContrastX100", 300, PUBLIC_STANDARD),
        AppStoreA11yConstant("contrast.luminanceRedPermyriad", 2_126, PUBLIC_STANDARD),
        AppStoreA11yConstant("contrast.luminanceGreenPermyriad", 7_152, PUBLIC_STANDARD),
        AppStoreA11yConstant("contrast.luminanceBluePermyriad", 722, PUBLIC_STANDARD),
        AppStoreA11yConstant("contrast.flareOffsetScaled", 5_000_000, PUBLIC_STANDARD),
        AppStoreA11yConstant("math.sRGBLinearTableEntries", 256, EXACT_MATH),
        AppStoreA11yConstant("math.textWidthCeilingDivisor", 1_000, EXACT_MATH),
        AppStoreA11yConstant("math.contrastFloorScale", 100, EXACT_MATH),
        AppStoreA11yConstant("math.matrixDigestBits", 64, EXACT_MATH),
    )

    /** The twelve representative controls of the app. */
    val SLOTS: List<AppStoreA11yLayoutSlot> = listOf(
        AppStoreA11yLayoutSlot(
            id = "toolbarDock", nameZhHant = "底部工具列（5 顆按鈕）",
            widthPermille = 1_000, horizontalInsetCPT = 3_200, itemsPerRow = 5, itemGapCPT = 800, itemPaddingCPT = 200,
            baseFontSizeCPT = 1_100, maxLines = 1, stackable = true, tappable = true, controlHeightCPT = 4_800,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0x3C3C43, backgroundRGB = 0xF2F2F7),
            dark = AppStoreColorPair(foregroundRGB = 0xEBEBF5, backgroundRGB = 0x2C2C2E),
            zhHant = AppStoreTrilingualLabel(full = "時刻表", short = "時刻"),
            ja = AppStoreTrilingualLabel(full = "時刻表", short = "時刻"),
            en = AppStoreTrilingualLabel(full = "Timetable", short = "Times"),
        ),
        AppStoreA11yLayoutSlot(
            id = "segmentedTabCapsule", nameZhHant = "分頁膠囊（4 個分頁）",
            widthPermille = 1_000, horizontalInsetCPT = 3_200, itemsPerRow = 4, itemGapCPT = 800, itemPaddingCPT = 400,
            baseFontSizeCPT = 1_300, maxLines = 1, stackable = true, tappable = true, controlHeightCPT = 4_400,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0x000000, backgroundRGB = 0xFFFFFF),
            dark = AppStoreColorPair(foregroundRGB = 0xFFFFFF, backgroundRGB = 0x1C1C1E),
            zhHant = AppStoreTrilingualLabel(full = "財務報表", short = "財務"),
            ja = AppStoreTrilingualLabel(full = "財務諸表", short = "財務"),
            en = AppStoreTrilingualLabel(full = "Finances", short = "Money"),
        ),
        AppStoreA11yLayoutSlot(
            id = "buyLineCardTitle", nameZhHant = "買線卡片標題",
            widthPermille = 1_000, horizontalInsetCPT = 3_200, itemsPerRow = 1, itemGapCPT = 0, itemPaddingCPT = 1_600,
            baseFontSizeCPT = 2_200, maxLines = 2, stackable = false, tappable = true, controlHeightCPT = 4_400,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0x000000, backgroundRGB = 0xF2F2F7),
            dark = AppStoreColorPair(foregroundRGB = 0xFFFFFF, backgroundRGB = 0x2C2C2E),
            zhHant = AppStoreTrilingualLabel(full = "購買京都市營地下鐵烏丸線", short = "購買烏丸線"),
            ja = AppStoreTrilingualLabel(full = "京都市営地下鉄烏丸線を購入", short = "烏丸線を購入"),
            en = AppStoreTrilingualLabel(full = "Buy Kyoto Municipal Subway Karasuma Line", short = "Buy Karasuma Line"),
        ),
        AppStoreA11yLayoutSlot(
            id = "lineStatusBadge", nameZhHant = "路線狀態徽章",
            widthPermille = 320, horizontalInsetCPT = 0, itemsPerRow = 1, itemGapCPT = 0, itemPaddingCPT = 800,
            baseFontSizeCPT = 1_300, maxLines = 2, stackable = false, tappable = false, controlHeightCPT = 2_800,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0xFFFFFF, backgroundRGB = 0xB3261E),
            dark = AppStoreColorPair(foregroundRGB = 0x000000, backgroundRGB = 0xFF9F0A),
            zhHant = AppStoreTrilingualLabel(full = "運轉延誤", short = "延誤"),
            ja = AppStoreTrilingualLabel(full = "運転見合わせ", short = "見合わせ"),
            en = AppStoreTrilingualLabel(full = "Delayed", short = "Late"),
        ),
        AppStoreA11yLayoutSlot(
            id = "timetableRow", nameZhHant = "時刻表行",
            widthPermille = 1_000, horizontalInsetCPT = 3_200, itemsPerRow = 1, itemGapCPT = 0, itemPaddingCPT = 800,
            baseFontSizeCPT = 1_700, maxLines = 2, stackable = false, tappable = true, controlHeightCPT = 4_400,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0x1C1C1E, backgroundRGB = 0xFFFFFF),
            dark = AppStoreColorPair(foregroundRGB = 0xF2F2F7, backgroundRGB = 0x1C1C1E),
            zhHant = AppStoreTrilingualLabel(full = "08:12 快速 往千里中央", short = "08:12 快速"),
            ja = AppStoreTrilingualLabel(full = "08:12 快速 千里中央行", short = "08:12 快速"),
            en = AppStoreTrilingualLabel(full = "08:12 Rapid for Senri-Chuo", short = "08:12 Rapid"),
        ),
        AppStoreA11yLayoutSlot(
            id = "financeFigureColumn", nameZhHant = "財務數字欄",
            widthPermille = 500, horizontalInsetCPT = 1_600, itemsPerRow = 1, itemGapCPT = 0, itemPaddingCPT = 400,
            baseFontSizeCPT = 1_500, maxLines = 2, stackable = false, tappable = false, controlHeightCPT = 4_400,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0x1D6B3A, backgroundRGB = 0xFFFFFF),
            dark = AppStoreColorPair(foregroundRGB = 0x30D158, backgroundRGB = 0x1C1C1E),
            zhHant = AppStoreTrilingualLabel(full = "本月營業利益", short = "營業利益"),
            ja = AppStoreTrilingualLabel(full = "今月の営業利益", short = "営業利益"),
            en = AppStoreTrilingualLabel(full = "Operating profit", short = "Profit"),
        ),
        AppStoreA11yLayoutSlot(
            id = "tutorialHintButton", nameZhHant = "教學提示鈕（2 顆並排）",
            widthPermille = 1_000, horizontalInsetCPT = 3_200, itemsPerRow = 2, itemGapCPT = 800, itemPaddingCPT = 800,
            baseFontSizeCPT = 1_700, maxLines = 2, stackable = true, tappable = true, controlHeightCPT = 4_400,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0xFFFFFF, backgroundRGB = 0x0064D2),
            dark = AppStoreColorPair(foregroundRGB = 0xFFFFFF, backgroundRGB = 0x0A5CC2),
            zhHant = AppStoreTrilingualLabel(full = "示範給我看", short = "示範"),
            ja = AppStoreTrilingualLabel(full = "やってみせて", short = "見本"),
            en = AppStoreTrilingualLabel(full = "Show me how", short = "Show me"),
        ),
        AppStoreA11yLayoutSlot(
            id = "lineNameNarrowCard", nameZhHant = "窄卡路線名（雙欄）",
            widthPermille = 500, horizontalInsetCPT = 1_600, itemsPerRow = 1, itemGapCPT = 0, itemPaddingCPT = 400,
            baseFontSizeCPT = 1_300, maxLines = 1, stackable = false, tappable = true, controlHeightCPT = 4_400,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0x3C3C43, backgroundRGB = 0xFFFFFF),
            dark = AppStoreColorPair(foregroundRGB = 0xEBEBF5, backgroundRGB = 0x1C1C1E),
            zhHant = AppStoreTrilingualLabel(full = "京都市營地下鐵烏丸線", short = "烏丸線"),
            ja = AppStoreTrilingualLabel(full = "京都市営地下鉄烏丸線", short = "烏丸線"),
            en = AppStoreTrilingualLabel(full = "Karasuma Line", short = "Karasuma"),
        ),
        AppStoreA11yLayoutSlot(
            id = "followTrainCard", nameZhHant = "跟車卡路線名",
            widthPermille = 600, horizontalInsetCPT = 1_600, itemsPerRow = 1, itemGapCPT = 0, itemPaddingCPT = 800,
            baseFontSizeCPT = 1_500, maxLines = 1, stackable = false, tappable = true, controlHeightCPT = 4_400,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0x000000, backgroundRGB = 0xFFFFFF),
            dark = AppStoreColorPair(foregroundRGB = 0xFFFFFF, backgroundRGB = 0x000000),
            zhHant = AppStoreTrilingualLabel(full = "北大阪急行電鐵南北線", short = "北急線"),
            ja = AppStoreTrilingualLabel(full = "北大阪急行電鉄南北線", short = "北急線"),
            en = AppStoreTrilingualLabel(full = "Kita-Osaka Kyuko Namboku Line", short = "Kitakyu"),
        ),
        AppStoreA11yLayoutSlot(
            id = "settingsToggleRow", nameZhHant = "設定開關列",
            widthPermille = 1_000, horizontalInsetCPT = 3_200, itemsPerRow = 1, itemGapCPT = 0, itemPaddingCPT = 1_600,
            baseFontSizeCPT = 1_700, maxLines = 3, stackable = false, tappable = true, controlHeightCPT = 4_400,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0x000000, backgroundRGB = 0xFFFFFF),
            dark = AppStoreColorPair(foregroundRGB = 0xFFFFFF, backgroundRGB = 0x1C1C1E),
            zhHant = AppStoreTrilingualLabel(full = "減少地圖動態效果", short = "減少動態"),
            ja = AppStoreTrilingualLabel(full = "地図の動きを減らす", short = "動きを減らす"),
            en = AppStoreTrilingualLabel(full = "Reduce map motion", short = "Less motion"),
        ),
        AppStoreA11yLayoutSlot(
            id = "alertActionButton", nameZhHant = "提示框動作鈕（2 顆並排）",
            widthPermille = 1_000, horizontalInsetCPT = 3_200, itemsPerRow = 2, itemGapCPT = 800, itemPaddingCPT = 800,
            baseFontSizeCPT = 1_700, maxLines = 2, stackable = true, tappable = true, controlHeightCPT = 4_400,
            contrastClass = NORMAL_TEXT,
            light = AppStoreColorPair(foregroundRGB = 0x0064D2, backgroundRGB = 0xFFFFFF),
            dark = AppStoreColorPair(foregroundRGB = 0x0A84FF, backgroundRGB = 0x1C1C1E),
            zhHant = AppStoreTrilingualLabel(full = "確認購買", short = "購買"),
            ja = AppStoreTrilingualLabel(full = "購入を確定", short = "購入"),
            en = AppStoreTrilingualLabel(full = "Confirm purchase", short = "Buy"),
        ),
        AppStoreA11yLayoutSlot(
            id = "whatsNewHeadline", nameZhHant = "新功能標題",
            widthPermille = 1_000, horizontalInsetCPT = 3_200, itemsPerRow = 1, itemGapCPT = 0, itemPaddingCPT = 1_600,
            baseFontSizeCPT = 2_200, maxLines = 3, stackable = false, tappable = false, controlHeightCPT = 4_400,
            contrastClass = LARGE_TEXT_OR_ICON,
            light = AppStoreColorPair(foregroundRGB = 0x6C6C70, backgroundRGB = 0xFFFFFF),
            dark = AppStoreColorPair(foregroundRGB = 0x8E8E93, backgroundRGB = 0x1C1C1E),
            zhHant = AppStoreTrilingualLabel(full = "新增名古屋與京阪神路線", short = "新路線"),
            ja = AppStoreTrilingualLabel(full = "名古屋と京阪神の路線を追加", short = "新しい路線"),
            en = AppStoreTrilingualLabel(full = "New lines in Nagoya and Kansai", short = "New lines"),
        ),
    )

    /** The sixteen worked cases. */
    val STANDARD_CASES: List<AppStoreA11yStandardCase> = listOf(
        AppStoreA11yStandardCase(
            id = "C01-se-toolbar-touch",
            input = TouchRow(slot = "toolbarDock", viewport = IPHONE_COMPACT, level = DEFAULT_LARGE, language = ZH_HANT),
            expected = "touchPass;width=6220;height=4800;gap=800",
        ),
        AppStoreA11yStandardCase(
            id = "C02-se-toolbar-label-en",
            input = Layout(slot = "toolbarDock", language = EN, viewport = IPHONE_COMPACT, level = DEFAULT_LARGE),
            expected = "fitsSingleLine;lines=1;text=5742;avail=5820",
        ),
        AppStoreA11yStandardCase(
            id = "C03-ipad320-buyline-zh",
            input = Layout(slot = "buyLineCardTitle", language = ZH_HANT, viewport = IPAD_SPLIT_COMPACT, level = DEFAULT_LARGE),
            expected = "wrapsWithinLineLimit;lines=2;text=26400;avail=25600",
        ),
        AppStoreA11yStandardCase(
            id = "C04-ipad320-buyline-ja",
            input = Layout(slot = "buyLineCardTitle", language = JA, viewport = IPAD_SPLIT_COMPACT, level = DEFAULT_LARGE),
            expected = "wrapsWithinLineLimit;lines=2;text=28600;avail=25600",
        ),
        AppStoreA11yStandardCase(
            id = "C05-ipad320-buyline-en-xxxl",
            input = Layout(slot = "buyLineCardTitle", language = EN, viewport = IPAD_SPLIT_COMPACT, level = XXX_LARGE),
            expected = "useShortLabelFallback;lines=2;text=27740;avail=25600",
        ),
        AppStoreA11yStandardCase(
            id = "C06-toolbar-ax2-stack",
            input = Layout(slot = "toolbarDock", language = ZH_HANT, viewport = IPHONE_STANDARD, level = ACCESSIBILITY_2),
            expected = "switchToVerticalStack;lines=1;text=6270;avail=35700",
        ),
        AppStoreA11yStandardCase(
            id = "C07-karasuma-narrow-card",
            input = Layout(slot = "lineNameNarrowCard", language = JA, viewport = IPHONE_COMPACT, level = XXX_LARGE),
            expected = "useShortLabelFallback;lines=1;text=5265;avail=16350",
        ),
        AppStoreA11yStandardCase(
            id = "C08-kitakyu-follow-card",
            input = Layout(slot = "followTrainCard", language = JA, viewport = IPAD_SPLIT_COMPACT, level = X_LARGE),
            expected = "useShortLabelFallback;lines=1;text=5040;avail=16000",
        ),
        AppStoreA11yStandardCase(
            id = "C09-ipad320-unshortened-title-ax3",
            input = LayoutOverride(
                slot = "buyLineCardTitle", viewport = IPAD_SPLIT_COMPACT, level = ACCESSIBILITY_3,
                full = "Purchase the Kyoto Municipal Subway Karasuma Line", short = "Purchase the Karasuma Line",
            ),
            expected = "truncatedViolation;lines=3;text=70785;avail=25600",
        ),
        AppStoreA11yStandardCase(
            id = "C10-40pt-button",
            input = TouchFrame(widthCPT = 4_000, heightCPT = 4_000, count = 1, gapCPT = 0),
            expected = "touchTargetTooSmall;width=4000;height=4000;gap=0",
        ),
        AppStoreA11yStandardCase(
            id = "C11-4pt-gap",
            input = TouchFrame(widthCPT = 4_400, heightCPT = 4_400, count = 3, gapCPT = 400),
            expected = "touchGapTooSmall;width=4400;height=4400;gap=400",
        ),
        AppStoreA11yStandardCase(
            id = "C12-light-gray-on-white",
            input = Contrast(foregroundRGB = 0x98999A, backgroundRGB = 0xFFFFFF, textClass = NORMAL_TEXT),
            expected = "contrastViolation;ratio=285;min=450",
        ),
        AppStoreA11yStandardCase(
            id = "C13-dark-mode-high-contrast",
            input = Contrast(foregroundRGB = 0xF2F2F7, backgroundRGB = 0x1C1C1E, textClass = NORMAL_TEXT),
            expected = "contrastPass;ratio=1525;min=450",
        ),
        AppStoreA11yStandardCase(
            id = "C14-black-on-white",
            input = Contrast(foregroundRGB = 0x000000, backgroundRGB = 0xFFFFFF, textClass = NORMAL_TEXT),
            expected = "contrastPass;ratio=2100;min=450",
        ),
        AppStoreA11yStandardCase(
            id = "C15-gray-767676-threshold",
            input = Contrast(foregroundRGB = 0x767676, backgroundRGB = 0xFFFFFF, textClass = NORMAL_TEXT),
            expected = "contrastPass;ratio=454;min=450",
        ),
        AppStoreA11yStandardCase(
            id = "C16-ja-placeholder-leak",
            input = Hygiene(language = JA, text = "%@を購入"),
            expected = "placeholderLeak",
        ),
    )

    /** The slot that has this id, if any. */
    fun slot(id: String): AppStoreA11yLayoutSlot? = SLOTS.firstOrNull { it.id == id }

    /**
     * Every `gameDefault` number, which `--pending` lists until it is measured
     * on devices: the constants so marked, then each slot's geometry and line
     * limit.
     */
    val pendingKeys: List<String>
        get() = CONSTANTS.filter { it.provenance == GAME_DEFAULT }.map { it.key } +
            SLOTS.flatMap { listOf("slot.${it.id}.geometry", "slot.${it.id}.maxLines") }
}
