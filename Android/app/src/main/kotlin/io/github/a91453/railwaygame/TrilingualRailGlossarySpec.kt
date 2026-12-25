package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AppLanguage.EN
import io.github.a91453.railwaygame.AppLanguage.JA
import io.github.a91453.railwaygame.AppLanguage.ZH_HANT
import io.github.a91453.railwaygame.GlossaryCategory.INFRASTRUCTURE
import io.github.a91453.railwaygame.GlossaryCategory.OPERATIONS
import io.github.a91453.railwaygame.GlossaryCategory.STATION_FACILITY
import io.github.a91453.railwaygame.GlossaryCategory.TICKETING
import io.github.a91453.railwaygame.GlossaryCategory.TRAIN_SERVICE
import io.github.a91453.railwaygame.RailRegion.FINLAND
import io.github.a91453.railwaygame.RailRegion.HONG_KONG
import io.github.a91453.railwaygame.RailRegion.JAPAN
import io.github.a91453.railwaygame.RailRegion.TAIWAN
import io.github.a91453.railwaygame.RailRegion.UNIVERSAL
import io.github.a91453.railwaygame.SlotBudget.ALERT_BODY
import io.github.a91453.railwaygame.SlotBudget.COMPACT_BADGE
import io.github.a91453.railwaygame.SlotBudget.HUD_PILL
import io.github.a91453.railwaygame.SlotBudget.SHEET_TITLE
import io.github.a91453.railwaygame.SlotBudget.TAB_LABEL
import io.github.a91453.railwaygame.TrilingualRailGlossarySpec as Spec

/*
 * Decision 2103: the Android copy of iOS's decision 1524
 * (`Sources/GamePresentation/TrilingualRailGlossarySpec.swift` and
 * `Sources/GamePresentation/TrilingualRailGlossaryValidator.swift`).
 *
 * Holds the 59 railway glossary entries across Taiwan, Japan, Hong Kong,
 * Finland and universal terms in Traditional Chinese (Taiwan), Japanese and
 * English, plus the stateless static UI language hygiene rules and validator:
 * no Simplified Chinese or non-local vocabulary in Taiwanese text, no
 * developer tokens or unfilled format specifiers, matched brackets and clean
 * spacing, matching placeholders across all three languages, and East Asian
 * display width checks against each UI slot budget.
 *
 * Every function is pure and reads text as Unicode code points (scalars),
 * matching Swift's `unicodeScalars` and the Python audit's code points
 * (`tools/localization-checks/trilingual_rail_glossary_audit.py`).
 * `TrilingualRailGlossarySpecTest` reads both Swift files as text and locks
 * every table, enum, rule, reference case and code hash to iOS.
 */

/** A language the game's railway text is written in. */
internal enum class AppLanguage(val rawValue: String) {
    /** Traditional Chinese as written in Taiwan. */
    ZH_HANT("zhHant"),
    JA("ja"),
    EN("en"),
}

/** Where a railway word belongs. [UNIVERSAL] words apply in every region. */
internal enum class RailRegion(
    val rawValue: String,
    /**
     * The prefix every glossary id of this region starts with; universal ids
     * carry none of the regional prefixes.
     */
    val idPrefix: String,
) {
    TAIWAN("taiwan", "tw_"),
    JAPAN("japan", "jp_"),
    HONG_KONG("hongKong", "hk_"),
    FINLAND("finland", "fi_"),
    UNIVERSAL("universal", ""),
}

/** What kind of railway word an entry is. */
internal enum class GlossaryCategory(val rawValue: String) {
    /** Service classes and operators: Tze-Chiang, Shinkansen, East Rail Line, Pendolino. */
    TRAIN_SERVICE("trainService"),

    /** Track and signalling: signals, turnouts, depots, crossing loops. */
    INFRASTRUCTURE("infrastructure"),

    /** Running the timetable: delays, turnbacks, rescheduling, extra trains. */
    OPERATIONS("operations"),

    /** Tickets and cards: IC cards, commuter passes, limited express tickets. */
    TICKETING("ticketing"),

    /** What a passenger walks through: gates, footbridges, lifts, waiting rooms. */
    STATION_FACILITY("stationFacility"),
}

/** The places a string is shown, each with the width it can hold before it is cut off. */
internal enum class SlotBudget(
    val rawValue: String,
    /** The most width units the slot shows on the smallest supported phone. */
    val maxWidthUnits: Int,
) {
    COMPACT_BADGE("compactBadge", 10),
    TAB_LABEL("tabLabel", 16),
    HUD_PILL("hudPill", 24),
    SHEET_TITLE("sheetTitle", 36),
    ALERT_BODY("alertBody", 240),
    ;

    /** Only an alert's body may break into several lines. */
    val allowsLineBreaks: Boolean get() = this == ALERT_BODY
}

internal enum class HygieneSeverity(val rawValue: String) {
    /** Blocks the release. */
    ERROR("error"),

    /** Reported; does not block the release. */
    WARNING("warning"),
}

/**
 * Every rule a glossary entry, a three-language string or a batch of them is
 * checked against. The order of the cases is the order findings are reported in.
 */
internal enum class LanguageHygieneRule(val rawValue: String) {
    // The glossary itself.
    MALFORMED_ENTRY_ID("malformedEntryId"),
    DUPLICATE_ENTRY_ID("duplicateEntryId"),
    EMPTY_CANONICAL_TERM("emptyCanonicalTerm"),
    ALIAS_CONFLICT("aliasConflict"),
    CANONICAL_HYGIENE("canonicalHygiene"),
    ENTRY_WIDTH_OVERFLOW("entryWidthOverflow"),
    COVERAGE_GAP("coverageGap"),

    // A batch of strings.
    DUPLICATE_COPY_KEY("duplicateCopyKey"),

    // One string in one language.
    EMPTY_TEXT("emptyText"),
    CONTROL_CHARACTER("controlCharacter"),
    DEBUG_TOKEN("debugToken"),
    SIMPLIFIED_CHINESE("simplifiedChinese"),
    NON_LOCAL_TERM("nonLocalTerm"),
    PROHIBITED_ALIAS("prohibitedAlias"),
    UNTRANSLATED_SCRIPT("untranslatedScript"),
    UNTRANSLATED_KANA("untranslatedKana"),
    UNBALANCED_BRACKET("unbalancedBracket"),
    EDGE_WHITESPACE("edgeWhitespace"),
    DOUBLE_SPACE("doubleSpace"),
    HALF_WIDTH_PUNCTUATION("halfWidthPunctuation"),
    FULL_WIDTH_ALPHANUMERIC("fullWidthAlphanumeric"),
    NUMBER_UNIT_SPACING("numberUnitSpacing"),
    DISPLAY_WIDTH_OVERFLOW("displayWidthOverflow"),
    NEAR_WIDTH_BUDGET("nearWidthBudget"),

    // The three languages together.
    PLACEHOLDER_MISMATCH("placeholderMismatch"),
    ;

    enum class Scope(val rawValue: String) {
        CATALOG("catalog"),
        BATCH("batch"),
        COPY("copy"),
    }

    val severity: HygieneSeverity
        get() = if (this in WARNING_RULES) HygieneSeverity.WARNING else HygieneSeverity.ERROR

    val scope: Scope
        get() = when (this) {
            MALFORMED_ENTRY_ID, DUPLICATE_ENTRY_ID, EMPTY_CANONICAL_TERM, ALIAS_CONFLICT,
            CANONICAL_HYGIENE, ENTRY_WIDTH_OVERFLOW, COVERAGE_GAP,
            -> Scope.CATALOG
            DUPLICATE_COPY_KEY -> Scope.BATCH
            else -> Scope.COPY
        }

    companion object {
        /** The rules that warn without blocking the release. */
        val WARNING_RULES: Set<LanguageHygieneRule> = setOf(
            UNTRANSLATED_KANA, EDGE_WHITESPACE, DOUBLE_SPACE, HALF_WIDTH_PUNCTUATION,
            FULL_WIDTH_ALPHANUMERIC, NUMBER_UNIT_SPACING, NEAR_WIDTH_BUDGET,
        )
    }
}

/**
 * The words a language must not use in place of an entry's canonical term:
 * Simplified or Mainland forms, wrong kanji, literal machine translations,
 * abbreviations the operator does not use.
 */
internal data class TrilingualAliases(
    val zhHant: List<String>,
    val ja: List<String>,
    val en: List<String>,
) {
    fun aliases(language: AppLanguage): List<String> = when (language) {
        ZH_HANT -> zhHant
        JA -> ja
        EN -> en
    }
}

/** One railway word in the three languages. */
internal data class GlossaryEntry(
    /** Stable snake_case id, prefixed by the region ([RailRegion.idPrefix]). */
    val id: String,
    val region: RailRegion,
    val category: GlossaryCategory,
    val zhHant: String,
    val ja: String,
    val en: String,
    val prohibitedAliases: TrilingualAliases,
    /** The widest any of the three terms may be, in width units. */
    val maxDisplayWidthUnits: Int,
    val notes: String,
) {
    fun term(language: AppLanguage): String = when (language) {
        ZH_HANT -> zhHant
        JA -> ja
        EN -> en
    }

    /** Whether the entry applies to a string of [region]. */
    fun appliesTo(region: RailRegion): Boolean = this.region == UNIVERSAL || this.region == region
}

/** A Simplified Chinese word and the Taiwanese word to use instead. */
internal data class SimplifiedTerm(
    val token: String,
    val suggestion: String,
)

/**
 * A word written in the right script but not used where the text is read:
 * Mainland vocabulary in Taiwanese text, Japanese shinjitai in Chinese,
 * Chinese forms in Japanese. Flagged only in the regions listed.
 */
internal data class NonLocalTerm(
    val language: AppLanguage,
    val token: String,
    val suggestion: String,
    val flaggedRegions: List<RailRegion>,
)

/**
 * A developer word or leftover that must never reach a player. A token of
 * ASCII letters matches as a whole word; [caseSensitive] false folds ASCII case.
 */
internal data class DebugToken(
    val token: String,
    val caseSensitive: Boolean,
)

/**
 * One player-facing string in the three languages, with the region it speaks
 * of and the slot that shows it.
 */
internal data class TrilingualCopyBundle(
    val key: String,
    val region: RailRegion,
    val slot: SlotBudget,
    val zhHant: String,
    val ja: String,
    val en: String,
) {
    fun text(language: AppLanguage): String = when (language) {
        ZH_HANT -> zhHant
        JA -> ja
        EN -> en
    }
}

