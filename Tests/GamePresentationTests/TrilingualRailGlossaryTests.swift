@testable import GamePresentation
import Foundation
import XCTest

/// Decision 1524: ``TrilingualRailGlossarySpec`` and
/// ``TrilingualRailGlossaryValidator``: the glossary's own consistency and
/// coverage, lookups and replacements for the four regions, the Simplified
/// and non-local word checks, placeholders, developer words, brackets and
/// spacing, display width, the batch report and its release gate, and the
/// reference cases the Python audit checks too.
final class TrilingualRailGlossaryTests: XCTestCase {
    private typealias Spec = TrilingualRailGlossarySpec
    private typealias Validator = TrilingualRailGlossaryValidator

    private let glossary = TrilingualRailGlossarySpec.entries

    private func bundle(
        _ key: String = "test.key", region: RailRegion = .taiwan, slot: SlotBudget = .alertBody,
        zh: String = "月台", ja: String = "ホーム", en: String = "Platform"
    ) -> TrilingualCopyBundle {
        TrilingualCopyBundle(key: key, region: region, slot: slot, zhHant: zh, ja: ja, en: en)
    }

    private func signatures(_ bundle: TrilingualCopyBundle) -> [String] {
        Validator.validateCopyBundle(bundle, against: glossary).map(\.signature)
    }

