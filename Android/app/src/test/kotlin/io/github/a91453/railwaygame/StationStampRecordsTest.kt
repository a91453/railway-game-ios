package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.StationPassportJournalStore.Notice
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** Decision 2507: the station stamps' file, and the stops counted out of GameCore's trip log. */
class StationStampRecordsTest {
    @get:Rule val folder = TemporaryFolder()

    private val file get() = File(folder.root, StationStampRecordsStore.FILE_NAME)
    private fun store() = StationStampRecordsStore(file)
    private fun stamp(key: String, at: Long = 10, region: StationPassportRegion = StationPassportRegion.TAIWAN, stops: Long = 0, people: Long = 0) =
        StationStampRecord(region, key, key, "Station", null, "tra_sched", StationPassportKind.ORDINARY, at, stops, people)
    private fun records(vararg stamps: StationStampRecord) = StationStampRecords(stamps.toList())

    @Test fun theFileIsWrittenWholeAndReadAgain() {
        assertEquals(StationStampRecordsStore.Opened(), store().open())
        assertFalse("nothing to keep, nothing written", file.exists())
        val kept = StationStampRecords(
            listOf(stamp("臺中", 5, stops = 3, people = 40), stamp("a", 9, StationPassportRegion.KANSAI).copy(english = null, japanese = "駅\"\n")),
            mapOf("fi-arctic-snowline" to StationMissionRecord(setOf("x", "y")), "uni-branch-dispatch" to StationMissionRecord(emptySet(), 7)),
        )
        assertEquals(StationStampRecordsStore.Opened(kept), store().open { kept })
        assertEquals(StationStampRecordsStore.Opened(kept), store().open())
        assertEquals("nothing left beside it", listOf(StationStampRecordsStore.FILE_NAME), folder.root.list().orEmpty().toList())
        assertTrue("\"schemaVersion\":1" in file.readText())
        // What is there already is not written again.
        assertTrue(file.setLastModified(1_000_000))
        store().open { records(stamp("臺中", 80)) }
        assertEquals(1_000_000, file.lastModified())
    }

    @Test fun twoWritersLoseNothing() {
        val a = StationStampRecords(listOf(stamp("a", 5, stops = 9), stamp("b", 6)), mapOf("m" to StationMissionRecord(setOf("x"), 50)))
        val b = StationStampRecords(listOf(stamp("a", 3, stops = 2, people = 8), stamp("c", 1)), mapOf("m" to StationMissionRecord(setOf("y"), 40)))
        val both = a.merging(b)
        assertEquals(both, b.merging(a))
        assertEquals(both, both.merging(a).merging(b))
        assertEquals(listOf("c", "a", "b"), both.stamps.map { it.key })
        assertEquals(stamp("a", 3, stops = 9, people = 8), both.stamps[1])
        assertEquals(mapOf("m" to StationMissionRecord(setOf("x", "y"), 40)), both.missions)
        // Two regions' stations of one name are two.
        assertEquals(2, records(stamp("坑口")).collecting(listOf(stamp("坑口", region = StationPassportRegion.HONG_KONG), stamp("坑口", 99))).stamps.size)
    }

    @Test fun countsAreAddedToTheStampsThereAreAndNeverOverflow() {
        val taiwan = StationPassportRegion.TAIWAN
        val counted = records(stamp("a", 1, stops = Long.MAX_VALUE - 1, people = 5), stamp("b", 2))
            .counting(mapOf((taiwan to "a") to (3L to 4L), (taiwan to "none") to (1L to 1L), (taiwan to "b") to (-5L to -5L)))
        assertEquals(records(stamp("a", 1, stops = Long.MAX_VALUE, people = 9), stamp("b", 2)), counted)
    }

    @Test fun aDamagedFileIsMovedAside() {
        val one = """{"key":"a","chinese":"a","system":"s","region":"taiwan","kind":0,"earnedAtEpochSec":1,"stops":0,"passengers":0}"""
        fun whole(stamps: String) = """{"missions":[],"schemaVersion":1,"stamps":[$stamps]}"""
        file.writeText(whole(one))
        assertNull(store().open().notice)
        for (damaged in listOf(
            "", "not json", "[]", "\u0000\u0000", """{"schemaVersion":0,"stamps":[],"missions":[]}""", """{"schemaVersion":1}""", whole(one).dropLast(3),
            whole("{}"), whole(one.replace("taiwan", "atlantis")), whole(one.replace("\"kind\":0", "\"kind\":9")), whole(one.replace("\"key\":\"a\"", "\"key\":\"\"")),
            whole(one.replace(":1,", ":1.5,")),
        )) {
            file.writeText(damaged)
            val opened = store().open { records(stamp("b")) }
            assertEquals(damaged, Notice.STARTED_AGAIN, opened.notice)
            assertEquals(damaged, store().damagedFile.readText())
            assertEquals(StationStampRecordsStore.Opened(records(stamp("b"))), store().open())
        }
    }

