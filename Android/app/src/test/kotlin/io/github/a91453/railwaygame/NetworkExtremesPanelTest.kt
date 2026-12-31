package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.JAPANESE
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import io.github.a91453.railwaygame.NetworkExtremes.Coordinate
import io.github.a91453.railwaygame.NetworkExtremes.Direction
import io.github.a91453.railwaygame.NetworkExtremes.Hub
import io.github.a91453.railwaygame.NetworkExtremes.LineRecord
import io.github.a91453.railwaygame.NetworkExtremes.Span
import io.github.a91453.railwaygame.NetworkExtremes.StationRecord
import io.github.a91453.railwaygame.ui.panels.ExtremesLanguage
import io.github.a91453.railwaygame.ui.panels.NetworkExtremesPresentation
import io.github.a91453.railwaygame.ui.panels.NetworkExtremesPresentation.Guide
import io.github.a91453.railwaygame.ui.panels.NetworkExtremesPresentation.Kind
import io.github.a91453.railwaygame.ui.panels.NetworkExtremesPresentation.Row
import io.github.a91453.railwaygame.ui.panels.buildNetworkExtremesPresentation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2028: the network's records in words, in those of iOS decision 2011. */
class NetworkExtremesPanelTest {
    private fun station(id: Long, name: String, latitude: Double? = null, longitude: Double? = null) =
        StationRecord(id, name, Coordinate.of(latitude, longitude))

    private val taipei = station(1, "台北", 25.05, 121.5)
    private val banqiao = station(2, "板橋", 25.01, 121.45)

    private val full = NetworkExtremes(
        farthest = mapOf(
            // Not in the order they are told in.
            Direction.WEST to banqiao,
            Direction.EAST to taipei,
            Direction.SOUTH to banqiao,
            Direction.NORTH to taipei,
        ),
        longestLine = LineRecord(1, "藍線", 28_249),
        mostStations = LineRecord(2, "紅線", 1_027),
        busiestLines = listOf(LineRecord(1, "藍線", 1_234_567), LineRecord(3, "綠線", 20), LineRecord(2, "紅線", 1)),
        span = Span(taipei, banqiao, 6_403),
        hub = Hub(taipei, 4),
    )

    /** A block as its heading, then "label|holder|detail" for each row. */
    private fun NetworkExtremesPresentation.lines(): List<String> = blocks.flatMap { block ->
        listOf(block.title) + block.rows.map { "${it.label.orEmpty()}|${it.holder}|${it.detail.orEmpty()}" }
    }

    private fun NetworkExtremesPresentation.rows(kind: Kind): List<Row> = blocks.single { it.kind == kind }.rows

    // Nothing yet

    @Test
    fun anEmptyNetworkSaysHowToGetARecordInThreeLanguages() {
        val said = mapOf(
            ENGLISH to Guide("No Records Yet", "Run your first passenger line to set your network's records."),
            TRADITIONAL_CHINESE to Guide("還沒有紀錄", "開通第一條載客路線，就會有路網紀錄。"),
            JAPANESE to Guide("記録はまだありません", "最初の旅客路線を開業すると、路線網の記録が表示されます。"),
        )
        for (language in ExtremesLanguage.entries) {
            val shown = buildNetworkExtremesPresentation(NetworkExtremes(), language)
            assertEquals(said.getValue(language), shown.guide)
            assertEquals(emptyList<NetworkExtremesPresentation.Block>(), shown.blocks)
        }
    }

    @Test
    fun theTitleIsTheSameWithRecordsAndWithout() {
        val titles = mapOf(ENGLISH to "Network Records", TRADITIONAL_CHINESE to "路網之最", JAPANESE to "路線網の記録")
        for ((language, title) in titles) {
            assertEquals(title, buildNetworkExtremesPresentation(NetworkExtremes(), language).title)
            assertEquals(title, buildNetworkExtremesPresentation(full, language).title)
        }
    }

    // Every record

