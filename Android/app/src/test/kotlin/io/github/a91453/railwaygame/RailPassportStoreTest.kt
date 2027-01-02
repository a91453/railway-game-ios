package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailPassportStore.LoadStatus
import io.github.a91453.railwaygame.RailPassportStore.Notice
import io.github.a91453.railwaygame.RailPassportStore.Opened
import io.github.a91453.railwaygame.RailPassportStore.SaveStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread

/** Decision 2323: the railway passport's file, case by case as iOS's `RailPassportStoreTests.swift` (decision 2322). */
class RailPassportStoreTest {
    @get:Rule val folder = TemporaryFolder()

    private val store by lazy { RailPassportStore(File(folder.root, "saves/${RailPassportStore.FILE_NAME}")) }
    private val none = RailPassportProgress.EMPTY
    private val north = RailPassportProgress.of(mapOf("tw:city:north" to setOf("台北", "板橋")))
    private val tower = RailPassportProgress.of(postcards = setOf("fukuoka-tower"))

    private fun write(text: String) {
        checkNotNull(store.file.parentFile).mkdirs()
        store.file.writeText(text)
    }

    @Test
    fun noFileIsAnEmptyPassport() {
        val loaded = store.load()
        assertEquals(RailPassportStore.LoadResult(none, LoadStatus.Missing), loaded)
        assertFalse(loaded.isReadOnly)
        assertFalse(store.file.exists())
        assertEquals(Opened(none), store.open())
        assertFalse("nothing to keep, nothing written", store.file.exists())
        assertEquals("rail-passport.data", RailPassportStore.FILE_NAME)
    }

    @Test
    fun whatIsSavedIsReadAgainAndWrittenTheSameWay() {
        val both = north.merging(tower)
        val saved = store.save(both)
        assertEquals(SaveStatus.Written, saved.status)
        assertEquals(both, saved.progress)
        assertEquals(RailPassportStore.LoadResult(both, LoadStatus.Loaded), store.load())
        // As iOS writes it, byte for byte.
        val text = """{"progress":{"postcards":["fukuoka-tower"],"stations":{"tw:city:north":["台北","板橋"]}},"schemaVersion":1}"""
        assertEquals(text, store.file.readText())
        assertEquals(text, RailPassportStore.encode(tower.merging(RailPassportProgress.of(mapOf("tw:city:north" to linkedSetOf("板橋", "台北"))))))
        assertEquals(SaveStatus.Unchanged, store.save(both).status)
        assertEquals("it never shrinks", SaveStatus.Unchanged, store.save(none).status)
        assertEquals(both, store.save(none).progress)
        assertEquals(
            "nothing left beside it",
            listOf(RailPassportStore.FILE_NAME),
            checkNotNull(store.file.parentFile?.list()).toList(),
        )
    }

    @Test
    fun whatTheFileHoldsIsAddedToAndOnlyTheNewIsTold() {
        val city = "tw:city:north"
        assertEquals(
            listOf(RailPassportEvent.StationVisited(city, "台北"), RailPassportEvent.StationVisited(city, "板橋")), store.save(north).events,
        )
        // Another copy of the game wrote the stations; this one knows of the postcard alone.
        val second = store.save(tower)
        assertEquals(north.merging(tower), second.progress)
        assertEquals(listOf(RailPassportEvent.PostcardTaken("fukuoka-tower")), second.events)
        assertEquals(emptyList<RailPassportEvent>(), store.save(tower).events)
        // The third station and a postcard: the stamp.
        val third = store.save(RailPassportProgress.of(mapOf(city to setOf("台北", "松山")), setOf("taipei-101")))
        assertEquals(
            listOf(RailPassportEvent.StationVisited(city, "松山"), RailPassportEvent.PostcardTaken("taipei-101"), RailPassportEvent.StampUnlocked(city)),
            third.events,
        )
    }

    @Test
    fun aNewerVersionsFileIsLeftAsItIs() {
        for (newer in listOf("""{"schemaVersion":2,"progress":"in a shape of its own"}""", """{"scale":1.5,"schemaVersion":2}""")) {
            write(newer)
            assertEquals(LoadStatus.NewerVersion(2), store.load().status)
            assertTrue(store.load().isReadOnly)
            val saved = store.save(north)
            assertEquals(SaveStatus.ReadOnly(LoadStatus.NewerVersion(2)), saved.status)
            assertEquals("it would be told every time", emptyList<RailPassportEvent>(), saved.events)
            assertEquals(north, saved.progress)
            assertEquals(Opened(north, Notice.NEWER_VERSION), store.open(north))
            assertEquals(newer, store.file.readText())
            assertFalse(store.damagedFile.exists())
        }
    }

