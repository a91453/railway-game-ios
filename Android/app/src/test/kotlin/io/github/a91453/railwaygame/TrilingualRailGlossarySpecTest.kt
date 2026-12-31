package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AppLanguage.EN
import io.github.a91453.railwaygame.AppLanguage.JA
import io.github.a91453.railwaygame.AppLanguage.ZH_HANT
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
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.TrilingualRailGlossarySpec as Spec
import io.github.a91453.railwaygame.TrilingualRailGlossaryValidator as Validator

/**
 * Decision 2103: Android 1:1 port of iOS decision 1524
 * (`Tests/GamePresentationTests/TrilingualRailGlossaryTests.swift`), plus
 * cross-platform zero-drift checks reading both Swift files, the Swift tests,
 * and the Python audit directly from the repository.
 */
class TrilingualRailGlossarySpecTest {
    private val glossary = Spec.ENTRIES

    private fun bundle(
        key: String = "test.key",
        region: RailRegion = TAIWAN,
        slot: SlotBudget = ALERT_BODY,
        zh: String = "月台",
        ja: String = "ホーム",
        en: String = "Platform",
    ) = TrilingualCopyBundle(key = key, region = region, slot = slot, zhHant = zh, ja = ja, en = en)

    private fun signatures(bundle: TrilingualCopyBundle): List<String> =
        Validator.validateCopyBundle(bundle, glossary).map { it.signature }

    private fun entry(id: String): GlossaryEntry =
        checkNotNull(Spec.entry(id)) { "no entry $id" }

    // The glossary

    @Test
    fun builtInGlossaryHasNoFindings() {
        assertEquals(emptyList<String>(), Validator.validateGlossaryCatalog(glossary).map { it.signature })
    }

    @Test
    fun glossaryCoversEveryRegionAndCategory() {
        assertEquals(59, glossary.size)
        assertTrue(glossary.size >= Spec.MINIMUM_ENTRY_COUNT)
        assertTrue(Spec.MINIMUM_ENTRY_COUNT >= 40)
        for (region in RailRegion.entries) {
            assertTrue("$region", glossary.any { it.region == region })
        }
        for (category in GlossaryCategory.entries) {
            assertTrue("$category", glossary.any { it.category == category })
        }
        for (region in RailRegion.entries.filter { it != UNIVERSAL }) {
            assertTrue(
                "$region has no service class",
                glossary.any { it.region == region && it.category == GlossaryCategory.TRAIN_SERVICE },
            )
        }
    }

    @Test
    fun glossaryIdsAreUniqueSnakeCaseWithRegionPrefix() {
        assertEquals(glossary.size, glossary.map { it.id }.toSet().size)
        for (entry in glossary) {
            assertTrue(entry.id, entry.id.startsWith(entry.region.idPrefix))
            assertEquals(entry.id, entry.id.lowercase(), entry.id)
            for (language in AppLanguage.entries) {
                assertTrue(
                    "${entry.id} $language",
                    Validator.displayWidthUnits(entry.term(language)) <= entry.maxDisplayWidthUnits,
                )
            }
        }
    }

    @Test
    fun catalogCheckerReportsBrokenEntries() {
        val good = entry("platform")
        val broken = listOf(
            GlossaryEntry(
                id = "Bad-Id", region = UNIVERSAL, category = GlossaryCategory.OPERATIONS, zhHant = "誤點", ja = "遅延", en = "Delay",
                prohibitedAliases = TrilingualAliases(emptyList(), emptyList(), emptyList()), maxDisplayWidthUnits = 6, notes = "",
            ),
            GlossaryEntry(
                id = "tw_platform", region = JAPAN, category = GlossaryCategory.OPERATIONS, zhHant = "月台", ja = "ホーム", en = "Platform",
                prohibitedAliases = TrilingualAliases(emptyList(), emptyList(), emptyList()), maxDisplayWidthUnits = 8, notes = "",
            ),
            good,
            good,
            GlossaryEntry(
                id = "jp_empty", region = JAPAN, category = GlossaryCategory.OPERATIONS, zhHant = " ", ja = "遅延", en = "Delay",
                prohibitedAliases = TrilingualAliases(emptyList(), emptyList(), listOf("Delay", "Late", "late")),
                maxDisplayWidthUnits = 2, notes = "",
            ),
            GlossaryEntry(
                id = "jp_dirty", region = JAPAN, category = GlossaryCategory.OPERATIONS, zhHant = "换乘 TODO", ja = "遅延", en = "Delay",
                prohibitedAliases = TrilingualAliases(emptyList(), emptyList(), emptyList()), maxDisplayWidthUnits = 20, notes = "",
            ),
        )
        val found = Validator.validateGlossaryCatalog(broken)
        val byRule = found.groupBy { it.ruleCode }
        assertEquals(listOf("Bad-Id", "tw_platform"), byRule[LanguageHygieneRule.MALFORMED_ENTRY_ID]?.map { it.key })
        assertEquals(listOf("platform"), byRule[LanguageHygieneRule.DUPLICATE_ENTRY_ID]?.map { it.key })
        assertEquals(listOf("emptyCanonicalTerm@zhHant:"), byRule[LanguageHygieneRule.EMPTY_CANONICAL_TERM]?.map { it.signature })
        assertEquals(
            listOf("entryWidthOverflow@ja:4/2", "entryWidthOverflow@en:5/2"),
            byRule[LanguageHygieneRule.ENTRY_WIDTH_OVERFLOW]?.map { it.signature },
        )
        // "Delay" is the entry's own canonical term; "late" repeats "Late" once case folds.
        assertEquals(listOf("Delay", "late"), byRule[LanguageHygieneRule.ALIAS_CONFLICT]?.map { it.matchedToken })
        assertEquals(
            setOf("simplifiedChinese:换乘", "debugToken:TODO"),
            byRule[LanguageHygieneRule.CANONICAL_HYGIENE]?.map { it.matchedToken }?.toSet(),
        )
        assertEquals(
            setOf("taiwan", "hongKong", "finland", "trainService", "infrastructure", "ticketing", "entries:6/40"),
            byRule[LanguageHygieneRule.COVERAGE_GAP]?.map { it.matchedToken }?.toSet(),
        )
        assertTrue(found.all { it.severity == HygieneSeverity.ERROR })
    }

