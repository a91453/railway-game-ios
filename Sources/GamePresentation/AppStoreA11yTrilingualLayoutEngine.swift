import Foundation

// Decision 1513: the engine of the App Store 1.0 accessibility and
// trilingual layout contract (`AppStoreA11yTrilingualLayoutSpec.swift`).
// Whole numbers only: lengths in centipoints, scales in permille, colours
// through a lookup table. `tools/ui-checks/a11y_trilingual_layout_audit.py`
// does the same arithmetic and must reach the same strings.

/// Lays out, measures and checks the contract's controls.
public enum AppStoreA11yTrilingualLayoutEngine {
    /// WCAG 2.1 relative luminance weights, × 10 000.
    public static let luminanceRedPermyriad = 2_126
    public static let luminanceGreenPermyriad = 7_152
    public static let luminanceBluePermyriad = 722
    /// WCAG 2.1's 0.05 flare term at the luminance's 10^8 scale.
    public static let flareOffsetScaled = 5_000_000
    /// FNV-1a 64.
    public static let digestOffsetBasis: UInt64 = 0xCBF2_9CE4_8422_2325
    public static let digestPrime: UInt64 = 0x0000_0100_0000_01B3

    private typealias Registry = AppStoreA11yTrilingualLayoutRegistry

    // MARK: - Text width

    /// `a / b` rounded up, for `a >= 0` and `b > 0`.
    static func ceilDiv(_ a: Int, _ b: Int) -> Int {
        (a + b - 1) / b
    }

    /// Whether a scalar is set one em wide: CJK ideographs, kana, Hangul,
    /// CJK punctuation and full-width forms.
    static func isWide(_ value: UInt32) -> Bool {
        (0x2E80...0x9FFF).contains(value) || (0xAC00...0xD7AF).contains(value)
            || (0xF900...0xFAFF).contains(value) || (0xFE30...0xFE4F).contains(value)
            || (0xFF00...0xFF60).contains(value) || (0xFFE0...0xFFE6).contains(value)
    }

    /// Whether a scalar is an ASCII space or punctuation mark.
    static func isNarrow(_ value: UInt32) -> Bool {
        (0x20...0x2F).contains(value) || (0x3A...0x40).contains(value)
            || (0x5B...0x60).contains(value) || (0x7B...0x7E).contains(value)
    }

    /// A character's width, permille of the font size.
    static func widthPermille(_ value: UInt32) -> Int {
        if isWide(value) { return Registry.cjkCharWidthPermille }
        if isNarrow(value) { return Registry.spaceWidthPermille }
        return Registry.latinCharWidthPermille
    }

    /// A text's width and its widest run that cannot be broken (a run of
    /// anything but spaces and CJK, which break anywhere), in permille-em.
    public struct TextMeasure: Sendable, Equatable {
        public let units: Int
        public let longestRunUnits: Int
    }

    public static func measure(_ text: String) -> TextMeasure {
        var units = 0
        var run = 0
        var longest = 0
        for scalar in text.unicodeScalars {
            let width = widthPermille(scalar.value)
            units += width
            if scalar.value == 0x20 || isWide(scalar.value) {
                run = 0
            } else {
                run += width
                longest = max(longest, run)
            }
        }
        return TextMeasure(units: units, longestRunUnits: longest)
    }

    /// The text style's size at a Dynamic Type size, cpt, rounded up.
    public static func fontSizeCPT(base: Int, level: AppStoreDynamicTypeLevel) -> Int {
        ceilDiv(base * level.scalePermille, 1_000)
    }

    // MARK: - Geometry

    /// Where a control's label can go on a window.
    public struct SlotGeometry: Sendable, Equatable {
        /// The row's width inside its margins.
        public let rowWidthCPT: Int
        /// One control's width when the row's controls stand side by side.
        public let horizontalItemWidthCPT: Int
        /// The label's width inside that control.
        public let horizontalLabelWidthCPT: Int
        /// The label's width when the row becomes a column.
        public let stackedLabelWidthCPT: Int
    }

