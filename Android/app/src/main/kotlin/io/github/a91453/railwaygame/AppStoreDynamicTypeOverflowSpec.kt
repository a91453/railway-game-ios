package io.github.a91453.railwaygame

/*
 * Decision 2104: Android 1:1 deterministic counterpart of iOS Decision 1561
 * (`Sources/GamePresentation/AppStoreDynamicTypeOverflowSpec.swift`).
 *
 * The Dynamic Type text expansion (XS to AX5, twelve sizes) and narrow-window
 * line budget contract on four extreme window widths in Traditional Chinese,
 * Japanese and English, with a deterministic greedy line breaker (CJK may
 * break between characters except before kinsoku marks; Latin breaks only at
 * ASCII spaces).
 *
 * All numbers are 64-bit whole integers (`Long`, matching Swift's 64-bit
 * `Int`): window and component widths in milli-points (1 pt = 1,000 mpt),
 * glyph widths in thousandths of an em (`emMillipoints`), text widths in
 * micro-points (em thousandths times milli-points, so no rounding happens
 * until reported), and ratios in permille. Zero floating-point numbers or
 * Android platform types appear here.
 */

/** Where a number of this contract comes from. */
internal enum class DynamicTypeOverflowProvenance(val rawValue: String) {
    /** A published Apple Human Interface Guidelines value. */
    PUBLIC_STANDARD("publicStandard"),

    /** Follows from arithmetic alone. */
    EXACT_MATH("exactMath"),

    /** The game's own choice; listed by `--pending` until measured on devices. */
    GAME_DEFAULT("gameDefault"),
    ;

