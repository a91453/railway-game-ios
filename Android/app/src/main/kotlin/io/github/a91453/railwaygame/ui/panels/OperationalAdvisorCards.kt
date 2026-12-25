package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.os.ConfigurationCompat
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.font.FontFamily
import io.github.a91453.railwaygame.BoardDirection
import io.github.a91453.railwaygame.BoardStatus
import io.github.a91453.railwaygame.DepartureBoardRow
import io.github.a91453.railwaygame.DiagramAnomalyPill
import io.github.a91453.railwaygame.OvertakeAction
import io.github.a91453.railwaygame.OvertakeLoopPriorityReport
import io.github.a91453.railwaygame.StationDepartureBoard
import io.github.a91453.railwaygame.TractionPowerNeutralSectionAdvisor
import io.github.a91453.railwaygame.DiagramAnomalyPillKind
import io.github.a91453.railwaygame.DiagramAnomalySummaryState
import io.github.a91453.railwaygame.FinanceClearingCardState
import io.github.a91453.railwaygame.LineDisruptionAdvisoryState
import io.github.a91453.railwaygame.LineDisruptionCause
import io.github.a91453.railwaygame.LineDisruptionEstimateRow
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.TimetableAnomalySeverity
import io.github.a91453.railwaygame.TurnbackCoverage
import io.github.a91453.railwaygame.AdvisorText
import io.github.a91453.railwaygame.CorridorPricingHealth
import io.github.a91453.railwaygame.HsrAirPricingCardState
import io.github.a91453.railwaygame.StationHolidayOpsCardState
import io.github.a91453.railwaygame.TimetableTurnaroundCardState
import io.github.a91453.railwaygame.TimetableTurnaroundPresenter
import io.github.a91453.railwaygame.TurnaroundStatusCode
import io.github.a91453.railwaygame.formatIntegerCount
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.AlongMetricTile
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.tagInk
import java.util.Locale

/**
 * Decision 1724: the cards of the three operations advisors. They only lay
 * out the states [io.github.a91453.railwaygame.FinanceClearingPresenter],
 * [io.github.a91453.railwaygame.LineDisruptionPresenter] and
 * [io.github.a91453.railwaygame.DiagramAnomalyPresenter] build; rows stack at
 * large font scales and in narrow panels (decision 1406).
 */

@Composable
internal fun AdvisorCardSurface(
    accent: Color,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val c = AlongTheme.colors
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(10.dp),
        color = c.surfaceInset,
        border = BorderStroke(1.dp, accent.copy(alpha = 0.45f)),
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 9.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            content()
        }
    }
}

@Composable
internal fun AdvisorHeading(title: String, trailing: @Composable () -> Unit) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    AlongAdaptiveRow(
        stacked = policy.stackTrailingContent,
        spacing = if (policy.stackTrailingContent) 2.dp else 8.dp,
        leading = { leadingModifier ->
            Text(
                text = title,
                color = c.textPrimary,
                style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                maxLines = policy.titleMaxLines,
                overflow = TextOverflow.Ellipsis,
                modifier = leadingModifier,
            )
        },
        trailing = trailing,
    )
}

@Composable
internal fun AdvisorKeyValue(label: String, value: String, valueColor: Color) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    AlongAdaptiveRow(
        stacked = policy.stackTrailingContent,
        spacing = if (policy.stackTrailingContent) 1.dp else 8.dp,
        leading = { leadingModifier ->
            Text(
                text = label,
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
                maxLines = policy.titleMaxLines,
                overflow = TextOverflow.Ellipsis,
                modifier = leadingModifier,
            )
        },
    ) {
        Text(
            text = value,
            color = valueColor,
            style = AlongTheme.typography.chipLabel,
            maxLines = if (policy.stackTrailingContent) policy.titleMaxLines else 1,
            softWrap = policy.stackTrailingContent,
        )
    }
}

