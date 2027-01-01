package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.JAPANESE
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2520: the rules, contracts and freight of the bridge's snapshot as
 * the presenter shows them, and what one press becomes. [DEEPER] and
 * [MATERIALS] are what the C interface says of two saves:
 * `ContractsFreightBridgeTests.swift` holds them to it byte for byte.
 */
class ContractsFreightBridgeTest {
    private fun state(json: String = DEEPER, epoch: Long = OPEN): ContractsFreightState =
        requireNotNull(ContractsFreightState.parse(json.toByteArray(), epoch))

    private fun shown(state: ContractsFreightState, language: AdvisorLanguage = TRADITIONAL_CHINESE) =
        ContractsFreightPresenter.present(state.input(), language)

    /** GameCore's side as far as a press can tell: it answers [answer], and only [ContractsFreightAnswer.DONE] changes [now]. */
    private class FakeCore(var now: ContractsFreightState?, var answer: ContractsFreightAnswer = ContractsFreightAnswer.DONE) : ContractsFreightCore {
        val asked = mutableListOf<String>()

        private fun ask(what: String, change: (ContractsFreightState) -> ContractsFreightState): ContractsFreightAnswer {
            asked += what
            if (answer == ContractsFreightAnswer.DONE) now = now?.let(change)
            return answer
        }

        override fun state(world: Long, worldEpoch: Long): ContractsFreightState? = now?.copy(worldEpoch = worldEpoch)

        override fun setRules(world: Long, rules: WorldRuleModifiers) = ask("rules $world $rules") { it.copy(rules = rules) }

        override fun setEconomyDepth(world: Long, enabled: Boolean) = ask("depth $world $enabled") { state ->
            state.copy(economyDepth = if (enabled) EconomyDepth(seed = 1u, regionMultiplier = 1L, startedDay = 4L) else null)
        }

        override fun accept(world: Long, contractId: Long) = ask("accept $world $contractId") { state ->
            val depth = requireNotNull(state.economyDepth)
            state.copy(economyDepth = depth.copy(offer = null, active = depth.active + requireNotNull(depth.offer).copy(acceptedAt = state.second)))
        }

        override fun decline(world: Long, contractId: Long) = ask("decline $world $contractId") { state ->
            val depth = requireNotNull(state.economyDepth)
            state.copy(economyDepth = depth.copy(offer = depth.offer?.takeIf { it.id != contractId }, active = depth.active.filter { it.id != contractId }))
        }

        override fun setExpress(world: Long, stationId: Long, enabled: Boolean) = ask("express $world $stationId $enabled") { state ->
            val freight = requireNotNull(state.freight)
            state.copy(freight = freight.copy(facilities = freight.facilities.map { if (it.station == stationId) it.copy(isExpress = enabled) else it }))
        }

        override fun setProduct(world: Long, stationId: Long, product: ExpressCargoKind) = ask("product $world $stationId $product") { state ->
            val freight = requireNotNull(state.freight)
            state.copy(
                freight = freight.copy(
                    facilities = freight.facilities.map { if (it.station == stationId) it.copy(product = product, isExpress = false) else it },
                ),
                stations = state.stations.map { if (it.id == stationId) it.copy(canSetExpress = product == ExpressCargoKind.GOODS) else it },
            )
        }

        override fun buildYard(world: Long, stationId: Long) = ask("build $world $stationId") { state ->
            val freight = requireNotNull(state.freight)
            state.copy(freight = freight.copy(facilities = freight.facilities + freight.facilities.first().copy(station = stationId, stock = 0L)))
        }

        override fun removeYard(world: Long, stationId: Long) = ask("remove $world $stationId") { state ->
            val freight = requireNotNull(state.freight)
            state.copy(freight = freight.copy(facilities = freight.facilities.filter { it.station != stationId }))
        }

        override fun setLineFreight(world: Long, lineId: Long, isFreight: Boolean) = ask("line $world $lineId $isFreight") { state ->
            state.copy(lines = state.lines.map { if (it.id == lineId) it.copy(isFreight = isFreight) else it })
        }
    }

    // The snapshot

