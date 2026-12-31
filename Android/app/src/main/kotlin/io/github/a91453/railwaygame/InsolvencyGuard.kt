package io.github.a91453.railwaygame

/*
 * Decision 2485 (Android 1.0 P1 [G-07]): 1:1 port of iOS insolvency countdown,
 * map-alert navigation to Finance -> Loans, high-speed (60x+) cash-crisis
 * slowdown guardrail, and the five free-play anti-escape guards.
 *
 * Pure Kotlin (zero `android.*` / `androidx.*` imports) so every boundary rule,
 * plural form, slowdown deduplication, JSON reader, and free-play refusal is
 * verified deterministically on the JVM. GameCore remains the single authority
 * for balances, loans, midnight `insolventDays` updates, and scenario outcomes.
 *
 * Authoritative iOS references:
 * - `Sources/GamePresentation/NewsLog.swift:440-457` (`insolvencyCountdown`, `insolvencyCountdownText`)
 * - `Sources/GamePresentation/EconomyText.swift:220-222` (`GameEconomy.showsInTheRed`)
 * - `Sources/GamePresentation/MapAlerts.swift:37,44,116-117,286-288,367-370` (`.insolvency(days:)`, `.loans(station)`)
 * - `Sources/GamePresentation/MapClutter.swift:73` (urgency 0)
 * - `Sources/GamePresentation/HighSpeedGuardrail.swift:19-354` (60x+ -> 10x auto-slowdown, anti-spam watch)
 * - `Sources/GamePresentation/GameSession+SimulationLoop.swift:125-193` (`setEconomyMode`, `isFreePlayLocked`)
 */

/** Minimal scenario insolvency state extracted from a `SavedGame` JSON payload. */
internal data class InsolvencyScenarioSnapshot(
    val scenarioId: String,
    /** Maximum consecutive midnights below zero before bankruptcy (`Scenario.insolvencyDays`), or `null` if none. */
    val insolvencyDays: Long?,
    /** Consecutive midnights already spent below zero (`ScenarioState.insolventDays`). */
    val insolventDays: Long,
    /** Whether `ScenarioState.outcome != null` (completed or failed). */
    val outcomeIsSet: Boolean,
    /** Whether the scenario ended specifically with `failure == "insolvency"`. */
    val failedByInsolvency: Boolean = false,
) {
    /** True while a scenario is still being played (`outcome == null`, iOS `GameSession.isFreePlayLocked`). */
    val isActive: Boolean get() = !outcomeIsSet
}

/**
 * Streaming reader for `world.scenario` inside `GameCoreNative.saveWorld` JSON bytes.
 * Skips timetables, logs, and map geometry via [JsonOutline]; returns `null` when no
 * scenario is active or the payload cannot be decoded.
 */
internal object InsolvencyScenarioReader {
    private val SAVED = JsonOutline.of(
        "world" to JsonOutline.of(
            "scenario" to JsonOutline.of(
                "scenario" to JsonOutline.of(
                    "id" to JsonOutline.WHOLE,
                    "insolvencyDays" to JsonOutline.WHOLE,
                ),
                "insolventDays" to JsonOutline.WHOLE,
                "outcome" to JsonOutline.of(
                    "day" to JsonOutline.WHOLE,
                    "failure" to JsonOutline.WHOLE,
                    "rating" to JsonOutline.WHOLE,
                ),
            ),
        ),
    )

    fun parse(save: ByteArray?): InsolvencyScenarioSnapshot? {
        if (save == null || save.isEmpty()) return null
        val world = (SAVED.read(save) as? JsonValue.Object)?.obj("world") ?: return null
        val state = world.obj("scenario") ?: return null
        val rules = state.obj("scenario") ?: return null
        val id = rules.string("id")?.takeIf { it.isNotEmpty() } ?: return null
        val limit = rules.long("insolvencyDays")
        val insolvent = state.long("insolventDays")?.coerceAtLeast(0L) ?: 0L
        val outcome = state.obj("outcome")
        return InsolvencyScenarioSnapshot(
            scenarioId = id,
            insolvencyDays = limit,
            insolventDays = insolvent,
            outcomeIsSet = outcome != null,
            failedByInsolvency = outcome?.string("failure") == "insolvency",
        )
    }
}

