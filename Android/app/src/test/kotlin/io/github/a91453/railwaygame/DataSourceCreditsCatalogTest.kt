package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.data.CreditLanguage
import io.github.a91453.railwaygame.data.CreditSectionId
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Decision 1762: every map's open-data credits, the bundled licences and the region-aware map credits. */
class DataSourceCreditsCatalogTest {
    private val catalog = DataSourceCreditsCatalog

    private fun notices(id: CreditSectionId): List<String> =
        catalog.section(id).credits.flatMap { it.notice.all }

    private fun anyNotice(id: CreditSectionId, phrase: String) =
        assertTrue("${id.name} lacks \"$phrase\"", notices(id).any { it.contains(phrase) })

    /** [phrase] in every language's notice of at least one credit of the section. */
    private fun inEveryLanguage(id: CreditSectionId, phrase: String) {
        for (language in CreditLanguage.entries) {
            assertTrue(
                "${id.name} has no ${language.name} notice with \"$phrase\"",
                catalog.section(id).credits.any { it.notice.of(language).contains(phrase) },
            )
        }
    }

    @Test
    fun everyRegion_theWholeMap_andTheLibraries_areListed() {
        assertEquals(CreditSectionId.entries.toList(), catalog.sections.map { it.id })
        for (section in catalog.sections) {
            assertTrue(section.id.name, section.credits.isNotEmpty())
            for (credit in section.credits) {
                for (text in credit.title.all + credit.detail.all + credit.notice.all) {
                    assertTrue("${credit.id} has an empty text", text.isNotBlank())
                }
                for (link in credit.links) assertTrue(link.url, link.url.startsWith("https://"))
            }
        }
        val ids = catalog.sections.flatMap { it.credits }.map { it.id }
        // Kyushu and Kansai share Japan's national sources; nothing else twice.
        val japan = catalog.section(CreditSectionId.KYUSHU).credits.map { it.id }.toSet() intersect
            catalog.section(CreditSectionId.KANSAI).credits.map { it.id }.toSet()
        assertEquals(ids.size - japan.size, ids.toSet().size)
        val global = catalog.section(CreditSectionId.GLOBAL).credits.map { it.id }
        assertEquals(listOf("openStreetMap", "openMapTiles", "overture", "worldPop", "copernicusDem", "esaWorldCover"), global)
        val libraries = catalog.section(CreditSectionId.OPEN_SOURCE).credits.map { it.id }
        assertEquals(listOf("maplibre", "filament", "notoSans", "androidx", "swiftRuntime", "libcxx"), libraries)
        assertTrue(catalog.section(CreditSectionId.OPEN_SOURCE).credits.all { it.licenses.isNotEmpty() })
    }

