package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Decision 1421: before a new game or another save takes the screen, a game
 * with unsaved changes asks first (save and go on, go on without saving, or
 * stay); a game with nothing of the player's to lose does not ask.
 */
class WorldSwitchGuardTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    @Test
    fun onlyUnsavedChangesOfThePlayersAsk() {
        assertEquals(WorldSwitchGuard.PROCEED, worldSwitchGuard(unsavedChanges = false, untouchedFreshGame = false))
        assertEquals(WorldSwitchGuard.PROCEED, worldSwitchGuard(unsavedChanges = false, untouchedFreshGame = true))
        assertEquals(WorldSwitchGuard.PROCEED, worldSwitchGuard(unsavedChanges = true, untouchedFreshGame = true))
        assertEquals(WorldSwitchGuard.CONFIRM, worldSwitchGuard(unsavedChanges = true, untouchedFreshGame = false))
    }

    @Test
    fun theBundledGame_untouched_isLeftWithoutAsking_untilThePlayerChangesIt() {
        val unsaved = UnsavedChanges()
        // A cold start with no save: the bundled game, not on the disk.
        unsaved.mark()
        unsaved.worldOpened(fresh = true)
        assertTrue(unsaved.pending)
        // Its clock runs.
        repeat(50) { unsaved.mark() }
        assertTrue(unsaved.isUntouchedFreshGame)
        assertEquals(WorldSwitchGuard.PROCEED, unsaved.switchGuard)

        // The player buys a line.
        unsaved.markPlayerChange()
        assertFalse(unsaved.isUntouchedFreshGame)
        assertEquals(WorldSwitchGuard.CONFIRM, unsaved.switchGuard)
    }

    @Test
    fun aNewGame_untouched_isLeftWithoutAsking_andOnceSavedByHandItIsThePlayers() {
        val unsaved = UnsavedChanges()
        unsaved.mark()
        unsaved.worldOpened(fresh = true)
        unsaved.mark()
        assertEquals(WorldSwitchGuard.PROCEED, unsaved.switchGuard)

        // Saved by hand: nothing unsaved now, and theirs from here on.
        unsaved.markSavedByPlayer()
        assertFalse(unsaved.pending)
        assertEquals(WorldSwitchGuard.PROCEED, unsaved.switchGuard)
        unsaved.mark()
        assertFalse(unsaved.isUntouchedFreshGame)
        assertEquals(WorldSwitchGuard.CONFIRM, unsaved.switchGuard)
    }

    @Test
    fun anAutosave_doesNotMakeAnUntouchedGameThePlayers() {
        val unsaved = UnsavedChanges()
        unsaved.mark()
        unsaved.worldOpened(fresh = true)
        // Leaving the screen saved it.
        assertEquals(AutosaveResult.SAVED, unsaved.saveIfPending { true })
        unsaved.mark()
        assertTrue(unsaved.isUntouchedFreshGame)
        assertEquals(WorldSwitchGuard.PROCEED, unsaved.switchGuard)
    }

    @Test
    fun aSaveReadBack_asksOnceItMovedOn_andNotBefore() {
        val unsaved = UnsavedChanges()
        // The save written last, read whole.
        unsaved.markSaved()
        unsaved.worldOpened(fresh = false)
        assertEquals(WorldSwitchGuard.PROCEED, unsaved.switchGuard)
        // Its clock ran: a day's takings are the player's too.
        unsaved.mark()
        assertEquals(WorldSwitchGuard.CONFIRM, unsaved.switchGuard)
        // Saved (by hand or on leaving): nothing to ask.
        unsaved.markSaved()
        assertEquals(WorldSwitchGuard.PROCEED, unsaved.switchGuard)
        unsaved.markPlayerChange()
        assertEquals(WorldSwitchGuard.CONFIRM, unsaved.switchGuard)
    }

    @Test
    fun aSaveJustLoaded_isOnTheDiskAsItIs_thoughTheAutosaveIsOfAnotherGame() {
        val unsaved = UnsavedChanges()
        unsaved.markSaved()
        // Loading a save by hand puts another world on the screen than the one last autosaved.
        unsaved.mark()
        unsaved.worldOpened(fresh = false)
        assertTrue("leaving the screen writes it to the autosave", unsaved.pending)
        assertTrue(unsaved.isSaveAsReadBack)
        assertEquals(WorldSwitchGuard.PROCEED, unsaved.switchGuard)
        // One tick later it is no longer the save as read.
        unsaved.mark()
        assertFalse(unsaved.isSaveAsReadBack)
        assertEquals(WorldSwitchGuard.CONFIRM, unsaved.switchGuard)
    }

    @Test
    fun aChangeAfterTheSwitch_belongsToTheNewWorld() {
        val unsaved = UnsavedChanges()
        unsaved.markSaved()
        unsaved.worldOpened(fresh = false)
        unsaved.markPlayerChange()
        assertEquals(WorldSwitchGuard.CONFIRM, unsaved.switchGuard)
        // The player went on without saving: a new game, theirs to leave again.
        unsaved.mark()
        unsaved.worldOpened(fresh = true)
        unsaved.mark()
        assertEquals(WorldSwitchGuard.PROCEED, unsaved.switchGuard)
    }

    // MARK: Save and continue

    @Test
    fun saveAndContinue_savesFirst_thenOpens_thenSwaps() {
        val steps = ArrayList<String>()
        val outcome = switchWorld(
            saveFirst = { steps += "save"; true },
            open = { steps += "open"; 42L },
            swap = { world -> steps += "swap $world" },
        )
        assertEquals(WorldSwitchOutcome.SWITCHED, outcome)
        assertEquals(listOf("save", "open", "swap 42"), steps)
    }

    @Test
    fun whenTheSaveFails_nothingIsOpened_andTheGameStays() {
        val steps = ArrayList<String>()
        val outcome = switchWorld(
            saveFirst = { steps += "save"; false },
            open = { steps += "open"; 42L },
            swap = { steps += "swap" },
        )
        assertEquals(WorldSwitchOutcome.SAVE_FAILED, outcome)
        assertEquals(listOf("save"), steps)
    }

    @Test
    fun whenTheOtherWorldDoesNotOpen_theGameStays() {
        val steps = ArrayList<String>()
        val outcome = switchWorld<Long>(
            saveFirst = { steps += "save"; true },
            open = { steps += "open"; null },
            swap = { steps += "swap" },
        )
        assertEquals(WorldSwitchOutcome.OPEN_FAILED, outcome)
        assertEquals(listOf("save", "open"), steps)
    }

    @Test
    fun withoutSaving_theOtherWorldIsOpenedAtOnce() {
        val steps = ArrayList<String>()
        val outcome = switchWorld(saveFirst = null, open = { steps += "open"; "world" }, swap = { steps += "swap $it" })
        assertEquals(WorldSwitchOutcome.SWITCHED, outcome)
        assertEquals(listOf("open", "swap world"), steps)
    }

    /** GameCore stood in for: a world is its text. */
    private class Bridge : SaveBridge {
        val worlds = HashMap<Long, String>()
        var cannotSave = false
        private var next = 1L

        fun open(text: String): Long = (next++).also { worlds[it] = text }
        override fun load(save: ByteArray): Long = open(save.toString(Charsets.UTF_8))
        override fun free(world: Long) {
            worlds.remove(world)
        }
        override fun hasMap(world: Long) = true
        override fun suspendedImport(world: Long, sidecar: ByteArray) = 0
        override fun saveWorld(world: Long): ByteArray? =
            if (cannotSave) null else worlds[world]?.toByteArray(Charsets.UTF_8)
        override fun suspendedExport(world: Long): ByteArray? = null
    }

    private val stats = SlotStats(dayNumber = 3, balanceCents = 0L, lineCount = 1, stationCount = 2, trainCount = 3)

    @Test
    fun theGameSavedBeforeSwitching_isASaveOfItsOwn_thatTheNewGamesAutosavesDoNotPushOut() {
        val bridge = Bridge()
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        val mine = bridge.open("world:mine")

        var onScreen = mine
        val outcome = switchWorld(
            saveFirst = { writeSlot(repo, bridge, onScreen, "Taipei Day 3", isAutosave = false, stats = stats) != null },
            open = { bridge.open("world:new") },
            swap = { world -> onScreen = world },
        )
        assertEquals(WorldSwitchOutcome.SWITCHED, outcome)
        assertEquals("world:new", bridge.worlds[onScreen])

        // The new game is autosaved three times: an autosave of "mine" would be gone after two.
        repeat(3) { round ->
            bridge.worlds[onScreen] = "world:new-$round"
            assertNotNull(writeSlot(repo, bridge, onScreen, "Autosave", isAutosave = true, stats = stats))
        }
        val kept = repo.listSlots().single { !it.isAutosave }
        assertEquals("Taipei Day 3", kept.name)
        assertEquals(3, kept.dayNumber)
        assertEquals("world:mine", repo.readSlot(kept.id)?.save?.toString(Charsets.UTF_8))
    }

    @Test
    fun whenTheGameCannotBeSaved_itStaysOnTheScreen_andNoSlotIsWritten() {
        val bridge = Bridge()
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        val mine = bridge.open("world:mine")
        bridge.cannotSave = true

        var onScreen = mine
        var opened = false
        val outcome = switchWorld(
            saveFirst = { writeSlot(repo, bridge, onScreen, "Taipei Day 3", isAutosave = false, stats = stats) != null },
            open = { opened = true; bridge.open("world:new") },
            swap = { world -> onScreen = world },
        )
        assertEquals(WorldSwitchOutcome.SAVE_FAILED, outcome)
        assertEquals(mine, onScreen)
        assertFalse(opened)
        assertTrue(repo.listSlots().isEmpty())
        assertNull(bridge.worlds.values.firstOrNull { it == "world:new" })
    }

    // MARK: The screen

    @Test
    fun everyWayToAnotherWorld_goesThroughTheQuestion() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("onLoadSaveSlot = { slot -> requestWorldSwitch(PendingWorldSwitch.LoadSave(slot)) }"))
        assertTrue(screen.contains("onStartFreshDemo = { label -> requestWorldSwitch(PendingWorldSwitch.FreshDemo(label)) }"))
        // Decision 2593 (AUD-08): legacy Taiwan entry delegates through the unified region picker & unsaved-changes question.
        assertTrue(screen.contains("startRegionNewGame(label, \"taiwan\", managementMode)"))
        assertFalse(screen.contains("PendingWorldSwitch.TaiwanNewGame"))
        assertFalse(screen.contains("session.startTaiwanNewGame("))
        // Decision 1741: the five launch maps go through the same question.
        assertTrue(screen.contains("PendingWorldSwitch.RegionNewGame(label, decision.regionId, managementMode, decision.claimedFreeMap, newGameOptions.options)"))
        // The session's three unified ways in are called from one place only, after the question.
        val ways = listOf("session.loadSaveSlot(", "session.startFreshDemo(", "session.startRegionNewGame(")
        for (call in ways) {
            assertEquals(call, 1, Regex(Regex.escape(call)).findAll(screen).count())
        }
        val perform = screen.substring(screen.indexOf("val performWorldSwitch"), screen.indexOf("val requestWorldSwitch"))
        for (call in ways) {
            assertTrue(perform.contains(call))
        }
        assertEquals(3, Regex("""saveFirstAs = saveFirstAs""").findAll(perform).count())

        val request = screen.substring(screen.indexOf("val requestWorldSwitch"), screen.indexOf("LaunchedEffect(isRunning)"))
        assertTrue(request.contains("if (session.needsConfirmBeforeSwitch())"))
        assertTrue(request.indexOf("pendingWorldSwitch = request") < request.indexOf("performWorldSwitch(request, null)"))
    }

    @Test
    fun theQuestionOffersThreeWaysOn_andLeavingItIsCancelling() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val start = screen.indexOf("private fun UnsavedChangesDialog(")
        assertTrue(start >= 0)
        val dialog = screen.substring(start, screen.indexOf("\n/**", start))
        assertTrue(dialog.contains("Dialog(onDismissRequest = onCancel)"))
        val buttons = listOf(
            "R.string.unsaved_switch_save_action" to "onClick = onSaveAndContinue",
            "R.string.unsaved_switch_discard_action" to "onClick = onSwitchWithoutSaving",
            "R.string.action_cancel" to "onClick = onCancel",
        )
        var from = 0
        for ((label, action) in buttons) {
            val at = dialog.indexOf(label, from)
            assertTrue("$label is missing or out of order", at >= 0)
            assertTrue("$label does not $action", dialog.indexOf(action, at) in at..at + 400)
            from = at
        }
        assertEquals(3, Regex("""AlongActionButton\(""").findAll(dialog).count())

        // Saving first writes a save of its own, named as the panel's own save is; cancelling only closes.
        val use = screen.substring(screen.indexOf("pendingWorldSwitch?.let { request ->"), screen.indexOf("private fun LoadFailedCard("))
        assertTrue(use.contains("performWorldSwitch(request, resources.getString(R.string.saves_default_slot_name_fmt, day))"))
        assertTrue(use.contains("onCancel = { pendingWorldSwitch = null }"))
        assertFalse(use.substringAfter("onCancel =").substringBefore("\n").contains("performWorldSwitch"))

        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue(session.contains("saveWorldToSlot(ctx, repo, slotName, isAutosave = false)"))
        assertEquals(2, Regex("""saveFirst = saveFirstAs\?\.takeIf \{ worldEpoch == leaving \}\?\.let \{ name -> \{ saveBeforeSwitch\(ctx, name\) \} \}""").findAll(session).count())
        assertTrue(session.contains("fun needsConfirmBeforeSwitch(): Boolean = unsaved.switchGuard == WorldSwitchGuard.CONFIRM"))
        // What the player does counts as theirs; a tick of the clock does not.
        assertEquals(13, Regex("""unsaved\.markPlayerChange\(\)""").findAll(session).count())
        // Decision 2214: a real line bought is one of them, once GameCore has taken it.
        val bought = session.substringAfter("internal fun acquireRealLines(").substringBefore("\n    }\n")
        assertTrue(bought.indexOf("?: return@enqueueForWorld") in 0 until bought.indexOf("goOnIn(ctx, bought.world)"))
        // Decisions 2441 and 2515: so are a station's shops and its expansion, once GameCore has done it.
        assertEquals(2, Regex("""if \(outcome\?\.isDone == true\) unsaved\.markPlayerChange\(\)""").findAll(session).count())
        // Decision 2464: and the first choice of how a line's trains look, which begins the game's record of them.
        assertTrue("trainAppearanceDesk.choose(id, line.id)?.madeRow == true) unsaved.markPlayerChange()" in session)
        // Decision 2455: and a run driven by hand, once GameCore has counted it; a refused one changes nothing.
        assertTrue(Regex("""answer is ManualDriveSettleAnswer\.Settled\) \{\s+unsaved\.markPlayerChange\(\)""").containsMatchIn(session))
        // Decision 2479: so are fares, day passes, and loans, only when GameCore applied the change.
        assertTrue(Regex("""if \(outcome\.mutated\) \{\s+unsaved\.markPlayerChange\(\)""").containsMatchIn(session))
        // Decision 2527: and the money rules, contracts and freight, only when GameCore did it.
        assertTrue(Regex("""if \(answer == ContractsFreightAnswer\.DONE\) \{\s+unsaved\.markPlayerChange\(\)""").containsMatchIn(session))
        // Decision 2314: so are a train's cars, once changed; both go on in the world they made.
        assertTrue("goOnIn(ctx, trainCarsDesk.press(ctx.world, scope, cars) ?: return@enqueueForWorld)" in session)
        assertTrue("unsaved.markPlayerChange()" in session.substringAfter("    private fun goOnIn(").substringBefore("\n    }\n"))
    }
}
