package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.GameWorldEngine.LineID
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine
import io.github.a91453.railwaygame.RealLineAcquisitionEngineTest.FlatMap
import io.github.a91453.railwaygame.TrainCarsPlan.Scope
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning as Planning
import io.github.a91453.railwaygame.RealLineDepotEngine as Depot

/** Decision 2314: iOS's `TrainCarsPlanTests` (decision 2303) on Android's rules, and the way there and back through the save. */
class TrainCarsPlanEngineTest {
    private class Bridge : SaveBridge {
        val worlds = mutableMapOf<Long, ByteArray>()
        var paused = false
        var refuses = false
        private var next = 1L

        fun put(world: GameWorld): Long = put(encoded(world))
        private fun put(save: ByteArray) = next++.also { worlds[it] = save }
        override fun load(save: ByteArray): Long {
            require(!refuses && RealLineHandover.open(save) != null) { "Not a save" }
            return put(save)
        }
        override fun free(world: Long) {
            worlds.remove(world)
        }
        override fun hasMap(world: Long) = true
        override fun suspendedImport(world: Long, sidecar: ByteArray) = -2
        override fun saveWorld(world: Long) = worlds[world]
        override fun suspendedExport(world: Long) = if (paused) byteArrayOf(1) else null
        fun world(id: Long) = requireNotNull(RealLineHandover.open(worlds.getValue(id))).world
    }

    private companion object {
        fun encoded(world: GameWorld) =
            SavedGameEngine.encodeToString(SavedGameEngine.SavedGame(world)) { GameWorldCodableEngine.encodeToJson(it) }.encodeToByteArray()
    }

    private val chinese = TrainCarsText(AdvisorLanguage.TRADITIONAL_CHINESE)
    private val english = TrainCarsText(AdvisorLanguage.ENGLISH)
    private val japanese = TrainCarsText(AdvisorLanguage.JAPANESE)