/**
 * Non-blocking notice emitted when running at `>= 60x` (`Speed.X60` or `Speed.X600`)
 * and an active insolvency countdown triggers automatic step-down to `10x`
 * (iOS `HighSpeedGuardrail.Notice`, decision 1206).
 */
data class InsolvencySlowdownNotice(
    val previousSpeed: Speed,
    val slowedTo: Speed = InsolvencyGuard.SAFE_SLOWDOWN_SPEED,
    val daysLeft: Long,
)

/**
 * Immutable UI state for the top insolvency countdown banner and HUD badge.
 * Present only when [InsolvencyGuard.insolvencyCountdown] is non-null.
 */
data class InsolvencyBannerState(
    val daysLeft: Long,
    /** True during the final crisis week (`daysLeft <= 7`), elevating visual urgency. */
    val isCritical: Boolean,
    /** Non-null after high-speed (`>= 60x`) auto-slowdown stepped speed down to `10x`. */
    val slowdown: InsolvencySlowdownNotice? = null,
) {
    /** Navigation target when the player taps the alert banner (iOS `MapAlertNavigationIntent.Target.loans`). */
    internal val targetTab: FinancePanelTab get() = FinancePanelTab.LOANS
}

/**
 * One-shot request to open the Finance panel directly on a specific tab (e.g.
 * [FinancePanelTab.LOANS] when tapping the insolvency banner or alert), matching iOS
 * `GameScreenState.economyFocus`.
 */
class FinanceTabRequest internal constructor(
    internal val tab: FinancePanelTab,
    internal val nonce: Long,
) {
    override fun equals(other: Any?): Boolean =
        other is FinanceTabRequest && tab == other.tab && nonce == other.nonce

    override fun hashCode(): Int = 31 * tab.hashCode() + nonce.hashCode()

    override fun toString(): String = "FinanceTabRequest(tab=$tab, nonce=$nonce)"
}

/**
 * Pure map-alert descriptor matching iOS `MapAlert.Kind.insolvency(days:)`:
 * urgency `0` (highest), `foldsWhenRead = false` (financial warning stays visible),
 * and tapping opens the Finance panel's Loans tab without modifying world state.
 */
internal data class InsolvencyMapAlert(
    val daysLeft: Long,
    val urgency: Int = InsolvencyGuard.ALERT_URGENCY,
    val foldsWhenRead: Boolean = false,
    val targetTab: FinancePanelTab = FinancePanelTab.LOANS,
)

/**
 * Why `GameSession.setEconomyMode` refuses a mode switch, in exact iOS priority order
 * (`Sources/GamePresentation/GameSession+SimulationLoop.swift:125-160`).
 */
enum class FreePlaySwitchRefusal {
    /** Rule 1: Free play cannot switch back to management mode. */
    CANNOT_RETURN_TO_MANAGEMENT,

    /** Rule 2: A challenge is currently active (`scenario != null && outcome == null`). */
    SCENARIO_ACTIVE,

    /** Rule 3: Cash balance is below zero (`balanceCents < 0`; `0` is allowed). */
    IN_THE_RED,

    /** Rule 4: Revolving loan balance is non-zero. */
    REVOLVING_LOAN_OWED,

    /** Rule 5: One or more term loans remain outstanding. */
    TERM_LOANS_OUTSTANDING,
}

/** Outcome of evaluating a company economy-mode switch against iOS's five guards. */
sealed interface FreePlaySwitchCheck {
    /** Requested mode already matches current mode (no-op). */
    data object Unchanged : FreePlaySwitchCheck

    /** All five guards passed; switching from management to free play is allowed. */
    data object Allowed : FreePlaySwitchCheck