/**
 * A string checked against the rules, with the findings it must give, as
 * `rule@language:token` ([HygieneFinding.signature]), in any order.
 */
internal data class ReferenceCase(
    val bundle: TrilingualCopyBundle,
    val expected: List<String>,
)

/** One problem a rule found. */
internal data class HygieneFinding(
    val severity: HygieneSeverity,
    val ruleCode: LanguageHygieneRule,
    /** `null` for a finding about a glossary entry or a batch as a whole. */
    val language: AppLanguage?,
    /** The string's key, or the glossary entry's id. */
    val key: String,
    val matchedToken: String,
    val suggestion: String?,
    val message: String,
) {
    constructor(
        ruleCode: LanguageHygieneRule,
        language: AppLanguage?,
        key: String,
        matchedToken: String,
        suggestion: String?,
        message: String,
    ) : this(
        severity = ruleCode.severity,
        ruleCode = ruleCode,
        language = language,
        key = key,
        matchedToken = matchedToken,
        suggestion = suggestion,
        message = message,
    )

    /** `rule@language:token`, `-` standing for no language: the form of [ReferenceCase.expected]. */
    val signature: String
        get() = "${ruleCode.rawValue}@${language?.rawValue ?: "-"}:$matchedToken"
}

/** The findings of a batch of strings and what they add up to. */
internal data class HygieneAuditReport(
    val totalBundles: Int,
    /** Strings with no error (warnings allowed). */
    val compliantBundles: Int,
    val errorCount: Int,
    val warningCount: Int,
    /** Findings per [LanguageHygieneRule] raw value. */
    val countsByRule: Map<String, Int>,
    /** Findings per [AppLanguage] raw value; `-` for findings of no language. */
    val countsByLanguage: Map<String, Int>,
    /** Compliant strings per ten thousand, rounded down. */
    val complianceBasisPoints: Int,
    val findings: List<HygieneFinding>,
) {
    val complianceRatePercent: Double get() = complianceBasisPoints.toDouble() / 100.0

    /** No error in the glossary or in any string, and at least one string. */
    val isReleaseReady: Boolean get() = totalBundles > 0 && errorCount == 0
}

internal object TrilingualRailGlossarySpec {
    /** The glossary must hold at least this many entries. */
    const val MINIMUM_ENTRY_COUNT: Int = 40

    /** Code points two units wide. */
    val WIDE_RANGES: List<IntRange> = listOf(
        0x1100..0x115F, 0x2E80..0x303E, 0x3041..0x33FF, 0x3400..0x4DBF,
        0x4E00..0x9FFF, 0xA000..0xA4CF, 0xAC00..0xD7A3, 0xF900..0xFAFF,
        0xFE30..0xFE4F, 0xFF00..0xFF60, 0xFFE0..0xFFE6, 0x1F300..0x1F64F,
        0x1F900..0x1F9FF, 0x20000..0x2FFFD, 0x30000..0x3FFFD,
    )

    /**
     * Combining marks and zero-width characters, no units wide. Checked before
     * [WIDE_RANGES] (the kana voicing marks lie inside both).
     */
    val ZERO_WIDTH_RANGES: List<IntRange> = listOf(
        0x0300..0x036F, 0x1AB0..0x1AFF, 0x1DC0..0x1DFF, 0x200B..0x200F,
        0x20D0..0x20FF, 0x2060..0x2064, 0x3099..0x309A, 0xFE00..0xFE0F,
        0xFE20..0xFE2F, 0xFEFF..0xFEFF,
    )

    /** Hiragana, katakana and half-width katakana. */
    val KANA_RANGES: List<IntRange> = listOf(
        0x3041..0x309F, 0x30A0..0x30FF, 0x31F0..0x31FF, 0xFF66..0xFF9F,
    )

    /** What counts as white space at the ends of a string. */
    val WHITESPACE_SCALARS: List<Int> = listOf(0x20, 0x09, 0x0A, 0x0D, 0xA0, 0x3000)

    /** Opening and closing brackets, in pairs. */
    const val BRACKET_PAIRS: String = "()（）[]［］{}「」『』【】《》〈〉"

    /** Half-width punctuation after a wide character, and what Traditional Chinese writes instead. */
    const val ZH_HANT_PUNCTUATION_PAIRS: String = ",，;；:：!！?？.。"

    /** The same for Japanese, whose comma is the ideographic one. */
    const val JA_PUNCTUATION_PAIRS: String = ",、;；:：!！?？.。"

    /**
     * Simplified characters, each followed by its Traditional form. None of
     * them is written in correct Taiwanese text (characters shared by both
     * scripts, such as 台, 后, 里, 干, 准 or 系, are left out on purpose).
     */
    const val SIMPLIFIED_CHARACTER_PAIRS: String =
        "铁鐵车車换換厢廂发發进進检檢线線号號门門时時间間东東关關区區务務运運转轉" +
            "这這为為们們个個开開闭閉广廣场場楼樓电電无無碍礙证證费費价價买買卖賣单單" +
            "双雙际際机機络絡视視频頻软軟网網讯訊点點让讓说說请請认認读讀轨軌输輸达達" +
            "过過还還远遠连連选選边邊级級统統终終绿綠红紅约約驶駛误誤辆輛动動桥橋驿驛" +
            "签簽员員长長处處设設备備湾灣节節页頁载載预預订訂从從两兩阶階层層气氣报報" +
            "显顯导導总總数數态態览覽观觀宽寬轻輕摆擺驾駕钱錢钟鐘银銀乐樂闸閘栏欄厅廳" +
            "厕廁卫衛补補办辦灯燈护護实實险險紧緊杂雜难難体體历歷尽盡农農乡鄉战戰将將应應该該仅僅灵靈没沒"

    /** Simplified words, longest first where one contains another, with the Taiwanese word to use. */
    val SIMPLIFIED_TERMS: List<SimplifiedTerm> = listOf(
        SimplifiedTerm("地铁", "捷運"),
        SimplifiedTerm("高铁", "高鐵"),
        SimplifiedTerm("换乘", "轉乘"),
        SimplifiedTerm("车厢", "車廂"),
        SimplifiedTerm("发车", "發車"),
        SimplifiedTerm("进站", "進站"),
        SimplifiedTerm("候车", "候車"),
        SimplifiedTerm("检票", "驗票"),
        SimplifiedTerm("晚点", "誤點"),
        SimplifiedTerm("动车", "電聯車"),
        SimplifiedTerm("铁路", "鐵路"),
        SimplifiedTerm("列车", "列車"),
        SimplifiedTerm("车站", "車站"),
    )

    /** Words in the right script that are not the local usage. */
    val NON_LOCAL_TERMS: List<NonLocalTerm> = listOf(
        NonLocalTerm(ZH_HANT, "地鐵", "捷運", listOf(TAIWAN, UNIVERSAL)),
        NonLocalTerm(ZH_HANT, "換乘", "轉乘", RailRegion.entries),
        NonLocalTerm(ZH_HANT, "站台", "月台", RailRegion.entries),
        NonLocalTerm(ZH_HANT, "晚點", "誤點", RailRegion.entries),
        NonLocalTerm(ZH_HANT, "動車組", "電聯車", RailRegion.entries),
        NonLocalTerm(ZH_HANT, "信號機", "號誌", RailRegion.entries),
        NonLocalTerm(ZH_HANT, "道岔", "轉轍器", RailRegion.entries),
        NonLocalTerm(ZH_HANT, "擺式", "傾斜式", RailRegion.entries),
        NonLocalTerm(ZH_HANT, "檢票", "驗票", RailRegion.entries),
        NonLocalTerm(ZH_HANT, "視頻", "影片", RailRegion.entries),
        NonLocalTerm(ZH_HANT, "出租車", "計程車", listOf(TAIWAN, UNIVERSAL)),
        NonLocalTerm(ZH_HANT, "信息", "資訊", listOf(TAIWAN, UNIVERSAL)),
        NonLocalTerm(ZH_HANT, "軟件", "軟體", listOf(TAIWAN, UNIVERSAL)),
        NonLocalTerm(ZH_HANT, "網絡", "網路", listOf(TAIWAN, UNIVERSAL)),
        NonLocalTerm(ZH_HANT, "綫", "線", listOf(TAIWAN, JAPAN, FINLAND, UNIVERSAL)),
        NonLocalTerm(ZH_HANT, "駅", "站", RailRegion.entries),
        NonLocalTerm(ZH_HANT, "鉄", "鐵", RailRegion.entries),
        NonLocalTerm(JA, "鐵", "鉄", RailRegion.entries),
        NonLocalTerm(JA, "驛", "駅", RailRegion.entries),
        NonLocalTerm(JA, "轉", "転", RailRegion.entries),
        NonLocalTerm(JA, "發", "発", RailRegion.entries),
        NonLocalTerm(JA, "換乘", "乗り換え", RailRegion.entries),
        NonLocalTerm(JA, "車廂", "車両", RailRegion.entries),
        NonLocalTerm(JA, "月台", "ホーム", RailRegion.entries),
    )

    /**
     * Developer words and leftovers. Unfilled `%s` and `{0}` are found by the
     * placeholder parser, not by this list.
     */
    val DEBUG_TOKENS: List<DebugToken> = listOf(
        DebugToken("TODO", caseSensitive = true),
        DebugToken("FIXME", caseSensitive = true),
        DebugToken("TBD", caseSensitive = true),
        DebugToken("XXX", caseSensitive = true),
        DebugToken("NaN", caseSensitive = true),
        DebugToken("nil", caseSensitive = true),
        DebugToken("null", caseSensitive = true),
        DebugToken("NULL", caseSensitive = true),
        DebugToken("undefined", caseSensitive = true),
        DebugToken("GameCore", caseSensitive = true),
        DebugToken("GamePresentation", caseSensitive = true),
        DebugToken("Optional(", caseSensitive = true),
        DebugToken("(null)", caseSensitive = true),
        DebugToken("<null>", caseSensitive = true),
        DebugToken("\${", caseSensitive = true),
        DebugToken("placeholder", caseSensitive = false),
        DebugToken("debug", caseSensitive = false),
        DebugToken("fixture", caseSensitive = false),
        DebugToken("lorem ipsum", caseSensitive = false),
    )

    fun entry(id: String): GlossaryEntry? = ENTRIES.firstOrNull { it.id == id }

    // The glossary (59 entries)

