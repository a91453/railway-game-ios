// Decision 1524 (TRILINGUAL-RAIL-GLOSSARY-HYGIENE-CONTRACT): the stateless
// checks of ``TrilingualRailGlossarySpec``. Every function is pure: the same
// input gives the same findings in the same order on every platform. Text is
// read as Unicode scalars, the way the Python audit reads code points, so the
// two agree on every index and width.

/// One player-facing string in the three languages, with the region it
/// speaks of and the slot that shows it.
public struct TrilingualCopyBundle: Codable, Hashable, Sendable {
    public let key: String
    public let region: RailRegion
    public let slot: SlotBudget
    public let zhHant: String
    public let ja: String
    public let en: String

    public init(key: String, region: RailRegion, slot: SlotBudget, zhHant: String, ja: String, en: String) {
        self.key = key
        self.region = region
        self.slot = slot
        self.zhHant = zhHant
        self.ja = ja
        self.en = en
    }

    public func text(_ language: AppLanguage) -> String {
        switch language {
        case .zhHant: zhHant
        case .ja: ja
        case .en: en
        }
    }
}

/// One problem a rule found.
public struct HygieneFinding: Codable, Hashable, Sendable {
    public let severity: HygieneSeverity
    public let ruleCode: LanguageHygieneRule
    /// `nil` for a finding about a glossary entry or a batch as a whole.
    public let language: AppLanguage?
    /// The string's key, or the glossary entry's id.
    public let key: String
    public let matchedToken: String
    public let suggestion: String?
    public let message: String

    public init(
        ruleCode: LanguageHygieneRule, language: AppLanguage?, key: String,
        matchedToken: String, suggestion: String?, message: String
    ) {
        severity = ruleCode.severity
        self.ruleCode = ruleCode
        self.language = language
        self.key = key
        self.matchedToken = matchedToken
        self.suggestion = suggestion
        self.message = message
    }

    /// `rule@language:token`, `-` standing for no language: the form of
    /// ``ReferenceCase/expected``.
    public var signature: String {
        "\(ruleCode.rawValue)@\(language?.rawValue ?? "-"):\(matchedToken)"
    }
}

/// The findings of a batch of strings and what they add up to.
public struct HygieneAuditReport: Codable, Hashable, Sendable {
    public let totalBundles: Int
    /// Strings with no error (warnings allowed).
    public let compliantBundles: Int
    public let errorCount: Int
    public let warningCount: Int
    /// Findings per ``LanguageHygieneRule`` raw value.
    public let countsByRule: [String: Int]
    /// Findings per ``AppLanguage`` raw value; `-` for findings of no language.
    public let countsByLanguage: [String: Int]
    /// Compliant strings per ten thousand, rounded down.
    public let complianceBasisPoints: Int
    public let findings: [HygieneFinding]

    public var complianceRatePercent: Double { Double(complianceBasisPoints) / 100 }

    /// No error in the glossary or in any string, and at least one string.
    public var isReleaseReady: Bool { totalBundles > 0 && errorCount == 0 }
}

public enum TrilingualRailGlossaryValidator {
    typealias Scalars = [Unicode.Scalar]
    private typealias Spec = TrilingualRailGlossarySpec

    // MARK: Width

    /// East Asian display width: wide characters 2, combining and zero-width
    /// characters and control characters 0, everything else 1.
    public static func displayWidthUnits(of text: String) -> Int {
        text.unicodeScalars.reduce(0) { $0 + width($1) }
    }

    static func width(_ scalar: Unicode.Scalar) -> Int {
        let value = scalar.value
        if isControl(value) { return 0 }
        if Spec.zeroWidthRanges.contains(where: { $0.contains(value) }) { return 0 }
        if Spec.wideRanges.contains(where: { $0.contains(value) }) { return 2 }
        return 1
    }

    // MARK: Lookups

    public static func lookupCanonicalTerm(id: String, language: AppLanguage, in glossary: [GlossaryEntry]) -> String? {
        glossary.first { $0.id == id }?.term(language)
    }