    @Test
    fun aSaveWithTheDeeperEconomyIsReadWhole() {
        val state = state()
        assertEquals(OPEN, state.worldEpoch)
        assertEquals(EconomyMode.MANAGEMENT, state.mode)
        assertEquals(WorldRuleModifiers.STANDARD, state.rules)
        assertFalse(state.rulesAreFixed)

        val depth = requireNotNull(state.economyDepth)
        assertEquals(7u, depth.seed)
        assertEquals(2L, depth.regionMultiplier)
        val offer = requireNotNull(depth.offer)
        assertEquals(GovernmentContractKind.AIRPORT_LINK, offer.kind)
        assertEquals(3L, offer.id)
        assertEquals(1L, offer.airport)
        assertNull(offer.line)
        assertNull(offer.acceptedAt)
        val rural = depth.active.single()
        assertEquals(GovernmentContractKind.RURAL_BRANCH, rural.kind)
        assertEquals("seconds, on its third day", 2L, rural.acceptedDay)
        assertEquals(Money(3_064_300), rural.earned)
        assertEquals(31L, rural.runsToday)
        assertFalse(depth.results.single().succeeded)
        assertEquals(Money(3_064_300), depth.owed)
        assertEquals(Money(500_000), depth.punctualityPaid)

        val freight = requireNotNull(state.freight)
        assertEquals(listOf(true, false), freight.facilities.map { it.isExpress })
        assertEquals(174L, freight.waiting)
        assertEquals(160L, freight.onBoard)
        assertEquals(98L, freight.loads.single().groups.single().loadedHour)
        assertEquals(setOf(1L, 2L), state.contractLineNames.keys)
    }

    @Test
    fun theCardsShowWhatTheSaveHolds() {
        val snapshot = shown(state())
        assertTrue(snapshot.contracts.isDeeperEconomyEnabled)
        assertTrue(snapshot.contracts.hasRoom)
        assertEquals(1, snapshot.contracts.activeCount)
        assertEquals(listOf(3L), snapshot.contracts.offers.map { it.governmentContractId })
        assertEquals(listOf(2L), snapshot.contracts.active.map { it.governmentContractId })
        assertEquals(1, snapshot.contracts.results.size)
        val freight = snapshot.freight
        assertTrue(freight.hasFreight)
        assertEquals(1, freight.activeExpressYardCount)
        assertEquals(160L, freight.expressOnBoardTons)
        val line = freight.lines.single()
        assertEquals("Hill", line.lineName)
        assertEquals(160L, line.carryingTons)
        assertTrue(line.carriesExpress)
        assertEquals("the train's cars came with it", state().lines.single { it.id == 1L }.trains.single().cars * FreightEngine.TONS_PER_CAR, line.capacityTons)
    }

    /** The snapshot has no land: worked out from it, every yard would say no industry is near. */
    @Test
    fun aYardsSupplyIsGameCoresAndNotTheMissingLands() {
        val state = state()
        val supply = state.stations.first { it.id == 1L }.supplyTonsPerDay
        assertTrue(supply > 0L)
        val yard = shown(state).freight.yards.first { it.stationId == 1L }
        assertEquals(supply, yard.dailySupplyTons)
        assertEquals("周圍的工業每天約產出 ${AdvisorText.grouped(supply)} 噸。", yard.dailySupplyText)
        assertEquals("周圍 1600 公尺內沒有工業供貨。", shown(state).freight.yards.first { it.stationId == 2L }.dailySupplyText)
        // One not told is worked out from the land still, and a nonsense figure is none.
        val untold = ContractsFreightPresenter.present(state.input().copy(yardSupplyTons = emptyMap()), ENGLISH)
        assertEquals(0L, untold.freight.yards.first().dailySupplyTons)
        val negative = ContractsFreightPresenter.present(state.input().copy(yardSupplyTons = mapOf(1L to -5L)), ENGLISH)
        assertEquals(0L, negative.freight.yards.first().dailySupplyTons)
    }

    @Test
    fun aGameWithoutTheDeeperEconomyHasNoContractsToPress() {
        val state = state(MATERIALS)
        assertNull(state.economyDepth)
        assertFalse(shown(state).contracts.isDeeperEconomyEnabled)
        assertNull(state.acceptRequest(1))
        assertNull(state.declineRequest(1))
        assertNull("no express there", state.expressRequest(1, true))
        val freight = shown(state).freight
        assertEquals(listOf(4_628L, 5_000L), requireNotNull(state.freight).materials.map { it.tons })
        assertTrue("trains brought more than is kept free", freight.storageRentCents > 0L)
        assertEquals(freight.storageRentCents, freight.yards.sumOf { it.storageRentCents })
        assertEquals(requireNotNull(state.freight).facilities.map { ExpressCargoKind.MATERIALS }, freight.yards.map { it.productKind })
    }