    @Test
    fun allSixKindsInOrderAndNoGuide() {
        for (language in ExtremesLanguage.entries) {
            val shown = buildNetworkExtremesPresentation(full, language)
            assertEquals(
                listOf(Kind.FARTHEST, Kind.SPAN, Kind.HUB, Kind.LONGEST_LINE, Kind.MOST_STATIONS, Kind.BUSIEST_LINES),
                shown.blocks.map { it.kind },
            )
            assertNull(shown.guide)
        }
    }

    @Test
    fun theWholePanelInTraditionalChinese() {
        assertEquals(
            listOf(
                "車站",
                "最北端車站|台北|北緯 25.05°、東經 121.50°",
                "最南端車站|板橋|北緯 25.01°、東經 121.45°",
                "最東端車站|台北|北緯 25.05°、東經 121.50°",
                "最西端車站|板橋|北緯 25.01°、東經 121.45°",
                "相距最遠的兩站", "|台北 ↔ 板橋|直線距離 6.4 公里",
                "最多路線交會的車站", "|台北|可轉乘 4 條路線",
                "最長的路線", "|藍線|28.2 公里",
                "車站最多的路線", "|紅線|1,027 座車站",
                "昨日最熱門路線", "第 1 名|藍線|1,234,567 人次", "第 2 名|綠線|20 人次", "第 3 名|紅線|1 人次",
            ),
            buildNetworkExtremesPresentation(full, TRADITIONAL_CHINESE).lines(),
        )
    }

    @Test
    fun theWholePanelInEnglish() {
        assertEquals(
            listOf(
                "Stations",
                "Northernmost station|台北|25.05° N, 121.50° E",
                "Southernmost station|板橋|25.01° N, 121.45° E",
                "Easternmost station|台北|25.05° N, 121.50° E",
                "Westernmost station|板橋|25.01° N, 121.45° E",
                "Farthest apart", "|台北 ↔ 板橋|6.4 km in a straight line",
                "Busiest interchange", "|台北|Change between 4 lines",
                "Longest line", "|藍線|28.2 km",
                "Line with the most stations", "|紅線|1,027 stations",
                "Busiest Lines Yesterday", "Rank 1|藍線|1,234,567 riders", "Rank 2|綠線|20 riders", "Rank 3|紅線|1 rider",
            ),
            buildNetworkExtremesPresentation(full, ENGLISH).lines(),
        )
    }

    @Test
    fun theWholePanelInJapanese() {
        assertEquals(
            listOf(
                "駅",
                "最北端の駅|台北|北緯25.05°、東経121.50°",
                "最南端の駅|板橋|北緯25.01°、東経121.45°",
                "最東端の駅|台北|北緯25.05°、東経121.50°",
                "最西端の駅|板橋|北緯25.01°、東経121.45°",
                "最も離れた2駅", "|台北 ↔ 板橋|直線距離 6.4 km",
                "最も多くの路線が集まる駅", "|台北|4路線を乗り換え可能",
                "最長の路線", "|藍線|28.2 km",
                "駅が最も多い路線", "|紅線|1,027駅",
                "昨日の利用者数トップ路線", "1位|藍線|1,234,567人", "2位|綠線|20人", "3位|紅線|1人",
            ),
            buildNetworkExtremesPresentation(full, JAPANESE).lines(),
        )
    }

    // Some records

    @Test
    fun aRecordNobodyHoldsHasNoBlock() {
        val alone = mapOf(
            Kind.FARTHEST to NetworkExtremes(farthest = full.farthest),
            Kind.SPAN to NetworkExtremes(span = full.span),
            Kind.HUB to NetworkExtremes(hub = full.hub),
            Kind.LONGEST_LINE to NetworkExtremes(longestLine = full.longestLine),
            Kind.MOST_STATIONS to NetworkExtremes(mostStations = full.mostStations),
            Kind.BUSIEST_LINES to NetworkExtremes(busiestLines = full.busiestLines),
        )
        assertEquals(Kind.entries.toSet(), alone.keys)
        for (language in ExtremesLanguage.entries) {
            val whole = buildNetworkExtremesPresentation(full, language)
            for ((kind, records) in alone) {
                val shown = buildNetworkExtremesPresentation(records, language)
                assertEquals("$kind", listOf(whole.blocks.single { it.kind == kind }), shown.blocks)
                assertNull("$kind", shown.guide)
            }
        }
    }

