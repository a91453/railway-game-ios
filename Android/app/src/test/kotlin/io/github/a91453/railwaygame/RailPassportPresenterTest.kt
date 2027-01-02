package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailPassportPhotoEvaluator.Guidance
import io.github.a91453.railwaygame.RailPassportPhotoEvaluator.Step
import io.github.a91453.railwaygame.RailPassportStore.LoadStatus
import io.github.a91453.railwaygame.RailPassportStore.Notice
import io.github.a91453.railwaygame.RailPassportStore.SaveStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine.Side
import io.github.a91453.railwaygame.RailPassportPresenter as Presenter

/** Decision 2323: the railway passport's words, held to iOS's `RailPassportPresenter.swift` (decision 2322). */
class RailPassportPresenterTest {
    private val chinese = AdvisorLanguage.TRADITIONAL_CHINESE
    private val north = "tw:city:north"
    private val steps = listOf(
        Step.Ready, Step.Underground, Step.TooFar(300), Step.TooSmall, Step.CutOff, Step.Turn(Side.LEFT, 45), Step.Turn(Side.RIGHT, 45),
        Step.TiltUp, Step.TiltDown, Step.LookFromLower, Step.Blocked(Side.LEFT, 10), Step.Blocked(Side.RIGHT, 10), Step.Blocked(null, 0),
    )
    private val spot = PostcardCatalogue.spots.first()

    @Test
    fun anEmptyPassportShowsAllThereIs() {
        for (language in AdvisorLanguage.entries) {
            val page = Presenter(RailPassportProgress.EMPTY, language)
            assertEquals(listOf("0%", "0 / 49", "0 / 15"), listOf(page.percent, page.postcards.figure, page.stamps.figure))
            assertEquals(0.0, page.share, 0.0)
            assertEquals(listOf(4, 2, 5, 3, 1), page.regions.map { it.stamps.size })
            assertEquals(listOf(10, 10, 10, 10, 9), page.regions.map { it.postcards.size })
            assertTrue(page.regions.all { it.title.isNotEmpty() && it.figure.startsWith("0/") })
            assertTrue(page.regions.flatMap { it.stamps }.all { !it.isUnlocked && it.share == 0.0 && it.detail.isNotEmpty() })
            assertTrue(page.regions.flatMap { it.postcards }.all { !it.isCollected && it.tip.isNotEmpty() && "mm" in it.settings })
            assertEquals("all five frames are used", StationPassportFrame.entries.toSet(), page.regions.flatMap { it.stamps }.map { it.frame }.toSet())
        }
    }

    @Test
    fun theFiguresAddUp() {
        val stations = RailPassportStampCatalogue.stamps.associate { stamp -> stamp.id to List(stamp.requiredStationStops) { "S$it" }.toSet() }
        val all = Presenter(RailPassportProgress.of(stations, PostcardCatalogue.spots.map { it.id }.toSet()), chinese)
        assertEquals(listOf("100%", "49 / 49", "15 / 15"), listOf(all.percent, all.postcards.figure, all.stamps.figure))
        assertEquals(1.0, all.share, 0.0)
        assertEquals(listOf("14/14", "12/12", "15/15", "13/13", "10/10"), all.regions.map { it.figure })
        val one = Presenter(RailPassportProgress.of(postcards = setOf("taipei-101")), chinese)
        assertEquals(listOf("1%", "1 / 49", "0 / 15"), listOf(one.percent, one.postcards.figure, one.stamps.figure))
        assertEquals(listOf("明信片", "城市印章"), listOf(one.postcards.title, one.stamps.title))
    }

    @Test
    fun thePageOpensAtThePlayersRegion() {
        val homes = listOf("taiwan", "hongKong", "fukuoka", "jp-kansai", "rovaniemi").map(Presenter::homeRegion)
        assertEquals(StationPassportRegion.entries, homes)
        for (other in listOf(null, "", "jp-tokyo")) assertEquals(StationPassportRegion.TAIWAN, Presenter.homeRegion(other))
    }

    @Test
    fun aStampSaysHowFarItIsThenWhatItGave() {
        fun first(progress: RailPassportProgress) = Presenter(progress, chinese).regions[0].stamps.first()
        val partly = first(RailPassportProgress.of(mapOf(north to setOf("台北", "板橋"))))
        assertEquals(listOf("車站 2/3", "明信片 0/1"), partly.counts)
        assertEquals(0.5, partly.share, 0.0)
        assertEquals("在北台灣讓載客列車停靠 3 座車站，再在打卡點拍 1 張", partly.detail)
        assertEquals("未解鎖", partly.state)
        val done = first(RailPassportProgress.of(mapOf(north to setOf("台北", "板橋", "松山", "基隆")), setOf("taipei-101", "tw-miramar-wheel")))
        assertEquals("no more than it asks for", listOf("車站 3/3", "明信片 1/1"), done.counts)
        assertEquals(1.0, done.share, 0.0)
        assertTrue(done.isUnlocked)
        assertEquals("北台灣章轉成彩色，護照封面加一道河口金線", done.detail)
        // East Taiwan asks for no postcard, and says none.
        assertEquals(listOf("駅 0/3"), Presenter(RailPassportProgress.EMPTY, AdvisorLanguage.JAPANESE).regions[0].stamps.last().counts)
    }