    val ENTRIES: List<GlossaryEntry> = listOf(
        // Taiwan (13)
        GlossaryEntry(
            id = "tw_tze_chiang_limited_express", region = TAIWAN, category = TRAIN_SERVICE,
            zhHant = "自強號", ja = "自強号", en = "Tze-Chiang Limited Express",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("自强号"), ja = listOf("自強號"), en = listOf("Tzu-Chiang Express", "Tzechiang")),
            maxDisplayWidthUnits = 28,
            notes = "Taiwan Railway's fastest class; its own English name, not a Japanese style limited express.",
        ),
        GlossaryEntry(
            id = "tw_chu_kuang_express", region = TAIWAN, category = TRAIN_SERVICE,
            zhHant = "莒光號", ja = "莒光号", en = "Chu-Kuang Express",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("莒光号"), ja = listOf("莒光號"), en = listOf("Juguang Express")),
            maxDisplayWidthUnits = 20,
            notes = "Taiwan Railway's loco-hauled express; the operator keeps the Wade-Giles spelling.",
        ),
        GlossaryEntry(
            id = "tw_local_train", region = TAIWAN, category = TRAIN_SERVICE,
            zhHant = "區間車", ja = "区間車", en = "Local Train",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("区间车"), ja = listOf("區間車"), en = listOf("Section Train", "Interval Train")),
            maxDisplayWidthUnits = 12,
            notes = "Stops at every station.",
        ),
        GlossaryEntry(
            id = "tw_fast_local_train", region = TAIWAN, category = TRAIN_SERVICE,
            zhHant = "區間快車", ja = "区間快速", en = "Fast Local Train",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("区间快车"), ja = listOf("區間快車"), en = listOf("Express Local")),
            maxDisplayWidthUnits = 16,
            notes = "A local train that skips the smallest stations.",
        ),
        GlossaryEntry(
            id = "tw_ordinary_train", region = TAIWAN, category = TRAIN_SERVICE,
            zhHant = "普快車", ja = "普通快車", en = "Ordinary Train",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("普快车"), ja = listOf("普快車"), en = listOf("Ordinary Express")),
            maxDisplayWidthUnits = 16,
            notes = "The non-air-conditioned train of the South-Link Line; the operator calls it Ordinary Train.",
        ),
        GlossaryEntry(
            id = "tw_thsr", region = TAIWAN, category = TRAIN_SERVICE,
            zhHant = "台灣高鐵", ja = "台湾高速鉄道", en = "Taiwan High Speed Rail",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("台湾高铁"), ja = listOf("台灣高鐵", "台湾新幹線"), en = listOf("Taiwan Bullet Train")),
            maxDisplayWidthUnits = 24,
            notes = "The operator's own names; the Japanese press nickname is not used in the game.",
        ),
        GlossaryEntry(
            id = "tw_taipei_metro", region = TAIWAN, category = TRAIN_SERVICE,
            zhHant = "台北捷運", ja = "台北MRT", en = "Taipei Metro",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("台北地铁", "台北地鐵"), ja = listOf("台北地下鉄"), en = listOf("Taipei Subway")),
            maxDisplayWidthUnits = 12,
            notes = "Taiwan says 捷運, never 地鐵, for its metros.",
        ),
        GlossaryEntry(
            id = "tw_transfer_discount", region = TAIWAN, category = TICKETING,
            zhHant = "轉乘優惠", ja = "乗り継ぎ割引", en = "Transfer Discount",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("换乘优惠", "換乘優惠"), ja = listOf("転乗割引"), en = listOf("Change Discount")),
            maxDisplayWidthUnits = 20,
            notes = "Fare taken off when a card changes between metro, bus and rail.",
        ),
        GlossaryEntry(
            id = "tw_easycard", region = TAIWAN, category = TICKETING,
            zhHant = "悠遊卡", ja = "悠遊カード", en = "EasyCard",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("悠游卡"), ja = listOf("イージーカード"), en = listOf("Easy Card", "Yoyo Card")),
            maxDisplayWidthUnits = 12,
            notes = "Brand name written as one word in English.",
        ),
        GlossaryEntry(
            id = "tw_locomotive_depot", region = TAIWAN, category = INFRASTRUCTURE,
            zhHant = "機務段", ja = "機関区", en = "Locomotive Depot",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("机务段", "車輛段"), ja = listOf("機務段"), en = listOf("Engine Section", "Machine Affairs Section")),
            maxDisplayWidthUnits = 16,
            notes = "Taiwan Railway's word for the depot that keeps and services locomotives and multiple units.",
        ),
        GlossaryEntry(
            id = "tw_single_track_crossing", region = TAIWAN, category = INFRASTRUCTURE,
            zhHant = "單線交會", ja = "単線行き違い", en = "Single-Track Crossing",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("单线交会", "單線會讓"), ja = listOf("単線交会"), en = listOf("Single Line Meeting")),
            maxDisplayWidthUnits = 24,
            notes = "Two trains passing at a loop of a single-track line, as on the South-Link and Taitung lines.",
        ),
        GlossaryEntry(
            id = "tw_double_track_overtaking", region = TAIWAN, category = INFRASTRUCTURE,
            zhHant = "複線待避", ja = "複線待避", en = "Overtaking at Loop",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("复线待避", "越行"), ja = emptyList(), en = listOf("Avoid Waiting")),
            maxDisplayWidthUnits = 20,
            notes = "A slower train waits in a station loop of a double-track line while a faster one passes.",
        ),
        GlossaryEntry(
            id = "tw_footbridge", region = TAIWAN, category = STATION_FACILITY,
            zhHant = "跨站天橋", ja = "跨線橋", en = "Footbridge",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("跨线桥", "人行天桥"), ja = listOf("跨站天橋"), en = listOf("Cross-Station Sky Bridge")),
            maxDisplayWidthUnits = 12,
            notes = "The bridge over the tracks between platforms.",
        ),
        // Japan (10)
        GlossaryEntry(
            id = "jp_shinkansen", region = JAPAN, category = TRAIN_SERVICE,
            zhHant = "新幹線", ja = "新幹線", en = "Shinkansen",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("新干线", "新幹綫"), ja = listOf("新干線"), en = listOf("Bullet Train")),
            maxDisplayWidthUnits = 12,
            notes = "JR's own English uses Shinkansen.",
        ),
        GlossaryEntry(
            id = "jp_limited_express", region = JAPAN, category = TRAIN_SERVICE,
            zhHant = "特急", ja = "特急", en = "Limited Express",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("特快"), ja = listOf("特快"), en = listOf("Ltd. Exp.", "Special Express")),
            maxDisplayWidthUnits = 16,
            notes = "Needs a limited express ticket on JR; Taiwanese readers know it as 特急.",
        ),
        GlossaryEntry(
            id = "jp_rapid", region = JAPAN, category = TRAIN_SERVICE,
            zhHant = "快速", ja = "快速", en = "Rapid",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("快车"), ja = listOf("快車"), en = listOf("Quick Train")),
            maxDisplayWidthUnits = 8,
            notes = "Skips stations at no extra fare.",
        ),
        GlossaryEntry(
            id = "jp_special_rapid", region = JAPAN, category = TRAIN_SERVICE,
            zhHant = "新快速", ja = "新快速", en = "Special Rapid Service",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("新快车"), ja = listOf("シン快速"), en = listOf("New Rapid")),
            maxDisplayWidthUnits = 24,
            notes = "JR West's Kyoto-Osaka-Kobe service; its English name is Special Rapid Service.",
        ),
        GlossaryEntry(
            id = "jp_local", region = JAPAN, category = TRAIN_SERVICE,
            zhHant = "普通列車", ja = "普通", en = "Local",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("慢车", "慢車"), ja = listOf("鈍行"), en = listOf("Slow Train")),
            maxDisplayWidthUnits = 8,
            notes = "Not 普通車, which on JR is the standard class car beside the Green Car.",
        ),
        GlossaryEntry(
            id = "jp_shinkansen_transfer_gate", region = JAPAN, category = STATION_FACILITY,
            zhHant = "新幹線轉乘閘門", ja = "新幹線乗換改札", en = "Shinkansen Transfer Gate",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("新幹線轉乘改札"), ja = listOf("新幹線換乗改札"), en = listOf("Shinkansen Change Wicket")),
            maxDisplayWidthUnits = 24,
            notes = "The gate between a conventional line and the Shinkansen inside one station.",
        ),
        GlossaryEntry(
            id = "jp_limited_express_ticket", region = JAPAN, category = TICKETING,
            zhHant = "特急券", ja = "特急券", en = "Limited Express Ticket",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("特快票"), ja = listOf("特急票"), en = listOf("Special Express Ticket")),
            maxDisplayWidthUnits = 24,
            notes = "Bought on top of the basic fare ticket.",
        ),
        GlossaryEntry(
            id = "jp_crossover", region = JAPAN, category = INFRASTRUCTURE,
            zhHant = "渡線", ja = "渡り線", en = "Crossover",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("渡线"), ja = emptyList(), en = listOf("Cross Line")),
            maxDisplayWidthUnits = 10,
            notes = "A pair of turnouts joining two parallel tracks.",
        ),
        GlossaryEntry(
            id = "jp_through_service", region = JAPAN, category = OPERATIONS,
            zhHant = "直通運轉", ja = "直通運転", en = "Through Service",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("直通运行"), ja = listOf("直通運轉"), en = listOf("Direct Run")),
            maxDisplayWidthUnits = 16,
            notes = "Trains of one operator running on to another's line, as metros onto private railways.",
        ),
        GlossaryEntry(
            id = "jp_suica", region = JAPAN, category = TICKETING,
            zhHant = "Suica", ja = "Suica", en = "Suica",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("西瓜卡"), ja = listOf("スイカ"), en = emptyList()),
            maxDisplayWidthUnits = 6,
            notes = "Brand name kept in Latin letters in every language.",
        ),
        // Hong Kong (7)
        GlossaryEntry(
            id = "hk_mtr", region = HONG_KONG, category = TRAIN_SERVICE,
            zhHant = "港鐵", ja = "MTR", en = "MTR",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("港铁", "香港捷運"), ja = listOf("香港地下鉄"), en = listOf("MRT", "Hong Kong Subway")),
            maxDisplayWidthUnits = 4,
            notes = "MTR, not MRT; 地鐵 is the old name and is not flagged in Hong Kong.",
        ),
        GlossaryEntry(
            id = "hk_east_rail_line", region = HONG_KONG, category = TRAIN_SERVICE,
            zhHant = "東鐵綫", ja = "東鉄線", en = "East Rail Line",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("东铁线", "東鐵線"), ja = listOf("東鐵綫"), en = listOf("KCR East Rail")),
            maxDisplayWidthUnits = 14,
            notes = "MTR writes its line names with 綫.",
        ),
        GlossaryEntry(
            id = "hk_airport_express", region = HONG_KONG, category = TRAIN_SERVICE,
            zhHant = "機場快綫", ja = "エアポート・エクスプレス", en = "Airport Express",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("机场快线", "機場快線"), ja = listOf("空港快速"), en = listOf("AEL")),
            maxDisplayWidthUnits = 24,
            notes = "AEL is MTR's internal code and is not shown to players.",
        ),
        GlossaryEntry(
            id = "hk_interchange_station", region = HONG_KONG, category = STATION_FACILITY,
            zhHant = "轉車站", ja = "乗換駅", en = "Interchange Station",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("换乘站", "換乘站", "轉運站"), ja = emptyList(), en = listOf("Change Station")),
            maxDisplayWidthUnits = 20,
            notes = "MTR's word for a station where lines meet.",
        ),
        GlossaryEntry(
            id = "hk_octopus", region = HONG_KONG, category = TICKETING,
            zhHant = "八達通", ja = "オクトパス", en = "Octopus Card",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("八达通"), ja = emptyList(), en = listOf("Octopus Pass")),
            maxDisplayWidthUnits = 12,
            notes = "Hong Kong's stored-value card.",
        ),
        GlossaryEntry(
            id = "hk_light_rail", region = HONG_KONG, category = TRAIN_SERVICE,
            zhHant = "輕鐵", ja = "ライトレール", en = "Light Rail",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("轻铁", "輕軌"), ja = listOf("軽鉄"), en = listOf("LRT")),
            maxDisplayWidthUnits = 12,
            notes = "Hong Kong says 輕鐵; 輕軌 stays correct for Taiwan's light rail.",
        ),
        GlossaryEntry(
            id = "hk_platform_screen_door", region = HONG_KONG, category = STATION_FACILITY,
            zhHant = "月台幕門", ja = "ホームドア", en = "Platform Screen Door",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("屏蔽门", "月台閘門"), ja = listOf("スクリーンドア"), en = listOf("Screen Gate")),
            maxDisplayWidthUnits = 20,
            notes = "MTR's own Chinese name.",
        ),
        // Finland (8)
        GlossaryEntry(
            id = "fi_vr", region = FINLAND, category = TRAIN_SERVICE,
            zhHant = "芬蘭國鐵", ja = "フィンランド鉄道", en = "VR",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("芬兰国铁"), ja = listOf("芬蘭国鉄"), en = listOf("Finnrail")),
            maxDisplayWidthUnits = 16,
            notes = "The state railway calls itself VR in English.",
        ),
        GlossaryEntry(
            id = "fi_intercity", region = FINLAND, category = TRAIN_SERVICE,
            zhHant = "IC 城際列車", ja = "インターシティ", en = "InterCity",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("城际列车"), ja = listOf("都市間急行"), en = listOf("Inter City")),
            maxDisplayWidthUnits = 14,
            notes = "VR's IC trains, written InterCity as one word.",
        ),
        GlossaryEntry(
            id = "fi_pendolino", region = FINLAND, category = TRAIN_SERVICE,
            zhHant = "Pendolino 傾斜式列車", ja = "ペンドリーノ", en = "Pendolino",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("摆式列车", "擺式列車", "鐘擺列車"), ja = listOf("ペンドリノ"), en = listOf("Pendelino")),
            maxDisplayWidthUnits = 20,
            notes = "VR's Sm3 tilting trains; Taiwan calls tilting trains 傾斜式.",
        ),
        GlossaryEntry(
            id = "fi_commuter_train", region = FINLAND, category = TRAIN_SERVICE,
            zhHant = "區域列車", ja = "近郊列車", en = "Commuter Train",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("区域列车", "市郊列車"), ja = listOf("區域列車"), en = listOf("Local Area Train")),
            maxDisplayWidthUnits = 14,
            notes = "Helsinki's lettered commuter services.",
        ),
        GlossaryEntry(
            id = "fi_broad_gauge", region = FINLAND, category = INFRASTRUCTURE,
            zhHant = "寬軌", ja = "広軌", en = "Broad Gauge",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("宽轨"), ja = listOf("寬軌"), en = listOf("Wide Gauge")),
            maxDisplayWidthUnits = 12,
            notes = "Finland's 1,524 mm gauge, wider than Taiwan's 1,067 mm and the Shinkansen's 1,435 mm.",
        ),
        GlossaryEntry(
            id = "fi_seat_reservation", region = FINLAND, category = TICKETING,
            zhHant = "劃位", ja = "座席指定", en = "Seat Reservation",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("订座"), ja = listOf("座位予約"), en = listOf("Chair Reservation")),
            maxDisplayWidthUnits = 16,
            notes = "Long-distance VR trains sell a seat with every ticket.",
        ),
        GlossaryEntry(
            id = "fi_winter_speed_restriction", region = FINLAND, category = OPERATIONS,
            zhHant = "冬季降速", ja = "冬季徐行", en = "Winter Speed Restriction",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("冬季慢行"), ja = listOf("冬季減速"), en = listOf("Winter Slow Driving")),
            maxDisplayWidthUnits = 24,
            notes = "Lower line speeds in snow and frost.",
        ),
        GlossaryEntry(
            id = "fi_platform_shelter", region = FINLAND, category = STATION_FACILITY,
            zhHant = "月台候車亭", ja = "ホーム待合所", en = "Platform Shelter",
            prohibitedAliases = TrilingualAliases(zhHant = emptyList(), ja = emptyList(), en = listOf("Platform Hut")),
            maxDisplayWidthUnits = 16,
            notes = "The heated glass shelter on an open platform.",
        ),
        // Every region (21)
        GlossaryEntry(
            id = "platform", region = UNIVERSAL, category = STATION_FACILITY,
            zhHant = "月台", ja = "ホーム", en = "Platform",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("站台"), ja = listOf("月台", "プラホ"), en = listOf("Flatform")),
            maxDisplayWidthUnits = 8,
            notes = "Taiwan and Hong Kong both write 月台.",
        ),
        GlossaryEntry(
            id = "ticket_gate", region = UNIVERSAL, category = STATION_FACILITY,
            zhHant = "驗票閘門", ja = "改札", en = "Ticket Gate",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("检票口", "檢票口", "剪票口"), ja = listOf("検票口"), en = listOf("Wicket Gate", "Check-in Gate")),
            maxDisplayWidthUnits = 12,
            notes = "The automatic gate a card or ticket opens.",
        ),
        GlossaryEntry(
            id = "underpass", region = UNIVERSAL, category = STATION_FACILITY,
            zhHant = "地下道", ja = "地下通路", en = "Underpass",
            prohibitedAliases = TrilingualAliases(zhHant = emptyList(), ja = emptyList(), en = listOf("Under Pass")),
            maxDisplayWidthUnits = 10,
            notes = "The passage under the tracks between platforms.",
        ),
        GlossaryEntry(
            id = "accessible_elevator", region = UNIVERSAL, category = STATION_FACILITY,
            zhHant = "無障礙電梯", ja = "エレベーター", en = "Accessible Elevator",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("无障碍电梯", "殘障電梯"), ja = listOf("無障礙電梯"), en = listOf("Handicap Elevator")),
            maxDisplayWidthUnits = 20,
            notes = "Step-free access between street, concourse and platform.",
        ),
        GlossaryEntry(
            id = "waiting_room", region = UNIVERSAL, category = STATION_FACILITY,
            zhHant = "候車室", ja = "待合室", en = "Waiting Room",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("候车室"), ja = listOf("候車室"), en = listOf("Waiting Hall")),
            maxDisplayWidthUnits = 12,
            notes = "Indoor seats for passengers.",
        ),
        GlossaryEntry(
            id = "signal", region = UNIVERSAL, category = INFRASTRUCTURE,
            zhHant = "號誌", ja = "信号機", en = "Signal",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("信号机", "信號機"), ja = listOf("號誌", "信号灯"), en = listOf("Signal Machine")),
            maxDisplayWidthUnits = 6,
            notes = "Taiwan says 號誌 for a railway signal.",
        ),
        GlossaryEntry(
            id = "track_number", region = UNIVERSAL, category = INFRASTRUCTURE,
            zhHant = "股道", ja = "番線", en = "Track",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("轨道号"), ja = listOf("股道"), en = listOf("Stock Road")),
            maxDisplayWidthUnits = 6,
            notes = "A numbered track at a station.",
        ),
        GlossaryEntry(
            id = "turnout", region = UNIVERSAL, category = INFRASTRUCTURE,
            zhHant = "轉轍器", ja = "分岐器", en = "Turnout",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("转辙器", "道岔"), ja = listOf("轉轍器"), en = listOf("Rail Fork")),
            maxDisplayWidthUnits = 8,
            notes = "Points; 道岔 is the Mainland word.",
        ),
        GlossaryEntry(
            id = "level_crossing", region = UNIVERSAL, category = INFRASTRUCTURE,
            zhHant = "平交道", ja = "踏切", en = "Level Crossing",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("鐵路道口"), ja = listOf("平交道"), en = listOf("Flat Crossing")),
            maxDisplayWidthUnits = 14,
            notes = "A road crossing the railway at grade.",
        ),
        GlossaryEntry(
            id = "extra_train", region = UNIVERSAL, category = OPERATIONS,
            zhHant = "加開列車", ja = "臨時列車", en = "Extra Train",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("加开列车"), ja = listOf("加開列車"), en = listOf("Added Train")),
            maxDisplayWidthUnits = 12,
            notes = "A train run on top of the timetable for holidays or events.",
        ),
        GlossaryEntry(
            id = "off_peak_reduction", region = UNIVERSAL, category = OPERATIONS,
            zhHant = "離峰減班", ja = "オフピーク減便", en = "Off-Peak Service Reduction",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("离峰减班", "平峰減班"), ja = listOf("離峰減班"), en = listOf("Off-Peak Reduction Class")),
            maxDisplayWidthUnits = 28,
            notes = "Fewer trains outside the rush hours.",
        ),
        GlossaryEntry(
            id = "partial_suspension", region = UNIVERSAL, category = OPERATIONS,
            zhHant = "區間停駛", ja = "区間運休", en = "Partial Suspension",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("区间停驶", "區間停運"), ja = listOf("區間停駛"), en = listOf("Section Stop Driving")),
            maxDisplayWidthUnits = 20,
            notes = "No trains over part of a line.",
        ),
        GlossaryEntry(
            id = "traffic_rescheduling", region = UNIVERSAL, category = OPERATIONS,
            zhHant = "運轉整理", ja = "運転整理", en = "Traffic Rescheduling",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("运转整理", "運行調整"), ja = listOf("運轉整理"), en = listOf("Operation Arrangement")),
            maxDisplayWidthUnits = 20,
            notes = "Changing the running order after a disruption; both Taiwan Railway and JR use the word.",
        ),
        GlossaryEntry(
            id = "turnback", region = UNIVERSAL, category = OPERATIONS,
            zhHant = "折返", ja = "折り返し", en = "Turnback",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("掉頭"), ja = listOf("反転"), en = listOf("Fold Back")),
            maxDisplayWidthUnits = 8,
            notes = "A train reversing to run back the way it came.",
        ),
        GlossaryEntry(
            id = "delay", region = UNIVERSAL, category = OPERATIONS,
            zhHant = "誤點", ja = "遅延", en = "Delay",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("误点", "晚點"), ja = listOf("誤点"), en = listOf("Late Point")),
            maxDisplayWidthUnits = 6,
            notes = "Taiwan says 誤點; 晚點 is the Mainland word.",
        ),
        GlossaryEntry(
            id = "transfer", region = UNIVERSAL, category = TICKETING,
            zhHant = "轉乘", ja = "乗り換え", en = "Transfer",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("换乘", "換乘", "转乘"), ja = listOf("換乗", "転乗"), en = listOf("Change-over")),
            maxDisplayWidthUnits = 8,
            notes = "Changing trains on one ticket.",
        ),
        GlossaryEntry(
            id = "commuter_pass", region = UNIVERSAL, category = TICKETING,
            zhHant = "定期票", ja = "定期券", en = "Commuter Pass",
            prohibitedAliases = TrilingualAliases(zhHant = emptyList(), ja = listOf("定期票"), en = listOf("Regular Ticket")),
            maxDisplayWidthUnits = 14,
            notes = "A pass for one route over a month or more.",
        ),
        GlossaryEntry(
            id = "through_transfer", region = UNIVERSAL, category = TICKETING,
            zhHant = "直通轉乘", ja = "乗り継ぎ", en = "Through Transfer",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("直通换乘"), ja = listOf("直通転乗"), en = listOf("Direct Through Change")),
            maxDisplayWidthUnits = 16,
            notes = "Changing between two operators on one through ticket.",
        ),
        GlossaryEntry(
            id = "fare_adjustment", region = UNIVERSAL, category = TICKETING,
            zhHant = "補票", ja = "精算", en = "Fare Adjustment",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("补票"), ja = listOf("補票"), en = listOf("Make-up Ticket")),
            maxDisplayWidthUnits = 16,
            notes = "Paying the rest of a fare at the gate or on the train.",
        ),
        GlossaryEntry(
            id = "ic_transit_card", region = UNIVERSAL, category = TICKETING,
            zhHant = "IC 交通卡", ja = "交通系ICカード", en = "IC Transit Card",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("公交卡"), ja = listOf("IC交通カード"), en = listOf("IC Traffic Card")),
            maxDisplayWidthUnits = 16,
            notes = "Any stored-value contactless card.",
        ),
        GlossaryEntry(
            id = "ticket_machine", region = UNIVERSAL, category = STATION_FACILITY,
            zhHant = "售票機", ja = "券売機", en = "Ticket Machine",
            prohibitedAliases = TrilingualAliases(zhHant = listOf("售票机"), ja = listOf("售票機"), en = listOf("Ticket Vending Box")),
            maxDisplayWidthUnits = 14,
            notes = "Sells tickets and tops up cards.",
        ),
    )

    // Reference cases (15 cases)

    /**
     * Strings checked on iOS, Android and by the Python audit, with the
     * findings each must give. Together they reach every rule of the
     * [LanguageHygieneRule.Scope.COPY] scope.
     */
    val REFERENCE_CASES: List<ReferenceCase> = listOf(
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "tw.arrival.title", region = TAIWAN, slot = SHEET_TITLE,
                zhHant = "自強號 %@ 即將進站", ja = "自強号 %@ まもなく到着", en = "Tze-Chiang %@ arriving",
            ),
            expected = emptyList(),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "tw.transfer.hint", region = TAIWAN, slot = ALERT_BODY,
                zhHant = "在台北车站换乘地鐵", ja = "台北駅で台北MRTに乗り換え", en = "Transfer to the Taipei Metro at Taipei Station",
            ),
            expected = listOf("simplifiedChinese@zhHant:换乘", "simplifiedChinese@zhHant:车站", "nonLocalTerm@zhHant:地鐵"),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "hk.east.rail.board", region = HONG_KONG, slot = SHEET_TITLE,
                zhHant = "港鐵（舊稱地鐵）東鐵線往羅湖", ja = "MTR東鉄線 羅湖行き", en = "MRT East Rail Line to Lo Wu",
            ),
            expected = listOf("prohibitedAlias@zhHant:東鐵線", "prohibitedAlias@en:MRT"),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "jp.limited.express.tab", region = JAPAN, slot = TAB_LABEL,
                zhHant = "特快", ja = "特急", en = "Ltd. Exp.",
            ),
            expected = listOf("prohibitedAlias@zhHant:特快", "prohibitedAlias@en:Ltd. Exp."),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "fi.pendolino.badge", region = FINLAND, slot = COMPACT_BADGE,
                zhHant = "擺式列車", ja = "ペンドリーノ", en = "Pendolino",
            ),
            expected = listOf("nonLocalTerm@zhHant:擺式", "displayWidthOverflow@ja:12/10"),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "delay.minutes", region = UNIVERSAL, slot = ALERT_BODY,
                zhHant = "{station} 誤點 %lld 分鐘", ja = "{station}で%d分遅延", en = "Delayed %lld min at {stop}",
            ),
            expected = listOf(
                "placeholderMismatch@ja:%lld", "placeholderMismatch@ja:%d",
                "placeholderMismatch@en:{station}", "placeholderMismatch@en:{stop}",
            ),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "stops.remaining", region = UNIVERSAL, slot = HUD_PILL,
                zhHant = "%@ 剩 %lld 站", ja = "%@まであと%lld駅", en = "%lld stops to %@",
            ),
            expected = listOf("placeholderMismatch@en:%lld %@"),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "stops.remaining.positional", region = UNIVERSAL, slot = HUD_PILL,
                zhHant = "%1\$@ 剩 %2\$lld 站", ja = "%1\$@まであと%2\$lld駅", en = "%2\$lld stops to %1\$@",
            ),
            expected = emptyList(),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "tw.debug.leak", region = TAIWAN, slot = HUD_PILL,
                zhHant = "TODO 補上站名", ja = "{0}番線", en = "Platform NaN",
            ),
            expected = listOf("debugToken@zhHant:TODO", "debugToken@ja:{0}", "debugToken@en:NaN"),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "tw.platform.title", region = TAIWAN, slot = SHEET_TITLE,
                zhHant = "月台（第 2 月台)", ja = "ホーム  2番線 ", en = " Platform (2",
            ),
            expected = listOf(
                "unbalancedBracket@zhHant:)", "doubleSpace@ja:  ", "edgeWhitespace@ja: ",
                "edgeWhitespace@en: ", "unbalancedBracket@en:(",
            ),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "jp.arrival.alert", region = JAPAN, slot = ALERT_BODY,
                zhHant = "列車已抵達東京,請下車!", ja = "５分後に発車します。次は 2 番線", en = "Arriving at Tokyo.",
            ),
            expected = listOf(
                "halfWidthPunctuation@zhHant:,", "halfWidthPunctuation@zhHant:!",
                "fullWidthAlphanumeric@ja:５", "numberUnitSpacing@ja:2 番",
            ),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "next.station", region = UNIVERSAL, slot = SHEET_TITLE,
                zhHant = "第 3 のりば", ja = "次は板橋", en = "Next: 板橋",
            ),
            expected = listOf("untranslatedKana@zhHant:のりば", "untranslatedScript@en:板橋"),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "waiting.room.tab", region = UNIVERSAL, slot = TAB_LABEL,
                zhHant = "候車室", ja = "   ", en = "",
            ),
            expected = listOf("emptyText@ja:", "emptyText@en:"),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "fast.local.tab", region = UNIVERSAL, slot = TAB_LABEL,
                zhHant = "區間快車時刻", ja = "区間快速の時刻", en = "Fast Local Times",
            ),
            expected = listOf("nearWidthBudget@en:16/16"),
        ),
        ReferenceCase(
            bundle = TrilingualCopyBundle(
                key = "platform.pill", region = UNIVERSAL, slot = HUD_PILL,
                zhHant = "第一\u0007月台", ja = "1番線\nホーム", en = "Platform 1",
            ),
            expected = listOf("controlCharacter@zhHant:U+0007", "controlCharacter@ja:U+000A"),
        ),
    )
}

