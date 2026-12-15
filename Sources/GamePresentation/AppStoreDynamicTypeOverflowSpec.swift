import Foundation

// Decision 1561: the App Store 1.0 Dynamic Type text expansion and narrow
// window line budget contract. Every Dynamic Type size Apple offers, from
// extra small to accessibility 5 (twelve sizes), is laid out on four
// extreme window widths in Traditional Chinese, Japanese and English, with
// a deterministic greedy line breaker (CJK may break between characters,
// Latin only at spaces), and each control must keep its text within the
// lines its container allows, either side by side, wrapped, or stacked.
//
// All numbers are whole: widths of the window and its parts in milli-points
// (1 pt = 1,000 mpt), glyph widths in thousandths of an em
// (`emMillipoints`), text widths in micro-points (em thousandths times
// milli-points, so no rounding happens until the result is reported), and
// ratios in permille. The Python audit
// (`tools/ui-checks/appstore_dynamic_type_overflow_audit.py`) reads this
// file and recomputes every result character for character. The engine is
// `AppStoreDynamicTypeOverflowEngine`.
//
// Decision 1513 checks seven sizes (large to accessibility 3) with an
// average glyph width per script and short-label fallbacks; this contract
// covers all twelve sizes, splits Latin glyphs into narrow, lower, upper,
// digit and wide classes, breaks lines word by word and character by
// character, and reports line counts, container heights and a risk ratio.

/// Where a number of this contract comes from.
public enum DynamicTypeOverflowProvenance: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// A published Apple Human Interface Guidelines value.
    case publicStandard
    /// Follows from arithmetic alone.
    case exactMath
    /// The game's own choice; listed by `--pending` until measured on devices.
    case gameDefault
}

/// One number of the contract, with where it comes from.
public struct DynamicTypeOverflowConstant: Sendable, Equatable, Hashable, Codable {
    public let key: String
    public let value: Int
    public let provenance: DynamicTypeOverflowProvenance
    public let note: String

    public init(key: String, value: Int, provenance: DynamicTypeOverflowProvenance, note: String) {
        self.key = key
        self.value = value
        self.provenance = provenance
        self.note = note
    }
}

/// The twelve Dynamic Type sizes, smallest first.
public enum DynamicTypeOverflowSize: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case extraSmall
    case small
    case medium
    case large
    case extraLarge
    case extraExtraLarge
    case extraExtraExtraLarge
    case accessibility1
    case accessibility2
    case accessibility3
    case accessibility4
    case accessibility5

    /// The key of this size's scale in `AppStoreDynamicTypeOverflowRegistry.constants`.
    public var constantKey: String { "dynamicType.\(rawValue)" }

    /// The text size against the default (large) size, in permille.
    public var scalePermille: Int { AppStoreDynamicTypeOverflowRegistry.value(constantKey) }
}

/// The four extreme window widths the release is checked on.
public enum DynamicTypeOverflowViewport: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// iPhone SE, 375 pt.
    case iphoneSE375
    /// iPhone Pro, 393 pt.
    case iphonePro393
    /// iPad mini in portrait, 744 pt.
    case ipadMini744
    /// An iPad one-third split or Slide Over, 320 pt: the narrowest.
    case splitThird320

    public var constantKey: String { "viewport.\(rawValue)" }

    /// The window's width, in whole points.
    public var widthPt: Int { AppStoreDynamicTypeOverflowRegistry.value(constantKey) }
}

/// The three display languages.
public enum DynamicTypeOverflowLanguage: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case zhHant = "zh-Hant"
    case ja
    case en
}

/// The three container kinds and the lines each allows.
public enum DynamicTypeOverflowContainerKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// A HUD or toolbar button label, or a figure that must stay on one line.
    case hudButtonLabel
    /// A train service row, station title row or settings row.
    case trainServiceRow
    /// A line acquisition (purchase) card.
    case acquisitionCard

    public var constantKey: String { "container.\(rawValue).maxLines" }

    /// The most lines a text may take in this container.
    public var maxLines: Int { AppStoreDynamicTypeOverflowRegistry.value(constantKey) }
}

/// What happens to a text in its container, tried in this order.
public enum DynamicTypeOverflowDisposition: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Side by side, on one line.
    case fitsSingleLine
    /// Side by side, wrapped within the container's line budget.
    case wrapWithinBudget
    /// The row's parts are stacked vertically and the text fits the budget there.
    case switchToVerticalStack
    /// Nothing fits: the text would be cut off, so it must be shortened.
    case overflowTruncationViolation
}