    /** Refused by [reason]; [owedCents] holds the unpaid revolving or term-loan total when applicable. */
    data class Refused(
        val reason: FreePlaySwitchRefusal,
        val owedCents: Long = 0L,
    ) : FreePlaySwitchCheck
}

/** Trilingual selector for pure-Kotlin iOS-parity copy formatting and golden tests. */
internal enum class InsolvencyLanguage {
    ENGLISH,
    TRADITIONAL_CHINESE,
    JAPANESE,
}

/** Pure-Kotlin insolvency countdown, map alert, high-speed slowdown, and free-play guard rules. */
internal object InsolvencyGuard {
    /** Standard challenge insolvency limit in days (iOS `Scenarios.swift:108,127,148`). */
    const val DEFAULT_SCENARIO_INSOLVENCY_DAYS: Long = 60L

    /** Final crisis week threshold (<= 7 days left) for elevated banner severity. */
    const val CRITICAL_DAYS_THRESHOLD: Long = 7L

    /** Highest urgency rank matching iOS `MapClutter.urgency(.insolvency) == 0`. */
    const val ALERT_URGENCY: Int = 0

    /** High-speed auto-slowdown trigger floor (iOS `HighSpeedGuardrail.triggerSpeed == .x60`). */
    val TRIGGER_HIGH_SPEED: Speed = Speed.X60

    /** Safe observation speed stepped down to without pausing (iOS `HighSpeedGuardrail.safeSpeed == .x10`). */
    val SAFE_SLOWDOWN_SPEED: Speed = Speed.X10

    /**
     * Whether the company balance is shown in the red (`GameEconomy.showsInTheRed`):
     * `balanceCents < 0` and not unlimited funds. Note `balanceCents == 0` is NOT in the red.
     */
    fun showsInTheRed(balanceCents: Long, unlimitedFunds: Boolean = false): Boolean =
        !unlimitedFunds && balanceCents < 0L

    /**
     * Whether free play is locked because an unfinished challenge is running
     * (iOS `GameSession.isFreePlayLocked`: `world.scenario.map { $0.outcome == nil } ?? false`).
     */
    fun isFreePlayLocked(hasScenario: Boolean, scenarioOutcomeIsSet: Boolean): Boolean =
        hasScenario && !scenarioOutcomeIsSet

    /** Whether [speed] is `60x` or faster (iOS `HighSpeedGuardrail.isHighSpeed(_:)`). */
    fun isHighSpeed(speed: Speed): Boolean =
        speed.tenthsPerTick >= TRIGGER_HIGH_SPEED.tenthsPerTick

    /**
     * Overflow-safe plural quantity for Android `pluralStringResource(id, count, days)`:
     * clamps extreme `Long` values to `Int.MAX_VALUE` so `days.toInt()` never truncates
     * an out-of-range value into `1` (wrong singular form).
     */
    fun pluralQuantity(days: Long): Int = days.coerceIn(0L, Int.MAX_VALUE.toLong()).toInt()

    /**
     * Days left before the active challenge fails to insolvency, or `null` when no countdown applies.
     *
     * Aligns 1:1 with iOS `GameWorld.insolvencyCountdown` (`NewsLog.swift:447-451`) while also
     * guarding `economyMode == EconomyMode.MANAGEMENT` (preventing countdowns in legacy
     * pre-decision-497 free-play saves where `judgeScenario` never runs) and overflow-safe
     * clamping to `0L` when `scenarioInsolventDays >= limit`.
     */
    fun insolvencyCountdown(
        balanceCents: Long,
        economyMode: EconomyMode,
        scenarioInsolvencyDays: Long?,
        scenarioInsolventDays: Long,
        scenarioOutcomeIsSet: Boolean,
        unlimitedFunds: Boolean = false,
    ): Long? {
        if (scenarioOutcomeIsSet) return null
        val limit = scenarioInsolvencyDays ?: return null
        if (limit <= 0L) return null
        if (economyMode != EconomyMode.MANAGEMENT) return null
        if (!showsInTheRed(balanceCents, unlimitedFunds)) return null
        val safeInsolventDays = scenarioInsolventDays.coerceAtLeast(0L)
        return if (safeInsolventDays >= limit) 0L else limit - safeInsolventDays
    }

