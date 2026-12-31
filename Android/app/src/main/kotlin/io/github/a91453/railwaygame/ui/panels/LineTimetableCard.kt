package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.GameCoreNative
import io.github.a91453.railwaygame.JsonValue
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.MiniJson
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.AlongTouchTargetBox
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.util.Locale

/*
 * Decision 1870: a line's headway in each period of the day, under decision
 * 1862's timetable card. Three parts, only the last of which draws:
 * - what GameCore says (LineHeadwayPlan) and the GameCore thread's side of
 *   asking and changing it (LineHeadwayDesk);
 * - what the player has tapped and GameCore has not answered yet
 *   (HeadwayEditState, HeadwayEditor), pure functions;
 * - the card.
 */

// ---- What GameCore says

/** A period of the service day: GameCore's `ServiceLevel`, by its name there. */
enum class HeadwayPeriod(val key: String) {
    PEAK("peak"),
    OFF_PEAK("offPeak"),
    LOW("low"),
}

/** Minutes of the day, `end` past 1,440 for hours that run over midnight. */
data class HeadwayHours(val startMinute: Int, val endMinute: Int)

data class HeadwayPeriodPlan(
    val period: HeadwayPeriod,
    /** Empty when the line is shut in the whole period. */
    val hours: List<HeadwayHours>,
    /** The headway the player set; `null` while it is automatic. */
    val targetMinutes: Int?,
    /** The headway the line keeps; `null` with no trains then, or a real timetable. */
    val headwayMinutes: Int?,
    val trainsNeeded: Int?,
    /** Runs that set off today; only on a line with a real timetable. */
    val runsToday: Int?,
)

data class LineHeadwayPlan(
    val lineId: Long,
    val lineIndex: Int,
    val isRealTimetable: Boolean,
    val isPaused: Boolean,
    val currentPeriod: HeadwayPeriod?,
    val minMinutes: Int,
    val maxMinutes: Int,
    val assignedTrains: Int,
    /** One for each [HeadwayPeriod], in its order. */
    val periods: List<HeadwayPeriodPlan>,
    /** Decision 2518: which of the session's worlds this was read from, as [StationDetail.worldEpoch]; what is pressed on it is for that world. */
    val worldEpoch: Long = 0L,
) {
    val canEdit: Boolean get() = !isRealTimetable && !isPaused
    operator fun get(period: HeadwayPeriod): HeadwayPeriodPlan = periods[period.ordinal]
}

/** Reads `rg_world_line_timetable_json` (schema 1); `null` for anything else. */
object LineHeadwayJson {
    private const val SCHEMA = 1L

    fun plan(bytes: ByteArray?): LineHeadwayPlan? {
        val root = MiniJson.parseObject(bytes)?.takeIf { it.long("schema") == SCHEMA } ?: return null
        val rows = root.objects("periods")?.map { period(it) ?: return null } ?: return null
        if (rows.map { it.period } != HeadwayPeriod.entries) return null
        val min = root.int("minHeadwayMinutes") ?: return null
        val max = root.int("maxHeadwayMinutes") ?: return null
        if (min < 1 || max < min) return null
        return LineHeadwayPlan(
            lineId = root.long("lineId") ?: return null,
            lineIndex = root.int("lineIndex") ?: return null,
            isRealTimetable = root.bool("hasFixedTimetable") ?: return null,
            isPaused = root.bool("isPaused") ?: return null,
            currentPeriod = root.string("currentLevel")?.let(::periodOf),
            minMinutes = min,
            maxMinutes = max,
            assignedTrains = root.int("assignedTrains") ?: return null,
            periods = rows,
        )
    }

    private fun periodOf(key: String): HeadwayPeriod? = HeadwayPeriod.entries.firstOrNull { it.key == key }

    private fun period(row: JsonValue.Object): HeadwayPeriodPlan? = HeadwayPeriodPlan(
        period = row.string("level")?.let(::periodOf) ?: return null,
        hours = row.objects("hours")?.map {
            HeadwayHours(it.int("startMinute") ?: return null, it.int("endMinute") ?: return null)
        } ?: return null,
        targetMinutes = row.int("targetHeadwayMinutes"),
        headwayMinutes = row.int("headwayMinutes"),
        trainsNeeded = row.int("trainsNeeded"),
        runsToday = row.int("runsToday"),
    )
}