    @Test
    fun statutoryPhrases_areKeptWordForWord() {
        // Taiwan: the Open Government Data License's sentence and its link.
        inEveryLanguage(CreditSectionId.TAIWAN, "Open Government Data License")
        anyNotice(CreditSectionId.TAIWAN, "政府資料開放授權條款")
        anyNotice(CreditSectionId.TAIWAN, "（此開放資料依政府資料開放授權條款（Open Government Data License）第 1 版進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。）")
        assertTrue(catalog.section(CreditSectionId.TAIWAN).credits.all { credit -> credit.links.any { it.url == "https://data.gov.tw/license" } })
        inEveryLanguage(CreditSectionId.TAIWAN, "TDX")
        // The Copernicus DEM statement, one text in every language.
        val copernicus = catalog.section(CreditSectionId.GLOBAL).credits.single { it.id == "copernicusDem" }.notice
        for (text in copernicus.all) {
            assertEquals(DataSourceCreditsCatalog.COPERNICUS_DEM_STATEMENT, text)
            assertTrue(text.contains("© DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved."))
        }
        // Finland: Digitraffic's line and MML 10 m / 2 m release months (decision 1799).
        inEveryLanguage(CreditSectionId.ROVANIEMI, "Source: Fintraffic / digitraffic.fi, license CC 4.0 BY")
        anyNotice(CreditSectionId.ROVANIEMI, "National Land Survey of Finland")
        anyNotice(CreditSectionId.ROVANIEMI, "Maanmittauslaitos")
        anyNotice(CreditSectionId.ROVANIEMI, "Elevation model 10 m, 08/2023")
        anyNotice(CreditSectionId.ROVANIEMI, "Elevation model 2 m, 08/2023")
        anyNotice(CreditSectionId.ROVANIEMI, "2 公尺高程模型 2023 年 8 月")
        anyNotice(CreditSectionId.ROVANIEMI, "Statistics Finland")
        anyNotice(CreditSectionId.ROVANIEMI, "Digiroad")
        // Japan: the 「…を加工して作成」 lines, in every language.
        for (id in listOf(CreditSectionId.KYUSHU, CreditSectionId.KANSAI)) {
            inEveryLanguage(id, "を加工して作成")
            inEveryLanguage(id, DataSourceCreditsCatalog.MLIT_RAILWAY_LINE)
            inEveryLanguage(id, DataSourceCreditsCatalog.GSI_ELEVATION_LINE)
            inEveryLanguage(id, DataSourceCreditsCatalog.ESTAT_LINE)
            inEveryLanguage(id, DataSourceCreditsCatalog.PLATEAU_LINE)
            anyNotice(id, "PDL 1.0")
        }
        anyNotice(CreditSectionId.KYUSHU, "CC BY 2.1 JP")
        // Hong Kong: DATA.GOV.HK and the CSDI Portal, with their terms.
        inEveryLanguage(CreditSectionId.HONG_KONG, "DATA.GOV.HK")
        inEveryLanguage(CreditSectionId.HONG_KONG, "CSDI")
        val hkLinks = catalog.section(CreditSectionId.HONG_KONG).credits.flatMap { it.links }.map { it.url }
        assertTrue("https://data.gov.hk/en/terms-and-conditions" in hkLinks)
        assertTrue("https://portal.csdi.gov.hk/csdi-webpage/doc/TNC" in hkLinks)
        // The whole map's (decision 1799 & 1815: Taiwan and Kyushu Overture releases aligned with iOS).
        inEveryLanguage(CreditSectionId.GLOBAL, "OpenStreetMap")
        inEveryLanguage(CreditSectionId.GLOBAL, "ODbL")
        inEveryLanguage(CreditSectionId.GLOBAL, "Overture Maps")
        assertEquals("2026-12-16.0", DataSourceCreditsCatalog.TAIWAN_OVERTURE_BUILDINGS_RELEASE)
        assertEquals("2026-11-18.0", DataSourceCreditsCatalog.KYUSHU_OVERTURE_BUILDINGS_RELEASE)
        inEveryLanguage(CreditSectionId.GLOBAL, DataSourceCreditsCatalog.TAIWAN_OVERTURE_BUILDINGS_RELEASE)
        inEveryLanguage(CreditSectionId.GLOBAL, DataSourceCreditsCatalog.KYUSHU_OVERTURE_BUILDINGS_RELEASE)
        inEveryLanguage(CreditSectionId.GLOBAL, "Microsoft ML Building Footprints")
        inEveryLanguage(CreditSectionId.GLOBAL, "© ESA WorldCover project")
        inEveryLanguage(CreditSectionId.OPEN_SOURCE, "SIL Open Font License 1.1")
        assertTrue(catalog.section(CreditSectionId.OPEN_SOURCE).credits.any { it.title.en == "Noto Sans" })
    }

    @Test
    fun everyLicenceText_theAppCarries_isThereAndWhole() {
        val main = StringsAndWiringTestSources.mainDir()
        val referenced = catalog.sections.flatMap { it.credits }.flatMap { it.licenses }.toSet()
        assertEquals(catalog.bundledLicenses.toSet(), referenced)
        for (license in catalog.bundledLicenses) {
            assertTrue(license.assetPath, license.assetPath.startsWith("licenses/"))
            // Noto Sans's comes from the iOS app's copy at build time (build.gradle.kts).
            val file = if (license == DataSourceCreditsCatalog.NOTO_SANS_OFL) {
                StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/Licenses/NotoSans-OFL.txt")
            } else {
                File(main, "assets/${license.assetPath}")
            }
            assertTrue("${file.path} is missing", file.isFile)
            assertTrue("${file.path} is empty", file.length() > 1_000)
        }
        val apache = File(main, "assets/licenses/Apache-2.0.txt").readText()
        assertTrue(apache.contains("Version 2.0, January 2004"))
        assertTrue(apache.contains("END OF TERMS AND CONDITIONS"))
        assertTrue(File(main, "assets/licenses/Swift-Runtime-Exception.txt").readText().contains("Runtime Library Exception"))
        assertTrue(File(main, "assets/licenses/LLVM-Exception.txt").readText().contains("LLVM Exceptions to the Apache 2.0 License"))
        val mapLibre = File(main, "assets/licenses/MapLibre-BSD-2-Clause.txt").readText()
        assertTrue(mapLibre.contains("Copyright (c) 2021 MapLibre contributors"))
        assertTrue(mapLibre.contains("Redistributions in binary form must reproduce the above copyright"))
        assertFalse("iOS-only Metal notice", mapLibre.contains("Metal-cpp"))

        val gradle = File(main.parentFile.parentFile, "build.gradle.kts").readText()
        assertTrue(gradle.contains("""from(repository.resolve("RailwayGameApp/Resources/Licenses/NotoSans-OFL.txt"))"""))
        val viewer = StringsAndWiringTestSources.source("ui/panels/DataSourceCreditSections.kt")
        assertTrue(viewer.contains("context.assets.open(license.assetPath)"))
        assertTrue(viewer.contains("withContext(Dispatchers.IO)"))
    }

