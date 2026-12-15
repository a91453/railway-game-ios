import Foundation

// Decision 1561: the whole-number engine of the Dynamic Type text overflow
// contract (`AppStoreDynamicTypeOverflowRegistry`). Glyph widths are
// thousandths of an em, the font size and every length milli-points, and a
// text's width the product of the two (micro-points), so a line either fits
// or it does not, with no rounding on the way. The Python audit
// (`tools/ui-checks/appstore_dynamic_type_overflow_audit.py`) repeats every
// formula below and compares the results character for character.

/// Why a layout request is refused before anything is measured.
public enum DynamicTypeOverflowError: String, Error, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case unknownComponent
    case unknownTerm
    case nonPositiveViewportWidth
    case invalidMaxLines
    case emptyText
}

/// The outcome of laying one text out in one component.
public struct DynamicTypeOverflowResult: Sendable, Equatable, Hashable, Codable {
    public let disposition: DynamicTypeOverflowDisposition
    /// The lines the text takes in the chosen layout (0 when there is no room).
    public let lines: Int
    /// The text's width on one line, milli-points, rounded up.
    public let textMilliPt: Int
    /// The width the text gets in the chosen layout, milli-points.
    public let availableMilliPt: Int
    /// The text block's height: lines times line height, plus padding.
    public let heightMilliPt: Int
    /// The text's width against all the room its line budget gives, permille.
    public let riskPermille: Int

    public init(
        disposition: DynamicTypeOverflowDisposition, lines: Int, textMilliPt: Int,
        availableMilliPt: Int, heightMilliPt: Int, riskPermille: Int
    ) {
        self.disposition = disposition
        self.lines = lines
        self.textMilliPt = textMilliPt
        self.availableMilliPt = availableMilliPt
        self.heightMilliPt = heightMilliPt
        self.riskPermille = riskPermille
    }

    /// The form the decision, the tests and the audit compare.
    public var summary: String {
        "\(disposition.rawValue);lines=\(lines);text=\(textMilliPt);avail=\(availableMilliPt);height=\(heightMilliPt);risk=\(riskPermille)"
    }
}

/// How many lines a text takes at one width, and whether a word or a glued
/// CJK cluster wider than the line had to be split glyph by glyph.
public struct DynamicTypeOverflowWrap: Sendable, Equatable, Hashable, Codable {
    public let lines: Int
    public let splitUnbreakable: Bool

    public init(lines: Int, splitUnbreakable: Bool) {
        self.lines = lines
        self.splitUnbreakable = splitUnbreakable
    }
}

/// One standard case's comparison.
public struct DynamicTypeOverflowAuditOutcome: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let expected: String
    public let actual: String

    public init(id: String, expected: String, actual: String) {
        self.id = id
        self.expected = expected
        self.actual = actual
    }

    public var passed: Bool { expected == actual }
}

/// A place the line breaker may break before: the spaces before it and its glyphs.
struct DynamicTypeOverflowBreakUnit: Sendable, Equatable {
    var spaceBeforeEm: Int
    var glyphEm: [Int]
    let isCJK: Bool

    var widthEm: Int { glyphEm.reduce(0, +) }
}

public enum AppStoreDynamicTypeOverflowEngine {
    private typealias Registry = AppStoreDynamicTypeOverflowRegistry

    private static let noBreakBefore = Set(Registry.noBreakBeforeScalars.unicodeScalars)
    private static let latinNarrow = Set(Registry.latinNarrowScalars.unicodeScalars)
    private static let latinWide = Set(Registry.latinWideScalars.unicodeScalars)

    // MARK: Glyph widths