    public static func geometry(_ slot: AppStoreA11yLayoutSlot, viewport: AppStoreViewportTier) -> SlotGeometry {
        let row = viewport.widthCPT * slot.widthPermille / 1_000 - slot.horizontalInsetCPT
        let items = max(1, slot.itemsPerRow)
        let item = (row - (items - 1) * slot.itemGapCPT) / items
        return SlotGeometry(
            rowWidthCPT: row,
            horizontalItemWidthCPT: item,
            horizontalLabelWidthCPT: item - 2 * slot.itemPaddingCPT,
            stackedLabelWidthCPT: row - 2 * slot.itemPaddingCPT)
    }

    // MARK: - Truncation guard

    /// What the layout did with a label.
    public struct LayoutResult: Sendable, Equatable {
        public let disposition: AppStoreLayoutDisposition
        public let lines: Int
        /// The width of the label used (the short one after a fallback), cpt.
        public let textWidthCPT: Int
        /// The width it was laid in, cpt.
        public let availableWidthCPT: Int

        public var summary: String {
            "\(disposition.rawValue);lines=\(lines);text=\(textWidthCPT);avail=\(availableWidthCPT)"
        }
    }

    private struct Fit {
        let fits: Bool
        let lines: Int
        let width: Int
    }

    private static func fit(_ text: String, font: Int, available: Int, maxLines: Int) -> Fit {
        let measure = measure(text)
        let width = ceilDiv(measure.units * font, 1_000)
        let run = ceilDiv(measure.longestRunUnits * font, 1_000)
        guard available > 0 else { return Fit(fits: false, lines: 0, width: width) }
        let lines = max(1, ceilDiv(width, available))
        return Fit(fits: lines <= maxLines && run <= available, lines: lines, width: width)
    }

    /// Lays out a label in a control: one line side by side; else wrapped
    /// within the control's lines (a row that cannot become a column);
    /// else, for a row that can, a column (always so at the accessibility
    /// sizes); else the short label; else a violation.
    public static func layout(
        _ slot: AppStoreA11yLayoutSlot, full: String, short: String,
        viewport: AppStoreViewportTier, level: AppStoreDynamicTypeLevel
    ) -> LayoutResult {
        let font = fontSizeCPT(base: slot.baseFontSizeCPT, level: level)
        let shape = geometry(slot, viewport: viewport)
        let horizontal = shape.horizontalLabelWidthCPT
        let stackForced = slot.stackable && level.scalePermille >= Registry.stackThresholdPermille
        if !stackForced {
            let single = fit(full, font: font, available: horizontal, maxLines: 1)
            if single.fits {
                return LayoutResult(disposition: .fitsSingleLine, lines: single.lines, textWidthCPT: single.width, availableWidthCPT: horizontal)
            }
            if !slot.stackable {
                let wrapped = fit(full, font: font, available: horizontal, maxLines: slot.maxLines)
                if wrapped.fits {
                    return LayoutResult(disposition: .wrapsWithinLineLimit, lines: wrapped.lines, textWidthCPT: wrapped.width, availableWidthCPT: horizontal)
                }
            }
        }
        var available = horizontal
        if slot.stackable {
            available = shape.stackedLabelWidthCPT
            let stacked = fit(full, font: font, available: available, maxLines: slot.maxLines)
            if stacked.fits {
                return LayoutResult(disposition: .switchToVerticalStack, lines: stacked.lines, textWidthCPT: stacked.width, availableWidthCPT: available)
            }
        }
        let shortened = fit(short, font: font, available: available, maxLines: slot.maxLines)
        return LayoutResult(
            disposition: shortened.fits ? .useShortLabelFallback : .truncatedViolation,
            lines: shortened.lines, textWidthCPT: shortened.width, availableWidthCPT: available)
    }

    public static func layout(
        _ slot: AppStoreA11yLayoutSlot, language: AppStoreLayoutLanguage,
        viewport: AppStoreViewportTier, level: AppStoreDynamicTypeLevel
    ) -> LayoutResult {
        let label = slot.label(for: language)
        return layout(slot, full: label.full, short: label.short, viewport: viewport, level: level)
    }

    // MARK: - Tap targets