    @Test
    fun catalogCheckerEdgeCasesForIdsAndAliases() {
        val malformedIds = listOf(
            "" to UNIVERSAL,
            "tw_" to TAIWAN,
            "tw_bad_" to TAIWAN,
            "tw__double" to TAIWAN,
            "1_digit" to UNIVERSAL,
            "tw_universal" to UNIVERSAL,
        )
        val entries = malformedIds.map { (id, region) ->
            GlossaryEntry(
                id = id, region = region, category = GlossaryCategory.OPERATIONS, zhHant = "誤點", ja = "遅延", en = "Delay",
                prohibitedAliases = TrilingualAliases(emptyList(), emptyList(), emptyList()), maxDisplayWidthUnits = 6, notes = "",
            )
        } + GlossaryEntry(
            id = "jp_blank_alias", region = JAPAN, category = GlossaryCategory.OPERATIONS, zhHant = "誤點", ja = "遅延", en = "Delay",
            prohibitedAliases = TrilingualAliases(emptyList(), emptyList(), listOf("  ")), maxDisplayWidthUnits = 6, notes = "",
        )
        val found = Validator.validateGlossaryCatalog(entries)
        val malformed = found.filter { it.ruleCode == LanguageHygieneRule.MALFORMED_ENTRY_ID }.map { it.key }.toSet()
        assertEquals(malformedIds.map { it.first }.toSet(), malformed)
        val aliasConflicts = found.filter { it.ruleCode == LanguageHygieneRule.ALIAS_CONFLICT }
        assertEquals(listOf("aliasConflict@en:  "), aliasConflicts.map { it.signature })
    }

    // Lookups and replacements

    @Test
    fun taiwanLookupsAndReplacements() {
        assertEquals("台灣高鐵", Validator.lookupCanonicalTerm("tw_thsr", ZH_HANT, glossary))
        assertEquals("台北捷運", Validator.lookupCanonicalTerm("tw_taipei_metro", ZH_HANT, glossary))
        assertEquals("轉乘", Validator.lookupCanonicalTerm("transfer", ZH_HANT, glossary))
        assertEquals("Tze-Chiang Limited Express", Validator.lookupCanonicalTerm("tw_tze_chiang_limited_express", EN, glossary))
        assertNull(Validator.lookupCanonicalTerm("tw_missing", EN, glossary))
        assertEquals("高鐵", Validator.suggestReplacement("高铁", ZH_HANT, TAIWAN, glossary))
        assertEquals("台北捷運", Validator.suggestReplacement("台北地鐵", ZH_HANT, TAIWAN, glossary))
        assertEquals("轉乘", Validator.suggestReplacement("換乘", ZH_HANT, TAIWAN, glossary))
        assertEquals("自強號", Validator.suggestReplacement("自强号", ZH_HANT, TAIWAN, glossary))
        assertEquals("Taiwan High Speed Rail", Validator.suggestReplacement("taiwan bullet train", EN, TAIWAN, glossary))
        assertNull(Validator.suggestReplacement("台灣高鐵", ZH_HANT, TAIWAN, glossary))
        // Character-by-character Simplified conversion fallback when no word or alias matches.
        assertEquals("請買票", Validator.suggestReplacement("请买票", ZH_HANT, TAIWAN, glossary))
    }

    @Test
    fun japanLookupsAndReplacements() {
        assertEquals("Shinkansen", Validator.lookupCanonicalTerm("jp_shinkansen", EN, glossary))
        assertEquals("特急", Validator.lookupCanonicalTerm("jp_limited_express", JA, glossary))
        assertEquals("普通", Validator.lookupCanonicalTerm("jp_local", JA, glossary))
        assertEquals("改札", Validator.lookupCanonicalTerm("ticket_gate", JA, glossary))
        assertEquals("Shinkansen", Validator.suggestReplacement("Bullet Train", EN, JAPAN, glossary))
        assertEquals("特急", Validator.suggestReplacement("特快", ZH_HANT, JAPAN, glossary))
        assertEquals("改札", Validator.suggestReplacement("検票口", JA, JAPAN, glossary))
        assertEquals("普通", Validator.suggestReplacement("鈍行", JA, JAPAN, glossary))
        assertEquals("鉄", Validator.suggestReplacement("鐵", JA, JAPAN, glossary))
        // A Japanese alias does not apply to a Taiwan string.
        assertNull(Validator.suggestReplacement("Bullet Train", EN, TAIWAN, glossary))
    }

    @Test
    fun hongKongLookupsAndReplacements() {
        assertEquals("港鐵", Validator.lookupCanonicalTerm("hk_mtr", ZH_HANT, glossary))
        assertEquals("機場快綫", Validator.lookupCanonicalTerm("hk_airport_express", ZH_HANT, glossary))
        assertEquals("轉車站", Validator.lookupCanonicalTerm("hk_interchange_station", ZH_HANT, glossary))
        assertEquals("MTR", Validator.suggestReplacement("MRT", EN, HONG_KONG, glossary))
        assertEquals("機場快綫", Validator.suggestReplacement("機場快線", ZH_HANT, HONG_KONG, glossary))
        assertEquals("輕鐵", Validator.suggestReplacement("輕軌", ZH_HANT, HONG_KONG, glossary))
        // Taipei's metro is the MRT, and Taiwan's light rail is 輕軌.
        assertNull(Validator.suggestReplacement("MRT", EN, TAIWAN, glossary))
        assertNull(Validator.suggestReplacement("輕軌", ZH_HANT, TAIWAN, glossary))
        // 綫 is right in Hong Kong only.
        assertEquals("線", Validator.suggestReplacement("綫", ZH_HANT, TAIWAN, glossary))
        assertNull(Validator.suggestReplacement("綫", ZH_HANT, HONG_KONG, glossary))
    }