    /// The word to write instead of `term` in `language` for a string of
    /// `region`: the canonical term of a glossary entry that prohibits it,
    /// else the Taiwanese form of a Simplified or non-local word, else
    /// `term` with its Simplified characters converted. `nil` when there is
    /// nothing to replace.
    public static func suggestReplacement(
        for term: String, language: AppLanguage, region: RailRegion, in glossary: [GlossaryEntry]
    ) -> String? {
        let folded = fold(scalars(term))
        for entry in glossary where entry.applies(to: region) {
            if entry.prohibitedAliases.aliases(language).contains(where: { fold(scalars($0)) == folded }) {
                return entry.term(language)
            }
        }
        if language == .zhHant, let hit = Spec.simplifiedTerms.first(where: { $0.token == term }) {
            return hit.suggestion
        }
        if let hit = Spec.nonLocalTerms.first(where: {
            $0.language == language && $0.token == term && $0.flaggedRegions.contains(region)
        }) {
            return hit.suggestion
        }
        if language == .zhHant {
            let source = scalars(term)
            let converted = source.map { simplifiedMap[$0.value].flatMap { Unicode.Scalar($0) } ?? $0 }
            if converted != source { return string(converted[...]) }
        }
        return nil
    }

    // MARK: The glossary

    /// Checks the glossary itself: ids, empty terms, widths, aliases that
    /// would fire on canonical text, canonical terms that break a rule, and
    /// that every region and category has entries.
    public static func validateGlossaryCatalog(_ glossary: [GlossaryEntry]) -> [HygieneFinding] {
        var findings: [HygieneFinding] = []
        var seen: Set<String> = []
        for entry in glossary {
            if !isWellFormedId(entry.id, region: entry.region) {
                findings.append(HygieneFinding(
                    ruleCode: .malformedEntryId, language: nil, key: entry.id, matchedToken: entry.id,
                    suggestion: nil, message: "Id must be snake_case and start with \"\(entry.region.idPrefix)\"."))
            }
            if !seen.insert(entry.id).inserted {
                findings.append(HygieneFinding(
                    ruleCode: .duplicateEntryId, language: nil, key: entry.id, matchedToken: entry.id,
                    suggestion: nil, message: "Id is used by an earlier entry."))
            }
            let regions = entry.region == .universal ? RailRegion.allCases : [entry.region]
            for language in AppLanguage.allCases {
                let term = scalars(entry.term(language))
                if isBlank(term) {
                    findings.append(HygieneFinding(
                        ruleCode: .emptyCanonicalTerm, language: language, key: entry.id, matchedToken: "",
                        suggestion: nil, message: "Canonical term is empty."))
                }
                let termWidth = displayWidthUnits(of: entry.term(language))
                if entry.maxDisplayWidthUnits <= 0 || termWidth > entry.maxDisplayWidthUnits {
                    findings.append(HygieneFinding(
                        ruleCode: .entryWidthOverflow, language: language, key: entry.id,
                        matchedToken: "\(termWidth)/\(entry.maxDisplayWidthUnits)",
                        suggestion: nil, message: "Canonical term is wider than the entry allows."))
                }
                findings += aliasConflicts(entry, language: language, regions: regions, glossary: glossary)
                var reported: Set<String> = []
                for region in regions where !isBlank(term) {
                    for finding in textFindings(term, language: language, region: region, allowsLineBreaks: false, key: entry.id)
                    where reported.insert(finding.signature).inserted {
                        findings.append(HygieneFinding(
                            ruleCode: .canonicalHygiene, language: language, key: entry.id,
                            matchedToken: "\(finding.ruleCode.rawValue):\(finding.matchedToken)",
                            suggestion: finding.suggestion, message: "Canonical term breaks a rule: \(finding.message)"))
                    }
                }
            }
        }
        for region in RailRegion.allCases where !glossary.contains(where: { $0.region == region }) {
            findings.append(HygieneFinding(
                ruleCode: .coverageGap, language: nil, key: "glossary", matchedToken: region.rawValue,
                suggestion: nil, message: "No entry for this region."))
        }
        for category in GlossaryCategory.allCases where !glossary.contains(where: { $0.category == category }) {
            findings.append(HygieneFinding(
                ruleCode: .coverageGap, language: nil, key: "glossary", matchedToken: category.rawValue,
                suggestion: nil, message: "No entry for this category."))
        }
        if glossary.count < Spec.minimumEntryCount {
            findings.append(HygieneFinding(
                ruleCode: .coverageGap, language: nil, key: "glossary",
                matchedToken: "entries:\(glossary.count)/\(Spec.minimumEntryCount)",
                suggestion: nil, message: "Fewer entries than the glossary needs."))
        }
        return sorted(findings)
    }

