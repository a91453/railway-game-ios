package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine
import io.github.a91453.railwaygame.RealLineAcquisitionEngineTest.FlatMap
import io.github.a91453.railwaygame.RealLineAcquisitionOffers.Sale
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning.Offer
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning.Problem
import io.github.a91453.railwaygame.RealLineHandover.Refusal
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning as Planning
import io.github.a91453.railwaygame.RealLineDepotEngine as Depot

/** Decision 2214: a purchase worked out in Kotlin and taken back to GameCore through its save. */
class RealLineHandoverTest {
    /** Keeps saves by number, and reads them as strictly as [RealLineHandover.open]. */
    private class Bridge : SaveBridge {
        val worlds = mutableMapOf<Long, ByteArray>()
        var paused = false
        var refuses = false
        private var next = 1L

        fun put(save: ByteArray) = next++.also { worlds[it] = save }
        override fun load(save: ByteArray): Long {
            require(!refuses && RealLineHandover.open(save) != null) { "Not a save" }
            return put(save)
        }
        override fun free(world: Long) {
            worlds.remove(world)
        }
        override fun hasMap(world: Long) = RealLineHandover.open(worlds.getValue(world))?.world?.geoAnchor != null
        override fun suspendedImport(world: Long, sidecar: ByteArray) = -2
        override fun saveWorld(world: Long) = worlds[world]
        override fun suspendedExport(world: Long) = if (paused) byteArrayOf(1) else null
    }

    private val north = line("PINGXI", "Pingxi Line", "平溪線")
    private val south = line("JIJI", "Jiji Line", "集集線")

    private fun line(network: String, english: String, chinese: String) =
        RealBranchLine(network, english, chinese, listOf("$network A", "$network B"))

