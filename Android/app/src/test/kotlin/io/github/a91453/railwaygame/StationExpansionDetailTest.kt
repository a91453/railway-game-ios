package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.JAPANESE
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2515: the station panel's room to wait and expanding it, after iOS's `StationExpansionText.swift`. */
class StationExpansionDetailTest {
    /** What GameCore says of a station at [level] under the standard rules. */
    private fun offer(level: Int = 0, status: Int = GameCoreNative.STATUS_OK, people: Long = 120_000, fullDays: Long = 4, price: Long? = null): StationExpansionOffer {
        val next = StationExpansion.fromRawValue(level + 1)
        return StationExpansionOffer(
            level = level, capacity = StationExpansion.fromRawValue(level)?.capacity ?: 4_000, nextLevel = next?.rawValue ?: 0,
            nextCapacity = next?.capacity ?: 0, priceCents = price ?: next?.price?.amount ?: 0,
            isAffordable = next != null && status != GameCoreNative.STATUS_INSUFFICIENT_FUNDS,
            status = if (next == null) GameCoreNative.STATUS_EXPANSION_MAXED_OUT else status,
            people = people, neededPeople = next?.threshold ?: 0, fullDays = fullDays, neededFullDays = 4, fullDaysWindow = 7,
        )
    }

    private fun station(offer: StationExpansionOffer? = offer(), isDepot: Boolean = false, isSignal: Boolean = false, epoch: Long = OPEN) = StationDetail(
        stationIndex = 0, stationId = 7, name = "Main", isDepot = isDepot, isSignal = isSignal, operationMode = StationOperationKind.NORMAL_FLOW,
        platformCount = 2, waitingCount = 1_234, capacity = offer?.capacity ?: 4_000, expansionLevel = offer?.level ?: 0, commerceLevel = 0,
        transferPoints = 0, todayBoarded = 0, todayAlighted = 0, todayTransferred = 0, yesterdayBoarded = 0, yesterdayAlighted = 0,
        servingLineIndices = emptyList(), arrivals = emptyList(), sceneX = 0f, sceneY = 0f, sceneZ = 0f, expansionOffer = offer, worldEpoch = epoch,
    )

    private fun economy(managed: Boolean = true) = WorldEconomySummary(
        balanceCents = 0, unlimitedFunds = false, managementMode = managed, loanCents = 0, todayRevenueCents = 0, todayCostCents = 0,
        yesterdayRevenueCents = 0, yesterdayCostCents = 0, ridersInTransit = 0, waitingTotal = 0, todayFareTrips = 0, yesterdayFareTrips = 0,
        lineCount = 0, passengerStationCount = 1, depotCount = 0, trainCount = 0,
    )

    private fun detail(offer: StationExpansionOffer = offer()) = StationExpansionDetail.of(station(offer), economy())!!

    // The card

    @Test
    fun onlyAPassengerStationOfTheManagementGameHasASize() {
        assertNotNull(StationExpansionDetail.of(station(), economy()))
        assertNull(StationExpansionDetail.of(station(), null))
        assertNull(StationExpansionDetail.of(station(), economy(managed = false)))
        assertNull(StationExpansionDetail.of(station(isDepot = true), economy()))
        assertNull(StationExpansionDetail.of(station(isSignal = true), economy()))
        assertNull("GameCore told nothing", StationExpansionDetail.of(station(offer = null), economy()))
    }

    @Test
    fun aBusyStationIsOfferedTheNextExpansion() {
        val first = detail()
        assertEquals("一般車站", first.levelText(TRADITIONAL_CHINESE))
        assertEquals("可容納 4,000 人候車・目前 1,234 人", first.capacityText(TRADITIONAL_CHINESE))
        assertEquals("擴建：擴大站廳 · NT$ 30,000,000", first.offerTitle(TRADITIONAL_CHINESE))
        assertEquals("Expand: bigger concourse · NT$ 30,000,000", first.offerTitle(ENGLISH))
        assertEquals("駅改良：コンコース拡張 · NT$ 30,000,000", first.offerTitle(JAPANESE))
        assertEquals("可容納 8,000 人候車，客滿時少流失一些旅客。", first.offerText(TRADITIONAL_CHINESE))
        assertNotNull(first.note(ENGLISH))
        assertEquals(StationExpansionRequest(7, "Main", 0, OPEN), first.request())

        val second = detail(offer(level = 1))
        assertEquals("Bigger concourse", second.levelText(ENGLISH))
        assertEquals("擴建：大型車站 · NT$ 90,000,000", second.offerTitle(TRADITIONAL_CHINESE))
        assertNull(second.note(ENGLISH))
        assertEquals(1, second.request()!!.shownLevel)
        // A game whose building is free.
        val free = detail(offer(price = 0))
        assertEquals("Expand: bigger concourse · NT$ 0", free.offerTitle(ENGLISH))
        assertNotNull(free.request())
    }