    private static func aliasConflicts(
        _ entry: GlossaryEntry, language: AppLanguage, regions: [RailRegion], glossary: [GlossaryEntry]
    ) -> [HygieneFinding] {
        var findings: [HygieneFinding] = []
        var seenAliases: Set<[UInt32]> = []
        for alias in entry.prohibitedAliases.aliases(language) {
            let token = scalars(alias)
            if isBlank(token) {
                findings.append(HygieneFinding(
                    ruleCode: .aliasConflict, language: language, key: entry.id, matchedToken: alias,
                    suggestion: nil, message: "Alias is empty."))
                continue
            }
            if !seenAliases.insert(fold(token)).inserted {
                findings.append(HygieneFinding(
                    ruleCode: .aliasConflict, language: language, key: entry.id, matchedToken: alias,
                    suggestion: nil, message: "Alias is listed twice."))
                continue
            }
            let clash = glossary.first { other in
                regions.contains { other.applies(to: $0) }
                    && !occurrences(of: token, in: scalars(other.term(language)), caseSensitive: false).isEmpty
            }
            if let clash {
                findings.append(HygieneFinding(
                    ruleCode: .aliasConflict, language: language, key: entry.id, matchedToken: alias,
                    suggestion: nil, message: "Alias matches the canonical term of \(clash.id)."))
            }
        }
        return findings
    }

    // MARK: Strings

    /// Checks one three-language string against every copy rule.
    public static func validateCopyBundle(_ bundle: TrilingualCopyBundle, against glossary: [GlossaryEntry]) -> [HygieneFinding] {
        var findings: [HygieneFinding] = []
        var parsed: [AppLanguage: Placeholders] = [:]
        for language in AppLanguage.allCases {
            let text = scalars(bundle.text(language))
            if isBlank(text) {
                findings.append(HygieneFinding(
                    ruleCode: .emptyText, language: language, key: bundle.key, matchedToken: "",
                    suggestion: nil, message: "Text is empty or only white space."))
                continue
            }
            parsed[language] = parsePlaceholders(text)
            findings += textFindings(
                text, language: language, region: bundle.region,
                allowsLineBreaks: bundle.slot.allowsLineBreaks, key: bundle.key)
            findings += aliasFindings(text, language: language, region: bundle.region, key: bundle.key, glossary: glossary)
            findings += widthFindings(bundle.text(language), language: language, slot: bundle.slot, key: bundle.key)
        }
        if let reference = parsed[.zhHant] {
            for language in [AppLanguage.ja, .en] {
                if let target = parsed[language] {
                    findings += placeholderFindings(reference: reference, target: target, language: language, key: bundle.key)
                }
            }
        }
        return sorted(findings)
    }

    /// Checks the glossary and every string, and adds the findings up.
    public static func validateBatch(_ bundles: [TrilingualCopyBundle], against glossary: [GlossaryEntry]) -> HygieneAuditReport {
        var findings = validateGlossaryCatalog(glossary)
        var compliant = 0
        var seenKeys: Set<String> = []
        for bundle in bundles {
            var own = validateCopyBundle(bundle, against: glossary)
            if !seenKeys.insert(bundle.key).inserted {
                own.append(HygieneFinding(
                    ruleCode: .duplicateCopyKey, language: nil, key: bundle.key, matchedToken: bundle.key,
                    suggestion: nil, message: "Key is used by an earlier string."))
            }
            if !own.contains(where: { $0.severity == .error }) { compliant += 1 }
            findings += own
        }
        var byRule: [String: Int] = [:]
        var byLanguage: [String: Int] = [:]
        for finding in findings {
            byRule[finding.ruleCode.rawValue, default: 0] += 1
            byLanguage[finding.language?.rawValue ?? "-", default: 0] += 1
        }
        return HygieneAuditReport(
            totalBundles: bundles.count,
            compliantBundles: compliant,
            errorCount: findings.count(where: { $0.severity == .error }),
            warningCount: findings.count(where: { $0.severity == .warning }),
            countsByRule: byRule,
            countsByLanguage: byLanguage,
            complianceBasisPoints: bundles.isEmpty ? 0 : compliant * 10_000 / bundles.count,
            findings: findings)
    }