    /** Two level lines a kilometre and a half apart, each a train and a run a day. */
    private inner class Source(var refused: String? = null) : RealLineSource {
        override var railways = 1L
        override val environment = FlatMap
        override fun sale(world: GameWorld): Sale {
            val left = listOf(north, south).filter { line -> world.acquisitions.none { it.realLine == line.id } }
            return Sale(left, emptyList(), left.size < 2, if (left.isEmpty()) emptyList() else listOf(left))
        }
        override fun offer(world: GameWorld, line: RealBranchLine): Offer {
            if (line.id == refused) return Offer(line, problem = Problem.GRADE)
            val latitude = if (line == north) 25.0 else 24.985
            val shape = listOf(Depot.Geo(latitude, 120.99), Depot.Geo(latitude, 121.01))
            val run = LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(600, 600), LineRunsEngine.LineRunTime(900, 900)))
            return Planning.offer(world, line, environment, Planning.Geography(
                line.stops.mapIndexed { i, name -> name to Planning.GeographicStop(shape[i], 1, name) }.toMap(), shape,
                Planning.Timetable(listOf(Planning.Call(run, false, "", "")), mapOf(line.stops[0] to 1), mapOf(line.stops[1] to 100L)),
                line.english, { "${line.english} $it" }, { StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 100) }, { 0.0 }, { false },
            ))
        }
    }

    private fun save(balance: Long = 100_000_000_000, mode: EconomyMode = EconomyMode.FREE): ByteArray {
        val world = GameWorld(CatalogWorldBounds(400000, 400000), GameEconomy(Money(balance)))
        world.geoAnchor = GeoAnchor.create(250000000, 1210000000)
        world.accounts = world.accounts.copy(mode = mode)
        return SavedGameEngine.encodeToString(SavedGameEngine.SavedGame(world)) { GameWorldCodableEngine.encodeToJson(it) }.encodeToByteArray()
    }

    private fun Bridge.world(id: Long) = requireNotNull(RealLineHandover.open(worlds.getValue(id))).world

    private fun desk(source: RealLineSource?, bridge: Bridge) = RealLineDesk(source, bridge, { it() }, { it() })

    @Test fun savesOfThisVersionComeBackAsTheyWentIn() {
        val folder = generateSequence(File("").absoluteFile) { it.parentFile }.map { it.resolve("SaveFixtures") }.first { it.isDirectory }
        val current = folder.listFiles().orEmpty().filter { it.name.startsWith("v${SavedGameEngine.CURRENT_VERSION}-") }
        assertTrue(current.isNotEmpty())
        for (file in current) {
            val bytes = file.readBytes()
            val opened = requireNotNull(RealLineHandover.open(bytes)) { file.name }
            assertEquals(MultiRegionJson.parse(bytes.decodeToString()), MultiRegionJson.parse(opened.save(opened.world).decodeToString()))
        }
        // An older save is GameCore's to bring up to date: the game writes this version only.
        assertNull(RealLineHandover.open(folder.resolve("v130-quad-track-binding.json").readBytes()))
    }

    @Test fun aSaveWithSomethingUnknownIsNeverWrittenBack() {
        val text = save().decodeToString()
        assertNotNull(RealLineHandover.open(text.encodeToByteArray()))
        assertNull(RealLineHandover.open(text.replace("\"bounds\":", "\"later\":1,\"bounds\":").encodeToByteArray()))
        assertNull(RealLineHandover.open("not a save".encodeToByteArray()))
    }

    @Test fun aBundleIsPricedBoughtAndKeptByTheSave() {
        val bridge = Bridge()
        val world = bridge.put(save())
        val before = bridge.worlds.getValue(world).copyOf()
        val desk = desk(Source(), bridge)
        desk.look(world)
        assertEquals(listOf(listOf(north, south)), desk.state.value.bundles)
        desk.offer(world, listOf(north, south), 1)
        val card = requireNotNull(desk.state.value.card)
        assertEquals(listOf(north.id, south.id), card.offers?.map { it.acquisition?.realLine })
        assertTrue(card.offers.orEmpty().all { it.trial == null })
        val price = requireNotNull(card.price) { card.offers.toString() }
        assertEquals(card.offers.orEmpty().sumOf { it.price?.total?.amount ?: 0L }, price.total.amount)
        assertNull(card.shortOf)

        val bought = requireNotNull(desk.acquire(world, false)) { desk.state.value.card.toString() }
        assertArrayEquals(before, bridge.worlds.getValue(world))
        assertEquals(price.total, bought.price)
        assertEquals(listOf(south.english), bought.acquired.with.map { it.name })
        assertEquals(bought.acquired, desk.state.value.acquired)
        assertNull(desk.state.value.card)

        val after = bridge.world(bought.world)
        assertEquals(setOf(north.id, south.id), after.acquisitions.map { it.realLine }.toSet())
        assertEquals(bridge.world(world).economy.balance - price.total, after.economy.balance)
        assertEquals(2, after.lines.size)
        assertTrue(after.lines.all { it.runs.size == 1 })
        assertEquals(2, after.trains.size)
        for (owned in after.acquisitions) assertTrue(after.network.edges.map { it.id }.containsAll(owned.track.orEmpty()))
        assertNull(GameWorldCodableEngine.invariantViolation(after))
        // Read once more, as the next start of the app does.
        val again = bridge.put(bridge.worlds.getValue(bought.world))
        assertEquals(after.acquisitions, bridge.world(again).acquisitions)
        desk.look(again)
        assertTrue(desk.state.value.bundles.isEmpty())
    }

    @Test fun oneLineThatCannotBeLaidStopsTheBundle() {
        val bridge = Bridge()
        val world = bridge.put(save())
        val desk = desk(Source(refused = south.id), bridge)
        desk.offer(world, listOf(north, south), 1)
        val card = requireNotNull(desk.state.value.card)
        assertNull(card.price)
        assertNull(desk.acquire(world, false))
        assertEquals(1, bridge.worlds.size)
        val text = RealLineAcquisitionText(AdvisorLanguage.TRADITIONAL_CHINESE)
        assertEquals("集集線：沿這條線的高低差超過遊戲的坡度上限，鋪不上去。", text.problemText(card.bundle, card.offers.orEmpty()))
        assertEquals("平溪線等 2 條路線", text.title(card.bundle))
    }

    @Test fun theGameStaysAsItWasWhenThePurchaseIsNotTaken() {
        val bridge = Bridge()
        val world = bridge.put(save())
        val desk = desk(Source(), bridge)
        desk.offer(world, listOf(north), 1)
        bridge.paused = true
        assertNull(desk.acquire(world, false))
        assertEquals(Refusal.PAUSED_LINES, desk.state.value.card?.refusal)
        bridge.paused = false
        bridge.refuses = true
        assertNull(desk.acquire(world, false))
        assertEquals(Refusal.NOT_TAKEN, desk.state.value.card?.refusal)
        assertNull(desk.state.value.acquired)
        assertEquals(setOf(world), bridge.worlds.keys.toSet())
        // The card is still good once what stood in the way is gone.
        bridge.refuses = false
        assertNotNull(desk.acquire(world, false))
    }

    @Test fun borrowsWholeStepsForWhatIsShort() {
        val rich = Bridge()
        val priced = desk(Source(), rich)
        priced.offer(rich.put(save()), listOf(north), 1)
        val total = requireNotNull(priced.state.value.card?.price).total

        val bridge = Bridge()
        val world = bridge.put(save(total.amount - 1, EconomyMode.MANAGEMENT))
        val desk = desk(Source(), bridge)
        desk.offer(world, listOf(north), 1)
        val card = requireNotNull(desk.state.value.card)
        assertEquals(Money(1), card.shortOf)
        assertEquals(CompanyAccounts.LOAN_STEP, card.loan?.amount)
        assertNull(desk.acquire(world, false))
        assertTrue(desk.state.value.card?.error is GameError.InsufficientFunds)
        val bought = requireNotNull(desk.acquire(world, true)) { desk.state.value.card.toString() }
        val after = bridge.world(bought.world)
        assertEquals(CompanyAccounts.LOAN_STEP, after.accounts.loan)
        assertEquals(CompanyAccounts.LOAN_STEP - Money(1), after.economy.balance)
    }

    @Test fun lateAnswersDoNotReplaceTheCard() {
        val bridge = Bridge()
        val world = bridge.put(save())
        val waiting = mutableListOf<() -> Unit>()
        val source = Source()
        val desk = RealLineDesk(source, bridge, { waiting += it }, { it() })
        desk.offer(world, listOf(north), 1)
        desk.offer(world, listOf(south), 1)
        waiting.removeAt(1)()
        waiting.removeAt(0)()
        assertEquals(listOf(south), desk.state.value.card?.bundle)
        desk.offer(world, listOf(north), 1)
        desk.close()
        waiting.removeAt(0)()
        assertNull(desk.state.value.card)
        desk.offer(world, listOf(north), 1)
        source.railways++
        waiting.removeAt(0)()
        assertNull(desk.state.value.card)
    }

    @Test fun nothingIsReadWithoutRailways() {
        val bridge = object : SaveBridge {
            override fun load(save: ByteArray) = error("load")
            override fun free(world: Long) = error("free")
            override fun hasMap(world: Long) = error("hasMap")
            override fun suspendedImport(world: Long, sidecar: ByteArray) = error("import")
            override fun saveWorld(world: Long) = error("save")
            override fun suspendedExport(world: Long) = error("export")
        }
        val desk = RealLineDesk(null, bridge, { it() }, { it() })
        desk.look(1)
        desk.offer(1, listOf(north), 1)
        assertNull(desk.acquire(1, false))
        assertEquals(RealLineDesk.State(), desk.state.value)
    }
}