/// A high-risk control: its geometry in whole points (scaled with the text
/// where `accessoryScales` says so).
public struct DynamicTypeOverflowComponent: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let title: String
    public let kind: DynamicTypeOverflowContainerKind
    /// The row's share of the window width, in permille.
    public let widthPermille: Int
    /// The safe margin on each side of the row.
    public let horizontalInsetPt: Int
    /// Equal items side by side (toolbar buttons); 1 for a single text.
    public let itemsPerRow: Int
    public let itemGapPt: Int
    /// The text's inner padding on each side.
    public let itemPaddingPt: Int
    /// A badge before the text (a route number), 0 when none.
    public let leadingAccessoryPt: Int
    /// A control after the text (a fare button, a switch), 0 when none.
    public let trailingAccessoryPt: Int
    /// Whether the accessories grow with Dynamic Type.
    public let accessoryScales: Bool
    /// The text style's size at the default (large) size.
    public let basePt: Int
    /// Whether the row may stack its parts vertically.
    public let stackable: Bool

    public init(
        id: String, title: String, kind: DynamicTypeOverflowContainerKind, widthPermille: Int,
        horizontalInsetPt: Int, itemsPerRow: Int, itemGapPt: Int, itemPaddingPt: Int,
        leadingAccessoryPt: Int, trailingAccessoryPt: Int, accessoryScales: Bool, basePt: Int, stackable: Bool
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.widthPermille = widthPermille
        self.horizontalInsetPt = horizontalInsetPt
        self.itemsPerRow = itemsPerRow
        self.itemGapPt = itemGapPt
        self.itemPaddingPt = itemPaddingPt
        self.leadingAccessoryPt = leadingAccessoryPt
        self.trailingAccessoryPt = trailingAccessoryPt
        self.accessoryScales = accessoryScales
        self.basePt = basePt
        self.stackable = stackable
    }

    /// The key of this component's geometry in the pending list.
    public var geometryKey: String { "component.\(id).geometry" }
}

/// A real interface string in three languages, placed in one component.
public struct DynamicTypeOverflowTerm: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let componentID: String
    public let zhHant: String
    public let ja: String
    public let en: String

    public init(id: String, componentID: String, zhHant: String, ja: String, en: String) {
        self.id = id
        self.componentID = componentID
        self.zhHant = zhHant
        self.ja = ja
        self.en = en
    }

    public func text(_ language: DynamicTypeOverflowLanguage) -> String {
        switch language {
        case .zhHant: zhHant
        case .ja: ja
        case .en: en
        }
    }
}

/// A real-use situation: one component, window and size, three texts, and
/// what must happen to each.
public struct DynamicTypeOverflowScenario: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let title: String
    public let componentID: String
    public let viewport: DynamicTypeOverflowViewport
    public let size: DynamicTypeOverflowSize
    public let zhHant: String
    public let ja: String
    public let en: String
    public let expectedZhHant: DynamicTypeOverflowDisposition
    public let expectedJa: DynamicTypeOverflowDisposition
    public let expectedEn: DynamicTypeOverflowDisposition

    public init(
        id: String, title: String, componentID: String, viewport: DynamicTypeOverflowViewport,
        size: DynamicTypeOverflowSize, zhHant: String, ja: String, en: String,
        expectedZhHant: DynamicTypeOverflowDisposition, expectedJa: DynamicTypeOverflowDisposition,
        expectedEn: DynamicTypeOverflowDisposition
    ) {
        self.id = id
        self.title = title
        self.componentID = componentID
        self.viewport = viewport
        self.size = size
        self.zhHant = zhHant
        self.ja = ja
        self.en = en
        self.expectedZhHant = expectedZhHant
        self.expectedJa = expectedJa
        self.expectedEn = expectedEn
    }
}

/// What a standard audit case lays out.
public enum DynamicTypeOverflowCaseInput: Sendable, Equatable, Hashable, Codable {
    /// A registry term in one language, window and size.
    case term(id: String, language: DynamicTypeOverflowLanguage, viewport: DynamicTypeOverflowViewport, size: DynamicTypeOverflowSize)
    /// Any text in a component, with the window width and line budget given
    /// directly, so that invalid input can be rejected.
    case custom(componentID: String, text: String, viewportPt: Int, size: DynamicTypeOverflowSize, maxLines: Int)
}

