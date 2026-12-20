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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.os.ConfigurationCompat
import io.github.a91453.railwaygame.DiagramAnomalyPill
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
import io.github.a91453.railwaygame.formatIntegerCount
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.AlongMetricTile
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import java.util.Locale

/**
 * Decision 1724: the cards of the three operations advisors. They only lay
 * out the states [io.github.a91453.railwaygame.FinanceClearingPresenter],
 * [io.github.a91453.railwaygame.LineDisruptionPresenter] and
 * [io.github.a91453.railwaygame.DiagramAnomalyPresenter] build; rows stack at
 * large font scales and in narrow panels (decision 1406).
 */

@Composable
private fun AdvisorCardSurface(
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
private fun AdvisorHeading(title: String, trailing: @Composable () -> Unit) {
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
private fun AdvisorKeyValue(label: String, value: String, valueColor: Color) {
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
private fun AdvisorCaption(text: String, color: Color = AlongTheme.colors.textTertiary) {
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
    val locale = ConfigurationCompat.getLocales(LocalConfiguration.current).get(0) ?: Locale.getDefault()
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
        TimetableAnomalySeverity.ADVISORY -> c.accentAmber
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
            color = color,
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
                    text = stringResource(R.string.advisor_diagram_healthy_fmt, state.trainsChecked),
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
                        text = stringResource(R.string.advisor_diagram_anomalies_fmt, state.anomalyCount),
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
