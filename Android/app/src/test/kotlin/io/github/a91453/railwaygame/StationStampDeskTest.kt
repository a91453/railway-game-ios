package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.StationPassportJournalStore.Notice
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** Decision 2507: what a game does for the station stamps, the local food behind them and the missions. */
class StationStampDeskTest {
    @get:Rule val folder = TemporaryFolder()

    private val index = PassportTestStations.taiwan
    private val stampFile get() = File(folder.root, StationStampRecordsStore.FILE_NAME)
    private val foodFile get() = File(folder.root, StationPassportJournalStore.FILE_NAME)
    private var time = 1_000L

    private fun desk(stamps: StationStampRecordsStore? = StationStampRecordsStore(stampFile)) =
        PassportDesk(StationPassportJournalStore(foodFile), null, stamps) { time }

    private fun station(name: String, id: Long = 0, people: Long = 5, served: Boolean = true, system: String = "tra_sched"): PassportStation {
        val at = PassportTestStations.taiwanStations.first { it.system == system && it.chinese == name }.point
        return PassportStation(name, at.latitude, at.longitude, takesVisitors = true, servedYesterday = served, id = id, passengersYesterday = if (served) people else 0)
    }

    private fun PassportDesk.look(vararg stations: PassportStation) = look("taiwan", 25.0, stations.toList(), index)
    private val PassportDesk.stamps get() = state.value.stamps!!.records.stamps
    private val PassportDesk.food get() = state.value.payload.records

    @Test fun aServedStationIsStampedOnce() {
        val desk = desk()
        assertNull("not read yet", desk.state.value.stamps)
        desk.look(station("花蓮"), station("臺東", served = false), PassportStation("車站 9", 24.0, 121.6, true, true))
        assertEquals(listOf("花蓮"), desk.stamps.map { it.key })
        assertEquals(desk.stamps, desk.state.value.news)
        val first = desk.stamps.single()
        assertEquals(listOf(StationPassportRegion.TAIWAN, 1_000L, 0L, 0L), listOf(first.region, first.earnedAtEpochSec, first.stops, first.passengers))
        time = 2_000
        desk.look(station("花蓮"))
        assertEquals("a day with nothing new", listOf(first), desk.stamps)
        assertEquals("the news stays until there is some", listOf(first), desk.state.value.news)
        desk.look(station("花蓮"), station("臺東"))
        assertEquals(listOf("台東"), desk.state.value.news.map { it.key })
        // The next game goes on with the same passport, and has no news of it.
        val next = desk()
        next.look()
        assertEquals(desk.stamps, next.stamps)
        assertEquals(emptyList<StationStampRecord>(), next.state.value.news)
    }

    @Test fun theStationsOwnNumberTellsWhoseStopsToCount() {
        val desk = desk()
        assertNull("nobody got on", desk.look(station("花蓮", 4, served = false)))
        val tally = desk.look(station("花蓮", 4, people = 30), PassportStation("我的站", 24.0, 121.6, true, true, 9, 12))!!
        assertEquals(setOf(4L), tally.places.keys)
        desk.count(tally, mapOf(4L to 9L, 9L to 50L))
        assertEquals(listOf(9L to 30L), desk.stamps.map { it.stops to it.passengers })
        // Another day, in another game on the device, goes on from there.
        val next = desk()
        next.count(next.look(station("花蓮", 71, people = 2))!!, mapOf(71L to 191L))
        assertEquals(listOf(200L to 32L), next.stamps.map { it.stops to it.passengers })
        assertNull("gold already: nothing left to count", next.look(station("花蓮", 71)))
        // Opened twice in a day, nothing is counted: only the day's end asks for it.
        desk.look(station("花蓮", 4))
        assertEquals(200L, desk.stamps.single().stops)
    }