    @Test
    fun aStationThatCannotBeExpandedSaysWhy_andItsButtonAsksForNothing() {
        val quiet = detail(offer(status = GameCoreNative.STATUS_STATION_TOO_QUIET, people = 9_876))
        assertEquals("每日進出達 50,000 人次才能擴建（昨天 9,876）。", quiet.offerText(TRADITIONAL_CHINESE))
        val roomy = detail(offer(status = GameCoreNative.STATUS_STATION_NOT_FULL, fullDays = 2))
        assertEquals("最近 7 天裡要有 4 天客滿、有旅客進不來，才能擴建（目前 2 天）。", roomy.offerText(TRADITIONAL_CHINESE))
        val poor = detail(offer(status = GameCoreNative.STATUS_INSUFFICIENT_FUNDS))
        for (closed in listOf(quiet, roomy, poor)) {
            assertNull(closed.request())
            assertNotNull("the price stays in sight", closed.offerTitle(ENGLISH))
            assertEquals(closed === poor, closed.isShortOfMoney)
        }
        val largest = detail(offer(level = 2))
        assertNull(largest.offerTitle(ENGLISH))
        assertNull(largest.request())
        assertFalse(largest.isShortOfMoney)
        assertEquals("車站已經擴建到最大。", largest.offerText(TRADITIONAL_CHINESE))
        assertEquals("可容納 16,000 人候車・目前 1,234 人", largest.capacityText(TRADITIONAL_CHINESE))
        // A level this app does not know: named as none, and nothing to press.
        val unknown = detail(offer().copy(level = 9, nextLevel = 10))
        assertNull(unknown.expansion)
        assertNull(unknown.request())
    }

    @Test
    fun anOfferIsReadWholeOrNotAtAll() {
        val raw = longArrayOf(1, 8_000, 2, 16_000, 9_000_000_000, 1, 0, 120_000, 100_000, 5, 4, 7)
        assertEquals(StationExpansionOffer(1, 8_000, 2, 16_000, 9_000_000_000, true, 0, 120_000, 100_000, 5, 4, 7), StationExpansionOffer.from(raw))
        assertNull(StationExpansionOffer.from(null))
        assertNull(StationExpansionOffer.from(raw.copyOf(11)))
    }

    // The desk

    /** A station's room as the bridge answers for it, and every world a command was given for. */
    private inner class FakeWorld(var level: Int = 0, var balance: Long = 12_000_000_000, var status: Int = GameCoreNative.STATUS_OK, val station: Long = 7) {
        val calls = mutableListOf<Long>()
        private val answer get() = when {
            level >= 2 -> GameCoreNative.STATUS_EXPANSION_MAXED_OUT
            status != GameCoreNative.STATUS_OK -> status
            offer(level).priceCents > balance -> GameCoreNative.STATUS_INSUFFICIENT_FUNDS
            else -> GameCoreNative.STATUS_OK
        }
        val desk = StationExpansionDesk(
            read = { _, id ->
                if (id != station) null else with(offer(level, answer)) {
                    longArrayOf(
                        level.toLong(), capacity, nextLevel.toLong(), nextCapacity, priceCents, if (isAffordable) 1 else 0,
                        this.status.toLong(), people, neededPeople, fullDays, neededFullDays, fullDaysWindow,
                    )
                }
            },
            expand = { world, _ ->
                calls += world
                val result = answer
                if (result != GameCoreNative.STATUS_OK) longArrayOf(result.toLong(), 0, 0) else {
                    val price = offer(level).priceCents
                    balance -= price
                    level += 1
                    longArrayOf(0, level.toLong(), price)
                }
            },
        )

        fun tap(shownLevel: Int, id: Long = station, epoch: Long = OPEN) = desk.apply(1L, OPEN, StationExpansionRequest(id, "Main", shownLevel, epoch))
    }