/** One tap on the card: a headway for one period, [GameCoreNative.HEADWAY_AUTOMATIC] for none. */
data class LineHeadwayChange(
    /** Counts up, so an answer names the taps it covers ([LineHeadwaySnapshot.answered]). */
    val request: Long,
    val lineId: Long,
    val lineIndex: Int,
    val period: HeadwayPeriod,
    val minutes: Int,
    /** [LineHeadwayPlan.worldEpoch] of the card tapped. */
    val worldEpoch: Long = 0L,
)

data class LineHeadwaySnapshot(
    /** The selected line's; `null` with none selected. */
    val plan: LineHeadwayPlan? = null,
    /** The last [LineHeadwayChange.request] GameCore answered, and whether it said no. */
    val answered: Long = 0L,
    val refused: Boolean = false,
)

/**
 * The GameCore thread's side of the card: [refresh] and [apply] are called
 * on that thread only, with the world it has open; the screen reads
 * [snapshot].
 */
class LineHeadwayDesk(
    // Lambdas, not references: a reference would load the library as the desk is made, on whatever thread that is.
    private val read: (world: Long, lineIndex: Int) -> ByteArray? = { world, lineIndex ->
        GameCoreNative.lineTimetableJson(world, lineIndex)
    },
    private val write: (world: Long, lineIndex: Int, peak: Int, offPeak: Int, low: Int) -> Int = { world, lineIndex, peak, offPeak, low ->
        GameCoreNative.lineSetPeriodHeadways(world, lineIndex, peak, offPeak, low)
    },
    /** Decision 2518: which of the session's worlds is open, for [LineHeadwayPlan.worldEpoch]. */
    private val worldEpoch: () -> Long = { 0L },
) {
    private val _snapshot = MutableStateFlow(LineHeadwaySnapshot())
    val snapshot: StateFlow<LineHeadwaySnapshot> = _snapshot

    fun refresh(world: Long, lineIndex: Int?) {
        _snapshot.value = _snapshot.value.copy(plan = lineIndex?.let { plan(world, it) })
    }

    private fun plan(world: Long, lineIndex: Int): LineHeadwayPlan? =
        LineHeadwayJson.plan(read(world, lineIndex))?.copy(worldEpoch = worldEpoch())

    /** Whether the world took [change]. Another line under that index (another world was opened) is left alone. */
    fun apply(world: Long, change: LineHeadwayChange): Boolean {
        fun minutesFor(period: HeadwayPeriod) = if (change.period == period) change.minutes else GameCoreNative.HEADWAY_KEEP
        val isSameLine = plan(world, change.lineIndex)?.lineId == change.lineId
        val taken = isSameLine && write(
            world,
            change.lineIndex,
            minutesFor(HeadwayPeriod.PEAK),
            minutesFor(HeadwayPeriod.OFF_PEAK),
            minutesFor(HeadwayPeriod.LOW),
        ) == GameCoreNative.STATUS_OK
        val plan = if (isSameLine) plan(world, change.lineIndex) else _snapshot.value.plan
        _snapshot.value = LineHeadwaySnapshot(plan, answered = change.request, refused = !taken)
        return taken
    }
}

/** What the card reads and how it sends a tap to the GameCore thread. */
class LineHeadwayEditing(
    val snapshot: StateFlow<LineHeadwaySnapshot>,
    val submit: (LineHeadwayChange) -> Unit,
)

/** `null` (nothing provides it) leaves the card out: no control that does nothing is ever drawn. */
val LocalLineHeadwayEditing = staticCompositionLocalOf<LineHeadwayEditing?> { null }

// ---- What the player has tapped

/** A tap GameCore has not answered yet. */
data class PendingHeadway(val request: Long, val minutes: Int)

data class HeadwayEditState(
    val pending: Map<HeadwayPeriod, PendingHeadway> = emptyMap(),
    val lastRequest: Long = 0L,
    val refused: Boolean = false,
)

object HeadwayEditor {
    /** Where a period with no trains starts from when the player first sets a headway. */
    const val FIRST_MINUTES = 10

    /** [state] once [snapshot] is known: answered taps give way to what GameCore says. */
    fun settle(state: HeadwayEditState, snapshot: LineHeadwaySnapshot): HeadwayEditState {
        val waiting = state.pending.filterValues { it.request > snapshot.answered }
        if (waiting.size == state.pending.size) return state
        return state.copy(pending = waiting, refused = snapshot.refused)
    }

    /** The headway set for [period], as the card shows it: the player's last tap, else GameCore's; `null` for automatic. */
    fun target(plan: LineHeadwayPlan, state: HeadwayEditState, period: HeadwayPeriod): Int? {
        val tapped = state.pending[period] ?: return plan[period].targetMinutes
        return tapped.minutes.takeIf { it != GameCoreNative.HEADWAY_AUTOMATIC }
    }

