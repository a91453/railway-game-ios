package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException
import java.util.Properties

/**
 * Decision 1419: a slot's files are written as one sealed set, the autosave
 * keeps the one before it, and a write cut short or a damaged file falls back
 * to the last set that is whole.
 */
class SaveSlotDurabilityTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private class SimulatedCrash : RuntimeException("killed here")

    private fun bytes(text: String) = text.toByteArray(Charsets.UTF_8)

    private fun sidecar(tag: String) = bytes("{\"format\":1,\"lines\":[{\"line\":1}],\"save\":\"$tag\"}")

    private fun autosave(repo: SaveSlotRepository, tag: String, withSidecar: Boolean = true) =
        repo.saveSlot(
            name = "Autosave",
            isAutosave = true,
            bytes = bytes("world:$tag"),
            dayNumber = 1,
            balanceCents = 0L,
            lineCount = 1,
            stationCount = 2,
            trainCount = 3,
            suspendedLines = if (withSidecar) sidecar(tag) else null,
        )

    private fun manual(repo: SaveSlotRepository, tag: String) =
        repo.saveSlot(
            name = "Slot $tag",
            isAutosave = false,
            bytes = bytes("world:$tag"),
            dayNumber = 1,
            balanceCents = 0L,
            lineCount = 1,
            stationCount = 2,
            trainCount = 3,
        )

    private fun savesDir(root: File) = File(root, "saves")

    private fun text(payload: SaveSlotPayload?) = payload?.save?.toString(Charsets.UTF_8)

    private fun assertSet(repo: SaveSlotRepository, id: String, tag: String, withSidecar: Boolean = true) {
        val payload = repo.readSlot(id)
        assertEquals("$id's save", "world:$tag", text(payload))
        assertFalse("$id's paused lines' file is whole", payload!!.suspendedLinesDamaged)
        if (withSidecar) {
            assertArrayEquals("$id's paused lines' file", sidecar(tag), payload.suspendedLines)
        } else {
            assertNull(payload.suspendedLines)
        }
    }

    private fun assertNoTemporaryFiles(root: File) {
        val left = savesDir(root).list()!!.filter { it.endsWith(".tmp") }
        assertTrue("temporary files left: $left", left.isEmpty())
    }

    @Test
    fun autosave_keepsTheOneBeforeIt() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        val first = autosave(repo, "A")
        assertEquals(SaveSlotRepository.AUTOSAVE_ID, first.id)
        assertNull(repo.readSlot(SaveSlotRepository.AUTOSAVE_PREVIOUS_ID))

        autosave(repo, "B")
        assertSet(repo, SaveSlotRepository.AUTOSAVE_ID, "B")
        assertSet(repo, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "A")

        // A third pushes the first out; one without paused lines takes no stale file along.
        autosave(repo, "C", withSidecar = false)
        assertSet(repo, SaveSlotRepository.AUTOSAVE_ID, "C", withSidecar = false)
        assertSet(repo, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "B")
        autosave(repo, "D")
        assertSet(repo, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "C", withSidecar = false)

        val listed = repo.listSlots()
        assertEquals(listOf("autosave", "autosave_prev"), listed.map { it.id })
        assertTrue(listed.all { it.isAutosave })
        assertEquals(listOf(false, true), listed.map { it.isPreviousAutosave })
        assertNoTemporaryFiles(root)
    }

    @Test
    fun writeCutShortAtAnyStep_leavesTheOldSetOrTheNewOne_neverHalfOfEach() {
        val stepsBeforeTheSeal = listOf("stage-save", "stage-suspended")
        val stepsAfterTheSeal = listOf(
            "stage-seal",
            "keep-unseal", "keep-save", "keep-suspended", "keep-seal",
            "commit-save", "commit-suspended", "commit-seal",
        )
        for (cutAt in stepsBeforeTheSeal + stepsAfterTheSeal) {
            val root = tempDir.newFolder("files-$cutAt")
            val repo = SaveSlotRepository(root)
            autosave(repo, "A")
            autosave(repo, "B")
            val reached = ArrayList<String>()
            repo.afterStep = { step ->
                reached += step
                if (step == cutAt) throw SimulatedCrash()
            }
            try {
                autosave(repo, "C")
                fail("the write was not cut at $cutAt")
            } catch (_: SimulatedCrash) {
            }
            assertEquals(cutAt, reached.last())

            // The app starts again: construction touches no .tmp files; the first synchronized access settles them (decision 2593).
            val reopened = SaveSlotRepository(root)
            if (cutAt != "commit-seal") {
                val stagedBeforeAccess = savesDir(root).list().orEmpty().filter { it.endsWith(".tmp") }
                assertTrue("constructor must not touch .tmp before first access ($cutAt)", stagedBeforeAccess.isNotEmpty())
            }
            assertEquals("cut at $cutAt", SaveSlotRepository.AUTOSAVE_ID, reopened.coldStartCandidates().first().id)
            assertNoTemporaryFiles(root)
            if (cutAt in stepsBeforeTheSeal) {
                assertSet(reopened, SaveSlotRepository.AUTOSAVE_ID, "B")
                assertSet(reopened, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "A")
            } else {
                assertSet(reopened, SaveSlotRepository.AUTOSAVE_ID, "C")
                assertSet(reopened, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "B")
            }
            // And the next autosave goes through as any other.
            autosave(reopened, "D")
            assertSet(reopened, SaveSlotRepository.AUTOSAVE_ID, "D")
        }
    }

    @Test
    fun firstAutosaveCutShort_leavesNoSaveOrTheWholeOne() {
        for (cutAt in listOf("stage-save", "stage-seal", "commit-save", "commit-suspended")) {
            val root = tempDir.newFolder("first-$cutAt")
            val repo = SaveSlotRepository(root)
            repo.afterStep = { step -> if (step == cutAt) throw SimulatedCrash() }
            try {
                autosave(repo, "A")
                fail("the write was not cut at $cutAt")
            } catch (_: SimulatedCrash) {
            }
            val reopened = SaveSlotRepository(root)
            if (cutAt == "stage-save") {
                assertTrue(reopened.listSlots().isEmpty())
                assertNull(reopened.readSlot(SaveSlotRepository.AUTOSAVE_ID))
            } else {
                assertSet(reopened, SaveSlotRepository.AUTOSAVE_ID, "A")
            }
            assertNoTemporaryFiles(root)
        }
    }

    @Test
    fun halfWrittenOrDamagedSave_isNotRead_andThePreviousOneIs() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        autosave(repo, "A")
        autosave(repo, "B")
        val latest = File(savesDir(root), "autosave.railway.json")

        // Half the bytes reached the disk.
        latest.writeBytes(bytes("world:").copyOf(3))
        assertNull(repo.readSlot(SaveSlotRepository.AUTOSAVE_ID))
        assertNull(repo.readSlotBytes(SaveSlotRepository.AUTOSAVE_ID))
        assertSet(repo, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "A")

        // The right length, another byte.
        latest.writeBytes(bytes("world:X"))
        assertNull(repo.readSlot(SaveSlotRepository.AUTOSAVE_ID))

        // Nothing at all.
        latest.writeBytes(ByteArray(0))
        assertNull(repo.readSlot(SaveSlotRepository.AUTOSAVE_ID))
        assertSet(repo, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "A")
    }

    @Test
    fun halfASet_aNewSaveUnderAnOldSeal_isNotRead() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        autosave(repo, "A")
        autosave(repo, "B")
        // The save of a later write without its seal: the files are not one set.
        File(savesDir(root), "autosave.railway.json").writeBytes(bytes("world:C-longer"))
        assertNull(repo.readSlot(SaveSlotRepository.AUTOSAVE_ID))
        assertSet(repo, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "A")
    }

    @Test
    fun damagedPausedLinesFile_keepsTheSaveAndSaysSo() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        autosave(repo, "A")
        val sidecarFile = File(savesDir(root), "autosave.suspended.json")

        sidecarFile.writeBytes(sidecar("another-save"))
        var payload = repo.readSlot(SaveSlotRepository.AUTOSAVE_ID)!!
        assertEquals("world:A", text(payload))
        assertTrue(payload.suspendedLinesDamaged)
        assertNull(payload.suspendedLines)
        assertNull(repo.readSuspendedLines(SaveSlotRepository.AUTOSAVE_ID))

        assertTrue(sidecarFile.delete())
        payload = repo.readSlot(SaveSlotRepository.AUTOSAVE_ID)!!
        assertEquals("world:A", text(payload))
        assertTrue(payload.suspendedLinesDamaged)

        // A save written with no paused line does not take up a file lying there.
        autosave(repo, "B", withSidecar = false)
        sidecarFile.writeBytes(sidecar("stray"))
        payload = repo.readSlot(SaveSlotRepository.AUTOSAVE_ID)!!
        assertFalse(payload.suspendedLinesDamaged)
        assertNull(payload.suspendedLines)
    }

    @Test
    fun damagedAutosave_neverTakesThePlaceOfTheSoundOneBeforeIt() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        autosave(repo, "A")
        autosave(repo, "B")
        File(savesDir(root), "autosave.railway.json").writeBytes(bytes("wor"))

        autosave(repo, "C")
        assertSet(repo, SaveSlotRepository.AUTOSAVE_ID, "C")
        assertSet(repo, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "A")
        assertNoTemporaryFiles(root)
    }

    @Test
    fun diskThatRefusesTheWrite_leavesTheSetThereWas() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        autosave(repo, "A")
        autosave(repo, "B")
        // The temporary name is taken by a folder: the write fails as on a full disk.
        val blocked = File(savesDir(root), "autosave.railway.json.tmp")
        assertTrue(blocked.mkdir())
        try {
            autosave(repo, "C")
            fail("the write went through")
        } catch (_: IOException) {
        }
        assertSet(repo, SaveSlotRepository.AUTOSAVE_ID, "B")
        assertSet(repo, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "A")
        assertFalse(blocked.exists())
        autosave(repo, "D")
        assertSet(repo, SaveSlotRepository.AUTOSAVE_ID, "D")
        assertSet(repo, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "B")
    }

    @Test
    fun unsealedLeftovers_areThrownAwayWhenTheFolderOpens() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        autosave(repo, "A")
        val dir = savesDir(root)
        File(dir, "autosave.railway.json.tmp").writeBytes(bytes("world:half"))
        File(dir, "slot_9.meta.tmp").writeBytes(bytes("name=cut"))
        File(dir, "stray.tmp").writeBytes(bytes("?"))

        val reopened = SaveSlotRepository(root)
        assertTrue(
            "deferred recovery must leave .tmp untouched until first access",
            savesDir(root).list().orEmpty().any { it.endsWith(".tmp") },
        )
        assertEquals(listOf("autosave"), reopened.listSlots().map { it.id })
        assertNoTemporaryFiles(root)
        assertSet(reopened, SaveSlotRepository.AUTOSAVE_ID, "A")
    }

    @Test
    fun saveFromBeforeTheSeal_isReadAsItIs_andKeptWhenTheNextAutosaveComes() {
        val root = tempDir.newFolder("files")
        val dir = savesDir(root).apply { mkdirs() }
        File(dir, "autosave.railway.json").writeBytes(bytes("world:old"))
        File(dir, "autosave.suspended.json").writeBytes(sidecar("old"))
        File(dir, "autosave.meta").outputStream().use { out ->
            Properties().apply {
                setProperty("name", "Autosave")
                setProperty("isAutosave", "true")
                setProperty("savedAt", "1000")
                setProperty("dayNumber", "4")
            }.store(out, null)
        }
        // And a manual slot with no meta at all.
        File(dir, "slot_5.railway.json").writeBytes(bytes("world:bare"))

        val repo = SaveSlotRepository(root)
        assertSet(repo, SaveSlotRepository.AUTOSAVE_ID, "old")
        assertEquals("world:bare", text(repo.readSlot("slot_5")))
        val listed = repo.listSlots().associateBy { it.id }
        assertEquals(4, listed.getValue("autosave").dayNumber)
        assertEquals(0L, listed.getValue("autosave").writeOrder)
        // Before the count: the autosave first.
        assertEquals("autosave", repo.coldStartCandidates().first().id)

        autosave(repo, "new")
        assertSet(repo, SaveSlotRepository.AUTOSAVE_ID, "new")
        assertSet(repo, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, "old")
        assertEquals(4, repo.listSlots().first { it.isPreviousAutosave }.dayNumber)
    }

    @Test
    fun coldStartTriesTheSaveWrittenLastFirst_whateverTheClockSays() {
        val root = tempDir.newFolder("files")
        var now = 5_000_000L
        val repo = SaveSlotRepository(root) { now }
        autosave(repo, "A")
        now += 1000
        autosave(repo, "B")
        assertEquals(listOf("autosave", "autosave_prev"), repo.coldStartCandidates().map { it.id })

        // The clock was set back a day, then the player saved by hand.
        now -= 86_400_000L
        val byHand = manual(repo, "M")
        assertEquals(listOf(byHand.id, "autosave", "autosave_prev"), repo.coldStartCandidates().map { it.id })
        assertTrue(byHand.writeOrder > repo.listSlots().first { it.id == "autosave" }.writeOrder)

        // The next leave of the screen saves again and comes first again.
        autosave(repo, "C")
        assertEquals(listOf("autosave", byHand.id, "autosave_prev"), repo.coldStartCandidates().map { it.id })
        // The list the player sees keeps its own order: autosaves first.
        assertEquals(listOf("autosave", "autosave_prev", byHand.id), repo.listSlots().map { it.id })
    }

    @Test
    fun manualSlots_areSealedToo_andTwoInOneMillisecondDoNotCollide() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root) { 42L }
        val first = manual(repo, "one")
        val second = manual(repo, "two")
        assertTrue(first.id != second.id)
        assertEquals("world:one", text(repo.readSlot(first.id)))
        assertEquals("world:two", text(repo.readSlot(second.id)))

        File(savesDir(root), "${first.id}.railway.json").writeBytes(bytes("world:on"))
        assertNull(repo.readSlot(first.id))
        assertNotNull(repo.readSlot(second.id))

        assertTrue(repo.deleteSlot(second.id))
        assertNull(repo.readSlot(second.id))
        assertEquals(listOf(first.id), repo.listSlots().map { it.id })
    }

    // MARK: Decision 2609

    /** Takes no room on the disk: only its length is so large. */
    private fun stretch(file: File, length: Long) = java.io.RandomAccessFile(file, "rw").use { it.setLength(length) }

    @Test
    fun aFileLargerThanAnySave_isNotRead_andIsToldAsDamaged() {
        val root = tempDir.newFolder()
        val repo = SaveSlotRepository(root)
        val slot = manual(repo, "a").id
        val save = File(savesDir(root), "$slot.railway.json")
        // No seal to refuse it by: only its size does.
        assertTrue(File(savesDir(root), "$slot${SaveSlotRepository.META_EXT}").delete())
        assertEquals("world:a", text(repo.readSlot(slot)))
        assertEquals(64L * 1024 * 1024, SaveSlotRepository.MAX_SAVE_BYTES)
        for (length in listOf(SaveSlotRepository.MAX_SAVE_BYTES + 1, 1L shl 33)) {
            stretch(save, length)
            assertNull(repo.readSlot(slot))
            assertEquals(1, repo.inspectHealth(0L).damagedCount)
        }
        stretch(save, 0L)
        assertNull(repo.readSlot(slot))
        // The largest there may be is still read.
        stretch(save, SaveSlotRepository.MAX_SAVE_BYTES)
        assertEquals(SaveSlotRepository.MAX_SAVE_BYTES, repo.readSlot(slot)?.save?.size?.toLong())
        assertEquals(0, repo.inspectHealth(0L).damagedCount)
    }

    @Test
    fun aPausedLinesFileLargerThanAnySave_isLeftOut_andTheSaveIsRead() {
        val root = tempDir.newFolder()
        val repo = SaveSlotRepository(root)
        autosave(repo, "a")
        stretch(File(savesDir(root), "${SaveSlotRepository.AUTOSAVE_ID}${SaveSlotRepository.SUSPENDED_EXT}"), 1L shl 33)
        val payload = repo.readSlot(SaveSlotRepository.AUTOSAVE_ID)
        assertEquals("world:a", text(payload))
        assertNull(payload?.suspendedLines)
        assertEquals(true, payload?.suspendedLinesDamaged)
    }

    @Test
    fun theHealthCheck_waitsForAWrite_andThenFindsItWhole() {
        val root = tempDir.newFolder()
        val repo = SaveSlotRepository(root)
        autosave(repo, "a")
        val now = System.currentTimeMillis()
        assertEquals(SaveHealthAdvisor.inspect(savesDir(root), repo.listSlots(), now), repo.inspectHealth(now))

        val halfway = java.util.concurrent.CountDownLatch(1)
        val goOn = java.util.concurrent.CountDownLatch(1)
        repo.afterStep = {
            if (it == "stage-seal") {
                halfway.countDown()
                goOn.await(20, java.util.concurrent.TimeUnit.SECONDS)
            }
        }
        val writer = Thread { autosave(repo, "b") }.apply { start() }
        assertTrue(halfway.await(20, java.util.concurrent.TimeUnit.SECONDS))
        val told = java.util.concurrent.atomic.AtomicReference<SaveHealthReport>()
        val checker = Thread { told.set(repo.inspectHealth(now + 10 * SaveHealthAdvisor.STALE_TEMP_MILLIS)) }.apply { start() }
        checker.join(100)
        assertNull("not while a save is being written", told.get())
        goOn.countDown()
        writer.join(20_000)
        checker.join(20_000)
        assertEquals(SaveHealthGrade.HEALTHY, told.get()?.grade)
        assertEquals(0, told.get()?.orphanTempCount)
        assertEquals(2, told.get()?.totalSlots)
    }
}
