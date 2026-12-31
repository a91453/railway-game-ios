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

/** Decisions 2413 and 2441: the station panel's shops, after iOS's `StationCommerceText.swift`. */
class StationCommerceDetailTest {
    private fun station(
        level: Int = 0, boarded: Long = 0, alighted: Long = 0, today: Triple<Long, Long, Long> = Triple(0, 0, 0),
        mode: StationOperationKind = StationOperationKind.NORMAL_FLOW, isDepot: Boolean = false, isSignal: Boolean = false,
        offer: StationCommerceOffer? = offer(level),
    ) = StationDetail(
        stationIndex = 0, stationId = 7, name = "Main", isDepot = isDepot, isSignal = isSignal, operationMode = mode, platformCount = 2,
        waitingCount = 0, capacity = 100, expansionLevel = 0, commerceLevel = level, transferPoints = 0, todayBoarded = today.first,
        todayAlighted = today.second, todayTransferred = today.third, yesterdayBoarded = boarded, yesterdayAlighted = alighted,
        servingLineIndices = emptyList(), arrivals = emptyList(), sceneX = 0f, sceneY = 0f, sceneZ = 0f,
        commerceOffer = offer,
    )

    /** What GameCore says of shops at [level] under the standard rules. */
    private fun offer(level: Int, isAffordable: Boolean = true): StationCommerceOffer {
        val next = StationCommerceLevel.fromRawValue(level + 1)
        return StationCommerceOffer(level, next?.rawValue ?: 0, next?.price?.amount ?: 0L, isAffordable && next != null)
    }

    private fun economy(managed: Boolean = true) = WorldEconomySummary(
        balanceCents = 0, unlimitedFunds = false, managementMode = managed, loanCents = 0, todayRevenueCents = 0, todayCostCents = 0,
        yesterdayRevenueCents = 0, yesterdayCostCents = 0, ridersInTransit = 0, waitingTotal = 0, todayFareTrips = 0, yesterdayFareTrips = 0,
        lineCount = 0, passengerStationCount = 1, depotCount = 0, trainCount = 0,
    )

    private fun detail(station: StationDetail) = StationCommerceDetail.of(station, economy())!!

    @Test
    fun onlyAPassengerStationOfTheManagementGameHasShops() {
        assertNull(StationCommerceDetail.of(station(), null))
        assertNull(StationCommerceDetail.of(station(), economy(managed = false)))
        assertNull(StationCommerceDetail.of(station(isDepot = true), economy()))
        assertNull(StationCommerceDetail.of(station(isSignal = true), economy()))
        assertNotNull(StationCommerceDetail.of(station(), economy()))
    }

    @Test
    fun yesterdayIsTheEnginesOwnDayForAllWhoGotOnAndOff() {
        val arcade = detail(station(level = 2, boarded = 30_000, alighted = 30_000))
        val takings = StationCommerceLevel.ARCADE.takings(60_000)
        // 90 cents a customer, 60,000 people of which 20,000 is the half: 15,000 customers.
        assertEquals(Money(1_350_000), takings)
        assertEquals(StationCommerceDay(60_000, takings, Money(90_000)), arcade.yesterday)
        assertEquals(
            listOf("Station arcade", "0", "up to 60,000", "up to NT$ 13,500", "NT$ 900", "up to +NT$ 12,600"),
            arcade.rows(ENGLISH).map { it.value },
        )
    }

    @Test
    fun todaysChangesAreCountedOnce() {
        assertEquals(700L, detail(station(today = Triple(500, 400, 200))).peopleToday)
        assertEquals("closed", 0L, detail(station(today = Triple(500, 400, 200), mode = StationOperationKind.CLOSED)).peopleToday)
        assertEquals("only controlled", 700L, detail(station(today = Triple(500, 400, 200), mode = StationOperationKind.FLOW_CONTROL)).peopleToday)
    }

    @Test
    fun theOfferIsTheNextLevelsOwnGain() {
        val first = detail(station(boarded = 2_000, alighted = 2_000)).offer!!
        assertEquals(StationCommerceLevel.CONVENIENCE_STORE, first.level)
        // 1,714 customers at 75 cents, whole dollars, less 180 a day.
        assertEquals(Money(128_500 - 18_000), first.extraPerDay)
        // 951 days: 2.606 years, rounded up.
        assertEquals(27L, first.paybackTenths)
        assertEquals("Up to NT$ 1,105 more a day · pays back in 2.7 years or more", detail(station(boarded = 2_000, alighted = 2_000)).offerText(ENGLISH))
        assertEquals(StationCommerceLevel.MALL, detail(station(level = 2)).offer!!.level)
        assertNull("nothing over a mall", detail(station(level = 3, boarded = 9, alighted = 9)).offer)
    }