    /** Convenience overload reading [InsolvencyScenarioSnapshot]. */
    fun insolvencyCountdown(
        balanceCents: Long,
        unlimitedFunds: Boolean,
        economyMode: EconomyMode,
        scenario: InsolvencyScenarioSnapshot?,
    ): Long? {
        val active = scenario ?: return null
        return insolvencyCountdown(
            balanceCents = balanceCents,
            economyMode = economyMode,
            scenarioInsolvencyDays = active.insolvencyDays,
            scenarioInsolventDays = active.insolventDays,
            scenarioOutcomeIsSet = active.outcomeIsSet,
            unlimitedFunds = unlimitedFunds,
        )
    }

    /**
     * Evaluates switching company economy mode against iOS `GameSession.setEconomyMode(_:)`'s
     * five anti-escape guards in exact priority order:
     * 1. Already in requested mode -> [FreePlaySwitchCheck.Unchanged]
     * 2. Requesting non-free mode -> [FreePlaySwitchRefusal.CANNOT_RETURN_TO_MANAGEMENT]
     * 3. Active challenge (`isScenarioActive`) -> [FreePlaySwitchRefusal.SCENARIO_ACTIVE]
     * 4. Negative cash (`balanceCents < 0`; `0` is allowed) -> [FreePlaySwitchRefusal.IN_THE_RED]
     * 5. Unpaid revolving loan (`revolvingLoanCents > 0`) -> [FreePlaySwitchRefusal.REVOLVING_LOAN_OWED]
     * 6. Unpaid term loans (`termLoansOutstandingCents > 0` or `hasActiveTermLoans`) -> [FreePlaySwitchRefusal.TERM_LOANS_OUTSTANDING]
     */
    fun evaluateFreePlaySwitch(
        currentMode: EconomyMode,
        requestedMode: EconomyMode,
        isScenarioActive: Boolean,
        balanceCents: Long,
        revolvingLoanCents: Long,
        termLoansOutstandingCents: Long,
        hasActiveTermLoans: Boolean = termLoansOutstandingCents > 0L,
    ): FreePlaySwitchCheck {
        if (requestedMode == currentMode) return FreePlaySwitchCheck.Unchanged
        if (requestedMode != EconomyMode.FREE) {
            return FreePlaySwitchCheck.Refused(FreePlaySwitchRefusal.CANNOT_RETURN_TO_MANAGEMENT)
        }
        if (isScenarioActive) {
            return FreePlaySwitchCheck.Refused(FreePlaySwitchRefusal.SCENARIO_ACTIVE)
        }
        if (balanceCents < 0L) {
            return FreePlaySwitchCheck.Refused(FreePlaySwitchRefusal.IN_THE_RED)
        }
        if (revolvingLoanCents > 0L) {
            return FreePlaySwitchCheck.Refused(
                reason = FreePlaySwitchRefusal.REVOLVING_LOAN_OWED,
                owedCents = revolvingLoanCents,
            )
        }
        if (hasActiveTermLoans || termLoansOutstandingCents > 0L) {
            return FreePlaySwitchCheck.Refused(
                reason = FreePlaySwitchRefusal.TERM_LOANS_OUTSTANDING,
                owedCents = termLoansOutstandingCents.coerceAtLeast(0L),
            )
        }
        return FreePlaySwitchCheck.Allowed
    }

    /** Builds the iOS-equivalent map alert model for an active countdown, or `null`. */
    fun mapAlert(daysLeft: Long?): InsolvencyMapAlert? =
        daysLeft?.let { InsolvencyMapAlert(daysLeft = it.coerceAtLeast(0L)) }