    public enum TouchViolation: String, Sendable, Equatable, Codable, CaseIterable {
        case touchTargetTooSmall
        case touchGapTooSmall
    }

    public struct TouchResult: Sendable, Equatable {
        public let violations: [TouchViolation]
        public let widthCPT: Int
        public let heightCPT: Int
        public let gapCPT: Int

        public var summary: String {
            let verdict = violations.isEmpty ? "touchPass" : violations.map(\.rawValue).joined(separator: "+")
            return "\(verdict);width=\(widthCPT);height=\(heightCPT);gap=\(gapCPT)"
        }
    }

    /// A row of `count` tap targets, each `width` × `height`, `gap` apart.
    public static func touch(widthCPT: Int, heightCPT: Int, count: Int, gapCPT: Int) -> TouchResult {
        var violations: [TouchViolation] = []
        if widthCPT < Registry.minTouchTargetCPT || heightCPT < Registry.minTouchTargetCPT {
            violations.append(.touchTargetTooSmall)
        }
        if count > 1 && gapCPT < Registry.minTouchGapCPT {
            violations.append(.touchGapTooSmall)
        }
        return TouchResult(violations: violations, widthCPT: widthCPT, heightCPT: heightCPT, gapCPT: count > 1 ? gapCPT : 0)
    }

    /// A control's tap targets as `layout` arranges them: a stackable row
    /// whose label is not on one line side by side is a column, which gives
    /// each control the row's full width.
    public static func touch(
        _ slot: AppStoreA11yLayoutSlot, viewport: AppStoreViewportTier,
        level: AppStoreDynamicTypeLevel, language: AppStoreLayoutLanguage
    ) -> TouchResult {
        let shape = geometry(slot, viewport: viewport)
        let stacked = slot.stackable
            && layout(slot, language: language, viewport: viewport, level: level).disposition != .fitsSingleLine
        let width = stacked ? shape.rowWidthCPT : shape.horizontalItemWidthCPT
        return touch(widthCPT: width, heightCPT: slot.controlHeightCPT, count: slot.itemsPerRow, gapCPT: slot.itemGapCPT)
    }

    // MARK: - Contrast

    /// WCAG 2.1 relative luminance of an opaque 0xRRGGBB, × 10^8.
    public static func relativeLuminanceScaled(_ rgb: Int) -> Int {
        let table = Registry.sRGBLinearPermyriad
        let red = table[(rgb >> 16) & 0xFF]
        let green = table[(rgb >> 8) & 0xFF]
        let blue = table[rgb & 0xFF]
        return luminanceRedPermyriad * red + luminanceGreenPermyriad * green + luminanceBluePermyriad * blue
    }

    public struct ContrastResult: Sendable, Equatable {
        /// The contrast ratio × 100, rounded down.
        public let ratioX100: Int
        public let minimumX100: Int
        public var passes: Bool { ratioX100 >= minimumX100 }

        public var summary: String {
            "\(passes ? "contrastPass" : "contrastViolation");ratio=\(ratioX100);min=\(minimumX100)"
        }
    }

    public static func contrast(foregroundRGB: Int, backgroundRGB: Int, textClass: AppStoreTextContrastClass) -> ContrastResult {
        let first = relativeLuminanceScaled(foregroundRGB)
        let second = relativeLuminanceScaled(backgroundRGB)
        let ratio = (100 * (max(first, second) + flareOffsetScaled)) / (min(first, second) + flareOffsetScaled)
        let minimum = textClass == .normalText ? Registry.normalTextMinContrastX100 : Registry.largeTextMinContrastX100
        return ContrastResult(ratioX100: ratio, minimumX100: minimum)
    }

    // MARK: - Language hygiene

    public enum HygieneViolation: String, Sendable, Equatable, Codable, CaseIterable {
        case missingTranslation
        case placeholderLeak
        case internalIdentifier
        case untranslatedLatin
    }

    static func isLetter(_ value: UInt32) -> Bool {
        (0x41...0x5A).contains(value) || (0x61...0x7A).contains(value)
    }

    static func isDigit(_ value: UInt32) -> Bool {
        (0x30...0x39).contains(value)
    }