    @Test
    fun fewerPeopleNeverMakeTheNextLevelWorthMore() {
        // What "up to" rests on: the changes left out only lower the gain.
        for (level in 0..2) {
            var last = -1_000_000L
            for (people in 0L..400_000L step 500) {
                val extra = detail(station(level = level, boarded = people + 1)).offer!!.extraPerDay!!.amount
                // Each day's takings are told in whole dollars, so a step may round a dollar down.
                assertTrue("$level at $people", extra >= last - 100)
                last = maxOf(last, extra)
            }
        }
    }

    @Test
    fun aStationTooQuietSaysSo() {
        val quiet = detail(station(level = 1, boarded = 50, alighted = 50))
        assertNull(quiet.offer!!.paybackTenths)
        assertEquals("這一站經過的人還不夠多，暫時回不了本。", quiet.offerText(TRADITIONAL_CHINESE))
        val made = quiet.rows(TRADITIONAL_CHINESE).last()
        assertEquals("最多 −NT$ 108", made.value)
        assertTrue(made.isLoss)
        assertNull(StationCommerceDetail.paybackTenths(Money(100), Money.ZERO))
    }

    @Test
    fun withNobodyCountedNoFigureIsMadeUp() {
        for (none in listOf(detail(station(level = 1)), detail(station(level = 1, boarded = 90, alighted = 90, mode = StationOperationKind.CLOSED)))) {
            assertNull(none.yesterday)
            assertEquals(listOf("等級", "今天到目前經過"), none.rows(TRADITIONAL_CHINESE).map { it.label })
            assertEquals("升級成站內商店街 · NT$ 9,450,000", none.offerTitle(TRADITIONAL_CHINESE))
            assertNull(none.offerText(TRADITIONAL_CHINESE))
            assertTrue(none.notes(TRADITIONAL_CHINESE).isEmpty())
        }
    }

    @Test
    fun anUnknownLevelIsNoCrash() {
        assertNull(detail(station(level = 9)).level)
        assertEquals("None yet", detail(station()).rows(ENGLISH).first().value)
        assertEquals("one level up is the first", "Build a convenience store · NT$ 1,050,000", detail(station()).offerTitle(ENGLISH))
    }

    // The words are iOS's

    @Test
    fun theNamesAreIosOwn_onTheCardAndInTheStrings() {
        val folder = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation")
        val swift = folder.resolve("StationCommerceText.swift").readText()
        val japanese = folder.resolve("Translations").listFiles()!!.filter { it.name.startsWith("Japanese_") }.flatMap(File::readLines).toSet()
        val levels = StationCommerceLevel.entries
        val shops = detail(station())
        val said = levels.map { level -> { language: AdvisorLanguage -> level.title(language) } } +
            { language: AdvisorLanguage -> shops.notes(language).first() } +
            { language: AdvisorLanguage -> detail(station(level = 1, boarded = 1)).offerText(language)!! }
        for (say in said) {
            val pair = Regex("language\\.text\\(\\s*" + Regex.escape("\"${say(ENGLISH)}\"") + ",\\s*" + Regex.escape("\"${say(TRADITIONAL_CHINESE)}\"") + "\\s*\\)")
            assertTrue(say(ENGLISH), pair.containsMatchIn(swift))
            assertTrue(say(JAPANESE), "${say(ENGLISH)}\t${say(JAPANESE)}" in japanese)
        }
        assertTrue("Shops\t商業" in japanese && "Station shops\t駅ナカ店舗" in japanese)

        val names = listOf("store", "arcade", "mall").map { "station_commerce_$it" }
        for ((res, language) in listOf("values" to ENGLISH, "values-zh-rTW" to TRADITIONAL_CHINESE, "values-ja" to JAPANESE)) {
            val strings = strings(res)
            assertEquals(levels.map { it.title(language) }, names.map(strings::get))
            assertEquals(shops.heading(language), strings["station_commerce_label"])
        }
    }