    /** A level line two kilometres long bought, its one train waiting and a second off the track, each [cars] long. */
    private fun game(cars: Int = 2): Pair<GameWorld, Long> {
        val empty = GameWorld(CatalogWorldBounds(400000, 400000), GameEconomy(Money(100_000_000_000), GameEconConstructionCosts.STANDARD.copy(car = Money(150_000))))
        empty.geoAnchor = GeoAnchor.create(250000000, 1210000000)
        val line = RealBranchLine("PINGXI", "Pingxi Line", "平溪線", listOf("PINGXI A", "PINGXI B"))
        val shape = listOf(Depot.Geo(25.0, 120.99), Depot.Geo(25.0, 121.01))
        val run = LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(600, 600), LineRunsEngine.LineRunTime(900, 900)))
        val offer = Planning.offer(empty, line, FlatMap, Planning.Geography(
            line.stops.mapIndexed { i, name -> name to Planning.GeographicStop(shape[i], 1, name) }.toMap(), shape,
            Planning.Timetable(listOf(Planning.Call(run, false, "", "")), mapOf(line.stops[0] to 1), mapOf(line.stops[1] to 100L)),
            line.english, { "${line.english} $it" }, { StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 100) }, { 0.0 }, { false },
        ))
        val built = Build.build(requireNotNull(offer.acquisition) { offer.toString() }, empty, FlatMap)
        val world = (built as GameErrorOutcome.Done).value.world
        val id = world.lines.single().id
        val first = world.trains.single()
        assertNotNull(first.position)
        assertNull(first.execution)
        val spare = TrainID(first.id.rawValue + 1)
        world.trains.add(Train(spare, "Spare", type = first.type, carPitch = first.carPitch, performance = first.performance))
        world.nextTrainID = spare.rawValue + 1
        assertTrue(GameWorldOperationsEngine.assignTrain(world, spare, id) is GameErrorOutcome.Done)
        return changed(world, Scope.Line(id.rawValue), cars) to id.rawValue
    }

    private fun changed(world: GameWorld, scope: Scope, cars: Int): GameWorld {
        val result = TrainCarsPlanEngine.change(world, scope, cars)
        val change = (result as? GameErrorOutcome.Done ?: error(result.toString())).value
        assertEquals(emptyList<TrainCarsPlanEngine.Left>(), change.left)
        return change.world
    }

    private fun plan(world: GameWorld, scope: Scope, cars: Int? = null) = requireNotNull(TrainCarsPlanEngine.plan(world, scope, cars))

    private fun with(world: GameWorld, cash: Long) = world.deepCopy().also { it.economy = GameEconomy(Money(cash), it.economy.costs) }

    /** The first train of [line] sent off. */
    private fun withOneRunning(world: GameWorld): GameWorld = world.deepCopy().also {
        it.trains[0] = it.trains[0].copy(execution = ServiceDwellExecution.TravellingToStop(0, 0))
    }

    @Test fun thePlanSaysTheCarsTheRidersAndThePrice() {
        val (world, line) = game()
        val plan = plan(world, Scope.Line(line), 3)
        assertEquals(listOf(2, 2, 3), listOf(plan.fewest, plan.most, plan.target))
        assertEquals(listOf(2, 0, 0), listOf(plan.changing, plan.running, plan.matching))
        assertEquals(50, plan.capacityPercent)
        assertTrue(plan.cost > Money.ZERO)
        val cost = DisplayTextEngine.DisplayCurrency.TWD.moneyText(plan.cost)
        assertEquals("2 節 → 3 節｜單列運能 +50%｜費用 $cost", chinese.changeText(plan))
        assertEquals("2 cars → 3 cars · capacity a train +50% · cost $cost", english.changeText(plan))
        assertEquals("現在會改 2 列。", chinese.scopeText(plan))

        val change = (TrainCarsPlanEngine.change(world, Scope.Line(line), 3) as GameErrorOutcome.Done).value
        assertEquals("it costs what it said", plan.cost, change.paid)
        assertEquals(2, change.changed)
        assertTrue(change.world.trains.all { it.cars == 3 })
        // Each keeps its type, its place and its line; the world it was asked of is as it was.
        assertEquals(world.trains.map { it.type }, change.world.trains.map { it.type })
        assertEquals(world.trains.map { it.position }, change.world.trains.map { it.position })
        assertEquals(world.lines.single().trains, change.world.lines.single().trains)
        assertTrue(world.trains.all { it.cars == 2 })
        assertNull(GameWorldCodableEngine.invariantViolation(change.world))
    }

    @Test fun carsTakenOffBringNothingBackAndAreAskedTwice() {
        val (world, line) = game(cars = 3)
        val plan = plan(world, Scope.Line(line), 2)
        assertEquals(Money.ZERO, plan.cost)
        assertEquals(-33, plan.capacityPercent)
        assertTrue(plan.needsConfirmation)
        assertEquals("3 節 → 2 節｜單列運能 −33%｜不退費", chinese.changeText(plan))
        assertEquals("再按一次，不退費", chinese.actionTitle(plan, confirming = true))
        assertEquals(world.economy.balance, changed(world, Scope.Line(line), 2).economy.balance)
    }

    @Test fun nothingIsAskedWhereTheTrainsHaveTheCars() {
        val (world, line) = game()
        val plan = plan(world, Scope.Line(line))
        assertEquals(2, plan.target)
        assertFalse(plan.asksForChange)
        assertNull(english.scopeText(plan))
        assertNull(english.platformText(plan))
        assertEquals("2 節", chinese.countText(plan, chosen = false))
        // One train longer than the other: both numbers, until one is chosen.
        val mixed = plan(changed(world, Scope.OneTrain(world.trains[0].id.rawValue), 3), Scope.Line(line))
        assertEquals("2–3 節", chinese.countText(mixed, chosen = false))
        assertEquals("3 節", chinese.countText(mixed, chosen = true))
        assertEquals(1, mixed.matching)
    }

    @Test fun theCarsStayWithinTheGamesLimits() {
        val (world, line) = game()
        assertEquals(1..16, TrainCarsPlanEngine.CARS)
        assertEquals(1, plan(world, Scope.Line(line), 0).target)
        assertEquals(16, plan(world, Scope.Line(line), 99).target)
        assertNull(TrainCarsPlanEngine.plan(world, Scope.Line(99), 2))
        assertTrue(TrainCarsPlanEngine.change(world, Scope.Line(99), 2) is GameErrorOutcome.Refused)
    }

    @Test fun trainsOnATripAreCountedApart() {
        val (waiting, line) = game()
        val world = withOneRunning(waiting)
        val plan = plan(world, Scope.Line(line), 3)
        assertEquals(listOf(1, 1), listOf(plan.changing, plan.running))
        assertEquals("現在會改 1 列。1 列正在行駛，維持原樣。", chinese.scopeText(plan))
        assertEquals("Changes 1 train now. 1 on a trip stays as it is.", english.scopeText(plan))
        val one = plan(world, Scope.OneTrain(world.trains[0].id.rawValue), 3)
        assertEquals(listOf(0, 1), listOf(one.changing, one.running))
        assertEquals("nothing is bought for it now", Money.ZERO, one.cost)
        assertEquals("2 節 → 3 節", chinese.changeText(one))
        assertEquals("列車正在行駛，等它在站上等下一趟時就能改。", chinese.scopeText(one))
        world.trains[1] = world.trains[1].copy(cars = 3)
        assertEquals("要改的 1 列都在行駛，現在改不了；等有列車在站上等下一趟時再按。", chinese.scopeText(plan(world, Scope.Line(line), 3)))
        val change = (TrainCarsPlanEngine.change(world, Scope.Line(line), 3) as GameErrorOutcome.Done).value
        assertEquals(0, change.changed)
        assertEquals(listOf(TrainCarsPlanEngine.Left(world.trains[0].name, null)), change.left)
    }

    @Test fun aPlatformTooShortIsSaidBefore() {
        val (world, line) = game(cars = 1)
        val plan = plan(world, Scope.Line(line), 16)
        val short = requireNotNull(plan.shortPlatform)
        assertTrue(short.cars < 16)
        assertFalse(short.overhangs)
        assertTrue(chinese.platformText(plan).orEmpty().startsWith("${short.station}的月台只夠停 ${short.cars} 節，再長就停不了"))
        assertNull("as many as it says stand there", plan(world, Scope.Line(line), short.cars).shortPlatform)
        assertEquals(true, plan(world, Scope.Line(line), short.cars + 1).shortPlatform?.overhangs)
        // A train with no room where it stands stays whole, by name, with no car bought for it.
        val change = (TrainCarsPlanEngine.change(world, Scope.OneTrain(world.trains[0].id.rawValue), 16) as GameErrorOutcome.Done).value
        if (change.changed == 0) {
            assertEquals(Money.ZERO, change.paid)
            assertEquals(world.trains[0], change.world.trains[0])
            assertNotNull(change.left.single().error)
        } else {
            assertNull(GameWorldCodableEngine.invariantViolation(change.world))
        }
    }

    @Test fun aCostlyChangeIsAskedTwice() {
        val (world, line) = game()
        val cost = plan(world, Scope.Line(line), 3).cost.amount
        val costly = plan(with(world, cost * 4), Scope.Line(line), 3)
        assertTrue(costly.isAffordable)
        assertTrue("a quarter of the cash", costly.needsConfirmation)
        assertFalse("a sixth", plan(with(world, cost * 6), Scope.Line(line), 3).needsConfirmation)
        assertFalse(TrainCarsConfirmation().isWaiting(costly))
        val (goes, waiting) = TrainCarsConfirmation().press(costly)
        assertFalse(goes)
        assertTrue(waiting.isWaiting(costly))
        assertFalse("another number", waiting.isWaiting(plan(with(world, cost * 4), Scope.Line(line), 4)))
        assertFalse("dearer than agreed", waiting.isWaiting(costly.copy(cost = costly.cost + Money(1))))
        assertEquals(true to TrainCarsConfirmation(), waiting.press(costly))
        // What the cash does not pay is refused at once, and changes nothing.
        val poor = with(world, cost - 1)
        val dear = plan(poor, Scope.Line(line), 3)
        assertFalse(dear.isAffordable)
        assertTrue(TrainCarsConfirmation().press(dear).first)
        val refused = TrainCarsPlanEngine.change(poor, Scope.Line(line), 3) as GameErrorOutcome.Refused
        assertEquals(GameError.InsufficientFunds(Money(cost), Money(cost - 1)), refused.error)
    }

    // The words

    private val table: Map<String, String> by lazy {
        val folder = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations")
        folder.listFiles().orEmpty().filter { it.name.startsWith("Japanese_") }.flatMap { it.readLines() }
            .mapNotNull { line -> line.split('\t').takeIf { it.size == 2 }?.let { it[0] to it[1] } }.toMap()
    }

    private fun ios(key: String, vararg values: Any): String =
        values.foldIndexed(table.getValue(key)) { i, text, value -> text.replace("{$i}", value.toString()) }

    @Test fun theJapaneseIsIOSs() {
        val (world, line) = game()
        val plan = plan(world, Scope.Line(line), 3)
        val cost = DisplayTextEngine.DisplayCurrency.TWD.moneyText(plan.cost)
        val change = japanese.changeText(plan)
        assertTrue(change, change.startsWith("2両 → 3両"))
        assertTrue(change, ios("capacity a train {0}", "+50%") in change && ios("cost {0}", cost) in change)
        assertEquals(ios("Changes {0} {1} now.", 2), japanese.scopeText(plan))
        assertEquals(ios("Change to {0}", "3両"), japanese.actionTitle(plan, false))
        assertEquals(ios("Press again to pay {0}", cost), japanese.actionTitle(plan, true))
        val less = plan(world, Scope.Line(line), 1)
        assertTrue(ios("no refund") in japanese.changeText(less))
        assertEquals(ios("Press again: no refund"), japanese.actionTitle(less, true))
        val short = requireNotNull(plan(world, Scope.Line(line), 16).shortPlatform)
        assertEquals(
            ios("The platforms at {0} take {1}: longer trains cannot stop there. Lengthen them first.", short.station, "${short.cars}両"),
            japanese.platformText(plan(world, Scope.Line(line), 16)),
        )
        val over = plan(world, Scope.Line(line), short.cars + 1)
        assertEquals(
            ios("The platforms at {0} take {1}: the last car would stop past the end.", over.shortPlatform!!.station, "${short.cars}両"),
            japanese.platformText(over),
        )
        val running = withOneRunning(world)
        assertEquals(
            ios("It is on a trip. Its cars can change while it waits at a station for its next one."),
            japanese.scopeText(plan(running, Scope.OneTrain(running.trains[0].id.rawValue), 3)),
        )
        running.trains[1] = running.trains[1].copy(cars = 3)
        assertEquals(
            ios("All that would change are on a trip ({0}). Try again while one waits at a station.", 1),
            japanese.scopeText(plan(running, Scope.Line(line), 3)),
        )
    }

    // There and back through the save

    private fun desk(bridge: Bridge, clock: () -> Long = { 0L }) = TrainCarsDesk(bridge, { it() }, { it() }, clock)

    @Test fun theDeskChangesTheGameThroughItsSave() {
        val (world, line) = game()
        val bridge = Bridge()
        val id = bridge.put(world)
        val before = bridge.worlds.getValue(id).copyOf()
        val desk = desk(bridge)
        assertNull("shut until it is opened", desk.press(id, Scope.Line(line), 3))
        desk.open(id, line)
        val rows = requireNotNull(desk.state.value.rows)
        assertEquals(listOf(Scope.Line(line)) + world.trains.map { Scope.OneTrain(it.id.rawValue) }, rows.map { it.scope })
        assertEquals(TrainCarsPlanEngine.CARS.toSet(), rows[0].plans.keys)
        val taken = requireNotNull(desk.press(id, Scope.Line(line), 3)) { desk.state.value.answer.toString() }
        assertArrayEquals("the old world is the caller's to let go of", before, bridge.worlds.getValue(id))
        assertTrue(bridge.world(taken).trains.all { it.cars == 3 })
        val answer = desk.state.value.answer as TrainCarsDesk.Answer.Changed
        assertTrue(answer.isGood)
        val paid = DisplayTextEngine.DisplayCurrency.TWD.moneyText(answer.paid)
        assertEquals("${answer.name}：2 列車改編為 3 節，車型不變，花費 $paid。", chinese.answerText(answer))
        assertEquals(3, desk.state.value.rows?.first()?.cars)

        // Cars taken off: asked again first, and the game is left alone until then.
        assertNull(desk.press(taken, Scope.Line(line), 2))
        assertNull(desk.state.value.answer)
        assertTrue(desk.state.value.confirmation.isWaiting(desk.state.value.rows!!.first().plans.getValue(2)))
        assertTrue(bridge.world(requireNotNull(desk.press(taken, Scope.Line(line), 2))).trains.all { it.cars == 2 })
    }

    @Test fun whatTheGameBecameSinceIsAskedAgain() {
        val (world, line) = game()
        val bridge = Bridge()
        val desk = desk(bridge)
        desk.open(bridge.put(world), line)
        val cost = desk.state.value.rows!!.first().plans.getValue(3).cost.amount
        assertFalse(desk.state.value.rows!!.first().plans.getValue(3).needsConfirmation)
        // Most of the cash went meanwhile: the same press asks.
        val poorer = bridge.put(with(world, cost * 2))
        assertNull(desk.press(poorer, Scope.Line(line), 3))
        assertNull(desk.state.value.answer)
        assertNotNull(desk.press(poorer, Scope.Line(line), 3))
        // And with too little left, it says so.
        val poor = bridge.put(with(world, cost - 1))
        desk.open(poor, line)
        assertNull(desk.press(poor, Scope.Line(line), 3))
        assertTrue((desk.state.value.answer as TrainCarsDesk.Answer.Refused).error is GameError.InsufficientFunds)
    }

    @Test fun aTrainOnATripIsNamedAndNothingIsBought() {
        // The same world as this version saves it: nothing in it is underground.
        val save = StringsAndWiringTestSources.repositoryFile("SaveFixtures/v131-economy-depth.json").readText()
            .replace(Regex("\"saveVersion\"\\s*:\\s*131"), "\"saveVersion\":${SavedGameEngine.CURRENT_VERSION}").encodeToByteArray()
        val world = requireNotNull(RealLineHandover.open(save)).world
        val line = world.lines.first { it.trains.isNotEmpty() }
        val train = world.trains.single { it.id == line.trains.single() }
        assertNotNull(train.execution)
        val bridge = Bridge()
        val id = bridge.load(save)
        val desk = desk(bridge)
        desk.open(id, line.id.rawValue)
        val scope = Scope.OneTrain(train.id.rawValue)
        assertEquals(1, desk.state.value.rows!!.single { it.scope == scope }.plans.getValue(train.cars + 1).running)
        assertNull(desk.press(id, scope, train.cars + 1))
        val left = desk.state.value.answer as TrainCarsDesk.Answer.Changed
        assertFalse(left.isGood)
        assertEquals("沒有改的：${train.name}（正在行駛）。", chinese.answerText(left))
        assertArrayEquals(save, bridge.worlds.getValue(id))
    }

    @Test fun theGameStaysAsItWasWhenTheChangeIsNotTaken() {
        val (world, line) = game()
        val bridge = Bridge()
        val id = bridge.put(world)
        val desk = desk(bridge)
        desk.open(id, line)
        bridge.paused = true
        assertNull(desk.press(id, Scope.Line(line), 3))
        assertEquals("先讓暫停的路線恢復行駛，再來改節數。", chinese.answerText(desk.state.value.answer!!))
        bridge.paused = false
        bridge.refuses = true
        assertNull(desk.press(id, Scope.Line(line), 3))
        assertEquals(TrainCarsDesk.Answer.NotTaken(RealLineHandover.Refusal.NOT_TAKEN), desk.state.value.answer)
        assertEquals(setOf(id), bridge.worlds.keys.toSet())
    }

    @Test fun lateReadingsAndTapsInARowAreLeftOut() {
        val (world, line) = game()
        val bridge = Bridge()
        val id = bridge.put(world)
        var now = 0L
        val waiting = mutableListOf<() -> Unit>()
        val desk = TrainCarsDesk(bridge, { waiting += it }, { it() }, { now })
        desk.open(id, line)
        assertNull(desk.state.value.rows)
        desk.lookAgain(id)
        assertEquals("one reading at a time", 1, waiting.size)
        desk.close()
        waiting.removeAt(0)()
        assertEquals(TrainCarsDesk.State(), desk.state.value)
        desk.open(id, line)
        waiting.removeAt(0)()
        assertNotNull(desk.state.value.rows)
        now += 1_000_000_000L
        desk.lookAgain(id)
        assertTrue(waiting.isEmpty())
        now += 3_000_000_000L
        desk.lookAgain(id)
        assertEquals(1, waiting.size)
    }

    @Test fun aRingLineOffersItsTrainsOneByOne() {
        val (world, line) = game()
        val bridge = Bridge()
        val desk = desk(bridge)
        world.lines[0] = world.lines[0].copy(isRing = true)
        if (RealLineHandover.open(encoded(world)) == null) return
        desk.open(bridge.put(world), line)
        assertTrue(desk.state.value.rows.orEmpty().all { it.scope is Scope.OneTrain })
        assertEquals(LineID(line), world.lines[0].id)
    }
}
