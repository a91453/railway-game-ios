package io.github.a91453.railwaygame.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.HolderStandingStillSpec
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.SignalAlertBadgeKind
import io.github.a91453.railwaygame.SignalAlertCategory
import io.github.a91453.railwaygame.SignalAlertFocusTarget
import io.github.a91453.railwaygame.SignalAlertHudState
import io.github.a91453.railwaygame.SignalAlertItem
import io.github.a91453.railwaygame.SignalAlertPanelSummary
import io.github.a91453.railwaygame.SignalAlertTextSpec
import io.github.a91453.railwaygame.SignalAlertTone
import io.github.a91453.railwaygame.SignalAlertsSnapshot
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.inkOn
import kotlinx.coroutines.flow.StateFlow

/*
 * Decision 2504: non-intrusive top HUD signal-alert capsule (deadlock / long
 * route wait / held departure) and scoped line/station summary card.
 *
 * Uses only WCAG AA `AlongTheme` high-contrast tokens (`statusRed` / `statusRedBg`
 * for deadlocks, `statusOrange` / `statusOrangeBg` for waits and held departures,
 * `inkOn(...)` for icon badges), >= 48 dp touch targets, and 100% verbatim iOS
 * trilingual resources from `strings_signal_alerts.xml`.
 */

/**
 * Decision 2504: provides read-only signal-alert telemetry and focus routing
 * to line/station panel leaves without widening public panel signatures or
 * recomposing the outer HUD shell.
 */
internal class LiveSignalAlertsHost(
    val snapshotFlow: StateFlow<SignalAlertsSnapshot?>,
    val onFocusAlert: (SignalAlertFocusTarget) -> Unit,
)

internal val LocalLiveSignalAlerts = staticCompositionLocalOf<LiveSignalAlertsHost?> { null }

@Composable
internal fun signalAlertBadgeLabel(badge: SignalAlertBadgeKind): String = stringResource(
    when (badge) {
        SignalAlertBadgeKind.DEADLOCK -> R.string.signal_alert_deadlock
        SignalAlertBadgeKind.MEET -> R.string.signal_alert_meet
        SignalAlertBadgeKind.STAND_ASIDE -> R.string.signal_alert_stand_aside
        SignalAlertBadgeKind.FOLLOWING -> R.string.signal_alert_following
        SignalAlertBadgeKind.ROUTE -> R.string.signal_alert_route
        SignalAlertBadgeKind.WAITING_TO_LEAVE -> R.string.signal_alert_waiting_to_leave
    },
)

@Composable
internal fun formatHolderStandingStill(spec: HolderStandingStillSpec): String = when (spec) {
    HolderStandingStillSpec.StoppedByPlayer -> stringResource(R.string.signal_holder_stopped_by_player)
    HolderStandingStillSpec.OnNoLine -> stringResource(R.string.signal_holder_on_no_line)
    HolderStandingStillSpec.OutOfHours -> stringResource(R.string.signal_holder_out_of_hours)
    is HolderStandingStillSpec.NoRoute -> if (spec.stationName != null) {
        stringResource(R.string.signal_holder_no_route_fmt, spec.stationName)
    } else {
        stringResource(R.string.signal_alert_waiting_to_leave)
    }
    is HolderStandingStillSpec.DepotFull -> if (spec.depotName != null) {
        stringResource(R.string.signal_holder_depot_full_fmt, spec.depotName)
    } else {
        stringResource(R.string.signal_alert_waiting_to_leave)
    }
    HolderStandingStillSpec.Unknown -> stringResource(R.string.signal_alert_waiting_to_leave)
}