    @Test
    fun aStationIsExpandedToTheLargest() {
        val world = FakeWorld()
        for (next in StationExpansion.entries) {
            val done = world.tap(next.rawValue - 1)!!
            assertEquals(StationExpansionOutcome(FeedbackKind.EXPANSION_BUILT, FeedbackTone.SUCCESS, next.capacity, next.price.amount), done)
            assertTrue(done.isDone)
        }
        assertEquals(0L, world.balance)
        val top = world.tap(2)!!
        assertEquals(StationExpansionOutcome(FeedbackKind.EXPANSION_MAXED_OUT, FeedbackTone.WARNING), top)
        assertFalse(top.isDone)
        assertEquals(2, world.level)
    }

    @Test
    fun aSecondTapBeforeTheCardIsDrawnAgainBuysNothingMore() {
        val world = FakeWorld()
        assertTrue(world.tap(0)!!.isDone)
        val balance = world.balance
        assertNull(world.tap(0))
        assertEquals(1, world.level)
        assertEquals(balance, world.balance)
        assertEquals(listOf(1L), world.calls)
    }

    /** The tap waited behind a save being opened, whose station 7 is another one, at the same level. */
    @Test
    fun aTapOnAnotherGamesCardChangesNothingInThisOne() {
        val world = FakeWorld()
        assertNull(world.tap(0, epoch = OPEN - 1))
        assertEquals(emptyList<Long>(), world.calls)
        assertEquals(0, world.level)
        assertEquals("the card's own world goes with the tap", 5L, StationExpansionDetail.of(station(epoch = 5), economy())!!.request()!!.worldEpoch)
    }

    @Test
    fun aRefusalSaysWhy() {
        val answers = listOf(
            FakeWorld(balance = -5) to StationExpansionOutcome(FeedbackKind.EXPANSION_INSUFFICIENT_FUNDS, FeedbackTone.ERROR),
            FakeWorld(status = GameCoreNative.STATUS_STATION_TOO_QUIET) to
                StationExpansionOutcome(FeedbackKind.EXPANSION_TOO_QUIET, FeedbackTone.WARNING, number = 50_000),
            FakeWorld(status = GameCoreNative.STATUS_STATION_NOT_FULL) to StationExpansionOutcome(FeedbackKind.EXPANSION_NOT_FULL, FeedbackTone.WARNING),
            FakeWorld(status = GameCoreNative.STATUS_FAILED) to StationExpansionOutcome(FeedbackKind.EXPANSION_FAILED, FeedbackTone.ERROR),
        )
        for ((world, outcome) in answers) {
            assertEquals(outcome, world.tap(0))
            assertFalse(outcome.isDone)
            assertEquals(0, world.level)
        }
        // A depot, or a station taken down since: no command is given.
        val world = FakeWorld()
        assertEquals(FeedbackKind.EXPANSION_FAILED, world.tap(0, id = 99)!!.kind)
        assertEquals(emptyList<Long>(), world.calls)
        // An answer that never came.
        val silent = StationExpansionDesk(read = { _, _ -> longArrayOf(0, 4_000, 1, 8_000, 5, 1, 0, 0, 0, 0, 4, 7) }, expand = { _, _ -> null })
        assertEquals(FeedbackKind.EXPANSION_FAILED, silent.apply(1L, OPEN, StationExpansionRequest(7, "Main", 0, OPEN))!!.kind)
        // Made without the library: no call is made until the game's own thread asks.
        StationExpansionDesk()
    }

    // The wiring

    @Test
    fun theCardStandsBeforeTheShops_andItsTapReachesTheSession() {
        val panels = StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt")
        val card = panels.indexOf("StationExpansionDetailCard(it")
        assertTrue(card in 0 until panels.indexOf("StationCommerceDetailCard(it"))
        assertTrue("onRequest = onExpandStation" in panels && "allowedKinds = EXPANSION_FEEDBACK_KINDS" in panels)
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val station = screen.substringAfter("HudPanel.STATIONS -> StationPanelLeaf(").substringBefore("HudPanel.BUILD")
        assertTrue("onExpandStation = ops.onExpandStation" in station)
        assertTrue("onExpandStation = { request -> session.expandStation(request) }" in screen)
        assertTrue("enabled = request != null" in StringsAndWiringTestSources.source("ui/panels/StationExpansionDetailSheet.kt"))
        val kinds = FeedbackKind.entries.filter { it.name.startsWith("EXPANSION_") }
        val banner = StringsAndWiringTestSources.source("ui/panels/InteractivePanels.kt")
            .substringAfter("internal val EXPANSION_FEEDBACK_KINDS = setOf(").substringBefore("\n)")
        assertEquals(6, kinds.size)
        for (kind in kinds) assertTrue(kind.name, "FeedbackKind.${kind.name}," in banner)
    }