    @Test
    fun finlandLookupsAndReplacements() {
        assertEquals("VR", Validator.lookupCanonicalTerm("fi_vr", EN, glossary))
        assertEquals("InterCity", Validator.lookupCanonicalTerm("fi_intercity", EN, glossary))
        assertEquals("ペンドリーノ", Validator.lookupCanonicalTerm("fi_pendolino", JA, glossary))
        assertEquals("區域列車", Validator.lookupCanonicalTerm("fi_commuter_train", ZH_HANT, glossary))
        assertEquals("InterCity", Validator.suggestReplacement("Inter City", EN, FINLAND, glossary))
        assertEquals("Pendolino 傾斜式列車", Validator.suggestReplacement("擺式列車", ZH_HANT, FINLAND, glossary))
        assertEquals("ペンドリーノ", Validator.suggestReplacement("ペンドリノ", JA, FINLAND, glossary))
        assertEquals("區域列車", Validator.suggestReplacement("市郊列車", ZH_HANT, FINLAND, glossary))
    }

    // Simplified and non-local words

    @Test
    fun simplifiedWordsAndCharactersAreCaught() {
        val found = Validator.validateCopyBundle(
            bundle(zh = "高铁列车即将进站，请往检票口"),
            glossary,
        )
        val simplified = found.filter { it.ruleCode == LanguageHygieneRule.SIMPLIFIED_CHINESE }
        assertEquals(listOf("高铁", "进站", "检票", "列车", "将", "请"), simplified.map { it.matchedToken })
        assertEquals(listOf("高鐵", "進站", "驗票", "列車", "將", "請"), simplified.map { it.suggestion })
        assertTrue(simplified.all { it.severity == HygieneSeverity.ERROR && it.language == ZH_HANT })
        // The Simplified alias 检票口 is left to the Simplified rule, not reported twice.
        assertFalse(found.any { it.ruleCode == LanguageHygieneRule.PROHIBITED_ALIAS })
        // A word is reported once; its characters are not reported again.
        assertEquals(
            listOf("simplifiedChinese@zhHant:车厢", "simplifiedChinese@zhHant:这", "simplifiedChinese@zhHant:没"),
            signatures(bundle(zh = "这列车厢没有座位")),
        )
    }

    @Test
    fun correctTraditionalChineseHasNoFalsePositives() {
        val texts = listOf(
            "台灣高鐵往左營的列車即將進站，請至第 2 月台候車。",
            "自強號在七堵機務段整備後折返，誤點 5 分鐘。",
            "後龍站單線交會，區間車在此待避。",
            "悠遊卡轉乘優惠：捷運轉公車折抵 8 元。",
            "臺北車站的驗票閘門旁有無障礙電梯與候車室。",
            "里程 12 公里，系統維修干擾已排除，准點率提升。",
        )
        for (text in texts) {
            val found = Validator.validateCopyBundle(bundle(zh = text), glossary).filter { it.language == ZH_HANT }
            assertEquals(text, emptyList<String>(), found.map { it.signature })
        }
    }

    @Test
    fun nonLocalWordsDependOnRegion() {
        assertEquals(listOf("nonLocalTerm@zhHant:地鐵"), signatures(bundle(region = TAIWAN, zh = "搭地鐵到台北")))
        assertEquals(emptyList<String>(), signatures(bundle(region = HONG_KONG, zh = "搭地鐵到中環")))
        assertEquals(listOf("nonLocalTerm@zhHant:綫"), signatures(bundle(region = TAIWAN, zh = "東鐵綫")))
        assertEquals(emptyList<String>(), signatures(bundle(region = HONG_KONG, zh = "東鐵綫")))
        assertEquals(
            listOf("nonLocalTerm@zhHant:換乘", "nonLocalTerm@zhHant:駅"),
            signatures(bundle(region = JAPAN, zh = "在東京駅換乘")),
        )
        assertEquals(listOf("nonLocalTerm@ja:驛"), signatures(bundle(region = JAPAN, ja = "東京驛で乗り換え")))
    }

    @Test
    fun prohibitedAliasesCarryTheCanonicalTerm() {
        val found = Validator.validateCopyBundle(
            bundle(region = HONG_KONG, zh = "搭機場快線", ja = "空港快速に乗る", en = "Take the AEL"),
            glossary,
        )
        assertEquals(
            listOf("prohibitedAlias@zhHant:機場快線", "prohibitedAlias@ja:空港快速", "prohibitedAlias@en:AEL"),
            found.map { it.signature },
        )
        assertEquals(listOf("機場快綫", "エアポート・エクスプレス", "Airport Express"), found.map { it.suggestion })
        // English aliases match whole words in any case, not inside other words.
        assertEquals(listOf("prohibitedAlias@en:MRT"), signatures(bundle(region = HONG_KONG, en = "the mrt line")))
        assertEquals(emptyList<String>(), signatures(bundle(region = HONG_KONG, en = "SMRTX")))
    }

    // Placeholders

    @Test
    fun placeholderMissingExtraAndTypeMismatch() {
        assertEquals(
            listOf("placeholderMismatch@ja:%lld", "placeholderMismatch@en:%@"),
            signatures(bundle(zh = "%@ 誤點 %lld 分鐘", ja = "%@ 遅延", en = "%@ delayed %lld min %@")),
        )
        assertEquals(
            listOf(
                "placeholderMismatch@ja:%lld", "placeholderMismatch@ja:%@",
                "placeholderMismatch@en:%lld", "placeholderMismatch@en:%d",
            ),
            signatures(bundle(zh = "第 %lld 月台", ja = "%@番線", en = "Platform %d")),
        )
        assertEquals(
            listOf("placeholderMismatch@ja:%.1f", "placeholderMismatch@ja:%.2f"),
            signatures(bundle(zh = "%.1f 公里", ja = "%.2fキロ", en = "%.1f km")),
        )
    }