    private func entry(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> GlossaryEntry {
        try XCTUnwrap(Spec.entry(id: id), "no entry \(id)", file: file, line: line)
    }

    // MARK: The glossary

    func testBuiltInGlossaryHasNoFindings() {
        XCTAssertEqual(Validator.validateGlossaryCatalog(glossary).map(\.signature), [])
    }

    func testGlossaryCoversEveryRegionAndCategory() {
        XCTAssertGreaterThanOrEqual(glossary.count, Spec.minimumEntryCount)
        XCTAssertGreaterThanOrEqual(Spec.minimumEntryCount, 40)
        for region in RailRegion.allCases {
            XCTAssertTrue(glossary.contains { $0.region == region }, "\(region)")
        }
        for category in GlossaryCategory.allCases {
            XCTAssertTrue(glossary.contains { $0.category == category }, "\(category)")
        }
        for region in RailRegion.allCases where region != .universal {
            XCTAssertTrue(
                glossary.contains { $0.region == region && $0.category == .trainService },
                "\(region) has no service class")
        }
    }

    func testGlossaryIdsAreUniqueSnakeCaseWithRegionPrefix() {
        XCTAssertEqual(Set(glossary.map(\.id)).count, glossary.count)
        for entry in glossary {
            XCTAssertTrue(entry.id.hasPrefix(entry.region.idPrefix), entry.id)
            XCTAssertEqual(entry.id, entry.id.lowercased(), entry.id)
            for language in AppLanguage.allCases {
                XCTAssertLessThanOrEqual(
                    Validator.displayWidthUnits(of: entry.term(language)), entry.maxDisplayWidthUnits,
                    "\(entry.id) \(language)")
            }
        }
    }

    func testCatalogCheckerReportsBrokenEntries() throws {
        let good = try entry("platform")
        let broken = [
            GlossaryEntry(
                id: "Bad-Id", region: .universal, category: .operations, zhHant: "誤點", ja: "遅延", en: "Delay",
                prohibitedAliases: TrilingualAliases(zhHant: [], ja: [], en: []), maxDisplayWidthUnits: 6, notes: ""),
            GlossaryEntry(
                id: "tw_platform", region: .japan, category: .operations, zhHant: "月台", ja: "ホーム", en: "Platform",
                prohibitedAliases: TrilingualAliases(zhHant: [], ja: [], en: []), maxDisplayWidthUnits: 8, notes: ""),
            good,
            good,
            GlossaryEntry(
                id: "jp_empty", region: .japan, category: .operations, zhHant: " ", ja: "遅延", en: "Delay",
                prohibitedAliases: TrilingualAliases(zhHant: [], ja: [], en: ["Delay", "Late", "late"]),
                maxDisplayWidthUnits: 2, notes: ""),
            GlossaryEntry(
                id: "jp_dirty", region: .japan, category: .operations, zhHant: "换乘 TODO", ja: "遅延", en: "Delay",
                prohibitedAliases: TrilingualAliases(zhHant: [], ja: [], en: []), maxDisplayWidthUnits: 20, notes: ""),
        ]
        let found = Validator.validateGlossaryCatalog(broken)
        let byRule = Dictionary(grouping: found, by: \.ruleCode)
        XCTAssertEqual(byRule[.malformedEntryId]?.map(\.key), ["Bad-Id", "tw_platform"])
        XCTAssertEqual(byRule[.duplicateEntryId]?.map(\.key), ["platform"])
        XCTAssertEqual(byRule[.emptyCanonicalTerm]?.map(\.signature), ["emptyCanonicalTerm@zhHant:"])
        XCTAssertEqual(byRule[.entryWidthOverflow]?.map(\.signature), ["entryWidthOverflow@ja:4/2", "entryWidthOverflow@en:5/2"])
        // "Delay" is the entry's own canonical term; "late" repeats "Late" once case folds.
        XCTAssertEqual(byRule[.aliasConflict]?.map(\.matchedToken), ["Delay", "late"])
        XCTAssertEqual(
            Set(byRule[.canonicalHygiene]?.map(\.matchedToken) ?? []),
            ["simplifiedChinese:换乘", "debugToken:TODO"])
        XCTAssertEqual(
            Set(byRule[.coverageGap]?.map(\.matchedToken) ?? []),
            ["taiwan", "hongKong", "finland", "trainService", "infrastructure", "ticketing", "entries:6/40"])
        XCTAssertTrue(found.allSatisfy { $0.severity == .error })
    }

    // MARK: Lookups and replacements

    func testTaiwanLookupsAndReplacements() {
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "tw_thsr", language: .zhHant, in: glossary), "台灣高鐵")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "tw_taipei_metro", language: .zhHant, in: glossary), "台北捷運")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "transfer", language: .zhHant, in: glossary), "轉乘")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "tw_tze_chiang_limited_express", language: .en, in: glossary),
                       "Tze-Chiang Limited Express")
        XCTAssertNil(Validator.lookupCanonicalTerm(id: "tw_missing", language: .en, in: glossary))
        XCTAssertEqual(Validator.suggestReplacement(for: "高铁", language: .zhHant, region: .taiwan, in: glossary), "高鐵")
        XCTAssertEqual(Validator.suggestReplacement(for: "台北地鐵", language: .zhHant, region: .taiwan, in: glossary), "台北捷運")
        XCTAssertEqual(Validator.suggestReplacement(for: "換乘", language: .zhHant, region: .taiwan, in: glossary), "轉乘")
        XCTAssertEqual(Validator.suggestReplacement(for: "自强号", language: .zhHant, region: .taiwan, in: glossary), "自強號")
        XCTAssertEqual(Validator.suggestReplacement(for: "taiwan bullet train", language: .en, region: .taiwan, in: glossary),
                       "Taiwan High Speed Rail")
        XCTAssertNil(Validator.suggestReplacement(for: "台灣高鐵", language: .zhHant, region: .taiwan, in: glossary))
    }

    func testJapanLookupsAndReplacements() {
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "jp_shinkansen", language: .en, in: glossary), "Shinkansen")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "jp_limited_express", language: .ja, in: glossary), "特急")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "jp_local", language: .ja, in: glossary), "普通")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "ticket_gate", language: .ja, in: glossary), "改札")
        XCTAssertEqual(Validator.suggestReplacement(for: "Bullet Train", language: .en, region: .japan, in: glossary), "Shinkansen")
        XCTAssertEqual(Validator.suggestReplacement(for: "特快", language: .zhHant, region: .japan, in: glossary), "特急")
        XCTAssertEqual(Validator.suggestReplacement(for: "検票口", language: .ja, region: .japan, in: glossary), "改札")
        XCTAssertEqual(Validator.suggestReplacement(for: "鈍行", language: .ja, region: .japan, in: glossary), "普通")
        XCTAssertEqual(Validator.suggestReplacement(for: "鐵", language: .ja, region: .japan, in: glossary), "鉄")
        // A Japanese alias does not apply to a Taiwan string.
        XCTAssertNil(Validator.suggestReplacement(for: "Bullet Train", language: .en, region: .taiwan, in: glossary))
    }

    func testHongKongLookupsAndReplacements() {
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "hk_mtr", language: .zhHant, in: glossary), "港鐵")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "hk_airport_express", language: .zhHant, in: glossary), "機場快綫")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "hk_interchange_station", language: .zhHant, in: glossary), "轉車站")
        XCTAssertEqual(Validator.suggestReplacement(for: "MRT", language: .en, region: .hongKong, in: glossary), "MTR")
        XCTAssertEqual(Validator.suggestReplacement(for: "機場快線", language: .zhHant, region: .hongKong, in: glossary), "機場快綫")
        XCTAssertEqual(Validator.suggestReplacement(for: "輕軌", language: .zhHant, region: .hongKong, in: glossary), "輕鐵")
        // Taipei's metro is the MRT, and Taiwan's light rail is 輕軌.
        XCTAssertNil(Validator.suggestReplacement(for: "MRT", language: .en, region: .taiwan, in: glossary))
        XCTAssertNil(Validator.suggestReplacement(for: "輕軌", language: .zhHant, region: .taiwan, in: glossary))
        // 綫 is right in Hong Kong only.
        XCTAssertEqual(Validator.suggestReplacement(for: "綫", language: .zhHant, region: .taiwan, in: glossary), "線")
        XCTAssertNil(Validator.suggestReplacement(for: "綫", language: .zhHant, region: .hongKong, in: glossary))
    }

    func testFinlandLookupsAndReplacements() {
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "fi_vr", language: .en, in: glossary), "VR")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "fi_intercity", language: .en, in: glossary), "InterCity")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "fi_pendolino", language: .ja, in: glossary), "ペンドリーノ")
        XCTAssertEqual(Validator.lookupCanonicalTerm(id: "fi_commuter_train", language: .zhHant, in: glossary), "區域列車")
        XCTAssertEqual(Validator.suggestReplacement(for: "Inter City", language: .en, region: .finland, in: glossary), "InterCity")
        XCTAssertEqual(Validator.suggestReplacement(for: "擺式列車", language: .zhHant, region: .finland, in: glossary),
                       "Pendolino 傾斜式列車")
        XCTAssertEqual(Validator.suggestReplacement(for: "ペンドリノ", language: .ja, region: .finland, in: glossary), "ペンドリーノ")
        XCTAssertEqual(Validator.suggestReplacement(for: "市郊列車", language: .zhHant, region: .finland, in: glossary), "區域列車")
    }

    // MARK: Simplified and non-local words

    func testSimplifiedWordsAndCharactersAreCaught() throws {
        let found = Validator.validateCopyBundle(
            bundle(zh: "高铁列车即将进站，请往检票口"), against: glossary)
        let simplified = found.filter { $0.ruleCode == .simplifiedChinese }
        XCTAssertEqual(simplified.map(\.matchedToken), ["高铁", "进站", "检票", "列车", "将", "请"])
        XCTAssertEqual(simplified.map(\.suggestion), ["高鐵", "進站", "驗票", "列車", "將", "請"])
        XCTAssertTrue(simplified.allSatisfy { $0.severity == .error && $0.language == .zhHant })
        // The Simplified alias 检票口 is left to the Simplified rule, not reported twice.
        XCTAssertFalse(found.contains { $0.ruleCode == .prohibitedAlias })
        // A word is reported once; its characters are not reported again.
        XCTAssertEqual(
            signatures(bundle(zh: "这列车厢没有座位")),
            ["simplifiedChinese@zhHant:车厢", "simplifiedChinese@zhHant:这", "simplifiedChinese@zhHant:没"])
    }

    func testCorrectTraditionalChineseHasNoFalsePositives() {
        let texts = [
            "台灣高鐵往左營的列車即將進站，請至第 2 月台候車。",
            "自強號在七堵機務段整備後折返，誤點 5 分鐘。",
            "後龍站單線交會，區間車在此待避。",
            "悠遊卡轉乘優惠：捷運轉公車折抵 8 元。",
            "臺北車站的驗票閘門旁有無障礙電梯與候車室。",
            "里程 12 公里，系統維修干擾已排除，准點率提升。",
        ]
        for text in texts {
            let found = Validator.validateCopyBundle(bundle(zh: text), against: glossary).filter { $0.language == .zhHant }
            XCTAssertEqual(found.map(\.signature), [], text)
        }
    }

    func testNonLocalWordsDependOnRegion() {
        XCTAssertEqual(signatures(bundle(region: .taiwan, zh: "搭地鐵到台北")), ["nonLocalTerm@zhHant:地鐵"])
        XCTAssertEqual(signatures(bundle(region: .hongKong, zh: "搭地鐵到中環")), [])
        XCTAssertEqual(signatures(bundle(region: .taiwan, zh: "東鐵綫")), ["nonLocalTerm@zhHant:綫"])
        XCTAssertEqual(signatures(bundle(region: .hongKong, zh: "東鐵綫")), [])
        XCTAssertEqual(signatures(bundle(region: .japan, zh: "在東京駅換乘")),
                       ["nonLocalTerm@zhHant:換乘", "nonLocalTerm@zhHant:駅"])
        XCTAssertEqual(signatures(bundle(region: .japan, ja: "東京驛で乗り換え")), ["nonLocalTerm@ja:驛"])
    }

    func testProhibitedAliasesCarryTheCanonicalTerm() throws {
        let found = Validator.validateCopyBundle(
            bundle(region: .hongKong, zh: "搭機場快線", ja: "空港快速に乗る", en: "Take the AEL"), against: glossary)
        XCTAssertEqual(found.map(\.signature), [
            "prohibitedAlias@zhHant:機場快線", "prohibitedAlias@ja:空港快速", "prohibitedAlias@en:AEL",
        ])
        XCTAssertEqual(found.map(\.suggestion), ["機場快綫", "エアポート・エクスプレス", "Airport Express"])
        // English aliases match whole words in any case, not inside other words.
        XCTAssertEqual(signatures(bundle(region: .hongKong, en: "the mrt line")), ["prohibitedAlias@en:MRT"])
        XCTAssertEqual(signatures(bundle(region: .hongKong, en: "SMRTX")), [])
    }

    // MARK: Placeholders

    func testPlaceholderMissingExtraAndTypeMismatch() {
        XCTAssertEqual(
            signatures(bundle(zh: "%@ 誤點 %lld 分鐘", ja: "%@ 遅延", en: "%@ delayed %lld min %@")),
            ["placeholderMismatch@ja:%lld", "placeholderMismatch@en:%@"])
        XCTAssertEqual(
            signatures(bundle(zh: "第 %lld 月台", ja: "%@番線", en: "Platform %d")),
            ["placeholderMismatch@ja:%lld", "placeholderMismatch@ja:%@",
             "placeholderMismatch@en:%lld", "placeholderMismatch@en:%d"])
        XCTAssertEqual(
            signatures(bundle(zh: "%.1f 公里", ja: "%.2fキロ", en: "%.1f km")),
            ["placeholderMismatch@ja:%.1f", "placeholderMismatch@ja:%.2f"])
    }

    func testPlaceholderOrderAndNamedPlaceholders() {
        XCTAssertEqual(
            signatures(bundle(zh: "%@ 往 %@", ja: "%@発%@行き", en: "%@ to %@")), [])
        XCTAssertEqual(
            signatures(bundle(zh: "%1$@ 往 %2$@", ja: "%2$@行き%1$@発", en: "%1$@ to %2$@")), [])
        XCTAssertEqual(
            signatures(bundle(zh: "{station} 第 {track} 月台", ja: "{station}{track}番線", en: "Track {track} at {station}")),
            [])
        XCTAssertEqual(
            signatures(bundle(zh: "{station} 到了", ja: "{station}{station}", en: "{Station} arrived")),
            ["placeholderMismatch@en:{station}", "placeholderMismatch@en:{Station}"])
        // A literal percent sign and "%%" are not placeholders.
        XCTAssertEqual(signatures(bundle(zh: "準點率 98%", ja: "定時率98%%", en: "98% on time")), [])
    }

    // MARK: Developer words, brackets, spacing

    func testDebugTokensAreCaught() {
        XCTAssertEqual(
            signatures(bundle(zh: "TBD 站名", ja: "Optional(\"東京\")", en: "Fare: nil")),
            ["debugToken@zhHant:TBD", "debugToken@ja:Optional(", "debugToken@en:nil"])
        XCTAssertEqual(signatures(bundle(en: "Placeholder text")), ["debugToken@en:placeholder"])
        XCTAssertEqual(signatures(bundle(zh: "%s 站", ja: "%s駅", en: "%s station")),
                       ["debugToken@zhHant:%s", "debugToken@ja:%s", "debugToken@en:%s"])
        XCTAssertEqual(signatures(bundle(en: "Value undefined, NaN km")), ["debugToken@en:NaN", "debugToken@en:undefined"])
        // Whole words only: Nangang and Nan'ao are station names, "Nil" and "todo" are not tokens.
        XCTAssertEqual(signatures(bundle(en: "Nangang to Nan'ao, Nil todo")), [])
    }

    func testBracketsAndWhitespace() {
        XCTAssertEqual(signatures(bundle(zh: "「月台」（2）【轉乘】")), [])
        XCTAssertEqual(signatures(bundle(zh: "「月台」」")), ["unbalancedBracket@zhHant:」"])
        XCTAssertEqual(signatures(bundle(zh: "（月台")), ["unbalancedBracket@zhHant:（"])
        XCTAssertEqual(signatures(bundle(en: "Platform [2)")), ["unbalancedBracket@en:)"])
        XCTAssertEqual(signatures(bundle(en: "Platform  2 ")),
                       ["edgeWhitespace@en: ", "doubleSpace@en:  "])
        XCTAssertEqual(signatures(bundle(zh: "\u{3000}月台")), ["edgeWhitespace@zhHant:\u{3000}"])
        let warnings = Validator.validateCopyBundle(bundle(en: " Platform"), against: glossary)
        XCTAssertEqual(warnings.map(\.severity), [.warning])
    }

    func testControlCharactersAndLineBreaks() {
        XCTAssertEqual(signatures(bundle(slot: .alertBody, en: "Platform 2\nTrack 3")), [])
        XCTAssertEqual(signatures(bundle(slot: .sheetTitle, en: "Platform 2\nTrack 3")), ["controlCharacter@en:U+000A"])
        XCTAssertEqual(signatures(bundle(en: "Platform\u{0000}2")), ["controlCharacter@en:U+0000"])
        XCTAssertEqual(signatures(bundle(en: "Platform\u{0085}2")), ["controlCharacter@en:U+0085"])
    }

    func testPunctuationFullWidthAndNumberSpacing() {
        XCTAssertEqual(signatures(bundle(zh: "列車抵達:請下車?")),
                       ["halfWidthPunctuation@zhHant::", "halfWidthPunctuation@zhHant:?"])
        let ja = Validator.validateCopyBundle(bundle(ja: "東京,大阪"), against: glossary)
        XCTAssertEqual(ja.map(\.suggestion), ["、"])
        XCTAssertEqual(signatures(bundle(zh: "第２月台")), ["fullWidthAlphanumeric@zhHant:２"])
        XCTAssertEqual(signatures(bundle(zh: "%lld 分鐘", ja: "%lld 分", en: "%lld min")), ["numberUnitSpacing@ja:%lld 分"])
        XCTAssertEqual(signatures(bundle(zh: "%@ 站", ja: "%@ 駅", en: "%@ station")), [])
        XCTAssertEqual(signatures(bundle(ja: "12 番線")), ["numberUnitSpacing@ja:12 番"])
        // Traditional Chinese keeps its space between a number and a word.
        XCTAssertEqual(signatures(bundle(zh: "第 12 月台")), [])
    }

    func testUntranslatedScripts() {
        XCTAssertEqual(signatures(bundle(en: "Platform 月台")), ["untranslatedScript@en:月台"])
        XCTAssertEqual(signatures(bundle(zh: "ホーム 2")), ["untranslatedKana@zhHant:ホーム"])
        // Japanese may hold Latin letters (MRT, IC) and Chinese may hold kanji place names.
        XCTAssertEqual(signatures(bundle(zh: "東京", ja: "台北MRT", en: "Tokyo")), [])
    }

    // MARK: Width

    func testDisplayWidthUnits() {
        XCTAssertEqual(Validator.displayWidthUnits(of: "Platform"), 8)
        XCTAssertEqual(Validator.displayWidthUnits(of: "月台"), 4)
        XCTAssertEqual(Validator.displayWidthUnits(of: "ホーム"), 6)
        XCTAssertEqual(Validator.displayWidthUnits(of: "IC 交通卡"), 9)
        XCTAssertEqual(Validator.displayWidthUnits(of: "（２）"), 6)
        XCTAssertEqual(Validator.displayWidthUnits(of: "ｶﾀｶﾅ"), 4)
        XCTAssertEqual(Validator.displayWidthUnits(of: "e\u{0301}"), 1)
        XCTAssertEqual(Validator.displayWidthUnits(of: "か\u{3099}"), 2)
        XCTAssertEqual(Validator.displayWidthUnits(of: "a\u{200B}b"), 2)
        XCTAssertEqual(Validator.displayWidthUnits(of: "\u{3000}"), 2)
        XCTAssertEqual(Validator.displayWidthUnits(of: "𠮷"), 2)
        XCTAssertEqual(Validator.displayWidthUnits(of: ""), 0)
    }

    func testSlotBudgetsOverflowAndNearWarning() {
        XCTAssertEqual(SlotBudget.allCases.map(\.maxWidthUnits), [10, 16, 24, 36, 240])
        XCTAssertEqual(SlotBudget.allCases.filter(\.allowsLineBreaks), [.alertBody])
        // Five CJK characters fill a ten-unit badge; ten ASCII letters do too.
        XCTAssertEqual(signatures(bundle(slot: .compactBadge, zh: "區間快車", ja: "快速", en: "Rapid")), [])
        XCTAssertEqual(signatures(bundle(slot: .compactBadge, zh: "區間快車站", ja: "快速", en: "Rapid")),
                       ["nearWidthBudget@zhHant:10/10"])
        XCTAssertEqual(signatures(bundle(slot: .compactBadge, zh: "區間快車列車", ja: "快速", en: "Rapid")),
                       ["displayWidthOverflow@zhHant:12/10"])
        let tze = Validator.validateCopyBundle(
            bundle(slot: .hudPill, zh: "自強號", ja: "自強号", en: "Tze-Chiang Limited Express"), against: glossary)
        XCTAssertEqual(tze.map(\.signature), ["displayWidthOverflow@en:26/24"])
        XCTAssertEqual(tze.first?.severity, .error)
    }

    // MARK: Reference cases

    func testReferenceCases() {
        var covered: Set<LanguageHygieneRule> = []
        for reference in Spec.referenceCases {
            let found = Validator.validateCopyBundle(reference.bundle, against: glossary)
            XCTAssertEqual(found.map(\.signature).sorted(), reference.expected.sorted(), reference.bundle.key)
            covered.formUnion(found.map(\.ruleCode))
        }
        let copyRules = Set(LanguageHygieneRule.allCases.filter { $0.scope == .copy })
        XCTAssertEqual(copyRules.subtracting(covered), [])
        XCTAssertEqual(Set(Spec.referenceCases.map(\.bundle.key)).count, Spec.referenceCases.count)
    }

    func testRuleSeveritiesAndScopes() {
        XCTAssertEqual(LanguageHygieneRule.allCases.count, 25)
        XCTAssertEqual(LanguageHygieneRule.allCases.filter { $0.scope == .catalog }.count, 7)
        XCTAssertEqual(LanguageHygieneRule.allCases.filter { $0.scope == .batch }, [.duplicateCopyKey])
        XCTAssertEqual(LanguageHygieneRule.allCases.filter { $0.severity == .warning }.count, 7)
        XCTAssertEqual(LanguageHygieneRule.simplifiedChinese.severity, .error)
        XCTAssertEqual(LanguageHygieneRule.doubleSpace.severity, .warning)
    }

    func testSpecTablesAreWellFormed() {
        XCTAssertEqual(Spec.simplifiedCharacterPairs.unicodeScalars.count % 2, 0)
        let simplified = Spec.simplifiedCharacterPairs.unicodeScalars.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        XCTAssertEqual(Set(simplified).count, simplified.count)
        for term in Spec.simplifiedTerms {
            XCTAssertTrue(term.token.unicodeScalars.contains { simplified.contains($0) }, term.token)
            XCTAssertTrue(Validator.validateCopyBundle(bundle(zh: term.suggestion), against: glossary).isEmpty, term.suggestion)
        }
        for term in Spec.nonLocalTerms {
            XCTAssertFalse(term.flaggedRegions.isEmpty, term.token)
            XCTAssertNotEqual(term.token, term.suggestion)
        }
        XCTAssertEqual(Spec.bracketPairs.unicodeScalars.count % 2, 0)
        XCTAssertEqual(Spec.zhHantPunctuationPairs.unicodeScalars.count, Spec.jaPunctuationPairs.unicodeScalars.count)
    }

    // MARK: Batch report

    func testBatchReportAggregates() {
        let bundles = [
            bundle("a", zh: "月台", ja: "ホーム", en: "Platform"),
            bundle("b", zh: "地铁", ja: "ホーム", en: "Platform "),
            bundle("c", zh: "月台", ja: "ホーム", en: "Platform  2"),
            bundle("a", zh: "月台", ja: "ホーム", en: "Platform"),
        ]
        let report = Validator.validateBatch(bundles, against: glossary)
        XCTAssertEqual(report.totalBundles, 4)
        XCTAssertEqual(report.compliantBundles, 2)
        XCTAssertEqual(report.errorCount, 2)
        XCTAssertEqual(report.warningCount, 2)
        XCTAssertEqual(report.countsByRule, ["simplifiedChinese": 1, "edgeWhitespace": 1, "doubleSpace": 1, "duplicateCopyKey": 1])
        XCTAssertEqual(report.countsByLanguage, ["zhHant": 1, "en": 2, "-": 1])
        XCTAssertEqual(report.complianceBasisPoints, 5_000)
        XCTAssertEqual(report.complianceRatePercent, 50)
        XCTAssertFalse(report.isReleaseReady)
    }

    func testReleaseGate() {
        let clean = Validator.validateBatch(
            [bundle("a"), bundle("b", region: .japan, zh: "新幹線", ja: "新幹線", en: "Shinkansen")], against: glossary)
        XCTAssertTrue(clean.isReleaseReady)
        XCTAssertEqual(clean.complianceRatePercent, 100)
        let warnedOnly = Validator.validateBatch([bundle("a", en: "Platform ")], against: glossary)
        XCTAssertEqual(warnedOnly.warningCount, 1)
        XCTAssertTrue(warnedOnly.isReleaseReady)
        XCTAssertFalse(Validator.validateBatch([], against: glossary).isReleaseReady)
        let brokenGlossary = glossary + [glossary[0]]
        let report = Validator.validateBatch([bundle("a")], against: brokenGlossary)
        XCTAssertEqual(report.compliantBundles, 1)
        XCTAssertFalse(report.isReleaseReady)
        XCTAssertEqual(report.countsByRule["duplicateEntryId"], 1)
    }

    func testCodableRoundTripAndDeterminism() throws {
        let bundles = Spec.referenceCases.map(\.bundle)
        let first = Validator.validateBatch(bundles, against: glossary)
        let second = Validator.validateBatch(bundles, against: glossary)
        XCTAssertEqual(first, second)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(first)
        XCTAssertEqual(data, try encoder.encode(second))
        XCTAssertEqual(try JSONDecoder().decode(HygieneAuditReport.self, from: data), first)
        let entries = try JSONDecoder().decode([GlossaryEntry].self, from: try encoder.encode(glossary))
        XCTAssertEqual(entries, glossary)
        let decodedBundles = try JSONDecoder().decode([TrilingualCopyBundle].self, from: try encoder.encode(bundles))
        XCTAssertEqual(decodedBundles, bundles)
        XCTAssertEqual(first.findings.map(\.signature), Validator.validateBatch(bundles, against: glossary).findings.map(\.signature))
    }
}