/// A standard audit case and its expected result, compared verbatim.
public struct DynamicTypeOverflowAuditCase: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let title: String
    public let input: DynamicTypeOverflowCaseInput
    public let expected: String

    public init(id: String, title: String, input: DynamicTypeOverflowCaseInput, expected: String) {
        self.id = id
        self.title = title
        self.input = input
        self.expected = expected
    }
}

/// A number still to be measured on devices.
public struct DynamicTypeOverflowPendingAssumption: Sendable, Equatable, Hashable, Codable {
    public let key: String
    public let note: String

    public init(key: String, note: String) {
        self.key = key
        self.note = note
    }
}

public enum AppStoreDynamicTypeOverflowRegistry {
    // MARK: Constants (the Python audit reads these lines)

    public static let constants: [DynamicTypeOverflowConstant] = [
        DynamicTypeOverflowConstant(key: "dynamicType.extraSmall", value: 820, provenance: .gameDefault, note: "HIG body 14 / 17 pt, about 0.824"),
        DynamicTypeOverflowConstant(key: "dynamicType.small", value: 880, provenance: .gameDefault, note: "HIG body 15 / 17 pt, about 0.882"),
        DynamicTypeOverflowConstant(key: "dynamicType.medium", value: 940, provenance: .gameDefault, note: "HIG body 16 / 17 pt, about 0.941"),
        DynamicTypeOverflowConstant(key: "dynamicType.large", value: 1000, provenance: .publicStandard, note: "the iOS default size"),
        DynamicTypeOverflowConstant(key: "dynamicType.extraLarge", value: 1120, provenance: .gameDefault, note: "HIG body 19 / 17 pt, about 1.118"),
        DynamicTypeOverflowConstant(key: "dynamicType.extraExtraLarge", value: 1240, provenance: .gameDefault, note: "HIG body 21 / 17 pt, about 1.235"),
        DynamicTypeOverflowConstant(key: "dynamicType.extraExtraExtraLarge", value: 1350, provenance: .gameDefault, note: "HIG body 23 / 17 pt, about 1.353"),
        DynamicTypeOverflowConstant(key: "dynamicType.accessibility1", value: 1650, provenance: .gameDefault, note: "HIG body 28 / 17 pt, about 1.647"),
        DynamicTypeOverflowConstant(key: "dynamicType.accessibility2", value: 1940, provenance: .gameDefault, note: "HIG body 33 / 17 pt, about 1.941"),
        DynamicTypeOverflowConstant(key: "dynamicType.accessibility3", value: 2350, provenance: .gameDefault, note: "HIG body 40 / 17 pt, about 2.353"),
        DynamicTypeOverflowConstant(key: "dynamicType.accessibility4", value: 2760, provenance: .gameDefault, note: "HIG body 47 / 17 pt, about 2.765"),
        DynamicTypeOverflowConstant(key: "dynamicType.accessibility5", value: 3100, provenance: .gameDefault, note: "HIG body 53 / 17 pt, about 3.118, kept at 3.10"),
        DynamicTypeOverflowConstant(key: "viewport.iphoneSE375", value: 375, provenance: .gameDefault, note: "iPhone SE width chosen as the narrow phone"),
        DynamicTypeOverflowConstant(key: "viewport.iphonePro393", value: 393, provenance: .gameDefault, note: "iPhone Pro width chosen as the common phone"),
        DynamicTypeOverflowConstant(key: "viewport.ipadMini744", value: 744, provenance: .gameDefault, note: "iPad mini portrait width chosen as the small tablet"),
        DynamicTypeOverflowConstant(key: "viewport.splitThird320", value: 320, provenance: .gameDefault, note: "one-third split and Slide Over width, the narrowest window"),
        DynamicTypeOverflowConstant(key: "container.hudButtonLabel.maxLines", value: 1, provenance: .gameDefault, note: "a HUD button label or a figure stays on one line"),
        DynamicTypeOverflowConstant(key: "container.trainServiceRow.maxLines", value: 2, provenance: .gameDefault, note: "a service, station or settings row takes at most two lines"),
        DynamicTypeOverflowConstant(key: "container.acquisitionCard.maxLines", value: 3, provenance: .gameDefault, note: "a purchase card title takes at most three lines"),
        DynamicTypeOverflowConstant(key: "width.cjkFullWidth", value: 1000, provenance: .gameDefault, note: "Han, kana, Hangul and full-width marks, 1 em"),
        DynamicTypeOverflowConstant(key: "width.latinWide", value: 900, provenance: .gameDefault, note: "m, w, M, W, @ and percent"),
        DynamicTypeOverflowConstant(key: "width.latinUpper", value: 680, provenance: .gameDefault, note: "other capital letters"),
        DynamicTypeOverflowConstant(key: "width.digit", value: 600, provenance: .gameDefault, note: "digits other than 1, tabular"),
        DynamicTypeOverflowConstant(key: "width.latinLower", value: 560, provenance: .gameDefault, note: "other small letters"),
        DynamicTypeOverflowConstant(key: "width.latinNarrow", value: 300, provenance: .gameDefault, note: "i, j, l, I, 1 and narrow marks such as the full stop, comma and colon"),
        DynamicTypeOverflowConstant(key: "width.space", value: 300, provenance: .gameDefault, note: "the ASCII space"),
        DynamicTypeOverflowConstant(key: "width.other", value: 600, provenance: .gameDefault, note: "any other glyph (hyphen, ampersand, slash)"),
        DynamicTypeOverflowConstant(key: "metrics.lineHeightPermille", value: 1200, provenance: .gameDefault, note: "line height 1.2 times the font size"),
        DynamicTypeOverflowConstant(key: "metrics.verticalPaddingPt", value: 8, provenance: .gameDefault, note: "padding above and below a text block"),
        DynamicTypeOverflowConstant(key: "layout.forceStackFromPermille", value: 1940, provenance: .gameDefault, note: "from accessibility 2 a stackable row always stacks"),
        DynamicTypeOverflowConstant(key: "math.milliPerPoint", value: 1000, provenance: .exactMath, note: "geometry in milli-points"),
        DynamicTypeOverflowConstant(key: "math.microPerMilli", value: 1000, provenance: .exactMath, note: "text widths in micro-points, em thousandths times milli-points"),
        DynamicTypeOverflowConstant(key: "math.riskCapPermille", value: 9999, provenance: .exactMath, note: "the risk ratio when there is no room at all"),
        DynamicTypeOverflowConstant(key: "math.matrixDigestBits", value: 64, provenance: .exactMath, note: "FNV-1a 64 over the whole matrix"),
    ]