    @Test
    fun placeholderOrderAndNamedPlaceholders() {
        assertEquals(emptyList<String>(), signatures(bundle(zh = "%@ 往 %@", ja = "%@発%@行き", en = "%@ to %@")))
        assertEquals(emptyList<String>(), signatures(bundle(zh = "%1\$@ 往 %2\$@", ja = "%2\$@行き%1\$@発", en = "%1\$@ to %2\$@")))
        assertEquals(
            emptyList<String>(),
            signatures(bundle(zh = "{station} 第 {track} 月台", ja = "{station}{track}番線", en = "Track {track} at {station}")),
        )
        assertEquals(
            listOf("placeholderMismatch@en:{station}", "placeholderMismatch@en:{Station}"),
            signatures(bundle(zh = "{station} 到了", ja = "{station}{station}", en = "{Station} arrived")),
        )
        // A literal percent sign and "%%" are not placeholders.
        assertEquals(emptyList<String>(), signatures(bundle(zh = "準點率 98%", ja = "定時率98%%", en = "98% on time")))
    }

    // Developer words, brackets, spacing

    @Test
    fun debugTokensAreCaught() {
        assertEquals(
            listOf("debugToken@zhHant:TBD", "debugToken@ja:Optional(", "debugToken@en:nil"),
            signatures(bundle(zh = "TBD 站名", ja = "Optional(\"東京\")", en = "Fare: nil")),
        )
        assertEquals(listOf("debugToken@en:placeholder"), signatures(bundle(en = "Placeholder text")))
        assertEquals(
            listOf("debugToken@zhHant:%s", "debugToken@ja:%s", "debugToken@en:%s"),
            signatures(bundle(zh = "%s 站", ja = "%s駅", en = "%s station")),
        )
        assertEquals(listOf("debugToken@en:NaN", "debugToken@en:undefined"), signatures(bundle(en = "Value undefined, NaN km")))
        // Whole words only: Nangang and Nan'ao are station names, "Nil" and "todo" are not tokens.
        assertEquals(emptyList<String>(), signatures(bundle(en = "Nangang to Nan'ao, Nil todo")))
    }

    @Test
    fun bracketsAndWhitespace() {
        assertEquals(emptyList<String>(), signatures(bundle(zh = "「月台」（2）【轉乘】")))
        assertEquals(listOf("unbalancedBracket@zhHant:」"), signatures(bundle(zh = "「月台」」")))
        assertEquals(listOf("unbalancedBracket@zhHant:（"), signatures(bundle(zh = "（月台")))
        assertEquals(listOf("unbalancedBracket@en:)"), signatures(bundle(en = "Platform [2)")))
        assertEquals(listOf("edgeWhitespace@en: ", "doubleSpace@en:  "), signatures(bundle(en = "Platform  2 ")))
        assertEquals(listOf("edgeWhitespace@zhHant:\u3000"), signatures(bundle(zh = "\u3000月台")))
        val warnings = Validator.validateCopyBundle(bundle(en = " Platform"), glossary)
        assertEquals(listOf(HygieneSeverity.WARNING), warnings.map { it.severity })
    }

    @Test
    fun controlCharactersAndLineBreaks() {
        assertEquals(emptyList<String>(), signatures(bundle(slot = ALERT_BODY, en = "Platform 2\nTrack 3")))
        assertEquals(listOf("controlCharacter@en:U+000A"), signatures(bundle(slot = SHEET_TITLE, en = "Platform 2\nTrack 3")))
        assertEquals(listOf("controlCharacter@en:U+0000"), signatures(bundle(en = "Platform\u00002")))
        assertEquals(listOf("controlCharacter@en:U+0085"), signatures(bundle(en = "Platform\u00852")))
    }

    @Test
    fun punctuationFullWidthAndNumberSpacing() {
        assertEquals(
            listOf("halfWidthPunctuation@zhHant::", "halfWidthPunctuation@zhHant:?"),
            signatures(bundle(zh = "列車抵達:請下車?")),
        )
        val ja = Validator.validateCopyBundle(bundle(ja = "東京,大阪"), glossary)
        assertEquals(listOf("、"), ja.map { it.suggestion })
        assertEquals(listOf("fullWidthAlphanumeric@zhHant:２"), signatures(bundle(zh = "第２月台")))
        assertEquals(listOf("numberUnitSpacing@ja:%lld 分"), signatures(bundle(zh = "%lld 分鐘", ja = "%lld 分", en = "%lld min")))
        assertEquals(emptyList<String>(), signatures(bundle(zh = "%@ 站", ja = "%@ 駅", en = "%@ station")))
        assertEquals(listOf("numberUnitSpacing@ja:12 番"), signatures(bundle(ja = "12 番線")))
        // Traditional Chinese keeps its space between a number and a word.
        assertEquals(emptyList<String>(), signatures(bundle(zh = "第 12 月台")))
    }

    @Test
    fun untranslatedScripts() {
        assertEquals(listOf("untranslatedScript@en:月台"), signatures(bundle(en = "Platform 月台")))
        assertEquals(listOf("untranslatedKana@zhHant:ホーム"), signatures(bundle(zh = "ホーム 2")))
        // Japanese may hold Latin letters (MRT, IC) and Chinese may hold kanji place names.
        assertEquals(emptyList<String>(), signatures(bundle(zh = "東京", ja = "台北MRT", en = "Tokyo")))
    }

    // Width

    @Test
    fun displayWidthUnits() {
        assertEquals(8, Validator.displayWidthUnits("Platform"))
        assertEquals(4, Validator.displayWidthUnits("月台"))
        assertEquals(6, Validator.displayWidthUnits("ホーム"))
        assertEquals(9, Validator.displayWidthUnits("IC 交通卡"))
        assertEquals(6, Validator.displayWidthUnits("（２）"))
        assertEquals(4, Validator.displayWidthUnits("ｶﾀｶﾅ"))
        assertEquals(1, Validator.displayWidthUnits("e\u0301"))
        assertEquals(2, Validator.displayWidthUnits("か\u3099"))
        assertEquals(2, Validator.displayWidthUnits("a\u200Bb"))
        assertEquals(2, Validator.displayWidthUnits("\u3000"))
        assertEquals(2, Validator.displayWidthUnits("\uD842\uDFB7")) // 𠮷 (U+20BB7)
        assertEquals(0, Validator.displayWidthUnits(""))
    }

