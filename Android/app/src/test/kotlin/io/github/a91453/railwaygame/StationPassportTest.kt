package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** Decision 2314: the local-food passport's file, rides and pages, as iOS's (decisions 2087, 2261 and 2304). */
class StationPassportTest {
    @get:Rule val folder = TemporaryFolder()

    private fun file() = File(folder.root, StationPassportJournalStore.FILE_NAME)
    private fun payload(vararg records: PassportJournalRecord) = PassportJournalSavePayload(records.toList())
    private fun record(id: String, opened: Long?, food: Long? = null) = PassportJournalRecord(id, opened, food, null)
    private fun swift(name: String) = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText()

    private val taiwan = DistrictStationPassportJournalSpec.stations.filter { it.region == PassportRegionCode.TAIWAN }

    // The file

    @Test fun theFileIsAddedToAndReadAgain() {
        val store = StationPassportJournalStore(file())
        assertEquals(StationPassportJournalStore.Opened(PassportJournalSavePayload()), store.open())
        assertFalse("nothing to keep, nothing written", file().exists())
        store.open { payload(record("a", 20)) }
        assertEquals("""{"records":[{"entryID":"a","openedAtEpochSec":20}],"schemaVersion":1}""", file().readText())
        // Another writer's page is kept, and the earlier time of each.
        val other = StationPassportJournalStore(file()).open { payload(record("a", 10, 30), record("b", 5)) }
        assertEquals(payload(record("a", 10, 30), record("b", 5)), other.payload)
        assertEquals(other.payload, store.open().payload)
        assertTrue("nothing left beside it", folder.root.list().orEmpty().toList() == listOf(StationPassportJournalStore.FILE_NAME))
        assertTrue("\"${StationPassportJournalStore.FILE_NAME}\"" in swift("StationPassportJournalStore.swift"))
    }

    @Test fun aNewerFileIsLeftAsItIs() {
        val text = """{"schemaVersion":2,"pages":1.5}"""
        file().writeText(text)
        val opened = StationPassportJournalStore(file()).open { payload(record("a", 1)) }
        assertEquals(StationPassportJournalStore.Notice.NEWER_VERSION, opened.notice)
        assertEquals(payload(record("a", 1)), opened.payload)
        assertEquals(text, file().readText())
    }

    @Test fun aDamagedFileIsMovedAside() {
        for (damaged in listOf("not json", "[]", """{"schemaVersion":0,"records":[]}""", """{"schemaVersion":1}""", """{"schemaVersion":1,"records":[{}]}""")) {
            file().writeText(damaged)
            val store = StationPassportJournalStore(file())
            val opened = store.open { payload(record("a", 1)) }
            assertEquals(damaged, StationPassportJournalStore.Notice.STARTED_AGAIN, opened.notice)
            assertEquals(damaged, store.damagedFile.readText())
            assertNull(store.open().notice)
            assertEquals(payload(record("a", 1)), store.open().payload)
        }
    }

    @Test fun whatCannotBeWrittenIsSaid() {
        val blocked = File(folder.newFile("a-file"), StationPassportJournalStore.FILE_NAME)
        val opened = StationPassportJournalStore(blocked).open { payload(record("a", 1)) }
        assertEquals(StationPassportJournalStore.Notice.NOT_SAVED, opened.notice)
        assertEquals(payload(record("a", 1)), opened.payload)
    }

    // The rides, as iOS's PassportRideLegTrackerTests

    /** Station [number], [metres] north of the one before. */
    private fun stop(number: Int, metres: Double = 900.0) = PassportRideLegTracker.Stop(number, 25.0 + number * metres / 111_319.49, 121.5)
    private fun see(stop: PassportRideLegTracker.Stop?, time: Long, inside: Boolean = true, train: Long = 1) =
        PassportRideLegTracker.Sighting(train, inside, stop, time)
    private fun arrivals(vararg sightings: PassportRideLegTracker.Sighting?) = PassportRideLegTracker().let { tracker -> sightings.mapNotNull(tracker::observe) }

