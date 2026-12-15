// Decision 1524 (TRILINGUAL-RAIL-GLOSSARY-HYGIENE-CONTRACT): the railway
// words the game shows players in Traditional Chinese (Taiwan), Japanese and
// English for its four real regions (Taiwan, Japan, Hong Kong, Finland) and
// the words they share, and the static rules a player-facing string must
// keep before the App Store 1.0 release: no Simplified Chinese or non-local
// vocabulary in the Taiwanese text, no developer words or unfilled format
// specifiers, matched brackets and clean spacing, the same placeholders in
// all three languages, and a width each UI slot can hold.
//
// Data and checks only: nothing in the game reads it yet, no string in
// `Localizable.xcstrings` changes, and GameCore, saves and golden scenarios
// are untouched. ``TrilingualRailGlossaryValidator`` applies the rules;
// `tools/localization-checks/trilingual_rail_glossary_audit.py --check`
// reads the tables of this file and holds them to the same rules in Python,
// and both compute ``TrilingualRailGlossarySpec/referenceCases`` and compare
// them with the expected findings written beside each case.
//
// Width units: a wide character (CJK ideograph, kana, Hangul, full-width
// form) counts 2, a combining mark or zero-width character 0, anything else
// 1 (``TrilingualRailGlossarySpec/wideRanges``).

/// A language the game's railway text is written in.
public enum AppLanguage: String, CaseIterable, Codable, Hashable, Sendable {
    /// Traditional Chinese as written in Taiwan.
    case zhHant
    case ja
    case en
}

/// Where a railway word belongs. ``universal`` words apply in every region.
public enum RailRegion: String, CaseIterable, Codable, Hashable, Sendable {
    case taiwan
    case japan
    case hongKong
    case finland
    case universal

    /// The prefix every glossary id of this region starts with; universal
    /// ids carry none of the regional prefixes.
    public var idPrefix: String {
        switch self {
        case .taiwan: "tw_"
        case .japan: "jp_"
        case .hongKong: "hk_"
        case .finland: "fi_"
        case .universal: ""
        }
    }
}

/// What kind of railway word an entry is.
public enum GlossaryCategory: String, CaseIterable, Codable, Hashable, Sendable {
    /// Service classes and operators: Tze-Chiang, Shinkansen, East Rail Line, Pendolino.
    case trainService
    /// Track and signalling: signals, turnouts, depots, crossing loops.
    case infrastructure
    /// Running the timetable: delays, turnbacks, rescheduling, extra trains.
    case operations
    /// Tickets and cards: IC cards, commuter passes, limited express tickets.
    case ticketing
    /// What a passenger walks through: gates, footbridges, lifts, waiting rooms.
    case stationFacility
}

/// The places a string is shown, each with the width it can hold before it
/// is cut off.
public enum SlotBudget: String, CaseIterable, Codable, Hashable, Sendable {
    case compactBadge
    case tabLabel
    case hudPill
    case sheetTitle
    case alertBody

    /// The most width units the slot shows on the smallest supported phone.
    public var maxWidthUnits: Int {
        switch self {
        case .compactBadge: 10
        case .tabLabel: 16
        case .hudPill: 24
        case .sheetTitle: 36
        case .alertBody: 240
        }
    }

    /// Only an alert's body may break into several lines.
    public var allowsLineBreaks: Bool { self == .alertBody }
}

public enum HygieneSeverity: String, CaseIterable, Codable, Hashable, Sendable {
    /// Blocks the release.
    case error
    /// Reported; does not block the release.
    case warning
}

/// Every rule a glossary entry, a three-language string or a batch of them
/// is checked against. The order of the cases is the order findings are
/// reported in.
public enum LanguageHygieneRule: String, CaseIterable, Codable, Hashable, Sendable {
    // The glossary itself.
    case malformedEntryId
    case duplicateEntryId
    case emptyCanonicalTerm
    case aliasConflict
    case canonicalHygiene
    case entryWidthOverflow
    case coverageGap
    // A batch of strings.
    case duplicateCopyKey
    // One string in one language.
    case emptyText
    case controlCharacter
    case debugToken
    case simplifiedChinese
    case nonLocalTerm
    case prohibitedAlias
    case untranslatedScript
    case untranslatedKana
    case unbalancedBracket
    case edgeWhitespace
    case doubleSpace
    case halfWidthPunctuation
    case fullWidthAlphanumeric
    case numberUnitSpacing
    case displayWidthOverflow
    case nearWidthBudget
    // The three languages together.
    case placeholderMismatch

    public enum Scope: String, Codable, Hashable, Sendable {
        case catalog
        case batch
        case copy
    }

    /// The rules that warn without blocking the release.
    public static let warningRules: Set<LanguageHygieneRule> = [
        .untranslatedKana, .edgeWhitespace, .doubleSpace, .halfWidthPunctuation,
        .fullWidthAlphanumeric, .numberUnitSpacing, .nearWidthBudget,
    ]

    public var severity: HygieneSeverity {
        Self.warningRules.contains(self) ? .warning : .error
    }

    public var scope: Scope {
        switch self {
        case .malformedEntryId, .duplicateEntryId, .emptyCanonicalTerm, .aliasConflict,
             .canonicalHygiene, .entryWidthOverflow, .coverageGap:
            .catalog
        case .duplicateCopyKey:
            .batch
        default:
            .copy
        }
    }
}

/// The words a language must not use in place of an entry's canonical term:
/// Simplified or Mainland forms, wrong kanji, literal machine translations,
/// abbreviations the operator does not use.
public struct TrilingualAliases: Codable, Hashable, Sendable {
    public let zhHant: [String]
    public let ja: [String]
    public let en: [String]

    public init(zhHant: [String], ja: [String], en: [String]) {
        self.zhHant = zhHant
        self.ja = ja
        self.en = en
    }