/**
 * Stateless validator of [TrilingualRailGlossarySpec], rule by rule the same
 * as iOS (`Sources/GamePresentation/TrilingualRailGlossaryValidator.swift`).
 */
internal object TrilingualRailGlossaryValidator {
    // Width

    /**
     * East Asian display width: wide characters 2, combining and zero-width
     * characters and control characters 0, everything else 1.
     */
    fun displayWidthUnits(text: String): Int {
        var total = 0
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            total += width(cp)
            i += Character.charCount(cp)
        }
        return total
    }

    internal fun width(scalar: Int): Int {
        if (isControl(scalar)) return 0
        if (Spec.ZERO_WIDTH_RANGES.any { scalar in it }) return 0
        if (Spec.WIDE_RANGES.any { scalar in it }) return 2
        return 1
    }

    // Lookups

    fun lookupCanonicalTerm(
        id: String,
        language: AppLanguage,
        glossary: List<GlossaryEntry> = Spec.ENTRIES,
    ): String? = glossary.firstOrNull { it.id == id }?.term(language)

    /**
     * The word to write instead of [term] in [language] for a string of
     * [region]: the canonical term of a glossary entry that prohibits it, else
     * the Taiwanese form of a Simplified or non-local word, else [term] with
     * its Simplified characters converted. `null` when there is nothing to
     * replace.
     */
    fun suggestReplacement(
        term: String,
        language: AppLanguage,
        region: RailRegion,
        glossary: List<GlossaryEntry> = Spec.ENTRIES,
    ): String? {
        val folded = fold(scalars(term))
        for (entry in glossary) {
            if (!entry.appliesTo(region)) continue
            if (entry.prohibitedAliases.aliases(language).any { fold(scalars(it)) == folded }) {
                return entry.term(language)
            }
        }
        if (language == ZH_HANT) {
            Spec.SIMPLIFIED_TERMS.firstOrNull { it.token == term }?.let { return it.suggestion }
        }
        Spec.NON_LOCAL_TERMS.firstOrNull {
            it.language == language && it.token == term && region in it.flaggedRegions
        }?.let { return it.suggestion }
        if (language == ZH_HANT) {
            val source = scalars(term)
            val converted = IntArray(source.size) { idx -> simplifiedMap[source[idx]] ?: source[idx] }
            if (!converted.contentEquals(source)) return string(converted, 0, converted.size)
        }
        return null
    }

    // The glossary

    /**
     * Checks the glossary itself: ids, empty terms, widths, aliases that would
     * fire on canonical text, canonical terms that break a rule, and that every
     * region and category has entries.
     */
    fun validateGlossaryCatalog(glossary: List<GlossaryEntry> = Spec.ENTRIES): List<HygieneFinding> {
        val findings = mutableListOf<HygieneFinding>()
        val seen = mutableSetOf<String>()
        for (entry in glossary) {
            if (!isWellFormedId(entry.id, entry.region)) {
                findings.add(
                    HygieneFinding(
                        ruleCode = LanguageHygieneRule.MALFORMED_ENTRY_ID,
                        language = null,
                        key = entry.id,
                        matchedToken = entry.id,
                        suggestion = null,
                        message = "Id must be snake_case and start with \"${entry.region.idPrefix}\".",
                    ),
                )
            }
            if (!seen.add(entry.id)) {
                findings.add(
                    HygieneFinding(
                        ruleCode = LanguageHygieneRule.DUPLICATE_ENTRY_ID,
                        language = null,
                        key = entry.id,
                        matchedToken = entry.id,
                        suggestion = null,
                        message = "Id is used by an earlier entry.",
                    ),
                )
            }
            val regions = if (entry.region == UNIVERSAL) RailRegion.entries else listOf(entry.region)
            for (language in AppLanguage.entries) {
                val term = scalars(entry.term(language))
                if (isBlank(term)) {
                    findings.add(
                        HygieneFinding(
                            ruleCode = LanguageHygieneRule.EMPTY_CANONICAL_TERM,
                            language = language,
                            key = entry.id,
                            matchedToken = "",
                            suggestion = null,
                            message = "Canonical term is empty.",
                        ),
                    )
                }
                val termWidth = displayWidthUnits(entry.term(language))
                if (entry.maxDisplayWidthUnits <= 0 || termWidth > entry.maxDisplayWidthUnits) {
                    findings.add(
                        HygieneFinding(
                            ruleCode = LanguageHygieneRule.ENTRY_WIDTH_OVERFLOW,
                            language = language,
                            key = entry.id,
                            matchedToken = "$termWidth/${entry.maxDisplayWidthUnits}",
                            suggestion = null,
                            message = "Canonical term is wider than the entry allows.",
                        ),
                    )
                }
                findings.addAll(aliasConflicts(entry, language, regions, glossary))
                val reported = mutableSetOf<String>()
                if (!isBlank(term)) {
                    for (region in regions) {
                        for (finding in textFindings(term, language, region, allowsLineBreaks = false, key = entry.id)) {
                            if (reported.add(finding.signature)) {
                                findings.add(
                                    HygieneFinding(
                                        ruleCode = LanguageHygieneRule.CANONICAL_HYGIENE,
                                        language = language,
                                        key = entry.id,
                                        matchedToken = "${finding.ruleCode.rawValue}:${finding.matchedToken}",
                                        suggestion = finding.suggestion,
                                        message = "Canonical term breaks a rule: ${finding.message}",
                                    ),
                                )
                            }
                        }
                    }
                }
            }
        }
        for (region in RailRegion.entries) {
            if (glossary.none { it.region == region }) {
                findings.add(
                    HygieneFinding(
                        ruleCode = LanguageHygieneRule.COVERAGE_GAP,
                        language = null,
                        key = "glossary",
                        matchedToken = region.rawValue,
                        suggestion = null,
                        message = "No entry for this region.",
                    ),
                )
            }
        }
        for (category in GlossaryCategory.entries) {
            if (glossary.none { it.category == category }) {
                findings.add(
                    HygieneFinding(
                        ruleCode = LanguageHygieneRule.COVERAGE_GAP,
                        language = null,
                        key = "glossary",
                        matchedToken = category.rawValue,
                        suggestion = null,
                        message = "No entry for this category.",
                    ),
                )
            }
        }
        if (glossary.size < Spec.MINIMUM_ENTRY_COUNT) {
            findings.add(
                HygieneFinding(
                    ruleCode = LanguageHygieneRule.COVERAGE_GAP,
                    language = null,
                    key = "glossary",
                    matchedToken = "entries:${glossary.size}/${Spec.MINIMUM_ENTRY_COUNT}",
                    suggestion = null,
                    message = "Fewer entries than the glossary needs.",
                ),
            )
        }
        return sorted(findings)
    }

    private fun aliasConflicts(
        entry: GlossaryEntry,
        language: AppLanguage,
        regions: List<RailRegion>,
        glossary: List<GlossaryEntry>,
    ): List<HygieneFinding> {
        val findings = mutableListOf<HygieneFinding>()
        val seenAliases = mutableSetOf<List<Int>>()
        for (alias in entry.prohibitedAliases.aliases(language)) {
            val token = scalars(alias)
            if (isBlank(token)) {
                findings.add(
                    HygieneFinding(
                        ruleCode = LanguageHygieneRule.ALIAS_CONFLICT,
                        language = language,
                        key = entry.id,
                        matchedToken = alias,
                        suggestion = null,
                        message = "Alias is empty.",
                    ),
                )
                continue
            }
            if (!seenAliases.add(fold(token))) {
                findings.add(
                    HygieneFinding(
                        ruleCode = LanguageHygieneRule.ALIAS_CONFLICT,
                        language = language,
                        key = entry.id,
                        matchedToken = alias,
                        suggestion = null,
                        message = "Alias is listed twice.",
                    ),
                )
                continue
            }
            val clash = glossary.firstOrNull { other ->
                regions.any { other.appliesTo(it) } &&
                    occurrences(token, scalars(other.term(language)), caseSensitive = false).isNotEmpty()
            }
            if (clash != null) {
                findings.add(
                    HygieneFinding(
                        ruleCode = LanguageHygieneRule.ALIAS_CONFLICT,
                        language = language,
                        key = entry.id,
                        matchedToken = alias,
                        suggestion = null,
                        message = "Alias matches the canonical term of ${clash.id}.",
                    ),
                )
            }
        }
        return findings
    }

    // Strings

    /** Checks one three-language string against every copy rule. */
    fun validateCopyBundle(
        bundle: TrilingualCopyBundle,
        glossary: List<GlossaryEntry> = Spec.ENTRIES,
    ): List<HygieneFinding> {
        val findings = mutableListOf<HygieneFinding>()
        val parsed = mutableMapOf<AppLanguage, Placeholders>()
        for (language in AppLanguage.entries) {
            val text = scalars(bundle.text(language))
            if (isBlank(text)) {
                findings.add(
                    HygieneFinding(
                        ruleCode = LanguageHygieneRule.EMPTY_TEXT,
                        language = language,
                        key = bundle.key,
                        matchedToken = "",
                        suggestion = null,
                        message = "Text is empty or only white space.",
                    ),
                )
                continue
            }
            parsed[language] = parsePlaceholders(text)
            findings.addAll(
                textFindings(
                    text = text,
                    language = language,
                    region = bundle.region,
                    allowsLineBreaks = bundle.slot.allowsLineBreaks,
                    key = bundle.key,
                ),
            )
            findings.addAll(aliasFindings(text, language, bundle.region, bundle.key, glossary))
            findings.addAll(widthFindings(bundle.text(language), language, bundle.slot, bundle.key))
        }
        val reference = parsed[ZH_HANT]
        if (reference != null) {
            for (language in listOf(JA, EN)) {
                val target = parsed[language]
                if (target != null) {
                    findings.addAll(placeholderFindings(reference, target, language, bundle.key))
                }
            }
        }
        return sorted(findings)
    }

    /** Checks the glossary and every string, and adds the findings up. */
    fun validateBatch(
        bundles: List<TrilingualCopyBundle>,
        glossary: List<GlossaryEntry> = Spec.ENTRIES,
    ): HygieneAuditReport {
        val findings = validateGlossaryCatalog(glossary).toMutableList()
        var compliant = 0
        val seenKeys = mutableSetOf<String>()
        for (bundle in bundles) {
            val own = validateCopyBundle(bundle, glossary).toMutableList()
            if (!seenKeys.add(bundle.key)) {
                own.add(
                    HygieneFinding(
                        ruleCode = LanguageHygieneRule.DUPLICATE_COPY_KEY,
                        language = null,
                        key = bundle.key,
                        matchedToken = bundle.key,
                        suggestion = null,
                        message = "Key is used by an earlier string.",
                    ),
                )
            }
            if (own.none { it.severity == HygieneSeverity.ERROR }) compliant += 1
            findings.addAll(own)
        }
        val byRule = linkedMapOf<String, Int>()
        val byLanguage = linkedMapOf<String, Int>()
        for (finding in findings) {
            byRule[finding.ruleCode.rawValue] = (byRule[finding.ruleCode.rawValue] ?: 0) + 1
            val langKey = finding.language?.rawValue ?: "-"
            byLanguage[langKey] = (byLanguage[langKey] ?: 0) + 1
        }
        val basisPoints = if (bundles.isEmpty()) 0 else (compliant.toLong() * 10_000L / bundles.size.toLong()).toInt()
        return HygieneAuditReport(
            totalBundles = bundles.size,
            compliantBundles = compliant,
            errorCount = findings.count { it.severity == HygieneSeverity.ERROR },
            warningCount = findings.count { it.severity == HygieneSeverity.WARNING },
            countsByRule = byRule,
            countsByLanguage = byLanguage,
            complianceBasisPoints = basisPoints,
            findings = findings,
        )
    }

    // The rules on one text

    /**
     * Every rule that reads one text on its own, apart from empty text,
     * aliases and width.
     */
    private fun textFindings(
        text: IntArray,
        language: AppLanguage,
        region: RailRegion,
        allowsLineBreaks: Boolean,
        key: String,
    ): List<HygieneFinding> {
        val findings = mutableListOf<HygieneFinding>()
        fun add(rule: LanguageHygieneRule, token: String, suggestion: String?, message: String) {
            findings.add(
                HygieneFinding(
                    ruleCode = rule,
                    language = language,
                    key = key,
                    matchedToken = token,
                    suggestion = suggestion,
                    message = message,
                ),
            )
        }
        val placeholders = parsePlaceholders(text)

        val controls = mutableListOf<Int>()
        for (scalar in text) {
            if (isControl(scalar) && !(allowsLineBreaks && scalar == 0x0A)) {
                if (scalar !in controls) controls.add(scalar)
            }
        }
        for (value in controls) {
            add(LanguageHygieneRule.CONTROL_CHARACTER, codePoint(value), null, "Control character in player text.")
        }

        for (token in Spec.DEBUG_TOKENS) {
            if (occurrences(scalars(token.token), text, caseSensitive = token.caseSensitive).isNotEmpty()) {
                add(LanguageHygieneRule.DEBUG_TOKEN, token.token, null, "Developer word in player text.")
            }
        }
        for (item in placeholders.printf) {
            if (item.conversion == 's'.code || item.conversion == 'S'.code) {
                add(
                    LanguageHygieneRule.DEBUG_TOKEN,
                    item.token,
                    "%@",
                    "C string format specifier; it is never filled with a Swift string.",
                )
            }
        }
        for (token in placeholders.numericBraces) {
            add(LanguageHygieneRule.DEBUG_TOKEN, token, null, "Unfilled numbered variable.")
        }

        if (language == ZH_HANT) {
            val masked = text.copyOf()
            for (term in Spec.SIMPLIFIED_TERMS) {
                val token = scalars(term.token)
                val starts = occurrences(token, masked, caseSensitive = true)
                if (starts.isEmpty()) continue
                add(
                    LanguageHygieneRule.SIMPLIFIED_CHINESE,
                    term.token,
                    term.suggestion,
                    "Simplified Chinese word; write ${term.suggestion}.",
                )
                for (start in starts) {
                    for (offset in token.indices) masked[start + offset] = MASK_SCALAR
                }
            }
            val characters = mutableListOf<Int>()
            for (scalar in masked) {
                if (simplifiedMap[scalar] != null && scalar !in characters) characters.add(scalar)
            }
            for (scalar in characters) {
                val traditional = simplifiedMap[scalar]?.let(::singleScalarString)
                add(LanguageHygieneRule.SIMPLIFIED_CHINESE, singleScalarString(scalar), traditional, "Simplified Chinese character.")
            }
        }

        for (term in Spec.NON_LOCAL_TERMS) {
            if (term.language == language && region in term.flaggedRegions) {
                if (occurrences(scalars(term.token), text, caseSensitive = true).isNotEmpty()) {
                    add(
                        LanguageHygieneRule.NON_LOCAL_TERM,
                        term.token,
                        term.suggestion,
                        "Not the local word; write ${term.suggestion}.",
                    )
                }
            }
        }

        if (language == EN) {
            firstRun(text) { width(it) == 2 }?.let { run ->
                add(LanguageHygieneRule.UNTRANSLATED_SCRIPT, run, null, "Chinese or Japanese characters in English text.")
            }
        }
        if (language == ZH_HANT) {
            firstRun(text, ::isKana)?.let { run ->
                add(LanguageHygieneRule.UNTRANSLATED_KANA, run, null, "Kana in Traditional Chinese text.")
            }
        }

        bracketProblem(text)?.let { problem ->
            add(LanguageHygieneRule.UNBALANCED_BRACKET, singleScalarString(problem), null, "Bracket without its partner.")
        }

        if (text.isNotEmpty() && isWhitespace(text.first())) {
            add(LanguageHygieneRule.EDGE_WHITESPACE, singleScalarString(text.first()), null, "Leading white space.")
        }
        if (text.isNotEmpty() && isWhitespace(text.last())) {
            add(LanguageHygieneRule.EDGE_WHITESPACE, singleScalarString(text.last()), null, "Trailing white space.")
        }
        if (occurrences(scalars("  "), text, caseSensitive = true).isNotEmpty()) {
            add(LanguageHygieneRule.DOUBLE_SPACE, "  ", " ", "Two spaces in a row.")
        }

        if (language != EN) {
            val pairs = punctuationMap(language)
            val punctuation = mutableListOf<Int>()
            for (index in 1 until text.size) {
                if (pairs[text[index]] != null && width(text[index - 1]) == 2) {
                    if (text[index] !in punctuation) punctuation.add(text[index])
                }
            }
            for (scalar in punctuation) {
                val full = pairs[scalar]?.let(::singleScalarString)
                add(
                    LanguageHygieneRule.HALF_WIDTH_PUNCTUATION,
                    singleScalarString(scalar),
                    full,
                    "Half-width punctuation after a wide character.",
                )
            }

            val fullWidth = mutableListOf<Int>()
            for (scalar in text) {
                if (isFullWidthAlphanumeric(scalar) && scalar !in fullWidth) fullWidth.add(scalar)
            }
            for (scalar in fullWidth) {
                val half = singleScalarString(scalar - 0xFEE0)
                add(
                    LanguageHygieneRule.FULL_WIDTH_ALPHANUMERIC,
                    singleScalarString(scalar),
                    half,
                    "Full-width letter or digit; write it half-width.",
                )
            }
        }

        if (language == JA) {
            val numericEnds = mutableMapOf<Int, String>()
            for (item in placeholders.printf) {
                if (item.conversion in NUMERIC_CONVERSIONS) {
                    numericEnds.putIfAbsent(item.end, item.token)
                }
            }
            val tokens = mutableListOf<String>()
            for (index in text.indices) {
                if (text[index] == 0x20 && index > 0 && index + 1 < text.size && width(text[index + 1]) == 2) {
                    val before = numericEnds[index] ?: if (isDigit(text[index - 1])) {
                        var start = index - 1
                        while (start > 0 && isDigit(text[start - 1])) start -= 1
                        string(text, start, index)
                    } else {
                        null
                    }
                    if (before != null) {
                        val token = "$before ${singleScalarString(text[index + 1])}"
                        if (token !in tokens) tokens.add(token)
                    }
                }
            }
            for (token in tokens) {
                add(
                    LanguageHygieneRule.NUMBER_UNIT_SPACING,
                    token,
                    token.replace(" ", ""),
                    "Japanese writes no space between a number and its unit.",
                )
            }
        }
        return findings
    }

    private fun aliasFindings(
        text: IntArray,
        language: AppLanguage,
        region: RailRegion,
        key: String,
        glossary: List<GlossaryEntry>,
    ): List<HygieneFinding> {
        val findings = mutableListOf<HygieneFinding>()
        for (entry in glossary) {
            if (!entry.appliesTo(region)) continue
            for (alias in entry.prohibitedAliases.aliases(language)) {
                if (isCoveredByScriptRules(alias, language, region)) continue
                val token = scalars(alias)
                if (token.isNotEmpty() && occurrences(token, text, caseSensitive = false).isNotEmpty()) {
                    findings.add(
                        HygieneFinding(
                            ruleCode = LanguageHygieneRule.PROHIBITED_ALIAS,
                            language = language,
                            key = key,
                            matchedToken = alias,
                            suggestion = entry.term(language),
                            message = "Write ${entry.term(language)} (${entry.id}).",
                        ),
                    )
                }
            }
        }
        return findings
    }

    /** An alias the Simplified or non-local rule already reports. */
    private fun isCoveredByScriptRules(alias: String, language: AppLanguage, region: RailRegion): Boolean {
        val token = scalars(alias)
        if (language == ZH_HANT && token.any { simplifiedMap[it] != null }) return true
        return Spec.NON_LOCAL_TERMS.any {
            it.language == language && region in it.flaggedRegions &&
                occurrences(scalars(it.token), token, caseSensitive = true).isNotEmpty()
        }
    }

    private fun widthFindings(
        text: String,
        language: AppLanguage,
        slot: SlotBudget,
        key: String,
    ): List<HygieneFinding> {
        val units = displayWidthUnits(text)
        val budget = slot.maxWidthUnits
        if (units > budget) {
            return listOf(
                HygieneFinding(
                    ruleCode = LanguageHygieneRule.DISPLAY_WIDTH_OVERFLOW,
                    language = language,
                    key = key,
                    matchedToken = "$units/$budget",
                    suggestion = null,
                    message = "Wider than ${slot.rawValue} can show; it will be cut off.",
                ),
            )
        }
        if (units.toLong() * 10L > budget.toLong() * 9L) {
            return listOf(
                HygieneFinding(
                    ruleCode = LanguageHygieneRule.NEAR_WIDTH_BUDGET,
                    language = language,
                    key = key,
                    matchedToken = "$units/$budget",
                    suggestion = null,
                    message = "Within a tenth of what ${slot.rawValue} can show.",
                ),
            )
        }
        return emptyList()
    }

    // Placeholders

    internal data class Printf(
        val token: String,
        val start: Int,
        /** The index just past the specifier. */
        val end: Int,
        val position: Int?,
        val conversion: Int,
    )

    internal data class Placeholders(
        val printf: List<Printf> = emptyList(),
        val named: List<String> = emptyList(),
        val numericBraces: List<String> = emptyList(),
    ) {
        /** Positional specifiers by position, then the others in order. */
        val printfSignature: List<String>
            get() {
                val positional = printf.filter { it.position != null }
                    .withIndex()
                    .sortedWith(compareBy<IndexedValue<Printf>>({ it.value.position ?: 0 }, { it.index }))
                    .map { it.value.token }
                return positional + printf.filter { it.position == null }.map { it.token }
            }
    }

    private val CONVERSIONS: Set<Int> = "@dDiuUxXoOfFeEgGaAcCsSp".map { it.code }.toSet()
    private val NUMERIC_CONVERSIONS: Set<Int> = "dDiuUxXoOfFeEgGaA".map { it.code }.toSet()
    private val PRINTF_FLAGS: Set<Int> = "-+0#".map { it.code }.toSet()
    private val LENGTH_MODIFIERS: Set<Int> = "hlqztjL".map { it.code }.toSet()

    internal fun parsePlaceholders(text: IntArray): Placeholders {
        val printf = mutableListOf<Printf>()
        val named = mutableListOf<String>()
        val numericBraces = mutableListOf<String>()
        val count = text.size
        var index = 0
        while (index < count) {
            val scalar = text[index]
            if (scalar == '%'.code) {
                if (index + 1 < count && text[index + 1] == '%'.code) {
                    index += 2
                    continue
                }
                var cursor = index + 1
                var position: Int? = null
                var probe = cursor
                var number = 0
                while (probe < count && probe - cursor < 3 && isDigit(text[probe])) {
                    number = number * 10 + (text[probe] - 0x30)
                    probe += 1
                }
                if (probe > cursor && probe < count && text[probe] == 0x24) {
                    position = number
                    cursor = probe + 1
                }
                while (cursor < count && text[cursor] in PRINTF_FLAGS) cursor += 1
                while (cursor < count && isDigit(text[cursor])) cursor += 1
                if (cursor < count && text[cursor] == '.'.code) {
                    cursor += 1
                    while (cursor < count && isDigit(text[cursor])) cursor += 1
                }
                if (cursor + 1 < count &&
                    ((text[cursor] == 'l'.code && text[cursor + 1] == 'l'.code) ||
                        (text[cursor] == 'h'.code && text[cursor + 1] == 'h'.code))
                ) {
                    cursor += 2
                } else if (cursor < count && text[cursor] in LENGTH_MODIFIERS) {
                    cursor += 1
                }
                if (cursor < count && text[cursor] in CONVERSIONS) {
                    printf.add(
                        Printf(
                            token = string(text, index, cursor + 1),
                            start = index,
                            end = cursor + 1,
                            position = position,
                            conversion = text[cursor],
                        ),
                    )
                    index = cursor + 1
                    continue
                }
                index += 1
                continue
            }
            if (scalar == '{'.code) {
                var cursor = index + 1
                if (cursor < count && isIdentifierStart(text[cursor])) {
                    cursor += 1
                    while (cursor < count && (isIdentifierStart(text[cursor]) || isDigit(text[cursor]))) cursor += 1
                    if (cursor < count && text[cursor] == '}'.code) {
                        named.add(string(text, index, cursor + 1))
                        index = cursor + 1
                        continue
                    }
                } else if (cursor < count && isDigit(text[cursor])) {
                    while (cursor < count && isDigit(text[cursor])) cursor += 1
                    if (cursor < count && text[cursor] == '}'.code) {
                        numericBraces.add(string(text, index, cursor + 1))
                        index = cursor + 1
                        continue
                    }
                }
            }
            index += 1
        }
        return Placeholders(printf = printf, named = named, numericBraces = numericBraces)
    }

    private fun placeholderFindings(
        reference: Placeholders,
        target: Placeholders,
        language: AppLanguage,
        key: String,
    ): List<HygieneFinding> {
        val findings = mutableListOf<HygieneFinding>()
        fun add(token: String, message: String) {
            findings.add(
                HygieneFinding(
                    ruleCode = LanguageHygieneRule.PLACEHOLDER_MISMATCH,
                    language = language,
                    key = key,
                    matchedToken = token,
                    suggestion = null,
                    message = message,
                ),
            )
        }
        val wanted = reference.printfSignature
        val found = target.printfSignature
        if (wanted != found) {
            val remaining = found.toMutableList()
            val missing = mutableListOf<String>()
            for (token in wanted) {
                val at = remaining.indexOf(token)
                if (at >= 0) {
                    remaining.removeAt(at)
                } else {
                    missing.add(token)
                }
            }
            for (token in missing) add(token, "Placeholder of the Traditional Chinese text is missing.")
            for (token in remaining) add(token, "Placeholder the Traditional Chinese text does not have.")
            if (missing.isEmpty() && remaining.isEmpty()) {
                add(found.joinToString(" "), "Placeholders are in another order; number them (%1\$@).")
            }
        }
        val wantedNames = reference.named.toSet()
        val foundNames = target.named.toSet()
        for (token in (wantedNames - foundNames).sorted()) {
            add(token, "Named placeholder of the Traditional Chinese text is missing.")
        }
        for (token in (foundNames - wantedNames).sorted()) {
            add(token, "Named placeholder the Traditional Chinese text does not have.")
        }
        return findings
    }

    // Helpers

    private const val MASK_SCALAR: Int = 0x25A1

    private fun pairMap(pairs: String): Map<Int, Int> {
        val values = scalars(pairs)
        val map = mutableMapOf<Int, Int>()
        var index = 0
        while (index < values.size - 1) {
            map[values[index]] = values[index + 1]
            index += 2
        }
        return map
    }

    private val simplifiedMap: Map<Int, Int> = pairMap(Spec.SIMPLIFIED_CHARACTER_PAIRS)
    private val zhHantPunctuation: Map<Int, Int> = pairMap(Spec.ZH_HANT_PUNCTUATION_PAIRS)
    private val jaPunctuation: Map<Int, Int> = pairMap(Spec.JA_PUNCTUATION_PAIRS)
    private val closingBrackets: Map<Int, Int> = pairMap(Spec.BRACKET_PAIRS)
    private val openingBrackets: Set<Int> = closingBrackets.keys
    private val closingBracketValues: Set<Int> = closingBrackets.values.toSet()

    private fun punctuationMap(language: AppLanguage): Map<Int, Int> =
        if (language == JA) jaPunctuation else zhHantPunctuation

    /**
     * The first bracket that has no partner: a closing one that does not close
     * the innermost open one, or the last one left open.
     */
    private fun bracketProblem(text: IntArray): Int? {
        val stack = ArrayDeque<Int>()
        for (scalar in text) {
            if (scalar in openingBrackets) {
                stack.addLast(scalar)
            } else if (scalar in closingBracketValues) {
                val top = stack.lastOrNull()
                if (top == null || closingBrackets[top] != scalar) return scalar
                stack.removeLast()
            }
        }
        return stack.lastOrNull()
    }

    private fun isWellFormedId(id: String, region: RailRegion): Boolean {
        val values = scalars(id)
        if (values.isEmpty() || !isLowercase(values.first()) || values.last() == 0x5F) return false
        var previousUnderscore = false
        for (value in values) {
            when {
                value == 0x5F -> {
                    if (previousUnderscore) return false
                    previousUnderscore = true
                }
                isLowercase(value) || isDigit(value) -> previousUnderscore = false
                else -> return false
            }
        }
        val prefixes = RailRegion.entries.map { it.idPrefix }.filter { it.isNotEmpty() }
        if (region == UNIVERSAL) return prefixes.none { id.startsWith(it) }
        return id.startsWith(region.idPrefix) && id.length > region.idPrefix.length
    }

    /**
     * The start of every match of [token] in [text]. A token that starts (ends)
     * with an ASCII letter or digit matches only where the text has none just
     * before (after) it; without [caseSensitive] ASCII case folds.
     */
    internal fun occurrences(token: IntArray, text: IntArray, caseSensitive: Boolean): List<Int> {
        if (token.isEmpty() || token.size > text.size) return emptyList()
        val needle = if (caseSensitive) token else foldArray(token)
        val haystack = if (caseSensitive) text else foldArray(text)
        val checkStart = isASCIIAlphanumeric(needle[0])
        val checkEnd = isASCIIAlphanumeric(needle[needle.size - 1])
        val starts = mutableListOf<Int>()
        val limit = haystack.size - needle.size
        for (start in 0..limit) {
            var matched = true
            for (k in needle.indices) {
                if (haystack[start + k] != needle[k]) {
                    matched = false
                    break
                }
            }
            if (!matched) continue
            if (checkStart && start > 0 && isASCIIAlphanumeric(haystack[start - 1])) continue
            val after = start + needle.size
            if (checkEnd && after < haystack.size && isASCIIAlphanumeric(haystack[after])) continue
            starts.add(start)
        }
        return starts
    }

    private inline fun firstRun(text: IntArray, predicate: (Int) -> Boolean): String? {
        val start = text.indexOfFirst(predicate)
        if (start < 0) return null
        var end = start
        while (end < text.size && predicate(text[end])) end += 1
        return string(text, start, end)
    }

    private fun compareUnicodeScalars(left: String, right: String): Int {
        val a = scalars(left)
        val b = scalars(right)
        val common = minOf(a.size, b.size)
        for (i in 0 until common) {
            if (a[i] != b[i]) return a[i].compareTo(b[i])
        }
        return a.size.compareTo(b.size)
    }

    private fun sorted(findings: List<HygieneFinding>): List<HygieneFinding> {
        return findings.withIndex().sortedWith { lhs, rhs ->
            val a = lhs.value
            val b = rhs.value
            val byRule = a.ruleCode.ordinal.compareTo(b.ruleCode.ordinal)
            if (byRule != 0) return@sortedWith byRule
            val byLang = (a.language?.ordinal ?: -1).compareTo(b.language?.ordinal ?: -1)
            if (byLang != 0) return@sortedWith byLang
            val byKey = compareUnicodeScalars(a.key, b.key)
            if (byKey != 0) return@sortedWith byKey
            lhs.index.compareTo(rhs.index)
        }.map { it.value }
    }

    internal fun scalars(text: String): IntArray {
        val out = IntArray(text.codePointCount(0, text.length))
        var i = 0
        var k = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            out[k++] = cp
            i += Character.charCount(cp)
        }
        return out
    }

    private fun string(text: IntArray, start: Int, endExclusive: Int): String =
        String(text, start, endExclusive - start)

    private fun singleScalarString(scalar: Int): String = String(intArrayOf(scalar), 0, 1)

    private fun foldArray(text: IntArray): IntArray =
        IntArray(text.size) { idx ->
            val v = text[idx]
            if (v in 0x41..0x5A) v + 0x20 else v
        }

    private fun fold(text: IntArray): List<Int> =
        List(text.size) { idx ->
            val v = text[idx]
            if (v in 0x41..0x5A) v + 0x20 else v
        }

    private fun codePoint(value: Int): String =
        "U+" + value.toString(16).uppercase().padStart(4, '0')

    private fun isBlank(text: IntArray): Boolean = text.all(::isWhitespace)
    private fun isWhitespace(value: Int): Boolean = value in Spec.WHITESPACE_SCALARS
    private fun isControl(value: Int): Boolean = value < 0x20 || value in 0x7F..0x9F
    private fun isKana(value: Int): Boolean = Spec.KANA_RANGES.any { value in it }
    private fun isDigit(value: Int): Boolean = value in 0x30..0x39
    private fun isLowercase(value: Int): Boolean = value in 0x61..0x7A
    private fun isASCIIAlphanumeric(value: Int): Boolean =
        isDigit(value) || isLowercase(value) || value in 0x41..0x5A

    private fun isIdentifierStart(value: Int): Boolean =
        isLowercase(value) || value in 0x41..0x5A || value == 0x5F

    private fun isFullWidthAlphanumeric(value: Int): Boolean =
        value in 0xFF10..0xFF19 || value in 0xFF21..0xFF3A || value in 0xFF41..0xFF5A
}