@Composable
internal fun AdvisorCaption(text: String, color: Color = AlongTheme.colors.textTertiary) {
    val policy = rememberPanelLayoutPolicy()
    Text(
        text = text,
        color = color,
        style = AlongTheme.typography.microLabel,
        maxLines = policy.bodyMaxLines + 2,
        overflow = TextOverflow.Ellipsis,
    )
}

/** Decision 1724 (decision 1623's estimate): today's card takings, the clearing fee and each operator's share. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun FinanceClearingCard(state: FinanceClearingCardState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.accentTeal, modifier = modifier) {
        when (state) {
            FinanceClearingCardState.NoFaresYet -> {
                AdvisorHeading(stringResource(R.string.advisor_clearing_heading)) {
                    AlongStatusBadge(text = stringResource(R.string.advisor_clearing_estimate_tag), tone = StatusTone.ON_TIME)
                }
                AdvisorCaption(stringResource(R.string.advisor_clearing_empty))
            }
            is FinanceClearingCardState.Ready -> {
                AdvisorHeading("${stringResource(R.string.advisor_clearing_heading)} · ${state.systemName}") {
                    AlongStatusBadge(text = stringResource(R.string.advisor_clearing_estimate_tag), tone = StatusTone.ON_TIME)
                }
                AdvisorKeyValue(stringResource(R.string.advisor_clearing_gross), state.grossText, c.textPrimary)
                AdvisorKeyValue(state.feeLabel, state.feeText, c.statusOrange)
                AdvisorKeyValue(state.netLabel, state.netText, c.statusGreen)
                AlongMeterBar(
                    fraction = state.netPermille / 1000f,
                    fillColor = c.statusGreen,
                    trackColor = c.statusOrange.copy(alpha = 0.55f),
                    modifier = Modifier.semantics { contentDescription = "${state.netLabel} ${state.netText}" },
                )
                AdvisorCaption(state.splitLabel)
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    state.allocations.forEach { share ->
                        Box(
                            modifier = Modifier
                                .background(c.surfaceChip, RoundedCornerShape(AlongTheme.dimens.cornerChip))
                                .padding(horizontal = 7.dp, vertical = 3.dp),
                        ) {
                            Text(
                                text = "${share.name} ${share.amountText}",
                                color = c.textSecondary,
                                style = AlongTheme.typography.microLabel,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
                AdvisorCaption(state.ruleSummary)
                AdvisorCaption(state.basis)
            }
        }
    }
}

/** Decision 1724: a compact notice above the line list naming the lines out of service; nothing when all run. */
@Composable
fun LineDisruptionOverviewNotice(lineNames: List<String>, modifier: Modifier = Modifier) {
    if (lineNames.isEmpty()) return
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.statusOrange, modifier = modifier.heightIn(min = MIN_TOUCH_TARGET_DP)) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(8.dp).background(c.statusOrange, CircleShape))
            Text(
                text = stringResource(R.string.advisor_disruption_overview_fmt, lineNames.joinToString(" · ")),
                color = c.textPrimary,
                style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.SemiBold),
                maxLines = rememberPanelLayoutPolicy().bodyMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
        }
        AdvisorCaption(stringResource(R.string.advisor_disruption_overview_hint))
    }
}

/** Decision 1724 (decision 1631's estimate): replacement coaches and turnbacks for a line out of service. */
@Composable
fun LineDisruptionBridgeCard(state: LineDisruptionAdvisoryState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.statusOrange, modifier = modifier) {
        AdvisorHeading(stringResource(R.string.advisor_disruption_heading)) {
            AlongStatusBadge(
                text = stringResource(
                    when (state.cause) {
                        LineDisruptionCause.PAUSED -> R.string.advisor_disruption_paused
                        LineDisruptionCause.NOT_RUNNING -> R.string.advisor_disruption_not_running
                    },
                ),
                tone = StatusTone.WARNING,
            )
        }
        if (state.estimates.isEmpty()) {
            AdvisorCaption(stringResource(R.string.advisor_disruption_unavailable))
            return@AdvisorCardSurface
        }
        if (state.title.isNotEmpty()) AdvisorCaption(state.title, c.textSecondary)
        state.estimates.forEach { estimate -> DisruptionEstimate(estimate) }
        if (state.note.isNotEmpty()) AdvisorCaption(state.note)
    }
}

