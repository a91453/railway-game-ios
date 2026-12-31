package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.lang.reflect.Modifier
import java.util.concurrent.TimeUnit
import io.github.a91453.railwaygame.AppStoreTutorialOnboardingEngine as Engine
import io.github.a91453.railwaygame.AppStoreTutorialOnboardingRegistry as Registry
import io.github.a91453.railwaygame.AppStoreTutorialOnboardingSpec as Spec

/**
 * Decision 2127: the Android port of iOS decision 1523
 * (`Tests/GamePresentationTests/AppStoreTutorialOnboardingTests.swift`), test
 * by test under the same names, then what only this port needs: the audit
 * script's own checks, the saved form, and the drift checks against the Swift
 * sources (rows, types, output of the compiled Swift engine, source hashes).
 */
class AppStoreTutorialOnboardingEngineTest {
    private val zh36 = "先點建造再選車站，把第一座車站放在發光的圓圈裡，接著往右拉出一段鐵軌吧。"
    private val ja42 = "建設をタップして駅を選び、光る輪の中に置いたら、右へ線路を引いて車両基地も建てよう。"
    private val en120 =
        "Tap Build, choose Station and place it on the glowing ring, then drag a track to the right and build a depot by it soon."

    private val fullRun = listOf(
        "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "do:trackLaid@50", "do:depotPlaced@35",
        "do:trainBought@30", "do:trainDeparted@45", "do:fareCollected@40", "do:timetableAndRealMapOpened@30",
    )

    private fun run(vararg tokens: String): Engine.State = run(tokens.toList())

    private fun run(tokens: List<String>): Engine.State =
        requireNotNull(Engine.run(tokens)) { "a token does not parse: $tokens" }

    private fun action(token: String): Engine.Action =
        requireNotNull(Engine.Action.parse(token)) { "$token does not parse" }

    // region Registry

    @Test
    fun testRegistryHoldsAndEightStepsFitFiveMinutes() {
        assertEquals(emptyList<String>(), Engine.problems())
        assertEquals(Spec.StepID.entries.toList(), Registry.steps.map { it.id })
        assertEquals((1L..8L).toList(), Registry.steps.map { it.order })
        assertEquals(290L, Engine.totalBudgetSec())
        assertTrue(Engine.totalBudgetSec() <= Registry.TUTORIAL_BUDGET_LIMIT_SEC)
        assertEquals(300L, Registry.TUTORIAL_BUDGET_LIMIT_SEC)
        assertEquals(110_000L, Registry.steps.sumOf { it.costYuan })
        assertTrue(110_000L <= Registry.STARTING_BALANCE_YUAN)
        assertNull(Registry.steps[0].prerequisite)
        for (index in 1 until Registry.steps.size) {
            assertEquals(Registry.steps[index - 1].id, Registry.steps[index].prerequisite)
        }
        assertEquals(Spec.CardOwner.entries.size * Spec.Language.entries.size, Registry.cards.size)
        assertEquals(12, Registry.scenarios.size)
        assertEquals(16, Registry.standardCases.size)
        assertEquals(Spec.Device.entries.toSet(), Registry.scenarios.map { it.device }.toSet())
    }

    @Test
    fun testEveryAssetHasAnEarlierProducer() {
        for (step in Registry.steps) {
            for (asset in step.requiresAssets) {
                val producer = requireNotNull(Engine.producer(asset)) { "nothing builds $asset" }
                assertTrue("${step.id} needs $asset", Engine.step(producer).order < step.order)
            }
        }
    }

    // endregion
    // region Skip and replay

    @Test
    fun testSkipWorksFromEveryStep() {
        for (count in 0 until 8) {
            val state = run(listOf("start") + fullRun.take(count) + "skip")
            assertEquals("after $count steps", Engine.Mode.SKIPPED, state.mode)
            assertNull(state.step)
            assertEquals("skipped:${Spec.StepID.entries[count].rawValue}", state.last)
            assertEquals(count.toLong(), state.career.saveRevision)
            // Free play: no hints, no rescue.
            assertEquals("ignored:wait", Engine.apply(Engine.Action.Wait(600), state).last)
        }
        assertEquals("ignored:skip", run("skip").last)
    }

    @Test
    fun testReplayOnlyAfterCompletingOrSkipping() {
        assertEquals("ignored:replay", run("replay").last)
        assertEquals("ignored:replay", run("start", "replay").last)
        assertEquals("replay:sandbox", run("start", "skip", "replay").last)
        assertEquals("replay:sandbox", run(listOf("start") + fullRun + "replay").last)
        assertEquals("ignored:replay", run("start", "skip", "replay", "replay").last)
    }

    @Test
    fun testSandboxReplayNeverWritesTheCareerSave() {
        val career = run(listOf("start") + fullRun)
        assertEquals(Engine.Mode.COMPLETED, career.mode)
        assertEquals(
            Engine.World(balanceYuan = 40_000, assets = Spec.AssetKind.entries, cameraX = 1_200, cameraY = 900, saveRevision = 8),
            career.career,
        )

        // A whole replay: eight sandbox writes, none to the career.
        var state = Engine.apply(Engine.Action.Replay, career)
        assertEquals(Engine.SaveSlot.SANDBOX, state.slot)
        assertEquals(Engine.World.fresh, state.world)
        for (token in fullRun) {
            state = Engine.apply(action(token), state)
            assertEquals("career save touched by $token", career.career, state.career)
        }
        assertEquals(Engine.SaveSlot.CAREER, state.slot)
        assertEquals(Engine.Mode.COMPLETED, state.mode)
        assertEquals("sandbox:closed:completed", state.last)
        assertEquals(8L, state.sandboxWrites)

        // Spending everything and deleting the station in the sandbox, then
        // skipping out: the career world is the same as before.
        state = Engine.apply(Engine.Action.Replay, career)
        for (token in fullRun.take(5) + listOf("spend:150000", "delete:station", "skip")) {
            state = Engine.apply(action(token), state)
            assertEquals("career save touched by $token", career.career, state.career)
        }
        assertEquals("sandbox:closed:skipped", state.last)
        assertEquals(Engine.Mode.COMPLETED, state.mode)
        assertEquals(5L, state.sandboxWrites)
        assertEquals(1L, state.rewinds)
        assertNull(state.sandbox)
    }