    @Test
    fun aPostcardSaysHowToTakeIt() {
        val tower = Presenter(RailPassportProgress.of(postcards = setOf("taipei-101")), chinese).regions[0].postcards.first()
        assertEquals(
            listOf("信義區的竹節高塔", "已收集", "自由鏡頭", "50 mm · 黃昏 · -1.0 EV"), listOf(tower.title, tower.state, tower.vantage, tower.settings),
        )
        assertEquals(
            setOf("Use 50 mm, -1.0 EV", "套用 50 mm、-1.0 EV", "50 mm・-1.0 EV にする"), AdvisorLanguage.entries.map { Presenter.apply(spot, it) }.toSet(),
        )
    }

    @Test
    fun everyStepIsSaidInEachLanguage() {
        fun text(step: Step, language: AdvisorLanguage, isOnTrain: Boolean = false) = Presenter.text(Guidance(spot, false, step, isOnTrain), language)
        for (language in AdvisorLanguage.entries) {
            val lines = steps.map { text(it, language) }
            assertEquals("each its own", steps.size, lines.toSet().size)
            for (line in lines) assertTrue(line, line.length <= if (language == AdvisorLanguage.ENGLISH) 44 else 22)
        }
        assertEquals("往右轉 45°", text(Step.Turn(Side.RIGHT, 45), chinese))
        // From a train there is no going nearer or round.
        for (step in listOf(Step.TooFar(300), Step.Blocked(null, 0))) assertNotEquals(text(step, chinese, true), text(step, chinese, false))
    }

    @Test
    fun whatAPictureAddedIsSaid() {
        fun text(events: List<RailPassportEvent>, status: SaveStatus = SaveStatus.Written, language: AdvisorLanguage = chinese) =
            Presenter.text(RailPassportStore.SaveResult(RailPassportProgress.EMPTY, status, events), language)
        val tower = RailPassportEvent.PostcardTaken("taipei-101")
        assertNull(text(emptyList()))
        assertEquals("收集到明信片：信義區的竹節高塔", text(listOf(tower)))
        assertEquals("收集到明信片：信義區的竹節高塔\n城市印章解鎖：北台灣・河口", text(listOf(tower, RailPassportEvent.StampUnlocked(north))))
        assertEquals(
            "2 postcards collected\nRailway passport complete!",
            text(
                listOf(
                    tower, RailPassportEvent.PostcardTaken("tw-miramar-wheel"), RailPassportEvent.StampUnlocked(north),
                    RailPassportEvent.RegionCompleted(StationPassportRegion.TAIWAN), RailPassportEvent.PassportCompleted,
                ),
                language = AdvisorLanguage.ENGLISH,
            ),
        )
        // A picture that cannot be kept says why.
        assertEquals(Presenter.text(Notice.NOT_SAVED, chinese), text(emptyList(), SaveStatus.Failed))
        assertEquals(Presenter.text(Notice.NEWER_VERSION, chinese), text(emptyList(), SaveStatus.ReadOnly(LoadStatus.NewerVersion(2))))
        assertEquals(Presenter.text(Notice.UNREADABLE, chinese), text(emptyList(), SaveStatus.ReadOnly(LoadStatus.Unreadable)))
        for (language in AdvisorLanguage.entries) assertEquals(4, Notice.entries.map { Presenter.text(it, language) }.toSet().size)
    }