    /**
     * The headway a tap on − ([delta] < 0) or + goes to, `null` when it goes
     * nowhere. An automatic period steps from the headway it keeps; one set
     * past the limits elsewhere comes back inside them.
     */
    fun stepped(plan: LineHeadwayPlan, state: HeadwayEditState, period: HeadwayPeriod, delta: Int): Int? {
        if (!plan.canEdit || delta == 0) return null
        val from = target(plan, state, period) ?: plan[period].headwayMinutes
            ?: return FIRST_MINUTES.coerceIn(plan.minMinutes, plan.maxMinutes)
        val to = (from + delta).coerceIn(plan.minMinutes, plan.maxMinutes)
        return to.takeIf { if (delta < 0) it < from else it > from }
    }

    fun canReset(plan: LineHeadwayPlan, state: HeadwayEditState, period: HeadwayPeriod): Boolean =
        plan.canEdit && target(plan, state, period) != null

    /** Sends [minutes] for [period]: the state while it waits, and the change to submit. */
    fun request(
        plan: LineHeadwayPlan,
        state: HeadwayEditState,
        snapshot: LineHeadwaySnapshot,
        period: HeadwayPeriod,
        minutes: Int,
    ): Pair<HeadwayEditState, LineHeadwayChange> {
        // Past every answer so far, also those to an earlier card's taps.
        val request = maxOf(state.lastRequest, snapshot.answered) + 1L
        return HeadwayEditState(state.pending + (period to PendingHeadway(request, minutes)), request) to
            LineHeadwayChange(request, plan.lineId, plan.lineIndex, period, minutes, plan.worldEpoch)
    }
}

/** `07:00–10:00 · 16:00–20:00`; hours that end at midnight end at 24:00. */
internal fun headwayHoursText(hours: List<HeadwayHours>): String = hours.joinToString(" · ") { stretch ->
    fun clock(minute: Int) = String.format(Locale.ROOT, "%02d:%02d", minute / 60, minute % 60)
    val end = if (stretch.endMinute > MINUTES_PER_DAY) stretch.endMinute - MINUTES_PER_DAY else stretch.endMinute
    "${clock(stretch.startMinute)}–${clock(end)}"
}

private const val MINUTES_PER_DAY = 1_440

// ---- The card

/** [line]'s headway period by period; nothing where the game does not provide [LocalLineHeadwayEditing]. */
@Composable
internal fun LineHeadwayEditorLeaf(line: LineSummary) {
    val editing = LocalLineHeadwayEditing.current ?: return
    val snapshot by editing.snapshot.collectAsStateWithLifecycle()
    // The snapshot trails the selection by a moment.
    val plan = snapshot.plan?.takeIf { it.lineIndex == line.index && it.lineId == line.id } ?: return
    // Decision 2518: a tap another world left undone is not waited for on the line of that number there.
    var held by remember(line.id, plan.worldEpoch) { mutableStateOf(HeadwayEditState()) }
    val state = HeadwayEditor.settle(held, snapshot)
    LineHeadwayEditorCard(plan = plan, state = state) { period, minutes ->
        val (next, change) = HeadwayEditor.request(plan, HeadwayEditor.settle(held, snapshot), snapshot, period, minutes)
        held = next
        editing.submit(change)
    }
}

@Composable
private fun LineHeadwayEditorCard(
    plan: LineHeadwayPlan,
    state: HeadwayEditState,
    onSet: (HeadwayPeriod, Int) -> Unit,
) {
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.divider) {
        Text(
            text = stringResource(if (plan.isRealTimetable) R.string.timetable_edit_runs_heading else R.string.timetable_edit_heading),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.semantics { heading() },
        )
        if (plan.isPaused) HeadwayCaption(stringResource(R.string.timetable_edit_paused), c.statusOrange)
        for (row in plan.periods) HeadwayPeriodRow(plan = plan, row = row, state = state, onSet = onSet)
        if (state.refused) HeadwayCaption(stringResource(R.string.timetable_edit_refused), c.statusRed, announced = true)
        if (plan.canEdit) HeadwayCaption(stringResource(R.string.timetable_edit_hint), c.textTertiary)
    }
}

