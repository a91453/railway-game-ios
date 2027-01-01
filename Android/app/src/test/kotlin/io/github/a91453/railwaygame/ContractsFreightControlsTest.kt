package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AdvisorLanguage.ENGLISH
import io.github.a91453.railwaygame.AdvisorLanguage.JAPANESE
import io.github.a91453.railwaygame.AdvisorLanguage.TRADITIONAL_CHINESE
import io.github.a91453.railwaygame.ui.panels.CONTRACTS_FEEDBACK_KINDS
import io.github.a91453.railwaygame.ui.panels.FREIGHT_YARD_FEEDBACK_KINDS
import io.github.a91453.railwaygame.ui.panels.LINE_FREIGHT_FEEDBACK_KINDS
import io.github.a91453.railwaygame.ui.panels.WORLD_RULES_FEEDBACK_KINDS
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Decision 2527: what the cards of the money rules, the deeper economy, the
 * contracts and freight let the player change, what is said of it in iOS's
 * words, and where the panels show them.
 */
class ContractsFreightControlsTest {
    private val deeper = state(ContractsFreightBridgeTest.DEEPER)
    private val materials = state(ContractsFreightBridgeTest.MATERIALS)

    private fun state(json: String) = requireNotNull(ContractsFreightState.parse(json.toByteArray(), OPEN))

    private fun rulesOf(request: ContractsFreightRequest?) = (request as ContractsFreightRequest.SetRules).rules

    private fun withRules(rules: WorldRuleModifiers) = deeper.copy(rules = rules)

    // The money rules

    @Test
    fun aPresetIsChosenOnce_andCustomKeepsTheRulesThereAre() {
        val editor = WorldRulesEditor(deeper, picksCustom = false)
        assertEquals(WorldRulePreset.STANDARD, editor.preset)
        assertNull("it has them", editor.choose(WorldRulePreset.STANDARD))
        assertEquals(WorldRuleModifiers.SANDBOX, rulesOf(editor.choose(WorldRulePreset.SANDBOX)))
        assertEquals(WorldRuleModifiers.FORGIVING_BUILDER, rulesOf(editor.choose(WorldRulePreset.FORGIVING_BUILDER)))
        assertNull(editor.choose(WorldRulePreset.CUSTOM))
        assertTrue("a preset's rules are not set one by one", editor.controls(ENGLISH).isEmpty())
        val custom = editor.copy(picksCustom = true)
        assertEquals(WorldRulePreset.CUSTOM, custom.preset)
        assertEquals(5, custom.controls(ENGLISH).size)
        assertEquals("rules of no preset are custom by themselves", WorldRulePreset.CUSTOM, WorldRulesEditor(withRules(CUSTOM), false).preset)
    }

    @Test
    fun eachControlChangesItsOwnRuleOnly() {
        val rules = CUSTOM.copy(misbuildRefundWindowSeconds = 60L)
        val controls = WorldRulesEditor(withRules(rules), false).controls(ENGLISH)
        fun switch(label: String) = controls.filterIsInstance<WorldRuleControl.Switch>().first { it.label == label }
        fun press(label: String, text: String) =
            rulesOf(controls.filterIsInstance<WorldRuleControl.Choices>().first { it.label == label }.options.first { it.text == text }.request)
        assertEquals(rules.copy(noCosts = true), rulesOf(switch("Everything is free").request))
        assertEquals(rules.copy(misbuildRefundWindowSeconds = 0L), rulesOf(switch("Refund for building by mistake").request))
        assertEquals(rules.copy(revenueMultiplierPermille = 2_000L), press("Income", "200%"))
        assertEquals(rules.copy(constructionCostMultiplierPermille = 0L), press("Building and buying", "Free"))
        assertEquals(rules.copy(maintenanceCostMultiplierPermille = 500L), press("Running and upkeep", "50%"))
        assertEquals(rules.copy(misbuildRefundWindowSeconds = 86_400L), press("Refund within (game time)", "1 day"))
        for (control in controls.filterIsInstance<WorldRuleControl.Choices>()) {
            assertEquals(control.label, 1, control.options.count { it.selected })
            for (option in control.options) assertEquals(option.text, option.selected, option.request == null)
        }
    }