    @Test fun aNewerFileIsLeftAsItIs() {
        val text = """{"schemaVersion":2,"stamps":[{"ratio":0.5,"far":1e9}],"more":[1.5,null,true]}"""
        file.writeText(text)
        val opened = store().open { records(stamp("a")) }
        assertEquals(StationStampRecordsStore.Opened(records(stamp("a")), Notice.NEWER_VERSION), opened)
        assertEquals(text, file.readText())
        assertFalse(store().damagedFile.exists())
    }

    @Test fun whatCannotBeWrittenIsSaidAndLeavesNothingBeside() {
        val under = StationStampRecordsStore(File(folder.newFile("a-file"), StationStampRecordsStore.FILE_NAME))
        assertEquals(StationStampRecordsStore.Opened(records(stamp("a")), Notice.NOT_SAVED), under.open { records(stamp("a")) })
        // A folder that is not empty stands where the file goes: the new one was written beside it and cannot take its place.
        assertTrue(File(file, "in the way").mkdirs())
        assertTrue(runCatching { file.writeWhole("text") }.isFailure)
        assertFalse("no half-written file is left", File(file.path + ".tmp").exists())
        assertEquals(Notice.UNREADABLE, store().open().notice)
    }

    // The trip log

    private fun trip(train: Int, calls: String, line: Int = 1, more: String = "") = """{"train":$train,"line":$line,"from":1,"to":2,$more"calls":[$calls]}"""
    private fun save(vararg trips: String) = """{"version":131,"world":{"tripLog":[${trips.joinToString(",")}],"clock":{"now":1.5}}}""".encodeToByteArray()

    @Test fun aDaysStopsAreCountedOnce() {
        val day = 86_400
        val log = save(
            // It sets off again from where it ended: one stop at 3.
            trip(7, "[1,${day + 5},${day + 9}],[2,${day + 60},${day + 80}],[3,${day + 99}]"),
            trip(7, "[3,${day + 99},${day + 150}],[2,${day + 200}]"),
            // Another train there is another stop.
            trip(8, "[3,${day + 99},${day + 150}],[2,${2 * day}]"),
            // Empty, a goods line's, and the day before.
            trip(9, "[1,${day + 5}],[2,${day + 9}]", more = "\"deadhead\":true,"),
            trip(9, "[2,${day + 9}],[1,${day + 20}]"),
            trip(10, "[1,${day + 5}],[2,${day + 9}]", line = 4),
            trip(11, "[1,${day - 5}],[2,$day]"),
        )
        assertEquals(mapOf(1L to 2L, 2L to 4L, 3L to 2L), StationCallLog.stops(log, 1, setOf(4)))
        assertEquals("a train arriving at midnight is the new day's", mapOf(2L to 1L), StationCallLog.stops(log, 2, setOf(4)))
        assertEquals(emptyMap<Long, Long>(), StationCallLog.stops(log, 5))
        assertEquals("a game with no trips", emptyMap<Long, Long>(), StationCallLog.stops(save(), 1))
    }

    @Test fun whatIsNoSaveIsNotCounted() {
        assertNull(StationCallLog.stops(null, 1))
        assertNull(StationCallLog.stops(save(), -1))
        assertNull(StationCallLog.stops("{".encodeToByteArray(), 1))
        assertNull(StationCallLog.stops(save(trip(1, "[1,\"x\"]")), 0))
    }

    /** The numbers were counted apart from this code, by a script over the same file. */
    @Test fun aRealSavesStopsAreRead() {
        val save = StringsAndWiringTestSources.repositoryFile("SaveFixtures/v107-depot-ladder-ring.json").readBytes()
        val stops = StationCallLog.stops(save, 1)!!
        assertEquals(5_202L, stops.values.sum())
        assertEquals(listOf(151L, 292L, 292L, 293L, 293L, 292L, 292L, 294L), (1L..8L).map(stops::get))
        assertEquals(50L, StationCallLog.stops(save, 2)!!.values.sum())
        assertEquals("its only line carries goods", emptyMap<Long, Long>(), StationCallLog.stops(save, 1, setOf(1)))
    }
}