    @Test fun aWholeRideCountsOnceAStop() {
        val ride = arrivals(see(stop(1), 100), see(stop(1), 110), see(null, 111), see(null, 150), see(stop(2), 162), see(stop(2), 170)).single()
        assertEquals(2, ride.station)
        assertEquals(162, ride.atEpochSec)
        assertEquals(52, ride.leg.elapsedSec)
        assertTrue(ride.leg.distanceM in 899..901)
        assertTrue(ride.leg.isQualified)
        val long = arrivals(see(stop(1), 0), see(null, 5), see(stop(2), 60), see(null, 65), see(stop(3), 120), see(null, 125), see(stop(1), 200))
        assertEquals(listOf(2, 3, 1), long.map { it.station })
        assertTrue(long.all { it.leg.isQualified })
    }

    @Test fun aRideThatIsNotWholeDoesNotCount() {
        assertEquals(listOf(false, true), arrivals(see(null, 0), see(stop(2), 60), see(null, 70), see(stop(3), 130)).map { it.leg.isQualified })
        assertEquals("looked from outside on the way", listOf(false),
            arrivals(see(stop(1), 0), see(null, 10), see(null, 20, inside = false), see(null, 30), see(stop(2), 60)).map { it.leg.isQualified })
        assertEquals("looked about before it left", listOf(true),
            arrivals(see(stop(1), 0, inside = false), see(stop(1), 5), see(null, 10), see(stop(2), 60)).map { it.leg.isQualified })
        assertEquals("got off", listOf(false), arrivals(see(stop(1), 0), see(null, 10), null, see(null, 20), see(stop(2), 60)).map { it.leg.isQualified })
        assertEquals("changed trains", listOf(false),
            arrivals(see(stop(1), 0), see(null, 10), see(null, 20, train = 2), see(stop(2), 60, train = 2)).map { it.leg.isQualified })
        assertEquals("too near and too soon", listOf(false), arrivals(see(stop(1, 100.0), 0), see(null, 1), see(stop(2, 100.0), 5)).map { it.leg.isQualified })
    }

    // The desk

    private fun desk(store: StationPassportJournalStore? = StationPassportJournalStore(file())) = PassportDesk(store) { 1_000 }

    /** The real station of [entry]'s page. */
    private fun real(entry: PassportStationEntrySpec, served: Boolean = false): PassportStation {
        val at = PassportTestStations.taiwan.stamps.first { it.key == entry.stationKey }
        val point = PassportTestStations.taiwanStations.first { it.chinese == at.chinese }.point
        return PassportStation(entry.titleZH, point.latitude, point.longitude, takesVisitors = true, servedYesterday = served)
    }

    @Test fun stationsServedOpenTheirPages() {
        val desk = desk()
        val (first, second) = taiwan
        desk.look("taiwan", 25.0, listOf(real(first, served = true), real(second)), PassportTestStations.taiwan)
        assertEquals(payload(record(first.id, 1_000)), desk.state.value.payload)
        assertEquals(SightProgress(1, 26), DistrictJournalPresenter.opened(desk.state.value.payload))
        assertEquals("no sights on Taiwan's map", emptySet<String>(), desk.state.value.reached)
        // Kept for every game on the device, this map or another.
        val next = desk()
        next.look("jp-kansai", 34.7, listOf(PassportStation("大阪城前", 34.6885, 135.5270, takesVisitors = true, servedYesterday = true)))
        assertEquals(payload(record(first.id, 1_000)), next.state.value.payload)
        assertEquals(setOf("ks01"), next.state.value.reached)
        // A made-up map's station of the same name is no real one.
        val blank = desk(StationPassportJournalStore(File(folder.root, "blank.data")))
        blank.look(null, 0.0, listOf(PassportStation(first.titleZH, 0.0, 0.0, true, true)))
        assertEquals(PassportJournalSavePayload(), blank.state.value.payload)
        // Decision 2507: nor is one the player built far from it on the real map, or one not known yet.
        blank.look("taiwan", 25.0, listOf(real(first, served = true).copy(latitude = 23.0)), PassportTestStations.taiwan)
        blank.look("taiwan", 25.0, listOf(real(first, served = true)))
        assertEquals(PassportJournalSavePayload(), blank.state.value.payload)
    }

