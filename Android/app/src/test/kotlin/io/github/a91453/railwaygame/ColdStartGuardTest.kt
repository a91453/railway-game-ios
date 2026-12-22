package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.Properties

/**
 * Decision 1421: a save the app died reading (or running, before it had run
 * a while) is passed by at the next cold start, so no save ends the app at
 * every start. A "process" here is a [SaveSlotRepository] of its own on the
 * same folder; a death is an [Error] thrown out of the read with the mark
 * left where it was.
 */
class ColdStartGuardTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    /** The process is gone: nothing catches it, nothing cleans up. */
    private class ProcessDied : Error("the process died here")

    /**
     * A save is `world:<tag>`. Reading one whose tag is in [deadly] kills the
     * process; a save that is not `world:` is refused as GameCore refuses it.
     */
    private class Bridge(private val root: File) : SaveBridge {
        val deadly = HashSet<String>()
        val worlds = HashMap<Long, String>()
        /** What the mark named each time a save was read. */
        val markedAtRead = ArrayList<String?>()
        var libraryMissing = false
        private var next = 1L

        override fun load(save: ByteArray): Long {
            val mark = File(File(root, "saves"), SaveSlotRepository.LAUNCH_MARK_NAME)
            markedAtRead += if (mark.isFile) {
                Properties().apply { mark.inputStream().use { load(it) } }.getProperty("loading.slot")
            } else {
                null
            }
            if (libraryMissing) throw UnsatisfiedLinkError("no GameCoreC")
            val text = save.toString(Charsets.UTF_8)
            if (!text.startsWith("world:")) throw IllegalArgumentException("Not a save")
            if (text.removePrefix("world:") in deadly) throw ProcessDied()
            return (next++).also { worlds[it] = text }
        }

        override fun free(world: Long) {
            worlds.remove(world)
        }

        override fun hasMap(world: Long) = true
        override fun suspendedImport(world: Long, sidecar: ByteArray) = 0
        override fun saveWorld(world: Long): ByteArray? = worlds[world]?.toByteArray(Charsets.UTF_8)
        override fun suspendedExport(world: Long): ByteArray? = null
    }

    private val demo = { "world:demo".toByteArray(Charsets.UTF_8) }

    private fun store(repo: SaveSlotRepository, tag: String, autosave: Boolean = true) = repo.saveSlot(
        name = if (autosave) "Autosave" else "Slot $tag",
        isAutosave = autosave,
        bytes = "world:$tag".toByteArray(Charsets.UTF_8),
        dayNumber = 1,
        balanceCents = 0L,
        lineCount = 0,
        stationCount = 0,
        trainCount = 0,
    )

    private fun mark(root: File) = File(File(root, "saves"), SaveSlotRepository.LAUNCH_MARK_NAME)

    /** One cold start in a process of its own: the world's text, or `null` when the process died. */
    private fun start(root: File, bridge: Bridge, stable: Boolean = true): ColdStart? {
        val repo = SaveSlotRepository(root)
        return try {
            openColdStart(repo, bridge, demo).also { if (stable) repo.markLaunchStable() }
        } catch (_: ProcessDied) {
            null
        }
    }

    @Test
    fun theSaveIsMarkedOnTheDisk_beforeItIsRead_andUnmarkedOnceTheGameRan() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        val repo = SaveSlotRepository(root)
        store(repo, "one")

        val opened = openColdStart(repo, bridge, demo)
        assertEquals("world:one", bridge.worlds[opened.world])
        // GameCore was handed the save with the mark already naming it.
        assertEquals(listOf<String?>("autosave"), bridge.markedAtRead)
        // The game is open but has not run yet: the mark is still there, under its own name only.
        assertTrue(mark(root).isFile)
        assertEquals("loading_slot.sentinel", SaveSlotRepository.LAUNCH_MARK_NAME)
        assertTrue(File(root, "saves").listFiles()!!.none { it.name.endsWith(".tmp") })
        assertTrue(opened.skipped.isEmpty())
        assertNull(opened.notice)
        assertEquals(1, repo.launchAttemptCount)

        repo.markLaunchStable()
        assertFalse(mark(root).exists())
    }

    @Test
    fun aSaveTheAppDiedReading_isPassedByAtTheNextStart_forTheAutosaveBeforeIt() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also {
            store(it, "good")
            store(it, "deadly")
        }
        bridge.deadly += "deadly"

        assertNull("the first start dies", start(root, bridge))
        assertTrue(mark(root).isFile)

        val repo = SaveSlotRepository(root)
        val second = openColdStart(repo, bridge, demo)
        assertEquals("world:good", bridge.worlds[second.world])
        assertEquals(SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, second.slot?.id)
        assertEquals(listOf(SaveSlotRepository.AUTOSAVE_ID), second.skipped.map { it.id })
        assertTrue(second.unreadable.isEmpty())
        assertEquals(SessionNotice.CRASHED_SAVE_SKIPPED, second.notice)
        // Something other than the save written last is on the screen: it is saved on leaving.
        assertFalse(second.isNewestSaveAsWritten)
        assertEquals(2, repo.launchAttemptCount)
        // The save passed by is not deleted: the player can still load it by hand.
        assertEquals("world:deadly", repo.readSlot(SaveSlotRepository.AUTOSAVE_ID)?.save?.toString(Charsets.UTF_8))
    }

    @Test
    fun aSaveThatEndsTheAppAfterItOpened_beforeTheGameRanAWhile_isPassedByToo() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also {
            store(it, "good")
            store(it, "dies-on-its-first-tick")
        }
        // It opens; the process dies before markLaunchStable.
        val first = start(root, bridge, stable = false)
        assertEquals("world:dies-on-its-first-tick", bridge.worlds[first!!.world])

        val second = start(root, bridge)!!
        assertEquals("world:good", bridge.worlds[second.world])
        assertEquals(SessionNotice.CRASHED_SAVE_SKIPPED, second.notice)
    }

    @Test
    fun whenEverySaveEndsTheApp_theBundledGameOpens_andNoStartLoopsForever() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also {
            store(it, "manual", autosave = false)
            store(it, "older")
            store(it, "newest")
        }
        bridge.deadly += listOf("manual", "older", "newest")

        // Each deadly save ends one start, no more; then the game opens.
        var deaths = 0
        var opened: ColdStart? = null
        for (attempt in 1..10) {
            opened = start(root, bridge, stable = false)
            if (opened != null) break
            deaths += 1
        }
        assertEquals(3, deaths)
        assertEquals("world:demo", bridge.worlds[opened!!.world])
        assertNull(opened.slot)
        assertEquals(3, opened.skipped.size)
        assertEquals(SessionNotice.CRASHED_SAVES_SKIPPED_BUNDLED_OPENED, opened.notice)
        // Newest first, as a cold start tries them.
        assertEquals(
            listOf(SaveSlotRepository.AUTOSAVE_ID, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID),
            opened.skipped.take(2).map { it.id },
        )
    }

    @Test
    fun onceTheGameRanAWhile_nothingIsPassedByAtTheNextStart() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also {
            store(it, "good")
            store(it, "deadly")
        }
        bridge.deadly += "deadly"
        assertNull(start(root, bridge))
        assertEquals("world:good", bridge.worlds[start(root, bridge)!!.world])
        assertFalse(mark(root).exists())

        // The fault is gone (say, an update of the game): the newest save opens again, unremarked.
        bridge.deadly.clear()
        val third = start(root, bridge)!!
        assertEquals("world:deadly", bridge.worlds[third.world])
        assertTrue(third.skipped.isEmpty())
        assertNull(third.notice)
        assertTrue(third.isNewestSaveAsWritten)
    }

    @Test
    fun aSlotSavedAgainSince_isNotTheSaveTheAppDiedReading_whichIsKnownWhereverItMoved() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also { store(it, "deadly") }
        bridge.deadly += "deadly"
        assertNull(start(root, bridge))

        // The same slot, written anew before the next start: the deadly one is the autosave before it now.
        SaveSlotRepository(root).also { store(it, "fresh") }
        val repo = SaveSlotRepository(root)
        val suspects = repo.beginColdStart()
        val slots = repo.coldStartCandidates().associateBy { it.id }
        assertFalse(LaunchTarget.of(slots.getValue(SaveSlotRepository.AUTOSAVE_ID)) in suspects)
        assertTrue(LaunchTarget.of(slots.getValue(SaveSlotRepository.AUTOSAVE_PREVIOUS_ID)) in suspects)

        // The new autosave dies as well: the start after passes both by, down to the bundled game.
        bridge.deadly += "fresh"
        assertNull(start(root, bridge))
        val opened = start(root, bridge)!!
        assertEquals("world:demo", bridge.worlds[opened.world])
        assertEquals(
            listOf(SaveSlotRepository.AUTOSAVE_ID, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID),
            opened.skipped.map { it.id },
        )
    }

    @Test
    fun aSaveIsKnownByWhenItWasWritten_andOneFromBeforeTheCountByItsSlot() {
        assertEquals(LaunchTarget("autosave", 7L, 100L), LaunchTarget("autosave_prev", 7L, 100L))
        assertFalse(LaunchTarget("autosave", 7L, 100L) == LaunchTarget("autosave", 8L, 100L))
        assertFalse(LaunchTarget("autosave", 7L, 100L) == LaunchTarget("autosave", 7L, 101L))
        // Before decision 1419 every save counts 0: the slot tells them apart.
        assertEquals(LaunchTarget("slot_1", 0L, 100L), LaunchTarget("slot_1", 0L, 100L))
        assertFalse(LaunchTarget("slot_1", 0L, 100L) == LaunchTarget("slot_2", 0L, 100L))
        // No save is the bundled game, not even an empty one.
        assertFalse(LaunchTarget.BUNDLED_GAME == LaunchTarget("slot_1", 0L, 0L))
        assertTrue(LaunchTarget.BUNDLED_GAME.isBundledGame)
        assertEquals(
            LaunchTarget("autosave", 7L, 100L).hashCode(),
            LaunchTarget("autosave_prev", 7L, 100L).hashCode(),
        )
    }

    @Test
    fun aSaveGameCoreRefuses_isUnreadable_notASuspect() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        val writer = SaveSlotRepository(root)
        store(writer, "good")
        writer.saveSlot("Autosave", true, "not a save".toByteArray(), 1, 0L, 0, 0, 0)

        repeat(2) {
            val opened = start(root, bridge, stable = false)!!
            assertEquals("world:good", bridge.worlds[opened.world])
            // Refused each time, said as "could not be read", never as "the game closed".
            assertEquals(listOf(SaveSlotRepository.AUTOSAVE_ID), opened.unreadable.map { it.id })
            assertEquals(SessionNotice.EARLIER_SAVE_OPENED, opened.notice)
            // The mark names the save that did open (the app has not run a while yet).
            assertEquals(SaveSlotRepository.AUTOSAVE_PREVIOUS_ID, bridge.markedAtRead.last())
            SaveSlotRepository(root).markLaunchStable()
        }
    }

    @Test
    fun whenTheGameCannotBeOpenedAtAll_theAppLives_andNoSaveBecomesASuspect() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also { store(it, "mine") }

        // GameCore's library does not load: the page that says so is shown, the app is alive.
        bridge.libraryMissing = true
        try {
            openColdStart(SaveSlotRepository(root), bridge, demo)
            fail("the library is missing")
        } catch (_: LinkageError) {
        }
        assertFalse("a mark was left for a start that did not die", mark(root).exists())

        // The bundled game itself unreadable (no save to try first).
        val bare = tempDir.newFolder("bare")
        try {
            openColdStart(SaveSlotRepository(bare), Bridge(bare)) { "garbage".toByteArray() }
            fail("the bundled game is not a save")
        } catch (_: IllegalArgumentException) {
        }
        assertFalse(mark(bare).exists())

        // The library is back: the player's own save opens, nothing passed by.
        bridge.libraryMissing = false
        val opened = start(root, bridge)!!
        assertEquals("world:mine", bridge.worlds[opened.world])
        assertTrue(opened.skipped.isEmpty())
    }

    @Test
    fun whenTheBundledGameDiedToo_theSavesWereNotTheCause_andAreTriedAgain() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also { store(it, "mine") }
        // Whatever is opened, the app dies (a fault of the device, not of a save).
        bridge.deadly += listOf("mine", "demo")
        assertNull(start(root, bridge))
        assertNull("the bundled game dies as well", start(root, bridge))
        assertEquals(listOf<String?>("autosave", ""), bridge.markedAtRead)

        // The fault passes: the player's save is tried again, not left behind for the bundled game.
        bridge.deadly.clear()
        val repo = SaveSlotRepository(root)
        val opened = openColdStart(repo, bridge, demo)
        assertEquals("world:mine", bridge.worlds[opened.world])
        assertTrue(opened.skipped.isEmpty())
        assertNull(opened.notice)
        assertEquals(3, repo.launchAttemptCount)
    }

    @Test
    fun aLookAtTheBundledGame_leavesNoMark_andReadsNone() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also { store(it, "deadly") }
        bridge.deadly += "deadly"
        assertNull(start(root, bridge))
        val before = mark(root).readBytes()

        // `--ez demo true`: no repository is handed to the cold start.
        val opened = openColdStart(null, bridge, demo)
        assertEquals("world:demo", bridge.worlds[opened.world])
        assertTrue(opened.skipped.isEmpty())
        assertTrue(before.contentEquals(mark(root).readBytes()))
    }

    /** What the launch after a native crash finds when [backend] was being tried. */
    private fun startupAfterCrashOn(backend: GraphicsBackend3D, reason: Int = RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE) =
        VulkanFallbackPolicy.resolveStartup(
            store = InMemoryGraphicsBackendPreferenceStore(startupProbe = GraphicsStartupProbe(backend, pid = 7)),
            exitSummary = ProcessExitSummary.analyze(listOf(ProcessExitRecord(reasonCode = reason, pid = 7))),
        )

    @Test
    fun whenThe3DBackendDied_theNewestSaveOpensAgain_notTheAutosaveBeforeIt() {
        for (backend in GraphicsBackend3D.entries) {
            val root = tempDir.newFolder("files-${backend.storageKey}")
            val bridge = Bridge(root)
            SaveSlotRepository(root).also {
                store(it, "older")
                store(it, "newest")
            }
            // The save opened, the 3D view started on it and died within 5 seconds: both marks stay.
            start(root, bridge, stable = false)
            assertTrue(mark(root).isFile)

            val repo = SaveSlotRepository(root)
            clearSaveSuspicionAfter3DCrash(repo, startupAfterCrashOn(backend))
            assertFalse(mark(root).exists())
            val opened = openColdStart(repo, bridge, demo)
            assertEquals("world:newest", bridge.worlds[opened.world])
            assertEquals(SaveSlotRepository.AUTOSAVE_ID, opened.slot?.id)
            assertTrue(opened.skipped.isEmpty())
            assertNull(opened.notice)
            assertTrue(opened.isNewestSaveAsWritten)
        }
    }

    @Test
    fun whenThe3DBackendDied_aSaveAlreadyKnownToEndTheApp_isStillPassedBy() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also {
            store(it, "good")
            store(it, "deadly")
        }
        bridge.deadly += "deadly"
        // The newest save ends the app; the next start opens the one before it, and 3D dies there.
        assertNull(start(root, bridge))
        assertEquals("world:good", bridge.worlds[start(root, bridge, stable = false)!!.world])

        val repo = SaveSlotRepository(root)
        clearSaveSuspicionAfter3DCrash(repo, startupAfterCrashOn(GraphicsBackend3D.VULKAN))
        val opened = openColdStart(repo, bridge, demo)
        assertEquals("world:good", bridge.worlds[opened.world])
        assertEquals(listOf(SaveSlotRepository.AUTOSAVE_ID), opened.skipped.map { it.id })
        assertEquals(3, repo.launchAttemptCount)
    }

    @Test
    fun whenThe3DBackendWasNotTheCause_theSaveStaysASuspect() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also {
            store(it, "good")
            store(it, "deadly")
        }
        bridge.deadly += "deadly"
        assertNull(start(root, bridge))

        // The app died reading: no 3D view, so no probe. And a probe whose process ended otherwise.
        val noProbe = VulkanFallbackPolicy.resolveStartup(
            store = InMemoryGraphicsBackendPreferenceStore(),
            exitSummary = ProcessExitSummary.analyze(
                listOf(ProcessExitRecord(reasonCode = RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE, pid = 7)),
            ),
        )
        val javaCrash = startupAfterCrashOn(GraphicsBackend3D.VULKAN, RuntimeMemoryThermalGuard.EXIT_REASON_CRASH)
        val repo = SaveSlotRepository(root)
        for (startup in listOf(noProbe, javaCrash)) {
            clearSaveSuspicionAfter3DCrash(repo, startup)
            assertTrue(mark(root).isFile)
        }
        val opened = openColdStart(repo, bridge, demo)
        assertEquals("world:good", bridge.worlds[opened.world])
        assertEquals(SessionNotice.CRASHED_SAVE_SKIPPED, opened.notice)
    }

    @Test
    fun clearingTheInterruptedRead_withNoMark_writesNone() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        store(repo, "mine")
        repo.clearInterruptedLoading()
        assertFalse(mark(root).exists())
    }

    @Test
    fun theMarkIsNoSave_andSavingLeavesItAlone() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        val repo = SaveSlotRepository(root)
        store(repo, "one")
        openColdStart(repo, bridge, demo)
        assertTrue(mark(root).isFile)

        // Saves written while the mark is there (the game runs, not yet "a while").
        store(repo, "two")
        store(repo, "three", autosave = false)
        repo.recoverInterruptedWrites()
        assertTrue(mark(root).isFile)
        assertEquals(3, repo.listSlots().size)
        assertTrue(repo.listSlots().none { it.id.contains("sentinel") })
        // A new process opening the folder does not sweep it away either.
        SaveSlotRepository(root)
        assertTrue(mark(root).isFile)
    }

    @Test
    fun aMarkThatCannotBeUnderstood_passesNothingBy_andNamesNoPath() {
        val root = tempDir.newFolder("files")
        val bridge = Bridge(root)
        SaveSlotRepository(root).also { store(it, "mine") }

        mark(root).writeBytes(byteArrayOf(0, 1, 2, 3, 0x5c, 0x75, 0x7a))
        assertEquals("world:mine", bridge.worlds[start(root, bridge)!!.world])

        // A slot name that is a path is not a slot.
        mark(root).writeText("attempts=1\nloading.slot=../autosave\nloading.writeOrder=1\nloading.bytes=10\n")
        assertTrue(SaveSlotRepository(root).beginColdStart().isEmpty())

        // Numbers that are not numbers: a target no save matches.
        mark(root).writeText("attempts=x\nloading.slot=autosave\nloading.writeOrder=?\nloading.bytes=?\nsuspects=-4\n")
        val repo = SaveSlotRepository(root)
        assertEquals(setOf(LaunchTarget("autosave", 0L, 0L)), repo.beginColdStart())
        assertEquals(2, repo.launchAttemptCount)
        val opened = start(root, bridge)!!
        assertEquals("world:mine", bridge.worlds[opened.world])
        assertTrue(opened.skipped.isEmpty())
    }

    @Test
    fun theNoticeSaysTheGameClosed_beforeItSaysASaveWasUnreadable() {
        val slot = SaveSlotSummary("autosave", "Autosave", true, 0L, 1, 0L, 0, 0, 0, 10L)
        val other = slot.copy(id = "slot_1", isAutosave = false)
        fun notice(opened: SaveSlotSummary?, unreadable: List<SaveSlotSummary>, skipped: List<SaveSlotSummary>) =
            ColdStart(1L, opened, SuspendedRestore.NONE, unreadable, skipped).notice
        assertEquals(SessionNotice.CRASHED_SAVE_SKIPPED, notice(other, listOf(slot), listOf(slot)))
        assertEquals(SessionNotice.CRASHED_SAVES_SKIPPED_BUNDLED_OPENED, notice(null, listOf(other), listOf(slot)))
        assertEquals(SessionNotice.EARLIER_SAVE_OPENED, notice(other, listOf(slot), emptyList()))
        assertEquals(SessionNotice.SAVES_UNREADABLE, notice(null, listOf(slot), emptyList()))
        assertNull(notice(slot, emptyList(), emptyList()))
        assertTrue(ColdStart(1L, slot, SuspendedRestore.NONE, emptyList()).isNewestSaveAsWritten)
        assertFalse(ColdStart(1L, null, SuspendedRestore.NONE, emptyList()).isNewestSaveAsWritten)
        assertFalse(ColdStart(1L, other, SuspendedRestore.NONE, emptyList(), listOf(slot)).isNewestSaveAsWritten)
    }

    @Test
    fun theGameSaysItRan_afterItsFirstFrameAndWhenThePlayerLeaves_onTheThreadThatRunsTheWorld() {
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        val stable = session.substring(session.indexOf("fun markLaunchStable()"), session.indexOf("fun setSpeed("))
        // Only while a world runs, and through the GameCore thread's own queue.
        assertTrue(stable.contains("_state.value !is SessionState.Running"))
        assertTrue(stable.contains("enqueueCommand { _ -> guard.markLaunchStable() }"))
        // A loop ended by an error keeps its mark; one closed in order does not.
        assertTrue(session.contains("if (closedInOrder) launchGuard?.markLaunchStable()"))
        assertTrue(session.contains("private val launchGuard: SaveSlotRepository? get() = saveRepository.takeIf { continueSavedGame }"))

        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val effect = screen.substring(screen.indexOf("LaunchedEffect(isRunning)"), screen.indexOf("val togglePanel"))
        assertTrue(effect.indexOf("session.frame.first { it != null }") < effect.indexOf("delay(LAUNCH_STABLE_MILLIS)"))
        assertTrue(effect.indexOf("delay(LAUNCH_STABLE_MILLIS)") < effect.indexOf("session.markLaunchStable()"))
        assertTrue(screen.contains("private const val LAUNCH_STABLE_MILLIS = 5_000L"))

        val activity = StringsAndWiringTestSources.source("MainActivity.kt")
        val stop = activity.substring(activity.indexOf("override fun onStop()"), activity.indexOf("override fun onDestroy()"))
        assertTrue(stop.indexOf("session.autosaveIfChanged") < stop.indexOf("session.markLaunchStable()"))
        assertTrue(stop.indexOf("session.markLaunchStable()") < stop.indexOf("super.onStop()"))
    }
}
