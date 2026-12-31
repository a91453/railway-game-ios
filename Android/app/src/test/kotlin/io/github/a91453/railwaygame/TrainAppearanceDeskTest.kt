package io.github.a91453.railwaygame

import android.content.SharedPreferences
import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.LineAcquisitionEngine.LineAcquisition
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.lang.reflect.Proxy
import io.github.a91453.railwaygame.GameWorldOperationsEngine as Ops

/** Decision 2464: what the line page offers, what a choice does, and which game's record it is kept in. */
class TrainAppearanceDeskTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private class Bridge : SaveBridge {
        val worlds = mutableMapOf<Long, ByteArray>()
        var saves = 0
        override fun load(save: ByteArray): Long = error("not asked")
        override fun free(world: Long) = Unit
        override fun hasMap(world: Long) = true
        override fun suspendedImport(world: Long, sidecar: ByteArray) = 0
        override fun saveWorld(world: Long): ByteArray? = worlds[world].also { saves++ }
        override fun suspendedExport(world: Long): ByteArray? = null
    }

    private fun <T> done(outcome: GameErrorOutcome<T>): T = when (outcome) {
        is GameErrorOutcome.Done -> outcome.value
        is GameErrorOutcome.Refused -> error(outcome.error.toString())
    }

    /**
     * Five lines, by id: the player's own, a freight line, the bought forest railway, the bought
     * Pingxi Line, and one of the player's with no train.
     */
    private fun world(): GameWorld {
        val world = GameWorld(CatalogWorldBounds(400_000, 400_000), GameEconomy(Money(100_000_000_000)))
        val stops = listOf(10_000L, 30_000L).map { done(Ops.buildStation(world, "S$it", CatalogPlanPoint(it, 10_000L))).id }
        val types = listOf(TrainType.EMU800, TrainType.EMU800, TrainType.ALISHAN, TrainType.DR1000, null)
        for ((place, type) in types.withIndex()) {
            val line = done(Ops.createLine(world, "Line $place", stops))
            if (type != null) {
                val train = done(Ops.purchaseTrain(world, "T$place", type))
                world.lines[place] = world.lines[place].copy(trains = listOf(train.id), isFreight = place == 1)
            }
            assertEquals(place + 1L, line.id.rawValue)
        }
        world.acquisitions += LineAcquisition.railway("afr:AFR_ALISHAN", FOREST, 0, Money(0))
        world.acquisitions += LineAcquisition.railway("tra:PINGXI", PINGXI, 0, Money(0))
        return world
    }

    private fun save(world: GameWorld): ByteArray =
        SavedGameEngine.encodeToString(SavedGameEngine.SavedGame(world)) { GameWorldCodableEngine.encodeToJson(it) }.encodeToByteArray()

    private fun line(index: Int, id: Long, trains: Int = 1, freight: Boolean = false) = LineSummary(
        index = index, id = id, name = "Line $id", code = "", colorRgb = -1, isRing = false, isFreight = freight, isHighSpeed = false,
        hasRuns = false, isOpenNow = true, stopCount = 2, assignedTrains = trains, activeTrains = trains, lateTrains = 0,
        maxLatenessSeconds = 0, headwayMinutes = 10, currentRiders = 0, waitingAlongLine = 0, todayBoardings = 0,
        todayRevenueCents = 0, todayCostCents = 0, yesterdayBoardings = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0,
        recordedPunctualityPermille = -1, runCount = 0, serviceLevel = ServiceLevelKind.PEAK,
    )

    private val lines = listOf(line(0, OWN), line(1, FREIGHT, freight = true), line(2, FOREST), line(3, PINGXI), line(4, EMPTY, trains = 0))

    private val everything = TrainAppearanceAccess(TrainAppearanceEntitlementContext.allRegionsUnlocked(null))

    /** One device: the desks opened on it share [store], and a world is [facts] whatever its number. */
    private inner class Device(val store: TrainAppearancePreferenceStore = InMemoryTrainAppearancePreferenceStore()) {
        val bridge = Bridge().apply { worlds[1] = save(world()) }
        private var rows = 0

        fun desk(gameRow: String? = null) = TrainAppearanceDesk(bridge, store, { it() }, { it() }, { "game_${++rows}" }).apply {
            opened(gameRow)
            setAccess(everything)
        }

        /** A desk with a line page open. */
        fun watching(gameRow: String? = null) = desk(gameRow).apply {
            lines(1, lines, "taiwan")
            watch(1, true)
        }
    }

    private fun TrainAppearanceDesk.wears() = state.value.setKeysByLineIndex

    // MARK: What is offered

    @Test
    fun theWorldIsReadFromTheSaveGameCoreWrites() {
        val read = requireNotNull(TrainAppearanceFacts.read(save(world())))
        assertEquals(TrainAppearanceFacts.of(world()), read)
        assertEquals(setOf("afr:AFR_ALISHAN", "tra:PINGXI"), read.acquiredRealLineIDs)
        assertEquals(setOf(OWN, FREIGHT, FOREST, PINGXI, EMPTY), read.targets.keys)
        assertEquals(listOf(OWN, FREIGHT, EMPTY), read.targets.values.filter { it.isCustomLine }.map { it.lineID })
        assertEquals(listOf(FREIGHT), read.targets.values.filter { it.isFreightLine }.map { it.lineID })
        assertEquals("ALISHAN", read.targets.getValue(FOREST).trainTypeCode)
        assertEquals(TrainAppearanceTrainClass.RAILWAY, read.targets.getValue(OWN).trainClass)
        assertEquals(TrainAppearanceTrainClass.STANDARD_CAR, read.targets.getValue(EMPTY).trainClass)

        assertNull(TrainAppearanceFacts.read("not a save".encodeToByteArray()))
        assertNull(TrainAppearanceFacts.read(ByteArray(0)))
    }

    @Test
    fun onlyTheLinesWithAChoiceOfferOne() {
        val state = Device().watching().state.value
        assertEquals(listOf(OWN, FOREST, EMPTY), listOf(OWN, FREIGHT, FOREST, PINGXI, EMPTY).filter(state::offers))
        // One not of this world, or before any was read.
        assertFalse(state.offers(99))
        assertFalse(TrainAppearanceDesk.State().offers(OWN))
        assertNull(TrainAppearanceDesk.State().menu(OWN))
        assertNull(TrainAppearanceDesk.State().appearance(OWN))
    }

    @Test
    fun theForestRailway_changesBetweenItsTwoTrains() {
        val desk = Device().watching()
        val menu = requireNotNull(desk.state.value.menu(FOREST))
        assertEquals(setOf(CLASSIC, EVI), menu.availableOptions.map { it.id }.toSet())
        assertEquals("no other is listed", setOf(CLASSIC, EVI), menu.regionGroups.flatMap { it.entries }.map { it.id }.toSet())
        assertTrue(menu.activeResolution.usesSystemDefault)

        assertTrue(desk.verdict(EVI, FOREST).isAllowed)
        assertEquals(mapOf(2 to "alishanEvi"), desk.wears())
        assertEquals(EVI, desk.state.value.appearance(FOREST)?.effectiveOption?.id)
        assertEquals(listOf(EVI), desk.state.value.menu(FOREST)?.allOptions?.filter { it.isSelected }?.map { it.id })

        assertTrue(desk.verdict(CLASSIC, FOREST).isAllowed)
        assertEquals(mapOf(2 to "ALISHAN"), desk.wears())
        desk.restoreDefault(FOREST)
        assertTrue(desk.wears().isEmpty())
        assertTrue(desk.state.value.preferences.isEmpty)
    }

    @Test
    fun anOrdinaryLine_wearsWhatSuitsIt_andGoesBackToItsOwn() {
        val desk = Device().watching()
        val menu = requireNotNull(desk.state.value.menu(OWN))
        val own = menu.availableOptions.map { it.id }
        assertTrue(DR1000 in own)
        assertFalse("a mountain train on an ordinary railway", EVI in own || CLASSIC in own)
        assertEquals("this map's region first", IapRegion.TAIWAN, menu.regionGroups.first().region)
        // The Pingxi Line was bought: its look is one the tip speaks of.
        assertTrue(desk.state.value.canWearBoughtLook(OWN))

        assertTrue(desk.verdict(DR1000, OWN).isAllowed)
        assertEquals(mapOf(0 to "dieselRailcar"), desk.wears())
        assertTrue(desk.verdict(EMU800, OWN).isAllowed)
        assertEquals("one at a time", mapOf(0 to "emu800"), desk.wears())
        desk.restoreDefault(OWN)
        assertTrue(desk.wears().isEmpty())
        assertTrue(requireNotNull(desk.state.value.menu(OWN)).activeResolution.usesSystemDefault)
    }

    @Test
    fun whatCannotBeWornChangesNothing() {
        val device = Device()
        val desk = device.watching()
        for ((id, line) in listOf(EVI to OWN, DR1000 to FREIGHT, DR1000 to PINGXI, "no.such.train" to OWN, "" to OWN)) {
            val choice = requireNotNull(desk.choose(id, line)) { "$id on $line" }
            assertFalse("$id on $line", choice.verdict.isAllowed || choice.madeRow)
        }
        assertNull("no such line", desk.choose(DR1000, 99))
        assertNull("nothing read yet", device.desk().choose(DR1000, OWN))
        assertTrue(desk.state.value.preferences.isEmpty)
        assertNull("a refusal makes no record", desk.row)
    }

    @Test
    fun aLookNoLongerCovered_isKept_andWornAgainOnceItIs() {
        val desk = Device().watching()
        desk.verdict(DR1000, OWN)
        val kept = desk.state.value.preferences
        desk.setAccess(TrainAppearanceAccess(TrainAppearanceEntitlementContext.UNSELECTED_FIRST_LAUNCH))
        assertTrue(desk.wears().isEmpty())
        assertEquals(true, desk.state.value.appearance(OWN)?.didFallbackToSystemDefault)
        assertEquals(kept, desk.state.value.preferences)
        desk.setAccess(TrainAppearanceAccess(TrainAppearanceEntitlementContext.freeStarter(IapRegion.TAIWAN)))
        assertEquals("bought here, on the free map", mapOf(0 to "dieselRailcar"), desk.wears())
        // The free map: what was not bought here says how to unlock it.
        val locked = requireNotNull(desk.state.value.menu(OWN)).compatibleOptions.filter { !it.isSelectable }
        assertTrue(EMU800 in locked.map { it.id })
        for (language in AdvisorLanguage.entries) assertTrue(locked.all { it.statusText(language).isNotBlank() })
    }

    @Test
    fun theMapsThePlayerMayStart_decideWhatIsUnlocked() {
        val free = IapRegion.KANSAI
        assertEquals(TrainAppearanceEntitlementContext.allRegionsUnlocked(null), TrainAppearanceAccess.of(RegionEntitlement(paywallActive = false)).entitlement)
        assertEquals(
            TrainAppearanceEntitlementContext.allRegionsUnlocked(free),
            TrainAppearanceAccess.of(RegionEntitlement(free, unlockedAll = true, paywallActive = true)).entitlement,
        )
        assertEquals(
            TrainAppearanceEntitlementContext.freeStarter(free),
            TrainAppearanceAccess.of(RegionEntitlement(free, unlockedAll = false, paywallActive = true)).entitlement,
        )
        assertEquals(
            TrainAppearanceEntitlementContext.UNSELECTED_FIRST_LAUNCH,
            TrainAppearanceAccess.of(RegionEntitlement(null, unlockedAll = false, paywallActive = true)).entitlement,
        )
    }

    // MARK: Reading the world

    @Test
    fun theSaveIsWrittenOnlyWhenSomethingNeedsIt() {
        val device = Device()
        val desk = device.desk()
        repeat(3) { desk.lines(1, lines, "taiwan") }
        assertEquals("no page open and nothing chosen", 0, device.bridge.saves)
        desk.watch(1, true)
        repeat(3) { desk.lines(1, lines, "taiwan") }
        assertEquals(1, device.bridge.saves)
        desk.lines(1, lines.map { if (it.id == EMPTY) line(4, EMPTY, trains = 1) else it }, "taiwan")
        assertEquals("a line has another train", 2, device.bridge.saves)
        desk.watch(1, false)
        desk.readAgain()
        desk.lines(1, lines, "taiwan")
        assertEquals(2, device.bridge.saves)

        // With a choice made, a change is read whether or not a page is open: the map draws from it.
        desk.watch(1, true)
        desk.verdict(DR1000, OWN)
        desk.watch(1, false)
        desk.readAgain()
        desk.lines(1, lines, "taiwan")
        assertEquals(4, device.bridge.saves)
    }

    @Test
    fun anAnswerAboutTheWorldBefore_isDropped() {
        val device = Device()
        val waiting = ArrayList<() -> Unit>()
        val desk = TrainAppearanceDesk(device.bridge, device.store, { it() }, { waiting += it })
        desk.setAccess(everything)
        desk.opened(null)
        desk.lines(1, lines, "taiwan")
        desk.watch(1, true)
        desk.opened(null)
        waiting.forEach { it() }
        assertTrue(desk.state.value.facts.targets.isEmpty())
    }

    @Test
    fun aSaveThatCannotBeReadOrWritten_leavesNothingOffered() {
        val device = Device()
        device.bridge.worlds[1] = "not a save".encodeToByteArray()
        assertFalse(device.watching().state.value.offers(OWN))
        device.bridge.worlds.clear()
        assertFalse(device.watching().state.value.offers(OWN))
        // A world with no line at all.
        val empty = device.desk().apply { lines(1, emptyList(), null); watch(1, true) }
        assertTrue(empty.wears().isEmpty())
    }

    @Test
    fun aLineThatMovedInTheList_keepsItsTrain() {
        val desk = Device().watching()
        desk.verdict(EVI, FOREST)
        desk.lines(1, listOf(line(0, FOREST), line(1, OWN)), "taiwan")
        assertEquals(mapOf(0 to "alishanEvi"), desk.wears())
        desk.lines(1, emptyList(), "taiwan")
        assertTrue(desk.wears().isEmpty())
    }

    // MARK: Whose record it is

    @Test
    fun aChoiceIsReadBack_afterTheAppStartsAgain() {
        val device = Device()
        val first = device.watching("slot_1")
        assertEquals(false, first.choose(EVI, FOREST)?.madeRow)
        val again = device.desk("slot_1")
        assertEquals(first.state.value.preferences, again.state.value.preferences)
        assertTrue("not known which lines there are yet", again.wears().isEmpty())
        again.lines(1, lines, "taiwan")
        assertEquals("with no page opened", mapOf(2 to "alishanEvi"), again.wears())
        again.restoreDefault(FOREST)
        assertTrue(device.desk("slot_1").state.value.preferences.isEmpty)
    }

    @Test
    fun anotherGame_hasNoneOfThisOnesChoices() {
        val device = Device()
        val desk = device.watching("slot_1")
        desk.verdict(DR1000, OWN)
        // A new game, with lines of the same numbers.
        desk.opened(null)
        desk.lines(1, lines, "taiwan")
        desk.watch(1, true)
        assertTrue(desk.wears().isEmpty() && desk.state.value.preferences.isEmpty)
        assertEquals("its first choice makes it a record of its own", true, desk.choose(EVI, FOREST)?.madeRow)
        val row = requireNotNull(desk.row)
        assertNotEquals("slot_1", row)
        assertEquals("only once", false, desk.choose(CLASSIC, FOREST)?.madeRow)
        // And back.
        assertEquals(mapOf(OWN to DR1000), device.desk("slot_1").state.value.preferences.overridesByLineID)
        assertEquals(mapOf(FOREST to CLASSIC), device.desk(row).state.value.preferences.overridesByLineID)
    }

    @Test
    fun aSaveByHand_takesACopy_andTheGameGoesOnInIt() {
        val device = Device()
        val desk = device.watching("slot_1")
        desk.verdict(DR1000, OWN)
        assertNull("the new slot is its own row", desk.rowForSaveByHand())
        desk.savedByHand("slot_2")
        assertEquals("slot_2", desk.row)
        desk.verdict(EMU800, OWN)
        assertEquals(mapOf(OWN to DR1000), device.desk("slot_1").state.value.preferences.overridesByLineID)
        assertEquals(mapOf(OWN to EMU800), device.desk("slot_2").state.value.preferences.overridesByLineID)
        desk.savedByHand(null)
        assertEquals("a save that failed", "slot_2", desk.row)
    }

    @Test
    fun aDeletedSlotsRecordGoes_butNotOneStillInUse() {
        val device = Device()
        val desk = device.watching("slot_1")
        desk.verdict(DR1000, OWN)
        desk.savedByHand("slot_2")
        fun autosave(row: String?) = SaveSlotSummary("autosave", "Autosave", true, 1, 0, 0, 0, 0, 0, 0, gameRow = row)
        fun kept(row: String) = !device.desk(row).state.value.preferences.isEmpty
        desk.deleted("slot_1", listOf(autosave("slot_1")))
        assertTrue("the autosave is of that game", kept("slot_1"))
        desk.deleted("slot_1", listOf(autosave(null)))
        assertFalse(kept("slot_1"))
        desk.deleted("slot_2", emptyList())
        assertTrue("this game's own", kept("slot_2"))
    }

    @Test
    fun aLineThatIsGone_dropsItsRecordAtTheNextChoice_andAnUnknownListDropsNone() {
        val device = Device()
        val desk = device.watching("slot_1")
        desk.verdict(DR1000, OWN)
        desk.verdict(EVI, FOREST)
        // The game was just opened: its lines have not been told yet.
        val opening = device.desk("slot_1")
        opening.restoreDefault(OWN)
        assertEquals(2, opening.state.value.preferences.overridesByLineID.size)
        assertEquals(2, device.desk("slot_1").state.value.preferences.overridesByLineID.size)

        desk.lines(1, lines.filter { it.id != OWN }, "taiwan")
        desk.verdict(CLASSIC, FOREST)
        assertEquals(mapOf(FOREST to CLASSIC), device.desk("slot_1").state.value.preferences.overridesByLineID)
    }

    @Test
    fun aRecordOfANewerBuild_isNeverWrittenOver() {
        val store = InMemoryTrainAppearancePreferenceStore()
        val newer = """{"overridesByLineKey":{"1":"$DR1000"},"schemaVersion":99}""".encodeToByteArray()
        val key = requireNotNull(TrainAppearancePreferenceStore.saveRowStorageKey("slot_1"))
        store.setRawPayload(newer, key)
        val desk = Device(store).watching("slot_1")
        assertFalse(desk.state.value.canChange || desk.state.value.offers(OWN))
        assertNull(desk.choose(EMU800, OWN))
        desk.restoreDefault(OWN)
        assertEquals("a save by hand keeps to the record it cannot copy", "slot_1", desk.rowForSaveByHand())
        desk.savedByHand("slot_1")
        assertEquals(newer.decodeToString(), store.rawPayload(key)?.decodeToString())
    }

    // MARK: The device's own store

    /** A device's preferences kept in [kept]. */
    private fun preferences(kept: MutableMap<String, Any>): SharedPreferences {
        lateinit var editor: SharedPreferences.Editor
        editor = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences.Editor::class.java)) { _, method, args ->
            when (method.name) {
                "putString" -> editor.also { kept[args[0] as String] = args[1] }
                "remove" -> editor.also { kept.remove(args[0]) }
                "apply" -> null
                else -> error("not kept here: ${method.name}")
            }
        } as SharedPreferences.Editor
        return Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences::class.java)) { _, method, args ->
            when (method.name) {
                "getString" -> kept[args[0] as String]?.let { it as? String ?: throw ClassCastException() } ?: args[1]
                "edit" -> editor
                else -> error("not kept here: ${method.name}")
            }
        } as SharedPreferences
    }

    @Test
    fun theDevicesStore_keepsIosRecordUnderIosKeys() {
        val kept = mutableMapOf<String, Any>()
        fun store() = SharedPreferencesTrainAppearancePreferenceStore(preferences(kept))
        val chosen = TrainAppearancePreferenceSnapshot.of(mapOf(FOREST to EVI))
        assertEquals(TrainAppearancePreferenceLoadStatus.Empty, store().load().status)
        store().save(chosen)
        store().saveForSaveRow(chosen, "slot_1")
        val prefix = TrainAppearanceOverrideRegistry.USER_DEFAULTS_KEY_PREFIX
        val byDefault = prefix + TrainAppearanceOverrideRegistry.DEFAULT_STORAGE_KEY
        assertEquals("alongtheline.presentation.trainAppearanceOverrides.v1.default", byDefault)
        assertEquals(2, kept.size)
        assertTrue(byDefault in kept && kept.keys.all { it.startsWith(prefix) })
        assertEquals(TrainAppearancePreferenceCodec.encode(chosen).decodeToString(), kept[byDefault])
        assertEquals(chosen, store().loadForSaveRow("slot_1").snapshot)
        assertEquals(chosen, store().load().snapshot)

        // Back to the default: no empty record is left.
        store().save(TrainAppearancePreferenceSnapshot.EMPTY)
        assertFalse(byDefault in kept)
        store().clearForSaveRow("slot_1")
        assertTrue(kept.isEmpty())
    }

    @Test
    fun theDevicesStore_startsAfreshFromADamagedRecord_andLeavesANewerOne() {
        val key = TrainAppearanceOverrideRegistry.userDefaultsKey()
        val chosen = TrainAppearancePreferenceSnapshot.of(mapOf(FOREST to EVI))
        for (damaged in listOf<Any>("{", "", "[]", 7)) {
            val kept = mutableMapOf(key to damaged)
            val store = SharedPreferencesTrainAppearancePreferenceStore(preferences(kept))
            assertTrue("$damaged", store.load().snapshot.isEmpty)
            store.save(chosen)
            assertEquals("$damaged", chosen, store.load().snapshot)
        }
        val newer = """{"overridesByLineKey":{},"schemaVersion":99}"""
        val kept = mutableMapOf<String, Any>(key to newer)
        val store = SharedPreferencesTrainAppearancePreferenceStore(preferences(kept))
        store.save(chosen)
        store.save(TrainAppearancePreferenceSnapshot.EMPTY)
        assertEquals(newer, kept[key])
    }

    // MARK: The save that remembers the row

    private fun SaveSlotRepository.keep(autosave: Boolean, row: String?) =
        saveSlot("Save", autosave, "world".encodeToByteArray(), 1, 0, 1, 1, 1, gameRow = row)

    @Test
    fun theAutosaveRemembersTheGamesRow_andSoDoesTheOneBefore() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        assertEquals("game_1", repo.keep(true, "game_1").gameRow)
        assertNull("a new game", repo.keep(true, null).gameRow)
        val slots = SaveSlotRepository(root).listSlots().associateBy { it.id }
        assertNull(slots.getValue(SaveSlotRepository.AUTOSAVE_ID).gameRow)
        assertEquals("game_1", slots.getValue(SaveSlotRepository.AUTOSAVE_PREVIOUS_ID).gameRow)
    }

    @Test
    fun aSaveByHandIsItsOwnRow_unlessToldAnother() {
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        val own = repo.keep(false, null)
        val other = repo.keep(false, "slot_newer")
        assertEquals(own.id, own.gameRow)
        assertNotEquals(own.id, other.id)
        val slots = repo.listSlots().associateBy { it.id }
        assertEquals(own.id, slots.getValue(own.id).gameRow)
        assertEquals("slot_newer", slots.getValue(other.id).gameRow)
        assertNotNull(slots[other.id])
    }

    private fun TrainAppearanceDesk.verdict(id: String, line: Long) = requireNotNull(choose(id, line)).verdict

    private companion object {
        const val OWN = 1L
        const val FREIGHT = 2L
        const val FOREST = 3L
        const val PINGXI = 4L
        const val EMPTY = 5L
        const val EVI = "tw.mountain.evi762"
        const val CLASSIC = "tw.mountain.narrow762"
        const val DR1000 = "tw.branch.dr1000"
        const val EMU800 = "tw.commuter.emu800"
    }
}