    /** Free of costs there is no price to set; without a refund, no time for it. */
    @Test
    fun onlyTheRulesThatCountAreOffered() {
        fun labels(rules: WorldRuleModifiers) = WorldRulesEditor(withRules(rules), true).controls(ENGLISH).map { it.label }
        assertEquals(listOf("Everything is free", "Income"), labels(WorldRuleModifiers.SANDBOX))
        assertFalse("Refund within (game time)" in labels(WorldRuleModifiers.STANDARD))
        assertEquals("Refund within (game time)", labels(WorldRuleModifiers.FORGIVING_BUILDER).last())
    }

    @Test
    fun theRefundIsTurnedOnAsIosTurnsItOn() {
        assertEquals(WorldRuleModifiers.FORGIVING_BUILDER, WorldRuleModifiers.STANDARD.refunding(true))
        assertEquals(WorldRuleModifiers.STANDARD, WorldRuleModifiers.FORGIVING_BUILDER.refunding(false))
        assertTrue(WorldRuleModifiers.STANDARD.copy(misbuildRefundPermille = 0L).refunding(true).refundsMisbuilds())
    }

    @Test
    fun aScenariosRulesAreNotChanged() {
        val editor = WorldRulesEditor(deeper.copy(rulesAreFixed = true), picksCustom = true)
        assertTrue(WorldRulePreset.entries.all { editor.choose(it) == null })
        assertTrue(editor.controls(ENGLISH).isEmpty())
    }

    // The yards and the lines

    @Test
    fun aStationWithoutAYardIsOfferedOne_atTheWorldsPrice() {
        val control = requireNotNull(StationFreightControl.of(deeper, 9L, ENGLISH))
        assertEquals(ContractsFreightRequest.BuildYard(OPEN, 9L, Money(15_000_000L)), control.build)
        assertEquals("Build Freight Yard NT$ 150,000", control.buildTitle)
        assertNull(control.yard)
        assertNull(control.remove)
        assertNull(control.express)
        val dearer = requireNotNull(StationFreightControl.of(deeper.copy(yardPrice = Money(22_500_000L)), 9L, TRADITIONAL_CHINESE))
        assertEquals("蓋貨運場 NT$ 225,000", dearer.buildTitle)
        assertEquals(22_500_000L, dearer.priceCents)
    }

    @Test
    fun aYardCanBeTakenAway_andSendExpressOnlyWithTheDeeperEconomy() {
        val yard = requireNotNull(StationFreightControl.of(deeper, 1L, ENGLISH))
        assertNull(yard.build)
        assertEquals(ContractsFreightRequest.RemoveYard(OPEN, 1L), yard.remove)
        assertEquals(true, yard.isExpress)
        assertEquals(ContractsFreightRequest.SetExpress(OPEN, 1L, shown = true, enabled = false), yard.express)
        assertEquals("174 t waiting (up to 2,000 t)", requireNotNull(yard.yard).waitingText)
        val plain = requireNotNull(StationFreightControl.of(materials, 1L, ENGLISH))
        assertNotNull(plain.remove)
        assertTrue(plain.rentLabel.isNotBlank() && requireNotNull(plain.yard).storageRentText != null)
        assertNull(plain.express)
        assertNull(plain.isExpress)
        assertNull("no freight, no card", StationFreightControl.of(deeper.copy(freight = null), 1L, ENGLISH))
    }

