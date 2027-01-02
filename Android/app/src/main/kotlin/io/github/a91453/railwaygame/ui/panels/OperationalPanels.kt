package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.os.ConfigurationCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.AdvisorRailRegion
import io.github.a91453.railwaygame.AirRoutesPresenter
import io.github.a91453.railwaygame.AirRoutesState
import io.github.a91453.railwaygame.DegradedSignalCardState
import io.github.a91453.railwaygame.DegradedSignalPresenter
import io.github.a91453.railwaygame.FreightTonnageCardState
import io.github.a91453.railwaygame.FreightTonnagePresenter
import io.github.a91453.railwaygame.LineCapacityPresenter
import io.github.a91453.railwaygame.LineSpecialAdvisorInputs
import io.github.a91453.railwaygame.LiveAdvisorInputs
import io.github.a91453.railwaygame.StationDwellPresenter
import io.github.a91453.railwaygame.DiagramAnomalyPresenter
import io.github.a91453.railwaygame.DiagramStopInput
import io.github.a91453.railwaygame.FinanceClearingPresenter
import io.github.a91453.railwaygame.FinancePanelTab
import io.github.a91453.railwaygame.FinanceTabRequest
import io.github.a91453.railwaygame.FleetLineSummary
import io.github.a91453.railwaygame.FleetOverview
import io.github.a91453.railwaygame.FleetOverviewMath
import io.github.a91453.railwaygame.FleetStatusCounts
import io.github.a91453.railwaygame.FleetStatusFilter
import io.github.a91453.railwaygame.FrameTrainRows
import io.github.a91453.railwaygame.HsrAirPricingPresenter
import io.github.a91453.railwaygame.InsolvencyBannerState
import io.github.a91453.railwaygame.InsolvencyGuard
import io.github.a91453.railwaygame.InteractiveActionFeedback
import io.github.a91453.railwaygame.LineDetail
import io.github.a91453.railwaygame.LineDisruptionPresenter
import io.github.a91453.railwaygame.LineDisruptionStop
import io.github.a91453.railwaygame.LineDiagramMath
import io.github.a91453.railwaygame.LineDispatchState
import io.github.a91453.railwaygame.LineOperationalHealth
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.LineTimetablePresenter
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.OperationalAdvisorLanguage
import io.github.a91453.railwaygame.OvertakeLoopPriorityPresenter
import io.github.a91453.railwaygame.PanelHeader
import io.github.a91453.railwaygame.NetworkOverviewLineLink
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.SignalAlertPresenter
import io.github.a91453.railwaygame.SignalAlertTone
import io.github.a91453.railwaygame.StationDepartureBoardPresenter
import io.github.a91453.railwaygame.StationCommerceDetail
import io.github.a91453.railwaygame.StationCommerceRequest
import io.github.a91453.railwaygame.StationExpansionDetail
import io.github.a91453.railwaygame.StationExpansionRequest
import io.github.a91453.railwaygame.StationDetail
import io.github.a91453.railwaygame.StationHolidayOpsPresenter
import io.github.a91453.railwaygame.StationOperationKind
import io.github.a91453.railwaygame.StationPlace
import io.github.a91453.railwaygame.TrainBadge
import io.github.a91453.railwaygame.TrainFollowState
import io.github.a91453.railwaygame.TractionPowerNeutralSectionAdvisor
import io.github.a91453.railwaygame.TractionPowerPresenter
import io.github.a91453.railwaygame.TrainLineBadgeResolver
import io.github.a91453.railwaygame.TimetableTurnaroundPresenter
import io.github.a91453.railwaygame.TrainLiveryChoice
import io.github.a91453.railwaygame.TrainLiveryPicker
import io.github.a91453.railwaygame.WorldEconomySummary
import io.github.a91453.railwaygame.WorldFrame
import io.github.a91453.railwaygame.classifyLineHealth
import io.github.a91453.railwaygame.formatCompactMoney
import io.github.a91453.railwaygame.formatIntegerCount
import io.github.a91453.railwaygame.hasStationCutaway
import io.github.a91453.railwaygame.lineCodeLabel
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.AlongHudPill
import io.github.a91453.railwaygame.ui.components.AlongLineBadge
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.AlongMetricTile
import io.github.a91453.railwaygame.ui.components.AlongSegmentedTabs
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.AlongTouchTargetBox
import io.github.a91453.railwaygame.ui.components.InsolvencyCountdownPill
import io.github.a91453.railwaygame.ui.components.LineDiagramView
import io.github.a91453.railwaygame.ui.components.LocalLiveSignalAlerts
import io.github.a91453.railwaygame.ui.components.SignalAlertSummaryCard
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.alongPointerHover
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.tagInk
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.util.Locale

@Composable
private fun rememberUiLocale(): Locale {
    val configuration = LocalConfiguration.current
    return ConfigurationCompat.getLocales(configuration).get(0) ?: Locale.ROOT
}

private fun lineAccentColor(line: LineSummary, fallback: Color): Color =
    if (line.colorRgb >= 0) Color(0xFF000000L or line.colorRgb.toLong()) else fallback

/**
 * Decision 1421: a train's badge. Its line's code in the line's colour when
 * GameCore named the line; else the train's own number on a plain ground,
 * which is no line's colour.
 */
@Composable
internal fun AlongTrainBadge(
    badge: TrainBadge,
    modifier: Modifier = Modifier,
    compact: Boolean = true,
) {
    val c = AlongTheme.colors
    val color = when (badge) {
        is TrainBadge.OnLine -> badge.colorRgb?.let { Color(0xFF000000L or it.toLong()) } ?: c.accentTeal
        is TrainBadge.OwnNumber -> c.textTertiary
    }
    AlongLineBadge(code = badge.label, color = color, modifier = modifier, compact = compact)
}

@Composable
private fun lineHealthBadge(line: LineSummary): Pair<String, StatusTone> =
    when (classifyLineHealth(line)) {
        LineOperationalHealth.ON_TIME -> stringResource(R.string.line_status_on_time) to StatusTone.ON_TIME
        LineOperationalHealth.MINOR_DELAY -> stringResource(R.string.line_status_minor_delay) to StatusTone.WARNING
        LineOperationalHealth.DELAYED -> stringResource(R.string.line_status_delayed) to StatusTone.DELAY
        LineOperationalHealth.SUSPENDED -> stringResource(R.string.line_status_suspended) to StatusTone.WARNING
    }

@Composable
private fun formatEtaCountdown(etaSeconds: Long, atPlatform: Boolean): String {
    if (atPlatform || etaSeconds <= 5L) return stringResource(R.string.line_stop_at_platform)
    return if (etaSeconds < 60L) {
        stringResource(R.string.line_stop_eta_secs_fmt, etaSeconds.toInt())
    } else {
        stringResource(R.string.line_stop_eta_mins_fmt, ((etaSeconds + 30L) / 60L).toInt().coerceAtLeast(1))
    }
}

private object EmptyInsolvencyFlows {
    val banner: StateFlow<InsolvencyBannerState?> = MutableStateFlow(null)
    val freePlayLocked: StateFlow<Boolean> = MutableStateFlow(false)
}

/**
 * Top-perimeter financial capsule isolated to low-frequency (~1 Hz) [WorldEconomySummary] updates.
 * Clicking toggles [HudPanel.FINANCE] without causing outer HUD or 3D scene recomposition.
 */
@Composable
fun FinanceStatusPillLeaf(
    economyFlow: StateFlow<WorldEconomySummary?>,
    active: Boolean,
    compact: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    insolvencyBannerFlow: StateFlow<InsolvencyBannerState?> = EmptyInsolvencyFlows.banner,
) {
    val economy by economyFlow.collectAsStateWithLifecycle()
    val insolvencyBanner by insolvencyBannerFlow.collectAsStateWithLifecycle()
    val c = AlongTheme.colorsOnHudGlass
    val locale = rememberUiLocale()
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()

    val currentEconomy = economy
    val cashText = when {
        currentEconomy == null -> "—"
        currentEconomy.unlimitedFunds -> stringResource(R.string.finance_unlimited_funds)
        else -> formatCompactMoney(currentEconomy.balanceCents, locale = locale)
    }
    val cashColor = when {
        currentEconomy == null -> c.textSecondary
        currentEconomy.unlimitedFunds -> if (active || hovered) c.accentTealOnTint else c.accentTeal
        currentEconomy.balanceCents >= 0L -> c.statusGreen
        else -> c.statusRed
    }
    val countdownDescription = insolvencyBanner?.let {
        pluralStringResource(R.plurals.insolvency_countdown_fmt, InsolvencyGuard.pluralQuantity(it.daysLeft), it.daysLeft)
    }
    // Decision 1955: a sum alone does not say what the button is.
    val networkText = currentEconomy?.takeIf { !compact && insolvencyBanner == null }?.let {
        pluralStringResource(R.plurals.finance_capsule_summary_fmt, it.lineCount, it.lineCount, it.passengerStationCount)
    }
    val description = listOfNotNull(stringResource(R.string.tool_finance), cashText, countdownDescription, networkText).joinToString(", ")
    // Decision 2564: tinted it is not see-through, or a debt's red would not read over a bright map.
    val ground = c.surfaceHud.copy(alpha = 1f)
    val bg = when {
        // Lighter by day, so that a debt's red still reads on it.
        active -> c.accentTeal.copy(alpha = if (c.isDark) 0.16f else 0.12f).compositeOver(ground)
        hovered -> c.accentTeal.copy(alpha = 0.08f).compositeOver(ground)
        else -> null
    }
    val border = when {
        active -> c.accentTeal
        hovered -> c.accentTeal.copy(alpha = 0.7f)
        else -> c.borderSubtle
    }

    AlongHudPill(
        modifier = modifier
            // Decision 1406: the pill opens the finance panel, so it is a 48 dp target.
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .alongPointerHover(interactionSource)
            .semantics {
                contentDescription = description
                selected = active
            }
            .clickable(interactionSource = interactionSource, indication = null, role = Role.Button, onClick = onClick),
        backgroundColor = bg,
        borderColor = border,
        contentPadding = PaddingValues(horizontal = if (compact) 14.dp else 16.dp, vertical = 6.dp),
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(if (compact) 5.dp else 7.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier
                    .size(7.dp)
                    .background(cashColor, CircleShape),
            )
            Text(
                text = cashText,
                color = cashColor,
                style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                maxLines = 1,
                softWrap = false,
                overflow = TextOverflow.Ellipsis,
            )
            val activeInsolvency = insolvencyBanner
            if (activeInsolvency != null && !compact) {
                InsolvencyCountdownPill(daysLeft = activeInsolvency.daysLeft)
            }
            if (networkText != null) {
                Box(Modifier.size(1.dp, 13.dp).background(c.divider))
                Text(
                    text = networkText,
                    color = c.textSecondary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = 1,
                    softWrap = false,
                )
            }
        }
    }
}