    /** Every word and figure of the page, the photo mode's lines, the news and the notices: the FNV-1a of what iOS's own code says. */
    @Test
    fun everyWordIsIosOwn() {
        val some = RailPassportProgress.of(
            mapOf(north to setOf("台北", "板橋", "松山", "基隆"), "tw:city:east" to setOf("花蓮"), "fi-rovaniemi:city:rovaniemi" to setOf("Rovaniemi")),
            setOf("taipei-101", "tw-miramar-wheel", "kansai-kobe-port-tower"),
        )
        val events = listOf(RailPassportEvent.StationVisited(north, "台北"), RailPassportEvent.PostcardTaken("taipei-101"), RailPassportEvent.StampUnlocked(north)) +
            StationPassportRegion.entries.map(RailPassportEvent::RegionCompleted) + RailPassportEvent.PassportCompleted
        fun words(language: AdvisorLanguage) = buildList {
            val page = Presenter(some, language)
            addAll(listOf(page.percent, "${page.share}", page.postcards.title, page.postcards.figure, page.stamps.title, page.stamps.figure))
            for (region in page.regions) {
                addAll(listOf(region.title, region.figure))
                for (s in region.stamps) addAll(listOf(s.id, s.name, s.frame.rawValue, "${s.isUnlocked}", s.counts.joinToString(";"), "${s.share}", s.detail, s.state))
                for (p in region.postcards) addAll(listOf(p.id, p.title, "${p.isCollected}", p.state, "${p.isFromTheTrain}", p.vantage, p.settings, p.tip))
            }
            add(Presenter.apply(spot, language))
            for (isOnTrain in listOf(false, true)) steps.mapTo(this) { Presenter.text(Guidance(spot, false, it, isOnTrain), language) }
            events.mapTo(this) { Presenter.text(it, language) }
            Notice.entries.mapTo(this) { Presenter.text(it, language) }
        }
        for ((language, hash) in listOf(
            AdvisorLanguage.ENGLISH to "bc3d3c6bf3fc739e", chinese to "56a2f07e6af26f50", AdvisorLanguage.JAPANESE to "c8a69f0089f41026",
        )) {
            val words = words(language)
            assertEquals(568, words.size)
            assertEquals("$language", hash, PhotoPassportQuestions.fnv1a64(words.joinToString("\n")))
        }
    }

    @Test
    fun presenterIsolatesVolumesAndHandlesEmptyVolumeSafely() {
        val fullVol1 = RailPassportProgress.of(
            RailPassportStampCatalogue.stamps.associate { stamp -> stamp.id to List(stamp.requiredStationStops) { "S$it" }.toSet() },
            PostcardCatalogue.spots.map { it.id }.toSet(),
        )
        val vol2Stamp = RailPassportStamp(
            id = "vol2:hiking:pingxi",
            region = StationPassportRegion.TAIWAN,
            frameShape = StationPassportFrame.CIRCLE,
            requiredStationStops = 2,
            requiredPostcards = 0,
            name = RailPassportText("Pingxi Line", "平溪線", "平渓線"),
            unlockHint = RailPassportText("Call at 2 stations", "停靠 2 座車站", "2駅に停車"),
            rewardText = RailPassportText("Sky lantern", "天燈", "ランタン"),
            volume = 2,
        )
        val combinedStamps = RailPassportStampCatalogue.stamps + vol2Stamp

        val page1 = Presenter.forCatalogue(fullVol1, chinese, volume = 1, stamps = combinedStamps, postcards = PostcardCatalogue.spots)
        assertEquals(1, page1.volume)
        assertEquals(listOf("100%", "15 / 15", "49 / 49"), listOf(page1.percent, page1.stamps.figure, page1.postcards.figure))
        assertEquals(1.0, page1.share, 0.0)
        assertEquals(15, page1.regions.flatMap { it.stamps }.size)
        assertEquals(49, page1.regions.flatMap { it.postcards }.size)

        val page2 = Presenter.forCatalogue(fullVol1, chinese, volume = 2, stamps = combinedStamps, postcards = PostcardCatalogue.spots)
        assertEquals(2, page2.volume)
        assertEquals(listOf("0%", "0 / 1", "0 / 0"), listOf(page2.percent, page2.stamps.figure, page2.postcards.figure))
        assertEquals(0.0, page2.share, 0.0)
        assertEquals(listOf("vol2:hiking:pingxi"), page2.regions.flatMap { it.stamps }.map { it.id })
        assertEquals(emptyList<Presenter.Postcard>(), page2.regions.flatMap { it.postcards })

        val emptyVol = Presenter(fullVol1, chinese, volume = 99)
        assertEquals(99, emptyVol.volume)
        assertEquals(listOf("0%", "0 / 0", "0 / 0"), listOf(emptyVol.percent, emptyVol.stamps.figure, emptyVol.postcards.figure))
        assertEquals(0.0, emptyVol.share, 0.0)
        assertTrue(emptyVol.regions.all { it.figure == "0/0" && it.stamps.isEmpty() && it.postcards.isEmpty() })
    }

    @Test
    fun stampDetailSortsStationsByUnicodeCodePointOrder() {
        // U+FF01 (fullwidth !) precedes U+1F683 (railway car emoji) in UTF-8 / code point order, unlike UTF-16 char order.
        val progress = RailPassportProgress.of(mapOf(north to setOf("\uD83D\uDE83", "\uFF01")))
        val detail = checkNotNull(Presenter.stampDetail(north, progress, AdvisorLanguage.ENGLISH))
        assertEquals("\uFF01, \uD83D\uDE83", detail.stations)
    }
}
