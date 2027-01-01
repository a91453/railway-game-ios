package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.data.CreditLanguage
import io.github.a91453.railwaygame.data.CreditSectionId
import io.github.a91453.railwaygame.data.CreditText
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import io.github.a91453.railwaygame.ui.panels.SUPPORT_EMAIL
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
        assertEquals("an id twice", ids.size, ids.toSet().size)
        val global = catalog.section(CreditSectionId.GLOBAL).credits.map { it.id }
        assertEquals(listOf("openStreetMap", "openMapTiles", "overture", "worldPop", "copernicusDem", "esaWorldCover", "meshy", "kenney", "platformNameBoards"), global)
        val libraries = catalog.section(CreditSectionId.OPEN_SOURCE).credits.map { it.id }
        assertEquals(listOf("maplibre", "filament", "notoSans", "androidx", "playAssetDelivery", "playBilling", "swiftRuntime", "libcxx", "mitNotices", "earcut"), libraries)
        // Google's own libraries are under Google's terms, which are its pages; every open-source one opens its text offline.
        assertEquals(listOf("playAssetDelivery", "playBilling"), catalog.section(CreditSectionId.OPEN_SOURCE).credits.filter { it.licenses.isEmpty() }.map { it.id })
    }

    /** Decision 1973: how many credits each section has; a source dropped by accident turns this red. */
    @Test
    fun everySection_hasAllItsCredits_andEveryLinkIsWhole() {
        val counts = mapOf(
            CreditSectionId.GLOBAL to 9,
            CreditSectionId.TAIWAN to 21,
            CreditSectionId.HONG_KONG to 12,
            CreditSectionId.KYUSHU to 20,
            CreditSectionId.KANSAI to 12,
            CreditSectionId.ROVANIEMI to 8,
            CreditSectionId.SOUNDS to 2,
            CreditSectionId.OPEN_SOURCE to 10,
        )
        assertEquals(counts, catalog.sections.associate { it.id to it.credits.size })
        for (credit in catalog.sections.flatMap { it.credits }) {
            assertEquals("${credit.id} links twice to one page", credit.links.size, credit.links.map { it.url }.toSet().size)
            for (link in credit.links) {
                val address = java.net.URI(link.url)
                assertEquals(link.url, "https", address.scheme)
                assertTrue(link.url, address.host.contains('.') && link.url.none { it.isWhitespace() })
                assertTrue("${credit.id}: ${link.url} has no name", link.title.all.all { it.isNotBlank() })
            }
        }
    }

    /** Decision 2448: no share-alike work is on the page, and none is said to be free of terms it has. */
    @Test
    fun noCredit_isShareAlike() {
        // The ODbL's own share-alike is met by its written offer; these would bind the game's own work.
        val shareAlike = Regex("""BY[- ]?(NC[- ]?)?SA\b|/by-(nc-)?sa/|Share-?Alike|相同方式分享|継承|OpenNGC""", RegexOption.IGNORE_CASE)
        for (wrong in listOf("CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/", "創用 CC 姓名標示-相同方式分享", "表示-継承 4.0", "OpenNGC")) {
            assertTrue(wrong, shareAlike.containsMatchIn(wrong))
        }
        assertFalse(shareAlike.containsMatchIn("CC BY 4.0"))
        for (credit in catalog.sections.flatMap { it.credits }) {
            val texts = (listOf(credit.title, credit.detail, credit.notice) + credit.links.map { it.title }).flatMap { it.all } + credit.links.map { it.url }
            for (text in texts) assertFalse("${credit.id}: $text", shareAlike.containsMatchIn(text))
        }
    }

    /** Decision 1973: Koshien's heights, the Saigō statue's photograph and the motor's recordings, each under its own terms. */
    @Test
    fun theCreditsAndroidLacked_nameTheirSourceAndLicence() {
        val credits = catalog.sections.flatMap { it.credits }.associateBy { it.id }
        val koshien = credits.getValue("kansaiKoshien")
        for (notice in koshien.notice.all) {
            assertTrue(notice, notice.contains("兵庫県_全域DSM（2010年度～2018年度）、兵庫県"))
            assertTrue(notice, notice.contains("CC BY 4.0"))
        }
        val addresses = koshien.links.map { it.url }
        assertTrue("https://www.geospatial.jp/ckan/dataset/2010-2018-hyogo-geo-potal" in addresses)
        assertTrue("https://creativecommons.org/licenses/by/4.0/" in addresses)

        val statue = credits.getValue("meshy")
        for (notice in statue.notice.all) for (phrase in listOf("Bakkai", "CC BY 3.0", "Wikimedia Commons")) assertTrue(notice, notice.contains(phrase))
        val motor = credits.getValue("motorSound")
        for (notice in motor.notice.all) for (phrase in listOf("てつおん素材", "GAPAN 月本國", "https://gepponkoku.nation.jp")) assertTrue(notice, notice.contains(phrase))
        for (notice in credits.getValue("music").notice.all) {
            for (phrase in listOf("Alexander Holm", "Salamander Grand Piano V3", "CC BY 3.0", "CC0 1.0")) assertTrue(notice, notice.contains(phrase))
        }
        // The ODbL: where the files made from its data can be had.
        val offers = credits.getValue("openStreetMap").notice
        assertTrue(offers.en.contains("a complete machine-readable copy under the same licence"))
        assertTrue(offers.zh.contains("相同授權") && offers.ja.contains("同じライセンス"))
        // Decision 2448: and whom to write to, in every language.
        for (offer in offers.all) assertTrue(offer, SUPPORT_EMAIL in offer)
        assertFalse(offers.ja, "the developer" in offers.ja)
    }

    /** Decision 1973: Japan's PDL 1.0 asks who processed the data, under both Japanese maps and drawn on the page. */
    @Test
    fun theJapaneseMaps_sayWhoProcessedTheData() {
        for (section in catalog.sections) {
            val japanese = section.id == CreditSectionId.KYUSHU || section.id == CreditSectionId.KANSAI
            assertEquals(section.id.name, if (japanese) DataSourceCreditsCatalog.JAPAN_PROCESSING_NOTE else null, section.footer)
        }
        for (text in DataSourceCreditsCatalog.JAPAN_PROCESSING_NOTE.all) assertTrue(text, text.contains("「…を加工して作成」"))
        assertEquals(3, DataSourceCreditsCatalog.JAPAN_PROCESSING_NOTE.all.toSet().size)
        val page = StringsAndWiringTestSources.source("ui/panels/DataSourceCreditSections.kt")
        assertTrue(page.contains("section.footer?.let { footer ->"))
        assertTrue(page.contains("text = footer.of(language)"))
    }

    @Test
    fun statutoryPhrases_areKeptWordForWord() {
        // Taiwan: the Open Government Data License's sentence and its link.
        inEveryLanguage(CreditSectionId.TAIWAN, "Open Government Data License")
        anyNotice(CreditSectionId.TAIWAN, "政府資料開放授權條款")
        anyNotice(CreditSectionId.TAIWAN, "（此開放資料依政府資料開放授權條款（Open Government Data License）第 1 版進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。）")
        for (credit in catalog.section(CreditSectionId.TAIWAN).credits) {
            if ("Open Government Data License" !in credit.notice.en) continue
            assertTrue(credit.id, credit.links.any { it.url == "https://data.gov.tw/license" })
        }
        inEveryLanguage(CreditSectionId.TAIWAN, "TDX")
        // The Copernicus DEM statement, one text in every language.
        val copernicus = catalog.section(CreditSectionId.GLOBAL).credits.single { it.id == "copernicusDem" }.notice
        for (text in copernicus.all) {
            assertEquals(DataSourceCreditsCatalog.COPERNICUS_DEM_STATEMENT, text)
            assertTrue(text.contains("© DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved."))
        }
        // Finland: Digitraffic's line and MML 10 m / 2 m release months (decision 1799).
        assertEquals("Source: Fintraffic / digitraffic.fi, license CC 4.0 BY", DataSourceCreditsCatalog.DIGITRAFFIC_SOURCE_LINE)
        inEveryLanguage(CreditSectionId.ROVANIEMI, DataSourceCreditsCatalog.DIGITRAFFIC_SOURCE_LINE)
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
            assertTrue(id.name, catalog.section(id).credits.flatMap { it.links }.any { "PDL 1.0" in it.title.en })
        }
        inEveryLanguage(CreditSectionId.KYUSHU, DataSourceCreditsCatalog.PLATEAU_LINE)
        val cities = mapOf(
            CreditSectionId.KYUSHU to listOf("北九州市（2020）", "久留米市（2020）", "武雄市（2022）", "鳥栖市（2025）", "佐世保市（2022）"),
            CreditSectionId.KANSAI to listOf("大阪市（2025）", "京都市（2025）"),
        )
        for ((id, names) in cities) for (city in names) inEveryLanguage(id, "3D都市モデル（Project PLATEAU）$city（国土交通省／${city.substringBefore('（')}）")
        anyNotice(CreditSectionId.KYUSHU, "CC BY 2.1 JP")
        // Hong Kong: DATA.GOV.HK and the CSDI Portal, with their terms.
        inEveryLanguage(CreditSectionId.HONG_KONG, "DATA.GOV.HK")
        inEveryLanguage(CreditSectionId.HONG_KONG, "CSDI")
        val hkLinks = catalog.section(CreditSectionId.HONG_KONG).credits.flatMap { it.links }.map { it.url }
        assertTrue("https://data.gov.hk/en/terms-and-conditions" in hkLinks)
        assertTrue("https://portal.csdi.gov.hk/csdi-webpage/doc/TNC" in hkLinks)
        // The whole map's (decision 1799 & 1815: Taiwan and Kyushu Overture release aligned with iOS).
        inEveryLanguage(CreditSectionId.GLOBAL, "OpenStreetMap")
        inEveryLanguage(CreditSectionId.GLOBAL, "ODbL")
        inEveryLanguage(CreditSectionId.GLOBAL, "Overture Maps")
        assertEquals("2026-12-16.0", DataSourceCreditsCatalog.OVERTURE_BUILDINGS_RELEASE)
        inEveryLanguage(CreditSectionId.GLOBAL, DataSourceCreditsCatalog.OVERTURE_BUILDINGS_RELEASE)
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
            // Noto Sans's and earcut's come from the iOS app's copies at build time (build.gradle.kts).
            val file = if (license == DataSourceCreditsCatalog.NOTO_SANS_OFL || license == DataSourceCreditsCatalog.EARCUT_ISC) {
                StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/Licenses/${license.assetPath.substringAfter('/')}")
            } else {
                File(main, "assets/${license.assetPath}")
            }
            assertTrue("${file.path} is missing", file.isFile)
            // The whole ISC licence is 738 bytes; the others are longer than 1,000.
            assertTrue("${file.path} is empty", file.length() > if (license == DataSourceCreditsCatalog.EARCUT_ISC) 700 else 1_000)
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

        val gradle = File(requireNotNull(main.absoluteFile.parentFile?.parentFile), "build.gradle.kts").readText()
        assertTrue(gradle.contains("""from(repository.resolve("RailwayGameApp/Resources/Licenses/NotoSans-OFL.txt"))"""))
        val viewer = StringsAndWiringTestSources.source("ui/panels/DataSourceCreditSections.kt")
        assertTrue(viewer.contains("context.assets.open(license.assetPath)"))
        assertTrue(viewer.contains("withContext(Dispatchers.IO)"))
    }

    /** Decision 2381: the build copies earcut's licence in, whole, and its credit opens it. */
    @Test
    fun earcutsLicence_isInTheAppsAssets_andMatchesThePort() {
        val license = DataSourceCreditsCatalog.EARCUT_ISC
        assertEquals("licenses/earcut-ISC.txt", license.assetPath)
        val main = StringsAndWiringTestSources.mainDir()
        val original = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/Licenses/earcut-ISC.txt").readText()
        // copyGameAssets runs before every build (preBuild), so its copy is there when this test runs.
        val packed = File(requireNotNull(main.absoluteFile.parentFile?.parentFile), "build/generated/gameAssets/${license.assetPath}")
        assertTrue("${packed.path} is not in the app's assets", packed.isFile)
        assertEquals(original, packed.readText())
        val words = original.split(Regex("\\s+")).joinToString(" ")
        for (part in listOf(
            "ISC License",
            "Copyright (c) 2016, Mapbox",
            "provided that the above copyright notice and this permission notice appear in all copies",
            "THE SOFTWARE IS PROVIDED \"AS IS\"",
        )) assertTrue(part, words.contains(part))
        assertTrue(StringsAndWiringTestSources.source("Map3DRealGroundEngine.kt").contains("Copyright (c) 2016, Mapbox"))
        val credit = catalog.section(CreditSectionId.OPEN_SOURCE).credits.single { license in it.licenses }
        assertEquals("earcut", credit.id)
        for (notice in credit.notice.all) assertTrue(notice, notice.contains("Copyright (c) 2016, Mapbox") && notice.contains("ISC"))
    }

    /** Decision 1957 & 2465: the MIT projects' notices, offline, as iOS carries them (decision 1869). */
    @Test
    fun theMitNotices_nameAllProjects_andCarryTheWholeLicence() {
        val license = DataSourceCreditsCatalog.MIT_NOTICES
        assertEquals("licenses/MIT-notices.txt", license.assetPath)
        val text = File(StringsAndWiringTestSources.mainDir(), "assets/${license.assetPath}").readText()
        assertEquals(StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/Licenses/MIT-notices.txt").readText(), text)
        // Each project's name, address and copyright lines stand in one paragraph.
        val paragraphs = text.split("\n\n")
        val projects = mapOf(
            "Mini Tokyo 3D, ${DataSourceCreditsCatalog.MINI_TOKYO_3D_URL}" to listOf("Copyright (c) 2019-2026 Akihiko Kusanagi"),
            "ImmersiveMap, ${DataSourceCreditsCatalog.IMMERSIVE_MAP_URL}" to
                listOf("Copyright (c) 2025-2026 ImmersiveMap contributors", "Copyright (c) 2025-2026 Artem Bobkin"),
            "Slop New York, ${DataSourceCreditsCatalog.SLOP_NEW_YORK_URL}" to listOf("Copyright (c) 2026 Mr.doob"),
            "Hash without Sine (hash12), ${DataSourceCreditsCatalog.HASH_WITHOUT_SINE_URL}" to
                listOf("Copyright (c) 2014 David Hoskins (Dave Hoskins)"),
        )
        val credit = catalog.section(CreditSectionId.OPEN_SOURCE).credits.single { license in it.licenses }
        for ((heading, copyrights) in projects) {
            val paragraph = paragraphs.single { it.startsWith(heading) }
            for (copyright in copyrights) {
                assertTrue("$heading lacks $copyright", paragraph.contains(copyright))
                for (notice in credit.notice.all) assertTrue("the credit lacks $copyright", notice.contains(copyright))
            }
        }
        assertEquals(projects.keys.map { it.substringAfter(", ") }, credit.links.map { it.url })
        for (notice in credit.notice.all) assertTrue(notice, notice.contains("MIT"))
        val words = text.split(Regex("\\s+")).joinToString(" ")
        for (clause in listOf(
            "MIT License Permission is hereby granted, free of charge, to any person obtaining a copy",
            "The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.",
            "THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND",
            "OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.",
        )) {
            assertTrue("the licence lacks: $clause", words.contains(clause))
        }
    }

    /** Decision 1957: only a proper name or a statement with one lawful wording shows a Japanese or Chinese player the English. */
    @Test
    fun everyCredit_isWrittenInJapaneseAndChinese() {
        val kana = Regex("[\\u3041-\\u3096\\u30a1-\\u30fa]")
        val han = Regex("[\\u4e00-\\u9fff]")
        // The Open Government Data License's sentence, beside which the Japanese must say the source itself.
        val statutory = DataSourceCreditsCatalog.TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION
        fun check(what: String, text: CreditText) {
            val ja = text.ja.removeSuffix(statutory.ja)
            val zh = text.zh.removeSuffix(statutory.zh)
            assertNotEquals("$what falls back to English in Japanese", text.en, text.ja)
            assertNotEquals("$what falls back to English in Chinese", text.en, text.zh)
            // Decisions 1973 and 2406: iOS's lines of nouns, Japanese with no kana in them.
            if (what !in listOf("taoyuanMetro.notice", "nlsc.notice")) assertTrue("$what has no Japanese: $ja", kana.containsMatchIn(ja))
            assertTrue("$what has no Chinese: $zh", han.containsMatchIn(zh))
        }
        for (section in catalog.sections) {
            for (credit in section.credits) {
                check("${credit.id}.detail", credit.detail)
                if (credit.id == "copernicusDem") {
                    assertEquals(setOf(DataSourceCreditsCatalog.COPERNICUS_DEM_STATEMENT), credit.notice.all.toSet())
                } else {
                    check("${credit.id}.notice", credit.notice)
                }
            }
        }
        // The titles left in English are proper names.
        val properNames = setOf(
            "openMapTiles", "worldPop", "copernicusDem", "esaWorldCover", "meshy", "hongKongMTR",
            "maplibre", "filament", "notoSans", "swiftRuntime", "libcxx", "mitNotices", "earcut",
            "kenney", "platformNameBoards", "playAssetDelivery", "playBilling",
        )
        val english = catalog.sections.flatMap { it.credits }.filter { it.title.ja == it.title.en || it.title.zh == it.title.en }
        assertEquals(properNames, english.map { it.id }.toSet())

        // Rovaniemi's: the provider, the dataset, its date and the licence, in Japanese.
        val rovaniemi = catalog.section(CreditSectionId.ROVANIEMI).credits.associateBy { it.id }
        val expected = mapOf(
            "rovaniemiBuildings" to listOf("フィンランド国立土地測量局", "Maanmittauslaitos", "3D建物（2022年）", "表示 4.0"),
            "rovaniemiTerrain" to listOf("フィンランド国立土地測量局", "Maanmittauslaitos", "標高モデル 10 m（2023年8月）", "表示 4.0"),
            "rovaniemiStreetLevels" to listOf("Väylävirasto", "Digiroad（CC BY 4.0）", "Elevation model 2 m, 08/2023（CC BY 4.0）"),
            "rovaniemiPopulation" to listOf("Statistics Finland", "Paavo", "Creative Commons Attribution 4.0"),
        )
        for ((id, phrases) in expected) {
            val notice = rovaniemi.getValue(id).notice.ja
            for (phrase in phrases) assertTrue("$id lacks $phrase: $notice", notice.contains(phrase))
        }
    }

    /** Decision 1957: a credit and a licence are read whole, at any length and text size. */
    @Test
    fun theCreditsPage_neverCutsATextShort() {
        val page = StringsAndWiringTestSources.source("ui/panels/DataSourceCreditSections.kt")
        for (cut in listOf("maxLines", "TextOverflow", "softWrap = false")) assertFalse(cut, page.contains(cut))
        assertTrue(page.contains("for (license in credit.licenses)"))
        assertTrue(page.contains(".verticalScroll(rememberScrollState())"))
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
        assertEquals("© OpenStreetMap · LandsD / CSDI", catalog.map3DCorner("hongKong", en))
        assertEquals("© OpenStreetMap · GSI · PLATEAU · Overture Maps", catalog.map3DCorner("fukuoka", en))
        assertEquals("© OpenStreetMap · GSI · PLATEAU", catalog.map3DCorner("jp-kansai", en))
        assertEquals("© OpenStreetMap · MML · Fintraffic", catalog.map3DCorner("rovaniemi", en))
        assertTrue(catalog.map3DCorner("taiwan", CreditLanguage.CHINESE).contains("內政部 DTM"))
        assertTrue(catalog.map3DCorner("fukuoka", CreditLanguage.JAPANESE).contains("国土地理院"))
        assertTrue(catalog.map3DCorner("taiwan", CreditLanguage.JAPANESE).contains("内政部 DTM"))
        assertTrue(catalog.map3DCorner("taiwan", CreditLanguage.JAPANESE).contains("交通部 TDX"))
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