    // Decision 2441: building, upgrading and demolishing

    @Test
    fun thePriceAndTheButtonAreGameCoresOwn() {
        // A game at half the cost: the price is not the standard one.
        val cheap = detail(station(level = 1, boarded = 9_000, offer = StationCommerceOffer(1, 2, 472_500_000, true)))
        assertEquals("Upgrade to a station arcade · NT$ 4,725,000", cheap.offerTitle(ENGLISH))
        assertEquals("駅ナカ商店街にアップグレード · NT$ 4,725,000", cheap.offerTitle(JAPANESE))
        assertEquals(StationCommerceRequest(7, "Main", 1, StationCommerceRequest.Action.BUILD_NEXT, 0), cheap.buildRequest())
        val free = detail(station(boarded = 9_000, offer = StationCommerceOffer(0, 1, 0, true)))
        assertEquals("蓋便利商店 · NT$ 0", free.offerTitle(TRADITIONAL_CHINESE))
        assertNotNull(free.buildRequest())

        val poor = detail(station(level = 2, offer = offer(2, isAffordable = false)))
        assertEquals("the price stays in sight", "升級成車站商場 · NT$ 37,500,000", poor.offerTitle(TRADITIONAL_CHINESE))
        assertNull(poor.buildRequest())
        assertNotNull("demolishing costs nothing", poor.demolishRequest())
    }

    @Test
    fun atTheTopOnlyDemolishingIsLeft_andWithNoShopsOnlyBuilding() {
        val mall = detail(station(level = 3, boarded = 9))
        assertNull(mall.offerTitle(ENGLISH))
        assertNull(mall.buildRequest())
        assertEquals(StationCommerceRequest(7, "Main", 3, StationCommerceRequest.Action.DEMOLISH, 0), mall.demolishRequest())
        val none = detail(station())
        assertNull(none.demolishRequest())
        assertEquals(StationCommerceRequest(7, "Main", 0, StationCommerceRequest.Action.BUILD_NEXT, 0), none.buildRequest())
        assertNull("GameCore told nothing", detail(station(offer = null)).buildRequest())
    }

    @Test
    fun anOfferIsReadWholeOrNotAtAll() {
        assertEquals(StationCommerceOffer(1, 2, 945_000_000, true), StationCommerceOffer.from(longArrayOf(1, 2, 945_000_000, 1)))
        assertEquals(StationCommerceOffer(3, 0, 0, false), StationCommerceOffer.from(longArrayOf(3, 0, 0, 0)))
        assertNull(StationCommerceOffer.from(null))
        assertNull(StationCommerceOffer.from(longArrayOf(1, 2)))
    }

    /** A station's shops as the bridge answers for them, and every command it was given. */
    private class FakeWorld(var level: Int = 0, var balance: Long = 15_000_000_000, val station: Long = 7) {
        val calls = mutableListOf<String>()
        val desk = StationCommerceDesk(
            read = { _, id -> if (id == station) longArrayOf(level.toLong(), next?.rawValue?.toLong() ?: 0, price, if (next != null && price <= balance) 1 else 0) else null },
            build = { _, _ -> raise("build", refused = level != 0) },
            upgrade = { _, _ -> raise("upgrade", refused = next == null) },
            demolish = { _, _ ->
                calls += "demolish"
                if (level == 0) GameCoreNative.STATUS_NO_COMMERCE else GameCoreNative.STATUS_OK.also { level = 0 }
            },
        )
        private val next get() = StationCommerceLevel.fromRawValue(level + 1)
        private val price get() = next?.price?.amount ?: 0L

        private fun raise(command: String, refused: Boolean): LongArray {
            calls += command
            if (refused) return longArrayOf(GameCoreNative.STATUS_COMMERCE_MAXED_OUT.toLong(), 0)
            val cost = price
            if (cost > balance) return longArrayOf(GameCoreNative.STATUS_INSUFFICIENT_FUNDS.toLong(), 0)
            balance -= cost
            level += 1
            return longArrayOf(GameCoreNative.STATUS_OK.toLong(), cost)
        }

        fun tap(shownLevel: Int, action: StationCommerceRequest.Action = StationCommerceRequest.Action.BUILD_NEXT, id: Long = station, epoch: Long = OPEN) =
            desk.apply(1L, OPEN, StationCommerceRequest(id, "Main", shownLevel, action, epoch))
    }