    @Test fun aWholeRideStampsAtOnce() {
        fun PassportDesk.ride(carries: Boolean, region: String = "taiwan") {
            observe(region, 7, true, carries) { 0 to station("花蓮") }
            observe(region, 7, true, carries) { null }
            observe(region, 7, true, carries) { 1 to station("臺北") }
            observe(null, null, false) { null }
        }
        val desk = desk()
        desk.ride(true)
        assertNull("the real stations are not in yet", desk.state.value.stamps)
        desk.look()
        desk.ride(carries = false)
        assertTrue("an empty run or a goods train", desk.stamps.isEmpty())
        desk.ride(true, "jp-kansai")
        assertTrue("another map's", desk.stamps.isEmpty())
        desk.ride(true)
        assertEquals(listOf("台北"), desk.stamps.map { it.key })
        assertEquals(listOf("台北"), desk.state.value.news.map { it.key })
        assertNotNull("its food too", desk.food.single().foodAtEpochSec)
        val demo = PassportDesk(null) { time }
        demo.observe("taiwan", 7, true) { error("a look at the bundled game asks nothing") }
    }

    @Test fun theFoodsPagesFollowTheStamps() {
        val desk = desk()
        desk.look(station("臺北"), station("花蓮"))
        val opened = desk.food
        assertTrue(opened.size >= 2 && opened.all { it.openedAtEpochSec == 1_000L })
        // Damaged or gone, the pages open again from every stamp there is, not from yesterday's stations alone.
        foodFile.writeText("{")
        time = 9_000
        val next = desk()
        next.look()
        assertEquals(opened, next.food)
        assertEquals(Notice.STARTED_AGAIN, next.state.value.notice)
        assertNull("the stamps are as they were", next.state.value.stamps!!.notice)
    }

    @Test fun whatCannotBeWrittenIsKeptAndTriedAgain() {
        val blocked = File(folder.root, "saves")
        blocked.writeText("")
        val desk = desk(StationStampRecordsStore(File(blocked, StationStampRecordsStore.FILE_NAME)))
        desk.count(desk.look(station("花蓮", 4, people = 3))!!, mapOf(4L to 2L))
        assertEquals(Notice.NOT_SAVED, desk.state.value.stamps!!.notice)
        assertTrue(blocked.delete())
        desk.look()
        assertNull(desk.state.value.stamps!!.notice)
        val kept = StationStampRecordsStore(File(blocked, StationStampRecordsStore.FILE_NAME)).open().records
        assertEquals(listOf(2L to 3L), kept.stamps.map { it.stops to it.passengers })
    }

    @Test fun aDamagedFileIsToldUntilTheAppIsOpenedAnew() {
        stampFile.writeText("{")
        val desk = desk()
        desk.look()
        desk.look(station("花蓮"))
        assertEquals(Notice.STARTED_AGAIN, desk.state.value.stamps!!.notice)
        val next = desk()
        next.look()
        assertNull(next.state.value.stamps!!.notice)
        assertEquals(1, next.stamps.size)
        // A newer version's is shown nothing of and told, and its stamps are no news.
        stampFile.writeText("""{"schemaVersion":9}""")
        val old = desk()
        old.look(station("花蓮"))
        assertEquals(Notice.NEWER_VERSION, old.state.value.stamps!!.notice)
        assertEquals(emptyList<StationStampRecord>(), old.state.value.news)
        assertEquals("""{"schemaVersion":9}""", stampFile.readText())
    }

    @Test fun anotherMapsStationsAreItsOwn() {
        val desk = desk()
        desk.look(station("花蓮"))
        val kansai = RealStationIndex(PassportTestStations.of(RealRailwayMap.KANSAI))
        val osaka = PassportTestStations.of(RealRailwayMap.KANSAI).first { it.system == "jrwest" && it.chinese == "大阪" }
        desk.look("jp-kansai", 34.7, listOf(PassportStation("大阪", osaka.point.latitude, osaka.point.longitude, true, true)), kansai)
        assertEquals(setOf(StationPassportRegion.TAIWAN, StationPassportRegion.KANSAI), desk.stamps.map { it.region }.toSet())
        assertTrue(desk.state.value.stations.all { it.region == StationPassportRegion.KANSAI })
        // A made-up map has no real stations, and an empty one no stations at all.
        assertNull(desk.look(null, 0.0, listOf(PassportStation("花蓮", 0.0, 0.0, true, true))))
        assertNull(desk.look("taiwan", 25.0, emptyList(), index))
        assertEquals(2, desk.stamps.size)
        // South and west of zero is a place like any other: nothing real is near.
        assertNull(desk.look("taiwan", -25.0, listOf(PassportStation("花蓮", -23.99, -121.6, true, true)), index))
    }