    // MARK: The rules on one text

    /// Every rule that reads one text on its own, apart from empty text,
    /// aliases and width.
    private static func textFindings(
        _ text: Scalars, language: AppLanguage, region: RailRegion, allowsLineBreaks: Bool, key: String
    ) -> [HygieneFinding] {
        var findings: [HygieneFinding] = []
        func add(_ rule: LanguageHygieneRule, _ token: String, _ suggestion: String?, _ message: String) {
            findings.append(HygieneFinding(
                ruleCode: rule, language: language, key: key, matchedToken: token,
                suggestion: suggestion, message: message))
        }
        let placeholders = parsePlaceholders(text)

        var controls: [UInt32] = []
        for scalar in text where isControl(scalar.value) && !(allowsLineBreaks && scalar.value == 0x0A) {
            if !controls.contains(scalar.value) { controls.append(scalar.value) }
        }
        for value in controls {
            add(.controlCharacter, codePoint(value), nil, "Control character in player text.")
        }

        for token in Spec.debugTokens where !occurrences(of: scalars(token.token), in: text, caseSensitive: token.caseSensitive).isEmpty {
            add(.debugToken, token.token, nil, "Developer word in player text.")
        }
        for item in placeholders.printf where item.conversion == "s" || item.conversion == "S" {
            add(.debugToken, item.token, "%@", "C string format specifier; it is never filled with a Swift string.")
        }
        for token in placeholders.numericBraces {
            add(.debugToken, token, nil, "Unfilled numbered variable.")
        }

        if language == .zhHant {
            var masked = text
            for term in Spec.simplifiedTerms {
                let token = scalars(term.token)
                let starts = occurrences(of: token, in: masked, caseSensitive: true)
                guard !starts.isEmpty else { continue }
                add(.simplifiedChinese, term.token, term.suggestion, "Simplified Chinese word; write \(term.suggestion).")
                for start in starts {
                    for offset in 0..<token.count { masked[start + offset] = maskScalar }
                }
            }
            var characters: [Unicode.Scalar] = []
            for scalar in masked where simplifiedMap[scalar.value] != nil && !characters.contains(scalar) {
                characters.append(scalar)
            }
            for scalar in characters {
                let traditional = simplifiedMap[scalar.value].flatMap { Unicode.Scalar($0) }.map { String($0) }
                add(.simplifiedChinese, String(scalar), traditional, "Simplified Chinese character.")
            }
        }

        for term in Spec.nonLocalTerms where term.language == language && term.flaggedRegions.contains(region) {
            if !occurrences(of: scalars(term.token), in: text, caseSensitive: true).isEmpty {
                add(.nonLocalTerm, term.token, term.suggestion, "Not the local word; write \(term.suggestion).")
            }
        }

        if language == .en, let run = firstRun(in: text, where: { width($0) == 2 }) {
            add(.untranslatedScript, run, nil, "Chinese or Japanese characters in English text.")
        }
        if language == .zhHant, let run = firstRun(in: text, where: { isKana($0.value) }) {
            add(.untranslatedKana, run, nil, "Kana in Traditional Chinese text.")
        }

        if let problem = bracketProblem(text) {
            add(.unbalancedBracket, String(problem), nil, "Bracket without its partner.")
        }

        if let first = text.first, isWhitespace(first.value) {
            add(.edgeWhitespace, String(first), nil, "Leading white space.")
        }
        if let last = text.last, isWhitespace(last.value) {
            add(.edgeWhitespace, String(last), nil, "Trailing white space.")
        }
        if !occurrences(of: scalars("  "), in: text, caseSensitive: true).isEmpty {
            add(.doubleSpace, "  ", " ", "Two spaces in a row.")
        }

        if language != .en {
            let pairs = punctuationMap(language)
            var punctuation: [Unicode.Scalar] = []
            for index in text.indices.dropFirst() where pairs[text[index].value] != nil && width(text[index - 1]) == 2 {
                if !punctuation.contains(text[index]) { punctuation.append(text[index]) }
            }
            for scalar in punctuation {
                let full = pairs[scalar.value].flatMap { Unicode.Scalar($0) }.map { String($0) }
                add(.halfWidthPunctuation, String(scalar), full, "Half-width punctuation after a wide character.")
            }

            var fullWidth: [Unicode.Scalar] = []
            for scalar in text where isFullWidthAlphanumeric(scalar.value) && !fullWidth.contains(scalar) {
                fullWidth.append(scalar)
            }
            for scalar in fullWidth {
                let half = Unicode.Scalar(scalar.value - 0xFEE0).map { String($0) }
                add(.fullWidthAlphanumeric, String(scalar), half, "Full-width letter or digit; write it half-width.")
            }
        }

        if language == .ja {
            let numericEnds = Dictionary(
                placeholders.printf.filter { numericConversions.contains($0.conversion) }.map { ($0.end, $0.token) },
                uniquingKeysWith: { first, _ in first })
            var tokens: [String] = []
            for index in text.indices where text[index] == " " && index > 0 && index + 1 < text.count && width(text[index + 1]) == 2 {
                var before: String?
                if let token = numericEnds[index] {
                    before = token
                } else if isDigit(text[index - 1].value) {
                    var start = index - 1
                    while start > 0, isDigit(text[start - 1].value) { start -= 1 }
                    before = string(text[start..<index])
                }
                if let before {
                    let token = "\(before) \(String(text[index + 1]))"
                    if !tokens.contains(token) { tokens.append(token) }
                }
            }
            for token in tokens {
                add(.numberUnitSpacing, token, token.replacingSpaces(), "Japanese writes no space between a number and its unit.")
            }
        }
        return findings
    }

