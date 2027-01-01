package io.github.a91453.railwaygame

import java.text.DateFormat
import java.util.Date
import java.util.Locale

enum class BuildCatalogFilter {
    ALL,
    AVAILABLE,
    OWNED,
}

data class BuyableLineSummary(
    val key: String,
    val code: String,
    val defaultName: String,
    val colorRgb: Int,
    val stationCount: Int,
    val trackLengthMetres: Long,
    val costCents: Long,
    val isOwned: Boolean,
    val isAffordable: Boolean,
    val isElevated: Boolean,
    val isLightRail: Boolean,
    val isUnderground: Boolean,
    val initialTrains: Int,
    val carsPerTrain: Int,
    val defaultHeadwayMinutes: Int,
    /** Decision 2518: which of the session's worlds this was read from, as [StationDetail.worldEpoch]; what is pressed on it is for that world. */
    val worldEpoch: Long = 0L,
)

data class LineDispatchState(
    val lineIndex: Int,
    val isOperating: Boolean,
    val canAdjustHeadway: Boolean,
    val targetHeadwayMinutes: Int,
    val minHeadwayMinutes: Int,
    val maxHeadwayMinutes: Int,
    val addTrainCostCents: Long,
    val canAffordAddTrain: Boolean,
    val assignedTrainCount: Int,
)

data class SaveSlotSummary(
    val id: String,
    val name: String,
    val isAutosave: Boolean,
    val savedAtEpochMillis: Long,
    val dayNumber: Int,
    val balanceCents: Long,
    val lineCount: Int,
    val stationCount: Int,
    val trainCount: Int,
    val fileSizeBytes: Long,
    /** Decision 1419: the autosave before the current one, kept to fall back on. */
    val isPreviousAutosave: Boolean = false,
    /** Decision 1419: counts up with every save written; 0 for a save from before it. */
    val writeOrder: Long = 0L,
    /** Decision 2464: the row its game keeps its trains' appearances under; `null` for a game with none. */
    val gameRow: String? = null,
)

enum class FeedbackKind {
    LINE_BUILT,
    LINE_ALREADY_OWNED,
    LINE_INSUFFICIENT_FUNDS,
    LINE_BUILD_FAILED,
    DISPATCH_RESUMED,
    DISPATCH_SUSPENDED,
    DISPATCH_TRAIN_ADDED,
    DISPATCH_TRAIN_REMOVED,
    DISPATCH_HEADWAY_UPDATED,
    DISPATCH_INSUFFICIENT_FUNDS,
    DISPATCH_FAILED,
    /** Decision 2441: a station's shops; the level built is the feedback's number. */
    COMMERCE_BUILT,
    COMMERCE_DEMOLISHED,
    COMMERCE_INSUFFICIENT_FUNDS,
    COMMERCE_MAXED_OUT,
    COMMERCE_NONE,
    COMMERCE_FAILED,
    /** Decision 2515: a station expanded; how many can now wait is the feedback's number, or the people a day it needs. */
    EXPANSION_BUILT,
    EXPANSION_INSUFFICIENT_FUNDS,
    EXPANSION_MAXED_OUT,
    EXPANSION_TOO_QUIET,
    EXPANSION_NOT_FULL,
    EXPANSION_FAILED,
    /** Decision 2527: the money rules, contracts, freight yards and freight lines ([ContractsFreightFeedback] words them). */
    WORLD_RULES_CHANGED,
    WORLD_RULES_FIXED,
    ECONOMY_DEPTH_ON,
    ECONOMY_DEPTH_OFF,
    ECONOMY_DEPTH_NEEDS_MANAGEMENT,
    CONTRACT_ACCEPTED,
    CONTRACT_GIVEN_UP,
    CONTRACT_TURNED_DOWN,
    CONTRACTS_FULL,
    FREIGHT_YARD_BUILT,
    FREIGHT_YARD_REMOVED,
    FREIGHT_YARD_EXPRESS_ON,
    FREIGHT_YARD_EXPRESS_OFF,
    FREIGHT_YARD_SENDS_GOODS,
    FREIGHT_YARD_SENDS_MATERIALS,
    FREIGHT_YARD_INSUFFICIENT_FUNDS,
    LINE_FREIGHT_ON,
    LINE_FREIGHT_OFF,
    LINE_FREIGHT_HAS_TRAINS,
    WORLD_CHANGE_FAILED,
    SAVE_CREATED,
    SAVE_LOADED,
    /** Decision 1419: the save is loaded, its paused lines' file could not be read back with it. */
    SAVE_LOADED_PAUSED_LINES_LOST,
    SAVE_DELETED,
    SAVE_FAILED,
    NEW_GAME_STARTED,
    /** Decision 2479: interactive finance commands via Decision 2475's [EconomyBridge]. */
    FINANCE_FARES_FLAT_UPDATED,
    FINANCE_FARES_DISTANCE_UPDATED,
    FINANCE_DAY_PASS_ENABLED,
    FINANCE_DAY_PASS_DISABLED,
    FINANCE_LOAN_BORROWED,
    FINANCE_LOAN_REPAID,
    FINANCE_TERM_LOAN_SIGNED,
    FINANCE_TERM_LOAN_REPAID,
    FINANCE_QUOTE_STALE,
    FINANCE_INSUFFICIENT_FUNDS,
    FINANCE_LOAN_ALREADY_SETTLED,
    FINANCE_INVALID_AMOUNT,
    FINANCE_NEEDS_MANAGEMENT,
    FINANCE_UNLIMITED_FUNDS,
    FINANCE_ACTION_FAILED,
}

