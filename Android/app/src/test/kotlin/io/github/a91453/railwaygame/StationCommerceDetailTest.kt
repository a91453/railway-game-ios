package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.JAPANESE
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2413: the station panel's shops, after iOS's `StationCommerceText.swift`. */
class StationCommerceDetailTest {
    private fun station(
        level: Int = 0, boarded: Long = 0, alighted: Long = 0, today: Triple<Long, Long, Long> = Triple(0, 0, 0),
        mode: StationOperationKind = StationOperationKind.NORMAL_FLOW, isDepot: Boolean = false, isSignal: Boolean = false,
    ) = StationDetail(
        stationIndex = 0, stationId = 7, name = "Main", isDepot = isDepot, isSignal = isSignal, operationMode = mode, platformCount = 2,
        waitingCount = 0, capacity = 100, expansionLevel = 0, commerceLevel = level, transferPoints = 0, todayBoarded = today.first,
        todayAlighted = today.second, todayTransferred = today.third, yesterdayBoarded = boarded, yesterdayAlighted = alighted,
        servingLineIndices = emptyList(), arrivals = emptyList(), sceneX = 0f, sceneY = 0f, sceneZ = 0f,
    )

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
            assertEquals("下一級：站內商店街 · NT$ 9,450,000", none.offerTitle(TRADITIONAL_CHINESE))
            assertNull(none.offerText(TRADITIONAL_CHINESE))
            assertEquals("only that it cannot be built here", 1, none.notes(TRADITIONAL_CHINESE).size)
        }
    }

    @Test
    fun anUnknownLevelIsNoCrash() {
        assertNull(detail(station(level = 9)).level)
        assertEquals("None yet", detail(station()).rows(ENGLISH).first().value)
        assertEquals("one level up is the first", "First: Convenience store · NT$ 1,050,000", detail(station()).offerTitle(ENGLISH))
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
            val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder()
                .parse(File(StringsAndWiringTestSources.mainDir(), "res/$res/strings.xml")).getElementsByTagName("string")
            val strings = (0 until nodes.length).associate { nodes.item(it).attributes.getNamedItem("name").nodeValue to nodes.item(it).textContent }
            assertEquals(levels.map { it.title(language) }, names.map(strings::get))
            assertEquals(shops.heading(language), strings["station_commerce_label"])
        }
    }

    @Test
    fun theCardIsOnTheStationPanelAndChangesNothing() {
        val panels = StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt")
        assertTrue("StationCommerceDetail.of(detail, economy)" in panels)
        assertTrue("economyFlow = ops.economyFlow,\n        )\n        HudPanel.BUILD" in StringsAndWiringTestSources.source("GameScreen.kt"))
        val card = StringsAndWiringTestSources.source("ui/panels/StationCommerceDetailSheet.kt")
        assertTrue("it has no button for what the game cannot be told", "onClick" !in card)
        // When the C interface can build shops, the note that it cannot goes.
        val bridge = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC").listFiles()!!.filter { it.extension == "swift" }
        assertTrue(bridge.none { "buildStationCommerce" in it.readText() })
    }
}
