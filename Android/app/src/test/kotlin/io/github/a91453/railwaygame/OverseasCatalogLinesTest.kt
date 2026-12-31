package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

/** Decisions 2229 and 2241: the build panel's names for the lines the four maps outside Taiwan sell. */
class OverseasCatalogLinesTest {
    private data class Row(val key: String, val code: String, val name: String)

    /** The lines GameCoreC sells, as its source lists them. */
    private fun catalog(): List<Row> {
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/OverseasLineCatalog.swift").readText()
        return Regex("""key: "([^"]+)", code: "([^"]+)", name: "([^"]+)"""").findAll(swift)
            .map { Row(it.groupValues[1], it.groupValues[2], it.groupValues[3]) }.toList()
    }

    @Test
    fun everyLineSold_isNamedInThreeLanguages_asIOSNamesIt() {
        val sold = catalog()
        assertEquals(8 + 16 + 17, sold.size)
        assertEquals(sold.map { it.key }, OverseasCatalogLines.keys)
        val iOS = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/OverseasMaps.swift").readText()
        val iOSJapanese = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/RealLineAcquisition.swift").readText()
        for (line in sold) {
            val (system, network) = line.key.split(":")
            val names = Regex("""\("$system", "$network", "([^"]+)", "([^"]+)",""").find(iOS)!!.groupValues
            assertEquals(line.key, names[1], OverseasCatalogLines.name(line.key, AdvisorLanguage.ENGLISH))
            assertEquals(line.key, names[2], OverseasCatalogLines.name(line.key, AdvisorLanguage.TRADITIONAL_CHINESE))
            assertEquals("GameCoreC's own name", line.name, OverseasCatalogLines.name(line.key, AdvisorLanguage.TRADITIONAL_CHINESE))
            val japanese = OverseasCatalogLines.name(line.key, AdvisorLanguage.JAPANESE)!!
            assertFalse("$japanese has a Chinese form", japanese.any { it in "綫鐵將號豐國戶兒關氣" })
            // The line's Japanese name on iOS, where it is written out there.
            Regex(""""${Regex.escape("$system|$network")}": "([^"]+)"""").find(iOSJapanese)?.let {
                assertEquals(line.key, it.groupValues[1], japanese)
            }
        }
    }

    @Test
    fun aLineOfAnotherMap_keepsItsOwnName() {
        for (key in listOf("tymc:A", "trtc:BL", "sanying:LB", "jreast:JY", "")) {
            assertNull(key, OverseasCatalogLines.name(key, AdvisorLanguage.ENGLISH))
        }
        val panel = StringsAndWiringTestSources.source("ui/panels/InteractivePanels.kt")
        assertTrue(panel.contains("OverseasCatalogLines.name(line.key, OperationalAdvisorLanguage.of(rememberPanelLocale().language)) ?: line.defaultName"))
        assertTrue(panel.contains("if (!OverseasCatalogLines.isMainLine(item.key))"))
    }

    @Test
    fun metrosTramsAndTheMonorail_areNotMainLine() {
        val others = catalog().map { it.key }.filterNot(OverseasCatalogLines::isMainLine)
        assertEquals(
            setOf("hkmtr", "osakametro", "fksubway", "kumamotocity", "nagasakitram", "kagoshimatram", "kitakyushumonorail"),
            others.map { it.substringBefore(':') }.toSet(),
        )
        assertTrue(OverseasCatalogLines.isMainLine("vr:KJA"))
        assertTrue(OverseasCatalogLines.isMainLine("kyushushinkansen:KS"))
        assertFalse(OverseasCatalogLines.isMainLine("trtc:BL"))
    }

    @Test
    fun aLineBuilt_isFoundByItsCodeBeforeItsName() {
        // 西九州新幹線 holds 九州新幹線's name, so the codes of a map's lines have to differ.
        val panel = StringsAndWiringTestSources.source("ui/panels/InteractivePanels.kt")
        val byCode = panel.indexOf("activeLines.firstOrNull { it.code.equals(item.code, ignoreCase = true) }")
        val byName = panel.indexOf("activeLines.firstOrNull { it.name.contains(item.defaultName, ignoreCase = true) }")
        assertTrue(byCode in 0 until byName)
        val sold = catalog()
        for (map in listOf(sold.take(6), sold.slice(6..7), sold.slice(8..23), sold.drop(24))) {
            assertEquals(map.size, map.map { it.code }.toSet().size)
        }
    }

    @Test
    fun aLinesPrice_isReadable_andGatesItsPurchase() {
        // The Kemijärvi Line's price, three stations and three two-car trains.
        val line = BuyableLineSummary(
            key = "vr:KJA", code = "KJA", defaultName = "凱米耶爾維線", colorRgb = 0x3FA535, stationCount = 3,
            trackLengthMetres = 78_000L, costCents = 351_000_000L, isOwned = false, isAffordable = true, isElevated = false,
            isLightRail = false, isUnderground = false, initialTrains = 3, carsPerTrain = 2, defaultHeadwayMinutes = 60,
        )
        assertEquals("NT$ 3.5M", formatCompactMoney(line.costCents, Locale.US))
        assertEquals("NT$ 351.0 萬", formatCompactMoney(line.costCents, Locale.TAIWAN))
        assertTrue(canPurchaseCatalogLine(line, balanceCents = 15_000_000_000L, unlimitedFunds = false))
        assertFalse(canPurchaseCatalogLine(line, balanceCents = 350_999_999L, unlimitedFunds = false))
        assertEquals(listOf(line), filterCatalogLines(listOf(line), BuildCatalogFilter.AVAILABLE))
    }
}
