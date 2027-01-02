package io.github.a91453.railwaygame

/**
 * Decision 1748: the first five minutes' coach cards. Five one-time hints, shown
 * one at a time, each only once its moment has come, the earliest in the order
 * first (decision 2559); none goes away on a timer. A step ends when the player dismisses it or does what it asks
 * (except [CoachStep.CAMERA_3D_GESTURES], which stays until dismissed so the
 * player can read it). Pure Kotlin, no Android types, tested on the JVM.
 */
enum class CoachStep(val id: String) {
    BUY_FIRST_LINE("buy_first_line"),
    SET_HEADWAY("set_headway"),
    FOLLOW_IN_3D("follow_in_3d"),
    CAMERA_3D_GESTURES("camera_3d_gestures"),
    CHECK_FINANCE("check_finance"),
    ;

    /** 1-based place in the order, for the "1 / 5" indicator. */
    val number: Int get() = ordinal + 1

    companion object {
        val ORDER: List<CoachStep> = entries.toList()
        val COUNT: Int = ORDER.size

        fun fromId(id: String): CoachStep? = entries.firstOrNull { it.id == id }
    }
}

/** What the coach needs to know about the game right now; the screen fills it in. */
data class CoachContext(
    /** A launch map with real lines to buy (not the bundled demo). */
    val isRealMap: Boolean = false,
    val ownedLines: Int = 0,
    val activeTrains: Int = 0,
    val is3DActive: Boolean = false,
    /** 1 on the first game day. */
    val gameDay: Int = 1,
    /** The player opened one of their lines (where the headway is set). */
    val lineOpened: Boolean = false,
    val followingTrain: Boolean = false,
    val financeOpen: Boolean = false,
    /** Decision 2575: a line is for sale that the cash, and what the bank still lends, can pay ([FirstFiveMinCoach.canBuyALine]). */
    val canBuyALine: Boolean = true,
)

object FirstFiveMinCoach {
    /** Whether [step]'s moment has come. */
    fun isEligible(step: CoachStep, context: CoachContext): Boolean = when (step) {
        CoachStep.BUY_FIRST_LINE -> needsFirstLine(context) && context.canBuyALine
        CoachStep.SET_HEADWAY -> context.ownedLines >= 1
        CoachStep.FOLLOW_IN_3D -> context.activeTrains >= 1
        CoachStep.CAMERA_3D_GESTURES -> context.is3DActive
        CoachStep.CHECK_FINANCE -> context.gameDay >= 2 || (needsFirstLine(context) && !context.canBuyALine)
    }

    private fun needsFirstLine(context: CoachContext): Boolean = context.isRealMap && context.ownedLines == 0

    /**
     * Decision 2575: whether the player can do what [CoachStep.BUY_FIRST_LINE] asks. Where no line is
     * in reach, even on credit, the coach points to the finances instead of to a shop with nothing to
     * buy. Unknown ([economy] or the list not read yet) counts as yes.
     */
    fun canBuyALine(economy: WorldEconomySummary?, lines: List<BuyableLineSummary>, maximumLoanCents: Long): Boolean {
        if (economy == null || economy.unlimitedFunds || lines.isEmpty()) return true
        val funds = economy.balanceCents + (maximumLoanCents - economy.loanCents).coerceAtLeast(0L)
        return lines.any { !it.isOwned && (it.isAffordable || it.costCents <= funds) }
    }

    /** Whether the player has already done what [step] asks; the gesture hint never ends this way. */
    fun isNaturallyDone(step: CoachStep, context: CoachContext): Boolean = when (step) {
        CoachStep.BUY_FIRST_LINE -> context.ownedLines >= 1
        CoachStep.SET_HEADWAY -> context.lineOpened
        CoachStep.FOLLOW_IN_3D -> context.followingTrain
        CoachStep.CAMERA_3D_GESTURES -> false
        CoachStep.CHECK_FINANCE -> context.financeOpen
    }

    /** [done] with every step the player has already done added; the same set when nothing is new. */
    fun complete(done: Set<CoachStep>, context: CoachContext): Set<CoachStep> {
        val newly = CoachStep.ORDER.filter { it !in done && isNaturallyDone(it, context) }
        return if (newly.isEmpty()) done else done + newly
    }

    /**
     * The card to show: the first step not yet done whose moment has come; `null` shows nothing.
     * Decision 2559: a step that does not apply now is passed by, not marked done: on a map with no
     * real lines to buy the first one never applies, and held back all the others. It is shown once
     * it does apply, before any later one.
     */
    fun current(done: Set<CoachStep>, context: CoachContext): CoachStep? =
        CoachStep.ORDER.firstOrNull { it !in done && isEligible(it, context) }

    fun dismiss(done: Set<CoachStep>, step: CoachStep): Set<CoachStep> = done + step

    fun isFinished(done: Set<CoachStep>): Boolean = done.containsAll(CoachStep.ORDER)

    /** Comma-separated ids in the coach's order; the empty string for none. */
    fun serialize(done: Set<CoachStep>): String =
        CoachStep.ORDER.filter { it in done }.joinToString(",") { it.id }

    /** Reads [serialize]'s form; blanks, unknown ids and repeats are ignored, `null` is none. */
    fun parse(raw: String?): Set<CoachStep> {
        if (raw.isNullOrBlank()) return emptySet()
        return raw.split(',')
            .mapNotNull { CoachStep.fromId(it.trim().lowercase()) }
            .toSet()
    }
}