    companion object {
        fun fromRaw(raw: String): DynamicTypeOverflowProvenance? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** One number of the contract, with where it comes from. */
internal data class DynamicTypeOverflowConstant(
    val key: String,
    val value: Long,
    val provenance: DynamicTypeOverflowProvenance,
    val note: String,
)

/** The twelve Dynamic Type sizes, smallest first. */
internal enum class DynamicTypeOverflowSize(val rawValue: String) {
    EXTRA_SMALL("extraSmall"),
    SMALL("small"),
    MEDIUM("medium"),
    LARGE("large"),
    EXTRA_LARGE("extraLarge"),
    EXTRA_EXTRA_LARGE("extraExtraLarge"),
    EXTRA_EXTRA_EXTRA_LARGE("extraExtraExtraLarge"),
    ACCESSIBILITY_1("accessibility1"),
    ACCESSIBILITY_2("accessibility2"),
    ACCESSIBILITY_3("accessibility3"),
    ACCESSIBILITY_4("accessibility4"),
    ACCESSIBILITY_5("accessibility5"),
    ;

    /** The key of this size's scale in [AppStoreDynamicTypeOverflowRegistry.constants]. */
    val constantKey: String get() = "dynamicType.$rawValue"

    /** The text size against the default (large) size, in permille. */
    val scalePermille: Long get() = AppStoreDynamicTypeOverflowRegistry.value(constantKey)

    companion object {
        fun fromRaw(raw: String): DynamicTypeOverflowSize? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The four extreme window widths the release is checked on. */
internal enum class DynamicTypeOverflowViewport(val rawValue: String) {
    /** iPhone SE, 375 pt. */
    IPHONE_SE_375("iphoneSE375"),

    /** iPhone Pro, 393 pt. */
    IPHONE_PRO_393("iphonePro393"),

    /** iPad mini in portrait, 744 pt. */
    IPAD_MINI_744("ipadMini744"),

    /** An iPad one-third split or Slide Over, 320 pt: the narrowest. */
    SPLIT_THIRD_320("splitThird320"),
    ;

    val constantKey: String get() = "viewport.$rawValue"

    /** The window's width, in whole points. */
    val widthPt: Long get() = AppStoreDynamicTypeOverflowRegistry.value(constantKey)

    companion object {
        fun fromRaw(raw: String): DynamicTypeOverflowViewport? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The three display languages. */
internal enum class DynamicTypeOverflowLanguage(val rawValue: String) {
    ZH_HANT("zh-Hant"),
    JA("ja"),
    EN("en"),
    ;

    companion object {
        fun fromRaw(raw: String): DynamicTypeOverflowLanguage? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The three container kinds and the lines each allows. */
internal enum class DynamicTypeOverflowContainerKind(val rawValue: String) {
    /** A HUD or toolbar button label, or a figure that must stay on one line. */
    HUD_BUTTON_LABEL("hudButtonLabel"),

    /** A train service row, station title row or settings row. */
    TRAIN_SERVICE_ROW("trainServiceRow"),

    /** A line acquisition (purchase) card. */
    ACQUISITION_CARD("acquisitionCard"),
    ;

    val constantKey: String get() = "container.$rawValue.maxLines"

    /** The most lines a text may take in this container. */
    val maxLines: Long get() = AppStoreDynamicTypeOverflowRegistry.value(constantKey)

    companion object {
        fun fromRaw(raw: String): DynamicTypeOverflowContainerKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** What happens to a text in its container, tried in this order. */
internal enum class DynamicTypeOverflowDisposition(val rawValue: String) {
    /** Side by side, on one line. */
    FITS_SINGLE_LINE("fitsSingleLine"),

    /** Side by side, wrapped within the container's line budget. */
    WRAP_WITHIN_BUDGET("wrapWithinBudget"),

    /** The row's parts are stacked vertically and the text fits the budget there. */
    SWITCH_TO_VERTICAL_STACK("switchToVerticalStack"),

    /** Nothing fits: the text would be cut off, so it must be shortened. */
    OVERFLOW_TRUNCATION_VIOLATION("overflowTruncationViolation"),
    ;

    companion object {
        fun fromRaw(raw: String): DynamicTypeOverflowDisposition? = entries.firstOrNull { it.rawValue == raw }
    }
}

/**
 * A high-risk control: its geometry in whole points (scaled with the text
 * where [accessoryScales] says so).
 */
internal data class DynamicTypeOverflowComponent(
    val id: String,
    val title: String,
    val kind: DynamicTypeOverflowContainerKind,
    /** The row's share of the window width, in permille. */
    val widthPermille: Long,
    /** The safe margin on each side of the row. */
    val horizontalInsetPt: Long,
    /** Equal items side by side (toolbar buttons); 1 for a single text. */
    val itemsPerRow: Long,
    val itemGapPt: Long,
    /** The text's inner padding on each side. */
    val itemPaddingPt: Long,
    /** A badge before the text (a route number), 0 when none. */
    val leadingAccessoryPt: Long,
    /** A control after the text (a fare button, a switch), 0 when none. */
    val trailingAccessoryPt: Long,
    /** Whether the accessories grow with Dynamic Type. */
    val accessoryScales: Boolean,
    /** The text style's size at the default (large) size. */
    val basePt: Long,
    /** Whether the row may stack its parts vertically. */
    val stackable: Boolean,
) {
    /** The key of this component's geometry in the pending list. */
    val geometryKey: String get() = "component.$id.geometry"
}

/** A real interface string in three languages, placed in one component. */
internal data class DynamicTypeOverflowTerm(
    val id: String,
    val componentID: String,
    val zhHant: String,
    val ja: String,
    val en: String,
) {
    fun text(language: DynamicTypeOverflowLanguage): String = when (language) {
        DynamicTypeOverflowLanguage.ZH_HANT -> zhHant
        DynamicTypeOverflowLanguage.JA -> ja
        DynamicTypeOverflowLanguage.EN -> en
    }
}

/**
 * A real-use situation: one component, window and size, three texts, and
 * what must happen to each.
 */
internal data class DynamicTypeOverflowScenario(
    val id: String,
    val title: String,
    val componentID: String,
    val viewport: DynamicTypeOverflowViewport,
    val size: DynamicTypeOverflowSize,
    val zhHant: String,
    val ja: String,
    val en: String,
    val expectedZhHant: DynamicTypeOverflowDisposition,
    val expectedJa: DynamicTypeOverflowDisposition,
    val expectedEn: DynamicTypeOverflowDisposition,
)

/** What a standard audit case lays out. */
internal sealed interface DynamicTypeOverflowCaseInput {
    /** A registry term in one language, window and size. */
    data class Term(
        val id: String,
        val language: DynamicTypeOverflowLanguage,
        val viewport: DynamicTypeOverflowViewport,
        val size: DynamicTypeOverflowSize,
    ) : DynamicTypeOverflowCaseInput

    /**
     * Any text in a component, with the window width and line budget given
     * directly, so that invalid input can be rejected.
     */
    data class Custom(
        val componentID: String,
        val text: String,
        val viewportPt: Long,
        val size: DynamicTypeOverflowSize,
        val maxLines: Long,
    ) : DynamicTypeOverflowCaseInput
}

/** A standard audit case and its expected result, compared verbatim. */
internal data class DynamicTypeOverflowAuditCase(
    val id: String,
    val title: String,
    val input: DynamicTypeOverflowCaseInput,
    val expected: String,
)

/** A number still to be measured on devices. */
internal data class DynamicTypeOverflowPendingAssumption(
    val key: String,
    val note: String,
)

internal object AppStoreDynamicTypeOverflowRegistry {
    // Constants (mirrored 1:1 from Sources/GamePresentation/AppStoreDynamicTypeOverflowSpec.swift)

    val constants: List<DynamicTypeOverflowConstant> = listOf(
        DynamicTypeOverflowConstant("dynamicType.extraSmall", 820L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 14 / 17 pt, about 0.824"),
        DynamicTypeOverflowConstant("dynamicType.small", 880L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 15 / 17 pt, about 0.882"),
        DynamicTypeOverflowConstant("dynamicType.medium", 940L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 16 / 17 pt, about 0.941"),
        DynamicTypeOverflowConstant("dynamicType.large", 1_000L, DynamicTypeOverflowProvenance.PUBLIC_STANDARD, "the iOS default size"),
        DynamicTypeOverflowConstant("dynamicType.extraLarge", 1_120L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 19 / 17 pt, about 1.118"),
        DynamicTypeOverflowConstant("dynamicType.extraExtraLarge", 1_240L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 21 / 17 pt, about 1.235"),
        DynamicTypeOverflowConstant("dynamicType.extraExtraExtraLarge", 1_350L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 23 / 17 pt, about 1.353"),
        DynamicTypeOverflowConstant("dynamicType.accessibility1", 1_650L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 28 / 17 pt, about 1.647"),
        DynamicTypeOverflowConstant("dynamicType.accessibility2", 1_940L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 33 / 17 pt, about 1.941"),
        DynamicTypeOverflowConstant("dynamicType.accessibility3", 2_350L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 40 / 17 pt, about 2.353"),
        DynamicTypeOverflowConstant("dynamicType.accessibility4", 2_760L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 47 / 17 pt, about 2.765"),
        DynamicTypeOverflowConstant("dynamicType.accessibility5", 3_100L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "HIG body 53 / 17 pt, about 3.118, kept at 3.10"),
        DynamicTypeOverflowConstant("viewport.iphoneSE375", 375L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "iPhone SE width chosen as the narrow phone"),
        DynamicTypeOverflowConstant("viewport.iphonePro393", 393L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "iPhone Pro width chosen as the common phone"),
        DynamicTypeOverflowConstant("viewport.ipadMini744", 744L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "iPad mini portrait width chosen as the small tablet"),
        DynamicTypeOverflowConstant("viewport.splitThird320", 320L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "one-third split and Slide Over width, the narrowest window"),
        DynamicTypeOverflowConstant("container.hudButtonLabel.maxLines", 1L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "a HUD button label or a figure stays on one line"),
        DynamicTypeOverflowConstant("container.trainServiceRow.maxLines", 2L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "a service, station or settings row takes at most two lines"),
        DynamicTypeOverflowConstant("container.acquisitionCard.maxLines", 3L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "a purchase card title takes at most three lines"),
        DynamicTypeOverflowConstant("width.cjkFullWidth", 1_000L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "Han, kana, Hangul and full-width marks, 1 em"),
        DynamicTypeOverflowConstant("width.latinWide", 900L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "m, w, M, W, @ and percent"),
        DynamicTypeOverflowConstant("width.latinUpper", 680L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "other capital letters"),
        DynamicTypeOverflowConstant("width.digit", 600L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "digits other than 1, tabular"),
        DynamicTypeOverflowConstant("width.latinLower", 560L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "other small letters"),
        DynamicTypeOverflowConstant("width.latinNarrow", 300L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "i, j, l, I, 1 and narrow marks such as the full stop, comma and colon"),
        DynamicTypeOverflowConstant("width.space", 300L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "the ASCII space"),
        DynamicTypeOverflowConstant("width.other", 600L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "any other glyph (hyphen, ampersand, slash)"),
        DynamicTypeOverflowConstant("metrics.lineHeightPermille", 1_200L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "line height 1.2 times the font size"),
        DynamicTypeOverflowConstant("metrics.verticalPaddingPt", 8L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "padding above and below a text block"),
        DynamicTypeOverflowConstant("layout.forceStackFromPermille", 1_940L, DynamicTypeOverflowProvenance.GAME_DEFAULT, "from accessibility 2 a stackable row always stacks"),
        DynamicTypeOverflowConstant("math.milliPerPoint", 1_000L, DynamicTypeOverflowProvenance.EXACT_MATH, "geometry in milli-points"),
        DynamicTypeOverflowConstant("math.microPerMilli", 1_000L, DynamicTypeOverflowProvenance.EXACT_MATH, "text widths in micro-points, em thousandths times milli-points"),
        DynamicTypeOverflowConstant("math.riskCapPermille", 9_999L, DynamicTypeOverflowProvenance.EXACT_MATH, "the risk ratio when there is no room at all"),
        DynamicTypeOverflowConstant("math.matrixDigestBits", 64L, DynamicTypeOverflowProvenance.EXACT_MATH, "FNV-1a 64 over the whole matrix"),
    )

    /**
     * Unicode scalars measured as full-width CJK (1 em) and breakable between
     * any two of them: Hangul Jamo, CJK radicals and marks, kana, Bopomofo,
     * Han (extension A and the unified block), Hangul syllables,
     * compatibility ideographs and full-width forms.
     */
    val cjkScalarRanges: List<IntRange> = listOf(
        0x1100..0x11FF,
        0x2E80..0x303F,
        0x3040..0x30FF,
        0x3100..0x31FF,
        0x3400..0x4DBF,
        0x4E00..0x9FFF,
        0xAC00..0xD7AF,
        0xF900..0xFAFF,
        0xFF01..0xFF60,
        0xFFE0..0xFFE6,
    )

    /**
     * Small kana, the prolonged sound mark and closing marks may not start a
     * line (a short kinsoku rule): each sticks to the glyph before it.
     */
    const val NO_BREAK_BEFORE_SCALARS: String = "、。，．）」』】！？：；ー・ぁぃぅぇぉっゃゅょァィゥェォッャュョ"

    /**
     * Latin glyphs of the narrow and wide classes; digit, capital and small
     * letter classes follow from ASCII.
     */
    const val LATIN_NARROW_SCALARS: String = "ijlI1.,:;!'|"
    const val LATIN_WIDE_SCALARS: String = "mwMW@%"

    // Components

    val components: List<DynamicTypeOverflowComponent> = listOf(
        DynamicTypeOverflowComponent(
            id = "buildToolbarCapsule",
            title = "底部建置工具列膠囊",
            kind = DynamicTypeOverflowContainerKind.HUD_BUTTON_LABEL,
            widthPermille = 1_000L,
            horizontalInsetPt = 16L,
            itemsPerRow = 4L,
            itemGapPt = 8L,
            itemPaddingPt = 4L,
            leadingAccessoryPt = 0L,
            trailingAccessoryPt = 0L,
            accessoryScales = false,
            basePt = 11L,
            stackable = true,
        ),
        DynamicTypeOverflowComponent(
            id = "routePurchaseCardTitle",
            title = "路線購買確認卡標題",
            kind = DynamicTypeOverflowContainerKind.ACQUISITION_CARD,
            widthPermille = 1_000L,
            horizontalInsetPt = 16L,
            itemsPerRow = 1L,
            itemGapPt = 0L,
            itemPaddingPt = 12L,
            leadingAccessoryPt = 0L,
            trailingAccessoryPt = 0L,
            accessoryScales = false,
            basePt = 17L,
            stackable = false,
        ),
        DynamicTypeOverflowComponent(
            id = "stationBilingualTitleRow",
            title = "車站雙語標題列（路線編號＋站名＋票價按鈕）",
            kind = DynamicTypeOverflowContainerKind.TRAIN_SERVICE_ROW,
            widthPermille = 1_000L,
            horizontalInsetPt = 16L,
            itemsPerRow = 1L,
            itemGapPt = 8L,
            itemPaddingPt = 4L,
            leadingAccessoryPt = 28L,
            trailingAccessoryPt = 64L,
            accessoryScales = true,
            basePt = 17L,
            stackable = true,
        ),
        DynamicTypeOverflowComponent(
            id = "trainServiceRow",
            title = "車次列（時刻＋車種＋往何處＋月台）",
            kind = DynamicTypeOverflowContainerKind.TRAIN_SERVICE_ROW,
            widthPermille = 1_000L,
            horizontalInsetPt = 16L,
            itemsPerRow = 1L,
            itemGapPt = 8L,
            itemPaddingPt = 4L,
            leadingAccessoryPt = 0L,
            trailingAccessoryPt = 32L,
            accessoryScales = true,
            basePt = 15L,
            stackable = true,
        ),
        DynamicTypeOverflowComponent(
            id = "settingsToggleRow",
            title = "設定頁切換開關列",
            kind = DynamicTypeOverflowContainerKind.TRAIN_SERVICE_ROW,
            widthPermille = 1_000L,
            horizontalInsetPt = 16L,
            itemsPerRow = 1L,
            itemGapPt = 12L,
            itemPaddingPt = 0L,
            leadingAccessoryPt = 0L,
            trailingAccessoryPt = 51L,
            accessoryScales = false,
            basePt = 17L,
            stackable = true,
        ),
        DynamicTypeOverflowComponent(
            id = "fareAmountColumn",
            title = "價目金額欄（雙欄並排）",
            kind = DynamicTypeOverflowContainerKind.HUD_BUTTON_LABEL,
            widthPermille = 1_000L,
            horizontalInsetPt = 16L,
            itemsPerRow = 2L,
            itemGapPt = 8L,
            itemPaddingPt = 4L,
            leadingAccessoryPt = 0L,
            trailingAccessoryPt = 0L,
            accessoryScales = false,
            basePt = 15L,
            stackable = true,
        ),
    )

    // Terms

    val terms: List<DynamicTypeOverflowTerm> = listOf(
        DynamicTypeOverflowTerm("T01-toolbar-build", "buildToolbarCapsule", "建造", "建設", "Build"),
        DynamicTypeOverflowTerm("T02-toolbar-timetable", "buildToolbarCapsule", "時刻表", "時刻表", "Timetable"),
        DynamicTypeOverflowTerm("T03-toolbar-finance", "buildToolbarCapsule", "財務", "財務", "Finance"),
        DynamicTypeOverflowTerm("T04-card-buy-line", "routePurchaseCardTitle", "購買淡水信義線", "淡水信義線を購入", "Buy the Tamsui Line"),
        DynamicTypeOverflowTerm("T05-station-kansai-airport", "stationBilingualTitleRow", "關西國際機場", "関西国際空港", "Kansai Airport"),
        DynamicTypeOverflowTerm("T06-station-ujiyamada", "stationBilingualTitleRow", "宇治山田", "宇治山田", "Ujiyamada"),
        DynamicTypeOverflowTerm("T07-service-keelung", "trainServiceRow", "08:12 區間快 往基隆", "08:12 区間快速 基隆行き", "08:12 Local to Keelung"),
        DynamicTypeOverflowTerm("T08-settings-motion", "settingsToggleRow", "減少地圖動態", "地図の動きを減らす", "Reduce motion"),
        DynamicTypeOverflowTerm("T09-settings-bilingual", "settingsToggleRow", "雙語站名", "二言語の駅名", "Bilingual names"),
        DynamicTypeOverflowTerm("T10-fare-amount", "fareAmountColumn", "票價 1,280", "運賃 1,280", "Fare 1,280"),
    )

    // Scenarios

    val standardScenarios: List<DynamicTypeOverflowScenario> = listOf(
        DynamicTypeOverflowScenario(
            id = "S01-se-large-toolbar",
            title = "iPhone SE 375 pt 預設字級，工具列「建造」三語單行",
            componentID = "buildToolbarCapsule",
            viewport = DynamicTypeOverflowViewport.IPHONE_SE_375,
            size = DynamicTypeOverflowSize.LARGE,
            zhHant = "建造",
            ja = "建設",
            en = "Build",
            expectedZhHant = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            expectedJa = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            expectedEn = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
        ),
        DynamicTypeOverflowScenario(
            id = "S02-ja-kansai-airport-ax3",
            title = "日文長站名「関西国際空港」在 iPhone SE、AX3 轉垂直堆疊",
            componentID = "stationBilingualTitleRow",
            viewport = DynamicTypeOverflowViewport.IPHONE_SE_375,
            size = DynamicTypeOverflowSize.ACCESSIBILITY_3,
            zhHant = "關西國際機場",
            ja = "関西国際空港",
            en = "Kansai Airport",
            expectedZhHant = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
            expectedJa = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
            expectedEn = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
        ),
        DynamicTypeOverflowScenario(
            id = "S03-split320-purchasing-building",
            title = "英文「Purchasing & Building」在 320 pt 分割視窗超出單行膠囊",
            componentID = "buildToolbarCapsule",
            viewport = DynamicTypeOverflowViewport.SPLIT_THIRD_320,
            size = DynamicTypeOverflowSize.LARGE,
            zhHant = "購買與建造",
            ja = "購入と建設",
            en = "Purchasing & Building",
            expectedZhHant = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            expectedJa = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            expectedEn = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
        ),
        DynamicTypeOverflowScenario(
            id = "S04-split320-service-ax5",
            title = "AX5 超大字體下 320 pt 車次列三語展開",
            componentID = "trainServiceRow",
            viewport = DynamicTypeOverflowViewport.SPLIT_THIRD_320,
            size = DynamicTypeOverflowSize.ACCESSIBILITY_5,
            zhHant = "08:12 區間快 往基隆",
            ja = "08:12 区間快速 基隆行き",
            en = "08:12 Local to Keelung",
            expectedZhHant = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
            expectedJa = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
            expectedEn = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
        ),
        DynamicTypeOverflowScenario(
            id = "S05-ujiyamada-ax1-split320",
            title = "「宇治山田」站名列在 320 pt、AX1：英文放不下改堆疊，中日文仍並排",
            componentID = "stationBilingualTitleRow",
            viewport = DynamicTypeOverflowViewport.SPLIT_THIRD_320,
            size = DynamicTypeOverflowSize.ACCESSIBILITY_1,
            zhHant = "宇治山田",
            ja = "宇治山田",
            en = "Ujiyamada",
            expectedZhHant = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            expectedJa = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            expectedEn = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
        ),
        DynamicTypeOverflowScenario(
            id = "S06-settings-long-en-ax5",
            title = "設定列英文長句「Reduce map motion」在 320 pt、AX5 須精簡",
            componentID = "settingsToggleRow",
            viewport = DynamicTypeOverflowViewport.SPLIT_THIRD_320,
            size = DynamicTypeOverflowSize.ACCESSIBILITY_5,
            zhHant = "減少地圖動態效果",
            ja = "地図の動きを減らす",
            en = "Reduce map motion",
            expectedZhHant = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
            expectedJa = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
            expectedEn = DynamicTypeOverflowDisposition.OVERFLOW_TRUNCATION_VIOLATION,
        ),
        DynamicTypeOverflowScenario(
            id = "S07-fare-columns-ax2",
            title = "價目雙欄在 iPhone SE、AX2 起改上下排",
            componentID = "fareAmountColumn",
            viewport = DynamicTypeOverflowViewport.IPHONE_SE_375,
            size = DynamicTypeOverflowSize.ACCESSIBILITY_2,
            zhHant = "票價 1,280",
            ja = "運賃 1,280",
            en = "Fare 1,280",
            expectedZhHant = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
            expectedJa = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
            expectedEn = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
        ),
        DynamicTypeOverflowScenario(
            id = "S08-card-xsmall-split320",
            title = "最小字級 XS 的購買卡在 320 pt 一行放下",
            componentID = "routePurchaseCardTitle",
            viewport = DynamicTypeOverflowViewport.SPLIT_THIRD_320,
            size = DynamicTypeOverflowSize.EXTRA_SMALL,
            zhHant = "購買淡水信義線",
            ja = "淡水信義線を購入",
            en = "Buy the Tamsui Line",
            expectedZhHant = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            expectedJa = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            expectedEn = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
        ),
        DynamicTypeOverflowScenario(
            id = "S09-card-ax5-split320",
            title = "AX5 的購買卡標題三語都在三行內換行",
            componentID = "routePurchaseCardTitle",
            viewport = DynamicTypeOverflowViewport.SPLIT_THIRD_320,
            size = DynamicTypeOverflowSize.ACCESSIBILITY_5,
            zhHant = "購買淡水信義線",
            ja = "淡水信義線を購入",
            en = "Buy the Tamsui Line",
            expectedZhHant = DynamicTypeOverflowDisposition.WRAP_WITHIN_BUDGET,
            expectedJa = DynamicTypeOverflowDisposition.WRAP_WITHIN_BUDGET,
            expectedEn = DynamicTypeOverflowDisposition.WRAP_WITHIN_BUDGET,
        ),
        DynamicTypeOverflowScenario(
            id = "S10-card-unbreakable-ax5",
            title = "不可斷的英文長詞「Tamsui-Xinyi」在 iPhone SE、AX5 截斷",
            componentID = "routePurchaseCardTitle",
            viewport = DynamicTypeOverflowViewport.IPHONE_SE_375,
            size = DynamicTypeOverflowSize.ACCESSIBILITY_5,
            zhHant = "購買淡水信義線",
            ja = "淡水信義線を購入",
            en = "Buy the Tamsui-Xinyi Line",
            expectedZhHant = DynamicTypeOverflowDisposition.WRAP_WITHIN_BUDGET,
            expectedJa = DynamicTypeOverflowDisposition.WRAP_WITHIN_BUDGET,
            expectedEn = DynamicTypeOverflowDisposition.OVERFLOW_TRUNCATION_VIOLATION,
        ),
        DynamicTypeOverflowScenario(
            id = "S11-se-station-ax1-wrap",
            title = "iPhone SE、AX1 車站標題列三語在兩行內換行，不必堆疊",
            componentID = "stationBilingualTitleRow",
            viewport = DynamicTypeOverflowViewport.IPHONE_SE_375,
            size = DynamicTypeOverflowSize.ACCESSIBILITY_1,
            zhHant = "關西國際機場",
            ja = "関西国際空港",
            en = "Kansai Airport",
            expectedZhHant = DynamicTypeOverflowDisposition.WRAP_WITHIN_BUDGET,
            expectedJa = DynamicTypeOverflowDisposition.WRAP_WITHIN_BUDGET,
            expectedEn = DynamicTypeOverflowDisposition.WRAP_WITHIN_BUDGET,
        ),
        DynamicTypeOverflowScenario(
            id = "S12-ipadmini-toolbar-ax1",
            title = "iPad mini 744 pt、AX1 工具列「Timetable」仍並排",
            componentID = "buildToolbarCapsule",
            viewport = DynamicTypeOverflowViewport.IPAD_MINI_744,
            size = DynamicTypeOverflowSize.ACCESSIBILITY_1,
            zhHant = "時刻表",
            ja = "時刻表",
            en = "Timetable",
            expectedZhHant = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            expectedJa = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            expectedEn = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
        ),
    )

    // Audit cases

    val standardAuditCases: List<DynamicTypeOverflowAuditCase> = listOf(
        DynamicTypeOverflowAuditCase(
            id = "C01-se-large-toolbar-zh",
            title = "iPhone SE 預設字級工具列「建造」",
            input = DynamicTypeOverflowCaseInput.Term("T01-toolbar-build", DynamicTypeOverflowLanguage.ZH_HANT, DynamicTypeOverflowViewport.IPHONE_SE_375, DynamicTypeOverflowSize.LARGE),
            expected = "fitsSingleLine;lines=1;text=22000;avail=71750;height=29200;risk=307",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C02-se-large-toolbar-en",
            title = "iPhone SE 預設字級工具列「Timetable」",
            input = DynamicTypeOverflowCaseInput.Term("T02-toolbar-timetable", DynamicTypeOverflowLanguage.EN, DynamicTypeOverflowViewport.IPHONE_SE_375, DynamicTypeOverflowSize.LARGE),
            expected = "fitsSingleLine;lines=1;text=54780;avail=71750;height=29200;risk=764",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C03-ja-kansai-airport-ax3",
            title = "「関西国際空港」iPhone SE、AX3 垂直堆疊",
            input = DynamicTypeOverflowCaseInput.Term("T05-station-kansai-airport", DynamicTypeOverflowLanguage.JA, DynamicTypeOverflowViewport.IPHONE_SE_375, DynamicTypeOverflowSize.ACCESSIBILITY_3),
            expected = "switchToVerticalStack;lines=1;text=239700;avail=335000;height=63940;risk=358",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C04-split320-purchasing-building-large",
            title = "「Purchasing & Building」320 pt 預設字級超出膠囊，改堆疊",
            input = DynamicTypeOverflowCaseInput.Custom("buildToolbarCapsule", "Purchasing & Building", 320L, DynamicTypeOverflowSize.LARGE, 1L),
            expected = "switchToVerticalStack;lines=1;text=115280;avail=280000;height=29200;risk=412",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C05-split320-purchasing-building-ax5",
            title = "同一詞在 AX5 堆疊後仍超過一行：須精簡",
            input = DynamicTypeOverflowCaseInput.Custom("buildToolbarCapsule", "Purchasing & Building", 320L, DynamicTypeOverflowSize.ACCESSIBILITY_5, 1L),
            expected = "overflowTruncationViolation;lines=2;text=357368;avail=280000;height=97840;risk=1277",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C06-split320-service-ax5-zh",
            title = "車次列繁中 320 pt、AX5",
            input = DynamicTypeOverflowCaseInput.Term("T07-service-keelung", DynamicTypeOverflowLanguage.ZH_HANT, DynamicTypeOverflowViewport.SPLIT_THIRD_320, DynamicTypeOverflowSize.ACCESSIBILITY_5),
            expected = "switchToVerticalStack;lines=2;text=418500;avail=280000;height=127600;risk=748",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C07-split320-service-ax5-ja",
            title = "車次列日文 320 pt、AX5",
            input = DynamicTypeOverflowCaseInput.Term("T07-service-keelung", DynamicTypeOverflowLanguage.JA, DynamicTypeOverflowViewport.SPLIT_THIRD_320, DynamicTypeOverflowSize.ACCESSIBILITY_5),
            expected = "switchToVerticalStack;lines=2;text=511500;avail=280000;height=127600;risk=914",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C08-split320-service-ax5-en",
            title = "車次列英文 320 pt、AX5",
            input = DynamicTypeOverflowCaseInput.Term("T07-service-keelung", DynamicTypeOverflowLanguage.EN, DynamicTypeOverflowViewport.SPLIT_THIRD_320, DynamicTypeOverflowSize.ACCESSIBILITY_5),
            expected = "switchToVerticalStack;lines=2;text=504990;avail=280000;height=127600;risk=902",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C09-split320-card-ax5-en",
            title = "購買卡英文標題 320 pt、AX5 三行內換行",
            input = DynamicTypeOverflowCaseInput.Term("T04-card-buy-line", DynamicTypeOverflowLanguage.EN, DynamicTypeOverflowViewport.SPLIT_THIRD_320, DynamicTypeOverflowSize.ACCESSIBILITY_5),
            expected = "wrapWithinBudget;lines=3;text=529108;avail=264000;height=205720;risk=669",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C10-se-card-unbreakable-ax5",
            title = "「Tamsui-Xinyi」不可斷長詞 iPhone SE、AX5 截斷",
            input = DynamicTypeOverflowCaseInput.Custom("routePurchaseCardTitle", "Buy the Tamsui-Xinyi Line", 375L, DynamicTypeOverflowSize.ACCESSIBILITY_5, 3L),
            expected = "overflowTruncationViolation;lines=3;text=687208;avail=319000;height=205720;risk=719",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C11-zero-width-viewport",
            title = "零寬視窗拒絕",
            input = DynamicTypeOverflowCaseInput.Custom("routePurchaseCardTitle", "購買淡水信義線", 0L, DynamicTypeOverflowSize.LARGE, 3L),
            expected = "rejected;nonPositiveViewportWidth",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C12-negative-max-lines",
            title = "負數行數上限拒絕",
            input = DynamicTypeOverflowCaseInput.Custom("routePurchaseCardTitle", "購買淡水信義線", 320L, DynamicTypeOverflowSize.LARGE, -1L),
            expected = "rejected;invalidMaxLines",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C13-blank-text",
            title = "只有空白的字串拒絕",
            input = DynamicTypeOverflowCaseInput.Custom("settingsToggleRow", "   ", 375L, DynamicTypeOverflowSize.LARGE, 2L),
            expected = "rejected;emptyText",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C14-cjk-exact-fit",
            title = "十六個漢字剛好等於 328 pt 卡片淨寬，一行",
            input = DynamicTypeOverflowCaseInput.Custom("routePurchaseCardTitle", "一二三四五六七八九十甲乙丙丁戊己", 328L, DynamicTypeOverflowSize.LARGE, 3L),
            expected = "fitsSingleLine;lines=1;text=272000;avail=272000;height=36400;risk=334",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C15-cjk-one-over",
            title = "再多一字就折成兩行",
            input = DynamicTypeOverflowCaseInput.Custom("routePurchaseCardTitle", "一二三四五六七八九十甲乙丙丁戊己庚", 328L, DynamicTypeOverflowSize.LARGE, 3L),
            expected = "wrapWithinBudget;lines=2;text=289000;avail=272000;height=56800;risk=355",
        ),
        DynamicTypeOverflowAuditCase(
            id = "C16-settings-long-en-ax5",
            title = "「Reduce map motion」320 pt、AX5 堆疊後三行超出兩行預算",
            input = DynamicTypeOverflowCaseInput.Custom("settingsToggleRow", "Reduce map motion", 320L, DynamicTypeOverflowSize.ACCESSIBILITY_5, 2L),
            expected = "overflowTruncationViolation;lines=3;text=502758;avail=288000;height=205720;risk=873",
        ),
    )

    // Matrix digest (FNV-1a 64 of every term x viewport x size x language line)

    const val MATRIX_DIGEST: ULong = 0x7A8B_CA48_FB83_CEA4uL

    // Lookups

    private val valueTable: Map<String, Long> = buildMap {
        for (constant in constants) {
            if (constant.key !in this) {
                put(constant.key, constant.value)
            }
        }
    }

    /** The value of a constant; 0 for an unknown key (the registry check reports it). */
    fun value(key: String): Long = valueTable[key] ?: 0L

    fun constant(key: String): DynamicTypeOverflowConstant? =
        constants.firstOrNull { it.key == key }

    fun component(id: String): DynamicTypeOverflowComponent? =
        components.firstOrNull { it.id == id }

    fun term(id: String): DynamicTypeOverflowTerm? =
        terms.firstOrNull { it.id == id }

    /**
     * Every game default still to be measured on devices: the gameDefault
     * constants, then each component's geometry.
     */
    val pendingAssumptions: List<DynamicTypeOverflowPendingAssumption>
        get() = constants
            .filter { it.provenance == DynamicTypeOverflowProvenance.GAME_DEFAULT }
            .map { DynamicTypeOverflowPendingAssumption(it.key, it.note) } +
            components.map {
                DynamicTypeOverflowPendingAssumption(
                    it.geometryKey,
                    "margins, gaps, padding, accessories and base size of ${it.id}",
                )
            }
}