    @Test
    fun stationsInARowNameOnlyTheTwoEndsTheyHave() {
        val shown = buildNetworkExtremesPresentation(
            NetworkExtremes(farthest = mapOf(Direction.WEST to banqiao, Direction.EAST to taipei)), ENGLISH,
        )
        assertEquals(listOf("Easternmost station", "Westernmost station"), shown.rows(Kind.FARTHEST).map { it.label })
    }

    @Test
    fun aStationWithNoPlaceOnTheEarthHasNoDetail() {
        val records = NetworkExtremes(
            farthest = mapOf(Direction.NORTH to station(1, "A"), Direction.SOUTH to station(2, "B", -33.8651, -70.5)),
        )
        for (language in ExtremesLanguage.entries) {
            val (north, south) = buildNetworkExtremesPresentation(records, language).rows(Kind.FARTHEST)
            assertEquals("A", north.holder)
            assertNull("nothing, not an empty line", north.detail)
            assertEquals(NetworkExtremesEngine.coordinateText(-33.8651, -70.5, language), south.detail)
        }
    }

    // Figures

    @Test
    fun theSpanIsInMetresBelowAKilometreAndInKilometresFromThere() {
        fun span(metres: Long, language: ExtremesLanguage) =
            buildNetworkExtremesPresentation(NetworkExtremes(span = Span(taipei, banqiao, metres)), language)
                .rows(Kind.SPAN).single().detail
        assertEquals("1 m in a straight line", span(1, ENGLISH))
        assertEquals("999 m in a straight line", span(999, ENGLISH))
        assertEquals("1.0 km in a straight line", span(1_000, ENGLISH))
        assertEquals("1.1 km in a straight line", span(1_050, ENGLISH))
        assertEquals("直線距離 999 公尺", span(999, TRADITIONAL_CHINESE))
        assertEquals("直線距離 1.0 公里", span(1_000, TRADITIONAL_CHINESE))
        assertEquals("直線距離 999 m", span(999, JAPANESE))
        assertEquals("直線距離 1.0 km", span(1_000, JAPANESE))
    }

    @Test
    fun aShortLineIsInKilometresAsOnIos() {
        val shown = buildNetworkExtremesPresentation(NetworkExtremes(longestLine = LineRecord(1, "L", 850)), ENGLISH)
        assertEquals("0.9 km", shown.rows(Kind.LONGEST_LINE).single().detail)
    }

    @Test
    fun ridersAreGroupedByThousandsAndOneIsOne() {
        fun riders(count: Long, language: ExtremesLanguage) =
            buildNetworkExtremesPresentation(NetworkExtremes(busiestLines = listOf(LineRecord(1, "L", count))), language)
                .rows(Kind.BUSIEST_LINES).single().detail
        assertEquals(listOf("1 rider", "2 riders", "999 riders", "1,000 riders"), listOf(1L, 2L, 999L, 1_000L).map { riders(it, ENGLISH) })
        assertEquals("12,345 人次", riders(12_345, TRADITIONAL_CHINESE))
        assertEquals("12,345人", riders(12_345, JAPANESE))
    }

    // From the engine

