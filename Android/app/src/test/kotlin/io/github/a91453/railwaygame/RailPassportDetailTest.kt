package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.RailPassportPresenter as Presenter

/** Decision 2339: a stamp's page and a postcard's, held to iOS's (`RailPassportDetailTests.swift`). */
class RailPassportDetailTest {
    private val chinese = AdvisorLanguage.TRADITIONAL_CHINESE
    private val north = "tw:city:north"
    private val empty = RailPassportProgress.EMPTY

    /** Every stamp just unlocked, and every postcard taken. */
    private val all = RailPassportProgress.of(
        RailPassportStampCatalogue.stamps.associate { stamp -> stamp.id to List(stamp.requiredStationStops) { "S$it" }.toSet() },
        PostcardCatalogue.spots.map { it.id }.toSet(),
    )

    /** The same as the iOS tests' own. */
    private val some = RailPassportProgress.of(
        mapOf(
            north to setOf("台北", "板橋", "松山", "基隆"), "tw:city:east" to setOf("花蓮"), "fi-rovaniemi:city:rovaniemi" to setOf("Rovaniemi"),
            "jp-kansai:city:osaka" to (10 until 25).map { "S$it" }.toSet(),
        ),
        setOf("taipei-101", "tw-miramar-wheel", "kansai-kobe-port-tower"),
    )

    private fun words(page: Presenter.StampDetail): List<String> = listOf(
        page.id, page.stamp.name, page.stamp.emblemLabel.orEmpty(), page.stamp.state, page.region, page.percent, page.hintTitle, page.hint, page.rewardTitle,
        page.reward, page.stationsTitle, page.stationsLine, page.stations ?: "-", page.postcards.title, page.postcards.figure,
    ) + page.goals.flatMap { listOf(it.id.rawValue, it.title, it.figure, "${it.isDone}") } + page.spots.flatMap { listOf(it.id, it.title, it.state) }

    private fun words(page: Presenter.PostcardDetail): List<String> = listOf(
        page.id, page.postcard.title, page.postcard.tip, page.region, page.stamp.id, page.stamp.state, page.badge, page.guideTitle, page.tipTitle,
        page.shareLabel, page.shareText,
    ) + page.guide.flatMap { listOf(it.id.rawValue, it.title, it.value) }

    @Test
    fun everyStampHasAPageBeforeAndAfterItIsUnlocked() {
        assertEquals(15, RailPassportStampCatalogue.stamps.size)
        for (language in AdvisorLanguage.entries) {
            for (stamp in RailPassportStampCatalogue.stamps) {
                val new = Presenter.stampDetail(stamp.id, empty, language)!!
                assertEquals(listOf(stamp.id, "0%"), listOf(new.id, new.percent))
                assertFalse(new.stamp.isUnlocked)
                assertEquals(stamp.id, new.stamp.emblem?.id)
                assertNull(new.stations)
                assertEquals(if (stamp.requiredPostcards > 0) 2 else 1, new.goals.size)
                assertTrue(new.goals.all { it.done == 0 && !it.isDone })
                assertEquals(PostcardCatalogue.spots(stamp.id).map { it.id }, new.spots.map { it.id })
                val done = Presenter.stampDetail(stamp.id, all, language)!!
                assertTrue(done.stamp.isUnlocked)
                assertEquals("100%", done.percent)
                assertTrue(done.goals.all { it.isDone } && done.spots.all { it.isCollected })
                assertEquals(done.postcards.total, done.postcards.done)
                for (word in words(new) + words(done)) assertTrue("${stamp.id} in $language", word.isNotBlank())
            }
            assertEquals("each postcard on one stamp's page", 49, RailPassportStampCatalogue.stamps.sumOf { Presenter.stampDetail(it.id, empty, language)!!.postcards.total })
        }
        assertNull(Presenter.stampDetail("tw:city:nowhere", all, chinese))
    }

    @Test
    fun aStampsPageSaysWhatIsStillToDo() {
        fun page(stations: Set<String>, postcards: Set<String> = emptySet()) =
            Presenter.stampDetail(north, RailPassportProgress.of(mapOf(north to stations), postcards), chinese)!!
        assertEquals("還沒有，需要停靠 3 座。這一帶的實際車站都算。", page(emptySet()).stationsLine)
        val partly = page(setOf("松山", "台北"))
        assertEquals(listOf("50%", "已停靠 2 座，還差 1 座。這一帶的實際車站都算。", "台北、松山"), listOf(partly.percent, partly.stationsLine, partly.stations))
        assertEquals(listOf("2 / 3", "0 / 1"), partly.goals.map { it.figure })
        val nearly = page(setOf("松山", "台北", "板橋", "基隆"))
        assertEquals(listOf("75%", "已停靠 4 座，車站達標了。"), listOf(nearly.percent, nearly.stationsLine))
        assertEquals(listOf(true, false), nearly.goals.map { it.isDone })
        assertFalse(nearly.stamp.isUnlocked)
        val done = page(setOf("松山", "台北", "板橋"), setOf("taipei-101", "tw-miramar-wheel", "fukuoka-tower"))
        assertEquals(listOf("1 / 1", "2 / 5", "100%"), listOf(done.goals[1].figure, done.postcards.figure, done.percent))
        val east = Presenter.stampDetail("tw:city:east", some, chinese)!!
        assertEquals("33%", east.percent)
        assertTrue("East Taiwan has no postcards", east.spots.isEmpty())
    }

