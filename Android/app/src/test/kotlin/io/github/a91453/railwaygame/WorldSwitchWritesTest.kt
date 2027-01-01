package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ui.panels.HeadwayEditState
import io.github.a91453.railwaygame.ui.panels.HeadwayEditor
import io.github.a91453.railwaygame.ui.panels.HeadwayPeriod
import io.github.a91453.railwaygame.ui.panels.LineHeadwayDesk
import io.github.a91453.railwaygame.ui.panels.LineHeadwayPlan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2518: a command pressed in one world, whose turn comes when a new game or a save has taken
 * its place, is left undone: the new world is not changed, not charged, not marked as changed, and
 * its screen is told nothing.
 */
class WorldSwitchWritesTest {
    private val loads = FinanceBooks()

    /**
     * The GameCore thread's queue and [GameSession]'s two counts, without the library: each world's
     * lines, stations and books have the same numbers, as two games of one map do. Every desk is the
     * session's own.
     */
    private inner class Game {
        private val queue = ArrayDeque<(Game) -> Unit>()
        var world = OLD
        var epoch = 0L
        var shown = 0L

        /** What was done, and in which world. */
        val writes = ArrayList<Pair<Long, String>>()
        val marked = ArrayList<Long>()
        val told = ArrayList<Long>()

        val economy = FinanceWriteDesk(Books()) { epoch }
        val headways = LineHeadwayDesk(
            read = { _, _ -> HEADWAYS.toByteArray() },
            write = { on, _, _, _, _ -> GameCoreNative.STATUS_OK.also { writes += on to "period headway" } },
            worldEpoch = { epoch },
        )
        val driving = ManualDriveDesk(Driving())
        val looks = InMemoryTrainAppearancePreferenceStore()
        val appearances = TrainAppearanceDesk(Saves(), looks, { it() }, { it() })
        val cars = TrainCarsDesk(Saves(), { it() }, { it() })
        val contracts = ContractsFreightDesk(Contracts())

        init {
            readBooks()
        }

        val line get() = line(epoch)
        val sale get() = BuyableLineSummary(
            key = "R", code = "R", defaultName = "Red", colorRgb = -1, stationCount = 2, trackLengthMetres = 1_000L, costCents = 5L,
            isOwned = false, isAffordable = true, isElevated = false, isLightRail = false, isUnderground = false, initialTrains = 1,
            carsPerTrain = 4, defaultHeadwayMinutes = 6, worldEpoch = epoch,
        )
        val books: EconomyDetail get() = requireNotNull(economy.detail.value)
        val contractsState: ContractsFreightState get() = requireNotNull(contracts.state(world, epoch))
        val plan: LineHeadwayPlan get() = requireNotNull(headways.snapshot.value.plan)

        private fun readBooks() {
            economy.refreshDetail(world)
            headways.refresh(world, 0)
            appearances.opened("row$world")
            appearances.lines(world, listOf(line), "taiwan")
        }

        /** `GameSession.enqueueForWorld`. */
        fun forWorld(from: Long = shown, block: (Game) -> Unit) {
            queue += forWorldOnly(from, { epoch }, block)
        }

        /** `GameSession.runEconomyWrite`. */
        fun money(from: Long, execute: (Long) -> FinanceWriteOutcome) = forWorld(from) { game ->
            if (execute(game.world).mutated) marked += game.world
            told += game.world
        }

        /** `GameSession.changeContractsFreight`. */
        fun contracts(request: ContractsFreightRequest) = forWorld(request.worldEpoch) { game ->
            val answer = game.contracts.apply(game.world, game.epoch, request)
            if (answer == ContractsFreightAnswer.DONE) marked += game.world
            if (answer != null) told += game.world
        }

        /** A command of the lines': GameCore's own function in the session, called on the world that is open. */
        fun lines(from: Long, what: String) = forWorld(from) { game ->
            marked += game.world
            writes += game.world to what
            told += game.world
        }

        /** `GameSession.swapActiveWorld`, with [during] pressed while the new world is being put on the screen. */
        fun switch(during: () -> Unit = {}) {
            queue += {
                world = NEW
                epoch += 1
                economy.reset()
                during()
                readBooks()
                shown = epoch
            }
        }

        fun run() {
            while (true) (queue.removeFirstOrNull() ?: break)(this)
        }

        private inner class Books : EconomyCore {
            private fun did(on: Long, what: String): EconomyAnswer = EconomyAnswer.DONE.also { writes += on to what }
            override fun detail(world: Long) = loads.books
            override fun termLoanOffers(world: Long, principal: Long) = loads.offers.copy(principal = principal)
            override fun setFares(world: Long, rules: FareRules) = did(world, "fares")
            override fun setDayPass(world: Long, price: Money?) = did(world, "day pass")
            override fun borrow(world: Long, shown: LoanStepQuoteSnapshot) = did(world, "borrow")
            override fun repay(world: Long, amount: Money, shownOwed: Money) = did(world, "repay")
            override fun takeTermLoan(world: Long, shown: TermLoanQuoteSnapshot, contractId: Long) = did(world, "term loan")
            override fun repayTermLoan(world: Long, shown: TermLoanRepaymentSnapshot) = did(world, "term loan repaid")
        }

        private inner class Driving : ManualDriveCore {
            override fun canDrive(world: Long, trainId: Long) = true
            override fun takeOver(world: Long, trainId: Long, assists: Boolean, protects: Boolean): ManualDriveTakeOver? = null
            override fun clearEnd(world: Long, run: ManualDriveTakeOver): Double? = null
            override fun settle(world: Long, run: DrivenRun): ManualDriveSettleAnswer? = null.also { writes += world to "driven run" }
            override fun hud(world: Long, trainId: Long): DriverHudFacts? = null
        }

        /** Each world holds the same offer, contract, yards and lines, by the same numbers, and building materials. */
        private inner class Contracts : ContractsFreightCore {
            private fun did(on: Long, what: String) = ContractsFreightAnswer.DONE.also { writes += on to what }
            override fun state(world: Long, worldEpoch: Long) = ContractsFreightState.parse(
                ContractsFreightBridgeTest.DEEPER.replace("\"buildingMaterials\":false", "\"buildingMaterials\":true").toByteArray(), worldEpoch,
            )
            override fun setRules(world: Long, rules: WorldRuleModifiers) = did(world, "money rules")
            override fun setEconomyDepth(world: Long, enabled: Boolean) = did(world, "deeper economy")
            override fun accept(world: Long, contractId: Long) = did(world, "contract taken on")
            override fun decline(world: Long, contractId: Long) = did(world, if (contractId == 3L) "contract turned down" else "contract given up")
            override fun setExpress(world: Long, stationId: Long, enabled: Boolean) = did(world, "express cargo")
            override fun setProduct(world: Long, stationId: Long, product: ExpressCargoKind) = did(world, "yard's cargo")
            override fun buildYard(world: Long, stationId: Long) = did(world, "yard built")
            override fun removeYard(world: Long, stationId: Long) = did(world, "yard removed")
            override fun setLineFreight(world: Long, lineId: Long, isFreight: Boolean) = did(world, "line freight")
        }

        /** Writing the world out is the first thing a change that goes through its save does. */
        private inner class Saves : SaveBridge {
            override fun load(save: ByteArray): Long = 0L
            override fun free(world: Long) = Unit
            override fun hasMap(world: Long) = true
            override fun suspendedImport(world: Long, sidecar: ByteArray) = 0
            override fun saveWorld(world: Long): ByteArray? = null.also { writes += world to "train cars" }
            override fun suspendedExport(world: Long): ByteArray? = null
        }
    }