@Composable
private fun HeadwayPeriodRow(
    plan: LineHeadwayPlan,
    row: HeadwayPeriodPlan,
    state: HeadwayEditState,
    onSet: (HeadwayPeriod, Int) -> Unit,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val name = stringResource(
        when (row.period) {
            HeadwayPeriod.PEAK -> R.string.line_timetable_peak
            HeadwayPeriod.OFF_PEAK -> R.string.line_timetable_off_peak
            HeadwayPeriod.LOW -> R.string.line_timetable_low
        },
    )
    val target = HeadwayEditor.target(plan, state, row.period)
    val isWaiting = row.period in state.pending
    val value = when {
        plan.isRealTimetable -> stringResource(R.string.timetable_edit_runs_fmt, row.runsToday ?: 0)
        target != null -> stringResource(R.string.dispatch_headway_value_fmt, target)
        isWaiting -> stringResource(R.string.timetable_edit_automatic)
        row.headwayMinutes != null -> stringResource(R.string.timetable_edit_automatic_fmt, row.headwayMinutes)
        else -> stringResource(R.string.timetable_edit_none)
    }
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent || policy.isLargeFont,
            leading = { leadingModifier ->
                Column(modifier = leadingModifier.semantics(mergeDescendants = true) {}) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(text = name, color = c.textPrimary, style = AlongTheme.typography.chipLabel)
                        if (plan.currentPeriod == row.period) {
                            AlongStatusBadge(text = stringResource(R.string.line_timetable_now), tone = StatusTone.ON_TIME)
                        }
                    }
                    HeadwayCaption(
                        if (row.hours.isEmpty()) stringResource(R.string.line_timetable_closed) else headwayHoursText(row.hours),
                        c.textTertiary,
                    )
                }
            },
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                if (plan.canEdit) {
                    val shorter = HeadwayEditor.stepped(plan, state, row.period, delta = -1)
                    HeadwayStepButton("−", stringResource(R.string.timetable_edit_shorter_a11y_fmt, name), shorter != null) {
                        shorter?.let { onSet(row.period, it) }
                    }
                }
                Text(
                    text = value,
                    color = if (target != null) c.accentTeal else c.textSecondary,
                    style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                    modifier = Modifier.weight(1f, fill = false).semantics { liveRegion = LiveRegionMode.Polite },
                )
                if (plan.canEdit) {
                    val longer = HeadwayEditor.stepped(plan, state, row.period, delta = +1)
                    HeadwayStepButton("+", stringResource(R.string.timetable_edit_longer_a11y_fmt, name), longer != null) {
                        longer?.let { onSet(row.period, it) }
                    }
                }
            }
        }
        // What GameCore makes of the headway, once it has answered.
        if (!isWaiting && !plan.isRealTimetable && !plan.isPaused) {
            if (target != null && row.headwayMinutes != null && row.headwayMinutes > target) {
                HeadwayCaption(stringResource(R.string.timetable_edit_limit_fmt, row.headwayMinutes), c.statusOrange)
            }
            if (row.trainsNeeded != null && row.trainsNeeded > plan.assignedTrains) {
                HeadwayCaption(
                    pluralStringResource(R.plurals.timetable_edit_trains_fmt, row.trainsNeeded, row.trainsNeeded, plan.assignedTrains),
                    c.statusOrange,
                )
            }
        }
        if (HeadwayEditor.canReset(plan, state, row.period)) {
            val resetLabel = stringResource(R.string.timetable_edit_reset_a11y_fmt, name)
            AlongTouchTargetBox(
                onClick = { onSet(row.period, GameCoreNative.HEADWAY_AUTOMATIC) },
                modifier = Modifier.semantics { contentDescription = resetLabel },
            ) {
                Text(
                    text = stringResource(R.string.timetable_edit_reset),
                    color = c.accentTeal,
                    style = AlongTheme.typography.chipLabel,
                    modifier = Modifier.clearAndSetSemantics {},
                )
            }
        }
    }
}

@Composable
private fun HeadwayCaption(text: String, color: Color, announced: Boolean = false) {
    Text(
        text = text,
        color = color,
        style = AlongTheme.typography.microLabel,
        modifier = if (announced) Modifier.semantics { liveRegion = LiveRegionMode.Polite } else Modifier,
    )
}

/** A 34 dp face in a 48 dp target (decision 1406), as the dispatch card's. */
@Composable
private fun HeadwayStepButton(label: String, description: String, enabled: Boolean, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(7.dp)
    AlongTouchTargetBox(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.semantics { contentDescription = description },
    ) {
        Box(
            modifier = Modifier
                .size(34.dp)
                .clip(shape)
                .background(if (enabled) c.surfaceCard else c.surfaceChip, shape)
                .border(1.dp, if (enabled) c.borderStrong else c.divider, shape),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = label,
                color = if (enabled) c.textPrimary else c.textTertiary,
                style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                modifier = Modifier.clearAndSetSemantics {},
            )
        }
    }
}