    /// Unicode scalars measured as full-width CJK (1 em) and breakable between
    /// any two of them: Hangul Jamo, CJK radicals and marks, kana, Bopomofo,
    /// Han (extension A and the unified block), Hangul syllables,
    /// compatibility ideographs and full-width forms.
    public static let cjkScalarRanges: [ClosedRange<UInt32>] = [0x1100...0x11FF, 0x2E80...0x303F, 0x3040...0x30FF, 0x3100...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFF01...0xFF60, 0xFFE0...0xFFE6]

    /// Small kana, the prolonged sound mark and closing marks may not start a
    /// line (a short kinsoku rule): each sticks to the glyph before it.
    public static let noBreakBeforeScalars = "、。，．）」』】！？：；ー・ぁぃぅぇぉっゃゅょァィゥェォッャュョ"

    /// Latin glyphs of the narrow and wide classes; digit, capital and small
    /// letter classes follow from ASCII.
    public static let latinNarrowScalars = "ijlI1.,:;!'|"
    public static let latinWideScalars = "mwMW@%"

    // MARK: Components (the Python audit reads these lines)

    public static let components: [DynamicTypeOverflowComponent] = [
        DynamicTypeOverflowComponent(id: "buildToolbarCapsule", title: "底部建置工具列膠囊", kind: .hudButtonLabel, widthPermille: 1000, horizontalInsetPt: 16, itemsPerRow: 4, itemGapPt: 8, itemPaddingPt: 4, leadingAccessoryPt: 0, trailingAccessoryPt: 0, accessoryScales: false, basePt: 11, stackable: true),
        DynamicTypeOverflowComponent(id: "routePurchaseCardTitle", title: "路線購買確認卡標題", kind: .acquisitionCard, widthPermille: 1000, horizontalInsetPt: 16, itemsPerRow: 1, itemGapPt: 0, itemPaddingPt: 12, leadingAccessoryPt: 0, trailingAccessoryPt: 0, accessoryScales: false, basePt: 17, stackable: false),
        DynamicTypeOverflowComponent(id: "stationBilingualTitleRow", title: "車站雙語標題列（路線編號＋站名＋票價按鈕）", kind: .trainServiceRow, widthPermille: 1000, horizontalInsetPt: 16, itemsPerRow: 1, itemGapPt: 8, itemPaddingPt: 4, leadingAccessoryPt: 28, trailingAccessoryPt: 64, accessoryScales: true, basePt: 17, stackable: true),
        DynamicTypeOverflowComponent(id: "trainServiceRow", title: "車次列（時刻＋車種＋往何處＋月台）", kind: .trainServiceRow, widthPermille: 1000, horizontalInsetPt: 16, itemsPerRow: 1, itemGapPt: 8, itemPaddingPt: 4, leadingAccessoryPt: 0, trailingAccessoryPt: 32, accessoryScales: true, basePt: 15, stackable: true),
        DynamicTypeOverflowComponent(id: "settingsToggleRow", title: "設定頁切換開關列", kind: .trainServiceRow, widthPermille: 1000, horizontalInsetPt: 16, itemsPerRow: 1, itemGapPt: 12, itemPaddingPt: 0, leadingAccessoryPt: 0, trailingAccessoryPt: 51, accessoryScales: false, basePt: 17, stackable: true),
        DynamicTypeOverflowComponent(id: "fareAmountColumn", title: "價目金額欄（雙欄並排）", kind: .hudButtonLabel, widthPermille: 1000, horizontalInsetPt: 16, itemsPerRow: 2, itemGapPt: 8, itemPaddingPt: 4, leadingAccessoryPt: 0, trailingAccessoryPt: 0, accessoryScales: false, basePt: 15, stackable: true),
    ]