    public func aliases(_ language: AppLanguage) -> [String] {
        switch language {
        case .zhHant: zhHant
        case .ja: ja
        case .en: en
        }
    }
}

/// One railway word in the three languages.
public struct GlossaryEntry: Codable, Hashable, Sendable {
    /// Stable snake_case id, prefixed by the region (``RailRegion/idPrefix``).
    public let id: String
    public let region: RailRegion
    public let category: GlossaryCategory
    public let zhHant: String
    public let ja: String
    public let en: String
    public let prohibitedAliases: TrilingualAliases
    /// The widest any of the three terms may be, in width units.
    public let maxDisplayWidthUnits: Int
    public let notes: String

    public init(
        id: String, region: RailRegion, category: GlossaryCategory,
        zhHant: String, ja: String, en: String,
        prohibitedAliases: TrilingualAliases, maxDisplayWidthUnits: Int, notes: String
    ) {
        self.id = id
        self.region = region
        self.category = category
        self.zhHant = zhHant
        self.ja = ja
        self.en = en
        self.prohibitedAliases = prohibitedAliases
        self.maxDisplayWidthUnits = maxDisplayWidthUnits
        self.notes = notes
    }

    public func term(_ language: AppLanguage) -> String {
        switch language {
        case .zhHant: zhHant
        case .ja: ja
        case .en: en
        }
    }

    /// Whether the entry applies to a string of `region`.
    public func applies(to region: RailRegion) -> Bool {
        self.region == .universal || self.region == region
    }
}

/// A Simplified Chinese word and the Taiwanese word to use instead.
public struct SimplifiedTerm: Codable, Hashable, Sendable {
    public let token: String
    public let suggestion: String

    public init(_ token: String, _ suggestion: String) {
        self.token = token
        self.suggestion = suggestion
    }
}

/// A word written in the right script but not used where the text is read:
/// Mainland vocabulary in Taiwanese text, Japanese shinjitai in Chinese,
/// Chinese forms in Japanese. Flagged only in the regions listed.
public struct NonLocalTerm: Codable, Hashable, Sendable {
    public let language: AppLanguage
    public let token: String
    public let suggestion: String
    public let flaggedRegions: [RailRegion]

    public init(_ language: AppLanguage, _ token: String, _ suggestion: String, _ flaggedRegions: [RailRegion]) {
        self.language = language
        self.token = token
        self.suggestion = suggestion
        self.flaggedRegions = flaggedRegions
    }
}

/// A developer word or leftover that must never reach a player. A token of
/// ASCII letters matches as a whole word; ``caseSensitive`` false folds ASCII
/// case.
public struct DebugToken: Codable, Hashable, Sendable {
    public let token: String
    public let caseSensitive: Bool

    public init(_ token: String, caseSensitive: Bool) {
        self.token = token
        self.caseSensitive = caseSensitive
    }
}

/// A string checked against the rules, with the findings it must give, as
/// `rule@language:token` (``HygieneFinding/signature``), in any order.
public struct ReferenceCase: Hashable, Sendable {
    public let bundle: TrilingualCopyBundle
    public let expected: [String]

    public init(bundle: TrilingualCopyBundle, expected: [String]) {
        self.bundle = bundle
        self.expected = expected
    }
}

public enum TrilingualRailGlossarySpec {
    /// The glossary must hold at least this many entries.
    public static let minimumEntryCount = 40

    /// Code points two units wide.
    public static let wideRanges: [ClosedRange<UInt32>] = [
        0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF,
        0x4E00...0x9FFF, 0xA000...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF,
        0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1F64F,
        0x1F900...0x1F9FF, 0x20000...0x2FFFD, 0x30000...0x3FFFD,
    ]

    /// Combining marks and zero-width characters, no units wide. Checked
    /// before ``wideRanges`` (the kana voicing marks lie inside both).
    public static let zeroWidthRanges: [ClosedRange<UInt32>] = [
        0x0300...0x036F, 0x1AB0...0x1AFF, 0x1DC0...0x1DFF, 0x200B...0x200F,
        0x20D0...0x20FF, 0x2060...0x2064, 0x3099...0x309A, 0xFE00...0xFE0F,
        0xFE20...0xFE2F, 0xFEFF...0xFEFF,
    ]

    /// Hiragana, katakana and half-width katakana.
    public static let kanaRanges: [ClosedRange<UInt32>] = [
        0x3041...0x309F, 0x30A0...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F,
    ]

    /// What counts as white space at the ends of a string.
    public static let whitespaceScalars: [UInt32] = [0x20, 0x09, 0x0A, 0x0D, 0xA0, 0x3000]

    /// Opening and closing brackets, in pairs.
    public static let bracketPairs = "()（）[]［］{}「」『』【】《》〈〉"

    /// Half-width punctuation after a wide character, and what Traditional
    /// Chinese writes instead.
    public static let zhHantPunctuationPairs = ",，;；:：!！?？.。"

    /// The same for Japanese, whose comma is the ideographic one.
    public static let jaPunctuationPairs = ",、;；:：!！?？.。"

    /// Simplified characters, each followed by its Traditional form. None of
    /// them is written in correct Taiwanese text (characters shared by both
    /// scripts, such as 台, 后, 里, 干, 准 or 系, are left out on purpose).
    public static let simplifiedCharacterPairs =
        "铁鐵车車换換厢廂发發进進检檢线線号號门門时時间間东東关關区區务務运運转轉" +
        "这這为為们們个個开開闭閉广廣场場楼樓电電无無碍礙证證费費价價买買卖賣单單" +
        "双雙际際机機络絡视視频頻软軟网網讯訊点點让讓说說请請认認读讀轨軌输輸达達" +
        "过過还還远遠连連选選边邊级級统統终終绿綠红紅约約驶駛误誤辆輛动動桥橋驿驛" +
        "签簽员員长長处處设設备備湾灣节節页頁载載预預订訂从從两兩阶階层層气氣报報" +
        "显顯导導总總数數态態览覽观觀宽寬轻輕摆擺驾駕钱錢钟鐘银銀乐樂闸閘栏欄厅廳" +
        "厕廁卫衛补補办辦灯燈护護实實险險紧緊杂雜难難体體历歷尽盡农農乡鄉战戰将將应應该該仅僅灵靈没沒"

