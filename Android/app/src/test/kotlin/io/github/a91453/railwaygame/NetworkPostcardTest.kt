package io.github.a91453.railwaygame

import androidx.compose.ui.graphics.Color
import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.JAPANESE
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import io.github.a91453.railwaygame.NetworkExtremes.Hub
import io.github.a91453.railwaygame.NetworkExtremes.LineRecord
import io.github.a91453.railwaygame.NetworkExtremes.Span
import io.github.a91453.railwaygame.NetworkExtremes.StationRecord
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardInput
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardInput.Line
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardModel
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardModel.Badge
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardModel.Figure
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardModel.Highlight
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardModel.LegendEntry
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardModel.Postmark
import io.github.a91453.railwaygame.ui.panels.PostcardPaper
import io.github.a91453.railwaygame.ui.panels.buildNetworkPostcardModel
import io.github.a91453.railwaygame.ui.theme.TEXT_MIN_CONTRAST
import io.github.a91453.railwaygame.ui.theme.contrastRatio
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2030: what the network postcard says, in the words of iOS decisions 215 and 2011. */
class NetworkPostcardTest {
    private val taipei = StationRecord(1, "台北", null)
    private val banqiao = StationRecord(2, "板橋", null)

    private val records = NetworkExtremes(
        longestLine = LineRecord(1, "藍線", 28_249),
        mostStations = LineRecord(2, "紅線", 1_027),
        busiestLines = listOf(LineRecord(1, "藍線", 500)),
        span = Span(taipei, banqiao, 6_403),
        hub = Hub(taipei, 4),
    )

    private val full = NetworkPostcardInput(
        companyName = "山線鐵道",
        mapName = "台北",
        day = 12,
        yesterdayRiders = 12_345,
        totalRiders = 1_234_567,
        trackMetres = 28_249.0,
        stations = 28,
        trains = 14,
        lines = listOf(Line(1, "藍線", "BL", 0x0070BD), Line(2, "紅線", "R", 0xD92B3A)),
        extremes = records,
        gameName = "測試鐵道",
        credit = "© OpenStreetMap",
    )

    private fun build(input: NetworkPostcardInput = NetworkPostcardInput(), language: AdvisorLanguage = TRADITIONAL_CHINESE) =
        buildNetworkPostcardModel(input, language)

    private fun lines(count: Int) = (1..count).map { Line(it.toLong(), "線$it", "C$it") }

    // Three languages

    @Test
    fun aFullCardInChinese() {
        val card = build(full)
        assertEquals("山線鐵道", card.title)
        assertEquals("路網明信片", card.subtitle)
        assertEquals(Postmark("台北", "第 12 天"), card.postmark)
        assertEquals(
            listOf(
                Figure("12,345", "昨日旅客", "昨日旅客 12,345 人次"),
                Figure("1,234,567", "累計旅客", "累計旅客 1,234,567 人次"),
                Figure("28.2 km", "路網長度", "路網長度 28.2 km"),
                Figure("28", "座車站", "28 座車站"),
                Figure("2", "條路線", "2 條路線"),
                Figure("14", "列車", "14 列車"),
            ),
            card.figures,
        )
        assertEquals(listOf(Badge("BL", "藍線", 0x0070BD), Badge("R", "紅線", 0xD92B3A)), card.badges)
        assertNull(card.moreLines)
        assertNull(card.emptyNote)
        assertEquals("路網之最", card.highlightsTitle)
        assertEquals(
            listOf(
                Highlight("最長的路線", "藍線", "28.2 公里"),
                Highlight("相距最遠的兩站", "台北 ↔ 板橋", "直線距離 6.4 公里"),
                Highlight("最多路線交會的車站", "台北", "可轉乘 4 條路線"),
            ),
            card.highlights,
        )
        assertEquals("© OpenStreetMap", card.credit)
        assertEquals("測試鐵道", card.signature)
        assertEquals("分享明信片", card.shareLabel)
    }