    @Test
    fun theOpenMapsRegion_comesFirst() {
        val cases = mapOf(
            null to CreditSectionId.TAIWAN,
            "taiwan" to CreditSectionId.TAIWAN,
            "hongKong" to CreditSectionId.HONG_KONG,
            "fukuoka" to CreditSectionId.KYUSHU,
            "kyushu" to CreditSectionId.KYUSHU,
            "jp-kansai" to CreditSectionId.KANSAI,
            "rovaniemi" to CreditSectionId.ROVANIEMI,
        )
        for ((region, first) in cases) {
            val ordered = catalog.orderedFor(region)
            assertEquals(region.toString(), first, ordered.first().id)
            assertEquals(catalog.sections.map { it.id }.toSet(), ordered.map { it.id }.toSet())
            assertEquals(catalog.sections.size, ordered.size)
        }
    }

    @Test
    fun theCornerCredit_namesEachMapsOwnSources() {
        val en = CreditLanguage.ENGLISH
        assertEquals(
            "© OpenStreetMap · Overture Maps · MOI DTM · Copernicus DEM · © ESA WorldCover · MOTC TDX",
            catalog.map3DCorner("taiwan", en),
        )
        assertEquals(catalog.map3DCorner("taiwan", en), catalog.map3DCorner(null, en))
        assertEquals("© OpenStreetMap · Overture Maps · LandsD / CSDI", catalog.map3DCorner("hongKong", en))
        assertEquals("© OpenStreetMap · GSI · PLATEAU · Overture Maps", catalog.map3DCorner("fukuoka", en))
        assertEquals("© OpenStreetMap · GSI · PLATEAU · Overture Maps", catalog.map3DCorner("jp-kansai", en))
        assertEquals("© OpenStreetMap · MML · Fintraffic", catalog.map3DCorner("rovaniemi", en))
        assertTrue(catalog.map3DCorner("taiwan", CreditLanguage.CHINESE).contains("內政部 DTM"))
        assertTrue(catalog.map3DCorner("fukuoka", CreditLanguage.JAPANESE).contains("国土地理院"))
        for (region in listOf(null, "hongKong", "fukuoka", "jp-kansai", "rovaniemi")) {
            for (language in CreditLanguage.entries) {
                assertTrue(catalog.map3DCorner(region, language).startsWith("© OpenStreetMap"))
            }
        }
        assertEquals(CreditLanguage.CHINESE, CreditLanguage.of("zh"))
        assertEquals(CreditLanguage.JAPANESE, CreditLanguage.of("ja"))
        assertEquals(CreditLanguage.ENGLISH, CreditLanguage.of("fi"))

        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val slot = screen.substring(screen.indexOf("private fun OsmAttribution3DHudSlot("), screen.indexOf("fun GameHudOverlay("))
        assertTrue(slot.contains("DataSourceCreditsCatalog.map3DCorner(regionId, rememberCreditLanguage())"))
        assertTrue(slot.contains(".clickable(role = Role.Button, onClick = onOpenSources)"))
        assertTrue(screen.contains("regionId = liveRegion?.regionId,\n                        onOpenSources = openSourcesAndLicences,"))
    }

    @Test
    fun theTerrainSource_isCreditedForEveryMap() {
        val styles = listOf("light", "dark").map { File(StringsAndWiringTestSources.mainDir(), "assets/basemap/style-$it.json").readText() }
        // Taiwan's is written into the bundled styles, which come back unchanged.
        for (json in styles) {
            @Suppress("UNCHECKED_CAST")
            val terrain = ((StyleJson.parse(json) as Map<String, Any?>)["sources"] as Map<String, Map<String, Any?>>)["terrain"]!!
            assertEquals(catalog.terrainAttribution("taiwan"), terrain["attribution"])
            assertEquals(catalog.terrainAttribution(null), terrain["attribution"])
        }
        assertTrue(catalog.terrainAttribution("taiwan").contains("MOI DTM"))
        assertTrue(catalog.terrainAttribution("taiwan").contains("Copernicus DEM"))
        val expected = mapOf(
            "hongKong" to "CSDI",
            "fukuoka" to "国土地理院の標高タイルを加工して作成",
            "jp-kansai" to "国土地理院の標高タイルを加工して作成",
            "rovaniemi" to "National Land Survey of Finland",
        )
        for ((region, phrase) in expected) {
            val sources = ResolvedBasemapSources(
                regionId = region,
                basemapUrl = "pmtiles://file:///data/files/assetpacks/mappacks/$region/basemap.pmtiles",
                terrainUrl = "pmtiles://file:///data/files/assetpacks/mappacks/$region/terrain.pmtiles",
            )
            for (json in styles) {
                @Suppress("UNCHECKED_CAST")
                val after = StyleJson.parse(TrainMapStyleRewriter.rewrite(json, sources)) as Map<String, Any?>
                @Suppress("UNCHECKED_CAST")
                val terrain = (after["sources"] as Map<String, Map<String, Any?>>)["terrain"]!!
                val attribution = terrain["attribution"] as String
                assertEquals(catalog.terrainAttribution(region), attribution)
                assertTrue("$region: $attribution", attribution.contains(phrase))
                assertNotEquals(catalog.terrainAttribution("taiwan"), attribution)
                assertEquals(sources.terrainUrl, terrain["url"])
            }
        }
    }
}