    /// Simplified words, longest first where one contains another, with the
    /// Taiwanese word to use.
    public static let simplifiedTerms: [SimplifiedTerm] = [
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
    ]

    /// Words in the right script that are not the local usage.
    public static let nonLocalTerms: [NonLocalTerm] = [
        NonLocalTerm(.zhHant, "地鐵", "捷運", [.taiwan, .universal]),
        NonLocalTerm(.zhHant, "換乘", "轉乘", RailRegion.allCases),
        NonLocalTerm(.zhHant, "站台", "月台", RailRegion.allCases),
        NonLocalTerm(.zhHant, "晚點", "誤點", RailRegion.allCases),
        NonLocalTerm(.zhHant, "動車組", "電聯車", RailRegion.allCases),
        NonLocalTerm(.zhHant, "信號機", "號誌", RailRegion.allCases),
        NonLocalTerm(.zhHant, "道岔", "轉轍器", RailRegion.allCases),
        NonLocalTerm(.zhHant, "擺式", "傾斜式", RailRegion.allCases),
        NonLocalTerm(.zhHant, "檢票", "驗票", RailRegion.allCases),
        NonLocalTerm(.zhHant, "視頻", "影片", RailRegion.allCases),
        NonLocalTerm(.zhHant, "出租車", "計程車", [.taiwan, .universal]),
        NonLocalTerm(.zhHant, "信息", "資訊", [.taiwan, .universal]),
        NonLocalTerm(.zhHant, "軟件", "軟體", [.taiwan, .universal]),
        NonLocalTerm(.zhHant, "網絡", "網路", [.taiwan, .universal]),
        NonLocalTerm(.zhHant, "綫", "線", [.taiwan, .japan, .finland, .universal]),
        NonLocalTerm(.zhHant, "駅", "站", RailRegion.allCases),
        NonLocalTerm(.zhHant, "鉄", "鐵", RailRegion.allCases),
        NonLocalTerm(.ja, "鐵", "鉄", RailRegion.allCases),
        NonLocalTerm(.ja, "驛", "駅", RailRegion.allCases),
        NonLocalTerm(.ja, "轉", "転", RailRegion.allCases),
        NonLocalTerm(.ja, "發", "発", RailRegion.allCases),
        NonLocalTerm(.ja, "換乘", "乗り換え", RailRegion.allCases),
        NonLocalTerm(.ja, "車廂", "車両", RailRegion.allCases),
        NonLocalTerm(.ja, "月台", "ホーム", RailRegion.allCases),
    ]

    /// Developer words and leftovers. Unfilled `%s` and `{0}` are found by
    /// the placeholder parser, not by this list.
    public static let debugTokens: [DebugToken] = [
        DebugToken("TODO", caseSensitive: true),
        DebugToken("FIXME", caseSensitive: true),
        DebugToken("TBD", caseSensitive: true),
        DebugToken("XXX", caseSensitive: true),
        DebugToken("NaN", caseSensitive: true),
        DebugToken("nil", caseSensitive: true),
        DebugToken("null", caseSensitive: true),
        DebugToken("NULL", caseSensitive: true),
        DebugToken("undefined", caseSensitive: true),
        DebugToken("GameCore", caseSensitive: true),
        DebugToken("GamePresentation", caseSensitive: true),
        DebugToken("Optional(", caseSensitive: true),
        DebugToken("(null)", caseSensitive: true),
        DebugToken("<null>", caseSensitive: true),
        DebugToken("${", caseSensitive: true),
        DebugToken("placeholder", caseSensitive: false),
        DebugToken("debug", caseSensitive: false),
        DebugToken("fixture", caseSensitive: false),
        DebugToken("lorem ipsum", caseSensitive: false),
    ]

    public static func entry(id: String) -> GlossaryEntry? {
        entries.first { $0.id == id }
    }

    // MARK: The glossary