    @Test
    fun aFullCardInEnglish() {
        val card = build(full, ENGLISH)
        assertEquals("Network Postcard", card.subtitle)
        assertEquals(Postmark("台北", "Day 12"), card.postmark)
        assertEquals(
            listOf(
                Figure("12,345", "riders yesterday", "12,345 riders yesterday"),
                Figure("1,234,567", "riders in total", "1,234,567 riders in total"),
                Figure("28.2 km", "of track", "28.2 km of track"),
                Figure("28", "stations", "28 stations"),
                Figure("2", "lines", "2 lines"),
                Figure("14", "trains", "14 trains"),
            ),
            card.figures,
        )
        assertEquals("Network Records", card.highlightsTitle)
        assertEquals(
            listOf(
                Highlight("Longest line", "藍線", "28.2 km"),
                Highlight("Farthest apart", "台北 ↔ 板橋", "6.4 km in a straight line"),
                Highlight("Busiest interchange", "台北", "Change between 4 lines"),
            ),
            card.highlights,
        )
        assertEquals("Share Postcard", card.shareLabel)
    }

    @Test
    fun aFullCardInJapanese() {
        val card = build(full, JAPANESE)
        assertEquals("路線網ポストカード", card.subtitle)
        assertEquals(Postmark("台北", "12日目"), card.postmark)
        assertEquals(
            listOf(
                Figure("12,345", "昨日の利用者", "昨日の利用者 12,345人"),
                Figure("1,234,567", "累計の利用者", "累計の利用者 1,234,567人"),
                Figure("28.2 km", "線路延長", "線路延長 28.2 km"),
                Figure("28", "駅", "28駅"),
                Figure("2", "路線", "2路線"),
                Figure("14", "列車", "列車14本"),
            ),
            card.figures,
        )
        assertEquals("路線網の記録", card.highlightsTitle)
        assertEquals(
            listOf(
                Highlight("最長の路線", "藍線", "28.2 km"),
                Highlight("最も離れた2駅", "台北 ↔ 板橋", "直線距離 6.4 km"),
                Highlight("最も多くの路線が集まる駅", "台北", "4路線を乗り換え可能"),
            ),
            card.highlights,
        )
        assertEquals("ポストカードを共有", card.shareLabel)
    }

    @Test
    fun oneOfAThingIsSingularInEnglish() {
        val one = NetworkPostcardInput(yesterdayRiders = 1, totalRiders = 1, stations = 1, trains = 1, lines = lines(1))
        assertEquals(
            listOf("1 rider yesterday", "1 rider in total", "1 station", "1 line", "1 train"),
            build(one, ENGLISH).figures.map { it.sentence },
        )
        assertEquals(listOf("station", "line", "train"), build(one, ENGLISH).figures.takeLast(3).map { it.label })
    }

    // Nothing yet

    @Test
    fun anEmptyNetworkIsStillACard() {
        val notes = mapOf(
            ENGLISH to "Run your first passenger line to set your network's records.",
            TRADITIONAL_CHINESE to "開通第一條載客路線，就會有路網紀錄。",
            JAPANESE to "最初の旅客路線を開業すると、路線網の記録が表示されます。",
        )
        val names = mapOf(ENGLISH to "My Railway", TRADITIONAL_CHINESE to "我的鐵道", JAPANESE to "マイ鉄道")
        val brands = mapOf(ENGLISH to "Railway Game", TRADITIONAL_CHINESE to "鐵道遊戲", JAPANESE to "鉄道ゲーム")
        for (language in AdvisorLanguage.entries) {
            val card = build(language = language)
            assertEquals(names[language], card.title)
            assertEquals(notes[language], card.emptyNote)
            assertEquals(brands[language], card.signature)
            assertNull(card.postmark)
            assertNull(card.moreLines)
            assertTrue(card.figures.isEmpty() && card.badges.isEmpty() && card.highlights.isEmpty())
            assertEquals("${card.title} · ${card.subtitle}\n${card.signature}", card.shareCaption())
        }
    }

    @Test
    fun aFigureOfNoneIsLeftOut_asOnIos() {
        val card = build(NetworkPostcardInput(stations = 2))
        assertEquals(listOf("2 座車站"), card.figures.map { it.sentence })
        assertNull("something to show needs no note", card.emptyNote)
    }