    @Test
    fun aDamagedFileIsMovedAside() {
        for (broken in listOf(
            "", "{", "[]", """{"schemaVersion":0,"progress":{}}""", """{"schemaVersion":1}""", """{"schemaVersion":1,"progress":{"stations":7}}""",
        )) {
            write(broken)
            assertEquals(broken, RailPassportStore.LoadResult(none, LoadStatus.DamagedMovedAside), store.load())
            assertEquals(broken, store.damagedFile.readText())
            assertEquals(LoadStatus.Missing, store.load().status)
        }
        write("{")
        val opened = store.open(north)
        assertEquals(north to Notice.STARTED_AGAIN, opened.progress to opened.notice)
        assertEquals(north, store.load().progress)
        assertEquals("{", store.damagedFile.readText())
        write("[")
        assertEquals(SaveStatus.Written, store.save(tower).status)
        assertEquals(tower, store.load().progress)
    }

    @Test
    fun aDamagedFileThatCannotBeMovedIsLeftAlone() {
        write("{")
        // A folder with something in it where the damaged one would go.
        File(store.damagedFile, "in-the-way").mkdirs()
        assertEquals(LoadStatus.DamagedInPlace, store.load().status)
        assertEquals(SaveStatus.ReadOnly(LoadStatus.DamagedInPlace), store.save(north).status)
        assertEquals(Opened(north, Notice.UNREADABLE), store.open(north))
        assertEquals("{", store.file.readText())
    }

    @Test
    fun aPlaceThatCannotBeWrittenOrReadSaysSo() {
        // A file where the folder should be.
        File(folder.root, "saves").writeText("")
        val saved = store.save(north)
        assertEquals(SaveStatus.Failed, saved.status)
        assertEquals(emptyList<RailPassportEvent>(), saved.events)
        assertEquals(Opened(north, Notice.NOT_SAVED), store.open(north))
        // A folder where the file should be: it is there and cannot be read.
        val other = RailPassportStore(folder.newFolder("other.data"))
        assertEquals(LoadStatus.Unreadable, other.load().status)
        assertEquals(SaveStatus.ReadOnly(LoadStatus.Unreadable), other.save(north).status)
        assertEquals(Opened(north, Notice.UNREADABLE), other.open(north))
    }

    @Test
    fun openingAddsAndTellsWhatIsNew() {
        val opened = store.open(north)
        assertEquals(north, opened.progress)
        assertEquals(2, opened.events.size)
        assertEquals(Opened(north), store.open(north))
        assertEquals(north.merging(tower), store.open(tower).progress)
        assertEquals(north.merging(tower), store.load().progress)
    }

    @Test
    fun twoWritersAtOnceLoseNothing() {
        val start = CountDownLatch(1)
        val writers = List(20) { i ->
            thread {
                start.await()
                RailPassportStore(store.file).save(RailPassportProgress.of(mapOf("tw:city:north" to setOf("$i"))))
            }
        }
        start.countDown()
        writers.forEach { it.join() }
        assertEquals(20, store.load().progress.stations["tw:city:north"]?.size)
    }

    @Test
    fun mergingIsTheSameInAnyOrder() {
        val more = RailPassportProgress.of(mapOf("tw:city:north" to setOf("松山"), "tw:city:east" to setOf("花蓮")), setOf("fukuoka-tower", "later-one"))
        assertEquals(north.merging(more), more.merging(north))
        assertEquals(RailPassportStore.encode(north.merging(more)), RailPassportStore.encode(more.merging(north)))
        assertEquals(north.merging(more), north.merging(more).merging(more))
        assertTrue(north.merging(more).holds(north))
        assertFalse(north.holds(more))
    }

    @Test
    fun unknownFutureVolumeRecordsRoundTripWithoutAffectingVol1Counts() {
        // Simulate a file written by a newer release containing Vol. 2 stamp & postcard IDs alongside Vol. 1.
        val futureJson = """{"progress":{"postcards":["taipei-101","vol2-landmark-alishan"],"stations":{"tw:city:east":["花蓮","臺東","玉里"],"vol2:hiking:alishan":["奮起湖","祝山"]}},"schemaVersion":1}"""
        write(futureJson)

        val loaded = store.load()
        assertEquals(LoadStatus.Loaded, loaded.status)
        assertEquals(setOf("奮起湖", "祝山"), loaded.progress.stations["vol2:hiking:alishan"])
        assertTrue("vol2-landmark-alishan" in loaded.progress.postcards)
        // Unknown future IDs do not inflate Vol. 1 counts.
        assertEquals(RailPassportCompletion(1, 15, 1, 49), RailPassportEngine.completion(loaded.progress, volume = 1))

        // Saving additional Vol. 1 progress preserves unknown Vol. 2 entries intact and only emits Vol. 1 events.
        val saved = store.save(tower)
        assertEquals(SaveStatus.Written, saved.status)
        assertEquals(listOf(RailPassportEvent.PostcardTaken("fukuoka-tower")), saved.events)
        assertEquals(setOf("奮起湖", "祝山"), saved.progress.stations["vol2:hiking:alishan"])
        assertTrue("vol2-landmark-alishan" in saved.progress.postcards)

        val reloaded = store.load()
        assertEquals(LoadStatus.Loaded, reloaded.status)
        assertEquals(saved.progress, reloaded.progress)
        assertEquals(RailPassportCompletion(1, 15, 2, 49), RailPassportEngine.completion(reloaded.progress, volume = 1))
    }
}