    /** The books of the economy's own samples. */
    private class FinanceBooks {
        private fun sample(name: String): ByteArray = requireNotNull(javaClass.getResourceAsStream("/economy/$name.json")) { name }.use { it.readBytes() }
        val books: EconomyDetail = requireNotNull(EconomyDetail.parse(sample("books-v93-term-loans")))
        val offers: TermLoanOffers = requireNotNull(TermLoanOffers.parse(sample("offers")))
    }

    /**
     * What the player can press, by the name GameCore's stand-in writes down. Each is drawn from the
     * figures of the moment, and gives the tap on what was drawn, sent as the session sends it.
     */
    private val buttons: Map<String, (Game) -> () -> Unit> = buildMap {
        for (name in listOf("suspend", "resume", "add train", "remove train", "headway")) put(name) { game ->
            val line = game.line
            { game.lines(line.worldEpoch, name) }
        }
        put("buy line") { game ->
            val sale = game.sale
            { game.lines(sale.worldEpoch, "buy line") }
        }
        put("period headway") { game ->
            val (_, change) = HeadwayEditor.request(game.plan, HeadwayEditState(), game.headways.snapshot.value, HeadwayPeriod.PEAK, 5)
            val tap = { game.forWorld(change.worldEpoch) { game.headways.apply(it.world, change) } }
            tap
        }
        fun money(name: String, execute: FinanceWriteDesk.(Long, EconomyDetail) -> FinanceWriteOutcome) = put(name) { game ->
            val books = game.books
            { game.money(books.worldEpoch) { world -> game.economy.execute(world, books) } }
        }
        money("fares") { world, _ -> setFares(world, FareRules.Flat(Money(2_000L))) }
        money("day pass") { world, _ -> setDayPass(world, Money(4_500L)) }
        money("borrow") { world, books -> borrowRevolving(world, requireNotNull(books.loanStepQuote)) }
        money("repay") { world, _ -> repayRevolving(world, Money(LoanQuoteGuard.LOAN_STEP), Money(LoanQuoteGuard.LOAN_STEP)) }
        money("term loan") { world, _ -> takeTermLoan(world, requireNotNull(loads.offers.snapshot(3L)), loads.offers.contractId) }
        money("term loan repaid") { world, books ->
            repayTermLoan(world, FinanceWritePresenter.presentTermLoans(books, null, null).contracts.first().repaymentSnapshot)
        }
        fun contracts(name: String, press: ContractsFreightState.() -> ContractsFreightRequest?) = put(name) { game ->
            val request = requireNotNull(game.contractsState.press())
            val tap = { game.contracts(request) }
            tap
        }
        contracts("money rules") { rulesRequest(WorldRuleModifiers.SANDBOX) }
        contracts("deeper economy") { economyDepthRequest(false) }
        contracts("contract taken on") { acceptRequest(3L) }
        contracts("contract turned down") { declineRequest(3L) }
        contracts("contract given up") { declineRequest(2L) }
        contracts("express cargo") { expressRequest(1L, false) }
        contracts("yard's cargo") { productRequest(1L, ExpressCargoKind.MATERIALS) }
        contracts("yard built") { buildYardRequest(9L) }
        contracts("yard removed") { removeYardRequest(1L) }
        contracts("line freight") { copy(lines = lines.map { it.copy(canSetFreight = true) }).lineFreightRequest(1L, false) }
        // These say nothing of their figures' world: the one on the screen as they are pressed is theirs.
        put("driven run") { game -> { game.forWorld { game.driving.settle(it.world, RUN) } } }
        put("train cars") { game -> { game.forWorld { game.cars.open(it.world, 7L) } } }
    }