    // MARK: Terms (the Python audit reads these lines)

    public static let terms: [DynamicTypeOverflowTerm] = [
        DynamicTypeOverflowTerm(id: "T01-toolbar-build", componentID: "buildToolbarCapsule", zhHant: "建造", ja: "建設", en: "Build"),
        DynamicTypeOverflowTerm(id: "T02-toolbar-timetable", componentID: "buildToolbarCapsule", zhHant: "時刻表", ja: "時刻表", en: "Timetable"),
        DynamicTypeOverflowTerm(id: "T03-toolbar-finance", componentID: "buildToolbarCapsule", zhHant: "財務", ja: "財務", en: "Finance"),
        DynamicTypeOverflowTerm(id: "T04-card-buy-line", componentID: "routePurchaseCardTitle", zhHant: "購買淡水信義線", ja: "淡水信義線を購入", en: "Buy the Tamsui Line"),
        DynamicTypeOverflowTerm(id: "T05-station-kansai-airport", componentID: "stationBilingualTitleRow", zhHant: "關西國際機場", ja: "関西国際空港", en: "Kansai Airport"),
        DynamicTypeOverflowTerm(id: "T06-station-ujiyamada", componentID: "stationBilingualTitleRow", zhHant: "宇治山田", ja: "宇治山田", en: "Ujiyamada"),
        DynamicTypeOverflowTerm(id: "T07-service-keelung", componentID: "trainServiceRow", zhHant: "08:12 區間快 往基隆", ja: "08:12 区間快速 基隆行き", en: "08:12 Local to Keelung"),
        DynamicTypeOverflowTerm(id: "T08-settings-motion", componentID: "settingsToggleRow", zhHant: "減少地圖動態", ja: "地図の動きを減らす", en: "Reduce motion"),
        DynamicTypeOverflowTerm(id: "T09-settings-bilingual", componentID: "settingsToggleRow", zhHant: "雙語站名", ja: "二言語の駅名", en: "Bilingual names"),
        DynamicTypeOverflowTerm(id: "T10-fare-amount", componentID: "fareAmountColumn", zhHant: "票價 1,280", ja: "運賃 1,280", en: "Fare 1,280"),
    ]

    // MARK: Scenarios (the Python audit reads these lines)