    /** Builds [InsolvencyBannerState] from an active countdown and optional high-speed slowdown notice. */
    fun bannerState(
        daysLeft: Long?,
        slowdown: InsolvencySlowdownNotice? = null,
    ): InsolvencyBannerState? {
        val safeDays = daysLeft?.coerceAtLeast(0L) ?: return null
        return InsolvencyBannerState(
            daysLeft = safeDays,
            isCritical = safeDays <= CRITICAL_DAYS_THRESHOLD,
            slowdown = slowdown?.copy(daysLeft = safeDays),
        )
    }

    /** Speed label aligned with iOS `GameSpeed.label(in:)` (`DisplayText.swift:953-963`). */
    fun speedLabel(speed: Speed): String = when (speed) {
        Speed.PAUSED -> "0×"
        Speed.X1 -> "1×"
        Speed.X10 -> "10×"
        Speed.X60 -> "60×"
        Speed.X600 -> "600×"
    }

    /**
     * Verbatim iOS `insolvencyCountdownText` (`NewsLog.swift:456`, `Japanese_A_C.swift:522`).
     * English distinguishes singular `1 day` from `0 days` / `2+ days`.
     */
    fun countdownText(days: Long, language: InsolvencyLanguage): String {
        val safe = days.coerceAtLeast(0L)
        return when (language) {
            InsolvencyLanguage.ENGLISH -> "Bankruptcy in $safe day${if (safe == 1L) "" else "s"}"
            InsolvencyLanguage.TRADITIONAL_CHINESE -> "破產倒數 $safe 天"
            InsolvencyLanguage.JAPANESE -> "破産まであと${safe}日"
        }
    }

    /**
     * Verbatim iOS `HighSpeedGuardrail.Notice.detail` for `.insolvency`
     * (`HighSpeedGuardrail.swift:175-178`, `Japanese_A_C.swift:829`).
     */
    fun cashCrisisDetailText(days: Long, language: InsolvencyLanguage): String {
        val safe = days.coerceAtLeast(0L)
        return when (language) {
            InsolvencyLanguage.ENGLISH ->
                "Cash is below zero with $safe day${if (safe == 1L) "" else "s"} left before insolvency."
            InsolvencyLanguage.TRADITIONAL_CHINESE ->
                "現金低於零，再 $safe 天就會破產。"
            InsolvencyLanguage.JAPANESE ->
                "資金が赤字です。あと${safe}日で破産します。"
        }
    }

    /**
     * Verbatim iOS `HighSpeedGuardrail.Notice.headline` for `.cashCrisis`
     * (`HighSpeedGuardrail.swift:156`, `Japanese_Other.swift:697`).
     */
    fun slowdownHeadlineText(
        previousSpeed: Speed,
        slowedTo: Speed,
        language: InsolvencyLanguage,
    ): String {
        val from = speedLabel(previousSpeed)
        val to = speedLabel(slowedTo)
        return when (language) {
            InsolvencyLanguage.ENGLISH -> "$from → $to · Cash crisis"
            InsolvencyLanguage.TRADITIONAL_CHINESE -> "$from → $to · 資金危機"
            InsolvencyLanguage.JAPANESE -> "$from → $to · 資金危機"
        }
    }
}

/**
 * Thread-safe insolvency countdown and high-speed (`>= 60x`) slowdown monitor aligned with
 * iOS `HighSpeedGuardrail.Watch` and `GameSession` slowdown notice lifecycle.
 *
 * - Steps high speed (`X60` / `X600`) down to `X10` without pausing at most once per
 *   continuous insolvency episode (deduplicated until balance returns `>= 0` or scenario ends).
 * - Resets deduplication cleanly once the cash crisis clears or the world swaps.
 * - Clears stale slowdown banners when the player manually selects a speed other than `X10`.
 */
internal class InsolvencyMonitor {
    data class UpdateResult(
        val banner: InsolvencyBannerState?,
        /** Non-null only on the tick that newly triggers automatic step-down to `Speed.X10`. */
        val stepDownTo: Speed?,
    )