    private static func aliasFindings(
        _ text: Scalars, language: AppLanguage, region: RailRegion, key: String, glossary: [GlossaryEntry]
    ) -> [HygieneFinding] {
        var findings: [HygieneFinding] = []
        for entry in glossary where entry.applies(to: region) {
            for alias in entry.prohibitedAliases.aliases(language) where !isCoveredByScriptRules(alias, language: language, region: region) {
                let token = scalars(alias)
                if !token.isEmpty, !occurrences(of: token, in: text, caseSensitive: false).isEmpty {
                    findings.append(HygieneFinding(
                        ruleCode: .prohibitedAlias, language: language, key: key, matchedToken: alias,
                        suggestion: entry.term(language), message: "Write \(entry.term(language)) (\(entry.id))."))
                }
            }
        }
        return findings
    }

    /// An alias the Simplified or non-local rule already reports.
    private static func isCoveredByScriptRules(_ alias: String, language: AppLanguage, region: RailRegion) -> Bool {
        let token = scalars(alias)
        if language == .zhHant, token.contains(where: { simplifiedMap[$0.value] != nil }) { return true }
        return Spec.nonLocalTerms.contains {
            $0.language == language && $0.flaggedRegions.contains(region)
                && !occurrences(of: scalars($0.token), in: token, caseSensitive: true).isEmpty
        }
    }

    private static func widthFindings(_ text: String, language: AppLanguage, slot: SlotBudget, key: String) -> [HygieneFinding] {
        let units = displayWidthUnits(of: text)
        let budget = slot.maxWidthUnits
        if units > budget {
            return [HygieneFinding(
                ruleCode: .displayWidthOverflow, language: language, key: key, matchedToken: "\(units)/\(budget)",
                suggestion: nil, message: "Wider than \(slot.rawValue) can show; it will be cut off.")]
        }
        if units * 10 > budget * 9 {
            return [HygieneFinding(
                ruleCode: .nearWidthBudget, language: language, key: key, matchedToken: "\(units)/\(budget)",
                suggestion: nil, message: "Within a tenth of what \(slot.rawValue) can show.")]
        }
        return []
    }

