package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2534: the money rules and the deeper economy chosen before a game
 * begins, as on iOS: given to the world just made and to no other, kept on the
 * device, and never half given.
 */
class NewGameOptionsTest {
    private val chosen = NewGameOptions(WorldRuleModifiers.SANDBOX, economyDepth = true)

    /** What is asked of the world just made. */
    private class Core(
        private val rules: ContractsFreightAnswer = ContractsFreightAnswer.DONE,
        private val depth: ContractsFreightAnswer = ContractsFreightAnswer.DONE,
    ) : ContractsFreightCore {
        val asked = mutableListOf<String>()
        val freed = mutableListOf<Long>()

        override fun setRules(world: Long, rules: WorldRuleModifiers) = this.rules.also { asked += "rules $world $rules" }
        override fun setEconomyDepth(world: Long, enabled: Boolean) = depth.also { asked += "depth $world $enabled" }
        override fun state(world: Long, worldEpoch: Long): ContractsFreightState? = error("not asked")
        override fun accept(world: Long, contractId: Long) = error("not asked")
        override fun decline(world: Long, contractId: Long) = error("not asked")
        override fun setExpress(world: Long, stationId: Long, enabled: Boolean) = error("not asked")
        override fun setProduct(world: Long, stationId: Long, product: ExpressCargoKind) = error("not asked")
        override fun buildYard(world: Long, stationId: Long) = error("not asked")
        override fun removeYard(world: Long, stationId: Long) = error("not asked")
        override fun setLineFreight(world: Long, lineId: Long, isFreight: Boolean) = error("not asked")

        fun begin(options: NewGameOptions, world: Long? = WORLD, managementMode: Boolean = true) =
            options.begin(world, managementMode, core = this, free = { freed += it })
    }

    // The world just made

    @Test
    fun aManagedGameBeginsByBoth_inIossOrder() {
        val core = Core()
        assertEquals(WORLD, core.begin(chosen))
        assertEquals(listOf("rules 7 ${WorldRuleModifiers.SANDBOX}", "depth 7 true"), core.asked)
        assertTrue(core.freed.isEmpty())
    }

    @Test
    fun theStandardGameIsBegunAsItWas() {
        val core = Core()
        assertEquals(WORLD, core.begin(NewGameOptions()))
        assertTrue(core.asked.isEmpty())
    }

    /** iOS's "Deeper economy needs management mode": the rules still count, the choice is kept for the next managed game. */
    @Test
    fun freePlayHasTheRules_andNoDeeperEconomy() {
        val core = Core(depth = ContractsFreightAnswer.NEEDS_MANAGEMENT)
        assertEquals(WORLD, core.begin(chosen, managementMode = false))
        assertEquals(listOf("rules 7 ${WorldRuleModifiers.SANDBOX}"), core.asked)
        assertTrue(chosen.hasEconomyDepth(managementMode = true))
    }

    /** A game never begins by other rules than were chosen; its world is let go of. */
    @Test
    fun aRefusedWorldIsFreed_andNotOpened() {
        for (core in listOf(Core(rules = ContractsFreightAnswer.LOCKED), Core(depth = ContractsFreightAnswer.FAILED))) {
            assertNull(core.begin(chosen))
            assertEquals(listOf(WORLD), core.freed)
        }
        for (none in listOf(null, 0L)) {
            val core = Core()
            assertNull(core.begin(chosen, world = none))
            assertTrue(core.asked.isEmpty() && core.freed.isEmpty())
        }
    }

    // What is kept

    @Test
    fun theChoicesAreReadBackAsTheyWereKept() {
        val custom = WorldRuleModifiers(
            noVehicleRetirement = true, revenueMultiplierPermille = 1_250L, constructionCostMultiplierPermille = 0L,
            maintenanceCostMultiplierPermille = 500L, misbuildRefundWindowSeconds = 86_400L, misbuildRefundPermille = 300L,
        )
        for (rules in WorldRulePreset.entries.mapNotNull { it.modifiers } + custom) {
            for (depth in listOf(false, true)) assertEquals(NewGameOptions(rules, depth), NewGameOptions.parse(NewGameOptions(rules, depth).toText()))
        }
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/NewGame.swift").readText()
        for (key in listOf("worldRules", "economyDepth")) {
            assertTrue(key, "\"$key\":" in chosen.toText() && "forKey: .$key)" in swift)
        }
    }