    @Test
    fun aLineIsSwitchedOnceThereIsAYardAndNoTrainOnIt() {
        val busy = requireNotNull(LineFreightControl.of(deeper, 1L, ENGLISH))
        assertEquals(true, busy.isFreight)
        assertNull(busy.change)
        assertTrue(busy.note, busy.note.startsWith("Carrying 160 t of 160 t on 1 train.\nTake this line's trains off first"))

        val free = deeper.copy(lines = deeper.lines.map { it.copy(canSetFreight = true, trainCount = 0, trains = emptyList()) })
        val freight = requireNotNull(LineFreightControl.of(free, 1L, ENGLISH))
        assertEquals(ContractsFreightRequest.SetLineFreight(OPEN, 1L, shown = true, isFreight = false), freight.change)
        assertEquals("Carrying 0 t of 0 t on 0 trains.", freight.note)
        val passengers = requireNotNull(LineFreightControl.of(free, 2L, ENGLISH))
        assertEquals(ContractsFreightRequest.SetLineFreight(OPEN, 2L, shown = false, isFreight = true), passengers.change)
        assertTrue(passengers.note, passengers.note.startsWith("Nobody rides a freight line: its trains, 40 t a car"))

        // Before the first yard, what to do; a freight line whose yards are gone can still go back.
        val noYards = free.copy(freight = requireNotNull(free.freight).copy(facilities = emptyList()))
        val hint = requireNotNull(LineFreightControl.of(noYards, 2L, ENGLISH))
        assertNull(hint.isFreight)
        assertNull(hint.change)
        assertEquals(true, requireNotNull(LineFreightControl.of(noYards, 1L, ENGLISH)).isFreight)
        assertNull("a line opened since", LineFreightControl.of(deeper, 9L, ENGLISH))
        assertNull(LineFreightControl.of(deeper.copy(freight = null), 1L, ENGLISH))
    }

    // What is said

    private val presses = listOf(
        ContractsFreightRequest.SetRules(OPEN, WorldRuleModifiers.STANDARD, WorldRuleModifiers.SANDBOX) to FeedbackKind.WORLD_RULES_CHANGED,
        ContractsFreightRequest.SetEconomyDepth(OPEN, shown = false, enabled = true) to FeedbackKind.ECONOMY_DEPTH_ON,
        ContractsFreightRequest.SetEconomyDepth(OPEN, shown = true, enabled = false) to FeedbackKind.ECONOMY_DEPTH_OFF,
        ContractsFreightRequest.Accept(OPEN, 3L) to FeedbackKind.CONTRACT_ACCEPTED,
        ContractsFreightRequest.Decline(OPEN, 3L, shownInHand = false) to FeedbackKind.CONTRACT_TURNED_DOWN,
        ContractsFreightRequest.Decline(OPEN, 2L, shownInHand = true) to FeedbackKind.CONTRACT_GIVEN_UP,
        ContractsFreightRequest.BuildYard(OPEN, 9L, Money(15_000_000L)) to FeedbackKind.FREIGHT_YARD_BUILT,
        ContractsFreightRequest.RemoveYard(OPEN, 1L) to FeedbackKind.FREIGHT_YARD_REMOVED,
        ContractsFreightRequest.SetExpress(OPEN, 1L, shown = false, enabled = true) to FeedbackKind.FREIGHT_YARD_EXPRESS_ON,
        ContractsFreightRequest.SetExpress(OPEN, 1L, shown = true, enabled = false) to FeedbackKind.FREIGHT_YARD_EXPRESS_OFF,
        ContractsFreightRequest.SetLineFreight(OPEN, 2L, shown = false, isFreight = true) to FeedbackKind.LINE_FREIGHT_ON,
        ContractsFreightRequest.SetLineFreight(OPEN, 1L, shown = true, isFreight = false) to FeedbackKind.LINE_FREIGHT_OFF,
    )