    @Test
    fun testWrongEventDoesNotAdvance() {
        val state = run("start", "do:stationBuilt@5")
        assertEquals(Spec.StepID.STEP01_CAMERA_PAN_ZOOM, state.step)
        assertEquals("ignored:stationBuilt", state.last)
        assertEquals(5L, state.idleSec)
    }

    @Test
    fun testStateRoundTripsThroughCodable() {
        val state = run("start", "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "spend:110000")
        assertEquals(state, Engine.StateCodec.decode(Engine.StateCodec.encode(state)))
    }

    // endregion
    // region Money rescue

    @Test
    fun testGrantBoundaries() {
        val step = Spec.StepID.STEP03_LAY_FIRST_TRACK
        assertEquals(Engine.RescueVerdict.None, Engine.evaluate(Engine.RescueInput(step, balanceYuan = 24_000)))
        assertEquals(
            Engine.RescueVerdict.RescueGrantIssued(amountYuan = 12_001, newBalanceYuan = 36_000),
            Engine.evaluate(Engine.RescueInput(step, balanceYuan = 23_999)),
        )
        assertEquals(
            Engine.RescueVerdict.RescueGrantIssued(amountYuan = 36_000, newBalanceYuan = 36_000),
            Engine.evaluate(Engine.RescueInput(step, balanceYuan = 0)),
        )
        assertEquals(
            Engine.RescueVerdict.OfferAutoCompleteOrSkip,
            Engine.evaluate(Engine.RescueInput(step, balanceYuan = 10_000, grantIssuedThisStep = true)),
        )
        assertEquals(36_000L, Engine.grantTarget(24_000))
        assertEquals(54_000L, Engine.grantTarget(36_000))
        // A free step never grants.
        assertEquals(
            Engine.RescueVerdict.None,
            Engine.evaluate(Engine.RescueInput(Spec.StepID.STEP06_ASSIGN_ROUTE_AND_DEPART, balanceYuan = 0)),
        )
    }

    @Test
    fun testGrantOncePerStepThenOffer() {
        var state = run("start", "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "spend:110000")
        assertEquals("grant:26000->36000", state.last)
        assertEquals(listOf(Spec.StepID.STEP03_LAY_FIRST_TRACK), state.grantedSteps)
        state = Engine.apply(Engine.Action.Spend(30_000), state)
        assertEquals("hint:offerAutoCompleteOrSkip", state.last)
        assertEquals(6_000L, state.world.balanceYuan)
        state = Engine.apply(Engine.Action.AutoComplete, state)
        assertEquals(Spec.StepID.STEP04_PLACE_DEPOT, state.step)
        // Step 4 costs 20,000: its own grant.
        assertEquals("grant:24000->30000", state.last)
        assertEquals(2L, state.grants)
    }

    // endregion
    // region Deleted assets

    @Test
    fun testRewindChain() {
        fun verdict(step: Spec.StepID, vararg assets: Spec.AssetKind, balance: Long = Registry.STARTING_BALANCE_YUAN) =
            Engine.evaluate(Engine.RescueInput(step, balanceYuan = balance, assets = assets.toList()))
        fun rewind(step: Spec.StepID) = Engine.RescueVerdict.RewindToPrerequisiteStep(step)
        val station = Spec.AssetKind.STATION
        val track = Spec.AssetKind.TRACK
        val depot = Spec.AssetKind.DEPOT
        val train = Spec.AssetKind.TRAIN
        val route = Spec.AssetKind.ROUTE
        val step5 = Spec.StepID.STEP05_BUY_FIRST_TRAIN
        assertEquals(rewind(Spec.StepID.STEP04_PLACE_DEPOT), verdict(step5, station, track))
        assertEquals(rewind(Spec.StepID.STEP03_LAY_FIRST_TRACK), verdict(step5, station, depot))
        assertEquals(
            rewind(Spec.StepID.STEP02_BUILD_FIRST_STATION),
            verdict(Spec.StepID.STEP07_WATCH_FIRST_FARE_INCOME, depot, train, route),
        )
        assertEquals(
            rewind(Spec.StepID.STEP06_ASSIGN_ROUTE_AND_DEPART),
            verdict(Spec.StepID.STEP08_OPEN_TIMETABLE_AND_REAL_MAP, station, track, depot, train),
        )
        // A deletion outranks being short of money.
        assertEquals(rewind(Spec.StepID.STEP04_PLACE_DEPOT), verdict(step5, station, track, balance = 0))
        // Nothing needed is missing: no rewind.
        for (step in Registry.steps) assertNull(Engine.rewindTarget(step.id, step.requiresAssets))
    }

    @Test
    fun testDepotDeletedAtStep5RewindsAndRebuildingMovesOn() {
        var state = run(
            "start", "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "do:trackLaid@50", "do:depotPlaced@35", "delete:depot",
        )
        assertEquals(Spec.StepID.STEP04_PLACE_DEPOT, state.step)
        assertEquals(1L, state.rewinds)
        state = Engine.apply(Engine.Action.Perform(Spec.GameEvent.DEPOT_PLACED, afterSec = 30), state)
        assertEquals(Spec.StepID.STEP05_BUY_FIRST_TRAIN, state.step)
        assertEquals(56_000L, state.world.balanceYuan)
    }

    @Test
    fun testRelayingTrackSkipsStepsWhoseAssetsStillStand() {
        val state = run(
            "start", "do:cameraPannedAndZoomed@1", "do:stationBuilt@1", "do:trackLaid@1", "do:depotPlaced@1", "do:trainBought@1",
            "delete:track", "do:trackLaid@1",
        )
        assertEquals(Spec.StepID.STEP06_ASSIGN_ROUTE_AND_DEPART, state.step)
        assertEquals("advanced:step06AssignRouteAndDepart", state.last)
        assertEquals(6L, state.career.saveRevision)
    }

    // endregion
    // region Idle and camera

    @Test
    fun testIdleLadderBoundaries() {
        val expected = listOf(
            0L to Engine.RescueVerdict.None,
            19L to Engine.RescueVerdict.None,
            20L to Engine.RescueVerdict.HighlightArrow,
            44L to Engine.RescueVerdict.HighlightArrow,
            45L to Engine.RescueVerdict.InteractiveDemo,
            89L to Engine.RescueVerdict.InteractiveDemo,
            90L to Engine.RescueVerdict.OfferAutoCompleteOrSkip,
            600L to Engine.RescueVerdict.OfferAutoCompleteOrSkip,
        )
        for ((idle, verdict) in expected) {
            assertEquals("$idle s", verdict, Engine.idleTier(idle))
            assertEquals("$idle s", verdict, Engine.evaluate(Engine.RescueInput(Spec.StepID.STEP01_CAMERA_PAN_ZOOM, idleSec = idle)))
        }
    }

    @Test
    fun testCameraOffTheMap() {
        assertTrue(Engine.isOnMap(0, 0))
        assertTrue(Engine.isOnMap(4_000, 3_000))
        assertFalse(Engine.isOnMap(4_001, 900))
        assertFalse(Engine.isOnMap(1_200, -1))
        fun away(idle: Long) =
            Engine.evaluate(Engine.RescueInput(Spec.StepID.STEP02_BUILD_FIRST_STATION, cameraX = 5_200, idleSec = idle))
        assertEquals(Engine.RescueVerdict.None, away(19))
        assertEquals(Engine.RescueVerdict.ShowReturnHomePulse, away(20))
        assertEquals(Engine.RescueVerdict.ShowReturnHomePulse, away(45))
        assertEquals(Engine.RescueVerdict.OfferAutoCompleteOrSkip, away(90))
        // Tapping home only works once the pulse is shown.
        assertEquals("ignored:tapHome", run("start", "pan:5200,900", "tapHome").last)
        val home = run("start", "pan:5200,900", "wait:20", "tapHome")
        assertEquals("recentered:1200,900", home.last)
        assertEquals(Registry.HOME_X, home.world.cameraX)
        assertFalse(home.pulseShown)
    }

    // endregion
    // region Cards

    @Test
    fun testLengthLimitBoundaries() {
        assertEquals(36L, Engine.units(zh36))
        assertEquals(42L, Engine.units(ja42))
        assertEquals(120L, Engine.units(en120))
        val cases = listOf(
            Triple(Spec.Language.ZH_HANT, zh36, "show:zhHant:36/36"),
            Triple(Spec.Language.ZH_HANT, "$zh36！", "reject:overLength:zhHant:37/36"),
            Triple(Spec.Language.JA, ja42, "show:ja:42/42"),
            Triple(Spec.Language.JA, "$ja42！", "reject:overLength:ja:43/42"),
            Triple(Spec.Language.EN, en120, "show:en:120/120"),
            Triple(Spec.Language.EN, "$en120!", "reject:overLength:en:121/120"),
            Triple(Spec.Language.EN, "", "reject:empty"),
        )
        for ((language, text, code) in cases) {
            assertEquals(code, Engine.decideCallout(language, Spec.CalloutKind.STEP, text, visible = null).code)
        }
    }

    @Test
    fun testOneCardAtATime() {
        val step = Spec.CalloutKind.STEP
        val hint = Spec.CalloutKind.HINT
        val rescue = Spec.CalloutKind.RESCUE
        assertEquals(1L, Registry.MAX_CONCURRENT_CALLOUTS)
        assertEquals("reject:concurrent:step", Engine.decideCallout(Spec.Language.JA, step, "駅", step).code)
        assertEquals("reject:concurrent:hint", Engine.decideCallout(Spec.Language.JA, hint, "駅", hint).code)
        assertEquals("reject:concurrent:rescue", Engine.decideCallout(Spec.Language.JA, step, "駅", rescue).code)
        assertEquals("replace:step:en:2/120", Engine.decideCallout(Spec.Language.EN, rescue, "Go", step).code)
        assertEquals("replace:step:en:2/120", Engine.decideCallout(Spec.Language.EN, hint, "Go", step).code)
        // Over length is refused before the screen is even looked at.
        assertEquals("reject:overLength:en:121/120", Engine.decideCallout(Spec.Language.EN, rescue, "$en120!", step).code)
    }

    @Test
    fun testCardPaceAndHeight() {
        assertEquals(311L, Engine.cardTextWidthPt)
        assertEquals(18L, Engine.charsPerLine(Spec.Language.ZH_HANT))
        assertEquals(34L, Engine.charsPerLine(Spec.Language.EN))
        assertEquals(207L, Engine.maxCardHeightPt)
        assertEquals("units=36 lines=2 height=142pt dwell=6s collapse=12s fits", Engine.pacing(Spec.Language.ZH_HANT, zh36).code)
        assertEquals("units=42 lines=3 height=164pt dwell=6s collapse=12s fits", Engine.pacing(Spec.Language.JA, ja42).code)
        assertEquals("units=120 lines=4 height=186pt dwell=8s collapse=14s fits", Engine.pacing(Spec.Language.EN, en120).code)
        assertEquals(Registry.MIN_DWELL_SEC, Engine.pacing(Spec.Language.EN, "Go").dwellSec)
        for (card in Registry.cards) {
            val pace = Engine.pacing(card.language, card.text)
            assertTrue("${card.owner} ${card.language}", pace.fits)
            assertTrue(pace.collapseSec < Registry.IDLE_ARROW_SEC)
            assertTrue(pace.units <= Engine.softLimit(card.language))
        }
    }

    // endregion
    // region Scenarios and reference cases

    @Test
    fun testScenarios() {
        for (scenario in Registry.scenarios) {
            assertEquals(scenario.id, scenario.expected, Engine.outcome(run(scenario.actions)))
        }
    }

    @Test
    fun testStandardCasesAndDigestMatchPython() {
        for (item in Registry.standardCases) assertEquals(item.id, item.expected, Engine.runCase(item.input))
        // The Python audit recomputes the same FNV-1a 64 over the same
        // sixteen lines; every side holds it to this constant.
        assertEquals(Registry.STANDARD_CASES_DIGEST, Engine.standardCasesDigest())
        assertEquals(0xcbf2_9ce4_8422_2325uL, Engine.fnv1a64(""))
        assertEquals(0xaf63_dc4c_8601_ec8cuL, Engine.fnv1a64("a"))
        assertEquals("error:kind:nonsense", Engine.runCase("nonsense"))
        assertEquals("error:step", Engine.runCase("rescue step=stepX"))
    }

    @Test
    fun testBadTokensDoNotParse() {
        val bad = listOf(
            "start:", "wait:-1", "wait:x", "do:stationBuilt", "do:flying@3", "delete:tunnel", "pan:1",
            "card:fr:step:x", "card:en:popup:x", "jump",
        )
        for (token in bad) assertNull(token, Engine.Action.parse(token))
        assertEquals(
            Engine.Action.Callout(Spec.Language.EN, Spec.CalloutKind.STEP, "a:b"),
            Engine.Action.parse("card:en:step:a:b"),
        )
    }

    @Test
    fun testPendingItems() {
        val pending = Registry.pendingItems
        assertEquals(Registry.tunables.count { it.certainty == Spec.Certainty.GAME_DEFAULT } + 8 + 4, pending.size)
        assertTrue("idleArrowSec = 20 s" in pending)
        assertTrue("zhHantHardLimit = 36 chars" in pending)
        assertTrue("rescueGrantPermille = 1500 permille" in pending)
        assertTrue("cost.step03LayFirstTrack = 24000 yuan" in pending)
        assertFalse(pending.any { it.startsWith("screenWidthPt") })
        assertTrue(Registry.formulas.all { it.certainty == Spec.Certainty.EXACT_MATH })
    }

    // endregion
    // region Checker

    /** The list with its [index]th row changed. */
    private fun <T> List<T>.changing(index: Int, change: (T) -> T): List<T> =
        mapIndexed { at, item -> if (at == index) change(item) else item }

    @Test
    fun testCheckerCatchesBrokenRows() {
        var steps = Registry.steps.changing(0) { it.copy(budgetSec = 40) }
        assertTrue(Engine.problems(steps = steps).any { "over 300 s" in it })

        steps = Registry.steps.changing(4) { it.copy(requiresAssets = listOf(Spec.AssetKind.STATION, Spec.AssetKind.TRACK)) }
        assertTrue(Engine.problems(steps = steps).any { it.startsWith("step05BuyFirstTrain: requires") })

        steps = Registry.steps.changing(2) { it.copy(prerequisite = null) }
        assertTrue(Engine.problems(steps = steps).any { "prerequisite" in it })

        var cards = Registry.cards.changing(0) { it.copy(text = zh36) }
        assertTrue(Engine.problems(cards = cards).any { "over soft limit" in it })
        cards = Registry.cards.dropLast(1)
        assertTrue(Engine.problems(cards = cards).any { it.endsWith("missing") })

        var scenarios = Registry.scenarios.changing(0) { it.copy(expected = it.expected + "x") }
        assertTrue(Engine.problems(scenarios = scenarios).any { it.startsWith("S01: got") })
        scenarios = Registry.scenarios.changing(1) { it.copy(actions = it.actions + "fly") }
        assertTrue(Engine.problems(scenarios = scenarios).any { "does not parse" in it })

        val cases = Registry.standardCases.changing(2) { it.copy(expected = "grant:26000->36001") }
        val found = Engine.problems(cases = cases)
        assertTrue(found.any { it.startsWith("C03: got") })
        assertTrue("cases: digest changed" in found)
        assertTrue("cases: digest changed" in Engine.problems(digest = 0uL))
    }

    // endregion
    // region The audit script's own checks (tools/ui-checks/tutorial_onboarding_pacing_audit.py)

    /** What the audit holds beyond `problems()`: the tunables, the formulas, the cases' spread and decision 1523's pending list. */
    @Test
    fun auditChecksBeyondTheCheckerHold() {
        val constants = registryConstants()
        assertEquals(constants.keys, Registry.tunables.map { upper(it.id) }.toSet())
        assertEquals(constants.size, Registry.tunables.size)
        for (tunable in Registry.tunables) {
            assertEquals(tunable.id, constants[upper(tunable.id)], tunable.value)
            val device = tunable.id == "screenWidthPt" || tunable.id == "screenHeightPt"
            assertEquals(tunable.id, if (device) Spec.Certainty.DEVICE_SPEC else Spec.Certainty.GAME_DEFAULT, tunable.certainty)
        }
        assertEquals(14, Registry.formulas.size)
        val codes = Registry.standardCases.map { it.expected.split(':', '=')[0] }.toSet()
        for (want in listOf("none", "grant", "rewind", "pulse", "hint", "show", "reject", "units", "steps")) {
            assertTrue("no case of $want", want in codes)
        }

        val decision = repository("docs/decisions/1523.md")
        assertTrue(decision.startsWith("### 1523. "))
        val listed = decision.substringAfter("<!-- pending:start -->\n").substringBefore("<!-- pending:end -->")
        assertEquals(all("""(?m)^- `([^`]*)`$""", listed).map { it[0] }, Registry.pendingItems)
        for (formula in Registry.formulas) assertTrue(formula.id, "`${formula.id}`" in decision)
    }

    /** The audit's tampered rows that reach the checker, each caught by the problem named. */
    @Test
    fun auditTamperedRowsAreCaught() {
        fun steps(index: Int, change: (Spec.Step) -> Spec.Step) = Engine.problems(steps = Registry.steps.changing(index, change))
        fun scenarios(index: Int, change: (Spec.Scenario) -> Spec.Scenario) =
            Engine.problems(scenarios = Registry.scenarios.changing(index, change))
        fun cases(index: Int, change: (Spec.StandardCase) -> Spec.StandardCase) =
            Engine.problems(cases = Registry.standardCases.changing(index, change))
        val tampered = listOf(
            "step03LayFirstTrack: order 4, want 3" to steps(2) { it.copy(order = 4) },
            "step04PlaceDepot: prerequisite is not the step before" to
                steps(3) { it.copy(prerequisite = Spec.StepID.STEP02_BUILD_FIRST_STATION) },
            "step05BuyFirstTrain: requires [\"station\", \"track\"], want every earlier asset [\"station\", \"track\", \"depot\"]" to
                steps(4) { it.copy(requiresAssets = it.requiresAssets.dropLast(1)) },
            "step06AssignRouteAndDepart: builds train twice" to steps(5) { it.copy(producesAsset = Spec.AssetKind.TRAIN) },
            "steps: two steps finish on one event" to steps(6) { it.copy(requiredEvent = Spec.GameEvent.TRAIN_DEPARTED) },
            "step01CameraPanZoom: budget must be positive" to steps(0) { it.copy(budgetSec = 0) },
            "step02BuildFirstStation: negative cost" to steps(1) { it.copy(costYuan = -1) },
            "steps: cost 151000 over the starting balance" to steps(1) { it.copy(costYuan = 71_000) },
            "steps: 7, want 8" to Engine.problems(steps = Registry.steps.dropLast(1)),
            "steps: not the eight steps in order" to Engine.problems(steps = Registry.steps.reversed()),
            "card rescueGrant.ja: twice" to Engine.problems(cards = Registry.cards + Registry.cards.first { it.text.startsWith("チュートリアル用") }),
            "card step01CameraPanZoom.zhHant: empty" to Engine.problems(cards = Registry.cards.changing(0) { it.copy(text = "") }),
            "card step01CameraPanZoom.zhHant: does not fit" to
                Engine.problems(cards = Registry.cards.changing(0) { it.copy(text = "字".repeat(100)) }),
            "scenarios: 11, want 12" to Engine.problems(scenarios = Registry.scenarios.dropLast(1)),
            "scenarios: duplicate id" to scenarios(11) { it.copy(id = "S11") },
            "S06: a token does not parse" to scenarios(5) { it.copy(actions = it.actions.changing(2) { "wait:x" }) },
            "cases: 15, want 16" to Engine.problems(cases = Registry.standardCases.dropLast(1)),
            "cases: duplicate id" to cases(15) { it.copy(id = "C15") },
            "C09: got hint:arrow, want hint:demo" to cases(8) { it.copy(input = it.input.replace("45", "44")) },
        )
        for ((problem, found) in tampered) assertTrue("$problem not in $found", problem in found)
        assertTrue(scenarios(10) { it.copy(expected = it.expected.replace("r8", "r9")) }.any { it.startsWith("S11: got") })
    }

    @Test
    fun pythonAuditAgrees() {
        val python = listOf("/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3")
            .firstOrNull { File(it).canExecute() }
        assumeTrue("python3 is not installed", python != null)
        val script = StringsAndWiringTestSources.repositoryFile(AUDIT_PATH).path
        fun audit(flag: String): Process =
            ProcessBuilder(python, "-I", "-B", script, flag).redirectErrorStream(true).also { it.environment()["PYTHONIOENCODING"] = "utf-8" }.start()
        // Independent of each other: all three run at once.
        val running = listOf("--check", "--selftest", "--cases").associateWith(::audit)
        val printed = running.mapValues { (flag, process) ->
            val output = process.inputStream.bufferedReader(Charsets.UTF_8).readText().trimEnd('\n').split("\n")
            assertTrue("$flag timed out", process.waitFor(60, TimeUnit.SECONDS))
            assertEquals("$flag\n${output.joinToString("\n")}", 0, process.exitValue())
            output
        }
        val mine = Registry.standardCases.map { "${it.id}  ${Engine.runCase(it.input)}" } +
            Registry.scenarios.map { "${it.id}  ${Engine.outcome(run(it.actions))}" } +
            "digest 0x${Engine.standardCasesDigest().toString(16)}"
        assertEquals(mine, printed.getValue("--cases"))
    }

    // endregion
    // region Android only: saved form and 64-bit edges

    @Test
    fun savedProgressHasSwiftsKeysAndRefusesWhatSwiftRefuses() {
        val fresh = """{"career":{"assets":[],"balanceYuan":150000,"cameraX":1200,"cameraY":900,"saveRevision":0},"elapsedSec":0,""" +
            """"grantedSteps":[],"grants":0,"idleSec":0,"last":"none","mode":"notStarted","offerShown":false,"pulseShown":false,""" +
            """"rewinds":0,"sandboxWrites":0}"""
        assertEquals(fresh, Engine.StateCodec.encode(Engine.State.initial))
        assertEquals(Engine.State.initial, Engine.StateCodec.decode(fresh))
        // A null optional reads as absent, as Swift's decodeIfPresent does; an unknown key is passed over.
        assertEquals(
            Engine.State.initial,
            Engine.StateCodec.decode(fresh.dropLast(1) + ""","step":null,"sandbox":null,"resumeMode":null,"visibleCallout":null,"extra":1}"""),
        )
        // Every optional in use: a replay with a card up.
        val replay = run("start", "do:cameraPannedAndZoomed@1", "skip", "replay", "do:cameraPannedAndZoomed@1", "do:stationBuilt@1", "card:ja:hint:駅")
        assertNotNull(replay.sandbox)
        assertNotNull(replay.resumeMode)
        assertNotNull(replay.visibleCallout)
        val saved = Engine.StateCodec.encode(replay)
        assertEquals(replay, Engine.StateCodec.decode(saved))

        for (key in listOf("career", "elapsedSec", "grantedSteps", "grants", "idleSec", "last", "mode", "offerShown", "pulseShown", "rewinds", "sandboxWrites")) {
            assertNull("without $key", Engine.StateCodec.decode(fresh.replace("\"$key\":", "\"was$key\":")))
        }
        val refused = listOf(
            "", "[]", "{}", fresh.dropLast(1),
            fresh.replace("notStarted", "paused"),
            fresh.replace("\"grants\":0", "\"grants\":\"0\""),
            fresh.replace("\"offerShown\":false", "\"offerShown\":0"),
            fresh.replace("\"assets\":[]", "\"assets\":[\"tunnel\"]"),
            fresh.replace("\"cameraX\":1200,", ""),
            fresh.replace("\"grantedSteps\":[]", "\"grantedSteps\":[1]"),
            fresh.dropLast(1) + ",\"step\":\"step09\"}",
            fresh.dropLast(1) + ",\"step\":3}",
            fresh.dropLast(1) + ",\"sandbox\":{}}",
            fresh.dropLast(1) + ",\"resumeMode\":\"\"}",
            fresh.dropLast(1) + ",\"visibleCallout\":\"popup\"}",
        )
        for (json in refused) assertNull(json, Engine.StateCodec.decode(json))
    }

    @Test
    fun timeAndMoneyNeverWrapAround() {
        // Swift traps on overflow; here the action throws and the old state stands.
        val state = run("start", "wait:${Long.MAX_VALUE}")
        assertEquals(Long.MAX_VALUE, state.idleSec)
        assertThrows(ArithmeticException::class.java) { Engine.apply(Engine.Action.Wait(1), state) }
        assertThrows(ArithmeticException::class.java) { Engine.grantTarget(Long.MAX_VALUE) }
        assertEquals("spent:150000", run("start", "spend:${Long.MAX_VALUE}").last)
        assertNull(Engine.Action.parse("wait:9223372036854775808"))
        // Only ASCII digits are numbers, as in Swift.
        assertNull(Engine.Action.parse("wait:５"))
        assertEquals(Engine.Action.Wait(5), Engine.Action.parse("wait:+5"))
        // Code points, not UTF-16 units.
        assertEquals(1L, Engine.units("😀"))
        assertEquals(5L, Engine.units("👨‍👩‍👧"))
    }

    // endregion
    // region Android only: drift against the iOS sources

    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun all(pattern: String, text: String): List<List<String>> =
        Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    private fun upper(name: String): String = name.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").uppercase()

    /** The registry's whole-number constants by name (the digest is not one). */
    private fun registryConstants(): Map<String, Long> = Registry::class.java.declaredFields
        .filter { Modifier.isStatic(it.modifiers) && it.type == Long::class.java && it.name != "STANDARD_CASES_DIGEST" }
        .associate { field ->
            field.isAccessible = true
            field.name to field.getLong(null)
        }

    /**
     * 2,000 fixed runs of 24 actions, their saved forms, and odd reference
     * lines, tokens and registries. The digest is the one the two Swift files
     * gave when compiled and run over the same sequence (Swift 6.4.3).
     */
    @Test
    fun theCompiledSwiftEngineGaveTheSameOutput() {
        val tokens = listOf(
            "start", "replay", "skip", "tapHome", "autoComplete", "dismiss", "wait:1", "wait:19", "wait:25", "wait:45", "wait:90",
        ) + fullRun + listOf(
            "spend:30000", "spend:110000", "spend:0", "delete:station", "delete:track", "delete:depot", "delete:train", "delete:route",
            "pan:5200,900", "pan:0,3000", "pan:-1,5", "card:zhHant:step:拖曳地圖", "card:ja:hint:駅を選ぼう", "card:en:rescue:Go/now",
            "card:en:step:", "card:en:hint:😀👨‍👩‍👧",
        )
        var seed = 2127L
        fun draw(count: Int): Int {
            seed = seed * 6364136223846793005L + 1442695040888963407L
            return ((seed ushr 33) % count).toInt()
        }
        val lines = ArrayList<String>()
        repeat(2_000) {
            var state = Engine.apply(Engine.Action.Start, Engine.State.initial)
            repeat(24) {
                // Half the draws are the event the current step waits for, so runs get far.
                val step = if (draw(2) == 0) state.step else null
                val token = if (step != null) fullRun[step.ordinal] else tokens[draw(tokens.size)]
                state = Engine.apply(action(token), state)
                lines += Engine.outcome(state)
            }
            val saved = Engine.StateCodec.encode(state)
            assertEquals(state, Engine.StateCodec.decode(saved))
            lines += saved
        }
        val buy = "rescue step=step05BuyFirstTrain"
        lines += listOf(
            "", "   ", "budget x", "budget a=1", "rescue", "$buy balance=+5", "$buy balance=５", "$buy balance=-7", "$buy balance=x",
            "$buy balance=9223372036854775808", "$buy assets=-", "$buy assets=", "$buy assets=station,,track,depot", "$buy assets=tunnel",
            "$buy idle=", "$buy idle=44", "$buy cam=1", "$buy cam=1,,2 idle=90", "$buy cam=-1,2 idle=89", "$buy granted=2",
            "$buy granted=1 balance=0", "callout", "callout lang=fr", "callout lang=en", "callout lang=en kind=x",
            "callout lang=en kind=hint visible=x text=a", "callout lang=en kind=hint text=a text=b", "callout lang=en kind=hint visible=step",
            "callout lang=ja kind=rescue visible=hint text=👨‍👩‍👧e\u0301", "dwell", "dwell lang=en", "dwell lang=ja text=${"駅".repeat(200)}",
            "dwell lang=zhHant text=字",
        ).map(Engine::runCase)
        val started = Engine.apply(Engine.Action.Start, Engine.State.initial)
        lines += listOf(
            "", ":", "start:", "wait", "wait:+5", "wait:５", "wait:1:2", "do:a@b@c", "do:stationBuilt@", "pan:+1,-2", "pan:1,2,3", "pan:,",
            "card:en:step", "card:en:step:", "Start", "wait: 1",
        ).map { token -> "$token|${Engine.Action.parse(token)?.let { Engine.outcome(Engine.apply(it, started)) } ?: "nil"}" }
        val broken = Registry.steps
            .changing(4) { it.copy(requiresAssets = listOf(Spec.AssetKind.TRACK, Spec.AssetKind.STATION)) }
            .changing(5) { it.copy(producesAsset = Spec.AssetKind.TRAIN) }
            .changing(6) { it.copy(order = 9) }
            .changing(7) { it.copy(budgetSec = 0) }
            .changing(1) { it.copy(costYuan = -1) }
            .changing(3) { it.copy(requiredEvent = Spec.GameEvent.TRACK_LAID) }
        lines += Engine.problems(steps = broken)
        lines += Engine.problems(steps = broken.take(3), cards = emptyList(), scenarios = emptyList(), cases = emptyList(), digest = 1uL)
        lines += Registry.pendingItems
        assertEquals(SWIFT_OUTPUT_LINES, lines.size)
        assertEquals(SWIFT_OUTPUT_DIGEST, Engine.fnv1a64(lines.joinToString("\n")).toString(16))
    }

    @Test
    fun everyIosTestIsPortedByNameAndEveryEngineFunctionIsHere() {
        val ios = all("""func (test\w+)\(""", repository(TESTS_PATH)).map { it[0] }
        assertEquals(22, ios.size)
        val here = javaClass.declaredMethods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(emptyList<String>(), ios - here)

        val swift = all("""(?m)^    (?:public )?static func (\w+)""", repository(ENGINE_PATH)).map { it[0] }.toSet()
        val kotlin = Engine::class.java.declaredMethods.map { it.name.substringBefore('$').substringBefore('-') }.toSet()
        assertTrue(swift.size > 20)
        assertEquals(emptySet<String>(), swift - kotlin)
    }

    @Test
    fun swiftTypesMatchThePort() {
        val spec = repository(SPEC_PATH)
        val engine = repository(ENGINE_PATH)
        fun type(owner: Any, name: String): Class<*> = Class.forName("${owner.javaClass.name}\$$name")

        for ((text, owner, count) in listOf(Triple(spec, Spec, 9), Triple(engine, Engine, 2))) {
            val enums = all("""(?s)\n    public enum (\w+): String,[^{\n]*\{(.*?)\n    \}""", text)
            assertEquals(count, enums.size)
            for ((name, body) in enums) {
                val raws = type(owner, name).enumConstants!!.map { (it as Spec.RawValued).rawValue }
                assertEquals(name, all("""(?m)^        case (\w+)$""", body).map { it[0] }, raws)
            }
        }
        for ((text, owner, count) in listOf(Triple(spec, Spec, 6), Triple(engine, Engine, 4))) {
            val structs = all("""(?s)\n    public struct (\w+):[^{\n]*\{(.*?)\n    \}""", text)
            assertEquals(count, structs.size)
            for ((name, body) in structs) {
                val stored = all("""(?m)^        public var (\w+): [^{\n]+$""", body).map { it[0] }
                val fields = type(owner, name).declaredFields.filter { !Modifier.isStatic(it.modifiers) }.map { it.name }
                assertEquals(name, stored, fields)
            }
        }
        for (name in listOf("RescueVerdict", "CalloutDecision", "Action")) {
            val body = engine.substringAfter("public enum $name: Equatable, Sendable {").substringBefore("\n        public ")
            val cases = all("""(?m)^        case (\w+)""", body).map { it[0].replaceFirstChar(Char::uppercase) }.toSet()
            val here = type(Engine, name).declaredClasses.map { it.simpleName }.toSet() - setOf("Companion", "DefaultImpls")
            assertEquals(name, cases, here)
        }
        val priorities = all("""case \.(\w+): return (\d)""", spec).associate { (name, rank) -> name to rank.toInt() }
        assertEquals(priorities, Spec.CalloutKind.entries.associate { it.rawValue to it.priority })
    }

    @Test
    fun swiftConstantsAndRowsMatchThePortVerbatim() {
        val swift = repository(SPEC_PATH)
        val constants = all("""(?m)^    public static let (\w+) = ([\d_]+)$""", swift)
            .associate { (name, value) -> upper(name) to value.replace("_", "").toLong() }
        assertEquals(36, constants.size)
        assertEquals(constants, registryConstants())
        val digest = Regex("""standardCasesDigest: UInt64 = 0x([0-9a-f_]+)""").find(swift)!!.groupValues[1].replace("_", "")
        assertEquals(digest.toULong(16), Registry.STANDARD_CASES_DIGEST)

        fun optional(value: Spec.RawValued?) = value?.let { ".${it.rawValue}" } ?: "nil"
        assertEquals(
            all(
                """Spec\.Step\(id: \.(\w+), order: (\d+), prerequisite: (nil|\.\w+), requiredEvent: \.(\w+), """ +
                    """requiresAssets: \[([^\]]*)\], producesAsset: (nil|\.\w+), costYuan: ([\d_]+), budgetSec: (\d+)\)""",
                swift,
            ).map { row -> row.changing(6) { it.replace("_", "") } },
            Registry.steps.map {
                listOf(
                    it.id.rawValue, "${it.order}", optional(it.prerequisite), it.requiredEvent.rawValue,
                    it.requiresAssets.joinToString(", ", transform = ::optional), optional(it.producesAsset), "${it.costYuan}", "${it.budgetSec}",
                )
            },
        )
        assertEquals(
            all("""Spec\.Tunable\(id: "(\w+)", value: (\w+), unit: "([^"]*)", certainty: \.(\w+), note: "([^"]*)"\)""", swift)
                .map { row -> row.changing(1) { constants.getValue(upper(it)).toString() } },
            Registry.tunables.map { listOf(it.id, "${it.value}", it.unit, it.certainty.rawValue, it.note) },
        )
        assertEquals(
            all("""Spec\.Formula\(id: "(\w+)", expression: "([^"]*)", certainty: \.(\w+)\)""", swift),
            Registry.formulas.map { listOf(it.id, it.expression, it.certainty.rawValue) },
        )
        assertEquals(
            all("""Spec\.Card\(owner: \.(\w+), language: \.(\w+), text: "([^"]*)"\)""", swift),
            Registry.cards.map { listOf(it.owner.rawValue, it.language.rawValue, it.text) },
        )
        assertEquals(
            all("""Spec\.Scenario\(id: "(\w+)", device: \.(\w+), title: "([^"]*)", actions: \[(.*)\], expected: "([^"]*)"\),\n""", swift),
            Registry.scenarios.map { item ->
                listOf(item.id, item.device.rawValue, item.title, item.actions.joinToString(", ") { "\"$it\"" }, item.expected)
            },
        )
        assertEquals(
            all("""Spec\.StandardCase\(id: "(\w+)", input: "([^"]*)", expected: "([^"]*)"\)""", swift),
            Registry.standardCases.map { listOf(it.id, it.input, it.expected) },
        )
    }

    /**
     * FNV-1a 64 of each iOS file without its comment lines and whitespace.
     * When one changes, bring the change here first, then update the lock.
     */
    @Test
    fun swiftSourceHashLocksMatch() {
        val now = SWIFT_SOURCE_LOCKS.keys.associateWith { path ->
            val stripped = repository(path).lines()
                .filterNot { it.trimStart().startsWith("//") }
                .joinToString("") { line -> line.filterNot(Char::isWhitespace) }
            Engine.fnv1a64(stripped).toString(16).padStart(16, '0')
        }
        assertEquals(SWIFT_SOURCE_LOCKS, now)
    }

    @Test
    fun portIsIntegerOnlyClockFreeAndHasNoNameClash() {
        val files = setOf("AppStoreTutorialOnboardingSpec.kt", "AppStoreTutorialOnboardingEngine.kt")
        val banned = Regex(
            """\b(Float|Double|BigDecimal|toFloat|toDouble)\b|\b\d+\.\d|currentTimeMillis|nanoTime|Instant\.now|\bRandom\b|\b(android|androidx|java|javax)\.""",
        )
        assertTrue(banned.containsMatchIn("val x = 1.5") && banned.containsMatchIn("import android.os.Build"))
        for (file in files) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("""(?s)/\*.*?\*/"""), "")
                .replace(Regex(""""(?:[^"\\\n]|\\.)*""""), "\"\"")
                .replace(Regex("//.*"), "")
            assertEquals(file, null, banned.find(code)?.value)
        }
        // Class files whose names differ only in case cannot share a package on a case-insensitive disk.
        val declared = Regex("""(?m)^(?:(?:data|enum|sealed|abstract|open|internal|private|value|annotation|fun) )*(?:class|object|interface) (\w+)""")
        val (ours, others) = File(StringsAndWiringTestSources.mainDir(), "kotlin/io/github/a91453/railwaygame")
            .listFiles { file -> file.extension == "kt" }!!
            .flatMap { file -> declared.findAll(file.readText()).map { file.name to it.groupValues[1].lowercase() } }
            .partition { it.first in files }
        assertEquals(
            setOf("appstoretutorialonboardingspec", "appstoretutorialonboardingregistry", "appstoretutorialonboardingengine"),
            ours.map { it.second }.toSet(),
        )
        assertEquals(emptySet<String>(), ours.map { it.second }.toSet() intersect others.map { it.second }.toSet())
    }

    // endregion

    private companion object {
        const val SPEC_PATH = "Sources/GamePresentation/AppStoreTutorialOnboardingSpec.swift"
        const val ENGINE_PATH = "Sources/GamePresentation/AppStoreTutorialOnboardingEngine.swift"
        const val TESTS_PATH = "Tests/GamePresentationTests/AppStoreTutorialOnboardingTests.swift"
        const val AUDIT_PATH = "tools/ui-checks/tutorial_onboarding_pacing_audit.py"

        const val SWIFT_OUTPUT_LINES = 50_145
        const val SWIFT_OUTPUT_DIGEST = "aceda1d91f60c436"

        val SWIFT_SOURCE_LOCKS = mapOf(
            SPEC_PATH to "0f3f44f652549055",
            ENGINE_PATH to "ec3daa29b86012f3",
            TESTS_PATH to "3dea308574ad32b1",
        )
    }
}