@Composable
private fun DisruptionEstimate(row: LineDisruptionEstimateRow) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val locale = ConfigurationCompat.getLocales(LocalConfiguration.current).get(0) ?: Locale.ROOT
    Text(
        text = row.corridor,
        color = c.textPrimary,
        style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.SemiBold),
        maxLines = policy.titleMaxLines,
        overflow = TextOverflow.Ellipsis,
    )
    val tiles = @Composable { tileModifier: Modifier ->
        AlongMetricTile(
            label = stringResource(R.string.advisor_disruption_buses),
            value = "${formatIntegerCount(row.busesDispatched, locale)} / ${formatIntegerCount(row.busesNeeded, locale)}",
            valueColor = if (row.busShortfall > 0L) c.statusOrange else c.textPrimary,
            modifier = tileModifier,
        )
        AlongMetricTile(
            label = stringResource(R.string.advisor_disruption_headway),
            value = row.busHeadwayMinutes?.let { stringResource(R.string.line_headway_mins_fmt, it.toInt()) } ?: "—",
            modifier = tileModifier,
        )
    }
    if (policy.metricColumns <= 1) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) { tiles(Modifier.fillMaxWidth()) }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) { tiles(Modifier.weight(1f)) }
    }
    AdvisorKeyValue(
        stringResource(R.string.advisor_disruption_stranded),
        formatIntegerCount(row.strandedPax, locale),
        if (row.strandedPax > 0L) c.statusOrange else c.textPrimary,
    )
    val (turnbackLabel, turnbackTone) = when (row.turnback) {
        TurnbackCoverage.BOTH_ENDS -> stringResource(R.string.advisor_disruption_turnback_both) to StatusTone.ON_TIME
        TurnbackCoverage.ONE_END -> stringResource(R.string.advisor_disruption_turnback_one) to StatusTone.WARNING
        TurnbackCoverage.NONE -> stringResource(R.string.advisor_disruption_turnback_none) to StatusTone.DELAY
    }
    AlongStatusBadge(text = turnbackLabel, tone = turnbackTone)
    AdvisorCaption(row.fleetText, c.textSecondary)
    AdvisorCaption(row.guidanceText, c.textSecondary)
    AdvisorCaption(row.turnbackText)
    AdvisorCaption(row.settlementText)
}

@Composable
private fun severityColor(severity: TimetableAnomalySeverity): Color {
    val c = AlongTheme.colors
    return when (severity) {
        TimetableAnomalySeverity.NORMAL -> c.statusGreen
        TimetableAnomalySeverity.ADVISORY -> c.accentAmberText
        TimetableAnomalySeverity.WARNING -> c.statusOrange
        TimetableAnomalySeverity.CRITICAL -> c.statusRed
    }
}

@Composable
private fun pillLabel(kind: DiagramAnomalyPillKind): String = stringResource(
    when (kind) {
        DiagramAnomalyPillKind.BUNCHING -> R.string.advisor_diagram_pill_bunching
        DiagramAnomalyPillKind.HEADWAY_GAP -> R.string.advisor_diagram_pill_gap
        DiagramAnomalyPillKind.TURNAROUND -> R.string.advisor_diagram_pill_turnaround
        DiagramAnomalyPillKind.STALL -> R.string.advisor_diagram_pill_stall
        DiagramAnomalyPillKind.TRANSFER -> R.string.advisor_diagram_pill_transfer
    },
)