    @Test
    fun shopsGoFromNoneToTheTopAndAwayAgain() {
        val world = FakeWorld()
        for (level in StationCommerceLevel.entries) {
            val done = world.tap(level.rawValue - 1)!!
            assertEquals(StationCommerceOutcome(FeedbackKind.COMMERCE_BUILT, FeedbackTone.SUCCESS, level.rawValue, level.price.amount), done)
            assertTrue(done.isDone)
        }
        val top = world.tap(3)!!
        assertEquals(StationCommerceOutcome(FeedbackKind.COMMERCE_MAXED_OUT, FeedbackTone.WARNING), top)
        assertFalse(top.isDone)
        val balance = world.balance
        assertEquals(FeedbackKind.COMMERCE_DEMOLISHED, world.tap(3, StationCommerceRequest.Action.DEMOLISH)!!.kind)
        assertEquals("nothing comes back", balance, world.balance)
        assertEquals(FeedbackKind.COMMERCE_NONE, world.tap(0, StationCommerceRequest.Action.DEMOLISH)!!.kind)
        assertEquals(listOf("build", "upgrade", "upgrade", "upgrade", "demolish", "demolish"), world.calls)
    }

    @Test
    fun aSecondTapBeforeTheCardIsDrawnAgainBuysNothingMore() {
        val world = FakeWorld(level = 1)
        assertEquals(2, world.tap(1)!!.level)
        val balance = world.balance
        assertNull(world.tap(1))
        assertNull(world.tap(1, StationCommerceRequest.Action.DEMOLISH))
        assertEquals(2, world.level)
        assertEquals(balance, world.balance)
        assertEquals(listOf("upgrade"), world.calls)
    }

    /** Decision 2515: the tap waited behind a save being opened, whose station 7 is another one. */
    @Test
    fun aTapOnAnotherGamesCardChangesNothingInThisOne() {
        val world = FakeWorld(level = 1)
        assertNull(world.tap(1, epoch = OPEN - 1))
        assertNull(world.tap(1, StationCommerceRequest.Action.DEMOLISH, epoch = OPEN - 1))
        assertEquals(emptyList<String>(), world.calls)
        assertEquals("the card's own world goes with the tap", 5L, detail(station(level = 1).copy(worldEpoch = 5)).buildRequest()!!.worldEpoch)
    }

    @Test
    fun aRefusalSaysWhy() {
        val poor = FakeWorld(level = 2, balance = -5)
        val short = poor.tap(2)!!
        assertEquals(StationCommerceOutcome(FeedbackKind.COMMERCE_INSUFFICIENT_FUNDS, FeedbackTone.ERROR), short)
        assertFalse(short.isDone)
        assertEquals(2, poor.level)
        // A station that is not there, and an answer that never came.
        assertEquals(FeedbackKind.COMMERCE_FAILED, poor.tap(2, id = 99)!!.kind)
        assertEquals(listOf("upgrade"), poor.calls)
        val silent = StationCommerceDesk(read = { _, _ -> longArrayOf(0, 1, 5, 1) }, build = { _, _ -> null }, upgrade = { _, _ -> null }, demolish = { _, _ -> 4 })
        assertEquals(FeedbackKind.COMMERCE_FAILED, silent.apply(1L, 0, StationCommerceRequest(7, "Main", 0, StationCommerceRequest.Action.BUILD_NEXT, 0))!!.kind)
        // Made without the library: no call is made until the game's own thread asks.
        StationCommerceDesk()
    }

    @Test
    fun theCardAsksBeforeItDemolishes() {
        val panels = StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt")
        assertTrue("StationCommerceDetail.of(detail, economy)" in panels)
        assertTrue("allowedKinds = COMMERCE_FEEDBACK_KINDS" in panels)
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val station = screen.substringAfter("HudPanel.STATIONS -> StationPanelLeaf(").substringBefore("HudPanel.BUILD")
        for (wire in listOf("economyFlow = ops.economyFlow", "feedbackFlow = ops.actionFeedbackFlow", "onStationCommerce = ops.onStationCommerce", "onDismissFeedback = ops.onDismissFeedback")) {
            assertTrue(wire, wire in station)
        }
        assertTrue("onStationCommerce = { request -> session.changeStationCommerce(request) }" in screen)

        val card = StringsAndWiringTestSources.source("ui/panels/StationCommerceDetailSheet.kt")
        // The button only opens the question; the answer alone demolishes, and another station or level drops the question.
        assertTrue("onClick = { confirmingDemolition = true }" in card)
        assertEquals(1, Regex("""demolishRequest\(\)\?\.let\(onRequest\)""").findAll(card).count())
        assertTrue("detail.demolishRequest()?.let(onRequest)" in card.substringAfter("DemolishShopsDialog(\n            onDemolish = {").substringBefore("onCancel ="))
        assertTrue("remember(detail.stationId, detail.level) { mutableStateOf(false) }" in card)
        assertTrue("enabled = request != null" in card)
    }

