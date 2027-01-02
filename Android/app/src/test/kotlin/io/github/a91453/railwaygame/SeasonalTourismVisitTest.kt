package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailDiscoveryEngine.Region
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2584: the seasonal specials in the goals panel
 * ([SeasonalTourismBoard]) and their "View now" ([SeasonalTourismScene]),
 * held to iOS's `SeasonalTourismVisit.swift` and `SeasonalTourismPanel.swift`.
 */
class SeasonalTourismVisitTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val notOpen = listOf("jp-nagoya-museky-holiday", "jp-kyoto-arashiyama-seasonal", "jp-yufuin-no-mori-onsen")

    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()
    private val visitSwift by lazy { repository("Sources/GamePresentation/SeasonalTourismVisit.swift") }
    private val panelSwift by lazy { repository("Sources/GamePresentation/SeasonalTourismPanel.swift") }
    private val string = """"((?:[^"\\]|\\.)*)""""
    private val trilingual = Regex("""Trilingual\(\s*$string,\s*$string,\s*$string\s*\)""")
    private fun MatchResult.text() = SeasonalTourismText(groupValues[1], groupValues[2], groupValues[3])

    private fun spec(id: String) = SeasonalTourismSpecialSpec.spec(id) ?: throw AssertionError("no contract $id")

    // region Held to the Swift sources

    @Test
    fun theRoutesMatchTheSwiftSource() {
        val blocks = Regex("""(?s)"([\w-]+)": SeasonalTourismRoute\(map: \.(\w+), places: \[(.*?)]\)""").findAll(visitSwift)
        val regions = mapOf("taiwan" to Region.TAIWAN, "kyushu" to Region.KYUSHU, "hongKong" to Region.HONG_KONG, "rovaniemi" to Region.ROVANIEMI)
        val parsed = blocks.associate { block ->
            val places = Regex("""Place\(([\d.]+), ([\d.]+)\)""").findAll(block.groupValues[3])
                .map { SeasonalTourismRoute.Place(it.groupValues[1].toDouble(), it.groupValues[2].toDouble()) }.toList()
            block.groupValues[1] to SeasonalTourismRoute(regions.getValue(block.groupValues[2]), places)
        }
        assertEquals(7, parsed.size)
        assertEquals(parsed, SeasonalTourismRoute.ROUTES)
        assertEquals(notOpen.toSet(), SeasonalTourismSpecialSpec.catalog.map { it.id }.toSet() - SeasonalTourismRoute.ROUTES.keys)
        for ((id, route) in SeasonalTourismRoute.ROUTES) assertEquals(id, spec(id).stations.size, route.places.size)
        val shared = Regex("""sharedTrainKeys: Set<String> = \[([^\]]*)]""").find(visitSwift)?.groupValues?.get(1).orEmpty()
        assertEquals(Regex(string).findAll(shared).map { it.groupValues[1] }.toSet(), SeasonalTourismRoute.SHARED_TRAIN_KEYS)
    }

    @Test
    fun theWordsMatchTheSwiftSources() {
        val cases = Regex("""(?m)^ {4}case (\w+)$""").findAll(visitSwift).map { it.groupValues[1] }.toList()
        assertEquals(cases, SeasonalTourismVisit.entries.map { it.rawValue })
        val words = trilingual.findAll(visitSwift).map { it.text() }.toList()
        assertEquals(listOf(SeasonalTourismVisit.BUTTON_TITLE) + SeasonalTourismVisit.entries.mapNotNull { it.note }, words)
        assertEquals("這條路線還沒有開放", SeasonalTourismVisit.NOT_OPEN.note?.chinese)

        val panel = trilingual.findAll(panelSwift).map { it.text() }.toList()
        assertEquals(6, panel.size)
        assertEquals(panel[0], SeasonalTourismBoard.HEADER)
        assertEquals(panel[1], SeasonalTourismBoard.FOOTER)
        for (language in AdvisorLanguage.entries) {
            fun empty(region: SeasonalTourismRegion?) = SeasonalTourismBoard(4, emptyList(), region, catalog = emptyList()).emptyText(language)
            assertEquals(panel[2].text(language), empty(null))
            assertEquals(
                panel[3].text(language).replace("\\(region)", SeasonalTourismRegion.JAPAN.title(language)),
                empty(SeasonalTourismRegion.JAPAN),
            )
            val board = SeasonalTourismBoard(4, emptyList(), SeasonalTourismRegion.JAPAN)
            assertEquals(panel[4].text(language).replace("\\(count)", "${board.elsewhere.size}"), board.elsewhereTitle(language))
            val card = board.featuredCards(language).first { it.id == "jp-aso-boy-highlands" }
            val train = SeasonalTourismCard.TRAIN_NAMES.getValue("kyushuAsoboy").text(language)
            assertEquals(panel[5].text(language).replace("\\(train)", train), card.trainText)
        }
    }

    @Test
    fun everySpecialsTrainHasTheGaragesName() {
        assertEquals(SeasonalTourismSpecialSpec.catalog.map { it.trainKey }.toSet(), SeasonalTourismCard.TRAIN_NAMES.keys)
        val sources = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation").walkTopDown()
            .filter { it.isFile && it.extension == "swift" && (it.name.startsWith("Map3D") || it.name.startsWith("Japanese_")) }
            .map { it.readText() }.toList()
        for ((key, name) in SeasonalTourismCard.TRAIN_NAMES) {
            assertTrue("$key: ${name.english}", sources.any { "\"${name.english}\", \"${name.chinese}\"" in it })
            assertTrue("$key: ${name.japanese}", sources.any { "\n${name.english}\t${name.japanese}\n" in it })
        }
    }

    // endregion
    // region The board

    @Test
    fun theMapsOwnCountryComesFirst() {
        assertEquals(SeasonalTourismRegion.JAPAN, SeasonalTourismBoard.mapRegion(Region.KANSAI))
        assertEquals(SeasonalTourismRegion.HONG_KONG, SeasonalTourismBoard.mapRegion(Region.HONG_KONG))
        assertEquals(SeasonalTourismRegion.ROVANIEMI, SeasonalTourismBoard.mapRegion(Region.ROVANIEMI))
        assertNull(SeasonalTourismBoard.mapRegion(null))
        val board = SeasonalTourismBoard(9, emptyList(), SeasonalTourismRegion.HONG_KONG)
        assertEquals(listOf("hk-mid-autumn-overnight"), board.featured.map { it.id })
        assertTrue(board.elsewhere.isNotEmpty() && board.elsewhere.none { it.spec.region == SeasonalTourismRegion.HONG_KONG })
        assertNull(board.emptyText(zh))
        val card = board.featuredCards(en).single()
        assertEquals("Mid-Autumn overnight trains", card.title)
        assertFalse("one the board was told nothing of is not open", card.canVisit)
        assertEquals("13 reads as January", 1, SeasonalTourismBoard(13, emptyList(), null).month)
    }

    // endregion
    // region View now

    private fun region(id: String, latitude: Double, longitude: Double, metres: Long = 16_384) = WorldRegionInfo(
        regionId = id, isJapan = false, isOpenForGameplay = true, boundsWidth = metres * 64, boundsHeight = metres * 64,
        anchorLatitudeE7 = Math.round(latitude * 1e7), anchorLongitudeE7 = Math.round(longitude * 1e7), portalCount = 0, neighbourCount = 0,
    )

    private val hongKong = region("hongKong", 22.2988, 114.1722)

    private fun scene(
        region: WorldRegionInfo?,
        stations: List<StationPlace> = emptyList(),
        trains: List<SeasonalTourismTrain> = emptyList(),
        worn: Map<Int, String> = emptyMap(),
        stops: Map<Int, List<Int>> = emptyMap(),
    ) = SeasonalTourismScene(region, stations, trains, worn, stops)

    private fun station(name: String, index: Int, isDepot: Boolean = false) = StationPlace(name, 0.0, 0.0, isDepot, index = index)

    @Test
    fun theCardSaysWhyItCannotBeSeen() {
        val kansai = scene(region("jp-kansai", 34.6937, 135.5022), listOf(station("大阪梅田", 0)))
        for (id in notOpen) {
            assertEquals(id, SeasonalTourismVisit.NOT_OPEN, kansai.visit(spec(id)))
            assertNull(id, kansai.destination(spec(id)))
        }
        assertEquals(SeasonalTourismVisit.OTHER_MAP, kansai.visit(spec("jp-aso-boy-highlands")))
        assertEquals(SeasonalTourismVisit.READY, scene(region("fukuoka", 32.79, 130.69)).visit(spec("jp-aso-boy-highlands")))
        val taipei = region("taiwan", 25.0478, 121.517)
        assertEquals(SeasonalTourismVisit.OUTSIDE_MAP, scene(taipei).visit(spec("tw-blue-train-south-link")))
        assertNull(scene(taipei).destination(spec("tw-blue-train-south-link")))
        val island = scene(region("taiwan", 23.7, 121.0, metres = 420_000))
        for (spec in SeasonalTourismSpecialSpec.taiwan) assertEquals(spec.id, SeasonalTourismVisit.READY, island.visit(spec))
        assertEquals(SeasonalTourismVisit.OTHER_MAP, scene(null).visit(spec("tw-blue-train-south-link")))
    }

    @Test
    fun withNoTrainItFliesToTheFirstStation() {
        val special = spec("hk-mid-autumn-overnight")
        val bare = scene(hongKong).destination(special) as SeasonalTourismDestination.Station
        assertEquals("尖沙咀", bare.station.name)
        assertEquals("a few metres east of the map's middle, and north of none", -3.3, bare.station.sceneX.toDouble(), 1.0)
        assertEquals(180.0, bare.station.sceneZ.toDouble(), 3.0)
        // One of the company's comes first, and a depot is none.
        val built = scene(hongKong, listOf(station("金鐘", 0, isDepot = true), station("天后", 1))).destination(special)
        assertEquals("天后", (built as SeasonalTourismDestination.Station).station.name)
    }

    @Test
    fun aRunningTrainIsFollowed() {
        val urban = listOf(station("金鐘", 0), station("銅鑼灣", 1), station("天后", 2), station("中環", 3))
        val trains = listOf(
            SeasonalTourismTrain(3, 0, isDeadheading = true), SeasonalTourismTrain(9, 0, isDeadheading = false),
            SeasonalTourismTrain(5, 1, isDeadheading = false), SeasonalTourismTrain(8, 0, isDeadheading = false),
        )
        val stops = mapOf(0 to listOf(3, 0, 1, 2), 1 to listOf(3, 0))
        val special = spec("hk-mid-autumn-overnight")
        assertEquals(8L, scene(hongKong, urban, trains, stops = stops).train(special))
        assertNull("dressed as another train", scene(hongKong, urban, trains, mapOf(0 to "BLUE"), stops).train(special))
        assertNull("one station of the special's is not enough", scene(hongKong, urban, trains.filter { it.lineIndex == 1 }, stops = stops).train(special))

        // A train of the special's own is followed wherever it runs.
        val blue = spec("tw-blue-train-south-link")
        val dressed = scene(hongKong, urban, trains, mapOf(1 to "BLUE"), stops)
        assertEquals(SeasonalTourismDestination.Train(5), dressed.destination(blue))
        assertEquals(SeasonalTourismVisit.READY, dressed.visit(blue))
        assertNull(scene(hongKong, urban, trains, stops = stops).train(blue))
        assertEquals(5L, scene(hongKong, urban, trains, mapOf(1 to "finlandNightSr3"), stops).train(spec("fi-christmas-night-train")))
    }

    @Test
    fun theTrainsOfAFrame() {
        val rows = FloatArray(3 * GameCoreNative.TRAIN_3D_STRIDE)
        for ((row, train) in listOf(4 to 1, 5 to 3, 6 to 1).withIndex()) {
            rows[row * GameCoreNative.TRAIN_3D_STRIDE] = train.first.toFloat()
            rows[row * GameCoreNative.TRAIN_3D_STRIDE + 5] = train.second.toFloat()
        }
        assertEquals(
            listOf(SeasonalTourismTrain(4, 2, isDeadheading = false), SeasonalTourismTrain(5, 2, isDeadheading = true)),
            SeasonalTourismScene.trainsOf(rows, 3, mapOf(4L to 2, 5L to 2)),
        )
    }

    @Test
    fun theGoalsPanelHasThem_andTheMapComesIntoView() {
        assertTrue("props.seasonal?.let { SeasonalSpecialsSection(it) }" in StringsAndWiringTestSources.source("ui/panels/GoalsPanel.kt"))
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val wiring = screen.substringAfter("seasonal = SeasonalSpecialsProps(").substringBefore("passport = passportProps,")
        for (step in listOf("followTrainById(trainId)", "focusStationIn3D(station)", "activePanel = HudPanel.NONE")) assertTrue(step, step in wiring)
        val section = StringsAndWiringTestSources.source("ui/panels/SeasonalSpecialsSection.kt")
        assertTrue("enabled = card.canVisit," in section)
        assertFalse("a second scroller inside the HUD's stops the app", "verticalScroll" in section)
    }

    // endregion
}