    // The missions

    private fun world(vararg names: String, country: String? = "TW") = ExplorationBountyWorldSnapshot(
        country, 121.5, names.mapIndexed { i, name -> ExplorationBountyStation(i.toLong(), name) },
        listOf(ExplorationBountyLine(1, names.indices.map { it.toLong() }, hasAssignedTrains = true)),
    )

    private fun PassportDesk.play(world: ExplorationBountyWorldSnapshot) = look("taiwan", 25.0, emptyList(), index, world)
    private fun PassportDesk.mission(id: String) = StationMissions.progress(state.value.world, state.value.stamps!!.records).single { it.id == id }

    @Test fun whatAMissionReachedStaysReached() {
        val desk = desk()
        desk.play(world("瑞芳", "猴硐", "十分"))
        assertEquals(3, desk.mission("tw-pingxi-branch").completedCount)
        assertTrue(desk.mission("uni-branch-dispatch").isCompleted)
        assertFalse(desk.mission("uni-network-stations").isCompleted)
        // A new game with one line of two stations: the three are remembered, and the fourth completes it.
        time = 3_000
        val next = desk()
        next.play(world("平溪", "十分"))
        assertTrue(next.mission("tw-pingxi-branch").isCompleted)
        assertTrue("completed in the game before", next.mission("uni-branch-dispatch").isCompleted)
        val kept = StationStampRecordsStore(stampFile).open().records.missions
        assertEquals(3_000L, kept.getValue("tw-pingxi-branch").completedAtEpochSec)
        assertEquals(1_000L, kept.getValue("uni-branch-dispatch").completedAtEpochSec)
        assertNull("a count that is not reached is not kept", kept["uni-network-stations"])
        next.play(world())
        assertTrue("with no station at all", next.mission("tw-pingxi-branch").isCompleted)
        assertEquals(16, StationMissions.progress(null, StationStampRecords()).size)
    }

    @Test fun aMissionsStationsAreItsOwnRegions() {
        // A blank map's stations of the same names, and another region's stamp of one, reach nothing.
        val stamp = StationStampRecord(StationPassportRegion.KANSAI, "瑞芳", "瑞芳", null, null, "jrwest", StationPassportKind.ORDINARY, 1)
        fun count(world: ExplorationBountyWorldSnapshot?, vararg stamps: StationStampRecord) =
            StationMissions.progress(world, StationStampRecords(stamps.toList())).single { it.id == "tw-pingxi-branch" }.completedCount
        assertEquals(0, count(world("瑞芳", "猴硐", country = null)))
        assertEquals(0, count(world("瑞芳", "猴硐", country = "HK")))
        assertEquals(0, count(null, stamp))
        assertEquals(1, count(null, stamp.copy(region = StationPassportRegion.TAIWAN)))
        val same = listOf(StationPassportRegion.TAIWAN, StationPassportRegion.HONG_KONG).map { stamp.copy(region = it, key = "坑口", chinese = "坑口") }
        assertEquals("two stations of one name are two stamps", 2,
            StationMissions.progress(null, StationStampRecords(same)).single { it.id == "uni-passport-voyager" }.completedCount)
        assertEquals(listOf("TW", "HK", "JP", "JP", "FI", null), listOf("taiwan", "hongKong", "fukuoka", "jp-kansai", "rovaniemi", null).map(StationMissions::countryCode))
    }
}