    @Test
    fun theSessionReadsTheStationAndTheMoneyAgain() {
        val command = StringsAndWiringTestSources.source("GameSession.kt").substringAfter("fun changeStationCommerce(").substringBefore("\n    }\n")
        val steps = listOf("enqueueCommand { ctx ->", "commerceDesk.apply(ctx.world, worldEpoch, request)", "if (outcome?.isDone == true) unsaved.markPlayerChange()", "refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)", "emitFeedback(")
            .map { command.indexOf(it) }
        assertTrue("$steps", steps.all { it >= 0 } && steps == steps.sorted())
        // Android's 3D map draws no shops: the day it does, the land must be built anew here.
        val bridge = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/Scene3D.swift").readText()
        assertFalse("ommerce" in bridge)
    }

    @Test
    fun theStatusesAreTheHeadersOwn() {
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/StationCommerceBridge.swift").readText()
        for ((name, swiftName, value) in listOf(
            Triple("RG_STATUS_COMMERCE_MAXED_OUT", "rgStatusCommerceMaxedOut: Int32", GameCoreNative.STATUS_COMMERCE_MAXED_OUT),
            Triple("RG_STATUS_NO_COMMERCE", "rgStatusNoCommerce: Int32", GameCoreNative.STATUS_NO_COMMERCE),
            Triple("RG_STATION_COMMERCE_OFFER_STRIDE", "stationCommerceOfferStride", GameCoreNative.STATION_COMMERCE_OFFER_STRIDE),
        )) {
            assertTrue(name, "#define $name $value\n" in header)
            assertTrue(swiftName, "public let $swiftName = $value\n" in swift)
        }
        for (command in listOf("rg_world_station_commerce_offer", "rg_world_build_station_commerce", "rg_world_upgrade_station_commerce", "rg_world_demolish_station_commerce")) {
            assertTrue(command, "int32_t $command(" in header && "@c($command)" in swift)
        }
    }

    /** The buttons' and the answers' words, against iOS's English, Chinese and Japanese. */
    @Test
    fun theButtonsAndAnswersAreIosOwnWords() {
        val folder = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation")
        val japanese = folder.resolve("Translations").listFiles()!!.filter { it.name.startsWith("Japanese_") }.flatMap(File::readLines).toSet()
        val english = strings("values")
        val chinese = strings("values-zh-rTW")
        val ja = strings("values-ja")
        fun said(text: String) = text.replace("\\'", "'").replace(Regex("%(\\d)[$]s")) { "{${it.groupValues[1].toInt() - 1}}" }
        for (name in listOf(
            "station_commerce_demolish", "station_commerce_demolish_question", "station_commerce_demolish_confirm", "feedback_commerce_built_fmt",
            "feedback_commerce_demolished_fmt", "feedback_commerce_maxed_out", "feedback_commerce_none",
        )) {
            assertTrue(name, "${said(english.getValue(name))}\t${said(ja.getValue(name))}" in japanese)
        }
        assertTrue("Build a {0}\t{0}を建てる" in japanese && "Upgrade to a {0}\t{0}にアップグレード" in japanese)
        val section = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/StationCommerceSection.swift").readText()
        for (name in listOf("station_commerce_demolish", "station_commerce_demolish_question", "station_commerce_demolish_confirm")) {
            assertTrue(name, "language.text(\"${english[name]}\", \"${chinese[name]}\")" in section)
        }
        val swift = folder.resolve("DisplayText.swift").readText()
        for (name in listOf("feedback_commerce_maxed_out", "feedback_commerce_none")) {
            assertTrue(name, "language.text(\"${said(english.getValue(name))}\", \"${chinese[name]}\")" in swift)
        }
    }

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