    // MARK: Placeholders

    struct Printf: Hashable {
        let token: String
        let start: Int
        /// The index just past the specifier.
        let end: Int
        let position: Int?
        let conversion: Unicode.Scalar
    }

    struct Placeholders: Hashable {
        var printf: [Printf] = []
        var named: [String] = []
        var numericBraces: [String] = []

        /// Positional specifiers by position, then the others in order.
        var printfSignature: [String] {
            let positional = printf.filter { $0.position != nil }.enumerated()
                .sorted { ($0.element.position ?? 0, $0.offset) < ($1.element.position ?? 0, $1.offset) }
                .map(\.element.token)
            return positional + printf.filter { $0.position == nil }.map(\.token)
        }
    }

    private static let conversions: Set<Unicode.Scalar> = Set("@dDiuUxXoOfFeEgGaAcCsSp".unicodeScalars)
    private static let numericConversions: Set<Unicode.Scalar> = Set("dDiuUxXoOfFeEgGaA".unicodeScalars)

    static func parsePlaceholders(_ text: Scalars) -> Placeholders {
        var result = Placeholders()
        let count = text.count
        var index = 0
        while index < count {
            let scalar = text[index]
            if scalar == "%" {
                if index + 1 < count, text[index + 1] == "%" {
                    index += 2
                    continue
                }
                var cursor = index + 1
                var position: Int?
                var probe = cursor
                var number = 0
                while probe < count, probe - cursor < 3, isDigit(text[probe].value) {
                    number = number * 10 + Int(text[probe].value - 0x30)
                    probe += 1
                }
                if probe > cursor, probe < count, text[probe].value == 0x24 {
                    position = number
                    cursor = probe + 1
                }
                while cursor < count, "-+0#".unicodeScalars.contains(text[cursor]) { cursor += 1 }
                while cursor < count, isDigit(text[cursor].value) { cursor += 1 }
                if cursor < count, text[cursor] == "." {
                    cursor += 1
                    while cursor < count, isDigit(text[cursor].value) { cursor += 1 }
                }
                if cursor + 1 < count,
                   (text[cursor] == "l" && text[cursor + 1] == "l") || (text[cursor] == "h" && text[cursor + 1] == "h") {
                    cursor += 2
                } else if cursor < count, "hlqztjL".unicodeScalars.contains(text[cursor]) {
                    cursor += 1
                }
                if cursor < count, conversions.contains(text[cursor]) {
                    result.printf.append(Printf(
                        token: string(text[index...cursor]), start: index, end: cursor + 1,
                        position: position, conversion: text[cursor]))
                    index = cursor + 1
                    continue
                }
                index += 1
                continue
            }
            if scalar == "{" {
                var cursor = index + 1
                if cursor < count, isIdentifierStart(text[cursor].value) {
                    cursor += 1
                    while cursor < count, isIdentifierStart(text[cursor].value) || isDigit(text[cursor].value) { cursor += 1 }
                    if cursor < count, text[cursor] == "}" {
                        result.named.append(string(text[index...cursor]))
                        index = cursor + 1
                        continue
                    }
                } else if cursor < count, isDigit(text[cursor].value) {
                    while cursor < count, isDigit(text[cursor].value) { cursor += 1 }
                    if cursor < count, text[cursor] == "}" {
                        result.numericBraces.append(string(text[index...cursor]))
                        index = cursor + 1
                        continue
                    }
                }
            }
            index += 1
        }
        return result
    }