    @Test
    fun slotBudgetsOverflowAndNearWarning() {
        assertEquals(listOf(10, 16, 24, 36, 240), SlotBudget.entries.map { it.maxWidthUnits })
        assertEquals(listOf(ALERT_BODY), SlotBudget.entries.filter { it.allowsLineBreaks })
        // Five CJK characters fill a ten-unit badge; ten ASCII letters do too.
        assertEquals(emptyList<String>(), signatures(bundle(slot = COMPACT_BADGE, zh = "區間快車", ja = "快速", en = "Rapid")))
        assertEquals(
            listOf("nearWidthBudget@zhHant:10/10"),
            signatures(bundle(slot = COMPACT_BADGE, zh = "區間快車站", ja = "快速", en = "Rapid")),
        )
        assertEquals(
            listOf("displayWidthOverflow@zhHant:12/10"),
            signatures(bundle(slot = COMPACT_BADGE, zh = "區間快車列車", ja = "快速", en = "Rapid")),
        )
        val tze = Validator.validateCopyBundle(
            bundle(slot = HUD_PILL, zh = "自強號", ja = "自強号", en = "Tze-Chiang Limited Express"),
            glossary,
        )
        assertEquals(listOf("displayWidthOverflow@en:26/24"), tze.map { it.signature })
        assertEquals(HygieneSeverity.ERROR, tze.first().severity)
    }

    // Reference cases

    @Test
    fun referenceCases() {
        val covered = mutableSetOf<LanguageHygieneRule>()
        for (reference in Spec.REFERENCE_CASES) {
            val found = Validator.validateCopyBundle(reference.bundle, glossary)
            assertEquals(reference.bundle.key, reference.expected.sorted(), found.map { it.signature }.sorted())
            covered.addAll(found.map { it.ruleCode })
        }
        val copyRules = LanguageHygieneRule.entries.filter { it.scope == LanguageHygieneRule.Scope.COPY }.toSet()
        assertEquals(emptySet<LanguageHygieneRule>(), copyRules - covered)
        assertEquals(Spec.REFERENCE_CASES.size, Spec.REFERENCE_CASES.map { it.bundle.key }.toSet().size)
    }

    @Test
    fun ruleSeveritiesAndScopes() {
        assertEquals(25, LanguageHygieneRule.entries.size)
        assertEquals(7, LanguageHygieneRule.entries.count { it.scope == LanguageHygieneRule.Scope.CATALOG })
        assertEquals(listOf(LanguageHygieneRule.DUPLICATE_COPY_KEY), LanguageHygieneRule.entries.filter { it.scope == LanguageHygieneRule.Scope.BATCH })
        assertEquals(7, LanguageHygieneRule.entries.count { it.severity == HygieneSeverity.WARNING })
        assertEquals(HygieneSeverity.ERROR, LanguageHygieneRule.SIMPLIFIED_CHINESE.severity)
        assertEquals(HygieneSeverity.WARNING, LanguageHygieneRule.DOUBLE_SPACE.severity)
    }

    @Test
    fun specTablesAreWellFormed() {
        val pairs = Validator.scalars(Spec.SIMPLIFIED_CHARACTER_PAIRS)
        assertEquals(0, pairs.size % 2)
        val simplified = (0 until pairs.size step 2).map { pairs[it] }
        assertEquals(simplified.size, simplified.toSet().size)
        assertEquals(131, simplified.size)
        for (term in Spec.SIMPLIFIED_TERMS) {
            assertTrue(term.token, Validator.scalars(term.token).any { it in simplified })
            assertTrue(term.suggestion, Validator.validateCopyBundle(bundle(zh = term.suggestion), glossary).isEmpty())
        }
        for (term in Spec.NON_LOCAL_TERMS) {
            assertFalse(term.token, term.flaggedRegions.isEmpty())
            assertTrue(term.token != term.suggestion)
        }
        assertEquals(0, Validator.scalars(Spec.BRACKET_PAIRS).size % 2)
        assertEquals(Validator.scalars(Spec.ZH_HANT_PUNCTUATION_PAIRS).size, Validator.scalars(Spec.JA_PUNCTUATION_PAIRS).size)
    }

    // Batch report

    @Test
    fun batchReportAggregates() {
        val bundles = listOf(
            bundle("a", zh = "月台", ja = "ホーム", en = "Platform"),
            bundle("b", zh = "地铁", ja = "ホーム", en = "Platform "),
            bundle("c", zh = "月台", ja = "ホーム", en = "Platform  2"),
            bundle("a", zh = "月台", ja = "ホーム", en = "Platform"),
        )
        val report = Validator.validateBatch(bundles, glossary)
        assertEquals(4, report.totalBundles)
        assertEquals(2, report.compliantBundles)
        assertEquals(2, report.errorCount)
        assertEquals(2, report.warningCount)
        assertEquals(
            mapOf("simplifiedChinese" to 1, "edgeWhitespace" to 1, "doubleSpace" to 1, "duplicateCopyKey" to 1),
            report.countsByRule,
        )
        assertEquals(mapOf("zhHant" to 1, "en" to 2, "-" to 1), report.countsByLanguage)
        assertEquals(5_000, report.complianceBasisPoints)
        assertEquals(50.0, report.complianceRatePercent, 0.0)
        assertFalse(report.isReleaseReady)
    }