    @Test
    fun manyStationsAreNamedOnlySoFar() {
        fun stations(count: Int, language: AdvisorLanguage) =
            Presenter.stampDetail(north, RailPassportProgress.of(mapOf(north to (10 until 10 + count).map { "S$it" }.toSet())), language)!!.stations
        val twelve = (10 until 22).map { "S$it" }
        assertEquals(twelve.joinToString(", "), stations(12, AdvisorLanguage.ENGLISH))
        assertEquals(twelve.joinToString(", ") + " and 1 more", stations(13, AdvisorLanguage.ENGLISH))
        assertEquals(twelve.joinToString("、") + "，還有 3 座", stations(15, chinese))
        assertEquals(twelve.joinToString("、") + "、ほか3駅", stations(15, AdvisorLanguage.JAPANESE))
    }

    @Test
    fun everyPostcardHasACard() {
        assertEquals(49, PostcardCatalogue.spots.size)
        for (language in AdvisorLanguage.entries) for (spot in PostcardCatalogue.spots) {
            val new = Presenter.postcardDetail(spot.id, empty, language)!!
            val taken = Presenter.postcardDetail(spot.id, all, language)!!
            assertEquals(listOf(spot.id, spot.stampID, Presenter.title(spot.region, language)), listOf(new.id, new.stamp.id, new.region))
            assertEquals(listOf(false, true, false, true), listOf(new.postcard.isCollected, taken.postcard.isCollected, new.stamp.isUnlocked, taken.stamp.isUnlocked))
            assertNotEquals(new.badge, taken.badge)
            // The advice is the catalogue's own.
            assertEquals(Presenter.PostcardDetail.Kind.entries, new.guide.map { it.id })
            assertEquals("${spot.recommendedLens.focalLength} mm", new.guide.first().value)
            assertEquals(spot.recommendedEV.text, new.guide.last().value)
            for (card in listOf(new, taken)) {
                assertEquals(4, card.shareText.lines().size)
                assertTrue(card.postcard.title in card.shareText && card.stamp.name in card.shareText)
                for (word in words(card)) assertTrue("${spot.id} in $language", word.isNotBlank())
            }
        }
        assertNull(Presenter.postcardDetail("nowhere", all, chinese))
    }

    @Test
    fun aPostcardIsSentAsAFewLines() {
        fun text(progress: RailPassportProgress) = Presenter.postcardDetail("taipei-101", progress, chinese)!!.let { listOf(it.badge, it.shareText) }
        val rest = "\n台灣鐵道 · 北台灣・河口\n50 mm · 黃昏 · -1.0 EV\n自由鏡頭退到約 1.8 公里，用 50 mm 拍全塔"
        assertEquals(listOf("待拍攝", "下一張想拍的明信片：信義區的竹節高塔$rest"), text(empty))
        assertEquals(listOf("已收集", "收集到明信片：信義區的竹節高塔$rest"), text(all))
    }

    /** Every word of both kinds of page: the FNV-1a of what iOS's own code says (`testEveryWordIsAndroidsToo`). */
    @Test
    fun everyWordIsIosOwn() {
        fun hash(language: AdvisorLanguage): String {
            val pages = listOf(empty, some, all).flatMap { progress ->
                RailPassportStampCatalogue.stamps.flatMap { words(Presenter.stampDetail(it.id, progress, language)!!) } +
                    PostcardCatalogue.spots.flatMap { words(Presenter.postcardDetail(it.id, progress, language)!!) }
            }
            val titles = listOf(
                Presenter.stampPageTitle(language), Presenter.postcardPageTitle(language), Presenter.stampHint(language), Presenter.postcardHint(language),
            )
            return PhotoPassportQuestions.fnv1a64((pages + titles).joinToString("\n"))
        }
        assertEquals(listOf("7704eb0e54f32883", "856ade3156e32151", "40ae73de24867ef6"), AdvisorLanguage.entries.map(::hash))
    }

    /** No device runs here: the screens are read as text. */
    @Test
    fun theRowsOpenThePages() {
        val page = StringsAndWiringTestSources.source("ui/panels/RailPassportPage.kt")
        for (line in listOf(
            "StampRow(stamp, language) { stampShown = stamp.id }", "PostcardRow(postcard, language) { postcardShown = postcard.id }",
            ".clickable(role = Role.Button, onClickLabel = hint, onClick = onOpen)",
        )) assertTrue(line, line in page)
        val dialog = StringsAndWiringTestSources.source("ui/panels/RailPassportDetailDialog.kt")
        for (line in listOf(
            "val activity = activity() ?: return", "Intent(Intent.ACTION_SEND).setType(\"text/plain\")", "catch (_: ActivityNotFoundException)",
            "StampMark(stamp.frame, stamp.emblem, stamp.isUnlocked, side = 132.dp)",
        )) assertTrue(line, line in dialog)
        assertFalse("every colour is the theme's", "Color(0x" in dialog)
    }
}