    private static func placeholderFindings(
        reference: Placeholders, target: Placeholders, language: AppLanguage, key: String
    ) -> [HygieneFinding] {
        var findings: [HygieneFinding] = []
        func add(_ token: String, _ message: String) {
            findings.append(HygieneFinding(
                ruleCode: .placeholderMismatch, language: language, key: key, matchedToken: token,
                suggestion: nil, message: message))
        }
        let wanted = reference.printfSignature
        let found = target.printfSignature
        if wanted != found {
            var remaining = found
            var missing: [String] = []
            for token in wanted {
                if let at = remaining.firstIndex(of: token) {
                    remaining.remove(at: at)
                } else {
                    missing.append(token)
                }
            }
            for token in missing { add(token, "Placeholder of the Traditional Chinese text is missing.") }
            for token in remaining { add(token, "Placeholder the Traditional Chinese text does not have.") }
            if missing.isEmpty && remaining.isEmpty {
                add(found.joined(separator: " "), "Placeholders are in another order; number them (%1$@).")
            }
        }
        let wantedNames = Set(reference.named)
        let foundNames = Set(target.named)
        for token in wantedNames.subtracting(foundNames).sorted() {
            add(token, "Named placeholder of the Traditional Chinese text is missing.")
        }
        for token in foundNames.subtracting(wantedNames).sorted() {
            add(token, "Named placeholder the Traditional Chinese text does not have.")
        }
        return findings
    }

    // MARK: Helpers

    private static let maskScalar: Unicode.Scalar = "\u{25A1}"

    private static let simplifiedMap: [UInt32: UInt32] = {
        let values = Spec.simplifiedCharacterPairs.unicodeScalars.map(\.value)
        var map: [UInt32: UInt32] = [:]
        for index in stride(from: 0, to: values.count - 1, by: 2) {
            map[values[index]] = values[index + 1]
        }
        return map
    }()

    private static func pairMap(_ pairs: String) -> [UInt32: UInt32] {
        let values = pairs.unicodeScalars.map(\.value)
        var map: [UInt32: UInt32] = [:]
        for index in stride(from: 0, to: values.count - 1, by: 2) {
            map[values[index]] = values[index + 1]
        }
        return map
    }

    private static let zhHantPunctuation = pairMap(Spec.zhHantPunctuationPairs)
    private static let jaPunctuation = pairMap(Spec.jaPunctuationPairs)
    private static let closingBrackets = pairMap(Spec.bracketPairs)

    private static func punctuationMap(_ language: AppLanguage) -> [UInt32: UInt32] {
        language == .ja ? jaPunctuation : zhHantPunctuation
    }

    /// The first bracket that has no partner: a closing one that does not
    /// close the innermost open one, or the last one left open.
    private static func bracketProblem(_ text: Scalars) -> Unicode.Scalar? {
        let openers = Set(closingBrackets.keys)
        let closers = Set(closingBrackets.values)
        var stack: [Unicode.Scalar] = []
        for scalar in text {
            if openers.contains(scalar.value) {
                stack.append(scalar)
            } else if closers.contains(scalar.value) {
                guard let top = stack.last, closingBrackets[top.value] == scalar.value else { return scalar }
                stack.removeLast()
            }
        }
        return stack.last
    }

    private static func isWellFormedId(_ id: String, region: RailRegion) -> Bool {
        let values = id.unicodeScalars.map(\.value)
        guard let first = values.first, isLowercase(first), values.last != 0x5F else { return false }
        var previousUnderscore = false
        for value in values {
            if value == 0x5F {
                if previousUnderscore { return false }
                previousUnderscore = true
            } else if isLowercase(value) || isDigit(value) {
                previousUnderscore = false
            } else {
                return false
            }
        }
        let prefixes = RailRegion.allCases.map(\.idPrefix).filter { !$0.isEmpty }
        if region == .universal { return !prefixes.contains { id.hasPrefix($0) } }
        return id.hasPrefix(region.idPrefix) && id.count > region.idPrefix.count
    }