    public static let entries: [GlossaryEntry] = [
        // Taiwan
        GlossaryEntry(
            id: "tw_tze_chiang_limited_express", region: .taiwan, category: .trainService,
            zhHant: "自強號", ja: "自強号", en: "Tze-Chiang Limited Express",
            prohibitedAliases: TrilingualAliases(zhHant: ["自强号"], ja: ["自強號"], en: ["Tzu-Chiang Express", "Tzechiang"]),
            maxDisplayWidthUnits: 28,
            notes: "Taiwan Railway's fastest class; its own English name, not a Japanese style limited express."),
        GlossaryEntry(
            id: "tw_chu_kuang_express", region: .taiwan, category: .trainService,
            zhHant: "莒光號", ja: "莒光号", en: "Chu-Kuang Express",
            prohibitedAliases: TrilingualAliases(zhHant: ["莒光号"], ja: ["莒光號"], en: ["Juguang Express"]),
            maxDisplayWidthUnits: 20,
            notes: "Taiwan Railway's loco-hauled express; the operator keeps the Wade-Giles spelling."),
        GlossaryEntry(
            id: "tw_local_train", region: .taiwan, category: .trainService,
            zhHant: "區間車", ja: "区間車", en: "Local Train",
            prohibitedAliases: TrilingualAliases(zhHant: ["区间车"], ja: ["區間車"], en: ["Section Train", "Interval Train"]),
            maxDisplayWidthUnits: 12,
            notes: "Stops at every station."),
        GlossaryEntry(
            id: "tw_fast_local_train", region: .taiwan, category: .trainService,
            zhHant: "區間快車", ja: "区間快速", en: "Fast Local Train",
            prohibitedAliases: TrilingualAliases(zhHant: ["区间快车"], ja: ["區間快車"], en: ["Express Local"]),
            maxDisplayWidthUnits: 16,
            notes: "A local train that skips the smallest stations."),
        GlossaryEntry(
            id: "tw_ordinary_train", region: .taiwan, category: .trainService,
            zhHant: "普快車", ja: "普通快車", en: "Ordinary Train",
            prohibitedAliases: TrilingualAliases(zhHant: ["普快车"], ja: ["普快車"], en: ["Ordinary Express"]),
            maxDisplayWidthUnits: 16,
            notes: "The non-air-conditioned train of the South-Link Line; the operator calls it Ordinary Train."),
        GlossaryEntry(
            id: "tw_thsr", region: .taiwan, category: .trainService,
            zhHant: "台灣高鐵", ja: "台湾高速鉄道", en: "Taiwan High Speed Rail",
            prohibitedAliases: TrilingualAliases(zhHant: ["台湾高铁"], ja: ["台灣高鐵", "台湾新幹線"], en: ["Taiwan Bullet Train"]),
            maxDisplayWidthUnits: 24,
            notes: "The operator's own names; the Japanese press nickname is not used in the game."),
        GlossaryEntry(
            id: "tw_taipei_metro", region: .taiwan, category: .trainService,
            zhHant: "台北捷運", ja: "台北MRT", en: "Taipei Metro",
            prohibitedAliases: TrilingualAliases(zhHant: ["台北地铁", "台北地鐵"], ja: ["台北地下鉄"], en: ["Taipei Subway"]),
            maxDisplayWidthUnits: 12,
            notes: "Taiwan says 捷運, never 地鐵, for its metros."),
        GlossaryEntry(
            id: "tw_transfer_discount", region: .taiwan, category: .ticketing,
            zhHant: "轉乘優惠", ja: "乗り継ぎ割引", en: "Transfer Discount",
            prohibitedAliases: TrilingualAliases(zhHant: ["换乘优惠", "換乘優惠"], ja: ["転乗割引"], en: ["Change Discount"]),
            maxDisplayWidthUnits: 20,
            notes: "Fare taken off when a card changes between metro, bus and rail."),
        GlossaryEntry(
            id: "tw_easycard", region: .taiwan, category: .ticketing,
            zhHant: "悠遊卡", ja: "悠遊カード", en: "EasyCard",
            prohibitedAliases: TrilingualAliases(zhHant: ["悠游卡"], ja: ["イージーカード"], en: ["Easy Card", "Yoyo Card"]),
            maxDisplayWidthUnits: 12,
            notes: "Brand name written as one word in English."),
        GlossaryEntry(
            id: "tw_locomotive_depot", region: .taiwan, category: .infrastructure,
            zhHant: "機務段", ja: "機関区", en: "Locomotive Depot",
            prohibitedAliases: TrilingualAliases(zhHant: ["机务段", "車輛段"], ja: ["機務段"], en: ["Engine Section", "Machine Affairs Section"]),
            maxDisplayWidthUnits: 16,
            notes: "Taiwan Railway's word for the depot that keeps and services locomotives and multiple units."),
        GlossaryEntry(
            id: "tw_single_track_crossing", region: .taiwan, category: .infrastructure,
            zhHant: "單線交會", ja: "単線行き違い", en: "Single-Track Crossing",
            prohibitedAliases: TrilingualAliases(zhHant: ["单线交会", "單線會讓"], ja: ["単線交会"], en: ["Single Line Meeting"]),
            maxDisplayWidthUnits: 24,
            notes: "Two trains passing at a loop of a single-track line, as on the South-Link and Taitung lines."),
        GlossaryEntry(
            id: "tw_double_track_overtaking", region: .taiwan, category: .infrastructure,
            zhHant: "複線待避", ja: "複線待避", en: "Overtaking at Loop",
            prohibitedAliases: TrilingualAliases(zhHant: ["复线待避", "越行"], ja: [], en: ["Avoid Waiting"]),
            maxDisplayWidthUnits: 20,
            notes: "A slower train waits in a station loop of a double-track line while a faster one passes."),
        GlossaryEntry(
            id: "tw_footbridge", region: .taiwan, category: .stationFacility,
            zhHant: "跨站天橋", ja: "跨線橋", en: "Footbridge",
            prohibitedAliases: TrilingualAliases(zhHant: ["跨线桥", "人行天桥"], ja: ["跨站天橋"], en: ["Cross-Station Sky Bridge"]),
            maxDisplayWidthUnits: 12,
            notes: "The bridge over the tracks between platforms."),
        // Japan
        GlossaryEntry(
            id: "jp_shinkansen", region: .japan, category: .trainService,
            zhHant: "新幹線", ja: "新幹線", en: "Shinkansen",
            prohibitedAliases: TrilingualAliases(zhHant: ["新干线", "新幹綫"], ja: ["新干線"], en: ["Bullet Train"]),
            maxDisplayWidthUnits: 12,
            notes: "JR's own English uses Shinkansen."),
        GlossaryEntry(
            id: "jp_limited_express", region: .japan, category: .trainService,
            zhHant: "特急", ja: "特急", en: "Limited Express",
            prohibitedAliases: TrilingualAliases(zhHant: ["特快"], ja: ["特快"], en: ["Ltd. Exp.", "Special Express"]),
            maxDisplayWidthUnits: 16,
            notes: "Needs a limited express ticket on JR; Taiwanese readers know it as 特急."),
        GlossaryEntry(
            id: "jp_rapid", region: .japan, category: .trainService,
            zhHant: "快速", ja: "快速", en: "Rapid",
            prohibitedAliases: TrilingualAliases(zhHant: ["快车"], ja: ["快車"], en: ["Quick Train"]),
            maxDisplayWidthUnits: 8,
            notes: "Skips stations at no extra fare."),
        GlossaryEntry(
            id: "jp_special_rapid", region: .japan, category: .trainService,
            zhHant: "新快速", ja: "新快速", en: "Special Rapid Service",
            prohibitedAliases: TrilingualAliases(zhHant: ["新快车"], ja: ["シン快速"], en: ["New Rapid"]),
            maxDisplayWidthUnits: 24,
            notes: "JR West's Kyoto-Osaka-Kobe service; its English name is Special Rapid Service."),
        GlossaryEntry(
            id: "jp_local", region: .japan, category: .trainService,
            zhHant: "普通列車", ja: "普通", en: "Local",
            prohibitedAliases: TrilingualAliases(zhHant: ["慢车", "慢車"], ja: ["鈍行"], en: ["Slow Train"]),
            maxDisplayWidthUnits: 8,
            notes: "Not 普通車, which on JR is the standard class car beside the Green Car."),
        GlossaryEntry(
            id: "jp_shinkansen_transfer_gate", region: .japan, category: .stationFacility,
            zhHant: "新幹線轉乘閘門", ja: "新幹線乗換改札", en: "Shinkansen Transfer Gate",
            prohibitedAliases: TrilingualAliases(zhHant: ["新幹線轉乘改札"], ja: ["新幹線換乗改札"], en: ["Shinkansen Change Wicket"]),
            maxDisplayWidthUnits: 24,
            notes: "The gate between a conventional line and the Shinkansen inside one station."),
        GlossaryEntry(
            id: "jp_limited_express_ticket", region: .japan, category: .ticketing,
            zhHant: "特急券", ja: "特急券", en: "Limited Express Ticket",
            prohibitedAliases: TrilingualAliases(zhHant: ["特快票"], ja: ["特急票"], en: ["Special Express Ticket"]),
            maxDisplayWidthUnits: 24,
            notes: "Bought on top of the basic fare ticket."),
        GlossaryEntry(
            id: "jp_crossover", region: .japan, category: .infrastructure,
            zhHant: "渡線", ja: "渡り線", en: "Crossover",
            prohibitedAliases: TrilingualAliases(zhHant: ["渡线"], ja: [], en: ["Cross Line"]),
            maxDisplayWidthUnits: 10,
            notes: "A pair of turnouts joining two parallel tracks."),
        GlossaryEntry(
            id: "jp_through_service", region: .japan, category: .operations,
            zhHant: "直通運轉", ja: "直通運転", en: "Through Service",
            prohibitedAliases: TrilingualAliases(zhHant: ["直通运行"], ja: ["直通運轉"], en: ["Direct Run"]),
            maxDisplayWidthUnits: 16,
            notes: "Trains of one operator running on to another's line, as metros onto private railways."),
        GlossaryEntry(
            id: "jp_suica", region: .japan, category: .ticketing,
            zhHant: "Suica", ja: "Suica", en: "Suica",
            prohibitedAliases: TrilingualAliases(zhHant: ["西瓜卡"], ja: ["スイカ"], en: []),
            maxDisplayWidthUnits: 6,
            notes: "Brand name kept in Latin letters in every language."),
        // Hong Kong
        GlossaryEntry(
            id: "hk_mtr", region: .hongKong, category: .trainService,
            zhHant: "港鐵", ja: "MTR", en: "MTR",
            prohibitedAliases: TrilingualAliases(zhHant: ["港铁", "香港捷運"], ja: ["香港地下鉄"], en: ["MRT", "Hong Kong Subway"]),
            maxDisplayWidthUnits: 4,
            notes: "MTR, not MRT; 地鐵 is the old name and is not flagged in Hong Kong."),
        GlossaryEntry(
            id: "hk_east_rail_line", region: .hongKong, category: .trainService,
            zhHant: "東鐵綫", ja: "東鉄線", en: "East Rail Line",
            prohibitedAliases: TrilingualAliases(zhHant: ["东铁线", "東鐵線"], ja: ["東鐵綫"], en: ["KCR East Rail"]),
            maxDisplayWidthUnits: 14,
            notes: "MTR writes its line names with 綫."),
        GlossaryEntry(
            id: "hk_airport_express", region: .hongKong, category: .trainService,
            zhHant: "機場快綫", ja: "エアポート・エクスプレス", en: "Airport Express",
            prohibitedAliases: TrilingualAliases(zhHant: ["机场快线", "機場快線"], ja: ["空港快速"], en: ["AEL"]),
            maxDisplayWidthUnits: 24,
            notes: "AEL is MTR's internal code and is not shown to players."),
        GlossaryEntry(
            id: "hk_interchange_station", region: .hongKong, category: .stationFacility,
            zhHant: "轉車站", ja: "乗換駅", en: "Interchange Station",
            prohibitedAliases: TrilingualAliases(zhHant: ["换乘站", "換乘站", "轉運站"], ja: [], en: ["Change Station"]),
            maxDisplayWidthUnits: 20,
            notes: "MTR's word for a station where lines meet."),
        GlossaryEntry(
            id: "hk_octopus", region: .hongKong, category: .ticketing,
            zhHant: "八達通", ja: "オクトパス", en: "Octopus Card",
            prohibitedAliases: TrilingualAliases(zhHant: ["八达通"], ja: [], en: ["Octopus Pass"]),
            maxDisplayWidthUnits: 12,
            notes: "Hong Kong's stored-value card."),
        GlossaryEntry(
            id: "hk_light_rail", region: .hongKong, category: .trainService,
            zhHant: "輕鐵", ja: "ライトレール", en: "Light Rail",
            prohibitedAliases: TrilingualAliases(zhHant: ["轻铁", "輕軌"], ja: ["軽鉄"], en: ["LRT"]),
            maxDisplayWidthUnits: 12,
            notes: "Hong Kong says 輕鐵; 輕軌 stays correct for Taiwan's light rail."),
        GlossaryEntry(
            id: "hk_platform_screen_door", region: .hongKong, category: .stationFacility,
            zhHant: "月台幕門", ja: "ホームドア", en: "Platform Screen Door",
            prohibitedAliases: TrilingualAliases(zhHant: ["屏蔽门", "月台閘門"], ja: ["スクリーンドア"], en: ["Screen Gate"]),
            maxDisplayWidthUnits: 20,
            notes: "MTR's own Chinese name."),
        // Finland
        GlossaryEntry(
            id: "fi_vr", region: .finland, category: .trainService,
            zhHant: "芬蘭國鐵", ja: "フィンランド鉄道", en: "VR",
            prohibitedAliases: TrilingualAliases(zhHant: ["芬兰国铁"], ja: ["芬蘭国鉄"], en: ["Finnrail"]),
            maxDisplayWidthUnits: 16,
            notes: "The state railway calls itself VR in English."),
        GlossaryEntry(
            id: "fi_intercity", region: .finland, category: .trainService,
            zhHant: "IC 城際列車", ja: "インターシティ", en: "InterCity",
            prohibitedAliases: TrilingualAliases(zhHant: ["城际列车"], ja: ["都市間急行"], en: ["Inter City"]),
            maxDisplayWidthUnits: 14,
            notes: "VR's IC trains, written InterCity as one word."),
        GlossaryEntry(
            id: "fi_pendolino", region: .finland, category: .trainService,
            zhHant: "Pendolino 傾斜式列車", ja: "ペンドリーノ", en: "Pendolino",
            prohibitedAliases: TrilingualAliases(zhHant: ["摆式列车", "擺式列車", "鐘擺列車"], ja: ["ペンドリノ"], en: ["Pendelino"]),
            maxDisplayWidthUnits: 20,
            notes: "VR's Sm3 tilting trains; Taiwan calls tilting trains 傾斜式."),
        GlossaryEntry(
            id: "fi_commuter_train", region: .finland, category: .trainService,
            zhHant: "區域列車", ja: "近郊列車", en: "Commuter Train",
            prohibitedAliases: TrilingualAliases(zhHant: ["区域列车", "市郊列車"], ja: ["區域列車"], en: ["Local Area Train"]),
            maxDisplayWidthUnits: 14,
            notes: "Helsinki's lettered commuter services."),
        GlossaryEntry(
            id: "fi_broad_gauge", region: .finland, category: .infrastructure,
            zhHant: "寬軌", ja: "広軌", en: "Broad Gauge",
            prohibitedAliases: TrilingualAliases(zhHant: ["宽轨"], ja: ["寬軌"], en: ["Wide Gauge"]),
            maxDisplayWidthUnits: 12,
            notes: "Finland's 1,524 mm gauge, wider than Taiwan's 1,067 mm and the Shinkansen's 1,435 mm."),
        GlossaryEntry(
            id: "fi_seat_reservation", region: .finland, category: .ticketing,
            zhHant: "劃位", ja: "座席指定", en: "Seat Reservation",
            prohibitedAliases: TrilingualAliases(zhHant: ["订座"], ja: ["座位予約"], en: ["Chair Reservation"]),
            maxDisplayWidthUnits: 16,
            notes: "Long-distance VR trains sell a seat with every ticket."),
        GlossaryEntry(
            id: "fi_winter_speed_restriction", region: .finland, category: .operations,
            zhHant: "冬季降速", ja: "冬季徐行", en: "Winter Speed Restriction",
            prohibitedAliases: TrilingualAliases(zhHant: ["冬季慢行"], ja: ["冬季減速"], en: ["Winter Slow Driving"]),
            maxDisplayWidthUnits: 24,
            notes: "Lower line speeds in snow and frost."),
        GlossaryEntry(
            id: "fi_platform_shelter", region: .finland, category: .stationFacility,
            zhHant: "月台候車亭", ja: "ホーム待合所", en: "Platform Shelter",
            prohibitedAliases: TrilingualAliases(zhHant: [], ja: [], en: ["Platform Hut"]),
            maxDisplayWidthUnits: 16,
            notes: "The heated glass shelter on an open platform."),
        // Every region
        GlossaryEntry(
            id: "platform", region: .universal, category: .stationFacility,
            zhHant: "月台", ja: "ホーム", en: "Platform",
            prohibitedAliases: TrilingualAliases(zhHant: ["站台"], ja: ["月台", "プラホ"], en: ["Flatform"]),
            maxDisplayWidthUnits: 8,
            notes: "Taiwan and Hong Kong both write 月台."),
        GlossaryEntry(
            id: "ticket_gate", region: .universal, category: .stationFacility,
            zhHant: "驗票閘門", ja: "改札", en: "Ticket Gate",
            prohibitedAliases: TrilingualAliases(zhHant: ["检票口", "檢票口", "剪票口"], ja: ["検票口"], en: ["Wicket Gate", "Check-in Gate"]),
            maxDisplayWidthUnits: 12,
            notes: "The automatic gate a card or ticket opens."),
        GlossaryEntry(
            id: "underpass", region: .universal, category: .stationFacility,
            zhHant: "地下道", ja: "地下通路", en: "Underpass",
            prohibitedAliases: TrilingualAliases(zhHant: [], ja: [], en: ["Under Pass"]),
            maxDisplayWidthUnits: 10,
            notes: "The passage under the tracks between platforms."),
        GlossaryEntry(
            id: "accessible_elevator", region: .universal, category: .stationFacility,
            zhHant: "無障礙電梯", ja: "エレベーター", en: "Accessible Elevator",
            prohibitedAliases: TrilingualAliases(zhHant: ["无障碍电梯", "殘障電梯"], ja: ["無障礙電梯"], en: ["Handicap Elevator"]),
            maxDisplayWidthUnits: 20,
            notes: "Step-free access between street, concourse and platform."),
        GlossaryEntry(
            id: "waiting_room", region: .universal, category: .stationFacility,
            zhHant: "候車室", ja: "待合室", en: "Waiting Room",
            prohibitedAliases: TrilingualAliases(zhHant: ["候车室"], ja: ["候車室"], en: ["Waiting Hall"]),
            maxDisplayWidthUnits: 12,
            notes: "Indoor seats for passengers."),
        GlossaryEntry(
            id: "signal", region: .universal, category: .infrastructure,
            zhHant: "號誌", ja: "信号機", en: "Signal",
            prohibitedAliases: TrilingualAliases(zhHant: ["信号机", "信號機"], ja: ["號誌", "信号灯"], en: ["Signal Machine"]),
            maxDisplayWidthUnits: 6,
            notes: "Taiwan says 號誌 for a railway signal."),
        GlossaryEntry(
            id: "track_number", region: .universal, category: .infrastructure,
            zhHant: "股道", ja: "番線", en: "Track",
            prohibitedAliases: TrilingualAliases(zhHant: ["轨道号"], ja: ["股道"], en: ["Stock Road"]),
            maxDisplayWidthUnits: 6,
            notes: "A numbered track at a station."),
        GlossaryEntry(
            id: "turnout", region: .universal, category: .infrastructure,
            zhHant: "轉轍器", ja: "分岐器", en: "Turnout",
            prohibitedAliases: TrilingualAliases(zhHant: ["转辙器", "道岔"], ja: ["轉轍器"], en: ["Rail Fork"]),
            maxDisplayWidthUnits: 8,
            notes: "Points; 道岔 is the Mainland word."),
        GlossaryEntry(
            id: "level_crossing", region: .universal, category: .infrastructure,
            zhHant: "平交道", ja: "踏切", en: "Level Crossing",
            prohibitedAliases: TrilingualAliases(zhHant: ["鐵路道口"], ja: ["平交道"], en: ["Flat Crossing"]),
            maxDisplayWidthUnits: 14,
            notes: "A road crossing the railway at grade."),
        GlossaryEntry(
            id: "extra_train", region: .universal, category: .operations,
            zhHant: "加開列車", ja: "臨時列車", en: "Extra Train",
            prohibitedAliases: TrilingualAliases(zhHant: ["加开列车"], ja: ["加開列車"], en: ["Added Train"]),
            maxDisplayWidthUnits: 12,
            notes: "A train run on top of the timetable for holidays or events."),
        GlossaryEntry(
            id: "off_peak_reduction", region: .universal, category: .operations,
            zhHant: "離峰減班", ja: "オフピーク減便", en: "Off-Peak Service Reduction",
            prohibitedAliases: TrilingualAliases(zhHant: ["离峰减班", "平峰減班"], ja: ["離峰減班"], en: ["Off-Peak Reduction Class"]),
            maxDisplayWidthUnits: 28,
            notes: "Fewer trains outside the rush hours."),
        GlossaryEntry(
            id: "partial_suspension", region: .universal, category: .operations,
            zhHant: "區間停駛", ja: "区間運休", en: "Partial Suspension",
            prohibitedAliases: TrilingualAliases(zhHant: ["区间停驶", "區間停運"], ja: ["區間停駛"], en: ["Section Stop Driving"]),
            maxDisplayWidthUnits: 20,
            notes: "No trains over part of a line."),
        GlossaryEntry(
            id: "traffic_rescheduling", region: .universal, category: .operations,
            zhHant: "運轉整理", ja: "運転整理", en: "Traffic Rescheduling",
            prohibitedAliases: TrilingualAliases(zhHant: ["运转整理", "運行調整"], ja: ["運轉整理"], en: ["Operation Arrangement"]),
            maxDisplayWidthUnits: 20,
            notes: "Changing the running order after a disruption; both Taiwan Railway and JR use the word."),
        GlossaryEntry(
            id: "turnback", region: .universal, category: .operations,
            zhHant: "折返", ja: "折り返し", en: "Turnback",
            prohibitedAliases: TrilingualAliases(zhHant: ["掉頭"], ja: ["反転"], en: ["Fold Back"]),
            maxDisplayWidthUnits: 8,
            notes: "A train reversing to run back the way it came."),
        GlossaryEntry(
            id: "delay", region: .universal, category: .operations,
            zhHant: "誤點", ja: "遅延", en: "Delay",
            prohibitedAliases: TrilingualAliases(zhHant: ["误点", "晚點"], ja: ["誤点"], en: ["Late Point"]),
            maxDisplayWidthUnits: 6,
            notes: "Taiwan says 誤點; 晚點 is the Mainland word."),
        GlossaryEntry(
            id: "transfer", region: .universal, category: .ticketing,
            zhHant: "轉乘", ja: "乗り換え", en: "Transfer",
            prohibitedAliases: TrilingualAliases(zhHant: ["换乘", "換乘", "转乘"], ja: ["換乗", "転乗"], en: ["Change-over"]),
            maxDisplayWidthUnits: 8,
            notes: "Changing trains on one ticket."),
        GlossaryEntry(
            id: "commuter_pass", region: .universal, category: .ticketing,
            zhHant: "定期票", ja: "定期券", en: "Commuter Pass",
            prohibitedAliases: TrilingualAliases(zhHant: [], ja: ["定期票"], en: ["Regular Ticket"]),
            maxDisplayWidthUnits: 14,
            notes: "A pass for one route over a month or more."),
        GlossaryEntry(
            id: "through_transfer", region: .universal, category: .ticketing,
            zhHant: "直通轉乘", ja: "乗り継ぎ", en: "Through Transfer",
            prohibitedAliases: TrilingualAliases(zhHant: ["直通换乘"], ja: ["直通転乗"], en: ["Direct Through Change"]),
            maxDisplayWidthUnits: 16,
            notes: "Changing between two operators on one through ticket."),
        GlossaryEntry(
            id: "fare_adjustment", region: .universal, category: .ticketing,
            zhHant: "補票", ja: "精算", en: "Fare Adjustment",
            prohibitedAliases: TrilingualAliases(zhHant: ["补票"], ja: ["補票"], en: ["Make-up Ticket"]),
            maxDisplayWidthUnits: 16,
            notes: "Paying the rest of a fare at the gate or on the train."),
        GlossaryEntry(
            id: "ic_transit_card", region: .universal, category: .ticketing,
            zhHant: "IC 交通卡", ja: "交通系ICカード", en: "IC Transit Card",
            prohibitedAliases: TrilingualAliases(zhHant: ["公交卡"], ja: ["IC交通カード"], en: ["IC Traffic Card"]),
            maxDisplayWidthUnits: 16,
            notes: "Any stored-value contactless card."),
        GlossaryEntry(
            id: "ticket_machine", region: .universal, category: .stationFacility,
            zhHant: "售票機", ja: "券売機", en: "Ticket Machine",
            prohibitedAliases: TrilingualAliases(zhHant: ["售票机"], ja: ["售票機"], en: ["Ticket Vending Box"]),
            maxDisplayWidthUnits: 14,
            notes: "Sells tickets and tops up cards."),
    ]