    private fun assertUntouched(name: String, game: Game) {
        assertEquals(name, NEW, game.world)
        assertEquals(name, emptyList<Any>(), game.writes)
        assertEquals("$name: it has unsaved changes of nobody's", emptyList<Long>(), game.marked)
        assertEquals("$name: it is told of another world's", emptyList<Long>(), game.told)
    }

    @Test
    fun withNoOtherWorldOpened_everyCommandIsDoneOnce() {
        for ((name, draw) in buttons) {
            val game = Game()
            draw(game)()
            game.run()
            assertEquals(listOf(OLD to name), game.writes)
        }
    }

    @Test
    fun pressedWhileAnotherWorldWaitsToBeOpened_nothingIsDoneInIt() {
        for ((name, draw) in buttons) {
            val game = Game()
            game.switch()
            repeat(2) { draw(game)() }
            game.run()
            assertUntouched(name, game)
        }
    }

    @Test
    fun pressedWhileTheOtherWorldIsBeingPutOnTheScreen_nothingIsDoneInIt() {
        for ((name, draw) in buttons) {
            val game = Game()
            val tap = draw(game)
            var taps = 0
            game.switch(during = { tap(); taps += 1 })
            game.run()
            assertEquals(1, taps)
            assertUntouched(name, game)
        }
    }