    /// The start of every match of `token` in `text`. A token that starts
    /// (ends) with an ASCII letter or digit matches only where the text has
    /// none just before (after) it; without `caseSensitive` ASCII case folds.
    static func occurrences(of token: Scalars, in text: Scalars, caseSensitive: Bool) -> [Int] {
        guard !token.isEmpty, token.count <= text.count else { return [] }
        let needle = caseSensitive ? token.map(\.value) : fold(token)
        let haystack = caseSensitive ? text.map(\.value) : fold(text)
        let checkStart = isASCIIAlphanumeric(needle[0])
        let checkEnd = isASCIIAlphanumeric(needle[needle.count - 1])
        var starts: [Int] = []
        for start in 0...(haystack.count - needle.count) where Array(haystack[start..<(start + needle.count)]) == needle {
            if checkStart, start > 0, isASCIIAlphanumeric(haystack[start - 1]) { continue }
            let after = start + needle.count
            if checkEnd, after < haystack.count, isASCIIAlphanumeric(haystack[after]) { continue }
            starts.append(start)
        }
        return starts
    }

    private static func firstRun(in text: Scalars, where predicate: (Unicode.Scalar) -> Bool) -> String? {
        guard let start = text.firstIndex(where: predicate) else { return nil }
        var end = start
        while end < text.count, predicate(text[end]) { end += 1 }
        return string(text[start..<end])
    }

    private static func sorted(_ findings: [HygieneFinding]) -> [HygieneFinding] {
        let ruleOrder = Dictionary(uniqueKeysWithValues: LanguageHygieneRule.allCases.enumerated().map { ($1, $0) })
        let languageOrder = Dictionary(uniqueKeysWithValues: AppLanguage.allCases.enumerated().map { ($1, $0) })
        func key(_ finding: HygieneFinding) -> (Int, Int, String) {
            (ruleOrder[finding.ruleCode] ?? 0, finding.language.flatMap { languageOrder[$0] } ?? -1, finding.key)
        }
        return findings.enumerated().sorted { lhs, rhs in
            let left = key(lhs.element)
            let right = key(rhs.element)
            if left.0 != right.0 { return left.0 < right.0 }
            if left.1 != right.1 { return left.1 < right.1 }
            if left.2 != right.2 { return left.2.unicodeScalars.lexicographicallyPrecedes(right.2.unicodeScalars) }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    static func scalars(_ text: String) -> Scalars { Array(text.unicodeScalars) }

    static func string(_ slice: ArraySlice<Unicode.Scalar>) -> String {
        var result = ""
        result.unicodeScalars.append(contentsOf: slice)
        return result
    }

    private static func fold(_ text: Scalars) -> [UInt32] {
        text.map { (0x41...0x5A).contains($0.value) ? $0.value + 0x20 : $0.value }
    }

    private static func codePoint(_ value: UInt32) -> String {
        let hex = String(value, radix: 16, uppercase: true)
        return "U+" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex
    }

    private static func isBlank(_ text: Scalars) -> Bool { text.allSatisfy { isWhitespace($0.value) } }
    private static func isWhitespace(_ value: UInt32) -> Bool { Spec.whitespaceScalars.contains(value) }
    private static func isControl(_ value: UInt32) -> Bool { value < 0x20 || (0x7F...0x9F).contains(value) }
    private static func isKana(_ value: UInt32) -> Bool { Spec.kanaRanges.contains { $0.contains(value) } }
    private static func isDigit(_ value: UInt32) -> Bool { (0x30...0x39).contains(value) }
    private static func isLowercase(_ value: UInt32) -> Bool { (0x61...0x7A).contains(value) }
    private static func isASCIIAlphanumeric(_ value: UInt32) -> Bool {
        isDigit(value) || isLowercase(value) || (0x41...0x5A).contains(value)
    }
    private static func isIdentifierStart(_ value: UInt32) -> Bool {
        isLowercase(value) || (0x41...0x5A).contains(value) || value == 0x5F
    }
    private static func isFullWidthAlphanumeric(_ value: UInt32) -> Bool {
        (0xFF10...0xFF19).contains(value) || (0xFF21...0xFF3A).contains(value) || (0xFF41...0xFF5A).contains(value)
    }
}

private extension String {
    func replacingSpaces() -> String {
        var result = ""
        result.unicodeScalars.append(contentsOf: unicodeScalars.filter { $0 != " " })
        return result
    }
}
