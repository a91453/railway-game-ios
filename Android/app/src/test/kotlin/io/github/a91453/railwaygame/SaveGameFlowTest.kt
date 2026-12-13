package io.github.a91453.railwaygame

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

/**
 * Decision 1419: opening where the player left, saving when the app leaves
 * the screen, and what becomes of a save's paused lines' file, with a
 * [SaveBridge] that stands in for GameCore.
 */
class SaveGameFlowTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    /**
     * Worlds are numbers; a save is `world:<tag>` (or `nomap:<tag>` for one
     * with no place on the Earth), anything else is refused as GameCore
     * refuses a file that is not a save. A paused lines' file is
     * `lines-of:<save text>`: read into the world of that very save it holds
     * one line, into another it is [GameCoreNative.SUSPENDED_OTHER_SAVE],
     * and any other bytes are [GameCoreNative.SUSPENDED_UNREADABLE].
     */
    private class FakeBridge : SaveBridge {
        val worlds = HashMap<Long, String>()
        val freed = ArrayList<Long>()
        val imports = ArrayList<Pair<Long, String>>()
        val pausedLines = HashMap<Long, Int>()
        var cannotSave = false
        private var next = 100L

        fun open(text: String): Long {
            val world = next++
            worlds[world] = text
            return world
        }

        override fun load(save: ByteArray): Long {
            val text = save.toString(Charsets.UTF_8)
            if (!text.startsWith("world:") && !text.startsWith("nomap:")) {
                throw IllegalArgumentException("Not a save: unexpected character at offset 0")
            }
            return open(text)
        }

        override fun free(world: Long) {
            freed += world
            worlds.remove(world)
        }

        override fun hasMap(world: Long) = worlds.getValue(world).startsWith("world:")

        override fun suspendedImport(world: Long, sidecar: ByteArray): Int {
            val text = sidecar.toString(Charsets.UTF_8)
            imports += world to text
            return when {
                !text.startsWith("lines-of:") -> GameCoreNative.SUSPENDED_UNREADABLE
                text.removePrefix("lines-of:") != worlds[world] -> GameCoreNative.SUSPENDED_OTHER_SAVE
                else -> 1.also { pausedLines[world] = it }
            }
        }

        override fun saveWorld(world: Long): ByteArray? =
            if (cannotSave) null else worlds[world]?.toByteArray(Charsets.UTF_8)

        override fun suspendedExport(world: Long): ByteArray? =
            pausedLines[world]?.let { "lines-of:${worlds[world]}".toByteArray(Charsets.UTF_8) }
    }

    private val stats = SlotStats(dayNumber = 2, balanceCents = 150L, lineCount = 1, stationCount = 3, trainCount = 4)
    private val demo = { "world:demo".toByteArray(Charsets.UTF_8) }

    private fun store(
        repo: SaveSlotRepository,
        tag: String,
        autosave: Boolean = true,
        sidecar: String? = null,
    ) = repo.saveSlot(
        name = if (autosave) "Autosave" else "Slot $tag",
        isAutosave = autosave,
        bytes = "world:$tag".toByteArray(Charsets.UTF_8),
        dayNumber = 1,
        balanceCents = 0L,
        lineCount = 0,
        stationCount = 0,
        trainCount = 0,
        suspendedLines = sidecar?.toByteArray(Charsets.UTF_8),
    )

    private fun saveFile(root: File, id: String) = File(File(root, "saves"), "$id.railway.json")

    // MARK: Cold start

    @Test
    fun coldStart_withNoSave_opensTheBundledGame() {
        val bridge = FakeBridge()
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        val opened = openColdStart(repo, bridge, demo)
        assertNull(opened.slot)
        assertEquals("world:demo", bridge.worlds[opened.world])
        assertNull(opened.notice)
        assertTrue(opened.unreadable.isEmpty())

        // And with no repository at all (the launch asked for the bundled game).
        store(repo, "kept")
        val forced = openColdStart(null, bridge, demo)
        assertNull(forced.slot)
        assertEquals("world:demo", bridge.worlds[forced.world])
    }

    @Test
    fun coldStart_continuesTheLatestAutosave() {
        val bridge = FakeBridge()
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        store(repo, "day1")
        store(repo, "day2", sidecar = "lines-of:world:day2")
        val opened = openColdStart(repo, bridge, demo)
        assertEquals(SaveSlotRepository.AUTOSAVE_ID, opened.slot?.id)
        assertEquals("world:day2", bridge.worlds[opened.world])
        assertEquals(SuspendedRestore.RESTORED, opened.suspended)
        assertNull(opened.notice)
        assertTrue(bridge.freed.isEmpty())
    }

    @Test
    fun coldStart_fallsBackToTheAutosaveBefore_whenTheLatestIsDamaged() {
        val bridge = FakeBridge()
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        store(repo, "day1")
        store(repo, "day2")
        // Half of the latest reached the disk.
        saveFile(root, "autosave").writeBytes("worl".toByteArray())

        val opened = openColdStart(repo, bridge, demo)
        assertEquals(SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, opened.slot?.id)
        assertEquals("world:day1", bridge.worlds[opened.world])
        assertEquals(listOf("autosave"), opened.unreadable.map { it.id })
        assertEquals(SessionNotice.EARLIER_SAVE_OPENED, opened.notice)
    }

    @Test
    fun coldStart_skipsASaveGameCoreRefuses_andOneWithNoMap() {
        val bridge = FakeBridge()
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        val byHand = store(repo, "hand", autosave = false)
        // Whole on the disk (its seal names these very bytes), not a save GameCore reads.
        repo.saveSlot("Autosave", true, "{\"saveVersion\":999}".toByteArray(), 1, 0L, 0, 0, 0)
        repo.saveSlot("Autosave", true, "nomap:blank".toByteArray(), 1, 0L, 0, 0, 0)

        val opened = openColdStart(repo, bridge, demo)
        assertEquals(byHand.id, opened.slot?.id)
        assertEquals("world:hand", bridge.worlds[opened.world])
        assertEquals(listOf("autosave", "autosave_prev"), opened.unreadable.map { it.id })
        assertEquals(SessionNotice.EARLIER_SAVE_OPENED, opened.notice)
        // The world with no map was freed, not left behind.
        assertEquals(1, bridge.freed.size)
        assertEquals(setOf(opened.world), bridge.worlds.keys)
    }

    @Test
    fun coldStart_opensTheBundledGame_whenNoSaveReads() {
        val bridge = FakeBridge()
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        store(repo, "day1")
        store(repo, "day2")
        saveFile(root, "autosave").writeBytes(ByteArray(0))
        saveFile(root, "autosave_prev").writeBytes("x".toByteArray())

        val opened = openColdStart(repo, bridge, demo)
        assertNull(opened.slot)
        assertEquals("world:demo", bridge.worlds[opened.world])
        assertEquals(2, opened.unreadable.size)
        assertEquals(SessionNotice.SAVES_UNREADABLE, opened.notice)
    }

    @Test
    fun coldStart_passesOnWhatTheBundledGameThrows() {
        val bridge = FakeBridge()
        try {
            openColdStart(null, bridge) { "garbage".toByteArray() }
            fail("an unreadable bundled game opened")
        } catch (failure: IllegalArgumentException) {
            assertNotNull(failure.message)
        }
    }

    @Test
    fun coldStart_prefersASaveByHandWrittenAfterTheAutosave() {
        val bridge = FakeBridge()
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        store(repo, "left-yesterday")
        val byHand = store(repo, "saved-today", autosave = false)
        val opened = openColdStart(repo, bridge, demo)
        assertEquals(byHand.id, opened.slot?.id)
        assertNull(opened.notice)
    }

    // MARK: The paused lines' file

    @Test
    fun suspendedImportCodes_areNeverSwallowed() {
        assertEquals(SuspendedRestore.RESTORED, SuspendedRestore.ofImport(0))
        assertEquals(SuspendedRestore.RESTORED, SuspendedRestore.ofImport(3))
        assertEquals(SuspendedRestore.UNREADABLE, SuspendedRestore.ofImport(GameCoreNative.SUSPENDED_UNREADABLE))
        assertEquals(SuspendedRestore.OTHER_SAVE, SuspendedRestore.ofImport(GameCoreNative.SUSPENDED_OTHER_SAVE))
        assertEquals(-1, GameCoreNative.SUSPENDED_UNREADABLE)
        assertEquals(-2, GameCoreNative.SUSPENDED_OTHER_SAVE)
        // A status this build does not know is not taken for success.
        assertEquals(SuspendedRestore.UNREADABLE, SuspendedRestore.ofImport(-7))

        assertFalse(SuspendedRestore.NONE.isIncomplete)
        assertFalse(SuspendedRestore.RESTORED.isIncomplete)
        assertTrue(SuspendedRestore.UNREADABLE.isIncomplete)
        assertTrue(SuspendedRestore.OTHER_SAVE.isIncomplete)
        assertTrue(SuspendedRestore.FILE_DAMAGED.isIncomplete)
    }

    @Test
    fun openSlot_keepsTheSaveLoaded_whenGameCoreRefusesItsPausedLines() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)

        // -1: the file is not a paused lines' file.
        var bridge = FakeBridge()
        var slot = store(repo, "a", autosave = false, sidecar = "{\"format\":7}")
        var opened = openSlot(repo, slot, bridge)!!
        assertEquals(SuspendedRestore.UNREADABLE, opened.suspended)
        assertEquals("world:a", bridge.worlds[opened.world])
        assertTrue(bridge.freed.isEmpty())

        // -2: it was written beside another save.
        bridge = FakeBridge()
        slot = store(repo, "b", autosave = false, sidecar = "lines-of:world:other")
        opened = openSlot(repo, slot, bridge)!!
        assertEquals(SuspendedRestore.OTHER_SAVE, opened.suspended)
        assertEquals("world:b", bridge.worlds[opened.world])
        assertTrue(bridge.freed.isEmpty())
        assertNull(bridge.pausedLines[opened.world])

        // The file itself is gone from the disk: GameCore is not asked at all.
        bridge = FakeBridge()
        slot = store(repo, "c", autosave = false, sidecar = "lines-of:world:c")
        assertTrue(File(File(root, "saves"), "${slot.id}.suspended.json").delete())
        opened = openSlot(repo, slot, bridge)!!
        assertEquals(SuspendedRestore.FILE_DAMAGED, opened.suspended)
        assertEquals("world:c", bridge.worlds[opened.world])
        assertTrue(bridge.imports.isEmpty())

        // No paused line, and the right file.
        bridge = FakeBridge()
        slot = store(repo, "d", autosave = false)
        assertEquals(SuspendedRestore.NONE, openSlot(repo, slot, bridge)!!.suspended)
        slot = store(repo, "e", autosave = false, sidecar = "lines-of:world:e")
        opened = openSlot(repo, slot, bridge)!!
        assertEquals(SuspendedRestore.RESTORED, opened.suspended)
        assertEquals(1, bridge.pausedLines[opened.world])
    }

    @Test
    fun coldStart_tellsThePlayer_whenPausedLinesWereNotRestored() {
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        for ((sidecar, expected) in listOf(
            "not-a-lines-file" to SuspendedRestore.UNREADABLE,
            "lines-of:world:another" to SuspendedRestore.OTHER_SAVE,
        )) {
            val bridge = FakeBridge()
            store(repo, "game", sidecar = sidecar)
            val opened = openColdStart(repo, bridge, demo)
            assertEquals(SaveSlotRepository.AUTOSAVE_ID, opened.slot?.id)
            assertEquals("world:game", bridge.worlds[opened.world])
            assertEquals(expected, opened.suspended)
            assertEquals(SessionNotice.PAUSED_LINES_NOT_RESTORED, opened.notice)
        }
    }

    @Test
    fun openSlot_refusesWhatCannotBeShown() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        val bridge = FakeBridge()
        val garbage = repo.saveSlot("Slot", false, "garbage".toByteArray(), 1, 0L, 0, 0, 0)
        assertNull(openSlot(repo, garbage, bridge))
        val blank = repo.saveSlot("Slot", false, "nomap:blank".toByteArray(), 1, 0L, 0, 0, 0)
        assertNull(openSlot(repo, blank, bridge))
        assertEquals(1, bridge.freed.size)
        assertTrue(bridge.worlds.isEmpty())
        assertNull(openSlot(repo, blank.copy(id = "slot_missing"), bridge))
    }

    // MARK: Leaving the screen

    @Test
    fun leavingTheScreen_savesOnce_andColdStartReadsItBack() {
        val bridge = FakeBridge()
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        val world = bridge.open("world:day3")
        bridge.pausedLines[world] = 1
        val unsaved = UnsavedChanges()
        assertFalse(unsaved.pending)

        // Time passed, then the app left the screen (onStop).
        unsaved.mark()
        assertTrue(unsaved.pending)
        val leave = { unsaved.saveIfPending { writeSlot(repo, bridge, world, "Autosave", true, stats) != null } }
        assertEquals(AutosaveResult.SAVED, leave())
        assertFalse(unsaved.pending)
        val saved = repo.listSlots().single()
        assertEquals(SaveSlotRepository.AUTOSAVE_ID, saved.id)
        assertEquals(2, saved.dayNumber)
        assertEquals(150L, saved.balanceCents)

        // onDestroy right after, nothing new: no second copy pushes the earlier autosave out.
        assertEquals(AutosaveResult.NOTHING_TO_SAVE, leave())
        assertEquals(1, repo.listSlots().size)

        // The process is gone; the next launch continues from the autosave, paused lines and all.
        val nextLaunch = FakeBridge()
        val opened = openColdStart(repo, nextLaunch, demo)
        assertEquals(SaveSlotRepository.AUTOSAVE_ID, opened.slot?.id)
        assertEquals("world:day3", nextLaunch.worlds[opened.world])
        assertEquals(SuspendedRestore.RESTORED, opened.suspended)
        assertNull(opened.notice)
    }

    @Test
    fun leavingTwiceWithChanges_keepsTheAutosaveBefore() {
        val bridge = FakeBridge()
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        val unsaved = UnsavedChanges(initiallyUnsaved = true)
        val world = bridge.open("world:morning")
        assertEquals(AutosaveResult.SAVED, unsaved.saveIfPending { writeSlot(repo, bridge, world, "Autosave", true, stats) != null })
        bridge.worlds[world] = "world:evening"
        unsaved.mark()
        assertEquals(AutosaveResult.SAVED, unsaved.saveIfPending { writeSlot(repo, bridge, world, "Autosave", true, stats) != null })

        assertEquals("world:evening", repo.readSlotBytes(SaveSlotRepository.AUTOSAVE_ID)?.toString(Charsets.UTF_8))
        assertEquals("world:morning", repo.readSlotBytes(SaveSlotRepository.AUTOSAVE_PREVIOUS_ID)?.toString(Charsets.UTF_8))
    }

    @Test
    fun autosaveThatFails_staysPending_andKeepsTheOneThereWas() {
        val bridge = FakeBridge()
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        val world = bridge.open("world:good")
        val unsaved = UnsavedChanges(initiallyUnsaved = true)
        val leave = { unsaved.saveIfPending { writeSlot(repo, bridge, world, "Autosave", true, stats) != null } }
        assertEquals(AutosaveResult.SAVED, leave())

        bridge.worlds[world] = "world:later"
        unsaved.mark()
        bridge.cannotSave = true
        assertEquals(AutosaveResult.FAILED, leave())
        assertTrue(unsaved.pending)
        assertEquals("world:good", repo.readSlotBytes(SaveSlotRepository.AUTOSAVE_ID)?.toString(Charsets.UTF_8))
        assertNull(repo.readSlot(SaveSlotRepository.AUTOSAVE_PREVIOUS_ID))

        // The next try (the game closing) gets it.
        bridge.cannotSave = false
        assertEquals(AutosaveResult.SAVED, leave())
        assertEquals("world:later", repo.readSlotBytes(SaveSlotRepository.AUTOSAVE_ID)?.toString(Charsets.UTF_8))
    }

    @Test
    fun changeMadeWhileSaving_isSavedTheNextTime() {
        val unsaved = UnsavedChanges(initiallyUnsaved = true)
        assertEquals(AutosaveResult.SAVED, unsaved.saveIfPending { unsaved.mark(); true })
        assertTrue(unsaved.pending)
        assertEquals(AutosaveResult.SAVED, unsaved.saveIfPending { true })
        assertFalse(unsaved.pending)
        unsaved.mark()
        unsaved.markSaved()
        assertEquals(AutosaveResult.NOTHING_TO_SAVE, unsaved.saveIfPending { fail("nothing to save"); true })
    }

    @Test
    fun writeSlot_writesThePausedLinesOfThatVerySave() {
        val bridge = FakeBridge()
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        val world = bridge.open("world:w")
        bridge.pausedLines[world] = 1
        val slot = writeSlot(repo, bridge, world, "By hand", false, stats)!!
        val payload = repo.readSlot(slot.id)!!
        assertEquals("world:w", payload.save.toString(Charsets.UTF_8))
        assertEquals("lines-of:world:w", payload.suspendedLines?.toString(Charsets.UTF_8))
        assertFalse(payload.suspendedLinesDamaged)
    }
}