    @Test
    fun eachPressSaysWhatItDid_andARefusalWhy() {
        for ((request, kind) in presses) {
            val done = ContractsFreightFeedback.of(request, ContractsFreightAnswer.DONE)
            assertEquals(kind, done.kind)
            assertEquals(FeedbackTone.SUCCESS, done.tone)
            assertEquals("only a yard is paid for", if (request is ContractsFreightRequest.BuildYard) 15_000_000L else 0L, done.amountCents)
            for (answer in ContractsFreightAnswer.entries - ContractsFreightAnswer.DONE) {
                val refused = ContractsFreightFeedback.of(request, answer)
                assertTrue("$request $answer", refused.tone != FeedbackTone.SUCCESS && refused.kind !in presses.map { it.second })
                assertEquals(0L, refused.amountCents)
            }
        }
        fun why(answer: ContractsFreightAnswer) = ContractsFreightFeedback.of(presses.first().first, answer).kind
        assertEquals(FeedbackKind.WORLD_RULES_FIXED, why(ContractsFreightAnswer.LOCKED))
        assertEquals(FeedbackKind.ECONOMY_DEPTH_NEEDS_MANAGEMENT, why(ContractsFreightAnswer.NEEDS_MANAGEMENT))
        assertEquals(FeedbackKind.CONTRACTS_FULL, why(ContractsFreightAnswer.CONTRACTS_FULL))
        assertEquals(FeedbackKind.FREIGHT_YARD_INSUFFICIENT_FUNDS, why(ContractsFreightAnswer.INSUFFICIENT_FUNDS))
        assertEquals(FeedbackKind.LINE_FREIGHT_HAS_TRAINS, why(ContractsFreightAnswer.TRAIN_ON_LINE))
        assertEquals(FeedbackKind.WORLD_CHANGE_FAILED, why(ContractsFreightAnswer.FAILED))
    }

    /** What a card's press can come to is said on that card, and a yard's news is not read above the contracts. */
    @Test
    fun eachCardSaysItsOwn() {
        fun cards(request: ContractsFreightRequest) = when (request) {
            is ContractsFreightRequest.SetRules, is ContractsFreightRequest.SetEconomyDepth -> WORLD_RULES_FEEDBACK_KINDS
            is ContractsFreightRequest.Accept, is ContractsFreightRequest.Decline -> CONTRACTS_FEEDBACK_KINDS
            is ContractsFreightRequest.BuildYard, is ContractsFreightRequest.RemoveYard, is ContractsFreightRequest.SetExpress -> FREIGHT_YARD_FEEDBACK_KINDS
            is ContractsFreightRequest.SetLineFreight -> LINE_FREIGHT_FEEDBACK_KINDS
        }
        for ((request, kind) in presses) assertTrue("$kind", kind in cards(request) && FeedbackKind.WORLD_CHANGE_FAILED in cards(request))
        val sets = listOf(WORLD_RULES_FEEDBACK_KINDS, CONTRACTS_FEEDBACK_KINDS, FREIGHT_YARD_FEEDBACK_KINDS, LINE_FREIGHT_FEEDBACK_KINDS)
        for (kind in sets.flatten().toSet() - FeedbackKind.WORLD_CHANGE_FAILED) assertEquals("$kind", 1, sets.count { kind in it })
        val ownStrings = setOf(FeedbackKind.FREIGHT_YARD_INSUFFICIENT_FUNDS, FeedbackKind.WORLD_CHANGE_FAILED)
        for (kind in FeedbackKind.entries) {
            val text = ContractsFreightFeedback.text(InteractiveActionFeedback(kind, FeedbackTone.SUCCESS, "X"), ENGLISH)
            assertEquals("$kind", kind in sets.flatten() && kind !in ownStrings, text != null)
        }
    }

    // The words are iOS's