@Composable
internal fun formatSignalAlertText(spec: SignalAlertTextSpec): String = when (spec) {
    is SignalAlertTextSpec.DeadlockedWith ->
        stringResource(R.string.signal_wait_deadlocked_with_fmt, spec.holderTrainName)
    is SignalAlertTextSpec.MeetAtStation ->
        stringResource(R.string.signal_wait_meet_at_fmt, spec.stationName, spec.holderTrainName)
    is SignalAlertTextSpec.StandAsideFor ->
        stringResource(R.string.signal_wait_stand_aside_for_fmt, spec.stationName, spec.holderTrainName)
    is SignalAlertTextSpec.StandAsideUntilClear ->
        stringResource(R.string.signal_wait_stand_aside_clear_fmt, spec.stationName, spec.holderTrainName)
    is SignalAlertTextSpec.Following ->
        stringResource(R.string.signal_wait_following_fmt, spec.holderTrainName)
    is SignalAlertTextSpec.ClearRoute ->
        stringResource(R.string.signal_wait_clear_route_fmt, spec.holderTrainName)
    is SignalAlertTextSpec.PlatformQueue ->
        stringResource(R.string.signal_wait_platform_queue_fmt, spec.holderTrainName, spec.stationName)
    is SignalAlertTextSpec.YieldTurn ->
        stringResource(R.string.signal_wait_yield_turn_fmt, spec.holderTrainName)
    is SignalAlertTextSpec.WithHolderStill -> stringResource(
        R.string.signal_wait_with_holder_still_fmt,
        formatSignalAlertText(spec.base),
        spec.holderTrainName,
        formatHolderStandingStill(spec.still),
    )
    is SignalAlertTextSpec.HeldNoRoute ->
        stringResource(R.string.signal_held_no_route_fmt, spec.targetStationName)
    is SignalAlertTextSpec.HeldDepotFull ->
        stringResource(R.string.signal_held_depot_full_fmt, spec.depotName)
    is SignalAlertTextSpec.HeldUnknown ->
        stringResource(R.string.signal_alert_train_stuck_fmt, spec.trainName)
}

@Composable
private fun formatHudHeadline(state: SignalAlertHudState): String {
    val parts = ArrayList<String>(3)
    if (state.deadlockedCount > 0) {
        parts.add(stringResource(R.string.signal_alert_deadlocked_count_fmt, state.deadlockedCount))
    }
    if (state.waitingCount > 0) {
        parts.add(pluralStringResource(R.plurals.signal_alert_trains_waiting_fmt, state.waitingCount, state.waitingCount))
    }
    if (parts.isEmpty()) {
        return if (state.heldDepartureCount == 1) {
            stringResource(R.string.signal_alert_train_stuck_fmt, state.primaryItem.trainName)
        } else {
            pluralStringResource(R.plurals.signal_alert_badge_count_fmt, state.totalCount, state.totalCount)
        }
    }
    if (state.heldDepartureCount > 0 && state.primaryCategory != SignalAlertCategory.HELD_DEPARTURE) {
        parts.add(pluralStringResource(R.plurals.signal_alert_badge_count_fmt, state.totalCount, state.totalCount))
    }
    return parts.joinToString(" · ")
}

/**
 * Non-blocking top HUD capsule displaying active deadlocks (red) or prolonged
 * signal waits / held departures (amber). Tapping the capsule focuses the camera
 * on the primary alert and opens its station or line panel; when multiple alerts
 * exist, an adjacent >= 48 dp toggle expands a compact scrollable list.
 */