    // MARK: Reference cases

    /// Strings both the Swift tests and the Python audit check, with the
    /// findings each must give. Together they reach every rule of the
    /// ``LanguageHygieneRule/Scope/copy`` scope.
    public static let referenceCases: [ReferenceCase] = [
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "tw.arrival.title", region: .taiwan, slot: .sheetTitle,
                zhHant: "自強號 %@ 即將進站", ja: "自強号 %@ まもなく到着", en: "Tze-Chiang %@ arriving"),
            expected: []),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "tw.transfer.hint", region: .taiwan, slot: .alertBody,
                zhHant: "在台北车站换乘地鐵", ja: "台北駅で台北MRTに乗り換え", en: "Transfer to the Taipei Metro at Taipei Station"),
            expected: ["simplifiedChinese@zhHant:换乘", "simplifiedChinese@zhHant:车站", "nonLocalTerm@zhHant:地鐵"]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "hk.east.rail.board", region: .hongKong, slot: .sheetTitle,
                zhHant: "港鐵（舊稱地鐵）東鐵線往羅湖", ja: "MTR東鉄線 羅湖行き", en: "MRT East Rail Line to Lo Wu"),
            expected: ["prohibitedAlias@zhHant:東鐵線", "prohibitedAlias@en:MRT"]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "jp.limited.express.tab", region: .japan, slot: .tabLabel,
                zhHant: "特快", ja: "特急", en: "Ltd. Exp."),
            expected: ["prohibitedAlias@zhHant:特快", "prohibitedAlias@en:Ltd. Exp."]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "fi.pendolino.badge", region: .finland, slot: .compactBadge,
                zhHant: "擺式列車", ja: "ペンドリーノ", en: "Pendolino"),
            expected: ["nonLocalTerm@zhHant:擺式", "displayWidthOverflow@ja:12/10"]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "delay.minutes", region: .universal, slot: .alertBody,
                zhHant: "{station} 誤點 %lld 分鐘", ja: "{station}で%d分遅延", en: "Delayed %lld min at {stop}"),
            expected: [
                "placeholderMismatch@ja:%lld", "placeholderMismatch@ja:%d",
                "placeholderMismatch@en:{station}", "placeholderMismatch@en:{stop}",
            ]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "stops.remaining", region: .universal, slot: .hudPill,
                zhHant: "%@ 剩 %lld 站", ja: "%@まであと%lld駅", en: "%lld stops to %@"),
            expected: ["placeholderMismatch@en:%lld %@"]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "stops.remaining.positional", region: .universal, slot: .hudPill,
                zhHant: "%1$@ 剩 %2$lld 站", ja: "%1$@まであと%2$lld駅", en: "%2$lld stops to %1$@"),
            expected: []),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "tw.debug.leak", region: .taiwan, slot: .hudPill,
                zhHant: "TODO 補上站名", ja: "{0}番線", en: "Platform NaN"),
            expected: ["debugToken@zhHant:TODO", "debugToken@ja:{0}", "debugToken@en:NaN"]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "tw.platform.title", region: .taiwan, slot: .sheetTitle,
                zhHant: "月台（第 2 月台)", ja: "ホーム  2番線 ", en: " Platform (2"),
            expected: [
                "unbalancedBracket@zhHant:)", "doubleSpace@ja:  ", "edgeWhitespace@ja: ",
                "edgeWhitespace@en: ", "unbalancedBracket@en:(",
            ]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "jp.arrival.alert", region: .japan, slot: .alertBody,
                zhHant: "列車已抵達東京,請下車!", ja: "５分後に発車します。次は 2 番線", en: "Arriving at Tokyo."),
            expected: [
                "halfWidthPunctuation@zhHant:,", "halfWidthPunctuation@zhHant:!",
                "fullWidthAlphanumeric@ja:５", "numberUnitSpacing@ja:2 番",
            ]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "next.station", region: .universal, slot: .sheetTitle,
                zhHant: "第 3 のりば", ja: "次は板橋", en: "Next: 板橋"),
            expected: ["untranslatedKana@zhHant:のりば", "untranslatedScript@en:板橋"]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "waiting.room.tab", region: .universal, slot: .tabLabel,
                zhHant: "候車室", ja: "   ", en: ""),
            expected: ["emptyText@ja:", "emptyText@en:"]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "fast.local.tab", region: .universal, slot: .tabLabel,
                zhHant: "區間快車時刻", ja: "区間快速の時刻", en: "Fast Local Times"),
            expected: ["nearWidthBudget@en:16/16"]),
        ReferenceCase(
            bundle: TrilingualCopyBundle(
                key: "platform.pill", region: .universal, slot: .hudPill,
                zhHant: "第一\u{0007}月台", ja: "1番線\nホーム", en: "Platform 1"),
            expected: ["controlCharacter@zhHant:U+0007", "controlCharacter@ja:U+000A"]),
    ]
}