    private val lock = Any()
    private var scenario: InsolvencyScenarioSnapshot? = null
    private var slowdownAcknowledged: Boolean = false
    private var activeSlowdown: InsolvencySlowdownNotice? = null
    private var lastBanner: InsolvencyBannerState? = null

    val currentScenario: InsolvencyScenarioSnapshot?
        get() = synchronized(lock) { scenario }

    val isFreePlayLocked: Boolean
        get() = synchronized(lock) {
            val s = scenario
            s != null && InsolvencyGuard.isFreePlayLocked(hasScenario = true, scenarioOutcomeIsSet = s.outcomeIsSet)
        }

    fun setScenario(snapshot: InsolvencyScenarioSnapshot?) {
        synchronized(lock) {
            scenario = snapshot
            if (snapshot == null || snapshot.outcomeIsSet) {
                slowdownAcknowledged = false
                activeSlowdown = null
                lastBanner = null
            }
        }
    }

    fun update(
        balanceCents: Long,
        unlimitedFunds: Boolean,
        economyMode: EconomyMode,
        currentSpeed: Speed,
        guardrailEnabled: Boolean = true,
    ): UpdateResult = synchronized(lock) {
        val daysLeft = InsolvencyGuard.insolvencyCountdown(
            balanceCents = balanceCents,
            unlimitedFunds = unlimitedFunds,
            economyMode = economyMode,
            scenario = scenario,
        )
        if (daysLeft == null) {
            slowdownAcknowledged = false
            activeSlowdown = null
            lastBanner = null
            return UpdateResult(banner = null, stepDownTo = null)
        }

        var stepDown: Speed? = null
        if (guardrailEnabled && !slowdownAcknowledged && currentSpeed != Speed.PAUSED && InsolvencyGuard.isHighSpeed(currentSpeed)) {
            slowdownAcknowledged = true
            activeSlowdown = InsolvencySlowdownNotice(
                previousSpeed = currentSpeed,
                slowedTo = InsolvencyGuard.SAFE_SLOWDOWN_SPEED,
                daysLeft = daysLeft,
            )
            stepDown = InsolvencyGuard.SAFE_SLOWDOWN_SPEED
        } else {
            activeSlowdown = activeSlowdown?.copy(daysLeft = daysLeft)
        }

        val banner = InsolvencyGuard.bannerState(daysLeft = daysLeft, slowdown = activeSlowdown)
        lastBanner = banner
        UpdateResult(banner = banner, stepDownTo = stepDown)
    }

    /** Clears the slowdown banner while keeping `10x` speed (iOS `dismissHighSpeedGuardrailNotice`). */
    fun dismissSlowdown(): InsolvencyBannerState? = synchronized(lock) {
        activeSlowdown = null
        val updated = lastBanner?.copy(slowdown = null)
        lastBanner = updated
        updated
    }

    /** Consumes and returns the pre-slowdown speed to restore (iOS `resumeSpeedAfterGuardrail`). */
    fun consumeResumeSpeed(): Pair<Speed, InsolvencyBannerState?>? = synchronized(lock) {
        val notice = activeSlowdown ?: return null
        activeSlowdown = null
        val updated = lastBanner?.copy(slowdown = null)
        lastBanner = updated
        notice.previousSpeed to updated
    }

    /** Clears a stale slowdown notice when the player manually picks another speed. */
    fun onManualSpeedChange(speed: Speed): InsolvencyBannerState? = synchronized(lock) {
        val notice = activeSlowdown
        if (notice != null && speed != notice.slowedTo) {
            activeSlowdown = null
            lastBanner = lastBanner?.copy(slowdown = null)
        }
        lastBanner
    }

    /** Resets all state when swapping or closing a world. */
    fun reset() {
        synchronized(lock) {
            scenario = null
            slowdownAcknowledged = false
            activeSlowdown = null
            lastBanner = null
        }
    }
}