    @Test
    fun whatCannotBeReadIsTheStandardGames() {
        for (text in listOf(null, "", "null", "[]", "{}", "{\"worldRules\":", "{\"worldRules\":3}", "{\"economyDepth\":1}")) {
            assertEquals("$text", NewGameOptions(), NewGameOptions.parse(text))
        }
        assertEquals("one bad part leaves the other", NewGameOptions(economyDepth = true), NewGameOptions.parse("{\"worldRules\":[],\"economyDepth\":true}"))
        val wild = NewGameOptions.parse("{\"worldRules\":{\"revenueMultiplierPermille\":999999}}")
        assertEquals("brought into its range", 3_000L, wild.worldRules.revenueMultiplierPermille)
    }

    // The card

    @Test
    fun aSecondTapOnTheSameCardChangesNothingBack() {
        val kept = mutableListOf<NewGameOptions>()
        val editing = NewGameOptionsEditing(NewGameOptions(), kept::add)
        val shown = editing.options
        repeat(2) { editing.choose(shown, shown.copy(economyDepth = !shown.economyDepth)) }
        assertEquals(NewGameOptions(economyDepth = true), editing.options)
        // Nor does a rule pressed on the card as it was before undo the switch.
        editing.choose(shown, shown.copy(worldRules = WorldRuleModifiers.SANDBOX))
        assertTrue(editing.options.economyDepth)
        editing.choose(editing.options, editing.options.copy(worldRules = WorldRuleModifiers.SANDBOX))
        assertEquals(chosen, editing.options)
        editing.choose(editing.options, editing.options)
        assertEquals("kept once for each change", listOf(NewGameOptions(economyDepth = true), chosen), kept)
    }

    @Test
    fun theCardSaysWhatTheGameWillHave() {
        val managed = chosen.card(WorldRulePreset.SANDBOX, managementMode = true, language = TRADITIONAL_CHINESE)
        assertEquals("沙盒（無成本）", managed.presetTitle)
        assertTrue(managed.economyDepthEnabled)
        assertNotNull("easier rules count no achievements", managed.uncountedWarning)
        assertNull(managed.fixedNotice)
        val free = chosen.card(WorldRulePreset.SANDBOX, managementMode = false, language = ENGLISH)
        assertFalse(free.economyDepthEnabled)
        assertEquals("Deeper economy needs management mode.", free.economyDepthDescription)
        assertEquals("自訂", NewGameOptions().card(WorldRulePreset.CUSTOM, true, TRADITIONAL_CHINESE).presetTitle)
    }

    // The wiring

    private fun source(path: String) = StringsAndWiringTestSources.source(path)

    @Test
    fun theChoicesStandAboveTheMaps_andGoWithTheNewGameOnly() {
        val saves = source("ui/panels/InteractivePanels.kt").substringAfter("fun SettingsSavesPanelContent(").substringBefore("\n}\n")
        val steps = listOf(
            "onStartFreshDemo(demoTitle)", "newGameManaged = false", "NewGameOptionsLeaf(managementMode = newGameManaged)",
            "onStartTaiwanNewGame(taiwanTitle, newGameManaged)", "RegionPickerSection(",
        ).map { saves.indexOf(it) }
        assertTrue("$steps", steps.all { it >= 0 } && steps == steps.sorted())

        val screen = source("GameScreen.kt")
        assertTrue("LocalNewGameOptions provides newGameOptions," in screen)
        assertTrue("miniMapPrefs?.loadNewGameOptions()" in screen && "miniMapPrefs?.saveNewGameOptions(it)" in screen)
        assertEquals("as pressed, not as they are once the question is answered", 1, screen.split("options = request.options,").size - 1)

        val session = source("GameSession.kt")
        assertTrue("options.begin(GameCoreNative.createTaiwanNewWorld(managementMode), managementMode)" in session)
        assertTrue("options.begin(GameCoreNative.createRegionNewWorld(regionId, managementMode), managementMode)" in session)
        assertFalse("options" in session.substringAfter("fun startFreshDemo(").substringBefore("\n    }\n"))

        val leaf = source("ui/panels/ContractsFreightLeaves.kt").substringAfter("fun NewGameOptionsLeaf(").substringBefore("\n}\n")
        assertTrue("onToggleEconomyDepth = if (managementMode) {" in leaf)
        assertFalse("it never touches the open game", "LocalContractsFreight" in leaf || "editing.request" in leaf)
    }

    private companion object {
        const val WORLD = 7L
    }
}