    @Test
    fun theBusiestThreeAreRankedFromTheEnginesOwnRecords() {
        val stations = listOf(
            NetworkExtremesEngine.StationInput(1, "A", 0, 0),
            NetworkExtremesEngine.StationInput(2, "B", 500 * 64, 0),
        )
        // Given least first, two of them as many; the fourth is not named.
        val lines = listOf(5L to 10L, 4L to 2_000L, 3L to 30_000L, 2L to 2_000L).map { (id, riders) ->
            NetworkExtremesEngine.LineInput(id, "L$id", listOf(1, 2), lengthMetres = 500 + id, yesterdayRiders = riders)
        }
        val shown = buildNetworkExtremesPresentation(NetworkExtremesEngine.compute(stations, lines), ENGLISH)
        assertEquals(
            listOf(
                "Stations", "Easternmost station|B|", "Westernmost station|A|",
                "Farthest apart", "|A ↔ B|500 m in a straight line",
                "Busiest interchange", "|A|Change between 4 lines",
                "Longest line", "|L5|0.5 km",
                "Line with the most stations", "|L2|2 stations",
                "Busiest Lines Yesterday", "Rank 1|L3|30,000 riders", "Rank 2|L2|2,000 riders", "Rank 3|L4|2,000 riders",
            ),
            shown.lines(),
        )
    }

    // The words are iOS's

    @Test
    fun everyWordIsIosDecision2011s() {
        val ios = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/NetworkExtremes.swift").readText()
        val view = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/NetworkExtremesView.swift").readText()
        val translations = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations").listFiles()!!
            .filter { it.name.startsWith("Japanese_") }.flatMap { it.readLines() }.toSet()
        fun shown(records: NetworkExtremes) = ExtremesLanguage.entries.map { language ->
            buildNetworkExtremesPresentation(records, language).let { panel ->
                listOf(panel.title) + listOfNotNull(panel.guide?.title, panel.guide?.text) +
                    panel.blocks.flatMap { block -> listOf(block.title) + block.rows.flatMap { listOfNotNull(it.label, it.detail) } }
            }
        }
        // The figures as iOS's sentences name them, and as its translations number them.
        val figures = listOf(
            "1,027" to "\\(count)", "1,234,567" to "\\(count)", "28.2" to "\\(km)", "6.4" to "\\(km)",
            "Rank 1" to "Rank \\(index + 1)", "第 1 名" to "第 \\(index + 1) 名", " 4 " to " \\(hub.lines) ",
        )
        fun swift(text: String) = figures.fold(text) { said, (figure, name) -> said.replace(figure, name) }
        val one = full.copy(farthest = full.farthest.mapValues { (_, it) -> it.copy(coordinate = null) }, busiestLines = full.busiestLines.take(1))
        var compared = 0
        for (records in listOf(NetworkExtremes(), one)) {
            val (english, chinese, japanese) = shown(records)
            for (index in english.indices) {
                val pair = "language.text(\"${swift(english[index])}\", \"${swift(chinese[index])}\")"
                assertTrue("iOS does not say $pair", pair in ios || pair in view)
                // The sentence's one figure, if it has any, is the translation's {0}.
                val figure = Regex("""\d[\d,.]*""").find(english[index])?.value
                fun key(text: String) = if (figure == null) text else text.replace(figure, "{0}")
                val row = "${key(english[index])}\t${key(japanese[index])}"
                assertTrue("iOS does not translate $row", row in translations)
                compared += 1
            }
        }
        assertEquals("the title twice, the guide's two, six headings, four directions, a rank and five figures", 20, compared)
    }

    // The panel

    @Test
    fun thePanelScrollsOnlyWhereItsHeightIsLimitedAndReadsEachRecordAsOne() {
        val panel = StringsAndWiringTestSources.source("ui/panels/NetworkExtremesPanel.kt")
        // The HUD's panels already scroll; a second scroller inside one stops the app.
        assertTrue("val scrolls = constraints.hasBoundedHeight" in panel)
        assertEquals(1, Regex("""\.verticalScroll\(""").findAll(panel).count())
        assertTrue("if (scrolls) Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()) else Modifier" in panel)
        assertEquals("the title, the guide's and each block's", 3, Regex("""semantics \{ heading\(\) \}""").findAll(panel).count())
        assertTrue("semantics(mergeDescendants = true) {}" in panel)
        assertTrue("contentDescription = stringResource(R.string.action_close)" in panel)
        assertTrue("a name or a figure is never cut short", "maxLines" !in panel && "TextOverflow" !in panel)
    }
}