    @Test
    fun aPanelStillDrawnOfTheOldWorld_speaksOfItAfterTheSwitchToo() {
        for ((name, draw) in buttons - setOf("driven run", "train cars")) {
            val game = Game()
            val tap = draw(game)
            game.switch()
            game.run()
            tap()
            game.run()
            assertUntouched(name, game)
        }
    }

    @Test
    fun onceTheOtherWorldIsOnTheScreen_itsOwnCommandsAreDone() {
        for ((name, draw) in buttons) {
            val game = Game()
            game.switch()
            game.run()
            draw(game)()
            game.run()
            assertEquals(listOf(NEW to name), game.writes)
        }
    }

    @Test
    fun pressedBeforeTheSwitch_itIsDoneInTheWorldItWasPressedIn() {
        for ((name, draw) in buttons) {
            val game = Game()
            draw(game)()
            game.switch()
            game.run()
            assertEquals(listOf(OLD to name), game.writes)
        }
    }

    @Test
    fun aTapAnotherWorldLeftUndone_isNoAnswerOnItsHeadwayCard() {
        val game = Game()
        val before = game.headways.snapshot.value
        game.switch()
        buttons.getValue("period headway")(game)()
        game.run()
        assertEquals(before.answered, game.headways.snapshot.value.answered)
        assertFalse(game.headways.snapshot.value.refused)
    }

    @Test
    fun theOldWorldsTermLoanQuotes_areNotAskedOfTheNewOne() {
        val game = Game()
        val epoch = game.books.worldEpoch
        game.switch()
        game.forWorld(epoch) { game.economy.requestTermLoanOffers(it.world, LoanQuoteGuard.LOAN_STEP) }
        game.run()
        assertNull(game.economy.termLoanOffers.value)
    }

    /** A line of the same number in the next game keeps the look the player chose there. */
    @Test
    fun puttingALinesOwnTrainsBack_doesNotForgetTheNextGamesChoice() {
        fun chosen() = TrainAppearancePreferenceSnapshot(overridesByLineKey = mapOf("7" to "some-look"))
        fun putBack(game: Game) = game.line.let { line -> game.forWorld(line.worldEpoch) { game.appearances.restoreDefault(line.id) } }
        val game = Game()
        game.looks.saveForSaveRow(chosen(), "row$NEW")
        game.switch()
        putBack(game)
        game.run()
        assertEquals(chosen().overridesByLineKey, game.looks.loadForSaveRow("row$NEW").snapshot.overridesByLineKey)
        // Pressed in that game itself, it is put back.
        putBack(game)
        game.run()
        assertTrue(game.looks.loadForSaveRow("row$NEW").snapshot.isEmpty)
    }

    // MARK: The session

    private val session = StringsAndWiringTestSources.source("GameSession.kt")

    /** The session's functions, each with its name and all of its text. */
    private val functions: List<Pair<String, String>> = run {
        val starts = Regex("""\n    (?:@\w+\s+)?(?:(?:internal|private|suspend|override) )*fun (?:<[^>]*> )?(\w+)\(""").findAll(session).toList()
        starts.mapIndexed { i, start -> start.groupValues[1] to session.substring(start.range.first, starts.getOrNull(i + 1)?.range?.first ?: session.length) }
    }

    private fun function(name: String) = functions.single { it.first == name }.second