    @Test
    fun releaseGate() {
        val clean = Validator.validateBatch(
            listOf(bundle("a"), bundle("b", region = JAPAN, zh = "新幹線", ja = "新幹線", en = "Shinkansen")),
            glossary,
        )
        assertTrue(clean.isReleaseReady)
        assertEquals(100.0, clean.complianceRatePercent, 0.0)
        val warnedOnly = Validator.validateBatch(listOf(bundle("a", en = "Platform ")), glossary)
        assertEquals(1, warnedOnly.warningCount)
        assertTrue(warnedOnly.isReleaseReady)
        assertFalse(Validator.validateBatch(emptyList(), glossary).isReleaseReady)
        val brokenGlossary = glossary + glossary[0]
        val report = Validator.validateBatch(listOf(bundle("a")), brokenGlossary)
        assertEquals(1, report.compliantBundles)
        assertFalse(report.isReleaseReady)
        assertEquals(1, report.countsByRule["duplicateEntryId"])
    }

    @Test
    fun codableRoundTripAndDeterminism() {
        // Android has no Swift Codable; verify structural equality and strict determinism across repeated runs.
        val bundles = Spec.REFERENCE_CASES.map { it.bundle }
        val first = Validator.validateBatch(bundles, glossary)
        val second = Validator.validateBatch(bundles, glossary)
        assertEquals(first, second)
        assertEquals(first.findings.map { it.signature }, second.findings.map { it.signature })
        // Unicode scalar sort order puts U+FF5E before U+1F683 (UTF-16 would invert them).
        val ordered = Validator.validateGlossaryCatalog(
            listOf(
                GlossaryEntry(
                    id = "\uD83D\uDE83", region = UNIVERSAL, category = GlossaryCategory.OPERATIONS,
                    zhHant = "誤點", ja = "遅延", en = "Delay",
                    prohibitedAliases = TrilingualAliases(emptyList(), emptyList(), emptyList()), maxDisplayWidthUnits = 6, notes = "",
                ),
                GlossaryEntry(
                    id = "\uFF5E", region = UNIVERSAL, category = GlossaryCategory.OPERATIONS,
                    zhHant = "誤點", ja = "遅延", en = "Delay",
                    prohibitedAliases = TrilingualAliases(emptyList(), emptyList(), emptyList()), maxDisplayWidthUnits = 6, notes = "",
                ),
            ),
        ).filter { it.ruleCode == LanguageHygieneRule.MALFORMED_ENTRY_ID }
        assertEquals(listOf("\uFF5E", "\uD83D\uDE83"), ordered.map { it.key })
    }

    // Android cross-platform zero-drift checks against Swift sources and Python audit

    private fun source(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun swiftStripped(path: String): String =
        source(path).replace(Regex("//.*"), "")

    private val swiftSpec = swiftStripped("Sources/GamePresentation/TrilingualRailGlossarySpec.swift")
    private val swiftValidator = swiftStripped("Sources/GamePresentation/TrilingualRailGlossaryValidator.swift")

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(swiftStripped("Tests/GamePresentationTests/TrilingualRailGlossaryTests.swift"))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(27, swiftTests.size)
        val here = javaClass.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name }
            .toSet()
        assertEquals(emptySet<String>(), swiftTests - here)
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        fun block(text: String, marker: String): String {
            val start = text.indexOf(marker)
            assertTrue("missing $marker", start >= 0)
            return text.substring(start).substringBefore("\n}\n")
        }

        fun cases(body: String): List<String> =
            Regex("""(?m)^    case (\w+)\s*$""").findAll(body).map { it.groupValues[1] }.toList()

        assertEquals(AppLanguage.entries.map { it.rawValue }, cases(block(swiftSpec, "public enum AppLanguage:")))
        val regionBlock = block(swiftSpec, "public enum RailRegion:")
        assertEquals(RailRegion.entries.map { it.rawValue }, cases(regionBlock))
        val swiftPrefixes = Regex("""case \.(\w+): "(\w*)"""").findAll(regionBlock)
            .associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(RailRegion.entries.associate { it.rawValue to it.idPrefix }, swiftPrefixes)

        assertEquals(GlossaryCategory.entries.map { it.rawValue }, cases(block(swiftSpec, "public enum GlossaryCategory:")))

        val slotBlock = block(swiftSpec, "public enum SlotBudget:")
        assertEquals(SlotBudget.entries.map { it.rawValue }, cases(slotBlock))
        val swiftBudgets = Regex("""case \.(\w+): (\d+)""").findAll(slotBlock)
            .associate { it.groupValues[1] to it.groupValues[2].toInt() }
        assertEquals(SlotBudget.entries.associate { it.rawValue to it.maxWidthUnits }, swiftBudgets)

        assertEquals(HygieneSeverity.entries.map { it.rawValue }, cases(block(swiftSpec, "public enum HygieneSeverity:")))

        val ruleStart = swiftSpec.indexOf("public enum LanguageHygieneRule:")
        val scopeStart = swiftSpec.indexOf("public enum Scope:", ruleStart)
        assertTrue(ruleStart >= 0 && scopeStart > ruleStart)
        assertEquals(LanguageHygieneRule.entries.map { it.rawValue }, cases(swiftSpec.substring(ruleStart, scopeStart)))
        val scopeBlock = swiftSpec.substring(scopeStart).substringBefore("\n    }")
        assertEquals(
            LanguageHygieneRule.Scope.entries.map { it.rawValue },
            Regex("""(?m)^        case (\w+)$""").findAll(scopeBlock).map { it.groupValues[1] }.toList(),
        )
        val warningBlock = swiftSpec.substringAfter("warningRules: Set<LanguageHygieneRule> = [").substringBefore("]")
        val swiftWarnings = Regex("""\.(\w+)""").findAll(warningBlock).map { it.groupValues[1] }.toSet()
        assertEquals(LanguageHygieneRule.WARNING_RULES.map { it.rawValue }.toSet(), swiftWarnings)
    }