@Composable
internal fun SignalAlertHudCapsule(
    state: SignalAlertHudState,
    onFocusAlert: (SignalAlertFocusTarget) -> Unit,
    onGoToTrain: (Long) -> Unit,
    maxWidth: Dp,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    var listOpen by remember { mutableStateOf(false) }

    LaunchedEffect(state.totalCount) {
        if (state.totalCount <= 1) listOpen = false
    }

    val isCritical = state.tone == SignalAlertTone.CRITICAL
    val accent = if (isCritical) c.statusRed else c.statusOrange
    val surfaceColor = if (isCritical) c.statusRedBg else c.statusOrangeBg
    val headline = formatHudHeadline(state)
    val primaryDetail = formatSignalAlertText(state.primaryItem.text)
    val primaryPrefix = state.primaryItem.focusTarget.stationName?.takeIf { it.isNotBlank() }?.let { st ->
        "${state.primaryItem.trainName} · $st"
    } ?: state.primaryItem.trainName
    val countSummary = pluralStringResource(R.plurals.signal_alert_badge_count_fmt, state.totalCount, state.totalCount)
    val goHint = stringResource(R.string.signal_alert_a11y_go)
    val capsuleDescription = "$countSummary, $headline, $primaryPrefix, $primaryDetail"

    Column(
        modifier = modifier
            .widthIn(max = maxWidth)
            .testTag("signal-alert-hud-capsule"),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Surface(
            modifier = Modifier
                .fillMaxWidth()
                .semantics {
                    liveRegion = LiveRegionMode.Polite
                },
            shape = RoundedCornerShape(24.dp),
            color = surfaceColor,
            border = BorderStroke(if (isCritical) 1.5.dp else 1.dp, accent),
            shadowElevation = 6.dp,
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = MIN_TOUCH_TARGET_DP),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = MIN_TOUCH_TARGET_DP)
                        .clip(RoundedCornerShape(24.dp))
                        .semantics { contentDescription = capsuleDescription }
                        .clickable(
                            role = Role.Button,
                            onClickLabel = goHint,
                        ) {
                            listOpen = false
                            onFocusAlert(state.primaryItem.focusTarget)
                        }
                        .padding(start = 10.dp, end = if (state.totalCount > 1) 4.dp else 12.dp, top = 7.dp, bottom = 7.dp),
                    horizontalArrangement = Arrangement.spacedBy(9.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = Modifier
                            .size(26.dp)
                            .clip(CircleShape)
                            .background(accent),
                        contentAlignment = Alignment.Center,
                    ) {
                        AlongGlyphIcon(
                            glyph = if (isCritical) AlongGlyph.Warning else AlongGlyph.Train,
                            tint = inkOn(accent),
                            size = 14.dp,
                        )
                    }
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(1.dp),
                    ) {
                        Text(
                            text = headline,
                            color = accent,
                            style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = "$primaryPrefix · $primaryDetail",
                            color = c.textPrimary,
                            style = AlongTheme.typography.microLabel,
                            maxLines = if (policy.titleMaxLines > 1) 2 else 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }

                if (state.totalCount > 1) {
                    val toggleDescription = stringResource(
                        if (listOpen) R.string.signal_alert_a11y_collapse else R.string.signal_alert_a11y_expand,
                    )
                    AlongTouchTargetBox(
                        onClick = { listOpen = !listOpen },
                        modifier = Modifier
                            .testTag("signal-alert-list-toggle")
                            .semantics { contentDescription = toggleDescription },
                    ) {
                        Surface(
                            shape = CircleShape,
                            color = accent.copy(alpha = 0.16f),
                            border = BorderStroke(1.dp, accent.copy(alpha = 0.55f)),
                        ) {
                            Text(
                                text = "${state.totalCount}",
                                color = accent,
                                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
                                maxLines = 1,
                                softWrap = false,
                                modifier = Modifier.padding(horizontal = 7.dp, vertical = 3.dp),
                            )
                        }
                    }
                }
            }
        }

        if (listOpen && state.items.size > 1) {
            Surface(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 260.dp)
                    .testTag("signal-alert-dropdown"),
                shape = RoundedCornerShape(14.dp),
                color = c.surfaceCard,
                border = BorderStroke(1.dp, accent.copy(alpha = 0.65f)),
                shadowElevation = 8.dp,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(vertical = 4.dp),
                ) {
                    state.items.forEach { item ->
                        SignalAlertRow(
                            item = item,
                            onFocus = {
                                listOpen = false
                                onFocusAlert(item.focusTarget)
                            },
                            onGoToTrain = {
                                listOpen = false
                                onGoToTrain(item.trainId)
                            },
                        )
                    }
                }
            }
        }
    }
}