    public static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        Registry.cjkScalarRanges.contains { range in range.contains(scalar.value) }
    }

    /// A glyph's width in thousandths of an em.
    public static func glyphEmMillipoints(_ scalar: Unicode.Scalar) -> Int {
        if scalar == " " { return Registry.value("width.space") }
        if isCJK(scalar) { return Registry.value("width.cjkFullWidth") }
        if latinNarrow.contains(scalar) { return Registry.value("width.latinNarrow") }
        if latinWide.contains(scalar) { return Registry.value("width.latinWide") }
        switch scalar.value {
        case 0x30...0x39: return Registry.value("width.digit")
        case 0x41...0x5A: return Registry.value("width.latinUpper")
        case 0x61...0x7A: return Registry.value("width.latinLower")
        default: return Registry.value("width.other")
        }
    }

    /// Splits a text where a line may break: between CJK glyphs (but never
    /// before a kinsoku mark) and at spaces between Latin words.
    static func breakUnits(_ text: String) -> [DynamicTypeOverflowBreakUnit] {
        var units: [DynamicTypeOverflowBreakUnit] = []
        var pendingSpace = 0
        var open = false
        for scalar in text.unicodeScalars {
            let em = glyphEmMillipoints(scalar)
            if scalar == " " {
                open = false
                pendingSpace += em
                continue
            }
            if isCJK(scalar) {
                if noBreakBefore.contains(scalar), open, let last = units.indices.last {
                    units[last].glyphEm.append(em)
                    continue
                }
                units.append(DynamicTypeOverflowBreakUnit(spaceBeforeEm: pendingSpace, glyphEm: [em], isCJK: true))
                open = true
                pendingSpace = 0
                continue
            }
            if open, let last = units.indices.last, !units[last].isCJK {
                units[last].glyphEm.append(em)
                continue
            }
            units.append(DynamicTypeOverflowBreakUnit(spaceBeforeEm: pendingSpace, glyphEm: [em], isCJK: false))
            open = true
            pendingSpace = 0
        }
        return units
    }

    /// The text's width on one line, thousandths of an em, leading and
    /// trailing spaces left out.
    public static func naturalWidthEm(_ text: String) -> Int {
        naturalWidthEm(breakUnits(text))
    }

    static func naturalWidthEm(_ units: [DynamicTypeOverflowBreakUnit]) -> Int {
        var total = 0
        for (index, unit) in units.enumerated() {
            if index > 0 { total += unit.spaceBeforeEm }
            total += unit.widthEm
        }
        return total
    }

    // MARK: Line breaking

    /// Greedy line breaking: each unit goes on the current line when it fits
    /// with its spaces, else starts a new line; a unit wider than a whole
    /// line is split glyph by glyph and reported.
    public static func wrapLineCount(text: String, fontMilliPt: Int, availableMilliPt: Int) -> DynamicTypeOverflowWrap {
        wrap(breakUnits(text), fontMilliPt: fontMilliPt, availableMicroPt: availableMilliPt * 1_000)
    }

    static func wrap(_ units: [DynamicTypeOverflowBreakUnit], fontMilliPt: Int, availableMicroPt: Int) -> DynamicTypeOverflowWrap {
        var lines = 0
        var current = 0
        var openLine = false
        var split = false
        for unit in units {
            let width = unit.widthEm * fontMilliPt
            let space = unit.spaceBeforeEm * fontMilliPt
            if openLine, current + space + width <= availableMicroPt {
                current += space + width
                continue
            }
            if width <= availableMicroPt {
                lines += 1
                current = width
                openLine = true
                continue
            }
            split = true
            lines += 1
            current = 0
            for glyph in unit.glyphEm {
                let glyphWidth = glyph * fontMilliPt
                if current > 0, current + glyphWidth > availableMicroPt {
                    lines += 1
                    current = glyphWidth
                } else {
                    current += glyphWidth
                }
            }
            openLine = true
        }
        return DynamicTypeOverflowWrap(lines: lines, splitUnbreakable: split)
    }

    // MARK: Geometry

    /// The font size at a Dynamic Type size, milli-points (exact).
    public static func fontMilliPt(basePt: Int, size: DynamicTypeOverflowSize) -> Int {
        basePt * size.scalePermille
    }

    /// One line's height, milli-points, rounded up.
    public static func lineHeightMilliPt(fontMilliPt: Int) -> Int {
        ceilDiv(fontMilliPt * Registry.value("metrics.lineHeightPermille"), 1_000)
    }

    /// The width a text gets, milli-points; 0 when the row has no room left.
    /// Side by side, the accessories, the gaps and the other items take
    /// their share first; stacked, the text has the whole row.
    public static func availableMilliPt(
        component: DynamicTypeOverflowComponent, viewportPt: Int, scalePermille: Int, stacked: Bool
    ) -> Int {
        let row = viewportPt * component.widthPermille - 2 * component.horizontalInsetPt * 1_000
        if stacked {
            return max(0, row - 2 * component.itemPaddingPt * 1_000)
        }
        let accessoryScale = component.accessoryScales ? scalePermille : 1_000
        let accessories = (component.leadingAccessoryPt + component.trailingAccessoryPt) * accessoryScale
        let gaps = (component.itemsPerRow - 1)
            + (component.leadingAccessoryPt > 0 ? 1 : 0)
            + (component.trailingAccessoryPt > 0 ? 1 : 0)
        let free = row - accessories - gaps * component.itemGapPt * 1_000
        guard free > 0 else { return 0 }
        return max(0, free / component.itemsPerRow - 2 * component.itemPaddingPt * 1_000)
    }

    // MARK: Layout

    /// Lays a text out: one line side by side, wrapped side by side within
    /// the budget, stacked within the budget, or a violation. A stackable row
    /// skips the side-by-side tries from `layout.forceStackFromPermille` on.
    public static func layout(
        componentID: String, text: String, viewportPt: Int, size: DynamicTypeOverflowSize, maxLines: Int
    ) -> Result<DynamicTypeOverflowResult, DynamicTypeOverflowError> {
        guard let component = Registry.component(componentID) else { return .failure(.unknownComponent) }
        guard viewportPt > 0 else { return .failure(.nonPositiveViewportWidth) }
        guard maxLines >= 1 else { return .failure(.invalidMaxLines) }
        guard !text.unicodeScalars.allSatisfy({ scalar in scalar == " " }) else { return .failure(.emptyText) }

        let scale = size.scalePermille
        let font = component.basePt * scale
        let units = breakUnits(text)
        let textMicro = naturalWidthEm(units) * font
        let forceStack = component.stackable && scale >= Registry.value("layout.forceStackFromPermille")

        func attempt(stacked: Bool) -> (available: Int, lines: Int, split: Bool) {
            let available = availableMilliPt(component: component, viewportPt: viewportPt, scalePermille: scale, stacked: stacked)
            guard available > 0 else { return (available, 0, true) }
            let wrapped = wrap(units, fontMilliPt: font, availableMicroPt: available * 1_000)
            return (available, wrapped.lines, wrapped.splitUnbreakable)
        }

        var outcome: (DynamicTypeOverflowDisposition, Int, Int)?
        if !forceStack {
            let side = attempt(stacked: false)
            if side.available > 0, side.lines == 1, !side.split {
                outcome = (.fitsSingleLine, side.available, side.lines)
            } else if side.available > 0, side.lines <= maxLines, !side.split {
                outcome = (.wrapWithinBudget, side.available, side.lines)
            }
        }
        if outcome == nil, component.stackable {
            let stack = attempt(stacked: true)
            if stack.available > 0, stack.lines <= maxLines, !stack.split {
                outcome = (.switchToVerticalStack, stack.available, stack.lines)
            }
        }
        if outcome == nil {
            let last = attempt(stacked: component.stackable)
            outcome = (.overflowTruncationViolation, last.available, last.lines)
        }
        guard let chosen = outcome else { return .failure(.emptyText) }
        let (disposition, available, lines) = chosen

        let height = lines * lineHeightMilliPt(fontMilliPt: font) + 2 * Registry.value("metrics.verticalPaddingPt") * 1_000
        let cap = Registry.value("math.riskCapPermille")
        let risk = available <= 0 ? cap : min(cap, ceilDiv(textMicro, available * maxLines))
        return .success(DynamicTypeOverflowResult(
            disposition: disposition, lines: lines, textMilliPt: ceilDiv(textMicro, 1_000),
            availableMilliPt: available, heightMilliPt: height, riskPermille: risk
        ))
    }

    /// The line budget of a component's container kind; 0 for an unknown component.
    public static func maxLines(componentID: String) -> Int {
        Registry.component(componentID)?.kind.maxLines ?? 0
    }

    /// A layout as the compared string: the summary, or `rejected;<reason>`.
    public static func summary(
        componentID: String, text: String, viewportPt: Int, size: DynamicTypeOverflowSize, maxLines: Int
    ) -> String {
        switch layout(componentID: componentID, text: text, viewportPt: viewportPt, size: size, maxLines: maxLines) {
        case let .success(result): result.summary
        case let .failure(error): "rejected;\(error.rawValue)"
        }
    }

    public static func termSummary(
        _ term: DynamicTypeOverflowTerm, language: DynamicTypeOverflowLanguage,
        viewport: DynamicTypeOverflowViewport, size: DynamicTypeOverflowSize
    ) -> String {
        summary(
            componentID: term.componentID, text: term.text(language), viewportPt: viewport.widthPt,
            size: size, maxLines: maxLines(componentID: term.componentID)
        )
    }

    public static func evaluate(_ auditCase: DynamicTypeOverflowAuditCase) -> String {
        switch auditCase.input {
        case let .term(id, language, viewport, size):
            guard let term = Registry.term(id) else { return "rejected;\(DynamicTypeOverflowError.unknownTerm.rawValue)" }
            return termSummary(term, language: language, viewport: viewport, size: size)
        case let .custom(componentID, text, viewportPt, size, maxLines):
            return summary(componentID: componentID, text: text, viewportPt: viewportPt, size: size, maxLines: maxLines)
        }
    }

    /// What happens to each language of a scenario; a refused layout counts
    /// as a violation.
    public static func dispositions(
        _ scenario: DynamicTypeOverflowScenario
    ) -> [DynamicTypeOverflowLanguage: DynamicTypeOverflowDisposition] {
        var out: [DynamicTypeOverflowLanguage: DynamicTypeOverflowDisposition] = [:]
        let texts: [(DynamicTypeOverflowLanguage, String)] = [(.zhHant, scenario.zhHant), (.ja, scenario.ja), (.en, scenario.en)]
        for (language, text) in texts {
            let result = layout(
                componentID: scenario.componentID, text: text, viewportPt: scenario.viewport.widthPt,
                size: scenario.size, maxLines: maxLines(componentID: scenario.componentID)
            )
            switch result {
            case let .success(value): out[language] = value.disposition
            case .failure: out[language] = .overflowTruncationViolation
            }
        }
        return out
    }

    public static func expectedDispositions(
        _ scenario: DynamicTypeOverflowScenario
    ) -> [DynamicTypeOverflowLanguage: DynamicTypeOverflowDisposition] {
        [.zhHant: scenario.expectedZhHant, .ja: scenario.expectedJa, .en: scenario.expectedEn]
    }

    // MARK: Trilingual matrix

    /// Every registry term in every window, size and language:
    /// `term|viewport|size|language|summary`.
    public static func matrixLines() -> [String] {
        var lines: [String] = []
        for term in Registry.terms {
            for viewport in DynamicTypeOverflowViewport.allCases {
                for size in DynamicTypeOverflowSize.allCases {
                    for language in DynamicTypeOverflowLanguage.allCases {
                        let result = termSummary(term, language: language, viewport: viewport, size: size)
                        lines.append("\(term.id)|\(viewport.rawValue)|\(size.rawValue)|\(language.rawValue)|\(result)")
                    }
                }
            }
        }
        return lines
    }

    /// FNV-1a 64 of the lines joined by newlines, UTF-8.
    public static func digest(_ lines: [String]) -> UInt64 {
        var value: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in lines.joined(separator: "\n").utf8 {
            value ^= UInt64(byte)
            value = value &* 0x0000_0100_0000_01B3
        }
        return value
    }

    /// Matrix lines in which a registry term would be cut off or refused.
    public static func trilingualViolations() -> [String] {
        matrixLines().filter { line in
            line.contains("|\(DynamicTypeOverflowDisposition.overflowTruncationViolation.rawValue);") || line.contains("|rejected;")
        }
    }

    /// Each term on an iPhone Pro at the default size: the three widths in
    /// milli-points, Japanese and English against Traditional Chinese in
    /// permille, and the widest language (the earlier one on a tie).
    public static func expansionRows() -> [String] {
        Registry.terms.map { term in
            var widths: [DynamicTypeOverflowLanguage: Int] = [:]
            var widest = DynamicTypeOverflowLanguage.zhHant
            for language in DynamicTypeOverflowLanguage.allCases {
                let result = layout(
                    componentID: term.componentID, text: term.text(language),
                    viewportPt: DynamicTypeOverflowViewport.iphonePro393.widthPt, size: .large,
                    maxLines: maxLines(componentID: term.componentID)
                )
                let width = (try? result.get())?.textMilliPt ?? 0
                widths[language] = width
                if width > widths[widest] ?? 0 { widest = language }
            }
            let zh = max(1, widths[.zhHant] ?? 1)
            let ja = widths[.ja] ?? 0
            let en = widths[.en] ?? 0
            return "\(term.id)|zh=\(zh)|ja=\(ja)|en=\(en)|jaPermille=\(ceilDiv(ja * 1_000, zh))|enPermille=\(ceilDiv(en * 1_000, zh))|widest=\(widest.rawValue)"
        }
    }

    // MARK: Audits

    /// Every standard case, computed against its expected string.
    public static func auditStandardCases() -> [DynamicTypeOverflowAuditOutcome] {
        Registry.standardAuditCases.map { auditCase in
            DynamicTypeOverflowAuditOutcome(id: auditCase.id, expected: auditCase.expected, actual: evaluate(auditCase))
        }
    }

    /// Problems in the registry itself; empty when it is sound.
    public static func registryIssues() -> [String] {
        var issues: [String] = []
        let keys = Registry.constants.map(\.key)
        if Set(keys).count != keys.count { issues.append("duplicate constant key") }
        let scales = DynamicTypeOverflowSize.allCases.map(\.scalePermille)
        if zip(scales, scales.dropFirst()).contains(where: { pair in pair.1 <= pair.0 }) {
            issues.append("Dynamic Type scales are not strictly increasing")
        }
        let fixed: [(DynamicTypeOverflowSize, Int)] = [(.extraSmall, 820), (.large, 1_000), (.accessibility1, 1_650), (.accessibility5, 3_100)]
        for (size, value) in fixed where size.scalePermille != value {
            issues.append("\(size.rawValue) is \(size.scalePermille), the contract fixes \(value)")
        }
        for viewport in DynamicTypeOverflowViewport.allCases where viewport.widthPt <= 0 {
            issues.append("\(viewport.rawValue) has no width")
        }
        for kind in DynamicTypeOverflowContainerKind.allCases where kind.maxLines < 1 {
            issues.append("\(kind.rawValue) has no line budget")
        }
        let componentIDs = Registry.components.map(\.id)
        if Set(componentIDs).count != componentIDs.count { issues.append("duplicate component id") }
        for component in Registry.components
        where component.itemsPerRow < 1 || component.basePt < 1 || component.widthPermille < 1 || component.widthPermille > 1_000 {
            issues.append("component \(component.id) has invalid geometry")
        }
        let termIDs = Registry.terms.map(\.id)
        if Set(termIDs).count != termIDs.count { issues.append("duplicate term id") }
        if !(8...10).contains(termIDs.count) { issues.append("\(termIDs.count) terms, the contract has 8 to 10") }
        for term in Registry.terms where Registry.component(term.componentID) == nil {
            issues.append("term \(term.id) names unknown component \(term.componentID)")
        }
        for mark in "、。」ーっゃゅょッャュョ".unicodeScalars where !noBreakBefore.contains(mark) {
            issues.append("kinsoku mark \(mark) may start a line")
        }
        for scalar in "、あア漢！".unicodeScalars where !isCJK(scalar) {
            issues.append("\(scalar) is not measured as CJK")
        }
        if Registry.standardScenarios.count != 12 { issues.append("\(Registry.standardScenarios.count) scenarios, the contract has 12") }
        if Registry.standardAuditCases.count != 16 { issues.append("\(Registry.standardAuditCases.count) cases, the contract has 16") }
        return issues
    }

    // MARK: Arithmetic

    /// Rounds up a non-negative quotient.
    static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {
        (numerator + denominator - 1) / denominator
    }
}