@Composable
fun FinancePanelLeaf(
    economyFlow: StateFlow<WorldEconomySummary?>,
    onOpenLines: () -> Unit,
    onOpenBuild: (() -> Unit)? = null,
    onClose: () -> Unit,
    // Decision 1724: the map's region picks the e-ticket card; none follows Taiwan's rules.
    region: AdvisorRailRegion? = null,
    // Decision 1729: the lines, and the stops of the line last opened, for the rail-against-air card.
    linesFlow: StateFlow<List<LineSummary>> = EmptyDispatchFlows.lines,
    lineDetailFlow: StateFlow<LineDetail?> = EmptyDispatchFlows.lineDetail,
    stations: List<StationPlace> = emptyList(),
    // Decision 2034: the network's records and its postcard, under what the network counts.
    onOpenRecords: (() -> Unit)? = null,
    onOpenPostcard: (() -> Unit)? = null,
    // Decision 2223: the goals, first of what the company opens from here.
    onOpenGoals: (() -> Unit)? = null,
    // Decision 2479: interactive finance books, statements, fares, day pass, and loans.
    financeWrite: FinanceWriteBindings? = null,
    // Decision 2485: direct jump to Loans tab and inline insolvency/challenge lock status.
    requestedTab: FinanceTabRequest? = null,
    insolvencyBannerFlow: StateFlow<InsolvencyBannerState?> = EmptyInsolvencyFlows.banner,
    isFreePlayLockedFlow: StateFlow<Boolean> = EmptyInsolvencyFlows.freePlayLocked,
) {
    val economy by economyFlow.collectAsStateWithLifecycle()
    val financeLines by linesFlow.collectAsStateWithLifecycle()
    val financeLineDetail by lineDetailFlow.collectAsStateWithLifecycle()
    val economyDetail = financeWrite?.economyDetailFlow?.collectAsStateWithLifecycle()?.value
    val termLoanOffers = financeWrite?.termLoanOffersFlow?.collectAsStateWithLifecycle()?.value
    val financeFeedback = financeWrite?.feedbackFlow?.collectAsStateWithLifecycle()?.value
    val insolvencyBanner by insolvencyBannerFlow.collectAsStateWithLifecycle()
    val isFreePlayLocked by isFreePlayLockedFlow.collectAsStateWithLifecycle()
    val c = AlongTheme.colors
    val locale = rememberUiLocale()
    val policy = rememberPanelLayoutPolicy()
    var selectedTab by rememberSaveable { mutableIntStateOf(requestedTab?.tab?.ordinal ?: 0) }
    var consumedTabNonce by rememberSaveable { mutableLongStateOf(requestedTab?.nonce ?: 0L) }

    LaunchedEffect(requestedTab) {
        if (requestedTab != null && requestedTab.nonce != consumedTabNonce) {
            selectedTab = requestedTab.tab.ordinal
            consumedTabNonce = requestedTab.nonce
        }
    }

    LaunchedEffect(financeWrite) {
        financeWrite?.onRefreshDetail?.invoke()
    }

    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PanelHeader(
            glyph = AlongGlyph.Spark,
            title = stringResource(R.string.panel_finance_title),
            subtitle = stringResource(R.string.panel_finance_subtitle),
            onClose = onClose,
        )

        if (financeWrite != null) {
            ActionFeedbackBanner(
                feedback = financeFeedback,
                allowedKinds = FINANCE_FEEDBACK_KINDS,
                onDismiss = financeWrite.onDismissFeedback,
            )
            AlongSegmentedTabs(
                tabs = listOf(
                    stringResource(R.string.finance_tab_overview),
                    stringResource(R.string.finance_tab_fares),
                    stringResource(R.string.finance_tab_loans),
                ),
                selectedIndex = selectedTab.coerceIn(0, 2),
                onSelect = { selectedTab = it },
            )
        }

        val e = economy ?: run {
            Text(
                text = stringResource(R.string.stations_empty_state),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
            return
        }

        val activeTab = if (financeWrite == null) 0 else selectedTab.coerceIn(0, 2)
        insolvencyBanner?.let { banner ->
            val quantity = InsolvencyGuard.pluralQuantity(banner.daysLeft)
            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(10.dp),
                color = c.statusRedBg,
                border = BorderStroke(1.dp, c.statusRed),
            ) {
                Column(
                    modifier = Modifier.padding(10.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        text = pluralStringResource(R.plurals.insolvency_countdown_fmt, quantity, banner.daysLeft),
                        color = c.statusRed,
                        style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                    )
                    Text(
                        text = pluralStringResource(R.plurals.insolvency_cash_crisis_detail_fmt, quantity, banner.daysLeft),
                        color = c.statusRed,
                        style = AlongTheme.typography.microLabel,
                    )
                    if (financeWrite != null && activeTab != FinancePanelTab.LOANS.ordinal) {
                        AlongActionButton(
                            text = stringResource(R.string.finance_tab_loans),
                            style = CtaStyle.TEAL,
                            modifier = Modifier.fillMaxWidth(),
                            onClick = { selectedTab = FinancePanelTab.LOANS.ordinal },
                        )
                    }
                }
            }
        }
        if (activeTab == 1 && financeWrite != null) {
            FinanceFaresAndPassTab(
                detail = economyDetail,
                onReload = financeWrite.onRefreshDetail,
                onSetFares = financeWrite.onSetFares,
                onSetDayPass = financeWrite.onSetDayPass,
            )
            return
        }
        if (activeTab == 2 && financeWrite != null) {
            FinanceLoansTab(
                detail = economyDetail,
                offers = termLoanOffers,
                onReload = financeWrite.onRefreshDetail,
                onRequestOffers = financeWrite.onRequestTermLoanOffers,
                onBorrow = financeWrite.onBorrowRevolving,
                onRepay = financeWrite.onRepayRevolving,
                onTakeTermLoan = financeWrite.onTakeTermLoan,
                onRepayTermLoan = financeWrite.onRepayTermLoan,
            )
            return
        }

        MetricPair(columns = policy.metricColumns) { tileModifier ->
            AlongMetricTile(
                label = stringResource(R.string.finance_cash_balance),
                value = if (e.unlimitedFunds) {
                    stringResource(R.string.finance_unlimited_funds)
                } else {
                    formatCompactMoney(e.balanceCents, locale)
                },
                valueColor = if (e.unlimitedFunds) c.accentTeal else if (e.balanceCents >= 0L) c.statusGreen else c.statusRed,
                modifier = tileModifier,
            )
            AlongMetricTile(
                label = stringResource(R.string.finance_today_net),
                value = formatCompactMoney(e.todayNetCents, locale, signed = true),
                valueColor = if (e.todayNetCents >= 0L) c.statusGreen else c.statusRed,
                modifier = tileModifier,
            )
        }

        MetricPair(columns = policy.metricColumns) { tileModifier ->
            AlongMetricTile(
                label = stringResource(R.string.finance_passengers_transit),
                value = formatIntegerCount(e.ridersInTransit, locale),
                valueColor = c.accentTeal,
                modifier = tileModifier,
            )
            AlongMetricTile(
                label = stringResource(R.string.finance_passengers_waiting),
                value = formatIntegerCount(e.waitingTotal, locale),
                valueColor = if (e.waitingTotal > 1000L) c.statusOrange else c.textPrimary,
                modifier = tileModifier,
            )
        }

        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(10.dp),
            color = c.surfaceInset,
            border = BorderStroke(1.dp, c.divider),
        ) {
            Column(
                modifier = Modifier.padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                FinanceKeyValueRow(
                    label = stringResource(R.string.finance_today_rev_cost),
                    value = "${formatCompactMoney(e.todayRevenueCents, locale)} / ${formatCompactMoney(e.todayCostCents, locale)}",
                    valueColor = c.textPrimary,
                )
                FinanceKeyValueRow(
                    label = stringResource(R.string.finance_yesterday_rev_cost),
                    value = "${formatCompactMoney(e.yesterdayRevenueCents, locale)} / ${formatCompactMoney(e.yesterdayCostCents, locale)}",
                    valueColor = if (e.yesterdayNetCents >= 0L) c.statusGreen else c.textSecondary,
                )
                FinanceKeyValueRow(
                    label = stringResource(R.string.finance_fare_trips),
                    value = "${formatIntegerCount(e.todayFareTrips, locale)} / ${formatIntegerCount(e.yesterdayFareTrips, locale)}",
                    valueColor = c.textPrimary,
                )
                if (e.loanCents > 0L) {
                    FinanceKeyValueRow(
                        label = stringResource(R.string.finance_loan_label),
                        value = formatCompactMoney(e.loanCents, locale),
                        valueColor = c.statusOrange,
                    )
                }
                if (economyDetail != null) {
                    FinanceDebtAndPendingRows(detail = economyDetail, locale = locale)
                }
            }
        }

        // Decision 2527: the government's contracts and the freight totals, once the game provides LocalContractsFreight.
        ContractsAndFreightLeaf()

        if (financeWrite != null) {
            if (economyDetail != null) {
                FinanceStatementsAndLedgerSection(detail = economyDetail)
            } else {
                FinanceDetailLoadingCard(onRetry = financeWrite.onRefreshDetail)
            }
        }

        // Decision 1724: today's takings as an e-ticket clearing estimate (decision 1623).
        val clearing = remember(e.todayFareTrips, e.todayRevenueCents, region, locale) {
            FinanceClearingPresenter.present(e, region, OperationalAdvisorLanguage.of(locale.language))
        }
        if (clearing != null) FinanceClearingCard(state = clearing)

        // Decision 1729: the longest line's fare against what riders will pay and its share against flights (decision 1616).
        val hsrAir = remember(e.managementMode, financeLines, financeLineDetail, stations, locale) {
            val known = financeLineDetail?.let { d ->
                mapOf(d.summary.index to d.stops.mapNotNull { stations.getOrNull(it.stationIndex) })
            } ?: emptyMap()
            HsrAirPricingPresenter.present(e, financeLines, known, OperationalAdvisorLanguage.of(locale.language))
        }
        hsrAir?.let { HsrAirPricingCard(state = it) }

        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(10.dp),
            color = c.surfaceInset,
            border = BorderStroke(1.dp, c.divider),
        ) {
            Column(
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Text(
                    text = stringResource(R.string.finance_network_heading),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                )
                Text(
                    text = stringResource(
                        R.string.finance_network_assets_fmt,
                        pluralStringResource(R.plurals.finance_network_lines_fmt, e.lineCount, e.lineCount),
                        pluralStringResource(R.plurals.finance_network_stations_fmt, e.passengerStationCount, e.passengerStationCount),
                        pluralStringResource(R.plurals.finance_network_depots_fmt, e.depotCount, e.depotCount),
                        pluralStringResource(R.plurals.finance_network_trains_fmt, e.trainCount, e.trainCount),
                    ),
                    color = c.textPrimary,
                    style = AlongTheme.typography.chipLabel,
                )
            }
        }

        if (isFreePlayLocked) {
            Text(
                text = stringResource(R.string.free_play_refuse_challenge_locked),
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
            )
        }

        onOpenGoals?.let {
            AlongActionButton(
                text = stringResource(R.string.goals_open_action),
                style = CtaStyle.SECONDARY,
                leadingGlyph = AlongGlyph.Check,
                modifier = Modifier.fillMaxWidth(),
                onClick = it,
            )
        }
        onOpenRecords?.let {
            AlongActionButton(
                text = stringResource(R.string.network_records_title),
                style = CtaStyle.SECONDARY,
                leadingGlyph = AlongGlyph.Target,
                modifier = Modifier.fillMaxWidth(),
                onClick = it,
            )
        }
        onOpenPostcard?.let {
            AlongActionButton(
                text = stringResource(R.string.postcard_make),
                style = CtaStyle.SECONDARY,
                leadingGlyph = AlongGlyph.Camera3D,
                modifier = Modifier.fillMaxWidth(),
                onClick = it,
            )
        }

        if (onOpenBuild != null) {
            AlongActionButton(
                text = stringResource(R.string.finance_expand_network_action),
                style = CtaStyle.GOLD,
                leadingGlyph = AlongGlyph.Build,
                modifier = Modifier.fillMaxWidth(),
                onClick = onOpenBuild,
            )
            AlongActionButton(
                text = stringResource(R.string.finance_open_lines_action),
                style = CtaStyle.SECONDARY,
                leadingGlyph = AlongGlyph.Lines,
                modifier = Modifier.fillMaxWidth(),
                onClick = onOpenLines,
            )
        } else {
            AlongActionButton(
                text = stringResource(R.string.finance_open_lines_action),
                style = CtaStyle.TEAL,
                leadingGlyph = AlongGlyph.Lines,
                modifier = Modifier.fillMaxWidth(),
                onClick = onOpenLines,
            )
        }
    }
}