/**
 * Compact alert summary card rendered inside Line Detail or Station Detail
 * when one or more trains on that line or at that station are deadlocked,
 * waiting on a signal, or held at departure.
 */
@Composable
internal fun SignalAlertSummaryCard(
    summary: SignalAlertPanelSummary,
    onFocusAlert: (SignalAlertFocusTarget) -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val isCritical = summary.tone == SignalAlertTone.CRITICAL
    val accent = if (isCritical) c.statusRed else c.statusOrange
    val bg = if (isCritical) c.statusRedBg else c.statusOrangeBg
    val parts = ArrayList<String>(3)
    if (summary.deadlockedCount > 0) {
        parts.add(stringResource(R.string.signal_alert_deadlocked_count_fmt, summary.deadlockedCount))
    }
    if (summary.waitingCount > 0) {
        parts.add(pluralStringResource(R.plurals.signal_alert_trains_waiting_fmt, summary.waitingCount, summary.waitingCount))
    }
    if (summary.heldDepartureCount > 0 && parts.isEmpty()) {
        parts.add(pluralStringResource(R.plurals.signal_alert_badge_count_fmt, summary.items.size, summary.items.size))
    }
    val heading = parts.joinToString(" · ")

    Surface(
        modifier = modifier
            .fillMaxWidth()
            .testTag("signal-alert-panel-summary"),
        shape = RoundedCornerShape(10.dp),
        color = bg,
        border = BorderStroke(1.dp, accent),
    ) {
        Column(
            modifier = Modifier.padding(10.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                AlongGlyphIcon(
                    glyph = if (isCritical) AlongGlyph.Warning else AlongGlyph.Train,
                    tint = accent,
                    size = 15.dp,
                )
                Text(
                    text = heading,
                    color = accent,
                    style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            summary.items.forEach { item ->
                SignalAlertRow(
                    item = item,
                    onFocus = { onFocusAlert(item.focusTarget) },
                    onGoToTrain = null,
                )
            }
        }
    }
}

@Composable
private fun SignalAlertRow(
    item: SignalAlertItem,
    onFocus: () -> Unit,
    onGoToTrain: (() -> Unit)?,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val isCritical = item.tone == SignalAlertTone.CRITICAL
    val accent = if (isCritical) c.statusRed else c.statusOrange
    val badgeText = signalAlertBadgeLabel(item.badge)
    val detailText = formatSignalAlertText(item.text)
    val goHint = stringResource(R.string.signal_alert_a11y_go)
    val titleLine = item.focusTarget.stationName?.takeIf { it.isNotBlank() }?.let { st ->
        "${item.trainName} · $st"
    } ?: item.trainName

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .clip(RoundedCornerShape(8.dp))
            .clickable(role = Role.Button, onClickLabel = goHint, onClick = onFocus)
            .padding(horizontal = 8.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(20.dp)
                .clip(CircleShape)
                .background(accent),
            contentAlignment = Alignment.Center,
        ) {
            AlongGlyphIcon(
                glyph = if (isCritical) AlongGlyph.Warning else AlongGlyph.Train,
                tint = inkOn(accent),
                size = 11.dp,
            )
        }
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = titleLine,
                    color = c.textPrimary,
                    style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                AlongStatusBadge(
                    text = badgeText,
                    tone = if (isCritical) StatusTone.DELAY else StatusTone.WARNING,
                )
            }
            Text(
                text = detailText,
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
                maxLines = policy.bodyMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (onGoToTrain != null) {
            val goToTrainLabel = stringResource(R.string.signal_alert_go_to_train)
            AlongTouchTargetBox(
                onClick = onGoToTrain,
                modifier = Modifier.semantics { contentDescription = goToTrainLabel },
            ) {
                AlongGlyphIcon(
                    glyph = AlongGlyph.Target,
                    tint = accent,
                    size = 15.dp,
                )
            }
        }
    }
}