    @Test
    fun thePostmarkHasWhatItIsGiven() {
        assertEquals(Postmark("台北", null), build(NetworkPostcardInput(mapName = "台北")).postmark)
        assertEquals(Postmark(null, "第 1 天"), build(NetworkPostcardInput(mapName = " \n ", day = 1)).postmark)
        assertEquals("第 999999 天", build(NetworkPostcardInput(day = 999_999)).postmark?.day)
        for (day in listOf(0L, -3L, 1_000_000L, Long.MAX_VALUE, Long.MIN_VALUE)) {
            assertNull("$day", build(NetworkPostcardInput(day = day)).postmark)
        }
    }

    // Figures that cannot be

    @Test
    fun negativeCountsAreLeftOut() {
        for (bad in listOf(-1L, Long.MIN_VALUE)) {
            val card = build(NetworkPostcardInput(yesterdayRiders = bad, totalRiders = bad, stations = bad, trains = bad, lineCount = bad))
            assertTrue("$bad", card.figures.isEmpty())
            assertNotNull(card.emptyNote)
        }
    }

    @Test
    fun aLengthThatIsNotOneIsLeftOut() {
        fun track(metres: Double) = build(NetworkPostcardInput(trackMetres = metres)).figures.singleOrNull()?.value
        for (bad in listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, -1.0, 0.0, 49.9, 1e9, Double.MAX_VALUE)) {
            assertNull("$bad", track(bad))
        }
        assertEquals("0.1 km", track(50.0))
        assertEquals("1.0 km", track(1_049.9))
        assertEquals("1.1 km", track(1_050.0))
        assertEquals("1000000.0 km", track(999_999_999.0))
    }

    @Test
    fun hugeCountsAreGroupedThenCapped() {
        fun riders(count: Long) = build(NetworkPostcardInput(totalRiders = count)).figures.single().value
        assertEquals("999", riders(999))
        assertEquals("1,000", riders(1_000))
        assertEquals("9,876,543,210", riders(9_876_543_210))
        assertEquals("999,999,999,999", riders(999_999_999_999))
        assertEquals("999,999,999,999+", riders(1_000_000_000_000))
        assertEquals("999,999,999,999+", riders(Long.MAX_VALUE))
    }

    // Names

    @Test
    fun theCompanyNameIsCleanedAsOnIos() {
        fun title(name: String) = build(NetworkPostcardInput(companyName = name)).title
        assertEquals("山線鐵道", title("  山線鐵道 "))
        assertEquals("北海 岸線", title("北海\n岸線"))
        assertEquals("北海 岸線", title("北海\r\n\t 岸線"))
        for (blank in listOf("", " \n ", "　", "\u200B", "\uFEFF\u0000", "\u2028")) assertEquals("我的鐵道", title(blank))
        assertEquals("一二三四五六七八九十一二三四五六", title("一二三四五六七八九十一二三四五六"))
        assertEquals("一二三四五六七八九十一二三四五六", title("一二三四五六七八九十一二三四五六七八"))
        // A character of two halves is one, and never cut in two.
        assertEquals("🚆".repeat(16), title("🚆".repeat(16)))
        assertEquals("🚆".repeat(16), title("🚆".repeat(17)))
        // Cut at a space, it does not end in one.
        assertEquals("123456789012345", title("123456789012345 789"))
    }

    @Test
    fun otherNamesSayTheyWereCut() {
        val long = "字".repeat(25)
        val card = build(
            NetworkPostcardInput(
                mapName = long, gameName = long, lines = listOf(Line(1, long, "A"), Line(2, "字".repeat(24), "B")),
                extremes = NetworkExtremes(longestLine = LineRecord(1, long, 5_000)), credit = "字".repeat(60),
            ),
        )
        val cut = "字".repeat(24) + "…"
        assertEquals(cut, card.postmark?.place)
        assertEquals(cut, card.signature)
        assertEquals(listOf(cut, "字".repeat(24)), card.badges.map { it.name })
        assertEquals(cut, card.highlights.single().holder)
        assertEquals("a credit is owed whole", 60, card.credit.length)
        // Counted as a reader counts, not in halves: neither of these is too long.
        for (count in listOf(20, 24)) assertEquals("🚆".repeat(count), build(NetworkPostcardInput(gameName = "🚆".repeat(count))).signature)
    }

    // Lines

    @Test
    fun aLineWithoutACodeOrANameShowsWhatItHas() {
        fun badge(line: Line) = build(NetworkPostcardInput(lines = listOf(line))).badges.singleOrNull()
        assertEquals(Badge("L7", "藍線", null), badge(Line(7, " 藍線 ", "  ")))
        assertEquals(Badge("BL", "", null), badge(Line(7, "　", "BL")))
        assertEquals(Badge("L7", "", null), badge(Line(7, "\n")))
        assertEquals(Badge("ABCDEF", "藍線", null), badge(Line(7, "藍線", "ABCDEFGH")))
        // No number that is not one, nor one too long for a badge.
        assertEquals(Badge("L99999", "藍線", null), badge(Line(99_999, "藍線")))
        for (id in listOf(0L, -1L, 100_000L, Long.MAX_VALUE, Long.MIN_VALUE)) {
            assertEquals("$id", Badge("", "藍線", null), badge(Line(id, "藍線")))
            assertNull("$id", badge(Line(id, " ")))
        }
    }

    @Test
    fun aColourThatIsNotOneIsNone() {
        val colours = listOf(-1, Int.MIN_VALUE, 0x1000000, Int.MAX_VALUE, 0, 0xFFFFFF)
        val card = build(NetworkPostcardInput(lines = colours.mapIndexed { i, rgb -> Line(i + 1L, "線", colorRgb = rgb) }))
        assertEquals(listOf(null, null, null, null, 0, 0xFFFFFF), card.badges.map { it.colorRgb })
    }

    @Test
    fun linesPastTheLimitAreCounted() {
        fun shown(input: NetworkPostcardInput) = build(input).let { it.badges.size to it.moreLines }
        assertEquals(1 to null, shown(NetworkPostcardInput(lines = lines(1))))
        assertEquals(6 to null, shown(NetworkPostcardInput(lines = lines(6))))
        assertEquals("the last place is the rest's", 5 to "+2", shown(NetworkPostcardInput(lines = lines(7))))
        assertEquals(5 to "+1,995", shown(NetworkPostcardInput(lines = lines(2_000))))
        assertEquals("the first ones, in order", listOf("C1", "C2", "C3", "C4", "C5"), build(NetworkPostcardInput(lines = lines(9))).badges.map { it.code })
        // Only some of them given.
        assertEquals(3 to "+7", shown(NetworkPostcardInput(lines = lines(3), lineCount = 10)))
        assertEquals(5 to "+5", shown(NetworkPostcardInput(lines = lines(6), lineCount = 10)))
        assertEquals("a count below the lines given is wrong", 3 to null, shown(NetworkPostcardInput(lines = lines(3), lineCount = -4)))
        assertEquals(1 to "+999,999,999,999+", shown(NetworkPostcardInput(lines = lines(1), lineCount = Long.MAX_VALUE)))
        // None that can be named: the figure tells how many.
        assertEquals(0 to null, shown(NetworkPostcardInput(lineCount = 10)))
        assertEquals("3 條路線", build(NetworkPostcardInput(lines = lines(3), lineCount = 1)).figures.single().sentence)
        // One that cannot be named takes no place, and is still a line.
        assertEquals(1 to "+1", shown(NetworkPostcardInput(lines = listOf(Line(-1, " "), Line(2, "紅線")))))
    }

    @Test
    fun thePostersKeySaysHowManyLinesItLeavesOut() {
        fun key(input: NetworkPostcardInput, slots: Int) = build(input).legendEntries(slots).map {
            when (it) {
                is LegendEntry.Line -> it.badge.code
                is LegendEntry.More -> it.text
            }
        }
        val six = NetworkPostcardInput(lines = lines(6))
        assertEquals(listOf("C1", "C2", "C3", "C4", "C5", "C6"), key(six, 6))
        assertEquals(listOf("C1", "C2", "C3", "+3"), key(six, 4))
        assertEquals(listOf("C1", "C2", "C3", "+6"), key(NetworkPostcardInput(lines = lines(9)), 4))
        assertEquals(listOf("C1", "C2", "C3", "C4", "C5", "+4"), key(NetworkPostcardInput(lines = lines(9)), 6))
        assertEquals("one that cannot be named", listOf("C2", "+1"), key(NetworkPostcardInput(lines = listOf(Line(-1, " "), Line(2, "紅線", "C2"))), 2))
        assertEquals(emptyList<String>(), key(six, 0))
        assertEquals("nothing to name takes no place", 0, build(NetworkPostcardInput(lineCount = 10)).legendCount)
        assertEquals(listOf(6, 6, 1), listOf(6, 9, 1).map { build(NetworkPostcardInput(lines = lines(it))).legendCount })
    }

    @Test
    fun aCardWithNoLineHasNoDiagramToTellOf() {
        assertNull(build().mapLabel)
        assertEquals("路線圖", build(full).mapLabel)
        assertEquals("the other map (decision 2413)", listOf("Map", "地理圖", "地図"), listOf(ENGLISH, TRADITIONAL_CHINESE, JAPANESE).map { buildNetworkPostcardModel(full, it, PostcardMapStyle.GEOGRAPHIC).mapLabel })
        assertFalse("the picture sent along shows it", "路線圖" in build(full).shareCaption())
    }

    // The network's records

    @Test
    fun withoutRecordsThereAreNoHighlights() {
        for (none in listOf(null, NetworkExtremes())) {
            val card = build(full.copy(extremes = none))
            assertTrue(card.highlights.isEmpty())
            assertFalse(card.shareCaption().contains("最長的路線"))
            assertEquals("the rest is as it was", build(full).copy(highlights = emptyList()), card)
        }
    }

    @Test
    fun theNextRecordTakesTheOneMissingsPlace() {
        val titles = build(full.copy(extremes = records.copy(hub = null))).highlights.map { it.title }
        assertEquals(listOf("最長的路線", "相距最遠的兩站", "車站最多的路線"), titles)
        val most = NetworkExtremes(mostStations = records.mostStations)
        assertEquals(
            listOf("1,027 stations", "1,027 座車站", "1,027駅"),
            listOf(ENGLISH, TRADITIONAL_CHINESE, JAPANESE).map { build(NetworkPostcardInput(extremes = most), it).highlights.single().detail },
        )
    }

    @Test
    fun aRecordThatCannotBeReadIsLeftOut() {
        fun shown(extremes: NetworkExtremes) = build(NetworkPostcardInput(extremes = extremes)).highlights.size
        assertEquals(1, shown(NetworkExtremes(longestLine = LineRecord(1, "A", 50))))
        for (metres in listOf(-5L, 0L, 49L, 1_000_000_000L, Long.MAX_VALUE)) {
            assertEquals("$metres", 0, shown(NetworkExtremes(longestLine = LineRecord(1, "A", metres), span = Span(taipei, banqiao, metres))))
        }
        val nameless = StationRecord(3, " ", null)
        assertEquals(0, shown(NetworkExtremes(longestLine = LineRecord(1, "", 5_000), hub = Hub(nameless, 3))))
        assertEquals(0, shown(NetworkExtremes(span = Span(nameless, taipei, 5_000))))
        assertEquals(0, shown(NetworkExtremes(span = Span(taipei, nameless, 5_000))))
        assertEquals(0, shown(NetworkExtremes(hub = Hub(taipei, 1), mostStations = LineRecord(1, "A", 1))))
        assertEquals(2, shown(NetworkExtremes(hub = Hub(taipei, 2), mostStations = LineRecord(1, "A", 2))))
    }

    @Test
    fun theEnginesOwnRecordsReachTheCard() {
        val stations = listOf(
            NetworkExtremesEngine.StationInput(1, "甲", 0, 0, Double.NaN, 121.5),
            NetworkExtremesEngine.StationInput(2, "乙", 3_000 * 64, 4_000 * 64),
        )
        val line = NetworkExtremesEngine.LineInput(1, "一號線", listOf(1, 2), 6_000, 10)
        val card = build(NetworkPostcardInput(extremes = NetworkExtremesEngine.compute(stations, listOf(line))))
        assertEquals(
            listOf("一號線|6.0 公里", "甲 ↔ 乙|直線距離 5.0 公里", "一號線|2 座車站"),
            card.highlights.map { "${it.holder}|${it.detail}" },
        )
    }

    // Sent and spoken

    @Test
    fun theCaptionIsTheCardInPlainText() {
        assertEquals(
            """
            山線鐵道 · 路網明信片
            台北 · 第 12 天
            昨日旅客 12,345 人次 · 累計旅客 1,234,567 人次 · 路網長度 28.2 km · 28 座車站 · 2 條路線 · 14 列車
            最長的路線：藍線（28.2 公里）
            相距最遠的兩站：台北 ↔ 板橋（直線距離 6.4 公里）
            最多路線交會的車站：台北（可轉乘 4 條路線）
            © OpenStreetMap
            測試鐵道
            """.trimIndent(),
            build(full).shareCaption(),
        )
        assertEquals("Longest line: 藍線 (28.2 km)", build(full, ENGLISH).shareCaption().lines()[3])
        assertEquals("最長の路線：藍線（28.2 km）", build(full, JAPANESE).shareCaption().lines()[3])
    }

    @Test
    fun theCaptionNeverHasABlankOrBrokenLine() {
        val messy = full.copy(
            companyName = "山\n線", mapName = "", day = 0, credit = " \n", gameName = "\t",
            extremes = NetworkExtremes(longestLine = LineRecord(1, "藍\r\n線", 28_249)),
        )
        val said = build(messy).shareCaption().lines()
        assertEquals("山 線 · 路網明信片", said.first())
        assertEquals("最長的路線：藍 線（28.2 公里）", said[2])
        assertEquals("鐵道遊戲", said.last())
        assertEquals(4, said.size)
        assertTrue(said.none { it.isBlank() })
    }

    @Test
    fun aScreenReaderIsToldWhatTheCardShows() {
        val some = full.copy(totalRiders = 0, trackMetres = 0.0, stations = 0, trains = 0, lineCount = 9, extremes = records.copy(span = null, hub = null, mostStations = null))
        assertEquals(
            "山線鐵道，路網明信片，台北，第 12 天，路線圖，昨日旅客 12,345 人次，9 條路線，BL 藍線，R 紅線，+7，最長的路線：藍線（28.2 公里），© OpenStreetMap，測試鐵道",
            build(some).spokenText,
        )
        assertEquals("My Railway, Network Postcard, Run your first passenger line to set your network's records., Railway Game", build(language = ENGLISH).spokenText)
        assertEquals("マイ鉄道、路線網ポストカード、最初の旅客路線を開業すると、路線網の記録が表示されます。、鉄道ゲーム", build(language = JAPANESE).spokenText)
    }

    // The words are iOS's

    @Test
    fun theWordsAreIosOwn_andTheJapaneseItsTables() {
        val folder = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation")
        val swift = listOf("NetworkPostcard.swift", "PostcardSchematicPoster.swift", "NetworkExtremes.swift", "FinanceHistory.swift").joinToString("\n") { folder.resolve(it).readText() } +
            StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/PostcardView.swift").readText()
        val japanese = folder.resolve("Translations").listFiles()!!.filter { it.name.startsWith("Japanese_") }.flatMap { it.readLines() }.toSet()

        val (en, zh, ja) = listOf(ENGLISH, TRADITIONAL_CHINESE, JAPANESE).map { language ->
            val card = build(full.copy(companyName = ""), language)
            val one = build(NetworkPostcardInput(stations = 1, lines = lines(1)), language)
            // iOS has no figure of every rider or of the trains.
            val figures = listOf(0, 2, 3, 4).map { card.figures[it].label } + one.figures.map { it.label }
            listOf(card.title, card.subtitle, card.shareLabel, card.highlightsTitle, build(language = language).emptyNote!!, card.mapLabel!!, card.emptyMapNote) + figures +
                card.highlights.map { it.title } +
                build(full.copy(extremes = NetworkExtremes(mostStations = records.mostStations)), language).highlights.map { it.title }
        }
        for (i in en.indices) {
            assertTrue("${en[i]} / ${zh[i]}", swift.contains("language.text(\"${en[i]}\", \"${zh[i]}\")"))
            assertTrue("${en[i]} / ${ja[i]}", "${en[i]}\t${ja[i]}" in japanese)
        }

        // The sentences with a number in them, as iOS writes them.
        for (sentence in listOf(
            "\"Day \\(startDay + 1)\", \"第 \\(startDay + 1) 天\"", "\"\\(km) km in a straight line\", \"直線距離 \\(km) 公里\"",
            "\"Change between \\(hub.lines) lines\", \"可轉乘 \\(hub.lines) 條路線\"", "\"\\(count) stations\", \"\\(count) 座車站\"",
        )) assertTrue(sentence, swift.contains(sentence))
        for (row in listOf(
            "Day {0}\t{0}日目", "{0} km in a straight line\t直線距離 {0} km", "Change between {0} lines\t{0}路線を乗り換え可能",
            "{0} stations\t{0}駅", "{0} lines\t{0}路線", "{0} trains\t列車{0}本",
        )) assertTrue(row, row in japanese)
    }

    @Test
    fun theDefaultsAndLimitsAreIosOwn() {
        val postcard = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/NetworkPostcard.swift").readText()
        assertTrue(postcard.contains("public static let nameLimit = ${NetworkPostcardModel.COMPANY_NAME_LIMIT}\n"))
        val brand = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/GameBrand.swift").readText()
        val (en, zh, ja) = listOf(ENGLISH, TRADITIONAL_CHINESE, JAPANESE).map { build(language = it).signature }
        assertTrue(brand.contains("GameBrand(english: \"$en\", chinese: \"$zh\", japanese: \"$ja\""))
    }

    // The card

    @Test
    fun everyInkReadsOnThePaper() {
        for (paper in listOf(PostcardPaper.Light, PostcardPaper.Dark)) {
            for (ground in listOf(paper.paper, paper.inset)) for (ink in listOf(paper.ink, paper.inkSoft, paper.stamp)) {
                val ratio = contrastRatio(ink, ground)
                assertTrue("$ink on $ground: $ratio", ratio >= TEXT_MIN_CONTRAST)
            }
        }
        for (paper in listOf(PostcardPaper.Light, PostcardPaper.Dark)) assertTrue(contrastRatio(paper.ink, paper.marker) >= TEXT_MIN_CONTRAST)
        assertTrue(contrastRatio(PostcardPaper.Light.paper, Color.Black) > contrastRatio(PostcardPaper.Dark.paper, Color.Black))
    }

    @Test
    fun theCardIsOnePictureToAScreenReader_andItsButtonsAreOutsideIt() {
        val source = StringsAndWiringTestSources.source("ui/panels/NetworkPostcard.kt")
        val card = source.substringAfter("fun NetworkPostcardCard(").substringBefore("private fun PostcardFace(")
        assertTrue(Regex("""model: NetworkPostcardModel,\s+modifier: Modifier = Modifier,\s+onOpenExtremes""").containsMatchIn(card))
        assertTrue(card.contains("if (onShare != null)") && card.contains("if (onOpenExtremes != null)"))
        val face = source.substringAfter("private fun PostcardFace(")
        assertTrue(face.contains("contentDescription = model.spokenText"))
        assertTrue("what is under the card is read out with it, not twice", "clearAndSetSemantics {}" in face.substringAfter("private fun PostcardDetails("))
        assertFalse("a picture has nothing to press", face.contains("AlongActionButton") || face.contains("clickable"))
    }
}