    @Test
    fun theSessionReadsTheStationAndTheMoneyAgain_andCountsTheWorldsItOpens() {
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        val command = session.substringAfter("fun expandStation(").substringBefore("\n    }\n")
        val steps = listOf(
            "enqueueCommand { ctx ->", "expansionDesk.apply(ctx.world, worldEpoch, request)", "if (outcome?.isDone == true) unsaved.markPlayerChange()",
            "refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)", "emitFeedback(",
        ).map { command.indexOf(it) }
        assertTrue("$steps", steps.all { it >= 0 } && steps == steps.sorted())
        val swap = session.substringAfter("private fun swapActiveWorld(").substringBefore("\n    }\n")
        val opened = listOf("ctx.world = newWorld", "worldEpoch += 1L", "refreshOperationalTelemetry(").map { swap.indexOf(it) }
        assertTrue("$opened", opened.all { it >= 0 } && opened == opened.sorted())
        val read = session.substringAfter("private fun readStationDetail(").substringBefore("\n    }\n")
        assertTrue("expansionOffer = expansionDesk.offer(world, metrics[0])," in read && "worldEpoch = worldEpoch," in read)
        // Android's 3D map does not draw the expansion: the day it does, the land must be built anew here.
        val scenes = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC").listFiles()!!.filter { it.name.startsWith("Scene3D") }
        assertTrue(scenes.isNotEmpty())
        for (scene in scenes) assertFalse(scene.name, "xpansion" in scene.readText())
    }

    @Test
    fun theStatusesAreTheHeadersOwn() {
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/StationExpansionBridge.swift").readText()
        for ((name, swiftName, value) in listOf(
            Triple("RG_STATUS_EXPANSION_MAXED_OUT", "rgStatusExpansionMaxedOut: Int32", GameCoreNative.STATUS_EXPANSION_MAXED_OUT),
            Triple("RG_STATUS_STATION_TOO_QUIET", "rgStatusStationTooQuiet: Int32", GameCoreNative.STATUS_STATION_TOO_QUIET),
            Triple("RG_STATUS_STATION_NOT_FULL", "rgStatusStationNotFull: Int32", GameCoreNative.STATUS_STATION_NOT_FULL),
            Triple("RG_STATION_EXPANSION_OFFER_STRIDE", "stationExpansionOfferStride", GameCoreNative.STATION_EXPANSION_OFFER_STRIDE),
        )) {
            assertTrue(name, "#define $name $value\n" in header)
            assertTrue(swiftName, "public let $swiftName = $value\n" in swift)
        }
        val statuses = Regex("""#define (RG_STATUS_\w+) (\d+)""").findAll(header).map { it.groupValues[2] }.toList()
        assertEquals("no two answers share a number", statuses.size, statuses.toSet().size)
        for (command in listOf("rg_world_station_expansion_offer", "rg_world_expand_station")) {
            assertTrue(command, "int32_t $command(" in header && "@c($command)" in swift)
        }
    }

    // The words are iOS's

