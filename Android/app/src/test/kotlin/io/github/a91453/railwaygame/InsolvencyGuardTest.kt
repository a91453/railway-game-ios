package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Decision 2485 (Android 1.0 P1 [G-07]): JVM verification for [InsolvencyGuard],
 * [InsolvencyMonitor], [InsolvencyScenarioReader], trilingual verbatim iOS string
 * parity (`strings_insolvency.xml`), SFX routing, Finance -> Loans navigation wiring,
 * and zero-`!!` / zero-Android-import hygiene.
 */
class InsolvencyGuardTest {
    // region Insolvency countdown & showsInTheRed boundaries

    @Test
    fun showsInTheRed_respectsZeroBoundaryAndUnlimitedFunds() {
        assertFalse(InsolvencyGuard.showsInTheRed(balanceCents = 0L, unlimitedFunds = false))
        assertFalse(InsolvencyGuard.showsInTheRed(balanceCents = 1L, unlimitedFunds = false))
        assertFalse(InsolvencyGuard.showsInTheRed(balanceCents = 100_000L, unlimitedFunds = false))
        assertTrue(InsolvencyGuard.showsInTheRed(balanceCents = -1L, unlimitedFunds = false))
        assertTrue(InsolvencyGuard.showsInTheRed(balanceCents = Long.MIN_VALUE, unlimitedFunds = false))
        assertFalse(InsolvencyGuard.showsInTheRed(balanceCents = -1L, unlimitedFunds = true))
        assertFalse(InsolvencyGuard.showsInTheRed(balanceCents = Long.MIN_VALUE, unlimitedFunds = true))
    }