    @Test fun aWholeRideUnlocksTheFood() {
        val desk = desk()
        val (first, second) = taiwan
        val (from, to) = real(first) to real(second)
        desk.look("taiwan", 25.0, emptyList(), PassportTestStations.taiwan)
        fun ride(inside: Boolean) {
            desk.observe("taiwan", 7, inside) { 0 to from }
            desk.observe("taiwan", 7, inside) { null }
            desk.observe("taiwan", 7, inside) { 1 to to }
            desk.observe("taiwan", null, false) { null }
        }
        ride(inside = false)
        assertEquals(PassportJournalSavePayload(), desk.state.value.payload)
        ride(inside = true)
        assertEquals(payload(record(second.id, 1_000, 1_000)), desk.state.value.payload)
        val none = desk(null)
        none.observe("taiwan", 7, true) { error("not asked") }
        none.look("taiwan", 25.0, listOf(PassportStation(first.titleZH, 25.0, 121.5, true, true)))
        assertEquals("a look at the bundled game collects nothing", PassportJournalSavePayload(), none.state.value.payload)
    }

    // The pages

    @Test fun thePagesSayWhatIOSsSay() {
        val source = swift("StationDistrictJournalPresenter.swift")
        val entry = taiwan.first()
        for (language in AdvisorLanguage.entries) {
            val empty = DistrictJournalPresenter(PassportJournalSavePayload(), PassportRegionCode.TAIWAN, language)
            assertTrue(empty.summary, "0/20" in empty.summary)
            val cards = empty.lines.flatMap { it.cards }
            assertEquals(20, cards.size)
            assertTrue(cards.all { it.foodStory == null && it.clue != null && it.clue in source })
            val open = DistrictJournalPresenter(payload(record(entry.id, 1, 2)), PassportRegionCode.TAIWAN, language)
            val card = open.lines.flatMap { it.cards }.single { it.id == entry.id }
            assertNotNull(card.foodStory)
            assertEquals("the furthest first", card, open.lines.first { line -> line.cards.any { it.id == entry.id } }.cards.first())
            assertTrue("\"${card.stateTitle}\"" in source)
            for (notice in StationPassportJournalStore.Notice.entries) assertTrue("\"${DistrictJournalPresenter.text(notice, language)}\"" in source)
            assertTrue("\"${DistrictJournalPresenter.elsewhereNote(PassportRegionCode.KANSAI, language)}\"" in source)
        }
        // The one clue Android words for itself: it has the rail-level view, not iOS's window and cab.
        val served = DistrictJournalPresenter(payload(record(entry.id, 1)), PassportRegionCode.TAIWAN, AdvisorLanguage.TRADITIONAL_CHINESE)
        assertEquals("在 3D 地圖跟車，用「貼軌」視角從前一站搭到這裡，就解鎖美食。", served.lines.flatMap { it.cards }.single { it.id == entry.id }.clue)
        assertTrue("<string name=\"follow_rail_level\">貼軌</string>" in File(StringsAndWiringTestSources.mainDir(), "res/values-zh-rTW/strings.xml").readText())
    }

    @Test fun everyLineHasItsNameAndEveryRegionItsPages() {
        val source = swift("StationDistrictJournalPresenter.swift")
        for ((id, names) in DistrictJournalPresenter.lineNames) {
            assertTrue(id, "\"$id\": (\"${names.first}\", \"${names.second}\", \"${names.third}\")," in source)
        }
        val open = DistrictStationPassportJournalSpec.stations.filter { it.region in DistrictJournalPresenter.regions }
        assertEquals(open.map { it.lineGroupID }.toSet(), DistrictJournalPresenter.lineNames.keys)
        assertEquals(listOf(PassportRegionCode.TAIWAN, PassportRegionCode.HONG_KONG), DistrictJournalPresenter.regions)
        assertEquals(PassportRegionCode.HONG_KONG, DistrictJournalPresenter.firstRegion(PassportRegionCode.HONG_KONG))
        assertEquals(PassportRegionCode.TAIWAN, DistrictJournalPresenter.firstRegion(PassportRegionCode.KANSAI))
        assertNull(DistrictJournalPresenter.elsewhereNote(PassportRegionCode.TAIWAN, AdvisorLanguage.ENGLISH))
        assertEquals(SightProgress(0, 26), DistrictJournalPresenter.opened(PassportJournalSavePayload()))
    }
}