enum class FeedbackTone {
    SUCCESS,
    WARNING,
    ERROR,
}

data class InteractiveActionFeedback(
    val kind: FeedbackKind,
    val tone: FeedbackTone,
    val subject: String = "",
    val amountCents: Long = 0L,
    val numericValue: Int = 0,
    val nonce: Long = 0L,
)

fun filterCatalogLines(
    lines: List<BuyableLineSummary>,
    filter: BuildCatalogFilter,
): List<BuyableLineSummary> = when (filter) {
    BuildCatalogFilter.ALL -> lines
    BuildCatalogFilter.AVAILABLE -> lines.filter { !it.isOwned }
    BuildCatalogFilter.OWNED -> lines.filter { it.isOwned }
}

fun canPurchaseCatalogLine(
    line: BuyableLineSummary,
    balanceCents: Long,
    unlimitedFunds: Boolean,
): Boolean {
    if (line.isOwned) return false
    return unlimitedFunds || balanceCents >= line.costCents
}

fun stepHeadwayMinutes(
    currentMinutes: Int,
    deltaMinutes: Int,
    minMinutes: Int = 2,
    maxMinutes: Int = 60,
): Int {
    val safeMin = minMinutes.coerceAtLeast(2)
    val safeMax = maxMinutes.coerceAtLeast(safeMin)
    val base = if (currentMinutes in safeMin..safeMax) currentMinutes else safeMin
    return (base + deltaMinutes).coerceIn(safeMin, safeMax)
}

fun canAddTrainToLine(dispatch: LineDispatchState): Boolean =
    dispatch.canAffordAddTrain && dispatch.assignedTrainCount < 64

fun canRemoveTrainFromLine(dispatch: LineDispatchState): Boolean =
    dispatch.assignedTrainCount > 0

/**
 * Sorts saved game slots deterministically: autosave pinned first (the one before
 * it right after, decision 1419), then most recently saved manual slots descending,
 * tie-breaking cleanly by slot identifier.
 */
fun sortSaveSlots(slots: List<SaveSlotSummary>): List<SaveSlotSummary> =
    slots.sortedWith(
        compareByDescending<SaveSlotSummary> { it.isAutosave }
            .thenBy { it.isPreviousAutosave }
            .thenByDescending { it.savedAtEpochMillis }
            .thenBy { it.id },
    )

/**
 * Decision 1419: the order a cold start tries the saves in, the one written
 * last first ([SaveSlotSummary.writeOrder], which no clock change reorders).
 * Saves from before the count come after, the autosave first, then by time.
 */
fun coldStartOrder(slots: List<SaveSlotSummary>): List<SaveSlotSummary> =
    slots.sortedWith(
        compareByDescending<SaveSlotSummary> { it.writeOrder }
            .thenByDescending { it.isAutosave && !it.isPreviousAutosave }
            .thenByDescending { it.isAutosave }
            .thenByDescending { it.savedAtEpochMillis }
            .thenBy { it.id },
    )

fun formatTrackLengthKm(metres: Long, locale: Locale = Locale.getDefault()): String {
    val km = metres.coerceAtLeast(0L).toDouble() / 1000.0
    return String.format(locale, "%.1f km", km)
}

fun formatSaveTimestamp(epochMillis: Long, locale: Locale = Locale.getDefault()): String {
    if (epochMillis <= 0L) return "—"
    val formatter = DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT, locale)
    return formatter.format(Date(epochMillis))
}