@Composable
private fun FinanceKeyValueRow(
    label: String,
    value: String,
    valueColor: Color,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    // Decision 1406: the value drops under its label in narrow cards and at
    // large font scales instead of squeezing the label to nothing.
    AlongAdaptiveRow(
        stacked = policy.stackTrailingContent,
        spacing = if (policy.stackTrailingContent) 1.dp else 8.dp,
        leading = { leadingModifier ->
            Text(
                text = label,
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
                modifier = leadingModifier,
                maxLines = policy.titleMaxLines,
                overflow = TextOverflow.Ellipsis,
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

/** Decision 1406: two metric tiles side by side, or stacked full width when [columns] is 1. */
@Composable
private fun MetricPair(
    columns: Int,
    content: @Composable (tileModifier: Modifier) -> Unit,
) {
    if (columns <= 1) {
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            content(Modifier.fillMaxWidth())
        }
    } else {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            content(Modifier.weight(1f))
        }
    }
}

private object EmptyDispatchFlows {
    val dispatch: StateFlow<LineDispatchState?> = MutableStateFlow(null)
    val feedback: StateFlow<InteractiveActionFeedback?> = MutableStateFlow(null)
    val frame: StateFlow<WorldFrame?> = MutableStateFlow(null)
    val trainLines: StateFlow<Map<Long, Int>> = MutableStateFlow(emptyMap())
    val economy: StateFlow<WorldEconomySummary?> = MutableStateFlow(null)
    val followed: StateFlow<TrainFollowState?> = MutableStateFlow(null)
    val lines: StateFlow<List<LineSummary>> = MutableStateFlow(emptyList())
    val lineDetail: StateFlow<LineDetail?> = MutableStateFlow(null)
}

/** Decision 1715: the line detail's two tabs. */
private const val LINE_TAB_OVERVIEW = 0
private const val LINE_TAB_DIAGRAM = 1

@Composable
fun LinesPanelLeaf(
    linesFlow: StateFlow<List<LineSummary>>,
    lineDetailFlow: StateFlow<LineDetail?>,
    stations: List<StationPlace>,
    selectedLineIndex: Int?,
    onSelectLine: (Int?) -> Unit,
    onOpenStation: (Int) -> Unit,
    onClose: () -> Unit,
    lineDispatchFlow: StateFlow<LineDispatchState?> = EmptyDispatchFlows.dispatch,
    feedbackFlow: StateFlow<InteractiveActionFeedback?> = EmptyDispatchFlows.feedback,
    onSetLineOperating: (LineSummary, Boolean) -> Unit = { _, _ -> },
    onAddTrain: (LineSummary) -> Unit = {},
    onRemoveTrain: (LineSummary) -> Unit = {},
    onSetLineHeadway: (LineSummary, Int) -> Unit = { _, _ -> },
    onDismissFeedback: () -> Unit = {},
    frameFlow: StateFlow<WorldFrame?> = EmptyDispatchFlows.frame,
    trainLinesFlow: StateFlow<Map<Long, Int>> = EmptyDispatchFlows.trainLines,
    followedTrainFlow: StateFlow<TrainFollowState?> = EmptyDispatchFlows.followed,
    // Decision 1724: the map's region for the diagram's refund rules; none follows Taiwan's.
    region: AdvisorRailRegion? = null,
    // Decision 1842: the trains' look on the 3D map, chosen on the line's own page (decision 1734's choices).
    liveryChoices: Map<String, TrainLiveryChoice> = emptyMap(),
    onChooseTrainLivery: (lineKey: String, choice: TrainLiveryChoice) -> Unit = { _, _ -> },
    // Decision 1862: the air routes page, opened from the bottom of the list.
    airRoutesOpen: Boolean = false,
    onAirRoutesOpenChange: (Boolean) -> Unit = {},
    // Decision 1970: shows a line alone on the network overview; without it its page offers none.
    onShowLineOnOverview: ((LineSummary) -> Unit)? = null,
) {
    val lines by linesFlow.collectAsStateWithLifecycle()
    val detail by lineDetailFlow.collectAsStateWithLifecycle()

    val activeDetail = detail?.takeIf { selectedLineIndex != null && it.summary.index == selectedLineIndex }
    if (selectedLineIndex != null && activeDetail != null) {
        LineDetailContent(
            detail = activeDetail,
            stations = stations,
            lineDispatchFlow = lineDispatchFlow,
            feedbackFlow = feedbackFlow,
            onSetLineOperating = onSetLineOperating,
            onAddTrain = onAddTrain,
            onRemoveTrain = onRemoveTrain,
            onSetLineHeadway = onSetLineHeadway,
            onDismissFeedback = onDismissFeedback,
            onBackToList = { onSelectLine(null) },
            onSelectStation = onOpenStation,
            onClose = onClose,
            frameFlow = frameFlow,
            trainLinesFlow = trainLinesFlow,
            followedTrainFlow = followedTrainFlow,
            region = region,
            lines = lines,
            liveryChoices = liveryChoices,
            onChooseTrainLivery = onChooseTrainLivery,
            onShowOnOverview = onShowLineOnOverview,
        )
        return
    }
    val locale = rememberUiLocale()
    val air = liveAdvisorTelemetry()?.airFreight
    val airRoutes = remember(air, locale) { AirRoutesPresenter.present(air, OperationalAdvisorLanguage.of(locale.language)) }
    if (airRoutesOpen && airRoutes != null) {
        AirRoutesPage(
            state = airRoutes,
            region = region,
            onBackToList = { onAirRoutesOpenChange(false) },
            onClose = onClose,
        )
    } else {
        LinesOverviewList(
            lines = lines,
            onSelectLine = { idx -> onSelectLine(idx) },
            onClose = onClose,
            airRoutes = airRoutes,
            onOpenAirRoutes = { onAirRoutesOpenChange(true) },
        )
    }
}

/** Decision 1862: the way back and the close button, then the air routes. */
@Composable
private fun AirRoutesPage(
    state: AirRoutesState,
    region: AdvisorRailRegion?,
    onBackToList: () -> Unit,
    onClose: () -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
        BackChip(label = stringResource(R.string.lines_back_to_list), onClick = onBackToList)
        PanelHeader(
            glyph = AlongGlyph.Lines,
            title = stringResource(R.string.air_routes_heading),
            subtitle = stringResource(R.string.air_routes_count_fmt, state.routes.size, state.airports.size),
            onClose = onClose,
        )
        AirRoutesPageContent(state = state, region = region, locale = rememberUiLocale())
    }
}

@Composable
private fun LinesOverviewList(
    lines: List<LineSummary>,
    onSelectLine: (Int) -> Unit,
    onClose: () -> Unit,
    airRoutes: AirRoutesState? = null,
    onOpenAirRoutes: () -> Unit = {},
) {
    val c = AlongTheme.colors
    val locale = rememberUiLocale()
    val policy = rememberPanelLayoutPolicy()

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        PanelHeader(
            glyph = AlongGlyph.Lines,
            title = stringResource(R.string.panel_lines_title),
            subtitle = stringResource(R.string.panel_lines_subtitle),
            onClose = onClose,
        )

        if (lines.isEmpty()) {
            Text(
                text = stringResource(R.string.lines_empty_state),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
                modifier = Modifier.padding(vertical = 8.dp),
            )
            airRoutes?.let { AirRoutesSection(state = it, onOpen = onOpenAirRoutes) }
            return
        }

        // Decision 1724: lines out of service in service hours, named once above the list.
        val disrupted = remember(lines) { LineDisruptionPresenter.disruptedLines(lines).map { it.name } }
        LineDisruptionOverviewNotice(lineNames = disrupted)

        // Decision 2504: read-only live deadlock / signal-wait badge on affected lines.
        val signalAlerts = LocalLiveSignalAlerts.current?.snapshotFlow?.collectAsStateWithLifecycle()?.value

        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            lines.forEach { line ->
                val accent = lineAccentColor(line, c.accentTeal)
                val (statusLabel, statusTone) = lineHealthBadge(line)
                val lineSignalTone = SignalAlertPresenter.lineOverviewTone(signalAlerts, line.id)
                val interactionSource = remember(line.index) { MutableInteractionSource() }
                val hovered by interactionSource.collectIsHoveredAsState()

                Surface(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = MIN_TOUCH_TARGET_DP)
                        .clip(RoundedCornerShape(10.dp))
                        .alongPointerHover(interactionSource)
                        .clickable(interactionSource = interactionSource, indication = null, role = Role.Button) {
                            onSelectLine(line.index)
                        },
                    shape = RoundedCornerShape(10.dp),
                    color = if (hovered) accent.copy(alpha = 0.08f).compositeOver(c.surfaceInset) else c.surfaceInset,
                    border = BorderStroke(1.dp, if (hovered) accent.copy(alpha = 0.65f) else c.divider),
                ) {
                    Column(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 9.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Row(
                                modifier = Modifier.weight(1f).padding(end = 6.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                AlongLineBadge(code = lineCodeLabel(line), color = accent)
                                Text(
                                    text = line.name,
                                    color = c.textPrimary,
                                    style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                                    maxLines = policy.titleMaxLines,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(5.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                if (lineSignalTone != null) {
                                    AlongStatusBadge(
                                        text = stringResource(
                                            if (lineSignalTone == SignalAlertTone.CRITICAL) {
                                                R.string.signal_alert_deadlock
                                            } else {
                                                R.string.signal_alert_route
                                            },
                                        ),
                                        tone = if (lineSignalTone == SignalAlertTone.CRITICAL) StatusTone.DELAY else StatusTone.WARNING,
                                    )
                                }
                                AlongStatusBadge(text = statusLabel, tone = statusTone)
                                AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = c.textTertiary, size = 14.dp)
                            }
                        }

                        val headwayStr = if (line.headwayMinutes > 0L) {
                            stringResource(R.string.line_headway_mins_fmt, line.headwayMinutes.toInt())
                        } else {
                            "—"
                        }
                        AlongAdaptiveRow(
                            stacked = policy.stackTrailingContent,
                            spacing = 2.dp,
                            leading = { leadingModifier ->
                                Text(
                                    text = "${stringResource(R.string.line_metric_headway)} $headwayStr · ${line.activeTrains}/${line.assignedTrains} ${stringResource(R.string.line_metric_trains)}",
                                    color = c.textSecondary,
                                    style = AlongTheme.typography.microLabel,
                                    maxLines = policy.bodyMaxLines,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = leadingModifier,
                                )
                            },
                        ) {
                            Text(
                                text = "${formatIntegerCount(line.currentRiders + line.waitingAlongLine, locale)} · ${line.stopCount} ${stringResource(R.string.tool_stations)}",
                                color = c.accentTeal,
                                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.SemiBold),
                                maxLines = 1,
                                softWrap = false,
                            )
                        }
                    }
                }
            }
        }

        // Decision 1862: always last, under every line.
        airRoutes?.let { AirRoutesSection(state = it, onOpen = onOpenAirRoutes) }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun LineDetailContent(
    detail: LineDetail,
    stations: List<StationPlace>,
    lineDispatchFlow: StateFlow<LineDispatchState?>,
    feedbackFlow: StateFlow<InteractiveActionFeedback?>,
    onSetLineOperating: (LineSummary, Boolean) -> Unit,
    onAddTrain: (LineSummary) -> Unit,
    onRemoveTrain: (LineSummary) -> Unit,
    onSetLineHeadway: (LineSummary, Int) -> Unit,
    onDismissFeedback: () -> Unit,
    onBackToList: () -> Unit,
    onSelectStation: (Int) -> Unit,
    onClose: () -> Unit,
    frameFlow: StateFlow<WorldFrame?>,
    trainLinesFlow: StateFlow<Map<Long, Int>>,
    followedTrainFlow: StateFlow<TrainFollowState?>,
    region: AdvisorRailRegion?,
    lines: List<LineSummary> = emptyList(),
    liveryChoices: Map<String, TrainLiveryChoice> = emptyMap(),
    onChooseTrainLivery: (lineKey: String, choice: TrainLiveryChoice) -> Unit = { _, _ -> },
    onShowOnOverview: ((LineSummary) -> Unit)? = null,
) {
    val c = AlongTheme.colors
    val locale = rememberUiLocale()
    val line = detail.summary
    val accent = lineAccentColor(line, c.accentTeal)
    val (statusLabel, statusTone) = lineHealthBadge(line)
    val policy = rememberPanelLayoutPolicy()
    // Decision 1715: Overview (what was here) or the train diagram; each line opens on Overview.
    var lineTab by rememberSaveable(line.index) { mutableIntStateOf(LINE_TAB_OVERVIEW) }

    Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
        // Navigation back chip + Close button
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            BackChip(
                label = stringResource(R.string.lines_back_to_list),
                onClick = onBackToList,
            )
            AlongHudIconTile(
                glyph = AlongGlyph.Close,
                contentDescription = stringResource(R.string.action_close),
                circular = true,
                elevated = false,
                tileSize = 32.dp,
                onClick = onClose,
            )
        }

        // Line title row (status badge drops under the name in narrow cards and
        // at large font scales, decision 1406)
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            leading = { leadingModifier ->
            Row(
                modifier = leadingModifier,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                AlongLineBadge(code = lineCodeLabel(line), color = accent)
                Column {
                    Text(
                        text = line.name,
                        color = c.textPrimary,
                        style = AlongTheme.typography.panelTitle,
                        maxLines = policy.titleMaxLines,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (line.isRing || line.isHighSpeed || line.isFreight) {
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            if (line.isRing) MicroTag(stringResource(R.string.line_tag_ring), accent)
                            if (line.isHighSpeed) MicroTag(stringResource(R.string.line_tag_hsr), c.accentTeal)
                            if (line.isFreight) MicroTag(stringResource(R.string.line_tag_freight), c.statusOrange)
                        }
                    }
                }
            }
            },
        ) {
            AlongStatusBadge(text = statusLabel, tone = statusTone)
        }

        AlongSegmentedTabs(
            tabs = listOf(
                stringResource(R.string.line_tab_overview),
                stringResource(R.string.line_tab_diagram),
            ),
            selectedIndex = lineTab,
            accentColor = accent,
            onSelect = { lineTab = it },
        )

        if (lineTab == LINE_TAB_DIAGRAM) {
            LineDiagramLeaf(
                detail = detail,
                stations = stations,
                accent = accent,
                frameFlow = frameFlow,
                trainLinesFlow = trainLinesFlow,
                followedTrainFlow = followedTrainFlow,
                region = region,
                lines = lines,
            )
        } else {
            // Decision 2504: live signal waits, deadlocks and held departures on this line.
            val signalHost = LocalLiveSignalAlerts.current
            val signalSnapshot = signalHost?.snapshotFlow?.collectAsStateWithLifecycle()?.value
            val lineSignalSummary = remember(signalSnapshot, line.id, stations, lines) {
                SignalAlertPresenter.summarizeForLine(signalSnapshot, line.id, stations, lines)
            }
            if (lineSignalSummary != null && signalHost != null) {
                SignalAlertSummaryCard(
                    summary = lineSignalSummary,
                    onFocusAlert = signalHost.onFocusAlert,
                )
            }

            // Decision 1970: where this line runs, on the network overview, when it has a line to draw there.
            val drawable = remember(detail.stops, stations) {
                NetworkOverviewLineLink.shows(detail.stops.map { it.stationIndex }, stations)
            }
            if (onShowOnOverview != null && drawable) {
                ShowOnOverviewRow(lineName = line.name, onClick = { onShowOnOverview(line) })
            }

            // 2x2 Key Metrics Grid (clean sizing inside <= 380dp side panels)
            val headwayText = if (line.headwayMinutes > 0L) {
                stringResource(R.string.line_headway_mins_fmt, line.headwayMinutes.toInt())
            } else {
                "—"
            }
            val punctualityPermille = line.effectivePunctualityPermille
            val punctualityText = punctualityPermille?.let {
                String.format(locale, "%.1f%%", it.toDouble() / 10.0)
            } ?: "—"
            val punctualityProgress = punctualityPermille?.let { (it / 1000f).coerceIn(0f, 1f) }

            MetricPair(columns = policy.metricColumns) { tileModifier ->
                AlongMetricTile(
                    label = stringResource(R.string.line_metric_headway),
                    value = headwayText,
                    modifier = tileModifier,
                )
                AlongMetricTile(
                    label = stringResource(R.string.line_metric_trains),
                    value = "${line.activeTrains} / ${line.assignedTrains}",
                    valueColor = if (line.lateTrains > 0) c.statusOrange else c.textPrimary,
                    modifier = tileModifier,
                )
            }

            MetricPair(columns = policy.metricColumns) { tileModifier ->
                AlongMetricTile(
                    label = stringResource(R.string.line_metric_riders),
                    value = formatIntegerCount(line.currentRiders, locale),
                    valueColor = c.accentTeal,
                    modifier = tileModifier,
                )
                AlongMetricTile(
                    label = stringResource(R.string.line_metric_punctuality),
                    value = punctualityText,
                    valueColor = when {
                        punctualityPermille == null -> c.textSecondary
                        punctualityPermille >= 900L -> c.statusGreen
                        punctualityPermille >= 750L -> c.statusOrange
                        else -> c.statusRed
                    },
                    progress = punctualityProgress,
                    progressColor = accent,
                    modifier = tileModifier,
                )
            }

            // Live Interactive Dispatch & Fleet Controls (Decision 1253)
            LineDispatchControlCard(
                dispatchFlow = lineDispatchFlow,
                feedbackFlow = feedbackFlow,
                onSetOperating = { operating -> onSetLineOperating(line, operating) },
                onAddTrain = { onAddTrain(line) },
                onRemoveTrain = { onRemoveTrain(line) },
                onSetHeadway = { minutes -> onSetLineHeadway(line, minutes) },
                onDismissFeedback = onDismissFeedback,
            )

            // Decision 2314: how many cars its trains have, once the game provides LocalTrainCarsEditing.
            TrainCarsLeaf(line = line)

            // Decision 2464: which train its trains look like, once the game provides LocalTrainAppearanceEditing.
            TrainAppearanceLeaf(line = line)

            // Decision 2527: passengers or freight, once the game provides LocalContractsFreight.
            LineFreightLeaf(line = line)

            // Decision 1862: what those controls give now, before anything else on the page.
            val liveLine = liveAdvisorTelemetry()?.lineCapacity
            val timetable = remember(line, liveLine) { LineTimetablePresenter.present(line, liveLine) }
            LineTimetableCard(state = timetable, locale = locale)
            // Decision 1870: the headway of each period, once the game provides LocalLineHeadwayEditing.
            LineHeadwayEditorLeaf(line = line)

            // Decision 1842: this line's trains on the 3D map, drawn as chosen on the next frame and kept on the device.
            val livery = remember(line, liveryChoices) { TrainLiveryPicker.row(line, liveryChoices) }
            if (livery != null && !wearsAnotherTrain(line)) {
                LineLiverySection(row = livery, onChoose = { choice -> onChooseTrainLivery(livery.lineKey, choice) })
            }

            // Decision 1724: replacement coaches and turnbacks while the line is out of service (decision 1631).
            val dispatch by lineDispatchFlow.collectAsStateWithLifecycle()
            val operating = dispatch?.takeIf { it.lineIndex == line.index }?.isOperating
            val disruption = remember(line, detail.stops, stations, operating, locale) {
                val stops = detail.stops.map { stop ->
                    val station = stations.getOrNull(stop.stationIndex)
                    LineDisruptionStop(
                        name = station?.name ?: "#${stop.stationIndex + 1}",
                        x = station?.sceneX ?: 0f,
                        z = station?.sceneZ ?: 0f,
                        waitingForLine = stop.waitingForLine,
                    )
                }
                LineDisruptionPresenter.present(line, stops, operating, OperationalAdvisorLanguage.of(locale.language))
            }
            if (disruption != null) LineDisruptionBridgeCard(state = disruption)

            // Decision 1729: whether the trains have time to turn back at the last stop (decision 1621).
            TimetableTurnaroundLeaf(
                line = line,
                terminusName = detail.stops.lastOrNull()?.let { stations.getOrNull(it.stationIndex)?.name } ?: "",
                frameFlow = frameFlow,
                trainLinesFlow = trainLinesFlow,
                followedTrainFlow = followedTrainFlow,
                region = region,
            )

            // Decision 1734: capacity (iOS decision 1315), and decision 1731's freight and signalling cards.
            LineSpecialAdvisorsLeaf(
                detail = detail,
                stations = stations,
                frameFlow = frameFlow,
                trainLinesFlow = trainLinesFlow,
                followedTrainFlow = followedTrainFlow,
                region = region,
            )

            // Revenue / Cost / Boardings strip
            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(10.dp),
                color = c.surfaceInset,
                border = BorderStroke(1.dp, c.divider),
            ) {
                Column(
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                    verticalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    Text(
                        text = pluralStringResource(
                            R.plurals.line_finance_strip_fmt,
                            line.todayBoardings.toInt(),
                            formatCompactMoney(line.todayRevenueCents, locale),
                            formatCompactMoney(line.todayCostCents, locale),
                            line.todayBoardings,
                        ),
                        color = c.textSecondary,
                        style = AlongTheme.typography.microLabel,
                        maxLines = policy.bodyMaxLines,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = pluralStringResource(
                            R.plurals.line_yesterday_strip_fmt,
                            line.yesterdayBoardings.toInt(),
                            formatCompactMoney(line.yesterdayRevenueCents, locale),
                            formatCompactMoney(line.yesterdayCostCents, locale),
                            line.yesterdayBoardings,
                        ),
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                        maxLines = policy.bodyMaxLines,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }

            Text(
                text = stringResource(R.string.line_stops_heading, detail.stops.size),
                color = c.textSecondary,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
            )

            // Vertical Stop Spine (IntrinsicSize.Min keeps spine continuous inside scrollable PanelBody)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(c.surfaceInset, RoundedCornerShape(12.dp))
                    .border(1.dp, c.divider, RoundedCornerShape(12.dp))
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            ) {
                detail.stops.forEachIndexed { idx, stop ->
                    val isFirst = idx == 0
                    val isLast = idx == detail.stops.lastIndex
                    val hasTrain = stop.trainsAtStop > 0
                    val stationName = stations.getOrNull(stop.stationIndex)?.name ?: "#${stop.stationIndex + 1}"
                    val interactionSource = remember(line.index, idx) { MutableInteractionSource() }
                    val hovered by interactionSource.collectIsHoveredAsState()

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(IntrinsicSize.Min)
                            .heightIn(min = MIN_TOUCH_TARGET_DP)
                            .clip(RoundedCornerShape(8.dp))
                            .background(if (hovered) accent.copy(alpha = 0.08f) else Color.Transparent)
                            .alongPointerHover(interactionSource)
                            .clickable(interactionSource = interactionSource, indication = null, role = Role.Button) {
                                if (stop.stationIndex >= 0) onSelectStation(stop.stationIndex)
                            }
                            .padding(horizontal = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Canvas(
                            modifier = Modifier
                                .width(18.dp)
                                .fillMaxHeight(),
                        ) {
                            val cx = size.width / 2f
                            val cy = size.height / 2f
                            val spineColor = accent.copy(alpha = 0.85f)
                            val strokeW = 3.5.dp.toPx()
                            if (!isFirst) {
                                drawLine(spineColor, Offset(cx, 0f), Offset(cx, cy), strokeWidth = strokeW)
                            }
                            if (!isLast) {
                                drawLine(spineColor, Offset(cx, cy), Offset(cx, size.height), strokeWidth = strokeW)
                            }
                            drawCircle(
                                color = c.surfaceCard,
                                radius = if (hasTrain) 7.5.dp.toPx() else 5.5.dp.toPx(),
                                center = Offset(cx, cy),
                            )
                            drawCircle(
                                color = if (hasTrain) c.accentGoldCta else accent,
                                radius = if (hasTrain) 5.5.dp.toPx() else 4.dp.toPx(),
                                center = Offset(cx, cy),
                            )
                        }

                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .padding(vertical = 7.dp),
                            verticalArrangement = Arrangement.spacedBy(2.dp),
                        ) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    text = stationName,
                                    color = c.textPrimary,
                                    style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                                    maxLines = policy.titleMaxLines,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f, fill = false),
                                )
                                if (stop.otherLineCount > 0) {
                                    Text(
                                        text = pluralStringResource(R.plurals.line_stop_transfer_fmt, stop.otherLineCount, stop.otherLineCount),
                                        color = c.accentTeal,
                                        style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
                                        maxLines = 1,
                                        softWrap = false,
                                    )
                                }
                            }
                            Text(
                                text = stringResource(R.string.line_stop_waiting_fmt, stop.waitingForLine.toInt()),
                                color = c.textTertiary,
                                style = AlongTheme.typography.microLabel,
                                maxLines = 1,
                            )
                        }

                        Column(
                            modifier = Modifier.padding(vertical = 7.dp),
                            horizontalAlignment = Alignment.End,
                        ) {
                            if (hasTrain || stop.nextArrivalEtaSeconds >= 0L) {
                                val etaText = formatEtaCountdown(
                                    etaSeconds = stop.nextArrivalEtaSeconds.coerceAtLeast(0L),
                                    atPlatform = hasTrain,
                                )
                                Text(
                                    text = etaText,
                                    color = if (hasTrain) c.accentGoldText else c.statusGreen,
                                    style = AlongTheme.typography.chipLabel,
                                    maxLines = 1,
                                    softWrap = false,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

/**
 * Decision 1715: the line's train diagram, reading the 10 Hz frame here only,
 * so the rest of the line detail does not recompose each tick.
 */
@Composable
private fun LineDiagramLeaf(
    detail: LineDetail,
    stations: List<StationPlace>,
    accent: Color,
    frameFlow: StateFlow<WorldFrame?>,
    trainLinesFlow: StateFlow<Map<Long, Int>>,
    followedTrainFlow: StateFlow<TrainFollowState?>,
    region: AdvisorRailRegion? = null,
    lines: List<LineSummary> = emptyList(),
) {
    val frame by frameFlow.collectAsStateWithLifecycle()
    val trainLines by trainLinesFlow.collectAsStateWithLifecycle()
    val followed by followedTrainFlow.collectAsStateWithLifecycle()
    val line = detail.summary
    val stops = remember(detail.stops, stations) {
        detail.stops.map { stop ->
            val station = stations.getOrNull(stop.stationIndex)
            DiagramStopInput(
                name = station?.name ?: "#${stop.stationIndex + 1}",
                stationIndex = stop.stationIndex,
                x = station?.sceneX ?: 0f,
                z = station?.sceneZ ?: 0f,
            )
        }
    }
    val liveFrame = frame
    val diagram = remember(stops, liveFrame, trainLines, followed, line) {
        val trains = if (liveFrame == null) {
            emptyList()
        } else {
            LineDiagramMath.trainsOnLine(liveFrame.trains3d, liveFrame.train3dCount, line.index) { id ->
                TrainLineBadgeResolver.lineIndexOf(id, followed, trainLines)
            }
        }
        LineDiagramMath.build(
            stops = stops,
            timeOfDaySeconds = liveFrame?.timeOfDaySeconds ?: 0.0,
            headwayMinutes = line.headwayMinutes,
            speedKmh = LineDiagramMath.nominalSpeedKmh(line.isHighSpeed),
            trains = trains,
            // A line closed now shows its stations and trains, no cadence.
            drawCadence = line.isOpenNow && (line.headwayMinutes > 0L || line.activeTrains > 0),
        )
    }
    // Decision 1724: the diagram's service diagnostics (decision 1620) above the chart.
    val locale = rememberUiLocale()
    val inService = line.isOpenNow && (line.headwayMinutes > 0L || line.activeTrains > 0)
    val anomalies = remember(diagram, stops, line, region, locale) {
        DiagramAnomalyPresenter.present(
            diagram = diagram,
            stops = stops,
            headwayMinutes = line.headwayMinutes,
            speedKmh = LineDiagramMath.nominalSpeedKmh(line.isHighSpeed),
            inService = inService,
            nowSeconds = liveFrame?.seconds ?: 0L,
            timeOfDaySeconds = liveFrame?.timeOfDaySeconds ?: 0.0,
            isRing = line.isRing,
            isFreight = line.isFreight,
            region = region,
            language = OperationalAdvisorLanguage.of(locale.language),
        )
    }
    DiagramAnomalyBanner(state = anomalies)
    LineDiagramView(diagram = diagram, lineName = line.name, lineColor = accent)
    // Decision 1727: beneath the chart, the next overtake where a faster service shares the line's stops.
    val overtake = remember(liveFrame, trainLines, followed, line, lines, stops, locale) {
        if (liveFrame == null) {
            null
        } else {
            OvertakeLoopPriorityPresenter.present(
                line = line,
                lines = lines,
                stops = stops,
                trains = FrameTrainRows.read(liveFrame.trains3d, liveFrame.train3dCount),
                lineOf = { id -> TrainLineBadgeResolver.lineIndexOf(id, followed, trainLines) },
                timeOfDaySeconds = liveFrame.timeOfDaySeconds,
                platformCounts = emptyMap(),
                language = OperationalAdvisorLanguage.of(locale.language),
            )
        }
    }
    overtake?.let { OvertakeLoopPriorityCard(report = it) }
}

/**
 * Decision 1729: the line's terminus turnaround card. The 10 Hz frame is read
 * only for the line's longest formation, so the card recomposes when that
 * changes, not every tick.
 */
@Composable
private fun TimetableTurnaroundLeaf(
    line: LineSummary,
    terminusName: String,
    frameFlow: StateFlow<WorldFrame?>,
    trainLinesFlow: StateFlow<Map<Long, Int>>,
    followedTrainFlow: StateFlow<TrainFollowState?>,
    region: AdvisorRailRegion?,
) {
    val frameState = frameFlow.collectAsStateWithLifecycle()
    val trainLinesState = trainLinesFlow.collectAsStateWithLifecycle()
    val followedState = followedTrainFlow.collectAsStateWithLifecycle()
    val cars by remember(line.index) {
        derivedStateOf {
            frameState.value?.let { frame ->
                TimetableTurnaroundPresenter.cars(line, FrameTrainRows.read(frame.trains3d, frame.train3dCount)) { id ->
                    TrainLineBadgeResolver.lineIndexOf(id, followedState.value, trainLinesState.value)
                }
            }
        }
    }
    val locale = rememberUiLocale()
    val turnaround = remember(line, terminusName, cars, region, locale) {
        TimetableTurnaroundPresenter.present(line, terminusName, cars, region, OperationalAdvisorLanguage.of(locale.language))
    }
    turnaround?.let { TimetableTurnaroundCard(state = it) }
}

/**
 * Decision 1734: the line's capacity card, and for a freight line decision
 * 1731's tonnage card, then the signalling card on the line's longest gap.
 * The 10 Hz frame is read only for the line's longest formation, as
 * [TimetableTurnaroundLeaf] does.
 */
@Composable
private fun LineSpecialAdvisorsLeaf(
    detail: LineDetail,
    stations: List<StationPlace>,
    frameFlow: StateFlow<WorldFrame?>,
    trainLinesFlow: StateFlow<Map<Long, Int>>,
    followedTrainFlow: StateFlow<TrainFollowState?>,
    region: AdvisorRailRegion?,
) {
    val line = detail.summary
    val c = AlongTheme.colors
    val locale = rememberUiLocale()
    val language = OperationalAdvisorLanguage.of(locale.language)
    val frameState = frameFlow.collectAsStateWithLifecycle()
    val trainLinesState = trainLinesFlow.collectAsStateWithLifecycle()
    val followedState = followedTrainFlow.collectAsStateWithLifecycle()
    val cars by remember(line.index) {
        derivedStateOf {
            frameState.value?.let { frame ->
                TimetableTurnaroundPresenter.cars(line, FrameTrainRows.read(frame.trains3d, frame.train3dCount)) { id ->
                    TrainLineBadgeResolver.lineIndexOf(id, followedState.value, trainLinesState.value)
                }
            }
        }
    }
    val located = remember(detail.stops, stations) { detail.stops.mapNotNull { stations.getOrNull(it.stationIndex) } }

    // Decision 1741: GameCore's journey of the line and its freight loads when the world gives them.
    val live = liveAdvisorTelemetry()
    val liveCapacity = LiveAdvisorInputs.lineCapacity(line, live?.lineCapacity)
    val capacity = remember(line, located, liveCapacity) {
        LineCapacityPresenter.present(line, located.map { it.name }, liveCapacity)
    }
    capacity?.let { LineCapacityCard(state = it) }

    val liveFreight = LiveAdvisorInputs.freightLine(line, live?.airFreight)
    val freight = remember(line, cars, region, locale, liveFreight) {
        LineSpecialAdvisorInputs.freight(line, cars, region, liveFreight)?.let { FreightTonnagePresenter.present(it, language) }
    }
    if (freight != null && freight != FreightTonnageCardState.Hidden) {
        FreightTonnageShuntingCard(state = freight)
        AdvisorCaption(
            stringResource(if (liveFreight != null) R.string.live_freight_note else R.string.freight_cargo_assumed),
            c.textTertiary,
        )
    }

    val signal = remember(located, region, locale) {
        val corridor = LineSpecialAdvisorInputs.signalCorridor(located.map { it.sceneX to it.sceneZ }, region)
        DegradedSignalPresenter.present(corridor, language)
    }
    if (signal != DegradedSignalCardState.Hidden) {
        DegradedSignalSingleTrackCard(state = signal)
        AdvisorCaption(stringResource(R.string.signal_corridor_assumed), c.textTertiary)
    }
}

@Composable
fun StationPanelLeaf(
    stationDetailFlow: StateFlow<StationDetail?>,
    linesFlow: StateFlow<List<LineSummary>>,
    stations: List<StationPlace>,
    selectedStationIndex: Int?,
    onSelectStation: (Int?) -> Unit,
    onOpenLine: (Int) -> Unit,
    onFocusStation3D: (StationPlace) -> Unit,
    onClose: () -> Unit,
    // Decision 1727: the game clock for the departure board's times, and the map's region; none follows Taiwan's.
    frameFlow: StateFlow<WorldFrame?> = EmptyDispatchFlows.frame,
    region: AdvisorRailRegion? = null,
    // Decision 2413: the shops are the management game's; none shows no card of them.
    economyFlow: StateFlow<WorldEconomySummary?> = EmptyDispatchFlows.economy,
    // Decision 2441: building, upgrading and demolishing them, and what became of it.
    feedbackFlow: StateFlow<InteractiveActionFeedback?> = EmptyDispatchFlows.feedback,
    onStationCommerce: (StationCommerceRequest) -> Unit = {},
    onExpandStation: (StationExpansionRequest) -> Unit = {},
    onDismissFeedback: () -> Unit = {},
) {
    val detail by stationDetailFlow.collectAsStateWithLifecycle()
    val economy by economyFlow.collectAsStateWithLifecycle()
    val lines by linesFlow.collectAsStateWithLifecycle()

    val activeDetail = detail?.takeIf { selectedStationIndex != null && it.stationIndex == selectedStationIndex }
    if (selectedStationIndex != null && activeDetail != null) {
        StationDetailContent(
            detail = activeDetail,
            lines = lines,
            stations = stations,
            onBackToList = { onSelectStation(null) },
            onOpenLine = onOpenLine,
            onFocus3D = {
                stations.getOrNull(activeDetail.stationIndex)?.let(onFocusStation3D)
            },
            onClose = onClose,
            frameFlow = frameFlow,
            region = region,
            economy = economy,
            feedbackFlow = feedbackFlow,
            onStationCommerce = onStationCommerce,
            onExpandStation = onExpandStation,
            onDismissFeedback = onDismissFeedback,
        )
    } else {
        StationDirectoryList(
            stations = stations,
            onSelectStation = { idx -> onSelectStation(idx) },
            onClose = onClose,
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun StationDirectoryList(
    stations: List<StationPlace>,
    onSelectStation: (Int) -> Unit,
    onClose: () -> Unit,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    var passengerOnly by remember { mutableStateOf(true) }
    val filtered = remember(stations, passengerOnly) {
        if (passengerOnly) stations.filter { !it.isDepot } else stations
    }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        PanelHeader(
            glyph = AlongGlyph.Station,
            title = stringResource(R.string.panel_stations_title),
            subtitle = stringResource(R.string.panel_stations_subtitle),
            onClose = onClose,
        )

        if (stations.isEmpty()) {
            Text(
                text = stringResource(R.string.stations_empty_state),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
            return
        }

        // Decision 1406: the two filters wrap instead of running off narrow cards.
        FlowRow(
            modifier = Modifier.selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            FilterPill(
                label = "${stringResource(R.string.stations_filter_passenger)} (${stations.count { !it.isDepot }})",
                selected = passengerOnly,
                onClick = { passengerOnly = true },
            )
            FilterPill(
                label = "${stringResource(R.string.stations_filter_all)} (${stations.size})",
                selected = !passengerOnly,
                onClick = { passengerOnly = false },
            )
        }

        Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
            filtered.forEach { st ->
                val interactionSource = remember(st.index) { MutableInteractionSource() }
                val hovered by interactionSource.collectIsHoveredAsState()

                Surface(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = MIN_TOUCH_TARGET_DP)
                        .clip(RoundedCornerShape(10.dp))
                        .alongPointerHover(interactionSource)
                        .clickable(interactionSource = interactionSource, indication = null, role = Role.Button) {
                            onSelectStation(st.index)
                        },
                    shape = RoundedCornerShape(10.dp),
                    color = if (hovered) c.accentTeal.copy(alpha = 0.08f).compositeOver(c.surfaceInset) else c.surfaceInset,
                    border = BorderStroke(1.dp, if (hovered) c.accentTeal.copy(alpha = 0.65f) else c.divider),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Row(
                            modifier = Modifier.weight(1f).padding(end = 6.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(28.dp)
                                    .background(
                                        color = if (st.isDepot) c.surfaceChip else c.badgeStationGold,
                                        shape = RoundedCornerShape(7.dp),
                                    )
                                    .border(
                                        width = 1.dp,
                                        color = if (st.isDepot) c.borderStrong else c.badgeStationInk,
                                        shape = RoundedCornerShape(7.dp),
                                    ),
                                contentAlignment = Alignment.Center,
                            ) {
                                AlongGlyphIcon(
                                    glyph = if (st.isDepot) AlongGlyph.Wrench else AlongGlyph.Station,
                                    tint = if (st.isDepot) c.textSecondary else c.badgeStationInk,
                                    size = 15.dp,
                                )
                            }
                            Column {
                                Text(
                                    text = st.name,
                                    color = c.textPrimary,
                                    style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                                    maxLines = policy.titleMaxLines,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    text = stringResource(
                                        if (st.isDepot) R.string.station_kind_depot else R.string.station_kind_passenger,
                                    ),
                                    color = c.textTertiary,
                                    style = AlongTheme.typography.microLabel,
                                )
                            }
                        }
                        AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = c.textTertiary, size = 14.dp)
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun StationDetailContent(
    detail: StationDetail,
    lines: List<LineSummary>,
    stations: List<StationPlace>,
    onBackToList: () -> Unit,
    onOpenLine: (Int) -> Unit,
    onFocus3D: () -> Unit,
    onClose: () -> Unit,
    frameFlow: StateFlow<WorldFrame?> = EmptyDispatchFlows.frame,
    region: AdvisorRailRegion? = null,
    economy: WorldEconomySummary? = null,
    feedbackFlow: StateFlow<InteractiveActionFeedback?> = EmptyDispatchFlows.feedback,
    onStationCommerce: (StationCommerceRequest) -> Unit = {},
    onExpandStation: (StationExpansionRequest) -> Unit = {},
    onDismissFeedback: () -> Unit = {},
) {
    val c = AlongTheme.colors
    val locale = rememberUiLocale()
    val policy = rememberPanelLayoutPolicy()
    val feedback by feedbackFlow.collectAsStateWithLifecycle()

    Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
        // Back + Close bar
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            BackChip(
                label = stringResource(R.string.stations_back_to_list),
                onClick = onBackToList,
            )
            AlongHudIconTile(
                glyph = AlongGlyph.Close,
                contentDescription = stringResource(R.string.action_close),
                circular = true,
                elevated = false,
                tileSize = 32.dp,
                onClick = onClose,
            )
        }

        // Station header badge + operation mode pill (the pill drops under the
        // name in narrow cards and at large font scales, decision 1406)
        val (opLabel, opTone) = when (detail.operationMode) {
            StationOperationKind.NORMAL_FLOW -> stringResource(R.string.station_op_normal) to StatusTone.ON_TIME
            StationOperationKind.FLOW_CONTROL -> stringResource(R.string.station_op_flow_control) to StatusTone.WARNING
            StationOperationKind.CLOSED -> stringResource(R.string.station_op_closed) to StatusTone.DELAY
        }
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            leading = { leadingModifier ->
            Row(
                modifier = leadingModifier,
                horizontalArrangement = Arrangement.spacedBy(9.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .background(
                            color = if (detail.isDepot) c.surfaceChip else c.badgeStationGold,
                            shape = RoundedCornerShape(9.dp),
                        )
                        .border(
                            width = 1.5.dp,
                            color = if (detail.isDepot) c.borderStrong else c.badgeStationInk,
                            shape = RoundedCornerShape(9.dp),
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    AlongGlyphIcon(
                        glyph = if (detail.isDepot) AlongGlyph.Wrench else AlongGlyph.Station,
                        tint = if (detail.isDepot) c.textPrimary else c.badgeStationInk,
                        size = 18.dp,
                    )
                }
                Column {
                    Text(
                        text = detail.name,
                        color = c.textPrimary,
                        style = AlongTheme.typography.panelTitle,
                        maxLines = policy.titleMaxLines,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = when {
                            detail.isDepot -> stringResource(R.string.station_kind_depot)
                            detail.isSignal -> stringResource(R.string.station_kind_signal)
                            else -> stringResource(R.string.station_kind_passenger)
                        },
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                    )
                }
            }
            },
        ) {
            AlongStatusBadge(text = opLabel, tone = opTone)
        }

        // Primary CTA: One-tap 3D camera focus onto this station
        AlongActionButton(
            text = stringResource(R.string.station_focus_3d_action),
            style = CtaStyle.GOLD,
            leadingGlyph = AlongGlyph.Camera3D,
            modifier = Modifier.fillMaxWidth(),
            onClick = onFocus3D,
        )
        // Decision 1853: the station that has a cutaway of its own.
        LocalOpenStationCutaway.current?.takeIf { hasStationCutaway(detail.name) }?.let { open ->
            AlongActionButton(
                text = stringResource(R.string.station_cutaway_open),
                style = CtaStyle.SECONDARY,
                leadingGlyph = AlongGlyph.Layers,
                modifier = Modifier.fillMaxWidth(),
                onClick = open,
            )
        }

        // Decision 2504: live signal waits, deadlocks and held departures at or bound for this station.
        val signalHost = LocalLiveSignalAlerts.current
        val signalSnapshot = signalHost?.snapshotFlow?.collectAsStateWithLifecycle()?.value
        val stationSignalSummary = remember(signalSnapshot, detail.stationId, stations, lines) {
            SignalAlertPresenter.summarizeForStation(signalSnapshot, detail.stationId, stations, lines)
        }
        if (stationSignalSummary != null && signalHost != null) {
            SignalAlertSummaryCard(
                summary = stationSignalSummary,
                onFocusAlert = signalHost.onFocusAlert,
            )
        }

        // 2x2 Metrics strip
        val cap = detail.capacity.coerceAtLeast(1L)
        val waitProgress = (detail.waitingCount.toFloat() / cap.toFloat()).coerceIn(0f, 1f)
        MetricPair(columns = policy.metricColumns) { tileModifier ->
            AlongMetricTile(
                label = stringResource(R.string.station_metric_waiting),
                value = formatIntegerCount(detail.waitingCount, locale),
                valueColor = if (waitProgress >= 0.85f) c.statusOrange else c.textPrimary,
                progress = waitProgress,
                progressColor = if (waitProgress >= 0.85f) c.statusOrange else c.accentTeal,
                modifier = tileModifier,
            )
            AlongMetricTile(
                label = stringResource(R.string.station_metric_platforms),
                value = detail.platformCount.toString(),
                modifier = tileModifier,
            )
        }

        MetricPair(columns = policy.metricColumns) { tileModifier ->
            AlongMetricTile(
                label = stringResource(R.string.station_metric_today_flow),
                value = formatIntegerCount(detail.todayBoarded + detail.todayAlighted, locale),
                valueColor = c.accentTeal,
                modifier = tileModifier,
            )
            AlongMetricTile(
                label = stringResource(R.string.station_metric_capacity),
                value = formatIntegerCount(detail.capacity, locale),
                modifier = tileModifier,
            )
        }

        // Serving Lines chips (tapping drills directly into that line's detail)
        Text(
            text = stringResource(R.string.station_serving_lines_heading),
            color = c.textSecondary,
            style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
        )
        if (detail.servingLineIndices.isEmpty()) {
            Text(
                text = stringResource(R.string.station_no_lines),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        } else {
            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                detail.servingLineIndices.forEach { lineIdx ->
                    val line = lines.getOrNull(lineIdx) ?: return@forEach
                    val accent = lineAccentColor(line, c.accentTeal)
                    val interactionSource = remember(lineIdx) { MutableInteractionSource() }
                    val hovered by interactionSource.collectIsHoveredAsState()

                    Surface(
                        modifier = Modifier
                            .heightIn(min = MIN_TOUCH_TARGET_DP)
                            .clip(RoundedCornerShape(9.dp))
                            .alongPointerHover(interactionSource)
                            .clickable(interactionSource = interactionSource, indication = null, role = Role.Button) {
                                onOpenLine(line.index)
                            },
                        shape = RoundedCornerShape(9.dp),
                        color = if (hovered) accent.copy(alpha = 0.14f).compositeOver(c.surfaceInset) else c.surfaceInset,
                        border = BorderStroke(1.dp, if (hovered) accent else c.divider),
                    ) {
                        Row(
                            // Fills the 48 dp chip height so the content stays centred.
                            modifier = Modifier
                                .heightIn(min = MIN_TOUCH_TARGET_DP)
                                .padding(horizontal = 8.dp, vertical = 5.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            AlongLineBadge(code = lineCodeLabel(line), color = accent, compact = true)
                            Text(
                                text = line.name,
                                color = c.textPrimary,
                                style = AlongTheme.typography.chipLabel,
                                maxLines = policy.titleMaxLines,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            }
        }

        // Decision 1727: a high-speed station's LED departure board. The clock is read once
        // per refresh of the station's trains, so the 10 Hz frame does not recompose the panel.
        val boardClock = remember(detail) { frameFlow.value?.seconds }
        val board = remember(detail, lines, stations, boardClock, region, locale) {
            StationDepartureBoardPresenter.present(
                detail, lines, stations, boardClock, region, OperationalAdvisorLanguage.of(locale.language),
            )
        }
        board?.let {
            StationLedDepartureBoardCard(board = it, stationKey = detail.stationIndex, showClock = boardClock != null)
        }

        // Decision 1729: today's holiday or weekend, or the next holiday, for the station's busiest line (decision 1622).
        val holidayDay = boardClock?.let { StationHolidayOpsPresenter.dayOf(it) }
        val holiday = remember(detail, lines, holidayDay, region, locale) {
            StationHolidayOpsPresenter.present(detail, lines, holidayDay, region, OperationalAdvisorLanguage.of(locale.language))
        }
        holiday?.let { StationHolidayOpsCard(state = it) }

        // Decision 1734: one door's dwell at the next train, wider or with doors on both sides (iOS decision 1314).
        // Decision 1741: the station's own next train and waiting riders when the world gives them.
        val liveDwell = liveAdvisorTelemetry()?.stationDwell
        val dwell = remember(detail, liveDwell) { StationDwellPresenter.present(detail, liveDwell) }
        dwell?.let { StationDwellCard(state = it) }

        // Live PIDS Upcoming Arrivals
        Text(
            text = stringResource(R.string.station_pids_heading),
            color = c.textSecondary,
            style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
        )
        if (detail.arrivals.isEmpty()) {
            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(10.dp),
                color = c.surfaceInset,
                border = BorderStroke(1.dp, c.divider),
            ) {
                Text(
                    text = stringResource(R.string.station_pids_empty),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    modifier = Modifier.padding(10.dp),
                )
            }
        } else {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                detail.arrivals.forEach { arr ->
                    // Decision 1421: the arriving train's own line, or its number when it has none.
                    val badge = TrainLineBadgeResolver.resolve(arr.trainId, arr.lineIndex, lines)
                    val destName = stations.getOrNull(arr.destStationIndex)?.name
                    val loadPct = ((arr.loadPermille + 5L) / 10L).toInt().coerceIn(0, 999)
                    val delayMins = (arr.latenessSeconds / 60L).toInt()

                    Surface(
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(10.dp),
                        color = c.surfaceInset,
                        border = BorderStroke(1.dp, c.divider),
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Row(
                                modifier = Modifier.weight(1f).padding(end = 8.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                AlongTrainBadge(badge = badge)
                                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(
                                        text = if (destName != null) {
                                            stringResource(R.string.station_pids_to_fmt, destName)
                                        } else {
                                            stringResource(R.string.train_item_label, arr.trainId.toInt())
                                        },
                                        color = c.textPrimary,
                                        style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                                        maxLines = policy.titleMaxLines,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Text(
                                        text = pluralStringResource(R.plurals.station_pids_cars_fmt, arr.cars, arr.cars, loadPct),
                                        color = c.textTertiary,
                                        style = AlongTheme.typography.microLabel,
                                        maxLines = 1,
                                    )
                                }
                            }

                            Column(horizontalAlignment = Alignment.End) {
                                val etaText = if (arr.isAtStation) {
                                    stringResource(R.string.station_pids_at_platform)
                                } else {
                                    formatEtaCountdown(arr.etaSeconds, atPlatform = false)
                                }
                                Text(
                                    text = etaText,
                                    color = if (arr.isAtStation) c.accentGoldText else c.statusGreen,
                                    style = AlongTheme.typography.chipLabel,
                                    maxLines = 1,
                                    softWrap = false,
                                )
                                if (delayMins >= 1) {
                                    Text(
                                        text = stringResource(R.string.station_pids_delayed_fmt, delayMins),
                                        color = if (delayMins >= 5) c.statusRed else c.statusOrange,
                                        style = AlongTheme.typography.microLabel,
                                        maxLines = 1,
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        // Decision 2515: the room to wait, before the shops as on iOS; where there is no card, the facilities name the level.
        val expansion = remember(detail, economy) { StationExpansionDetail.of(detail, economy) }
        expansion?.let {
            StationExpansionDetailCard(it, OperationalAdvisorLanguage.of(locale.language), onRequest = onExpandStation) {
                ActionFeedbackBanner(feedback = feedback, allowedKinds = EXPANSION_FEEDBACK_KINDS, onDismiss = onDismissFeedback)
            }
        }

        // Decision 2413: the shops' own card; where there is none, their level stands among the facilities.
        val commerce = remember(detail, economy) { StationCommerceDetail.of(detail, economy) }
        commerce?.let {
            StationCommerceDetailCard(it, OperationalAdvisorLanguage.of(locale.language), onRequest = onStationCommerce) {
                ActionFeedbackBanner(feedback = feedback, allowedKinds = COMMERCE_FEEDBACK_KINDS, onDismiss = onDismissFeedback)
            }
        }

        // Decision 2527: the station's freight yard, once the game provides LocalContractsFreight.
        StationFreightLeaf(stationId = detail.stationId, stationName = detail.name, economy = economy)

        // Facilities & Flow Summary
        Text(
            text = stringResource(R.string.station_facility_heading),
            color = c.textSecondary,
            style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
        )
        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(10.dp),
            color = c.surfaceInset,
            border = BorderStroke(1.dp, c.divider),
        ) {
            Column(
                modifier = Modifier.padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                val expLabel = when (detail.expansionLevel) {
                    1 -> stringResource(R.string.station_expansion_concourse)
                    2 -> stringResource(R.string.station_expansion_hall)
                    else -> stringResource(R.string.station_expansion_none)
                }
                val comLabel = when (detail.commerceLevel) {
                    1 -> stringResource(R.string.station_commerce_store)
                    2 -> stringResource(R.string.station_commerce_arcade)
                    3 -> stringResource(R.string.station_commerce_mall)
                    else -> stringResource(R.string.station_commerce_none)
                }
                if (expansion == null) {
                    FinanceKeyValueRow(
                        label = stringResource(R.string.station_expansion_label),
                        value = expLabel,
                        valueColor = c.textPrimary,
                    )
                }
                if (commerce == null) {
                    FinanceKeyValueRow(
                        label = stringResource(R.string.station_commerce_label),
                        value = comLabel,
                        valueColor = c.textPrimary,
                    )
                }
                Text(
                    text = stringResource(
                        R.string.station_flow_breakdown_fmt,
                        detail.todayBoarded,
                        detail.todayAlighted,
                        detail.todayTransferred,
                    ),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                )
            }
        }
    }
}

/**
 * Decision 1715: the train list's Fleet Overview tab (iOS `FleetOverviewSheet`):
 * the network's fleet size, trains in service, the share moving and the lines
 * with trains, then a card per line. Tapping a card lists that line's trains;
 * Follow follows its first moving train.
 *
 * Decision 1962: the figures are the status filters' own ([statusCounts]), the
 * trains off the track with them, so a figure and the pill over it never differ.
 */
@Composable
internal fun FleetOverviewContent(
    overview: FleetOverview,
    lines: List<LineSummary>,
    statusCounts: FleetStatusCounts,
    onShowLineTrains: (Int) -> Unit,
    onFollowTrain: (Long) -> Unit,
    // Decision 1727: the frame for each formation's length, and the map's region; none follows Taiwan's.
    frameFlow: StateFlow<WorldFrame?> = EmptyDispatchFlows.frame,
    region: AdvisorRailRegion? = null,
) {
    val c = AlongTheme.colors
    val locale = rememberUiLocale()
    val policy = rememberPanelLayoutPolicy()

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        MetricPair(columns = policy.metricColumns) { tileModifier ->
            AlongMetricTile(
                label = stringResource(R.string.fleet_size),
                value = formatIntegerCount(statusCounts.all.toLong(), locale),
                modifier = tileModifier,
            )
            AlongMetricTile(
                label = stringResource(R.string.fleet_in_service),
                value = "${statusCounts.running} / ${statusCounts.all}",
                valueColor = c.statusGreen,
                modifier = tileModifier,
            )
        }
        MetricPair(columns = policy.metricColumns) { tileModifier ->
            AlongMetricTile(
                label = stringResource(R.string.fleet_utilization),
                value = "${FleetOverviewMath.percent(statusCounts.running, statusCounts.all)}%",
                progress = FleetOverviewMath.utilization(statusCounts.running, statusCounts.all),
                modifier = tileModifier,
            )
            AlongMetricTile(
                label = stringResource(R.string.fleet_active_lines),
                value = "${overview.activeLines} / ${overview.lines.size}",
                modifier = tileModifier,
            )
        }

        if (overview.lines.isEmpty() && overview.unassignedTrainIds.isEmpty()) {
            Text(
                text = stringResource(R.string.lines_empty_state),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
                modifier = Modifier.padding(vertical = 8.dp),
            )
            return
        }

        // Decision 1727: the fleet's supply systems and the region's power boundaries. Lengths are
        // read from the frame once per overview, not each tick.
        val traction = remember(overview, lines, region, locale) {
            val frame = frameFlow.value
            val rows = frame?.let { FrameTrainRows.read(it.trains3d, it.train3dCount) } ?: emptyList()
            TractionPowerPresenter.present(overview, lines, rows, region, OperationalAdvisorLanguage.of(locale.language))
        }
        traction?.let {
            TractionPowerSummaryCard(
                report = it,
                title = TractionPowerNeutralSectionAdvisor.title(OperationalAdvisorLanguage.of(locale.language)),
            )
        }

        // Decision 1734: a bus body's height, stop time and day on an example route (iOS decision 1409).
        BusOperatingCard(region = region)

        overview.lines.forEach { summary ->
            val line = lines.firstOrNull { it.index == summary.lineIndex }
            FleetLineCard(
                summary = summary,
                accent = line?.let { lineAccentColor(it, c.accentTeal) } ?: c.accentTeal,
                onShowTrains = { onShowLineTrains(summary.lineIndex) },
                onFollow = summary.followTargetId?.let { id -> { onFollowTrain(id) } },
            )
        }
        if (overview.unassignedTrainIds.isNotEmpty()) {
            val ids = overview.unassignedTrainIds
            FleetLineCard(
                summary = FleetLineSummary(
                    lineIndex = FleetOverviewMath.FILTER_NO_LINE,
                    lineId = -1L,
                    name = stringResource(R.string.fleet_line_unknown),
                    code = "—",
                    colorRgb = -1,
                    totalTrains = ids.size,
                    movingTrains = overview.unassignedMovingTrains,
                    stoppedTrains = ids.size - overview.unassignedMovingTrains,
                    trainIds = ids,
                ),
                accent = c.textTertiary,
                onShowTrains = { onShowLineTrains(FleetOverviewMath.FILTER_NO_LINE) },
                onFollow = ids.firstOrNull()?.let { id -> { onFollowTrain(id) } },
            )
        }
    }
}

@Composable
private fun FleetLineCard(
    summary: FleetLineSummary,
    accent: Color,
    onShowTrains: () -> Unit,
    onFollow: (() -> Unit)?,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val interactionSource = remember(summary.lineIndex) { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val hasTrains = summary.totalTrains > 0
    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .clip(RoundedCornerShape(10.dp))
            .alongPointerHover(interactionSource)
            .clickable(interactionSource = interactionSource, indication = null, role = Role.Button, onClick = onShowTrains),
        shape = RoundedCornerShape(10.dp),
        color = if (hovered) accent.copy(alpha = 0.08f).compositeOver(c.surfaceInset) else c.surfaceInset,
        border = BorderStroke(1.dp, if (hovered) accent.copy(alpha = 0.65f) else c.divider),
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 9.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            AlongAdaptiveRow(
                stacked = policy.stackTrailingContent,
                leading = { leadingModifier ->
                    Row(
                        modifier = leadingModifier,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        AlongLineBadge(code = summary.code, color = accent)
                        Text(
                            text = summary.name,
                            color = c.textPrimary,
                            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                            maxLines = policy.titleMaxLines,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                },
            ) {
                if (onFollow != null) {
                    AlongActionButton(
                        text = stringResource(R.string.train_follow_action),
                        style = CtaStyle.SECONDARY,
                        leadingGlyph = AlongGlyph.Target,
                        onClick = onFollow,
                    )
                } else {
                    AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = c.textTertiary, size = 14.dp)
                }
            }
            val countText = if (hasTrains) {
                pluralStringResource(R.plurals.trains_compact, summary.totalTrains, summary.totalTrains, summary.movingTrains)
            } else {
                stringResource(R.string.fleet_line_no_trains)
            }
            Text(
                text = countText,
                color = if (hasTrains) c.textSecondary else c.textTertiary,
                style = AlongTheme.typography.microLabel,
                maxLines = policy.bodyMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
            if (hasTrains) {
                AlongMeterBar(
                    fraction = FleetOverviewMath.utilization(summary.movingTrains, summary.totalTrains),
                    fillColor = accent,
                    trackColor = c.divider,
                )
            }
        }
    }
}

/**
 * Decision 1715: which line's trains the train list shows: all lines, then
 * each line with trains on the track (and trains of no known line when there
 * are any).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun TrainListLineFilter(
    overview: FleetOverview,
    selectedLine: Int?,
    onSelectLine: (Int?) -> Unit,
) {
    FlowRow(
        modifier = Modifier
            .fillMaxWidth()
            .selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        FilterPill(
            label = stringResource(R.string.fleet_filter_all),
            selected = selectedLine == null,
            onClick = { onSelectLine(null) },
        )
        overview.lines.filter { it.totalTrains > 0 || it.lineIndex == selectedLine }.forEach { line ->
            FilterPill(
                label = line.code,
                selected = selectedLine == line.lineIndex,
                onClick = { onSelectLine(line.lineIndex) },
            )
        }
        if (overview.unassignedTrainIds.isNotEmpty() || selectedLine == FleetOverviewMath.FILTER_NO_LINE) {
            FilterPill(
                label = stringResource(R.string.fleet_line_unknown),
                selected = selectedLine == FleetOverviewMath.FILTER_NO_LINE,
                onClick = { onSelectLine(FleetOverviewMath.FILTER_NO_LINE) },
            )
        }
    }
}

/** Decision 1962: what a status filter is called. */
@Composable
private fun fleetStatusLabel(filter: FleetStatusFilter): String = stringResource(
    when (filter) {
        FleetStatusFilter.ALL -> R.string.fleet_status_all
        FleetStatusFilter.RUNNING -> R.string.fleet_status_running
        FleetStatusFilter.DELAYED -> R.string.fleet_status_delayed
        FleetStatusFilter.DEPOT -> R.string.fleet_status_depot
    },
)

/**
 * Decision 1962 (iOS decision 1952): the status filters, each with how many
 * trains it shows. With [selected] they are one choice of four, and TalkBack
 * says which is chosen; with `null` (over the Fleet Overview, which they do
 * not narrow) each is a button that opens its list.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun FleetStatusFilterRow(
    counts: FleetStatusCounts,
    selected: FleetStatusFilter?,
    onSelect: (FleetStatusFilter) -> Unit,
) {
    val locale = rememberUiLocale()
    FlowRow(
        modifier = Modifier
            .fillMaxWidth()
            .then(if (selected != null) Modifier.selectableGroup() else Modifier),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        FleetStatusFilter.entries.forEach { filter ->
            FilterPill(
                label = stringResource(
                    R.string.fleet_status_count_fmt,
                    fleetStatusLabel(filter),
                    formatIntegerCount(counts[filter].toLong(), locale),
                ),
                selected = selected?.let { it == filter },
                onClick = { onSelect(filter) },
            )
        }
    }
}

/**
 * Decision 1962: why the train list is empty: no train has the status, or
 * none of this line's has ([narrowedByLine]); [onShowAll], when a filter is
 * on, takes every filter off.
 */
@Composable
internal fun FleetStatusEmpty(
    filter: FleetStatusFilter,
    narrowedByLine: Boolean,
    onShowAll: (() -> Unit)?,
) {
    val c = AlongTheme.colors
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            text = stringResource(
                if (narrowedByLine) {
                    R.string.fleet_filter_empty
                } else {
                    when (filter) {
                        FleetStatusFilter.ALL -> R.string.fleet_empty_all
                        FleetStatusFilter.RUNNING -> R.string.fleet_empty_running
                        FleetStatusFilter.DELAYED -> R.string.fleet_empty_delayed
                        FleetStatusFilter.DEPOT -> R.string.fleet_empty_depot
                    }
                },
            ),
            color = c.textSecondary,
            style = AlongTheme.typography.bodyCompact,
            modifier = Modifier.padding(vertical = 8.dp),
        )
        if (onShowAll != null) {
            AlongActionButton(
                text = stringResource(R.string.fleet_show_all),
                style = CtaStyle.SECONDARY,
                onClick = onShowAll,
            )
        }
    }
}

/** Decision 1970: the way from a line's page to the network overview, framing that line alone. */
@Composable
private fun ShowOnOverviewRow(lineName: String, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(10.dp)
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val description = stringResource(R.string.line_show_on_overview_a11y_fmt, lineName)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .clip(shape)
            .background(c.surfaceInset, shape)
            .border(1.dp, if (hovered) c.accentTeal else c.divider, shape)
            .alongPointerHover(interactionSource)
            .clickable(interactionSource = interactionSource, indication = null, role = Role.Button, onClick = onClick)
            .semantics(mergeDescendants = true) { contentDescription = description }
            .padding(horizontal = 10.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        AlongGlyphIcon(glyph = AlongGlyph.WholeView, tint = c.accentTeal, size = 16.dp)
        Text(
            text = stringResource(R.string.line_show_on_overview),
            color = c.textPrimary,
            style = AlongTheme.typography.chipLabel,
            modifier = Modifier.weight(1f).clearAndSetSemantics {},
        )
        AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = c.textTertiary, size = 14.dp)
    }
}

@Composable
private fun BackChip(
    label: String,
    onClick: () -> Unit,
) {
    val c = AlongTheme.colors
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val shape = RoundedCornerShape(999.dp)

    // Decision 1406: the compact chip is drawn inside a 48 dp touch target.
    AlongTouchTargetBox(
        onClick = onClick,
        role = Role.Button,
        interactionSource = interactionSource,
        modifier = Modifier.semantics(mergeDescendants = true) { contentDescription = label },
    ) {
        Box(
            modifier = Modifier
                .clip(shape)
                .background(
                    if (hovered) c.accentTeal.copy(alpha = 0.14f).compositeOver(c.surfaceInset) else c.surfaceInset,
                    shape,
                )
                .border(1.dp, if (hovered) c.accentTeal else c.divider, shape)
                .padding(horizontal = 10.dp, vertical = 5.dp),
        ) {
            Text(
                text = "‹ $label",
                color = if (hovered) c.accentTealOnTint else c.accentTeal,
                style = AlongTheme.typography.chipLabel,
                maxLines = 1,
                softWrap = false,
                modifier = Modifier.clearAndSetSemantics {},
            )
        }
    }
}

/** One choice of a group, or with [selected] `null` a plain button (decision 1962). */
@Composable
private fun FilterPill(
    label: String,
    selected: Boolean?,
    onClick: () -> Unit,
) {
    val c = AlongTheme.colors
    val chosen = selected == true
    val shape = RoundedCornerShape(8.dp)
    // Decision 1406: the compact pill is drawn inside a 48 dp touch target.
    AlongTouchTargetBox(
        onClick = onClick,
        role = if (selected != null) Role.RadioButton else Role.Button,
        modifier = if (selected != null) Modifier.semantics { this.selected = selected } else Modifier,
    ) {
        Box(
            modifier = Modifier
                .clip(shape)
                .background(if (chosen) c.accentTeal else c.surfaceInset, shape)
                .border(1.dp, if (chosen) c.accentTeal else c.divider, shape)
                .padding(horizontal = 10.dp, vertical = 5.dp),
        ) {
            Text(
                text = label,
                color = if (chosen) c.onAccentTeal else c.textSecondary,
                style = AlongTheme.typography.chipLabel,
                maxLines = 1,
                softWrap = false,
            )
        }
    }
}

@Composable
private fun MicroTag(text: String, color: Color) {
    val c = AlongTheme.colors
    Box(
        modifier = Modifier
            .background(color.copy(alpha = 0.14f), RoundedCornerShape(6.dp))
            .border(1.dp, color.copy(alpha = 0.35f), RoundedCornerShape(6.dp))
            .padding(horizontal = 6.dp, vertical = 2.dp),
    ) {
        Text(
            text = text,
            color = remember(color, c) { c.tagInk(color, alpha = 0.14f) },
            style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
            maxLines = 1,
        )
    }
}