    static func runs(_ scalars: [UInt32], where member: (UInt32) -> Bool) -> [[UInt32]] {
        var result: [[UInt32]] = []
        var current: [UInt32] = []
        for value in scalars {
            if member(value) {
                current.append(value)
            } else if !current.isEmpty {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    static func string(_ scalars: [UInt32]) -> String {
        String(String.UnicodeScalarView(scalars.compactMap(Unicode.Scalar.init)))
    }

    /// What is wrong with a string the player would read: empty; a
    /// placeholder left in; a program's name; English left in a Chinese or
    /// Japanese string.
    public static func hygiene(language: AppStoreLayoutLanguage, text: String) -> [HygieneViolation] {
        if text.isEmpty { return [.missingTranslation] }
        let scalars = text.unicodeScalars.map(\.value)
        var violations: [HygieneViolation] = []

        var placeholder = Registry.placeholderMarkers.contains { text.contains($0) }
            || scalars.contains(0x7B) || scalars.contains(0x7D)
        for index in scalars.indices where scalars[index] == 0x25 && index + 1 < scalars.count {
            let next = scalars[index + 1]
            if isLetter(next) || isDigit(next) || next == 0x40 || next == 0x24 { placeholder = true }
        }
        if placeholder { violations.append(.placeholderLeak) }

        let tokens = runs(scalars) { isLetter($0) || isDigit($0) || $0 == 0x5F || $0 == 0x2E }
        let internalName = tokens.contains { token in
            if Registry.latinAllowlist.contains(string(token)) { return false }
            if token.contains(0x5F) { return true }
            for index in token.indices.dropLast() {
                if (0x61...0x7A).contains(token[index]) && (0x41...0x5A).contains(token[index + 1]) { return true }
                if index > 0 && token[index] == 0x2E && isLetter(token[index - 1]) && isLetter(token[index + 1]) { return true }
            }
            return false
        }
        if internalName { violations.append(.internalIdentifier) }

        if language != .en {
            let words = runs(scalars, where: isLetter)
            if words.contains(where: { $0.count >= 2 && !Registry.latinAllowlist.contains(string($0)) }) {
                violations.append(.untranslatedLatin)
            }
        }
        return violations
    }

    public static func hygieneSummary(language: AppStoreLayoutLanguage, text: String) -> String {
        let violations = hygiene(language: language, text: text)
        return violations.isEmpty ? "hygienePass" : violations.map(\.rawValue).joined(separator: "+")
    }

    // MARK: - Cases, matrix, audit

    /// A case's result, written as its `expected` string is.
    public static func evaluate(_ input: AppStoreA11yCaseInput) -> String {
        switch input {
        case let .layout(slotID, language, viewport, level):
            guard let slot = Registry.slot(slotID) else { return "unknownSlot;\(slotID)" }
            return layout(slot, language: language, viewport: viewport, level: level).summary
        case let .layoutOverride(slotID, viewport, level, full, short):
            guard let slot = Registry.slot(slotID) else { return "unknownSlot;\(slotID)" }
            return layout(slot, full: full, short: short, viewport: viewport, level: level).summary
        case let .touchRow(slotID, viewport, level, language):
            guard let slot = Registry.slot(slotID) else { return "unknownSlot;\(slotID)" }
            return touch(slot, viewport: viewport, level: level, language: language).summary
        case let .touchFrame(width, height, count, gap):
            return touch(widthCPT: width, heightCPT: height, count: count, gapCPT: gap).summary
        case let .contrast(foreground, background, textClass):
            return contrast(foregroundRGB: foreground, backgroundRGB: background, textClass: textClass).summary
        case let .hygiene(language, text):
            return hygieneSummary(language: language, text: text)
        }
    }

    /// The standard cases whose result differs from their `expected`.
    public static func standardCaseMismatches() -> [String] {
        Registry.standardCases.compactMap { item in
            let actual = evaluate(item.input)
            return actual == item.expected ? nil : "\(item.id): expected \(item.expected), got \(actual)"
        }
    }

    /// Every control on every window, size and language, then its colours
    /// and the hygiene of its labels: the lines the digest is taken over.
    public static func matrixLines() -> [String] {
        var lines: [String] = []
        for slot in Registry.slots {
            for viewport in AppStoreViewportTier.allCases {
                for level in AppStoreDynamicTypeLevel.allCases {
                    for language in AppStoreLayoutLanguage.allCases {
                        let placed = layout(slot, language: language, viewport: viewport, level: level).summary
                        let tap = slot.tappable ? touch(slot, viewport: viewport, level: level, language: language).summary : "notTappable"
                        lines.append("\(slot.id);\(viewport.rawValue);\(level.rawValue);\(language.rawValue);\(placed);\(tap)")
                    }
                }
            }
            for (mode, pair) in [("light", slot.light), ("dark", slot.dark)] {
                let result = contrast(foregroundRGB: pair.foregroundRGB, backgroundRGB: pair.backgroundRGB, textClass: slot.contrastClass)
                lines.append("\(slot.id);\(mode);\(result.summary)")
            }
            for language in AppStoreLayoutLanguage.allCases {
                let label = slot.label(for: language)
                lines.append("\(slot.id);\(language.rawValue);full;\(hygieneSummary(language: language, text: label.full))")
                lines.append("\(slot.id);\(language.rawValue);short;\(hygieneSummary(language: language, text: label.short))")
            }
        }
        return lines
    }

    /// FNV-1a 64 over the UTF-8 of the matrix lines joined by newlines.
    public static func digest(_ lines: [String]) -> UInt64 {
        var hash = digestOffsetBasis
        for byte in lines.joined(separator: "\n").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* digestPrime
        }
        return hash
    }

    /// What is wrong with the registry; empty when the release may go.
    public static func registryIssues() -> [String] {
        var issues: [String] = []
        let scales = AppStoreDynamicTypeLevel.allCases.map(\.scalePermille)
        if scales.first != 1_000 { issues.append("dynamicType: the default size is not 1000") }
        if zip(scales, scales.dropFirst()).contains(where: { $0 >= $1 }) { issues.append("dynamicType: not strictly increasing") }
        if Registry.sRGBLinearPermyriad.count != 256 { issues.append("sRGB: table is not 256 entries") }
        let table = Registry.sRGBLinearPermyriad
        if table.first != 0 || table.last != 10_000 || zip(table, table.dropFirst()).contains(where: { $0 >= $1 }) {
            issues.append("sRGB: table is not strictly increasing from 0 to 10000")
        }
        let keys = Registry.constants.map(\.key)
        if Set(keys).count != keys.count { issues.append("constants: duplicate key") }
        let ids = Registry.slots.map(\.id)
        if Registry.slots.count != 12 || Set(ids).count != ids.count { issues.append("slots: not 12 distinct controls") }
        let caseIDs = Registry.standardCases.map(\.id)
        if Registry.standardCases.count != 16 || Set(caseIDs).count != caseIDs.count { issues.append("cases: not 16 distinct cases") }
        for slot in Registry.slots {
            if !Registry.appleTextStyleSizesCPT.contains(slot.baseFontSizeCPT) { issues.append("\(slot.id): font size is no Apple text style") }
            if slot.maxLines < 1 || slot.itemsPerRow < 1 || !(1...1_000).contains(slot.widthPermille) {
                issues.append("\(slot.id): geometry out of range")
            }
            for language in AppStoreLayoutLanguage.allCases {
                let label = slot.label(for: language)
                if measure(label.short).units > measure(label.full).units {
                    issues.append("\(slot.id) \(language.rawValue): short label is longer than the full one")
                }
            }
        }
        for line in matrixLines() {
            let fields = line.split(separator: ";").map(String.init)
            let bad = fields.contains { field in
                field == AppStoreLayoutDisposition.truncatedViolation.rawValue || field == "contrastViolation"
                    || TouchViolation.allCases.contains { field.contains($0.rawValue) }
                    || HygieneViolation.allCases.contains { field.contains($0.rawValue) }
            }
            if bad { issues.append("matrix: \(line)") }
        }
        if digest(matrixLines()) != Registry.matrixDigest { issues.append("matrix: digest differs") }
        issues.append(contentsOf: standardCaseMismatches())
        return issues
    }
}