    @Test
    fun theWordsAreIosOwn() {
        val folder = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation")
        val japanese = folder.resolve("Translations").listFiles()!!.filter { it.name.startsWith("Japanese_") }.flatMap(File::readLines).toSet()
        val ios = (folder.resolve("StationExpansionText.swift").readText() + folder.resolve("DisplayText.swift").readText() +
            StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/StationExpansionSection.swift").readText())
        // Swift's own values in the sentence, in the order Android writes them.
        val pairs = Regex("""language\.text\(\s*"((?:[^"\\]|\\.)*)",\s*"((?:[^"\\]|\\.)*)"\s*\)""").findAll(ios).map { plain(it.groupValues[1]) to plain(it.groupValues[2]) }.toSet()

        val first = detail()
        val said = listOf<(AdvisorLanguage) -> String>(
            { first.heading(it) }, { first.levelText(it) }, { StationExpansion.CONCOURSE.title(it) }, { StationExpansion.HALL.title(it) },
            { first.capacityText(it) }, { first.offerText(it) }, { first.note(it)!! },
            { detail(offer(status = GameCoreNative.STATUS_STATION_TOO_QUIET)).offerText(it) },
            { detail(offer(level = 2)).offerText(it) },
        )
        for (say in said) {
            val english = numbersOut(say(ENGLISH))
            assertTrue(english, (english to numbersOut(say(TRADITIONAL_CHINESE))) in pairs)
            assertTrue(say(JAPANESE), "$english\t${numbersOut(say(JAPANESE))}" in japanese.map(::numbersOut))
        }
        val roomy = detail(offer(status = GameCoreNative.STATUS_STATION_NOT_FULL, fullDays = 2))
        assertTrue(roomy.offerText(ENGLISH), "Opens once the station has been full, turning people away, on {0} of the last {1} days (so far {2}).\t直近{1}日のうち{0}日、満員で人を断ると解放されます（現在{2}日）。" in japanese)
        assertEquals("Opens once the station has been full, turning people away, on 4 of the last 7 days (so far 2).", roomy.offerText(ENGLISH))
        assertEquals("直近7日のうち4日、満員で人を断ると解放されます（現在2日）。", roomy.offerText(JAPANESE))

        // The strings: the facilities' names are the card's, and the answers iOS's.
        val names = listOf("label", "none", "concourse", "hall").map { "station_expansion_$it" }
        for ((res, language) in listOf("values" to ENGLISH, "values-zh-rTW" to TRADITIONAL_CHINESE, "values-ja" to JAPANESE)) {
            val strings = strings(res)
            val card = listOf(first.heading(language), first.levelText(language)) + StationExpansion.entries.map { it.title(language) }
            assertEquals(card, names.map(strings::get))
        }
        val english = strings("values")
        val chinese = strings("values-zh-rTW")
        val ja = strings("values-ja")
        for (name in listOf("feedback_expansion_built_fmt", "feedback_expansion_maxed_out", "feedback_expansion_too_quiet_fmt", "feedback_expansion_not_full")) {
            val words = numbersOut(said(english.getValue(name)))
            assertTrue(name, (words to numbersOut(said(chinese.getValue(name)))) in pairs)
            assertTrue(name, "${said(english.getValue(name))}\t${said(ja.getValue(name))}" in japanese)
        }
        // The rest is Android's own: every language has it, and no Chinese is left in the others.
        for (name in listOf("feedback_expansion_insufficient_fmt", "feedback_expansion_failed_fmt")) {
            assertEquals(3, setOf(english.getValue(name), chinese.getValue(name), ja.getValue(name)).size)
            assertTrue(english.getValue(name).all { it.code < 128 })
        }
    }

    /** Swift's `\(…)` as `#`. */
    private fun plain(swift: String): String {
        val out = StringBuilder()
        var i = 0
        while (i < swift.length) {
            if (swift.startsWith("\\(", i)) {
                var depth = 0
                do {
                    if (swift[i] == '(') depth += 1
                    if (swift[i] == ')') depth -= 1
                    i += 1
                } while (depth > 0 || swift[i - 1] == '\\')
                out.append('#')
            } else {
                out.append(swift[i])
                i += 1
            }
        }
        return out.toString()
    }

    /** Numbers and numbered places as `#`. */
    private fun numbersOut(text: String) = text.replace(Regex("""\{\d}|\d[\d,]*"""), "#")

    private fun said(text: String) = text.replace("\\'", "'").replace(Regex("%(\\d)[$]s")) { "{${it.groupValues[1].toInt() - 1}}" }

    private fun strings(res: String): Map<String, String> {
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File(StringsAndWiringTestSources.mainDir(), "res/$res/strings.xml")).getElementsByTagName("string")
        return (0 until nodes.length).associate { nodes.item(it).attributes.getNamedItem("name").nodeValue to nodes.item(it).textContent }
    }

    private companion object {
        /** The world open in [FakeWorld]. */
        const val OPEN = 3L
    }
}