    private val presentation = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation")
    private val japanese: Set<String> by lazy {
        presentation.resolve("Translations").listFiles()!!.filter { it.name.startsWith("Japanese_") }.flatMap(File::readLines).map(::plain).toSet()
    }
    private val pairs: Set<Pair<String, String>> by lazy {
        val files = listOf("WorldRules.swift", "GovernmentContractsText.swift", "FreightText.swift", "DisplayText.swift", "DemolitionConfirm.swift")
            .map(presentation::resolve).filter(File::isFile) +
            presentation.listFiles()!!.filter { it.extension == "swift" && it.readText().contains("reight") } +
            listOf("WorldRulesSection", "StationPanel", "LinesPanel").map { StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/$it.swift") }
        val said = Regex(""""((?:[^"\\]++|\\.)*+)",\s*"((?:[^"\\]++|\\.)*+)"""")
        files.distinct().flatMap { said.findAll(it.readText()).map { pair -> plain(pair.groupValues[1]) to plain(pair.groupValues[2]) } }.toSet()
    }

    /** What stands in a sentence, in Swift's way, the table's or a number, as `#`. */
    private fun plain(text: String): String {
        val out = StringBuilder()
        var i = 0
        while (i < text.length) {
            if (text.startsWith("\\(", i)) {
                var depth = 0
                do {
                    if (text[i] == '(') depth += 1
                    if (text[i] == ')') depth -= 1
                    i += 1
                } while (i < text.length && (depth > 0 || text[i - 1] == '\\'))
                out.append('#')
            } else {
                out.append(text[i])
                i += 1
            }
        }
        return out.toString().replace(Regex("""\{\d}|(?:NT\$ )?\d[\d,]*"""), "#")
    }

    @Test
    fun everyWordIsIosOwn() {
        val said = mutableListOf<(AdvisorLanguage) -> String>()
        for (kind in FeedbackKind.entries) {
            val feedback = InteractiveActionFeedback(kind, FeedbackTone.SUCCESS, subject = "7", amountCents = 15_000_000L)
            if (ContractsFreightFeedback.text(feedback, ENGLISH) != null) said += { ContractsFreightFeedback.text(feedback, it).orEmpty() }
        }
        assertEquals(16, said.size)
        for (ask in listOf(ContractsFreightQuestion::turningDepthOff, ContractsFreightQuestion::removingYard)) {
            said += { ask(it).title }
            said += { ask(it).confirm }
            if (ask(ENGLISH).note != null) said += { ask(it).note.orEmpty() }
        }
        val station: (AdvisorLanguage) -> StationFreightControl = { requireNotNull(StationFreightControl.of(deeper, 1L, it)) }
        said += listOf({ station(it).heading }, { station(it).buildTitle }, { station(it).removeTitle }, { station(it).help }, { station(it).expressTitle })
        val noYards = deeper.copy(freight = requireNotNull(deeper.freight).copy(facilities = emptyList()))
        said += listOf(
            { requireNotNull(LineFreightControl.of(deeper, 2L, it)).title },
            { requireNotNull(LineFreightControl.of(deeper, 2L, it)).note },
            { requireNotNull(LineFreightControl.of(deeper, 1L, it)).note.substringAfter("\n") },
            { requireNotNull(LineFreightControl.of(noYards, 2L, it)).note },
        )
        for (index in 0 until 6) said += { WorldRulesEditor(withRules(WorldRuleModifiers.FORGIVING_BUILDER), true).controls(it)[index].label }
        for (words in said) {
            val english = plain(words(ENGLISH))
            assertTrue(english, (english to plain(words(TRADITIONAL_CHINESE))) in pairs)
            assertTrue("$english: ${words(JAPANESE)}", "$english\t${plain(words(JAPANESE))}" in japanese)
        }
    }

    // The wiring

    private fun source(path: String) = StringsAndWiringTestSources.source(path)

    @Test
    fun eachCardStandsOnItsPanel_andTheGameProvidesThem() {
        val screen = source("GameScreen.kt")
        assertTrue("LocalContractsFreight provides contractsFreightEditing" in screen)
        val provided = screen.substringAfter("ContractsFreightEditing(\n").substringBefore("\n        )")
        for (part in listOf("session.contractsFreight,", "session.actionFeedback,", "session::refreshContractsFreight", "session::changeContractsFreight")) {
            assertTrue(part, part in provided)
        }
        val panels = source("ui/panels/OperationalPanels.kt")
        fun part(from: String, to: String) = panels.substringAfter(from).substringBefore(to)
        val finance = part("fun FinancePanelLeaf(", "\n}\n")
        assertTrue(finance.indexOf("ContractsAndFreightLeaf()") in 0 until finance.indexOf("FinanceStatementsAndLedgerSection("))
        assertTrue("LineFreightLeaf(line = line)" in part("private fun LineDetailContent(", "\n}\n"))
        assertTrue("StationFreightLeaf(stationId = detail.stationId, stationName = detail.name, economy = economy)" in part("private fun StationDetailContent(", "\n}\n"))
        val settings = source("ui/panels/InteractivePanels.kt").substringAfter("fun SettingsSavesPanelContent(")
        val saves = settings.substringAfter("} else if (selectedTab == 1) {")
        assertTrue(saves.indexOf("WorldRulesLeaf()") in 0 until saves.indexOf("R.string.saves_section_heading"))
        for (leaf in listOf("ContractsAndFreightLeaf()", "LineFreightLeaf(line", "StationFreightLeaf(stationId")) assertEquals(leaf, 1, panels.split(leaf).size - 1)
    }

    /** A panel scrolls as a whole; only the question in its own window scrolls by itself. */
    @Test
    fun theCardsScrollWithTheirPanel() {
        val leaves = source("ui/panels/ContractsFreightLeaves.kt")
        assertFalse("!!" in leaves || "LazyColumn" in leaves || "Color.White" in leaves)
        assertEquals(1, Regex("""\.verticalScroll\(""").findAll(leaves).count())
        assertTrue("verticalScroll(" in leaves.substringAfter("private fun ContractsFreightDialog("))
        // What is lost for good is asked about first.
        val station = leaves.substringAfter("fun StationFreightLeaf(").substringBefore("\n}\n")
        assertTrue("onClick = { asksAboutRemoval = true }" in station)
        assertTrue("if (isOn && state.economyDepthHoldsSomething) asksAboutDepth = true" in leaves)
    }

    @Test
    fun theSessionReadsThemOnlyWhileShown_andMarksOnlyWhatWasDone() {
        val session = source("GameSession.kt")
        val change = session.substringAfter("fun changeContractsFreight(").substringBefore("\n    }\n")
        val steps = listOf(
            "enqueueForWorld(request.worldEpoch)", "contractsFreightDesk.apply(ctx.world, worldEpoch, request)", "if (answer == ContractsFreightAnswer.DONE) {",
            "unsaved.markPlayerChange()", "realLineDesk.worldChanged()", "refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)",
            "if (answer != null) {", "emitFeedback(",
        ).map { change.indexOf(it) }
        assertTrue("$steps", steps.all { it >= 0 } && steps == steps.sorted())
        val refresh = session.substringAfter("private fun refreshOperationalTelemetry(").substringBefore("\n    }\n")
        assertTrue("if (_contractsFreight.subscriptionCount.value > 0)" in refresh)
        assertTrue("_contractsFreight.value = null" in session.substringAfter("private fun swapActiveWorld(").substringBefore("\n    }\n"))
        // Android's 3D map draws no freight yard: the day it does, the land must be built anew here.
        val scenes = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC").listFiles()!!.filter { it.name.startsWith("Scene3D") }
        assertTrue(scenes.isNotEmpty())
        for (scene in scenes) assertFalse(scene.name, "freightFacility" in scene.readText())
    }

    private companion object {
        const val OPEN = 3L
        val CUSTOM = WorldRuleModifiers.STANDARD.copy(revenueMultiplierPermille = 1_250L)
    }
}