    @Test
    fun everySwiftConstantTableGlossaryEntryAndReferenceCaseMatchesKotlin() {
        fun unescapeSwift(raw: String): String {
            val out = StringBuilder()
            var i = 0
            while (i < raw.length) {
                val ch = raw[i]
                if (ch != '\\') {
                    out.append(ch)
                    i += 1
                    continue
                }
                val nxt = raw[i + 1]
                if (nxt == 'u' && i + 2 < raw.length && raw[i + 2] == '{') {
                    val end = raw.indexOf('}', i + 3)
                    out.appendCodePoint(raw.substring(i + 3, end).toInt(16))
                    i = end + 1
                } else {
                    out.append(
                        when (nxt) {
                            'n' -> '\n'
                            't' -> '\t'
                            'r' -> '\r'
                            '0' -> '\u0000'
                            '\\' -> '\\'
                            '"' -> '"'
                            else -> nxt
                        },
                    )
                    i += 2
                }
            }
            return out.toString()
        }

        val strLiteral = Regex(""""((?:[^"\\]|\\.)*)"""")
        fun parseRanges(name: String): List<IntRange> {
            val body = swiftSpec.substringAfter("public static let $name: [ClosedRange<UInt32>] = [").substringBefore("]")
            return Regex("""0x([0-9A-Fa-f]+)\.\.\.0x([0-9A-Fa-f]+)""").findAll(body)
                .map { it.groupValues[1].toInt(16)..it.groupValues[2].toInt(16) }
                .toList()
        }

        // Scalar constants & ranges
        val minCount = Regex("""public static let minimumEntryCount = (\d+)""").find(swiftSpec)!!.groupValues[1].toInt()
        assertEquals(Spec.MINIMUM_ENTRY_COUNT, minCount)
        assertEquals(Spec.WIDE_RANGES, parseRanges("wideRanges"))
        assertEquals(Spec.ZERO_WIDTH_RANGES, parseRanges("zeroWidthRanges"))
        assertEquals(Spec.KANA_RANGES, parseRanges("kanaRanges"))
        val wsBody = swiftSpec.substringAfter("public static let whitespaceScalars: [UInt32] = [").substringBefore("]")
        assertEquals(Spec.WHITESPACE_SCALARS, Regex("""0x([0-9A-Fa-f]+)""").findAll(wsBody).map { it.groupValues[1].toInt(16) }.toList())

        fun staticString(name: String): String {
            val m = Regex("""public static let $name = "((?:[^"\\]|\\.)*)"""").find(swiftSpec)
            assertNotNull("missing static let $name", m)
            return unescapeSwift(m!!.groupValues[1])
        }
        assertEquals(Spec.BRACKET_PAIRS, staticString("bracketPairs"))
        assertEquals(Spec.ZH_HANT_PUNCTUATION_PAIRS, staticString("zhHantPunctuationPairs"))
        assertEquals(Spec.JA_PUNCTUATION_PAIRS, staticString("jaPunctuationPairs"))

        val pairsSection = swiftSpec.substringAfter("public static let simplifiedCharacterPairs =")
            .substringBefore("public static let simplifiedTerms")
        val swiftSimplifiedPairs = strLiteral.findAll(pairsSection).joinToString("") { unescapeSwift(it.groupValues[1]) }
        assertEquals(Spec.SIMPLIFIED_CHARACTER_PAIRS, swiftSimplifiedPairs)

        // simplifiedTerms (13)
        val swiftSimplifiedTerms = Regex("""SimplifiedTerm\("([^"]+)", "([^"]+)"\)""").findAll(swiftSpec)
            .map { SimplifiedTerm(unescapeSwift(it.groupValues[1]), unescapeSwift(it.groupValues[2])) }
            .toList()
        assertEquals(swiftSimplifiedTerms, Spec.SIMPLIFIED_TERMS)

        // nonLocalTerms (24)
        val swiftNonLocal = Regex("""NonLocalTerm\(\.(\w+), "([^"]+)", "([^"]+)", (RailRegion\.allCases|\[[^\]]+])\)""")
            .findAll(swiftSpec)
            .map { m ->
                val lang = AppLanguage.entries.single { it.rawValue == m.groupValues[1] }
                val regionsRaw = m.groupValues[4]
                val regions = if (regionsRaw == "RailRegion.allCases") {
                    RailRegion.entries
                } else {
                    Regex("""\.(\w+)""").findAll(regionsRaw).map { r ->
                        RailRegion.entries.single { it.rawValue == r.groupValues[1] }
                    }.toList()
                }
                NonLocalTerm(lang, unescapeSwift(m.groupValues[2]), unescapeSwift(m.groupValues[3]), regions)
            }
            .toList()
        assertEquals(swiftNonLocal, Spec.NON_LOCAL_TERMS)

        // debugTokens (19)
        val swiftDebugTokens = Regex("""DebugToken\("((?:[^"\\]|\\.)*)", caseSensitive: (true|false)\)""")
            .findAll(swiftSpec)
            .map { DebugToken(unescapeSwift(it.groupValues[1]), it.groupValues[2].toBoolean()) }
            .toList()
        assertEquals(swiftDebugTokens, Spec.DEBUG_TOKENS)

        // All 59 GlossaryEntry records
        val entriesSection = swiftSpec.substringAfter("public static let entries: [GlossaryEntry] = [")
            .substringBefore("public static let referenceCases:")
        val entryPattern = Regex(
            """GlossaryEntry\(\s*id: "([^"]+)", region: \.(\w+), category: \.(\w+),\s*zhHant: "((?:[^"\\]|\\.)*)", ja: "((?:[^"\\]|\\.)*)", en: "((?:[^"\\]|\\.)*)",\s*prohibitedAliases: TrilingualAliases\(zhHant: \[([^\]]*)], ja: \[([^\]]*)], en: \[([^\]]*)]\),\s*maxDisplayWidthUnits: (\d+),\s*notes: "((?:[^"\\]|\\.)*)"\)""",
        )
        fun parseStringList(raw: String): List<String> =
            strLiteral.findAll(raw).map { unescapeSwift(it.groupValues[1]) }.toList()

        val swiftEntries = entryPattern.findAll(entriesSection).map { m ->
            GlossaryEntry(
                id = unescapeSwift(m.groupValues[1]),
                region = RailRegion.entries.single { it.rawValue == m.groupValues[2] },
                category = GlossaryCategory.entries.single { it.rawValue == m.groupValues[3] },
                zhHant = unescapeSwift(m.groupValues[4]),
                ja = unescapeSwift(m.groupValues[5]),
                en = unescapeSwift(m.groupValues[6]),
                prohibitedAliases = TrilingualAliases(
                    zhHant = parseStringList(m.groupValues[7]),
                    ja = parseStringList(m.groupValues[8]),
                    en = parseStringList(m.groupValues[9]),
                ),
                maxDisplayWidthUnits = m.groupValues[10].toInt(),
                notes = unescapeSwift(m.groupValues[11]),
            )
        }.toList()
        assertEquals(59, swiftEntries.size)
        assertEquals(swiftEntries, Spec.ENTRIES)

        // All 15 ReferenceCase records
        val refSection = swiftSpec.substringAfter("public static let referenceCases: [ReferenceCase] = [")
        val refPattern = Regex(
            """ReferenceCase\(\s*bundle: TrilingualCopyBundle\(\s*key: "([^"]+)", region: \.(\w+), slot: \.(\w+),\s*zhHant: "((?:[^"\\]|\\.)*)", ja: "((?:[^"\\]|\\.)*)", en: "((?:[^"\\]|\\.)*)"\),\s*expected: \[([^\]]*)]\)""",
        )
        val swiftCases = refPattern.findAll(refSection).map { m ->
            ReferenceCase(
                bundle = TrilingualCopyBundle(
                    key = unescapeSwift(m.groupValues[1]),
                    region = RailRegion.entries.single { it.rawValue == m.groupValues[2] },
                    slot = SlotBudget.entries.single { it.rawValue == m.groupValues[3] },
                    zhHant = unescapeSwift(m.groupValues[4]),
                    ja = unescapeSwift(m.groupValues[5]),
                    en = unescapeSwift(m.groupValues[6]),
                ),
                expected = parseStringList(m.groupValues[7]),
            )
        }.toList()
        assertEquals(15, swiftCases.size)
        assertEquals(swiftCases, Spec.REFERENCE_CASES)
    }

    @Test
    fun pythonAuditTablesMatchKotlin() {
        val tool = source("tools/localization-checks/trilingual_rail_glossary_audit.py")
        fun pyStrings(name: String): List<String> {
            val block = tool.substringAfter("$name = [").substringBefore("]")
            return Regex(""""([^"]+)"""").findAll(block).map { it.groupValues[1] }.toList()
        }
        assertEquals(AppLanguage.entries.map { it.rawValue }, pyStrings("LANGUAGES"))
        assertEquals(RailRegion.entries.map { it.rawValue }, pyStrings("REGIONS"))
        assertEquals(GlossaryCategory.entries.map { it.rawValue }, pyStrings("CATEGORIES"))
        val rules = pyStrings("CATALOG_RULES") + pyStrings("BATCH_RULES") + pyStrings("COPY_RULES")
        assertEquals(LanguageHygieneRule.entries.map { it.rawValue }, rules)
        val warnBlock = tool.substringAfter("WARNING_RULES = {").substringBefore("}")
        val pyWarnings = Regex(""""([^"]+)"""").findAll(warnBlock).map { it.groupValues[1] }.toSet()
        assertEquals(LanguageHygieneRule.WARNING_RULES.map { it.rawValue }.toSet(), pyWarnings)
        val budgetBlock = tool.substringAfter("SLOT_BUDGET = {").substringBefore("}")
        val pyBudgets = Regex(""""(\w+)": (\d+)""").findAll(budgetBlock)
            .associate { it.groupValues[1] to it.groupValues[2].toInt() }
        assertEquals(SlotBudget.entries.associate { it.rawValue to it.maxWidthUnits }, pyBudgets)

        val prefixBlock = tool.substringAfter("ID_PREFIX = {").substringBefore("}")
        val pyPrefixes = Regex(""""(\w+)": "(\w*)"""").findAll(prefixBlock)
            .associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(RailRegion.entries.associate { it.rawValue to it.idPrefix }, pyPrefixes)

        fun pyRanges(name: String): List<IntRange> {
            val block = tool.substringAfter("$name = [").substringBefore("]")
            return Regex("""\(0x([0-9A-Fa-f]+), 0x([0-9A-Fa-f]+)\)""").findAll(block)
                .map { it.groupValues[1].toInt(16)..it.groupValues[2].toInt(16) }
                .toList()
        }
        assertEquals(Spec.WIDE_RANGES, pyRanges("WIDE_RANGES"))
        assertEquals(Spec.ZERO_WIDTH_RANGES, pyRanges("ZERO_RANGES"))
        assertEquals(Spec.KANA_RANGES, pyRanges("KANA_RANGES"))

        val pyWs = Regex("""0x([0-9A-Fa-f]+)""").findAll(tool.substringAfter("WHITESPACE = [").substringBefore("]"))
            .map { it.groupValues[1].toInt(16) }.toList()
        assertEquals(Spec.WHITESPACE_SCALARS, pyWs)

        assertTrue("BRACKET_PAIRS = \"${Spec.BRACKET_PAIRS}\"" in tool)
        assertTrue("ZH_PUNCTUATION = \"${Spec.ZH_HANT_PUNCTUATION_PAIRS}\"" in tool)
        assertTrue("JA_PUNCTUATION = \"${Spec.JA_PUNCTUATION_PAIRS}\"" in tool)
    }

    /**
     * Formula and rule hash lock over both Swift files (comments and white
     * space stripped). When iOS changes, carry the change over to Kotlin first
     * and update these FNV-1a 64 digests last.
     */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        fun lock(code: String): String {
            var hash = 0xCBF2_9CE4_8422_2325uL
            for (byte in code.replace(Regex("\\s+"), "").encodeToByteArray()) {
                hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
            }
            return hash.toString(16)
        }
        assertEquals(
            "TrilingualRailGlossarySpec.swift changed: port it, then update this lock",
            "4dd94d3e115b6338",
            lock(swiftSpec),
        )
        assertEquals(
            "TrilingualRailGlossaryValidator.swift changed: port it, then update this lock",
            "d19973bfbe09996f",
            lock(swiftValidator),
        )
    }
}