    @Test
    fun aGameWithoutFreightSaysSo() {
        val state = state().copy(freight = null, stations = emptyList(), lines = emptyList())
        assertFalse(shown(state).freight.hasFreight)
        assertEquals("這局遊戲沒有貨運。", shown(state).freight.emptyStateText)
        assertNull(state.isExpress(1))
        assertNull(state.expressRequest(1, true))
        assertNull(state.lineFreightRequest(1, true))
    }

    @Test
    fun anAirportIsNamedAsIosNamesIt() {
        fun titles(english: String, chinese: String): List<String> {
            val json = DEEPER.replace(""""englishName":"Airport"""", """"englishName":"$english"""").replace(""""name":"機場"""", """"name":"$chinese"""")
            return listOf(ENGLISH, TRADITIONAL_CHINESE, JAPANESE).map { shown(state(json), it).contracts.offers.single().title }
        }
        val (english, chinese, japanese) = titles("Taipei Songshan Airport", "台北松山機場")
        assertTrue(english, english.contains("Taipei Songshan Airport"))
        assertTrue(chinese, chinese.contains("台北松山機場"))
        assertTrue(japanese, japanese.contains("台北松山空港"))
        assertTrue("one iOS has no Japanese for keeps its English", titles("Taoyuan Airport Terminal 1", "桃園機場第一航廈")[2].contains("Taoyuan Airport Terminal 1"))
    }

    @Test
    fun theJapaneseAirportsAreIossOwn() {
        val table = listOf("A_C", "D_K", "L_O", "P_S", "T_Z")
            .map { StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_$it.swift") }
            .filter { it.isFile }.flatMap { it.readLines() }.toSet()
        val catalog = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/AirportCatalog.swift").readText()
        val english = Regex("""english: "([^"]+)"""").findAll(catalog).map { it.groupValues[1] }.toSet()
        for ((name, japanese) in ContractsFreightState.JAPANESE_AIRPORTS) {
            assertTrue(name, name in english)
            assertTrue(name, "$name\t$japanese" in table)
        }
        for (name in english - ContractsFreightState.JAPANESE_AIRPORTS.keys) assertTrue("$name has a Japanese name now", table.none { it.startsWith("$name\t") })
    }

    @Test
    fun whatIsNotTheSnapshotIsNull() {
        assertNull(ContractsFreightState.parse(null, OPEN))
        val bad = listOf(
            "", "null", "[]", "{}", DEEPER.dropLast(1), DEEPER.replace("\"schema\":1", "\"schema\":2"),
            DEEPER.replace("\"noCosts\":false", "\"noCosts\":0"), DEEPER.replace("\"noCosts\":false,", ""),
            DEEPER.replace("\"revenueMultiplierPermille\":1000", "\"revenueMultiplierPermille\":1000.5"),
            DEEPER.replace("\"economyDepth\":true", "\"economyDepth\":false"), DEEPER.replace("\"mode\":\"management\"", "\"mode\":\"other\""),
            DEEPER.replace("\"seed\":7", "\"seed\":-1"), DEEPER.replace("\"seed\":7", "\"seed\":4294967296"),
            DEEPER.replace("\"kind\":\"airportLink\"", "\"kind\":\"other\""), DEEPER.replace("\"stock\":174", "\"stock\":175"),
            DEEPER.replace("\"stock\":174", "\"stock\":-174"),
            DEEPER.replace(",\"yardPrice\":15000000", ""), DEEPER.replace("\"outsideConnections\":false,", ""),
            DEEPER.replace("\"sellsOutside\":false,", ""),
        )
        for (json in bad) {
            assertFalse("the sample was changed", json == DEEPER)
            assertNull(json.take(80), ContractsFreightState.parse(json.toByteArray(), OPEN))
        }
        assertNotNull("the largest seed", ContractsFreightState.parse(DEEPER.replace("\"seed\":7", "\"seed\":4294967295").toByteArray(), OPEN))
        // More than one on offer in a month is not this game's.
        val offer = requireNotNull(Regex(""""offers":\[(\{[^}]*\})]""").find(DEEPER)).groupValues[1]
        assertNull(ContractsFreightState.parse(DEEPER.replace("[$offer]", "[$offer,$offer]").toByteArray(), OPEN))
        assertNull(requireNotNull(ContractsFreightState.parse(DEEPER.replace("[$offer]", "[]").toByteArray(), OPEN)).economyDepth?.offer)
    }

    // The presses

    @Test
    fun aPressIsMadeOnlyOfWhatIsShown() {
        val state = state()
        assertEquals(ContractsFreightRequest.Accept(OPEN, 3), state.acceptRequest(3))
        assertNull("in hand already", state.acceptRequest(2))
        assertEquals(ContractsFreightRequest.Decline(OPEN, 3, shownInHand = false), state.declineRequest(3))
        assertEquals(ContractsFreightRequest.Decline(OPEN, 2, shownInHand = true), state.declineRequest(2))
        assertNull("done with", state.declineRequest(1))
        assertEquals(ContractsFreightRequest.SetExpress(OPEN, 1, shown = true, enabled = false), state.expressRequest(1, false))
        assertNull(state.expressRequest(9, true))
        assertNull("a train is on it", state.lineFreightRequest(1, false))
        assertNull(state.lineFreightRequest(9, true))
        assertEquals(ContractsFreightRequest.SetRules(OPEN, state.rules, WorldRuleModifiers.SANDBOX), state.rulesRequest(WorldRuleModifiers.SANDBOX))
        assertNull("a scenario's", state.copy(rulesAreFixed = true).rulesRequest(WorldRuleModifiers.SANDBOX))
        assertEquals(ContractsFreightRequest.BuildYard(OPEN, 9, Money(15_000_000)), state.buildYardRequest(9))
        assertNull("there is one", state.buildYardRequest(1))
        assertEquals(ContractsFreightRequest.RemoveYard(OPEN, 1), state.removeYardRequest(1))
        assertNull("there is none", state.removeYardRequest(9))
        assertNull("no freight", state.copy(freight = null).buildYardRequest(9))
    }

    /** Decision 2534: iOS's `setFreightProductAtSelectedStation`, in a game with building materials. */
    @Test
    fun aYardsCargoIsChosenOnce_andOnlyWithBuildingMaterials() {
        val state = state(MATERIALS)
        assertEquals(ExpressCargoKind.MATERIALS, state.product(1))
        assertEquals(
            ContractsFreightRequest.SetProduct(OPEN, 1, shown = ExpressCargoKind.MATERIALS, product = ExpressCargoKind.GOODS),
            state.productRequest(1, ExpressCargoKind.GOODS),
        )
        assertNull("it sends them already", state.productRequest(1, ExpressCargoKind.MATERIALS))
        assertNull("no yard", state.productRequest(9, ExpressCargoKind.GOODS))
        assertNull("no building materials", state().productRequest(1, ExpressCargoKind.MATERIALS))
        assertNull("no freight", state.copy(freight = null).productRequest(1, ExpressCargoKind.GOODS))
        assertEquals(listOf(false, true), state.stations.map { it.sellsOutside })
        assertTrue(state.outsideConnections)
        assertFalse(state().outsideConnections || state().stations.any { it.sellsOutside })
    }

    /** GameCore would turn the yard back to goods, and lose three fifths of what waits there. */
    @Test
    fun expressPressedJustAfterBuildingMaterials_doesNotUndoThem() {
        val before = withMaterials().let { it.copy(freight = it.freight?.copy(facilities = it.freight.facilities.map { yard -> yard.copy(isExpress = false) })) }
        val materials = requireNotNull(before.productRequest(1, ExpressCargoKind.MATERIALS))
        val express = requireNotNull(before.expressRequest(1, true))
        val core = FakeCore(before)
        val desk = ContractsFreightDesk(core)
        assertEquals(ContractsFreightAnswer.DONE, desk.apply(WORLD, OPEN, materials))
        assertNull(desk.apply(WORLD, OPEN, express))
        assertEquals(listOf("product 42 1 MATERIALS"), core.asked)
    }

    /** [DEEPER] with building materials turned on: a yard there may send either cargo, or express. */
    private fun withMaterials(epoch: Long = OPEN) = state(DEEPER.replace("\"buildingMaterials\":false", "\"buildingMaterials\":true"), epoch)

    /** iOS turns it on for a managed company only, and off anywhere but in a scenario. */
    @Test
    fun theDeeperEconomyIsPressedWhereIosLetsIt() {
        val on = state()
        val off = state(MATERIALS)
        assertEquals(ContractsFreightRequest.SetEconomyDepth(OPEN, shown = true, enabled = false), on.economyDepthRequest(false))
        assertEquals(ContractsFreightRequest.SetEconomyDepth(OPEN, shown = false, enabled = true), off.economyDepthRequest(true))
        assertNull("it is on", on.economyDepthRequest(true))
        assertNull("it is off", off.economyDepthRequest(false))
        assertNull(off.copy(mode = EconomyMode.FREE).economyDepthRequest(true))
        assertNotNull(on.copy(mode = EconomyMode.FREE).economyDepthRequest(false))
        for (state in listOf(on, off)) assertNull(state.copy(rulesAreFixed = true).economyDepthRequest(state.economyDepth == null))
    }

    /** iOS's `economyDepthHoldsSomething`: each of the three things alone is asked about. */
    @Test
    fun turningItOffIsAskedAboutWhenSomethingIsLost() {
        val state = state()
        val freight = requireNotNull(state.freight)
        val bare = state.copy(
            economyDepth = requireNotNull(state.economyDepth).copy(active = emptyList(), owed = Money.ZERO),
            freight = freight.copy(facilities = freight.facilities.map { it.copy(isExpress = false) }),
        )
        assertFalse("an offer alone is not held", bare.economyDepthHoldsSomething)
        assertTrue(bare.copy(freight = freight).economyDepthHoldsSomething)
        assertTrue(bare.copy(economyDepth = requireNotNull(bare.economyDepth).copy(owed = Money(1))).economyDepthHoldsSomething)
        assertTrue(bare.copy(economyDepth = requireNotNull(bare.economyDepth).copy(active = state.economyDepth.active)).economyDepthHoldsSomething)
        assertFalse(state(MATERIALS).economyDepthHoldsSomething)
    }

    /** Every kind of press, on lines with no train. */
    private fun every(state: ContractsFreightState): List<ContractsFreightRequest> {
        val free = state.copy(lines = state.lines.map { it.copy(canSetFreight = true) })
        return listOfNotNull(
            free.rulesRequest(WorldRuleModifiers.SANDBOX), free.economyDepthRequest(false), free.acceptRequest(3), free.declineRequest(3),
            free.declineRequest(2), free.expressRequest(1, false), free.buildYardRequest(9), free.removeYardRequest(1), free.lineFreightRequest(1, false),
            free.productRequest(1, ExpressCargoKind.MATERIALS),
        ).also { assertEquals(10 to 9, it.size to it.map { press -> press::class }.toSet().size) }
    }

    @Test
    fun eachPressAsksGameCoreOnce() {
        val asked = every(withMaterials()).map { request ->
            val core = FakeCore(withMaterials())
            assertEquals(ContractsFreightAnswer.DONE, ContractsFreightDesk(core).apply(WORLD, OPEN, request))
            core.asked.single()
        }
        assertEquals(
            listOf(
                "rules 42 ${WorldRuleModifiers.SANDBOX}", "depth 42 false", "accept 42 3", "decline 42 3", "decline 42 2",
                "express 42 1 false", "build 42 9", "remove 42 1", "line 42 1 false", "product 42 1 MATERIALS",
            ),
            asked,
        )
    }

    /** A card of the game before asks nothing of the one now open, whose contract, station or line of that number is another. */
    @Test
    fun aPressOfAnotherWorldAsksNothing() {
        for (request in every(withMaterials(epoch = OPEN - 1))) {
            val core = FakeCore(withMaterials())
            assertNull(ContractsFreightDesk(core).apply(WORLD, OPEN, request))
            assertTrue(core.asked.isEmpty())
        }
    }

    /** The same press twice, before the card is drawn again, asks once. */
    @Test
    fun aSecondTapAsksNothing() {
        for (request in every(withMaterials())) {
            val core = FakeCore(withMaterials())
            val desk = ContractsFreightDesk(core)
            assertEquals(ContractsFreightAnswer.DONE, desk.apply(WORLD, OPEN, request))
            assertNull("$request", desk.apply(WORLD, OPEN, request))
            assertEquals(1, core.asked.size)
        }
    }

    /** GameCore's one command turns an offer down or gives up what is in hand: the old card's button must not do the other. */
    @Test
    fun turningDownAnOldOfferDoesNotGiveUpTheContractJustTaken() {
        val state = state()
        val core = FakeCore(state)
        val desk = ContractsFreightDesk(core)
        val turnDown = requireNotNull(state.declineRequest(3))
        assertEquals(ContractsFreightAnswer.DONE, desk.apply(WORLD, OPEN, requireNotNull(state.acceptRequest(3))))
        assertNull(desk.apply(WORLD, OPEN, turnDown))
        assertEquals(listOf("accept 42 3"), core.asked)
        val fresh = requireNotNull(desk.state(WORLD, OPEN))
        assertEquals(ContractsFreightAnswer.DONE, desk.apply(WORLD, OPEN, requireNotNull(fresh.declineRequest(3))))
    }

    /** A yard is not paid for at a price the button did not say. */
    @Test
    fun aYardPricedAnewSinceIsNotBuilt() {
        val request = requireNotNull(state().buildYardRequest(9))
        val core = FakeCore(state().copy(yardPrice = Money(22_500_000)))
        assertNull(ContractsFreightDesk(core).apply(WORLD, OPEN, request))
        assertTrue(core.asked.isEmpty())
    }

    @Test
    fun aRefusalIsToldAsGameCoreGaveIt() {
        for (answer in ContractsFreightAnswer.entries) {
            assertEquals(answer, ContractsFreightAnswer.of(answer.status))
            val core = FakeCore(state(), answer)
            assertEquals(answer, ContractsFreightDesk(core).apply(WORLD, OPEN, requireNotNull(state().acceptRequest(3))))
        }
        assertEquals(ContractsFreightAnswer.FAILED, ContractsFreightAnswer.of(-1))
        assertEquals("no world is open", ContractsFreightAnswer.FAILED, ContractsFreightDesk(FakeCore(null)).apply(WORLD, OPEN, requireNotNull(state().acceptRequest(3))))
    }

    /** The numbers are one list in Swift, C and Kotlin. */
    @Test
    fun theStatusesAreTheInterfacesOwn() {
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/ContractsFreightBridge.swift").readText()
        for ((c, s, kotlin) in listOf(
            Triple("RG_STATUS_CONTRACTS_FULL", "rgStatusContractsFull", GameCoreNative.STATUS_CONTRACTS_FULL),
            Triple("RG_STATUS_NOT_ENABLED", "rgStatusNotEnabled", GameCoreNative.STATUS_NOT_ENABLED),
            Triple("RG_STATUS_TRAIN_ON_LINE", "rgStatusTrainOnLine", GameCoreNative.STATUS_TRAIN_ON_LINE),
        )) {
            assertTrue(c, header.contains("#define $c $kotlin\n"))
            assertTrue(s, swift.contains("public let $s: Int32 = $kotlin\n"))
        }
        // Decision 2534: what a yard sends, by number.
        assertTrue(header.contains("#define RG_FREIGHT_GOODS ${GameCoreNative.FREIGHT_GOODS}\n"))
        assertTrue(header.contains("#define RG_FREIGHT_MATERIALS ${GameCoreNative.FREIGHT_MATERIALS}\n"))
        assertTrue(swift.contains("kind: CargoKind = product == ${GameCoreNative.FREIGHT_GOODS} ? .goods : .materials"))
    }

    internal companion object {
        const val WORLD = 42L

        /** The world the app has open: the third it opened. */
        const val OPEN = 3L

        /** `v131-economy-depth.json` with an airport link on offer. */
        const val DEEPER =
            """{"contractAirports":[{"englishName":"Airport","id":1,"name":"機場"}],"contractLines":[{"days":[{"day":3,"profit":-15865300}],"id":1,"name":"Hill"},{"days":[{"day":3,"profit":-6128500}],"id":2,"name":"People"}],"contracts":{"active":[{"acceptedAt":172800,"airport":null,"earned":3064300,"id":2,"kind":"ruralBranch","line":2,"offeredDay":2,"progress":1,"reward":1800000000,"runsToday":31,"shortDays":0}],"capacity":2,"nextID":4,"offers":[{"acceptedAt":null,"airport":1,"earned":0,"id":3,"kind":"airportLink","line":null,"offeredDay":4,"progress":0,"reward":1500000000,"runsToday":0,"shortDays":0}],"owed":3064300,"paid":0,"punctualityPaid":500000,"regionMultiplier":2,"results":[{"contract":{"acceptedAt":600,"airport":null,"earned":0,"id":1,"kind":"lowEmission","line":1,"offeredDay":0,"progress":0,"reward":3000000000,"runsToday":0,"shortDays":0},"day":1,"succeeded":false}],"seed":7,"startedDay":3},"economyDepth":true,"exportRevenueToday":0,"freight":{"buildingMaterials":false,"delivered":8666,"exported":0,"exportedToday":0,"facilities":[{"express":true,"product":"goods","station":1,"stock":174},{"express":false,"product":"goods","station":2,"stock":0}],"lastShort":[],"loads":[{"groups":[{"kind":"goods","loadedHour":98,"origin":1,"tons":160}],"train":1}],"lost":0,"materials":[],"materialsLost":0,"materialsReceived":0,"materialsSupplied":0,"materialsUsed":0,"pendingExport":0,"pendingRevenue":0,"produced":9000,"spilled":0},"freightRevenueToday":4345600,"lines":[{"canSetFreight":false,"id":1,"isFreight":true,"name":"Hill","trainCount":1,"trains":[{"cars":4,"id":1}]},{"canSetFreight":false,"id":2,"isFreight":false,"name":"People","trainCount":1,"trains":[]}],"mode":"management","outsideConnections":false,"rules":{"constructionCostMultiplierPermille":1000,"maintenanceCostMultiplierPermille":1000,"misbuildRefundPermille":750,"misbuildRefundWindowSeconds":0,"noCosts":false,"noVehicleRetirement":false,"revenueMultiplierPermille":1000},"rulesAreFixed":false,"schema":1,"second":352860,"stations":[{"canSetExpress":true,"id":1,"name":"Low","sellsOutside":false,"supplyTonsPerDay":8000,"x":20000,"y":100000},{"canSetExpress":true,"id":2,"name":"High","sellsOutside":false,"supplyTonsPerDay":0,"x":100000,"y":100000}],"yardPrice":15000000}"""

        /** `v127-freight-export.json`: building materials, and no deeper economy. */
        const val MATERIALS =
            """{"contractAirports":[],"contractLines":[],"contracts":null,"economyDepth":false,"exportRevenueToday":9600000,"freight":{"buildingMaterials":true,"delivered":22228,"exported":1600,"exportedToday":800,"facilities":[{"express":false,"product":"materials","station":1,"stock":1680},{"express":false,"product":"materials","station":2,"stock":0}],"lastShort":[],"loads":[],"lost":0,"materials":[{"byTrain":4508,"station":1,"tons":4628},{"byTrain":5000,"station":2,"tons":5000}],"materialsLost":16640,"materialsReceived":24828,"materialsSupplied":1440,"materialsUsed":0,"pendingExport":0,"pendingRevenue":4305000,"produced":31141,"spilled":7233},"freightRevenueToday":105412400,"lines":[{"canSetFreight":false,"id":1,"isFreight":true,"name":"Goods","trainCount":1,"trains":[{"cars":4,"id":1}]}],"mode":"management","outsideConnections":true,"rules":{"constructionCostMultiplierPermille":1000,"maintenanceCostMultiplierPermille":1000,"misbuildRefundPermille":750,"misbuildRefundWindowSeconds":0,"noCosts":false,"noVehicleRetirement":false,"revenueMultiplierPermille":1000},"rulesAreFixed":false,"schema":1,"second":131400,"stations":[{"canSetExpress":false,"id":1,"name":"Inland","sellsOutside":false,"supplyTonsPerDay":20000,"x":400000,"y":100000},{"canSetExpress":false,"id":2,"name":"Edge","sellsOutside":true,"supplyTonsPerDay":200,"x":960000,"y":100000}],"yardPrice":15000000}"""
    }
}