    @Test
    fun everyWriteOfTheSessions_isForTheWorldItWasPressedIn() {
        val natives = """GameCoreNative\.(?:set|line(?:Set|Add|Remove)|buy|build|upgrade|demolish|expand|borrow|repay|take|settle)\w*\("""
        val desks = """economyDesk\.(?:set|borrow|repay|take)\w*\(|headwayDesk\.apply\(|trainCarsDesk\.(?:open|press)\(|""" +
            """realLineDesk\.(?:offer|acquire)\(|trainAppearanceDesk\.(?:choose|restoreDefault)\(|manualDriveDesk\.settle\(|""" +
            """commerceDesk\.apply\(|expansionDesk\.apply\(|contractsFreightDesk\.apply\("""
        val write = Regex("$natives|$desks")
        // How fast it runs is the session's, and which stations a landmark is drawn in place of is told anew for every land.
        val notTheGames = Regex("""GameCoreNative\.(?:setSpeed|setSuppressedStations)\(""")
        val writers = functions.mapNotNull { (name, text) ->
            val calls = write.findAll(text).filterNot { notTheGames.matches(it.value) }.toList()
            if (calls.isEmpty()) null else name to text
        }
        assertEquals(
            setOf(
                "offerRealLines", "acquireRealLines", "openTrainCars", "pressTrainCars", "setFares", "setDayPass", "borrowRevolvingLoan",
                "repayRevolvingLoan", "takeTermLoan", "repayTermLoan", "chooseTrainAppearance", "settleDrivenRun", "buyCatalogLine",
                "setLineOperating", "addTrainToLine", "removeTrainFromLine", "setLineHeadway", "setLinePeriodHeadway",
                "changeStationCommerce", "expandStation", "changeContractsFreight",
            ),
            writers.map { it.first }.toSet(),
        )
        for ((name, text) in writers) {
            // Decision 2515: the stations' desks compare the worlds themselves.
            if (name == "changeStationCommerce" || name == "expandStation") {
                assertTrue(name, "apply(ctx.world, worldEpoch, request)" in text)
                continue
            }
            val guard = if (name == "settleDrivenRun") "askGameCore { ctx ->" else "enqueueForWorld"
            assertTrue("$name writes in whatever world is open", text.indexOf(guard) in 0 until write.find(text)!!.range.first)
            assertFalse(name, "enqueueCommand" in text)
        }
    }

    @Test
    fun whatIsPressedOnFigures_saysWhichWorldTheyAreOf() {
        for (name in listOf("setLineOperating", "addTrainToLine", "removeTrainFromLine", "setLineHeadway", "buyCatalogLine", "chooseTrainAppearance")) {
            assertTrue(name, "enqueueForWorld(line.worldEpoch)" in function(name))
        }
        assertTrue("enqueueForWorld(change.worldEpoch)" in function("setLinePeriodHeadway"))
        assertTrue("enqueueForWorld(request.worldEpoch)" in function("changeContractsFreight"))
        for (name in listOf("requestTermLoanOffers", "setFares", "setDayPass", "borrowRevolvingLoan", "repayRevolvingLoan", "takeTermLoan", "repayTermLoan")) {
            assertTrue(name, "worldEpoch: Long) {" in function(name) && "enqueueForWorld(worldEpoch)" in function(name))
        }
        // The figures are read with the open world's count.
        for (name in listOf("refreshCatalogLines", "readLineSummaries", "readStationDetail")) assertTrue(name, "worldEpoch = worldEpoch," in function(name))
        assertTrue("LineHeadwayDesk(worldEpoch = { worldEpoch })" in session)
        assertTrue("FinanceWriteDesk(economyCore) { worldEpoch }" in session)
        val finance = StringsAndWiringTestSources.source("ui/panels/FinanceWriteControls.kt")
        assertEquals("both tabs begin anew in another world", 2, Regex("""\n    key\((?:detail\.worldEpoch|epoch)\) \{""").findAll(finance).count())
        assertTrue("remember(line.id, plan.worldEpoch)" in StringsAndWiringTestSources.source("ui/panels/LineTimetableCard.kt"))
    }