@Composable
private fun AnomalyPill(pill: DiagramAnomalyPill) {
    val c = AlongTheme.colors
    val color = severityColor(pill.severity)
    val shape = RoundedCornerShape(999.dp)
    Row(
        modifier = Modifier
            .background(color.copy(alpha = 0.14f), shape)
            .border(1.dp, color.copy(alpha = 0.5f), shape)
            .padding(horizontal = 8.dp, vertical = 3.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(6.dp).background(color, CircleShape))
        Text(
            text = "${pillLabel(pill.kind)} · ${pill.count}",
            color = remember(color, c) { c.tagInk(color, alpha = 0.14f) },
            style = AlongTheme.typography.chipLabel,
            maxLines = 1,
            softWrap = false,
        )
    }
}

/** Decision 1724 (decision 1620's diagnostics): above the train diagram, a healthy badge or severity pills. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun DiagramAnomalyBanner(state: DiagramAnomalySummaryState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    when (state.status) {
        DiagramAnomalySummaryState.Status.NO_SERVICE -> {
            Text(
                text = stringResource(R.string.advisor_diagram_no_service),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
                modifier = modifier,
            )
        }
        DiagramAnomalySummaryState.Status.HEALTHY -> {
            Row(
                modifier = modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                AlongStatusBadge(text = state.badge, tone = StatusTone.ON_TIME)
                Text(
                    text = pluralStringResource(R.plurals.advisor_diagram_healthy_fmt, state.trainsChecked, state.trainsChecked),
                    color = c.textSecondary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = rememberPanelLayoutPolicy().bodyMaxLines,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        DiagramAnomalySummaryState.Status.ANOMALIES -> {
            val accent = severityColor(state.severity)
            AdvisorCardSurface(accent = accent, modifier = modifier) {
                AdvisorHeading(state.title) {
                    Text(
                        text = pluralStringResource(R.plurals.advisor_diagram_anomalies_fmt, state.anomalyCount, state.anomalyCount),
                        color = accent,
                        style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                        maxLines = 1,
                        softWrap = false,
                    )
                }
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    state.pills.forEach { AnomalyPill(it) }
                }
                state.lines.forEach { line ->
                    Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                        Text(
                            text = line.title,
                            color = severityColor(line.severity),
                            style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.SemiBold),
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                        AdvisorCaption(line.detail, c.textSecondary)
                    }
                }
            }
        }
    }
}

// MARK: - Decision 1727

/** Decision 1727 (iOS decision 1628): the station's LED departure board, down and up. */
@Composable
fun StationLedDepartureBoardCard(
    board: StationDepartureBoard,
    stationKey: Int,
    showClock: Boolean,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    var direction by rememberSaveable(stationKey) { mutableStateOf(board.initialDirection) }
    AdvisorCardSurface(accent = c.accentAmberText, modifier = modifier) {
        AdvisorHeading(board.title) {
            AlongStatusBadge(text = stringResource(R.string.board_led_live_tag), tone = StatusTone.ON_TIME)
        }
        val label = stringResource(R.string.board_led_direction_label)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            BoardDirectionChip(board.down, label, direction == BoardDirection.WESTBOUND, Modifier.weight(1f)) {
                direction = BoardDirection.WESTBOUND
            }
            BoardDirectionChip(board.up, label, direction == BoardDirection.EASTBOUND, Modifier.weight(1f)) {
                direction = BoardDirection.EASTBOUND
            }
        }
        val rows = board.rows(direction)
        if (rows.isEmpty()) {
            AdvisorCaption(board.empty)
        } else {
            rows.forEach { LedBoardRow(it, showClock) }
        }
        if (!showClock) AdvisorCaption(stringResource(R.string.board_led_relative_note))
    }
}