    public static let standardScenarios: [DynamicTypeOverflowScenario] = [
        DynamicTypeOverflowScenario(id: "S01-se-large-toolbar", title: "iPhone SE 375 pt 預設字級，工具列「建造」三語單行", componentID: "buildToolbarCapsule", viewport: .iphoneSE375, size: .large, zhHant: "建造", ja: "建設", en: "Build", expectedZhHant: .fitsSingleLine, expectedJa: .fitsSingleLine, expectedEn: .fitsSingleLine),
        DynamicTypeOverflowScenario(id: "S02-ja-kansai-airport-ax3", title: "日文長站名「関西国際空港」在 iPhone SE、AX3 轉垂直堆疊", componentID: "stationBilingualTitleRow", viewport: .iphoneSE375, size: .accessibility3, zhHant: "關西國際機場", ja: "関西国際空港", en: "Kansai Airport", expectedZhHant: .switchToVerticalStack, expectedJa: .switchToVerticalStack, expectedEn: .switchToVerticalStack),
        DynamicTypeOverflowScenario(id: "S03-split320-purchasing-building", title: "英文「Purchasing & Building」在 320 pt 分割視窗超出單行膠囊", componentID: "buildToolbarCapsule", viewport: .splitThird320, size: .large, zhHant: "購買與建造", ja: "購入と建設", en: "Purchasing & Building", expectedZhHant: .fitsSingleLine, expectedJa: .fitsSingleLine, expectedEn: .switchToVerticalStack),
        DynamicTypeOverflowScenario(id: "S04-split320-service-ax5", title: "AX5 超大字體下 320 pt 車次列三語展開", componentID: "trainServiceRow", viewport: .splitThird320, size: .accessibility5, zhHant: "08:12 區間快 往基隆", ja: "08:12 区間快速 基隆行き", en: "08:12 Local to Keelung", expectedZhHant: .switchToVerticalStack, expectedJa: .switchToVerticalStack, expectedEn: .switchToVerticalStack),
        DynamicTypeOverflowScenario(id: "S05-ujiyamada-ax1-split320", title: "「宇治山田」站名列在 320 pt、AX1：英文放不下改堆疊，中日文仍並排", componentID: "stationBilingualTitleRow", viewport: .splitThird320, size: .accessibility1, zhHant: "宇治山田", ja: "宇治山田", en: "Ujiyamada", expectedZhHant: .fitsSingleLine, expectedJa: .fitsSingleLine, expectedEn: .switchToVerticalStack),
        DynamicTypeOverflowScenario(id: "S06-settings-long-en-ax5", title: "設定列英文長句「Reduce map motion」在 320 pt、AX5 須精簡", componentID: "settingsToggleRow", viewport: .splitThird320, size: .accessibility5, zhHant: "減少地圖動態效果", ja: "地図の動きを減らす", en: "Reduce map motion", expectedZhHant: .switchToVerticalStack, expectedJa: .switchToVerticalStack, expectedEn: .overflowTruncationViolation),
        DynamicTypeOverflowScenario(id: "S07-fare-columns-ax2", title: "價目雙欄在 iPhone SE、AX2 起改上下排", componentID: "fareAmountColumn", viewport: .iphoneSE375, size: .accessibility2, zhHant: "票價 1,280", ja: "運賃 1,280", en: "Fare 1,280", expectedZhHant: .switchToVerticalStack, expectedJa: .switchToVerticalStack, expectedEn: .switchToVerticalStack),
        DynamicTypeOverflowScenario(id: "S08-card-xsmall-split320", title: "最小字級 XS 的購買卡在 320 pt 一行放下", componentID: "routePurchaseCardTitle", viewport: .splitThird320, size: .extraSmall, zhHant: "購買淡水信義線", ja: "淡水信義線を購入", en: "Buy the Tamsui Line", expectedZhHant: .fitsSingleLine, expectedJa: .fitsSingleLine, expectedEn: .fitsSingleLine),
        DynamicTypeOverflowScenario(id: "S09-card-ax5-split320", title: "AX5 的購買卡標題三語都在三行內換行", componentID: "routePurchaseCardTitle", viewport: .splitThird320, size: .accessibility5, zhHant: "購買淡水信義線", ja: "淡水信義線を購入", en: "Buy the Tamsui Line", expectedZhHant: .wrapWithinBudget, expectedJa: .wrapWithinBudget, expectedEn: .wrapWithinBudget),
        DynamicTypeOverflowScenario(id: "S10-card-unbreakable-ax5", title: "不可斷的英文長詞「Tamsui-Xinyi」在 iPhone SE、AX5 截斷", componentID: "routePurchaseCardTitle", viewport: .iphoneSE375, size: .accessibility5, zhHant: "購買淡水信義線", ja: "淡水信義線を購入", en: "Buy the Tamsui-Xinyi Line", expectedZhHant: .wrapWithinBudget, expectedJa: .wrapWithinBudget, expectedEn: .overflowTruncationViolation),
        DynamicTypeOverflowScenario(id: "S11-se-station-ax1-wrap", title: "iPhone SE、AX1 車站標題列三語在兩行內換行，不必堆疊", componentID: "stationBilingualTitleRow", viewport: .iphoneSE375, size: .accessibility1, zhHant: "關西國際機場", ja: "関西国際空港", en: "Kansai Airport", expectedZhHant: .wrapWithinBudget, expectedJa: .wrapWithinBudget, expectedEn: .wrapWithinBudget),
        DynamicTypeOverflowScenario(id: "S12-ipadmini-toolbar-ax1", title: "iPad mini 744 pt、AX1 工具列「Timetable」仍並排", componentID: "buildToolbarCapsule", viewport: .ipadMini744, size: .accessibility1, zhHant: "時刻表", ja: "時刻表", en: "Timetable", expectedZhHant: .fitsSingleLine, expectedJa: .fitsSingleLine, expectedEn: .fitsSingleLine),
    ]