    @Test
    fun theQueueComparesTheWorlds_andTheScreensCountTrailsTheOpenOne() {
        assertTrue("enqueueCommand(forWorldOnly(epoch, { worldEpoch }, block))" in function("enqueueForWorld"))
        assertTrue("epoch: Long = shownWorldEpoch" in function("enqueueForWorld"))
        assertTrue("if (worldEpoch == epoch) ask(ctx) else null" in function("askGameCore"))
        val swap = function("swapActiveWorld")
        val steps = listOf("ctx.world = newWorld", "worldEpoch += 1L", "refreshOperationalTelemetry(", "shownWorldEpoch = worldEpoch").map { swap.indexOf(it) }
        assertTrue("$steps", steps.all { it >= 0 } && steps == steps.sorted())
        assertEquals("told once", 1, Regex("""shownWorldEpoch = """).findAll(swap).count())
        assertEquals("and nowhere else", 2, Regex("""shownWorldEpoch = """).findAll(session).count())
    }

    /** A save asked for in one game is not the next one's under its name, nor is the one kept before a switch. */
    @Test
    fun aSaveIsOfTheGameItWasAskedForIn() {
        assertTrue("enqueueForWorld { ctx ->" in function("saveCurrentGame"))
        for (name in listOf("loadSaveSlot", "startNewWorld")) {
            val text = function(name)
            assertTrue(name, text.indexOf("val leaving = shownWorldEpoch") in 0 until text.indexOf("enqueueWorldLoad("))
            assertTrue(name, "saveFirstAs?.takeIf { worldEpoch == leaving }?.let" in text)
        }
        // Leaving the app saves the game there is, whichever it is.
        assertFalse("forWorldOnly" in function("autosaveIfChanged"))
    }

    /** Read on another thread for one world, a map's timetables are not laid on the next world's. */
    @Test
    fun theAmbientTrainsReadForTheLastWorld_areNotTheNextOnes() {
        val load = function("ensureUnboughtTrafficLoaded")
        assertTrue(load.indexOf("val epoch = worldEpoch") in 0 until load.indexOf("thread("))
        assertTrue(load.indexOf("enqueueForWorld(epoch)") in 0 until load.indexOf("unboughtTrainsRuntime.setTraffic(built)"))
    }

    private companion object {
        const val OLD = 1L
        const val NEW = 2L
        val RUN = DrivenRun(train = 1L, outcome = DrivenRun.Outcome.STOPPED, offset = 0L, lateness = 0L, overspeed = 0L, usedEmergency = false)

        fun line(epoch: Long) = LineSummary(
            index = 0, id = 7L, name = "Line", code = "", colorRgb = -1, isRing = false, isFreight = false, isHighSpeed = false,
            hasRuns = false, isOpenNow = true, stopCount = 2, assignedTrains = 1, activeTrains = 1, lateTrains = 0,
            maxLatenessSeconds = 0, headwayMinutes = 10, currentRiders = 0, waitingAlongLine = 0, todayBoardings = 0,
            todayRevenueCents = 0, todayCostCents = 0, yesterdayBoardings = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0,
            recordedPunctualityPermille = -1, runCount = 0, serviceLevel = ServiceLevelKind.PEAK, worldEpoch = epoch,
        )

        val HEADWAYS: String = listOf("peak", "offPeak", "low").joinToString(
            ",",
            prefix = """{"assignedTrains":4,"currentLevel":"peak","hasFixedTimetable":false,"isPaused":false,"lineId":7,"lineIndex":0,""" +
                """"maxHeadwayMinutes":60,"minHeadwayMinutes":2,"schema":1,"periods":[""",
            postfix = "]}",
        ) { """{"headwayMinutes":6,"hours":[{"endMinute":600,"startMinute":420}],"level":"$it","runsToday":null,"targetHeadwayMinutes":6,"trainsNeeded":4}""" }
    }
}