@Composable
private fun BoardDirectionChip(text: String, label: String, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(AlongTheme.dimens.cornerChip)
    Box(
        modifier = modifier
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .background(if (selected) c.accentAmber.copy(alpha = 0.2f) else c.surfaceChip, shape)
            .border(1.dp, if (selected) c.accentAmberText else c.divider, shape)
            .clickable(role = Role.Tab, onClick = onClick)
            .semantics {
                this.selected = selected
                contentDescription = "$label $text"
            }
            .padding(horizontal = 8.dp, vertical = 4.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = text,
            color = if (selected) c.textPrimary else c.textSecondary,
            style = AlongTheme.typography.chipLabel.copy(fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun boardStatusColor(status: BoardStatus): Color {
    val c = AlongTheme.colors
    return when (status) {
        BoardStatus.OnTime -> c.statusGreen
        BoardStatus.Departing -> c.accentAmberText
        BoardStatus.Departed -> c.textTertiary
        is BoardStatus.Delayed -> if (status.minutes >= 5) c.statusRed else c.statusOrange
    }
}

@Composable
private fun LedBoardRow(row: DepartureBoardRow, showClock: Boolean) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val countdown = if (row.secondsUntil < 60L) {
        stringResource(R.string.board_led_countdown_now)
    } else {
        stringResource(R.string.board_led_countdown_fmt, ((row.secondsUntil + 59L) / 60L).coerceAtMost(999L).toInt())
    }
    val led = AlongTheme.typography.chipLabel.copy(fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold)
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(8.dp),
        color = c.surfaceChip,
        border = BorderStroke(1.dp, c.divider),
    ) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            spacing = if (policy.stackTrailingContent) 2.dp else 8.dp,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp),
            leading = { leadingModifier ->
                Row(
                    modifier = leadingModifier,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = if (showClock) row.departureHHMM else countdown,
                        color = c.accentAmberText,
                        style = led,
                        maxLines = 1,
                        softWrap = false,
                        modifier = Modifier.width(56.dp),
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                        Text(
                            text = "${row.service} ${row.numberText}",
                            color = c.accentAmberText,
                            style = led,
                            maxLines = policy.titleMaxLines,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = row.destination,
                            color = c.textPrimary,
                            style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.SemiBold),
                            maxLines = policy.titleMaxLines,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            },
        ) {
            Column(horizontalAlignment = if (policy.stackTrailingContent) Alignment.Start else Alignment.End) {
                Text(
                    text = row.statusText,
                    color = boardStatusColor(row.status),
                    style = AlongTheme.typography.chipLabel,
                    maxLines = 1,
                    softWrap = false,
                )
                Text(
                    text = if (showClock) "${row.platform} · $countdown" else row.platform,
                    color = if (row.platformKnown) c.textSecondary else c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = policy.titleMaxLines,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** Decision 1727 (iOS decision 1632): beneath the train diagram, the next overtake and what the slower train should do. */
@Composable
fun OvertakeLoopPriorityCard(report: OvertakeLoopPriorityReport, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val (badge, tone, accent) = when (report.decision.selectedAction) {
        OvertakeAction.ESCAPE_TO_NEXT_REFUGE ->
            Triple(stringResource(R.string.overtake_badge_escape), StatusTone.ON_TIME, c.statusGreen)
        OvertakeAction.PASS_THROUGH_REFUGE, OvertakeAction.TIMED_TRANSFER_REFUGE, OvertakeAction.SKIP_TO_NEXT_LONG_SIDING ->
            Triple(stringResource(R.string.overtake_badge_refuge), StatusTone.WARNING, c.accentAmberText)
        OvertakeAction.HOLD_AT_UPSTREAM_STATION, OvertakeAction.REJECT_INPUT ->
            Triple(stringResource(R.string.overtake_badge_hold), StatusTone.DELAY, c.statusOrange)
    }
    AdvisorCardSurface(accent = accent, modifier = modifier) {
        AdvisorHeading(report.title) { AlongStatusBadge(text = badge, tone = tone) }
        AdvisorCaption(report.corridor, c.textSecondary)
        Text(
            text = report.trains,
            color = c.textPrimary,
            style = AlongTheme.typography.microLabel,
            maxLines = rememberPanelLayoutPolicy().bodyMaxLines,
            overflow = TextOverflow.Ellipsis,
        )
        Text(
            text = report.recommendation,
            color = accent,
            style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
            maxLines = rememberPanelLayoutPolicy().titleMaxLines,
            overflow = TextOverflow.Ellipsis,
        )
        AdvisorCaption(report.timing, c.textSecondary)
        report.transfer?.let { AdvisorCaption(it) }
        AdvisorCaption(report.clearance)
        report.warning?.let { AdvisorCaption(it, c.statusOrange) }
        if (report.layoutAssumed) AdvisorCaption(stringResource(R.string.overtake_layout_assumed))
    }
}

/** Decision 1727 (iOS decision 1633): the fleet's supply systems and the region's power boundaries. */
@Composable
fun TractionPowerSummaryCard(
    report: TractionPowerNeutralSectionAdvisor.Report,
    title: String,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.accentTeal, modifier = modifier) {
        AdvisorHeading(title) {
            AlongStatusBadge(text = stringResource(R.string.traction_estimate_tag), tone = StatusTone.ON_TIME)
        }
        AdvisorCaption(report.heading, c.textSecondary)
        report.supplies.forEach { supply ->
            AdvisorKeyValue(
                supply.label,
                pluralStringResource(R.plurals.traction_fleet_count_fmt, supply.count, supply.count),
                if (supply.system == null) c.textTertiary else c.textPrimary,
            )
        }
        if (report.crossings.isNotEmpty()) {
            Text(
                text = stringResource(R.string.traction_crossings_heading),
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.SemiBold),
            )
        }
        report.crossings.forEach { crossing ->
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                AdvisorHeading(crossing.title) {
                    crossing.minimumEntryKmh?.let {
                        AlongStatusBadge(text = stringResource(R.string.traction_min_entry_fmt, it), tone = StatusTone.ON_TIME)
                    }
                }
                AdvisorCaption(crossing.supply, c.textSecondary)
                crossing.detail?.let { AdvisorCaption(it) }
                crossing.warning?.let { AdvisorCaption(it, c.statusOrange) }
            }
        }
        AdvisorCaption(report.caption)
    }
}

/** Decision 1729 (iOS decision 1616): the longest line's fare against what riders will pay, and its share against flights. */
@Composable
fun HsrAirPricingCard(state: HsrAirPricingCardState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val insight = state.insight
    val (badge, tone, accent) = when (insight.health.level) {
        CorridorPricingHealth.Level.PREMIUM_ROOM ->
            Triple(stringResource(R.string.hsr_air_badge_room), StatusTone.ON_TIME, c.statusGreen)
        CorridorPricingHealth.Level.WITHIN_CEILING ->
            Triple(stringResource(R.string.hsr_air_badge_within), StatusTone.ON_TIME, c.accentTeal)
        CorridorPricingHealth.Level.OVER_CEILING ->
            Triple(stringResource(R.string.hsr_air_badge_over), StatusTone.DELAY, c.statusOrange)
    }
    AdvisorCardSurface(accent = accent, modifier = modifier) {
        AdvisorHeading(stringResource(R.string.hsr_air_heading)) {
            AlongStatusBadge(text = badge, tone = tone)
        }
        AdvisorCaption(insight.corridorText, c.textSecondary)
        val railPercent = (insight.railShareBps + 50) / 100
        val rivalPercent = (insight.rivalShareBps + 50) / 100
        val rivalLabel = stringResource(if (insight.comparesWithFlights) R.string.hsr_air_air_share else R.string.hsr_air_parallel_share)
        val railLabel = stringResource(R.string.hsr_air_rail_share)
        AdvisorKeyValue(railLabel, "$railPercent%", c.accentTeal)
        AdvisorKeyValue(rivalLabel, "$rivalPercent%", c.textSecondary)
        AlongMeterBar(
            fraction = (insight.railShareBps / 10_000f).coerceIn(0f, 1f),
            fillColor = c.accentTeal,
            trackColor = c.textTertiary.copy(alpha = 0.35f),
            modifier = Modifier.semantics { contentDescription = "$railLabel $railPercent%, $rivalLabel $rivalPercent%" },
        )
        AdvisorKeyValue(stringResource(R.string.hsr_air_fare_now), AdvisorText.moneyText(insight.health.fareProposedCents), c.textPrimary)
        AdvisorKeyValue(stringResource(R.string.hsr_air_fare_ceiling), AdvisorText.moneyText(insight.health.fareCeilingCents), accent)
        AdvisorCaption(insight.healthText, c.textSecondary)
        AdvisorCaption(insight.delayText, if (insight.isPunctual) c.textTertiary else c.statusOrange)
        insight.airText?.let { AdvisorCaption(it) }
        if (state.partialNetwork) AdvisorCaption(stringResource(R.string.hsr_air_partial_note))
        AdvisorCaption(stringResource(R.string.hsr_air_estimate_note))
    }
}

/** Decision 1729 (iOS decision 1621): whether the line's trains have time to turn back at its last stop. */
@Composable
fun TimetableTurnaroundCard(state: TimetableTurnaroundCardState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val summary = state.summary
    val (tone, accent) = when (summary.decision.statusCode) {
        TurnaroundStatusCode.ON_TIME -> StatusTone.ON_TIME to c.statusGreen
        TurnaroundStatusCode.RECOVERED -> StatusTone.WARNING to c.accentAmberText
        TurnaroundStatusCode.DELAYED_OUTBOUND -> StatusTone.DELAY to c.statusOrange
        TurnaroundStatusCode.RESERVE_SUBSTITUTED, TurnaroundStatusCode.RETURN_RUN_CANCELLED, TurnaroundStatusCode.REJECTED ->
            StatusTone.DELAY to c.statusRed
    }
    AdvisorCardSurface(accent = accent, modifier = modifier) {
        AdvisorHeading(summary.title) {
            AlongStatusBadge(text = summary.statusText, tone = tone)
        }
        Text(
            text = summary.conclusion,
            color = accent,
            style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
            maxLines = rememberPanelLayoutPolicy().titleMaxLines,
            overflow = TextOverflow.Ellipsis,
        )
        AdvisorCaption(summary.windowText, c.textSecondary)
        AdvisorCaption(summary.minimumText, c.textSecondary)
        AdvisorCaption(summary.clearanceText)
        AdvisorCaption(summary.parallelText)
        AdvisorCaption(summary.relayText)
        if (state.carsAssumed) {
            AdvisorCaption(pluralStringResource(R.plurals.turnaround_cars_assumed_fmt, TimetableTurnaroundPresenter.USUAL_CARS, TimetableTurnaroundPresenter.USUAL_CARS))
        }
        if (state.platformAssumed) AdvisorCaption(stringResource(R.string.turnaround_platform_assumed))
        AdvisorCaption(stringResource(R.string.turnaround_estimate_note))
    }
}

/** Decision 1729 (iOS decision 1622): today's holiday or weekend, or the next holiday, for the station's busiest line. */
@Composable
fun StationHolidayOpsCard(state: StationHolidayOpsCardState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val accent = if (state.daysAhead == 0L) c.accentAmberText else c.accentTeal
    AdvisorCardSurface(accent = accent, modifier = modifier) {
        AdvisorHeading(stringResource(R.string.holiday_ops_heading)) {
            AlongStatusBadge(
                text = stringResource(R.string.holiday_ops_forecast_tag),
                tone = if (state.daysAhead == 0L) StatusTone.WARNING else StatusTone.ON_TIME,
            )
        }
        Text(
            text = state.advisory.title,
            color = accent,
            style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
            maxLines = rememberPanelLayoutPolicy().titleMaxLines,
            overflow = TextOverflow.Ellipsis,
        )
        AdvisorCaption(state.advisory.service, c.textSecondary)
        AdvisorCaption(state.advisory.operations, c.textSecondary)
        AdvisorCaption(stringResource(R.string.holiday_ops_assumed_note))
    }
}