    // MARK: Audit cases (the Python audit reads these lines)

    public static let standardAuditCases: [DynamicTypeOverflowAuditCase] = [
        DynamicTypeOverflowAuditCase(id: "C01-se-large-toolbar-zh", title: "iPhone SE 預設字級工具列「建造」", input: .term(id: "T01-toolbar-build", language: .zhHant, viewport: .iphoneSE375, size: .large), expected: "fitsSingleLine;lines=1;text=22000;avail=71750;height=29200;risk=307"),
        DynamicTypeOverflowAuditCase(id: "C02-se-large-toolbar-en", title: "iPhone SE 預設字級工具列「Timetable」", input: .term(id: "T02-toolbar-timetable", language: .en, viewport: .iphoneSE375, size: .large), expected: "fitsSingleLine;lines=1;text=54780;avail=71750;height=29200;risk=764"),
        DynamicTypeOverflowAuditCase(id: "C03-ja-kansai-airport-ax3", title: "「関西国際空港」iPhone SE、AX3 垂直堆疊", input: .term(id: "T05-station-kansai-airport", language: .ja, viewport: .iphoneSE375, size: .accessibility3), expected: "switchToVerticalStack;lines=1;text=239700;avail=335000;height=63940;risk=358"),
        DynamicTypeOverflowAuditCase(id: "C04-split320-purchasing-building-large", title: "「Purchasing & Building」320 pt 預設字級超出膠囊，改堆疊", input: .custom(componentID: "buildToolbarCapsule", text: "Purchasing & Building", viewportPt: 320, size: .large, maxLines: 1), expected: "switchToVerticalStack;lines=1;text=115280;avail=280000;height=29200;risk=412"),
        DynamicTypeOverflowAuditCase(id: "C05-split320-purchasing-building-ax5", title: "同一詞在 AX5 堆疊後仍超過一行：須精簡", input: .custom(componentID: "buildToolbarCapsule", text: "Purchasing & Building", viewportPt: 320, size: .accessibility5, maxLines: 1), expected: "overflowTruncationViolation;lines=2;text=357368;avail=280000;height=97840;risk=1277"),
        DynamicTypeOverflowAuditCase(id: "C06-split320-service-ax5-zh", title: "車次列繁中 320 pt、AX5", input: .term(id: "T07-service-keelung", language: .zhHant, viewport: .splitThird320, size: .accessibility5), expected: "switchToVerticalStack;lines=2;text=418500;avail=280000;height=127600;risk=748"),
        DynamicTypeOverflowAuditCase(id: "C07-split320-service-ax5-ja", title: "車次列日文 320 pt、AX5", input: .term(id: "T07-service-keelung", language: .ja, viewport: .splitThird320, size: .accessibility5), expected: "switchToVerticalStack;lines=2;text=511500;avail=280000;height=127600;risk=914"),
        DynamicTypeOverflowAuditCase(id: "C08-split320-service-ax5-en", title: "車次列英文 320 pt、AX5", input: .term(id: "T07-service-keelung", language: .en, viewport: .splitThird320, size: .accessibility5), expected: "switchToVerticalStack;lines=2;text=504990;avail=280000;height=127600;risk=902"),
        DynamicTypeOverflowAuditCase(id: "C09-split320-card-ax5-en", title: "購買卡英文標題 320 pt、AX5 三行內換行", input: .term(id: "T04-card-buy-line", language: .en, viewport: .splitThird320, size: .accessibility5), expected: "wrapWithinBudget;lines=3;text=529108;avail=264000;height=205720;risk=669"),
        DynamicTypeOverflowAuditCase(id: "C10-se-card-unbreakable-ax5", title: "「Tamsui-Xinyi」不可斷長詞 iPhone SE、AX5 截斷", input: .custom(componentID: "routePurchaseCardTitle", text: "Buy the Tamsui-Xinyi Line", viewportPt: 375, size: .accessibility5, maxLines: 3), expected: "overflowTruncationViolation;lines=3;text=687208;avail=319000;height=205720;risk=719"),
        DynamicTypeOverflowAuditCase(id: "C11-zero-width-viewport", title: "零寬視窗拒絕", input: .custom(componentID: "routePurchaseCardTitle", text: "購買淡水信義線", viewportPt: 0, size: .large, maxLines: 3), expected: "rejected;nonPositiveViewportWidth"),
        DynamicTypeOverflowAuditCase(id: "C12-negative-max-lines", title: "負數行數上限拒絕", input: .custom(componentID: "routePurchaseCardTitle", text: "購買淡水信義線", viewportPt: 320, size: .large, maxLines: -1), expected: "rejected;invalidMaxLines"),
        DynamicTypeOverflowAuditCase(id: "C13-blank-text", title: "只有空白的字串拒絕", input: .custom(componentID: "settingsToggleRow", text: "   ", viewportPt: 375, size: .large, maxLines: 2), expected: "rejected;emptyText"),
        DynamicTypeOverflowAuditCase(id: "C14-cjk-exact-fit", title: "十六個漢字剛好等於 328 pt 卡片淨寬，一行", input: .custom(componentID: "routePurchaseCardTitle", text: "一二三四五六七八九十甲乙丙丁戊己", viewportPt: 328, size: .large, maxLines: 3), expected: "fitsSingleLine;lines=1;text=272000;avail=272000;height=36400;risk=334"),
        DynamicTypeOverflowAuditCase(id: "C15-cjk-one-over", title: "再多一字就折成兩行", input: .custom(componentID: "routePurchaseCardTitle", text: "一二三四五六七八九十甲乙丙丁戊己庚", viewportPt: 328, size: .large, maxLines: 3), expected: "wrapWithinBudget;lines=2;text=289000;avail=272000;height=56800;risk=355"),
        DynamicTypeOverflowAuditCase(id: "C16-settings-long-en-ax5", title: "「Reduce map motion」320 pt、AX5 堆疊後三行超出兩行預算", input: .custom(componentID: "settingsToggleRow", text: "Reduce map motion", viewportPt: 320, size: .accessibility5, maxLines: 2), expected: "overflowTruncationViolation;lines=3;text=502758;avail=288000;height=205720;risk=873"),
    ]