    @Test
    fun countdown_matchesIosFormulaAcrossAllDayAndBoundaryCases() {
        // 60 days full when first entering the red before midnight.
        assertEquals(
            60L,
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -1L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = 0L,
                scenarioOutcomeIsSet = false,
            ),
        )
        // After 1st midnight below zero: 59 days remaining.
        assertEquals(
            59L,
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -500_00L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = 1L,
                scenarioOutcomeIsSet = false,
            ),
        )
        // 1 day left (singular boundary).
        assertEquals(
            1L,
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -1L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = 59L,
                scenarioOutcomeIsSet = false,
            ),
        )
        // 0 days left (exact limit).
        assertEquals(
            0L,
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -1L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = 60L,
                scenarioOutcomeIsSet = false,
            ),
        )
        // Overflow & clamp protection when insolventDays > limit or extreme Long values.
        assertEquals(
            0L,
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -1L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = 99L,
                scenarioOutcomeIsSet = false,
            ),
        )
        assertEquals(
            0L,
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -1L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = Long.MAX_VALUE,
                scenarioOutcomeIsSet = false,
            ),
        )
        assertEquals(
            60L,
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -1L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = Long.MIN_VALUE,
                scenarioOutcomeIsSet = false,
            ),
        )
    }

    @Test
    fun countdown_hiddenWhenZeroBalanceFreePlayEndedUnlimitedOrNoLimit() {
        // Balance == 0 is NOT in the red.
        assertNull(
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = 0L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = 10L,
                scenarioOutcomeIsSet = false,
            ),
        )
        // Positive balance.
        assertNull(
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = 100L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = 0L,
                scenarioOutcomeIsSet = false,
            ),
        )
        // Free play never shows insolvency countdown (even if unlimitedFunds is false in a legacy save).
        assertNull(
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -10_000L,
                economyMode = EconomyMode.FREE,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = 5L,
                scenarioOutcomeIsSet = false,
                unlimitedFunds = false,
            ),
        )
        // Unlimited funds never shows insolvency countdown.
        assertNull(
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -10_000L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = 5L,
                scenarioOutcomeIsSet = false,
                unlimitedFunds = true,
            ),
        )
        // Scenario already ended (completed or failed).
        assertNull(
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -10_000L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 60L,
                scenarioInsolventDays = 5L,
                scenarioOutcomeIsSet = true,
            ),
        )
        // Scenario with no insolvency limit.
        assertNull(
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -10_000L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = null,
                scenarioInsolventDays = 5L,
                scenarioOutcomeIsSet = false,
            ),
        )
        // Corrupt non-positive limit.
        assertNull(
            InsolvencyGuard.insolvencyCountdown(
                balanceCents = -10_000L,
                economyMode = EconomyMode.MANAGEMENT,
                scenarioInsolvencyDays = 0L,
                scenarioInsolventDays = 0L,
                scenarioOutcomeIsSet = false,
            ),
        )
    }

    @Test
    fun countdownAndDetailCopy_matchesIosSingularPluralAcrossThreeLanguages() {
        // English: 1 is singular "day"; 0, 2, 60 are plural "days".
        assertEquals("Bankruptcy in 60 days", InsolvencyGuard.countdownText(60L, InsolvencyLanguage.ENGLISH))
        assertEquals("Bankruptcy in 2 days", InsolvencyGuard.countdownText(2L, InsolvencyLanguage.ENGLISH))
        assertEquals("Bankruptcy in 1 day", InsolvencyGuard.countdownText(1L, InsolvencyLanguage.ENGLISH))
        assertEquals("Bankruptcy in 0 days", InsolvencyGuard.countdownText(0L, InsolvencyLanguage.ENGLISH))

        assertEquals("破產倒數 60 天", InsolvencyGuard.countdownText(60L, InsolvencyLanguage.TRADITIONAL_CHINESE))
        assertEquals("破產倒數 1 天", InsolvencyGuard.countdownText(1L, InsolvencyLanguage.TRADITIONAL_CHINESE))
        assertEquals("破產倒數 0 天", InsolvencyGuard.countdownText(0L, InsolvencyLanguage.TRADITIONAL_CHINESE))

        assertEquals("破産まであと60日", InsolvencyGuard.countdownText(60L, InsolvencyLanguage.JAPANESE))
        assertEquals("破産まであと1日", InsolvencyGuard.countdownText(1L, InsolvencyLanguage.JAPANESE))
        assertEquals("破産まであと0日", InsolvencyGuard.countdownText(0L, InsolvencyLanguage.JAPANESE))

        assertEquals(
            "Cash is below zero with 1 day left before insolvency.",
            InsolvencyGuard.cashCrisisDetailText(1L, InsolvencyLanguage.ENGLISH),
        )
        assertEquals(
            "Cash is below zero with 0 days left before insolvency.",
            InsolvencyGuard.cashCrisisDetailText(0L, InsolvencyLanguage.ENGLISH),
        )
        assertEquals(
            "現金低於零，再 7 天就會破產。",
            InsolvencyGuard.cashCrisisDetailText(7L, InsolvencyLanguage.TRADITIONAL_CHINESE),
        )
        assertEquals(
            "資金が赤字です。あと7日で破産します。",
            InsolvencyGuard.cashCrisisDetailText(7L, InsolvencyLanguage.JAPANESE),
        )

        assertEquals("60× → 10× · Cash crisis", InsolvencyGuard.slowdownHeadlineText(Speed.X60, Speed.X10, InsolvencyLanguage.ENGLISH))
        assertEquals("600× → 10× · 資金危機", InsolvencyGuard.slowdownHeadlineText(Speed.X600, Speed.X10, InsolvencyLanguage.TRADITIONAL_CHINESE))
        assertEquals("60× → 10× · 資金危機", InsolvencyGuard.slowdownHeadlineText(Speed.X60, Speed.X10, InsolvencyLanguage.JAPANESE))

        // Overflow-safe pluralQuantity: 0x1_0000_0001L must NOT wrap to 1 (singular).
        assertEquals(1, InsolvencyGuard.pluralQuantity(1L))
        assertEquals(0, InsolvencyGuard.pluralQuantity(0L))
        assertEquals(0, InsolvencyGuard.pluralQuantity(-5L))
        assertEquals(Int.MAX_VALUE, InsolvencyGuard.pluralQuantity(0x1_0000_0001L))
        assertEquals(Int.MAX_VALUE, InsolvencyGuard.pluralQuantity(Long.MAX_VALUE))
    }

    // endregion

    // region Five free-play anti-escape guards (1:1 with iOS GameSession.setEconomyMode)

    @Test
    fun freePlaySwitch_enforcesAllFiveRefusalRulesInExactIosPriorityOrder() {
        // 0. No-op when requesting current mode.
        assertEquals(
            FreePlaySwitchCheck.Unchanged,
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = EconomyMode.MANAGEMENT,
                requestedMode = EconomyMode.MANAGEMENT,
                isScenarioActive = true,
                balanceCents = -100L,
                revolvingLoanCents = 100L,
                termLoansOutstandingCents = 100L,
            ),
        )
        assertEquals(
            FreePlaySwitchCheck.Unchanged,
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = EconomyMode.FREE,
                requestedMode = EconomyMode.FREE,
                isScenarioActive = false,
                balanceCents = 0L,
                revolvingLoanCents = 0L,
                termLoansOutstandingCents = 0L,
            ),
        )

        // 1. Free play cannot switch back to management (even if other flags are set).
        assertEquals(
            FreePlaySwitchCheck.Refused(FreePlaySwitchRefusal.CANNOT_RETURN_TO_MANAGEMENT),
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = EconomyMode.FREE,
                requestedMode = EconomyMode.MANAGEMENT,
                isScenarioActive = true,
                balanceCents = -500L,
                revolvingLoanCents = 30_000_000L,
                termLoansOutstandingCents = 50_000_000L,
            ),
        )

        // 2. Active challenge blocks switch before checking balance or loans.
        assertEquals(
            FreePlaySwitchCheck.Refused(FreePlaySwitchRefusal.SCENARIO_ACTIVE),
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = EconomyMode.MANAGEMENT,
                requestedMode = EconomyMode.FREE,
                isScenarioActive = true,
                balanceCents = -500L,
                revolvingLoanCents = 30_000_000L,
                termLoansOutstandingCents = 50_000_000L,
            ),
        )

        // 3. Company in the red (balance < 0) blocks switch before checking loans.
        assertEquals(
            FreePlaySwitchCheck.Refused(FreePlaySwitchRefusal.IN_THE_RED),
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = EconomyMode.MANAGEMENT,
                requestedMode = EconomyMode.FREE,
                isScenarioActive = false,
                balanceCents = -1L,
                revolvingLoanCents = 30_000_000L,
                termLoansOutstandingCents = 50_000_000L,
            ),
        )

        // 4. Revolving loan owed blocks switch before checking term loans.
        assertEquals(
            FreePlaySwitchCheck.Refused(FreePlaySwitchRefusal.REVOLVING_LOAN_OWED, owedCents = 30_000_000L),
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = EconomyMode.MANAGEMENT,
                requestedMode = EconomyMode.FREE,
                isScenarioActive = false,
                balanceCents = 0L,
                revolvingLoanCents = 30_000_000L,
                termLoansOutstandingCents = 50_000_000L,
            ),
        )

        // 5. Term loans outstanding blocks switch (by amount or active contract flag).
        assertEquals(
            FreePlaySwitchCheck.Refused(FreePlaySwitchRefusal.TERM_LOANS_OUTSTANDING, owedCents = 54_000_000L),
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = EconomyMode.MANAGEMENT,
                requestedMode = EconomyMode.FREE,
                isScenarioActive = false,
                balanceCents = 0L,
                revolvingLoanCents = 0L,
                termLoansOutstandingCents = 54_000_000L,
            ),
        )
        assertEquals(
            FreePlaySwitchCheck.Refused(FreePlaySwitchRefusal.TERM_LOANS_OUTSTANDING, owedCents = 0L),
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = EconomyMode.MANAGEMENT,
                requestedMode = EconomyMode.FREE,
                isScenarioActive = false,
                balanceCents = 100_000L,
                revolvingLoanCents = 0L,
                termLoansOutstandingCents = 0L,
                hasActiveTermLoans = true,
            ),
        )

        // Approved at exact zero balance and positive balance when debt-free and no active scenario.
        assertEquals(
            FreePlaySwitchCheck.Allowed,
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = EconomyMode.MANAGEMENT,
                requestedMode = EconomyMode.FREE,
                isScenarioActive = false,
                balanceCents = 0L,
                revolvingLoanCents = 0L,
                termLoansOutstandingCents = 0L,
            ),
        )
        assertEquals(
            FreePlaySwitchCheck.Allowed,
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = EconomyMode.MANAGEMENT,
                requestedMode = EconomyMode.FREE,
                isScenarioActive = false,
                balanceCents = 5_000_000L,
                revolvingLoanCents = 0L,
                termLoansOutstandingCents = 0L,
            ),
        )
    }

    @Test
    fun isFreePlayLocked_unlocksOnceScenarioCompletesOrWhenNoScenario() {
        assertFalse(InsolvencyGuard.isFreePlayLocked(hasScenario = false, scenarioOutcomeIsSet = false))
        assertTrue(InsolvencyGuard.isFreePlayLocked(hasScenario = true, scenarioOutcomeIsSet = false))
        assertFalse(InsolvencyGuard.isFreePlayLocked(hasScenario = true, scenarioOutcomeIsSet = true))
    }

    // endregion

    // region Banner state, map alert navigation, high-speed slowdown & monitor lifecycle

    @Test
    fun bannerAndMapAlert_targetFinanceLoansAndEscalateInFinalSevenDays() {
        assertNull(InsolvencyGuard.bannerState(null))
        assertNull(InsolvencyGuard.mapAlert(null))

        val normal = requireNotNull(InsolvencyGuard.bannerState(daysLeft = 8L))
        assertEquals(8L, normal.daysLeft)
        assertFalse(normal.isCritical)
        assertEquals(FinancePanelTab.LOANS, normal.targetTab)

        for (criticalDay in listOf(7L, 1L, 0L)) {
            val critical = requireNotNull(InsolvencyGuard.bannerState(daysLeft = criticalDay))
            assertTrue("day $criticalDay should be critical", critical.isCritical)
            assertEquals(FinancePanelTab.LOANS, critical.targetTab)
        }

        val alert = requireNotNull(InsolvencyGuard.mapAlert(5L))
        assertEquals(5L, alert.daysLeft)
        assertEquals(0, alert.urgency)
        assertFalse(alert.foldsWhenRead)
        assertEquals(FinancePanelTab.LOANS, alert.targetTab)
    }

    @Test
    fun highSpeedThreshold_startsAt60x() {
        assertFalse(InsolvencyGuard.isHighSpeed(Speed.PAUSED))
        assertFalse(InsolvencyGuard.isHighSpeed(Speed.X1))
        assertFalse(InsolvencyGuard.isHighSpeed(Speed.X10))
        assertTrue(InsolvencyGuard.isHighSpeed(Speed.X60))
        assertTrue(InsolvencyGuard.isHighSpeed(Speed.X600))
    }

    @Test
    fun monitor_stepsDownHighSpeedOnce_supportsResumeDismissAndResetOnRecovery() {
        val monitor = InsolvencyMonitor()
        monitor.setScenario(
            InsolvencyScenarioSnapshot(
                scenarioId = "taiwan.test",
                insolvencyDays = 60L,
                insolventDays = 0L,
                outcomeIsSet = false,
            ),
        )
        assertTrue(monitor.isFreePlayLocked)

        // Cash positive at 600x -> no banner, no slowdown.
        val healthy = monitor.update(10_000L, false, EconomyMode.MANAGEMENT, Speed.X600)
        assertNull(healthy.banner)
        assertNull(healthy.stepDownTo)

        // Drop below zero at 600x -> steps down to 10x without pausing, emits slowdown notice.
        val crisis = monitor.update(-1L, false, EconomyMode.MANAGEMENT, Speed.X600)
        assertEquals(Speed.X10, crisis.stepDownTo)
        val crisisBanner = requireNotNull(crisis.banner)
        assertEquals(60L, crisisBanner.daysLeft)
        assertFalse(crisisBanner.isCritical)
        assertEquals(InsolvencySlowdownNotice(Speed.X600, Speed.X10, 60L), crisisBanner.slowdown)

        // Subsequent tick at 10x keeps notice updated without triggering another slowdown.
        monitor.setScenario(
            InsolvencyScenarioSnapshot("taiwan.test", insolvencyDays = 60L, insolventDays = 54L, outcomeIsSet = false),
        )
        val day6 = monitor.update(-500L, false, EconomyMode.MANAGEMENT, Speed.X10)
        assertNull(day6.stepDownTo)
        assertEquals(6L, day6.banner?.daysLeft)
        assertTrue(day6.banner?.isCritical == true)
        assertEquals(6L, day6.banner?.slowdown?.daysLeft)

        // Resuming restores 600x, clears slowdown header, and stays deduplicated while still in debt.
        val resumed = requireNotNull(monitor.consumeResumeSpeed())
        assertEquals(Speed.X600, resumed.first)
        assertNull(resumed.second?.slowdown)
        assertEquals(6L, resumed.second?.daysLeft)

        val noSpam = monitor.update(-500L, false, EconomyMode.MANAGEMENT, Speed.X600)
        assertNull(noSpam.stepDownTo)
        assertNull(noSpam.banner?.slowdown)
        assertEquals(6L, noSpam.banner?.daysLeft)

        // Recovering to balance == 0 clears banner and resets deduplication.
        val recovered = monitor.update(0L, false, EconomyMode.MANAGEMENT, Speed.X600)
        assertNull(recovered.banner)
        assertNull(recovered.stepDownTo)

        // Re-entering debt at 60x triggers slowdown anew.
        val recurred = monitor.update(-10L, false, EconomyMode.MANAGEMENT, Speed.X60)
        assertEquals(Speed.X10, recurred.stepDownTo)
        assertEquals(Speed.X60, recurred.banner?.slowdown?.previousSpeed)

        // Dismiss clears slowdown header while keeping countdown banner.
        val dismissed = monitor.dismissSlowdown()
        assertNotNull(dismissed)
        assertNull(dismissed?.slowdown)

        // Manual speed change away from 10x clears stale slowdown header; selecting 10x keeps it.
        monitor.update(0L, false, EconomyMode.MANAGEMENT, Speed.X60)
        monitor.update(-10L, false, EconomyMode.MANAGEMENT, Speed.X60)
        assertNotNull(monitor.onManualSpeedChange(Speed.X10)?.slowdown)
        assertNull(monitor.onManualSpeedChange(Speed.X1)?.slowdown)

        // Scenario ending clears banner, slowdown, and free-play lock immediately.
        monitor.setScenario(
            InsolvencyScenarioSnapshot("taiwan.test", insolvencyDays = 60L, insolventDays = 60L, outcomeIsSet = true, failedByInsolvency = true),
        )
        assertFalse(monitor.isFreePlayLocked)
        val ended = monitor.update(-10L, false, EconomyMode.MANAGEMENT, Speed.X600)
        assertNull(ended.banner)
        assertNull(ended.stepDownTo)

        // Reset leaves clean empty state.
        monitor.reset()
        assertNull(monitor.currentScenario)
        assertFalse(monitor.isFreePlayLocked)
    }

    @Test
    fun monitor_guardrailDisabledShowsBannerWithoutSteppingDownSpeed() {
        val monitor = InsolvencyMonitor()
        monitor.setScenario(InsolvencyScenarioSnapshot("taiwan.test", 60L, 0L, outcomeIsSet = false))
        val result = monitor.update(-100L, false, EconomyMode.MANAGEMENT, Speed.X600, guardrailEnabled = false)
        assertNull(result.stepDownTo)
        assertEquals(60L, result.banner?.daysLeft)
        assertNull(result.banner?.slowdown)
    }

    // endregion

    // region SavedGame JSON scenario reader & SFX routing

    @Test
    fun scenarioReader_parsesActiveCompletedBankruptAndSandboxSaves() {
        val activeFresh = """
            {"version":131,"world":{"clock":{"seconds":3600},"scenario":{"scenario":{"id":"sandbox.threeTowns","goals":[],"goldDays":180,"silverDays":270,"deadlineDays":365,"insolvencyDays":60},"startDay":0,"achieved":[null]}}}
        """.trimIndent().toByteArray(Charsets.UTF_8)
        assertEquals(
            InsolvencyScenarioSnapshot("sandbox.threeTowns", insolvencyDays = 60L, insolventDays = 0L, outcomeIsSet = false, failedByInsolvency = false),
            InsolvencyScenarioReader.parse(activeFresh),
        )

        val activeInDebt = """
            {"world":{"stations":[{"id":1,"name":"臺北"}],"scenario":{"scenario":{"id":"pingxi","insolvencyDays":60},"startDay":1,"achieved":[],"insolventDays":53}}}
        """.trimIndent().toByteArray(Charsets.UTF_8)
        assertEquals(
            InsolvencyScenarioSnapshot("pingxi", insolvencyDays = 60L, insolventDays = 53L, outcomeIsSet = false, failedByInsolvency = false),
            InsolvencyScenarioReader.parse(activeInDebt),
        )

        val bankrupt = """
            {"world":{"scenario":{"scenario":{"id":"pingxi","insolvencyDays":60},"startDay":1,"achieved":[],"insolventDays":60,"outcome":{"day":61,"failure":"insolvency"}}}}
        """.trimIndent().toByteArray(Charsets.UTF_8)
        assertEquals(
            InsolvencyScenarioSnapshot("pingxi", insolvencyDays = 60L, insolventDays = 60L, outcomeIsSet = true, failedByInsolvency = true),
            InsolvencyScenarioReader.parse(bankrupt),
        )

        val completed = """
            {"world":{"scenario":{"scenario":{"id":"pingxi","insolvencyDays":60},"startDay":1,"achieved":[10],"outcome":{"day":10,"rating":"gold"}}}}
        """.trimIndent().toByteArray(Charsets.UTF_8)
        assertEquals(
            InsolvencyScenarioSnapshot("pingxi", insolvencyDays = 60L, insolventDays = 0L, outcomeIsSet = true, failedByInsolvency = false),
            InsolvencyScenarioReader.parse(completed),
        )

        val noInsolvencyLimit = """
            {"world":{"scenario":{"scenario":{"id":"custom"},"startDay":0,"achieved":[]}}}
        """.trimIndent().toByteArray(Charsets.UTF_8)
        assertEquals(
            InsolvencyScenarioSnapshot("custom", insolvencyDays = null, insolventDays = 0L, outcomeIsSet = false, failedByInsolvency = false),
            InsolvencyScenarioReader.parse(noInsolvencyLimit),
        )

        // Sandbox (no scenario), null, empty, or malformed payloads return null without throwing.
        assertNull(InsolvencyScenarioReader.parse("""{"world":{"clock":{"seconds":0}}}""".toByteArray(Charsets.UTF_8)))
        assertNull(InsolvencyScenarioReader.parse("""{"world":{"scenario":null}}""".toByteArray(Charsets.UTF_8)))
        assertNull(InsolvencyScenarioReader.parse(null))
        assertNull(InsolvencyScenarioReader.parse(ByteArray(0)))
        assertNull(InsolvencyScenarioReader.parse("not-json".toByteArray(Charsets.UTF_8)))
    }

    @Test
    fun sfxCueRouter_triggersEdgeWarningsForInsolvencyAndRefusalForFreePlaySwitch() {
        val day60 = InsolvencyBannerState(daysLeft = 60L, isCritical = false)
        val day59 = InsolvencyBannerState(daysLeft = 59L, isCritical = false)
        val day8 = InsolvencyBannerState(daysLeft = 8L, isCritical = false)
        val day7 = InsolvencyBannerState(daysLeft = 7L, isCritical = true)
        val day6 = InsolvencyBannerState(daysLeft = 6L, isCritical = true)
        val day60Slowed = InsolvencyBannerState(daysLeft = 60L, isCritical = false, slowdown = InsolvencySlowdownNotice(Speed.X60, Speed.X10, 60L))

        assertEquals(GameSfxCue.WARNING, SfxCueRouter.cueForInsolvencyTransition(null, day60))
        assertNull(SfxCueRouter.cueForInsolvencyTransition(day60, day59))
        assertEquals(GameSfxCue.WARNING, SfxCueRouter.cueForInsolvencyTransition(day8, day7))
        assertNull(SfxCueRouter.cueForInsolvencyTransition(day7, day6))
        assertEquals(GameSfxCue.WARNING, SfxCueRouter.cueForInsolvencyTransition(day60, day60Slowed))
        assertNull(SfxCueRouter.cueForInsolvencyTransition(day60Slowed, day60))
        assertNull(SfxCueRouter.cueForInsolvencyTransition(day6, null))

        assertNull(SfxCueRouter.cueForFreePlaySwitch(FreePlaySwitchCheck.Unchanged))
        assertEquals(GameSfxCue.WHOOSH, SfxCueRouter.cueForFreePlaySwitch(FreePlaySwitchCheck.Allowed))
        assertEquals(
            GameSfxCue.REFUSED,
            SfxCueRouter.cueForFreePlaySwitch(FreePlaySwitchCheck.Refused(FreePlaySwitchRefusal.IN_THE_RED)),
        )
    }

    // endregion

    // region Verbatim iOS trilingual resource lock, wiring, and hygiene

    @Test
    fun stringsInsolvency_matchIosVerbatimInAllThreeLanguagesAndAreAllUsed() {
        val mainDir = StringsAndWiringTestSources.mainDir()
        val folders = listOf("values", "values-zh-rTW", "values-ja")
        val tables = folders.associateWith { folder -> parseResources(File(mainDir, "res/$folder/strings_insolvency.xml")) }
        val en = tables.getValue("values")
        val zh = tables.getValue("values-zh-rTW")
        val ja = tables.getValue("values-ja")

        assertEquals(14, en.strings.size)
        assertEquals(2, en.plurals.size)
        for (folder in folders.drop(1)) {
            val table = tables.getValue(folder)
            assertEquals("$folder strings keys", en.strings.keys, table.strings.keys)
            assertEquals("$folder plurals keys", en.plurals.keys, table.plurals.keys)
        }

        // Verify verbatim alignment against iOS authoritative Swift & XCStrings sources (0 invented copy).
        val newsLog = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/NewsLog.swift").readText()
        val guardrail = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/HighSpeedGuardrail.swift").readText()
        val simLoop = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/GameSession+SimulationLoop.swift").readText()
        val iosGoals = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/GoalsPanel.swift").readText()
        val xcstrings = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/Localizable.xcstrings").readText()
        val jaAC = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_A_C.swift").readText()
        val jaDK = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_D_K.swift").readText()
        val jaLO = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_L_O.swift").readText()
        val jaTZ = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_T_Z.swift").readText()
        val jaOther = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_Other.swift").readText()

        // NewsLog.swift + Japanese_A_C.swift
        assertTrue(newsLog.contains("\"Bankruptcy in \\(days) day\\(days == 1 ? \"\" : \"s\")\", \"破產倒數 \\(days) 天\""))
        assertEquals("Bankruptcy in %1\$d day", en.plurals.getValue("insolvency_countdown_fmt").getValue("one"))
        assertEquals("Bankruptcy in %1\$d days", en.plurals.getValue("insolvency_countdown_fmt").getValue("other"))
        assertEquals("破產倒數 %1\$d 天", zh.plurals.getValue("insolvency_countdown_fmt").getValue("other"))
        assertTrue(jaAC.contains("Bankruptcy in {0} day{1}\t破産まであと{0}日"))
        assertEquals("破産まであと%1\$d日", ja.plurals.getValue("insolvency_countdown_fmt").getValue("other"))

        // HighSpeedGuardrail.swift + Japanese shards
        assertTrue(guardrail.contains("\"Cash crisis\", \"資金危機\""))
        assertEquals("Cash crisis", en.strings.getValue("insolvency_cash_crisis_title"))
        assertEquals("資金危機", zh.strings.getValue("insolvency_cash_crisis_title"))
        assertTrue(jaAC.contains("Cash crisis\t資金危機"))
        assertEquals("資金危機", ja.strings.getValue("insolvency_cash_crisis_title"))

        assertTrue(guardrail.contains("\"Cash is below zero with \\(days) day\\(days == 1 ? \"\" : \"s\") left before insolvency.\""))
        assertTrue(guardrail.contains("\"現金低於零，再 \\(days) 天就會破產。\""))
        assertTrue(jaAC.contains("Cash is below zero with {0} day{1} left before insolvency.\t資金が赤字です。あと{0}日で破産します。"))
        assertEquals("Cash is below zero with %1\$d day left before insolvency.", en.plurals.getValue("insolvency_cash_crisis_detail_fmt").getValue("one"))
        assertEquals("Cash is below zero with %1\$d days left before insolvency.", en.plurals.getValue("insolvency_cash_crisis_detail_fmt").getValue("other"))
        assertEquals("現金低於零，再 %1\$d 天就會破產。", zh.plurals.getValue("insolvency_cash_crisis_detail_fmt").getValue("other"))
        assertEquals("資金が赤字です。あと%1\$d日で破産します。", ja.plurals.getValue("insolvency_cash_crisis_detail_fmt").getValue("other"))

        assertTrue(guardrail.contains("\"\\(from) → \\(to) · Cash crisis\", \"\\(from) → \\(to) · 資金危機\""))
        assertTrue(jaOther.contains("{0} → {1} · Cash crisis\t{0} → {1} · 資金危機"))
        assertTrue(guardrail.contains("\"Open Finance\", \"查看財務\""))
        assertTrue(jaLO.contains("Open Finance\t財務を開く"))
        assertTrue(guardrail.contains("\"Back to \\(previous)\", \"恢復 \\(previous)\""))
        assertTrue(jaAC.contains("Back to {0}\t{0}へ戻る"))
        assertTrue(guardrail.contains("\"Dismiss slowdown notice\", \"關閉降速提示\""))
        assertTrue(jaDK.contains("Dismiss slowdown notice\t減速通知を閉じる"))

        // GoalsPanel.swift + Japanese_Other.swift
        assertTrue(iosGoals.contains("\": cash has been below zero at midnight\""))
        assertTrue(iosGoals.contains("\"：午夜現金仍低於零\""))
        assertTrue(jaOther.contains(": cash has been below zero at midnight\t：深夜0時に現金がマイナスでした"))

        // Localizable.xcstrings + GameSession+SimulationLoop.swift + Japanese shards
        assertTrue(xcstrings.contains("\"Switch to Free Play\"") && xcstrings.contains("切換到自由模式") && xcstrings.contains("フリープレイに切り替え"))
        assertTrue(simLoop.contains(zh.strings.getValue("free_play_switch_confirm")))
        assertTrue(simLoop.contains(zh.strings.getValue("free_play_refuse_not_free")))
        assertTrue(simLoop.contains(zh.strings.getValue("free_play_refuse_challenge_locked")))
        assertTrue(simLoop.contains(zh.strings.getValue("free_play_refuse_in_the_red")))
        assertTrue(simLoop.contains(zh.strings.getValue("free_play_switched_success")))
        assertTrue(jaDK.contains(ja.strings.getValue("free_play_switch_confirm")))
        assertTrue(jaDK.contains(ja.strings.getValue("free_play_refuse_not_free")))
        assertTrue(jaAC.contains(ja.strings.getValue("free_play_refuse_challenge_locked")))
        assertTrue(jaTZ.contains(ja.strings.getValue("free_play_refuse_in_the_red")))
        assertTrue(jaDK.contains(ja.strings.getValue("free_play_switched_success")))
        assertTrue(jaTZ.contains("会社にはまだ{0}の借入金があります。フリープレイでは利息を払わないため、切り替える前に返済してください。"))
        assertTrue(jaTZ.contains("会社にはまだ利息込みで{0}の定期借入があります。フリープレイでは返済されないため、切り替える前に返済してください。"))

        // Format arguments match across all three languages.
        val argPattern = Regex("""%\d+\$[sd]""")
        for (folder in folders.drop(1)) {
            val table = tables.getValue(folder)
            for ((key, enVal) in en.strings) {
                assertEquals(
                    "$folder/$key format args",
                    argPattern.findAll(enVal).map { it.value }.sorted().toList(),
                    argPattern.findAll(table.strings.getValue(key)).map { it.value }.sorted().toList(),
                )
            }
            for ((key, enItems) in en.plurals) {
                assertEquals(
                    "$folder/$key plural args",
                    argPattern.findAll(enItems.getValue("other")).map { it.value }.sorted().toList(),
                    argPattern.findAll(table.plurals.getValue(key).getValue("other")).map { it.value }.sorted().toList(),
                )
            }
        }

        // Every resource key is referenced in production Kotlin (zero unused resources).
        val uiSources = StringsAndWiringTestSources.source("ui/components/InsolvencyBanner.kt") +
            StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt") +
            StringsAndWiringTestSources.source("ui/panels/GoalsPanel.kt")
        for (key in en.strings.keys) {
            assertTrue("R.string.$key is unused", "R.string.$key" in uiSources)
        }
        for (key in en.plurals.keys) {
            assertTrue("R.plurals.$key is unused", "R.plurals.$key" in uiSources)
        }
    }

    @Test
    fun wiringAndHygiene_pureKotlinCore_zeroBangBang_andLoansJumpWired() {
        val guardSource = StringsAndWiringTestSources.source("InsolvencyGuard.kt")
        assertFalse("InsolvencyGuard must not import android.*", "import android." in guardSource)
        assertFalse("InsolvencyGuard must not import androidx.*", "import androidx." in guardSource)

        for (file in listOf(
            "InsolvencyGuard.kt",
            "ui/components/InsolvencyBanner.kt",
        )) {
            val text = StringsAndWiringTestSources.source(file)
            assertFalse("$file must not contain !!", "!!" in text)
        }

        val sessionSource = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue("GameSession exposes insolvencyBanner", "val insolvencyBanner: StateFlow<InsolvencyBannerState?>" in sessionSource)
        assertTrue("GameSession exposes isFreePlayLocked", "val isFreePlayLocked: Boolean" in sessionSource)
        assertTrue("GameSession exposes evaluateFreePlaySwitch", "suspend fun evaluateFreePlaySwitch(requestedMode: EconomyMode)" in sessionSource)
        assertTrue("GameSession exposes dismissInsolvencySlowdownNotice", "fun dismissInsolvencySlowdownNotice()" in sessionSource)
        assertTrue("GameSession exposes resumeSpeedAfterInsolvencySlowdown", "fun resumeSpeedAfterInsolvencySlowdown()" in sessionSource)

        val screenSource = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue("GameScreen mounts InsolvencyBannerHudSlot", "InsolvencyBannerHudSlot(" in screenSource)
        assertTrue("GameScreen routes banner tap to FinancePanelTab.LOANS", "FinanceTabRequest(FinancePanelTab.LOANS, financeTabNonce)" in screenSource)
        assertTrue("GameScreen wires insolvency SFX", "SfxCueRouter.cueForInsolvencyTransition(" in screenSource)

        val opsSource = StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt")
        assertTrue("FinancePanelLeaf supports requestedTab", "requestedTab: FinanceTabRequest? = null" in opsSource)
        assertTrue("FinanceStatusPillLeaf shows InsolvencyCountdownPill", "InsolvencyCountdownPill(" in opsSource)
    }

    // endregion

    private data class ResourceTable(
        val strings: Map<String, String>,
        val plurals: Map<String, Map<String, String>>,
    )

    private fun parseResources(file: File): ResourceTable {
        assertTrue("${file.path} must exist", file.isFile)
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val strings = LinkedHashMap<String, String>()
        val stringNodes = doc.getElementsByTagName("string")
        for (i in 0 until stringNodes.length) {
            val el = stringNodes.item(i) as Element
            strings[el.getAttribute("name")] = el.textContent
        }
        val plurals = LinkedHashMap<String, Map<String, String>>()
        val pluralNodes = doc.getElementsByTagName("plurals")
        for (i in 0 until pluralNodes.length) {
            val el = pluralNodes.item(i) as Element
            val items = LinkedHashMap<String, String>()
            val itemNodes = el.getElementsByTagName("item")
            for (j in 0 until itemNodes.length) {
                val item = itemNodes.item(j) as Element
                items[item.getAttribute("quantity")] = item.textContent
            }
            plurals[el.getAttribute("name")] = items
        }
        return ResourceTable(strings, plurals)
    }
}