    // MARK: Matrix digest (FNV-1a 64 of every term × viewport × size × language line)

    public static let matrixDigest: UInt64 = 0x7A8BCA48FB83CEA4

    // MARK: Lookups

    private static let valueTable: [String: Int] = Dictionary(
        constants.map { constant in (constant.key, constant.value) }, uniquingKeysWith: { first, _ in first }
    )

    /// The value of a constant; 0 for an unknown key (the registry check reports it).
    public static func value(_ key: String) -> Int { valueTable[key] ?? 0 }

    public static func constant(_ key: String) -> DynamicTypeOverflowConstant? {
        constants.first { constant in constant.key == key }
    }

    public static func component(_ id: String) -> DynamicTypeOverflowComponent? {
        components.first { component in component.id == id }
    }

    public static func term(_ id: String) -> DynamicTypeOverflowTerm? {
        terms.first { term in term.id == id }
    }

    /// Every game default still to be measured on devices: the gameDefault
    /// constants, then each component's geometry.
    public static var pendingAssumptions: [DynamicTypeOverflowPendingAssumption] {
        constants.filter { constant in constant.provenance == .gameDefault }
            .map { constant in DynamicTypeOverflowPendingAssumption(key: constant.key, note: constant.note) }
            + components.map { component in
                DynamicTypeOverflowPendingAssumption(key: component.geometryKey, note: "margins, gaps, padding, accessories and base size of \(component.id)")
            }
    }
}
