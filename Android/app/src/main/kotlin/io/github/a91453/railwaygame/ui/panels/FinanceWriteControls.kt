package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.os.ConfigurationCompat
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.AdvisorText
import io.github.a91453.railwaygame.EconomyDetail
import io.github.a91453.railwaygame.EconomyMode
import io.github.a91453.railwaygame.FareRules
import io.github.a91453.railwaygame.FinanceLedgerRow
import io.github.a91453.railwaygame.FinancePeriod
import io.github.a91453.railwaygame.FinanceReportRow
import io.github.a91453.railwaygame.FinanceReportRowKind
import io.github.a91453.railwaygame.FinanceStatementMode
import io.github.a91453.railwaygame.FinanceWritePresenter
import io.github.a91453.railwaygame.InteractiveActionFeedback
import io.github.a91453.railwaygame.LedgerEntry
import io.github.a91453.railwaygame.LoanQuoteGuard
import io.github.a91453.railwaygame.LoanStepQuoteCheck
import io.github.a91453.railwaygame.LoanStepQuoteSnapshot
import io.github.a91453.railwaygame.Money
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.RevolvingBorrowDisabledReason
import io.github.a91453.railwaygame.RevolvingRepayPreset
import io.github.a91453.railwaygame.TermLoanBlocked
import io.github.a91453.railwaygame.TermLoanContractRow
import io.github.a91453.railwaygame.TermLoanOffers
import io.github.a91453.railwaygame.TermLoanOptionRow
import io.github.a91453.railwaygame.TermLoanQuoteSnapshot
import io.github.a91453.railwaygame.TermLoanRepaymentSnapshot
import io.github.a91453.railwaygame.formatCompactMoney
import io.github.a91453.railwaygame.formatIntegerCount
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.AlongTouchTargetBox
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.StateFlow
import java.util.Locale

/*
 * Decision 2479: interactive controls and detailed statements for the Finance panel,
 * wired to Decision 2475's [EconomyBridge] via [GameSession]'s single GameCore thread.
 * Uses only [AlongTheme] tokens, >=48 dp touch targets, adaptive stacking at large font
 * scales, and stale-quote protection via [LoanQuoteGuard].
 */

/** Public handle carrying internal finance streams and command callbacks into [FinancePanelLeaf]. */
class FinanceWriteBindings internal constructor(
    internal val economyDetailFlow: StateFlow<EconomyDetail?>,
    internal val termLoanOffersFlow: StateFlow<TermLoanOffers?>,
    internal val feedbackFlow: StateFlow<InteractiveActionFeedback?>,
    internal val onRefreshDetail: () -> Unit,
    // Decision 2518: each with [EconomyDetail.worldEpoch] of the books it was pressed on.
    internal val onRequestTermLoanOffers: (principalCents: Long, worldEpoch: Long) -> Unit,
    internal val onSetFares: (FareRules, worldEpoch: Long) -> Unit,
    internal val onSetDayPass: (Money?, worldEpoch: Long) -> Unit,
    internal val onBorrowRevolving: (LoanStepQuoteSnapshot, worldEpoch: Long) -> Unit,
    internal val onRepayRevolving: (amount: Money, shownOwed: Money, worldEpoch: Long) -> Unit,
    internal val onTakeTermLoan: (TermLoanQuoteSnapshot, contractId: Long, worldEpoch: Long) -> Unit,
    internal val onRepayTermLoan: (TermLoanRepaymentSnapshot, worldEpoch: Long) -> Unit,
    internal val onDismissFeedback: () -> Unit,
)

@Composable
private fun rememberFinanceLocale(): Locale {
    val configuration = LocalConfiguration.current
    return ConfigurationCompat.getLocales(configuration).get(0) ?: Locale.ROOT
}

private fun advisorLanguageOf(locale: Locale): AdvisorLanguage = when (locale.language.lowercase(Locale.ROOT)) {
    "zh" -> AdvisorLanguage.TRADITIONAL_CHINESE
    "ja" -> AdvisorLanguage.JAPANESE
    else -> AdvisorLanguage.ENGLISH
}

@Composable
internal fun FinanceDetailLoadingCard(onRetry: () -> Unit) {
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.divider) {
        Text(
            text = stringResource(R.string.finance_detail_loading),
            color = c.textSecondary,
            style = AlongTheme.typography.microLabel,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        )
        AlongActionButton(
            text = stringResource(R.string.finance_detail_retry),
            style = CtaStyle.SECONDARY,
            modifier = Modifier.fillMaxWidth(),
            onClick = onRetry,
        )
    }
}

// region Overview: debt extension, 4-period statements, and recent ledger

@Composable
internal fun FinanceDebtAndPendingRows(
    detail: EconomyDetail,
    locale: Locale,
) {
    val c = AlongTheme.colors
    val debt = remember(detail.loan.owed, detail.contracts) { FinanceWritePresenter.debtSummary(detail) }
    if (debt.termLoanCount > 0) {
        FinanceDetailKeyValueRow(
            label = stringResource(R.string.finance_term_loans_label),
            value = pluralStringResource(
                R.plurals.finance_term_loans_summary_fmt,
                debt.termLoanCount,
                debt.termLoanCount,
                formatCompactMoney(debt.termLoanTotalDueCents, locale),
            ),
            valueColor = c.statusOrange,
        )
    }
    if (debt.revolvingOwedCents > 0L && debt.termLoanCount > 0) {
        FinanceDetailKeyValueRow(
            label = stringResource(R.string.finance_combined_debt_label),
            value = formatCompactMoney(debt.combinedOwedCents, locale),
            valueColor = c.statusRed,
        )
    }
    if (detail.pendingFareRevenue.amount > 0L || detail.pendingFareTrips > 0L) {
        Text(
            text = stringResource(
                R.string.finance_pending_hour_fmt,
                formatCompactMoney(detail.pendingFareRevenue.amount, locale),
                formatIntegerCount(detail.pendingFareTrips, locale),
            ),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
    }
}

@Composable
internal fun FinanceStatementsAndLedgerSection(detail: EconomyDetail) {
    val c = AlongTheme.colors
    val locale = rememberFinanceLocale()
    val policy = rememberPanelLayoutPolicy()
    var periodIndex by rememberSaveable { mutableIntStateOf(0) }
    var statementIndex by rememberSaveable { mutableIntStateOf(0) }

    val periods = FinancePeriod.entries
    val selectedPeriod = periods[periodIndex.coerceIn(0, periods.lastIndex)]
    val statementMode = if (statementIndex == 0) FinanceStatementMode.INCOME else FinanceStatementMode.CASH_FLOW
    val report = detail.reports[selectedPeriod]
    val rows = remember(report, statementMode) { FinanceWritePresenter.presentReportRows(report, statementMode) }
    val ledgerRows = remember(detail.ledger) { FinanceWritePresenter.presentLedger(detail.ledger) }

    AdvisorCardSurface(accent = c.accentTeal) {
        Text(
            text = stringResource(R.string.finance_reports_heading),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.semantics { heading() },
        )

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            periods.forEachIndexed { idx, period ->
                InteractiveFilterChip(
                    label = periodLabel(period),
                    selected = idx == periodIndex,
                    onClick = { periodIndex = idx },
                )
            }
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            InteractiveFilterChip(
                label = stringResource(R.string.finance_statement_income),
                selected = statementIndex == 0,
                onClick = { statementIndex = 0 },
            )
            InteractiveFilterChip(
                label = stringResource(R.string.finance_statement_cashflow),
                selected = statementIndex == 1,
                onClick = { statementIndex = 1 },
            )
        }

        if (!policy.stackTrailingContent) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 2.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = stringResource(R.string.finance_col_item),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    modifier = Modifier.weight(1.2f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = stringResource(R.string.finance_col_current),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    modifier = Modifier.weight(1f),
                    maxLines = 1,
                )
                Text(
                    text = stringResource(R.string.finance_col_previous),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    modifier = Modifier.weight(1f),
                    maxLines = 1,
                )
            }
        }

        rows.forEach { row ->
            key(row.kind) {
                StatementTableRow(row = row, locale = locale, stacked = policy.stackTrailingContent)
            }
        }
    }

    AdvisorCardSurface(accent = c.divider) {
        Text(
            text = stringResource(R.string.finance_ledger_heading),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.semantics { heading() },
        )
        if (ledgerRows.isEmpty()) {
            Text(
                text = stringResource(R.string.finance_ledger_empty),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        } else {
            ledgerRows.forEach { entry ->
                key(entry.stableKey) {
                    LedgerEntryRow(entry = entry, locale = locale, stacked = policy.stackTrailingContent)
                }
            }
        }
    }
}

@Composable
private fun StatementTableRow(
    row: FinanceReportRow,
    locale: Locale,
    stacked: Boolean,
) {
    val c = AlongTheme.colors
    val label = reportRowLabel(row.kind)
    val currentText = formatCompactMoney(row.currentCents, locale, signed = row.isTotal)
    val previousText = formatCompactMoney(row.previousCents, locale, signed = row.isTotal)
    val currentColor = when {
        row.isTotal -> if (row.currentCents >= 0L) c.statusGreen else c.statusRed
        row.isExpense && row.currentCents > 0L -> c.statusOrange
        else -> c.textPrimary
    }
    val labelStyle = if (row.isTotal) {
        AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold)
    } else {
        AlongTheme.typography.microLabel
    }
    val valueStyle = if (row.isTotal) {
        AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold)
    } else {
        AlongTheme.typography.microLabel
    }

    if (row.isTotal) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 1.dp)
                .border(0.5.dp, c.divider),
        )
    }

    if (stacked) {
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(1.dp),
        ) {
            Text(
                text = label,
                color = if (row.isTotal) c.textPrimary else c.textSecondary,
                style = labelStyle,
            )
            Text(
                text = "${stringResource(R.string.finance_col_current)} $currentText · ${stringResource(R.string.finance_col_previous)} $previousText",
                color = currentColor,
                style = valueStyle,
            )
        }
    } else {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = label,
                color = if (row.isTotal) c.textPrimary else c.textSecondary,
                style = labelStyle,
                modifier = Modifier.weight(1.2f).padding(end = 4.dp),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = currentText,
                color = currentColor,
                style = valueStyle,
                modifier = Modifier.weight(1f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = previousText,
                color = c.textTertiary,
                style = valueStyle,
                modifier = Modifier.weight(1f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun LedgerEntryRow(
    entry: FinanceLedgerRow,
    locale: Locale,
    stacked: Boolean,
) {
    val c = AlongTheme.colors
    val amountColor = if (entry.amountCents >= 0L) c.statusGreen else c.statusRed
    val title = ledgerKindLabel(entry.kind)
    val timeText = stringResource(R.string.finance_ledger_time_fmt, entry.dayNumber, entry.hour, entry.minute)
    val amountText = formatCompactMoney(entry.amountCents, locale, signed = true)

    AlongAdaptiveRow(
        stacked = stacked,
        spacing = if (stacked) 1.dp else 8.dp,
        leading = { mod ->
            Column(modifier = mod, verticalArrangement = Arrangement.spacedBy(1.dp)) {
                Text(
                    text = title,
                    color = c.textPrimary,
                    style = AlongTheme.typography.chipLabel,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = timeText,
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = 1,
                )
            }
        },
    ) {
        Text(
            text = amountText,
            color = amountColor,
            style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
            maxLines = 1,
            softWrap = false,
        )
    }
}

// endregion

// region Fares & Day Pass tab

@Composable
internal fun FinanceFaresAndPassTab(
    detail: EconomyDetail?,
    onReload: () -> Unit,
    onSetFares: (FareRules, worldEpoch: Long) -> Unit,
    onSetDayPass: (Money?, worldEpoch: Long) -> Unit,
) {
    if (detail == null) {
        FinanceDetailLoadingCard(onRetry = onReload)
        return
    }
    // Decision 2518: a fare or price half chosen in one world is not carried into the next.
    key(detail.worldEpoch) {
        FinanceFaresCard(detail = detail, onSetFares = { rules -> onSetFares(rules, detail.worldEpoch) })
        FinanceDayPassCard(detail = detail, onSetDayPass = { price -> onSetDayPass(price, detail.worldEpoch) })
    }
}

@Composable
private fun FinanceFaresCard(
    detail: EconomyDetail,
    onSetFares: (FareRules) -> Unit,
) {
    val c = AlongTheme.colors
    var modeIndex by rememberSaveable(detail.fares is FareRules.Distance) {
        mutableIntStateOf(if (detail.fares is FareRules.Distance) 1 else 0)
    }
    var flatChoice by remember(detail.fares, detail.fareBaseline) {
        mutableLongStateOf(FinanceWritePresenter.flatStart(detail.fares, detail.fareBaseline))
    }
    var bandStartChoice by remember(detail.fares, detail.fareBaseline) {
        mutableLongStateOf(FinanceWritePresenter.bandStart(detail.fares, detail.fareBaseline))
    }

    val activeText = when (val rules = detail.fares) {
        is FareRules.Flat -> stringResource(R.string.finance_fares_current_flat_fmt, AdvisorText.centsText(rules.fare.amount))
        is FareRules.Distance -> stringResource(
            R.string.finance_fares_current_distance_fmt,
            AdvisorText.centsText(rules.bands.firstOrNull()?.fare?.amount ?: 0L),
        )
    }
    val proposedBands = remember(bandStartChoice, detail.fareBaseline) {
        FinanceWritePresenter.distanceBands(Money(bandStartChoice), detail.fareBaseline)
    }
    val bandRows = remember(proposedBands) { FinanceWritePresenter.presentDistanceBands(proposedBands) }
    val proposedRules: FareRules = if (modeIndex == 0) {
        FareRules.Flat(Money(flatChoice))
    } else {
        FareRules.Distance(proposedBands)
    }
    val referenceFare = if (modeIndex == 0) {
        Money(flatChoice)
    } else {
        proposedBands.getOrNull(1)?.fare ?: proposedBands.firstOrNull()?.fare ?: detail.fareBaseline
    }
    val retentionPct = remember(referenceFare, detail.fareBaseline) {
        FinanceWritePresenter.demandRetentionPercent(referenceFare, detail.fareBaseline)
    }
    val isSameAsActive = proposedRules == detail.fares

    AdvisorCardSurface(accent = c.accentTeal) {
        Text(
            text = stringResource(R.string.finance_fares_heading),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.semantics { heading() },
        )
        Text(
            text = activeText,
            color = c.textSecondary,
            style = AlongTheme.typography.chipLabel,
        )
        Text(
            text = stringResource(R.string.finance_fares_baseline_fmt, AdvisorText.centsText(detail.fareBaseline.amount)),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
        if (detail.mode == EconomyMode.FREE) {
            Text(
                text = stringResource(R.string.finance_fares_free_play_note),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel,
            )
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            InteractiveFilterChip(
                label = stringResource(R.string.finance_fares_mode_flat),
                selected = modeIndex == 0,
                onClick = { modeIndex = 0 },
            )
            InteractiveFilterChip(
                label = stringResource(R.string.finance_fares_mode_distance),
                selected = modeIndex == 1,
                onClick = { modeIndex = 1 },
            )
        }

        if (modeIndex == 0) {
            StepperControlRow(
                label = stringResource(R.string.finance_fares_flat_value_fmt, AdvisorText.centsText(flatChoice)),
                decreaseLabel = stringResource(R.string.finance_fares_decrease_a11y),
                increaseLabel = stringResource(R.string.finance_fares_increase_a11y),
                canDecrease = flatChoice > FinanceWritePresenter.FLAT_FARE_RANGE.first,
                canIncrease = flatChoice < FinanceWritePresenter.FLAT_FARE_RANGE.last,
                coarseMinusLabel = "-1",
                coarsePlusLabel = "+1",
                onCoarseDecrease = { flatChoice = FinanceWritePresenter.stepFlatFare(flatChoice, -FinanceWritePresenter.FLAT_FARE_COARSE_STEP) },
                onFineDecrease = { flatChoice = FinanceWritePresenter.stepFlatFare(flatChoice, -FinanceWritePresenter.FLAT_FARE_STEP) },
                onFineIncrease = { flatChoice = FinanceWritePresenter.stepFlatFare(flatChoice, FinanceWritePresenter.FLAT_FARE_STEP) },
                onCoarseIncrease = { flatChoice = FinanceWritePresenter.stepFlatFare(flatChoice, FinanceWritePresenter.FLAT_FARE_COARSE_STEP) },
            )
        } else {
            StepperControlRow(
                label = stringResource(R.string.finance_fares_band_start_fmt, AdvisorText.centsText(bandStartChoice)),
                decreaseLabel = stringResource(R.string.finance_fares_decrease_a11y),
                increaseLabel = stringResource(R.string.finance_fares_increase_a11y),
                canDecrease = bandStartChoice > FinanceWritePresenter.BAND_START_RANGE.first,
                canIncrease = bandStartChoice < FinanceWritePresenter.BAND_START_RANGE.last,
                coarseMinusLabel = "-5",
                coarsePlusLabel = "+5",
                onCoarseDecrease = { bandStartChoice = FinanceWritePresenter.stepBandStart(bandStartChoice, -FinanceWritePresenter.BAND_START_COARSE_STEP) },
                onFineDecrease = { bandStartChoice = FinanceWritePresenter.stepBandStart(bandStartChoice, -FinanceWritePresenter.BAND_START_STEP) },
                onFineIncrease = { bandStartChoice = FinanceWritePresenter.stepBandStart(bandStartChoice, FinanceWritePresenter.BAND_START_STEP) },
                onCoarseIncrease = { bandStartChoice = FinanceWritePresenter.stepBandStart(bandStartChoice, FinanceWritePresenter.BAND_START_COARSE_STEP) },
            )
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(c.surfaceCard, RoundedCornerShape(8.dp))
                    .border(1.dp, c.divider, RoundedCornerShape(8.dp))
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                verticalArrangement = Arrangement.spacedBy(3.dp),
            ) {
                bandRows.forEachIndexed { idx, band ->
                    key(idx) {
                        val rangeText = if (band.toKmText != null) {
                            stringResource(R.string.finance_fares_band_range_fmt, band.fromKmText, band.toKmText)
                        } else {
                            stringResource(R.string.finance_fares_band_open_fmt, band.fromKmText)
                        }
                        FinanceDetailKeyValueRow(
                            label = rangeText,
                            value = AdvisorText.centsText(band.fareCents),
                            valueColor = c.textPrimary,
                        )
                    }
                }
            }
        }

        Text(
            text = stringResource(R.string.finance_fares_demand_fmt, retentionPct),
            color = if (retentionPct < 70) c.statusOrange else c.textSecondary,
            style = AlongTheme.typography.microLabel,
        )

        AlongActionButton(
            text = if (modeIndex == 0) {
                stringResource(R.string.finance_fares_apply_flat_fmt, AdvisorText.centsText(flatChoice))
            } else {
                stringResource(R.string.finance_fares_apply_distance_fmt, AdvisorText.centsText(bandStartChoice))
            },
            style = CtaStyle.TEAL,
            enabled = !isSameAsActive && proposedRules.isValid,
            modifier = Modifier.fillMaxWidth(),
            onClick = { onSetFares(proposedRules) },
        )

        val defaultRules: FareRules = if (modeIndex == 0) {
            FinanceWritePresenter.defaultFlatRules()
        } else {
            FinanceWritePresenter.defaultDistanceRules(detail.fareBaseline)
        }
        AlongActionButton(
            text = stringResource(R.string.finance_fares_reset_default),
            style = CtaStyle.SECONDARY,
            enabled = detail.fares != defaultRules || proposedRules != defaultRules,
            modifier = Modifier.fillMaxWidth(),
            onClick = {
                when (defaultRules) {
                    is FareRules.Flat -> flatChoice = defaultRules.fare.amount
                    is FareRules.Distance -> bandStartChoice = FinanceWritePresenter.bandStart(defaultRules, detail.fareBaseline)
                }
                onSetFares(defaultRules)
            },
        )
    }
}

@Composable
private fun FinanceDayPassCard(
    detail: EconomyDetail,
    onSetDayPass: (Money?) -> Unit,
) {
    val c = AlongTheme.colors
    val locale = rememberFinanceLocale()
    val state = remember(detail.dayPass) { FinanceWritePresenter.presentDayPass(detail) }
    var priceChoice by remember(state.currentPriceCents, state.suggestedPriceCents) {
        mutableLongStateOf(state.currentPriceCents ?: state.suggestedPriceCents)
    }

    AdvisorCardSurface(accent = if (state.isOnSale) c.statusGreen else c.divider) {
        AdvisorHeading(
            title = stringResource(R.string.finance_day_pass_heading),
            trailing = {
                val badgeText = state.currentPriceCents?.let {
                    stringResource(R.string.finance_day_pass_on_sale_fmt, AdvisorText.centsText(it))
                } ?: stringResource(R.string.finance_day_pass_off_sale)
                AlongStatusBadge(
                    text = badgeText,
                    tone = if (state.isOnSale) StatusTone.ON_TIME else StatusTone.WARNING,
                )
            },
        )

        Text(
            text = stringResource(R.string.finance_day_pass_desc),
            color = c.textSecondary,
            style = AlongTheme.typography.microLabel,
        )

        if (!state.isAvailable) {
            Text(
                text = stringResource(R.string.finance_day_pass_unavailable),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel,
            )
            return@AdvisorCardSurface
        }

        Text(
            text = stringResource(R.string.finance_day_pass_suggested_fmt, AdvisorText.centsText(state.suggestedPriceCents)),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )

        StepperControlRow(
            label = stringResource(R.string.finance_day_pass_price_fmt, AdvisorText.centsText(priceChoice)),
            decreaseLabel = stringResource(R.string.finance_day_pass_decrease_a11y),
            increaseLabel = stringResource(R.string.finance_day_pass_increase_a11y),
            canDecrease = priceChoice > FinanceWritePresenter.DAY_PASS_PRICE_RANGE.first,
            canIncrease = priceChoice < FinanceWritePresenter.DAY_PASS_PRICE_RANGE.last,
            coarseMinusLabel = "-10",
            coarsePlusLabel = "+10",
            onCoarseDecrease = { priceChoice = FinanceWritePresenter.stepDayPassPrice(priceChoice, -FinanceWritePresenter.DAY_PASS_PRICE_COARSE_STEP) },
            onFineDecrease = { priceChoice = FinanceWritePresenter.stepDayPassPrice(priceChoice, -FinanceWritePresenter.DAY_PASS_PRICE_STEP) },
            onFineIncrease = { priceChoice = FinanceWritePresenter.stepDayPassPrice(priceChoice, FinanceWritePresenter.DAY_PASS_PRICE_STEP) },
            onCoarseIncrease = { priceChoice = FinanceWritePresenter.stepDayPassPrice(priceChoice, FinanceWritePresenter.DAY_PASS_PRICE_COARSE_STEP) },
        )

        if (state.isOnSale) {
            val todayLine = if (state.todaySold > 0L) {
                stringResource(
                    R.string.finance_day_pass_today_fmt,
                    formatIntegerCount(state.todaySold, locale),
                    formatCompactMoney(state.todayNetAgainstFaresCents, locale, signed = true),
                    formatIntegerCount(state.todayExtraRides, locale),
                )
            } else {
                stringResource(R.string.finance_day_pass_today_none)
            }
            Text(
                text = todayLine,
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
            )
        }

        AlongActionButton(
            text = stringResource(R.string.finance_day_pass_sell_fmt, AdvisorText.centsText(priceChoice)),
            style = CtaStyle.TEAL,
            enabled = state.canApplyPrice(priceChoice),
            modifier = Modifier.fillMaxWidth(),
            onClick = { onSetDayPass(Money(priceChoice)) },
        )

        if (state.isOnSale) {
            AlongActionButton(
                text = stringResource(R.string.finance_day_pass_stop),
                style = CtaStyle.SECONDARY,
                modifier = Modifier.fillMaxWidth(),
                onClick = { onSetDayPass(null) },
            )
        }
    }
}

// endregion

// region Loans & Contracts tab

@Composable
internal fun FinanceLoansTab(
    detail: EconomyDetail?,
    offers: TermLoanOffers?,
    onReload: () -> Unit,
    onRequestOffers: (principalCents: Long, worldEpoch: Long) -> Unit,
    onBorrow: (LoanStepQuoteSnapshot, worldEpoch: Long) -> Unit,
    onRepay: (amount: Money, shownOwed: Money, worldEpoch: Long) -> Unit,
    onTakeTermLoan: (TermLoanQuoteSnapshot, contractId: Long, worldEpoch: Long) -> Unit,
    onRepayTermLoan: (TermLoanRepaymentSnapshot, worldEpoch: Long) -> Unit,
) {
    if (detail == null) {
        FinanceDetailLoadingCard(onRetry = onReload)
        return
    }
    val c = AlongTheme.colors
    if (detail.unlimitedFunds) {
        AdvisorCardSurface(accent = c.accentTeal) {
            Text(
                text = stringResource(R.string.finance_unlimited_notice),
                color = c.accentTeal,
                style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.SemiBold),
            )
        }
    }
    // Decision 2518: nor a loan being looked at or signed.
    val epoch = detail.worldEpoch
    key(epoch) {
        FinanceRevolvingLoanCard(
            detail = detail,
            onBorrow = { shown -> onBorrow(shown, epoch) },
            onRepay = { amount, shownOwed -> onRepay(amount, shownOwed, epoch) },
        )
        FinanceTermLoansCard(
            detail = detail,
            offers = offers,
            onRequestOffers = { principal -> onRequestOffers(principal, epoch) },
            onTakeTermLoan = { shown, contractId -> onTakeTermLoan(shown, contractId, epoch) },
            onRepayTermLoan = { shown -> onRepayTermLoan(shown, epoch) },
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FinanceRevolvingLoanCard(
    detail: EconomyDetail,
    onBorrow: (LoanStepQuoteSnapshot) -> Unit,
    onRepay: (amount: Money, shownOwed: Money) -> Unit,
) {
    val c = AlongTheme.colors
    val locale = rememberFinanceLocale()
    val state = remember(detail) { FinanceWritePresenter.presentRevolvingLoan(detail) }

    // Decision 1351 / 2475 / 2479: hold the last reviewed loan-step quote so a silent drift
    // across ticks or midnight refreshes the displayed terms first instead of double-borrowing.
    var reviewedQuote by remember { mutableStateOf(state.nextStepQuote) }
    var driftNoticeVisible by remember { mutableStateOf(false) }

    LaunchedEffect(reviewedQuote, state.nextStepQuote) {
        if (reviewedQuote == null) {
            reviewedQuote = state.nextStepQuote
        }
    }

    val liveValidation = remember(reviewedQuote, state.nextStepQuote) {
        reviewedQuote?.let { snap ->
            val live = state.nextStepQuote
            val baseCheck = LoanQuoteGuard.validateLoanStepQuote(snapshot = snap, liveSnapshot = live)
            if (baseCheck.isCurrent && live != null && snap.currentLoan != live.currentLoan) {
                LoanStepQuoteCheck.Updated(refreshed = live)
            } else {
                baseCheck
            }
        }
    }

    AdvisorCardSurface(accent = if (state.owedCents > 0L) c.statusOrange else c.divider) {
        Text(
            text = stringResource(R.string.finance_revolving_heading),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.semantics { heading() },
        )

        FinanceDetailKeyValueRow(
            label = stringResource(R.string.finance_revolving_balance_label),
            value = formatCompactMoney(state.owedCents, locale),
            valueColor = if (state.owedCents > 0L) c.statusOrange else c.textPrimary,
        )
        FinanceDetailKeyValueRow(
            label = stringResource(R.string.finance_revolving_limit_label),
            value = formatCompactMoney(state.maximumCents, locale),
            valueColor = c.textSecondary,
        )
        AlongMeterBar(
            fraction = state.utilizationFraction,
            fillColor = if (state.utilizationFraction >= 0.85f) c.statusRed else c.statusOrange,
            trackColor = c.surfaceChip,
        )
        FinanceDetailKeyValueRow(
            label = stringResource(R.string.finance_revolving_rate_label),
            value = stringResource(
                R.string.finance_revolving_rate_value_fmt,
                state.rateText,
                formatCompactMoney(state.dailyInterestCents, locale),
            ),
            valueColor = c.textSecondary,
        )

        val shownQuote = reviewedQuote ?: state.nextStepQuote
        if (shownQuote != null && state.canBorrow) {
            Text(
                text = stringResource(
                    R.string.finance_revolving_next_quote_fmt,
                    formatCompactMoney(shownQuote.amount, locale),
                    formatCompactMoney(shownQuote.dailyInterest, locale),
                ),
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
            )
        }

        if (state.canBorrow && (driftNoticeVisible || (liveValidation != null && !liveValidation.isCurrent))) {
            Text(
                text = stringResource(R.string.finance_revolving_quote_drifted),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel,
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            )
        }

        when (state.borrowDisabledReason) {
            RevolvingBorrowDisabledReason.UNLIMITED_FUNDS -> Unit // Banner already shown at top of tab.
            RevolvingBorrowDisabledReason.FREE_PLAY -> Text(
                text = stringResource(R.string.finance_free_play_loan_notice),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel,
            )
            RevolvingBorrowDisabledReason.AT_MAXIMUM -> Text(
                text = stringResource(R.string.finance_revolving_maxed_notice),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel,
            )
            RevolvingBorrowDisabledReason.UNAVAILABLE, null -> Unit
        }

        AlongActionButton(
            text = stringResource(
                R.string.finance_revolving_borrow_fmt,
                formatCompactMoney(state.stepCents, locale),
            ),
            style = CtaStyle.GOLD,
            enabled = state.canBorrow && shownQuote != null,
            modifier = Modifier.fillMaxWidth(),
            onClick = {
                val activeQuote = reviewedQuote ?: state.nextStepQuote ?: return@AlongActionButton
                val live = state.nextStepQuote
                val rawCheck = LoanQuoteGuard.validateLoanStepQuote(snapshot = activeQuote, liveSnapshot = live)
                val check = if (rawCheck.isCurrent && live != null && activeQuote.currentLoan != live.currentLoan) {
                    LoanStepQuoteCheck.Updated(refreshed = live)
                } else {
                    rawCheck
                }
                when (check) {
                    LoanStepQuoteCheck.Current -> {
                        driftNoticeVisible = false
                        onBorrow(activeQuote)
                        reviewedQuote = null
                    }
                    is LoanStepQuoteCheck.Updated -> {
                        reviewedQuote = check.refreshed
                        driftNoticeVisible = true
                    }
                    LoanStepQuoteCheck.Unavailable -> {
                        reviewedQuote = null
                        driftNoticeVisible = true
                    }
                }
            },
        )

        if (state.repayOptions.isNotEmpty()) {
            Text(
                text = stringResource(R.string.finance_revolving_repay_heading),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                state.repayOptions.forEach { option ->
                    key(option.amount.amount) {
                        val amountText = formatCompactMoney(option.amount.amount, locale)
                        val label = when (option.preset) {
                            RevolvingRepayPreset.ONE_STEP -> stringResource(R.string.finance_revolving_repay_step_fmt, amountText)
                            RevolvingRepayPreset.TEN_PERCENT -> stringResource(R.string.finance_revolving_repay_10_fmt, amountText)
                            RevolvingRepayPreset.HALF -> stringResource(R.string.finance_revolving_repay_half_fmt, amountText)
                            RevolvingRepayPreset.FULL -> stringResource(R.string.finance_revolving_repay_full_fmt, amountText)
                        }
                        AlongActionButton(
                            text = label,
                            style = if (option.preset == RevolvingRepayPreset.FULL) CtaStyle.TEAL else CtaStyle.SECONDARY,
                            enabled = option.canAfford && !state.unlimitedFunds,
                            onClick = {
                                reviewedQuote = null
                                driftNoticeVisible = false
                                onRepay(option.amount, detail.loan.owed)
                            },
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FinanceTermLoansCard(
    detail: EconomyDetail,
    offers: TermLoanOffers?,
    onRequestOffers: (principalCents: Long) -> Unit,
    onTakeTermLoan: (TermLoanQuoteSnapshot, contractId: Long) -> Unit,
    onRepayTermLoan: (TermLoanRepaymentSnapshot) -> Unit,
) {
    val c = AlongTheme.colors
    val locale = rememberFinanceLocale()
    val language = remember(locale) { advisorLanguageOf(locale) }
    var principalChoice by remember { mutableStateOf<Long?>(null) }
    var pendingSign by remember { mutableStateOf<Pair<TermLoanOptionRow, Long>?>(null) }
    var pendingRepay by remember { mutableStateOf<TermLoanContractRow?>(null) }

    val state = remember(detail, principalChoice, offers) {
        FinanceWritePresenter.presentTermLoans(detail, principalChoice, offers)
    }

    LaunchedEffect(state.selectedPrincipalCents, state.canBorrowNew) {
        val principal = state.selectedPrincipalCents
        if (state.canBorrowNew && principal != null && (offers == null || offers.principal != principal)) {
            onRequestOffers(principal)
        }
    }
    LaunchedEffect(detail.contracts) {
        val currentTarget = pendingRepay
        if (currentTarget != null && detail.contracts.none { it.loan.id == currentTarget.loanId }) {
            pendingRepay = null
        }
    }

    AdvisorCardSurface(accent = c.accentTeal) {
        Text(
            text = stringResource(R.string.finance_term_heading),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.semantics { heading() },
        )

        when (state.blocked) {
            TermLoanBlocked.FREE_PLAY -> Text(
                text = stringResource(R.string.finance_term_blocked_free),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel,
            )
            TermLoanBlocked.FULL -> Text(
                text = stringResource(R.string.finance_term_blocked_full),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel,
            )
            TermLoanBlocked.NO_CREDIT -> Text(
                text = stringResource(R.string.finance_term_blocked_no_credit),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel,
            )
            null -> Text(
                text = pluralStringResource(
                    R.plurals.finance_term_credit_fmt,
                    state.credit.freeSlots,
                    formatCompactMoney(state.credit.maximumPrincipal, locale),
                    state.credit.freeSlots,
                ),
                color = c.textSecondary,
                style = AlongTheme.typography.chipLabel,
            )
        }

        if (state.canBorrowNew && state.selectedPrincipalCents != null && state.principalRange != null) {
            val selectedPrincipal = state.selectedPrincipalCents
            val range = state.principalRange
            val board = detail.termLoanBoard

            StepperControlRow(
                label = stringResource(R.string.finance_term_principal_fmt, formatCompactMoney(selectedPrincipal, locale)),
                decreaseLabel = stringResource(R.string.finance_term_decrease_a11y),
                increaseLabel = stringResource(R.string.finance_term_increase_a11y),
                canDecrease = selectedPrincipal > range.first,
                canIncrease = selectedPrincipal < range.last,
                coarseMinusLabel = "-5",
                coarsePlusLabel = "+5",
                onCoarseDecrease = {
                    val next = FinanceWritePresenter.stepTermPrincipal(selectedPrincipal, -5L, board)
                    if (next != null) {
                        principalChoice = next
                        pendingSign = null
                        onRequestOffers(next)
                    }
                },
                onFineDecrease = {
                    val next = FinanceWritePresenter.stepTermPrincipal(selectedPrincipal, -1L, board)
                    if (next != null) {
                        principalChoice = next
                        pendingSign = null
                        onRequestOffers(next)
                    }
                },
                onFineIncrease = {
                    val next = FinanceWritePresenter.stepTermPrincipal(selectedPrincipal, 1L, board)
                    if (next != null) {
                        principalChoice = next
                        pendingSign = null
                        onRequestOffers(next)
                    }
                },
                onCoarseIncrease = {
                    val next = FinanceWritePresenter.stepTermPrincipal(selectedPrincipal, 5L, board)
                    if (next != null) {
                        principalChoice = next
                        pendingSign = null
                        onRequestOffers(next)
                    }
                },
            )

            if (state.quickPrincipalSteps.size > 1) {
                FlowRow(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    state.quickPrincipalSteps.forEach { preset ->
                        key(preset) {
                            InteractiveFilterChip(
                                label = formatCompactMoney(preset, locale),
                                selected = preset == selectedPrincipal,
                                onClick = {
                                    principalChoice = preset
                                    pendingSign = null
                                    onRequestOffers(preset)
                                },
                            )
                        }
                    }
                }
            }

            if (state.offersStale) {
                Text(
                    text = stringResource(R.string.finance_term_quotes_stale),
                    color = c.statusOrange,
                    style = AlongTheme.typography.microLabel,
                    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                )
                AlongActionButton(
                    text = stringResource(R.string.finance_term_refresh_quotes),
                    style = CtaStyle.SECONDARY,
                    modifier = Modifier.fillMaxWidth(),
                    onClick = {
                        pendingSign = null
                        onRequestOffers(selectedPrincipal)
                    },
                )
            }

            val contractId = state.offersContractId
            if (!state.offersMatchPrincipal || contractId == null) {
                Text(
                    text = stringResource(R.string.finance_term_loading_quotes),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                )
            } else {
                pendingSign?.let { (option, pendingContractId) ->
                    val yearsLabel = pluralStringResource(R.plurals.finance_term_years_fmt, option.years.toInt(), option.years.toInt())
                    val dueDate = LoanQuoteGuard.dueDateText(option.dueDay, language)
                    Surface(
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(10.dp),
                        color = c.surfaceCard,
                        border = BorderStroke(1.5.dp, c.accentGoldText),
                    ) {
                        Column(
                            modifier = Modifier.padding(10.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            Text(
                                text = stringResource(R.string.finance_term_confirm_title_fmt, yearsLabel),
                                color = c.textPrimary,
                                style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                            )
                            Text(
                                text = stringResource(
                                    R.string.finance_term_confirm_body_fmt,
                                    formatCompactMoney(option.snapshot.principal, locale),
                                    formatCompactMoney(option.totalDueCents, locale),
                                    dueDate,
                                ),
                                color = c.textSecondary,
                                style = AlongTheme.typography.microLabel,
                            )
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                AlongActionButton(
                                    text = stringResource(R.string.finance_action_cancel),
                                    style = CtaStyle.SECONDARY,
                                    modifier = Modifier.weight(1f),
                                    onClick = { pendingSign = null },
                                )
                                AlongActionButton(
                                    text = stringResource(R.string.finance_term_confirm_button),
                                    style = CtaStyle.GOLD,
                                    enabled = !state.offersStale,
                                    modifier = Modifier.weight(1f),
                                    onClick = {
                                        onTakeTermLoan(option.snapshot, pendingContractId)
                                        pendingSign = null
                                    },
                                )
                            }
                        }
                    }
                }

                state.offers.forEach { option ->
                    key(option.years) {
                        TermLoanOptionCard(
                            option = option,
                            locale = locale,
                            language = language,
                            enabled = !state.offersStale && !state.unlimitedFunds,
                            onSelect = { pendingSign = option to contractId },
                        )
                    }
                }
            }
        }
    }

    AdvisorCardSurface(accent = c.divider) {
        Text(
            text = stringResource(R.string.finance_term_contracts_heading_fmt, state.contracts.size),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.semantics { heading() },
        )
        if (state.contracts.isEmpty()) {
            Text(
                text = stringResource(R.string.finance_term_contracts_empty),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        } else {
            pendingRepay?.let { target ->
                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(10.dp),
                    color = c.surfaceCard,
                    border = BorderStroke(1.5.dp, c.statusOrange),
                ) {
                    Column(
                        modifier = Modifier.padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Text(
                            text = stringResource(R.string.finance_term_repay_confirm_title),
                            color = c.textPrimary,
                            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                        )
                        Text(
                            text = stringResource(
                                R.string.finance_term_contract_early_fmt,
                                formatCompactMoney(target.earlyRepayTotalCents, locale),
                                formatCompactMoney(target.accruedInterestCents, locale),
                                formatCompactMoney(target.penaltyCents, locale),
                            ),
                            color = c.textSecondary,
                            style = AlongTheme.typography.microLabel,
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            AlongActionButton(
                                text = stringResource(R.string.finance_action_cancel),
                                style = CtaStyle.SECONDARY,
                                modifier = Modifier.weight(1f),
                                onClick = { pendingRepay = null },
                            )
                            AlongActionButton(
                                text = stringResource(
                                    R.string.finance_term_repay_confirm_button_fmt,
                                    formatCompactMoney(target.earlyRepayTotalCents, locale),
                                ),
                                style = CtaStyle.TEAL,
                                enabled = target.canRepayNow,
                                modifier = Modifier.weight(1f),
                                onClick = {
                                    onRepayTermLoan(target.repaymentSnapshot)
                                    pendingRepay = null
                                },
                            )
                        }
                    }
                }
            }

            state.contracts.forEach { contract ->
                key(contract.loanId) {
                    ActiveTermLoanContractCard(
                        contract = contract,
                        locale = locale,
                        language = language,
                        onRequestRepay = { pendingRepay = contract },
                    )
                }
            }
        }
    }
}

@Composable
private fun TermLoanOptionCard(
    option: TermLoanOptionRow,
    locale: Locale,
    language: AdvisorLanguage,
    enabled: Boolean,
    onSelect: () -> Unit,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val yearsText = pluralStringResource(R.plurals.finance_term_years_fmt, option.years.toInt(), option.years.toInt())
    val dueText = LoanQuoteGuard.dueDateText(option.dueDay, language)
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(8.dp),
        color = c.surfaceCard,
        border = BorderStroke(1.dp, c.divider),
    ) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            spacing = 8.dp,
            modifier = Modifier.padding(horizontal = 9.dp, vertical = 7.dp),
            leading = { mod ->
                Column(modifier = mod, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        text = yearsText,
                        color = c.textPrimary,
                        style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                    )
                    Text(
                        text = stringResource(
                            R.string.finance_term_option_meta_fmt,
                            option.rateText,
                            formatCompactMoney(option.interestCents, locale),
                            formatCompactMoney(option.monthlyEquivalentInterestCents, locale),
                        ),
                        color = c.textSecondary,
                        style = AlongTheme.typography.microLabel,
                    )
                    Text(
                        text = stringResource(
                            R.string.finance_term_option_due_fmt,
                            formatCompactMoney(option.totalDueCents, locale),
                            dueText,
                        ),
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                    )
                }
            },
        ) {
            AlongActionButton(
                text = stringResource(R.string.finance_term_sign_action),
                style = CtaStyle.SECONDARY,
                enabled = enabled,
                onClick = onSelect,
            )
        }
    }
}

@Composable
private fun ActiveTermLoanContractCard(
    contract: TermLoanContractRow,
    locale: Locale,
    language: AdvisorLanguage,
    onRequestRepay: () -> Unit,
) {
    val c = AlongTheme.colors
    val yearsText = pluralStringResource(R.plurals.finance_term_years_fmt, contract.years.toInt(), contract.years.toInt())
    val dueText = LoanQuoteGuard.dueDateText(contract.dueDay, language)
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(8.dp),
        color = c.surfaceCard,
        border = BorderStroke(1.dp, c.divider),
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 9.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            FinanceDetailKeyValueRow(
                label = "$yearsText · #${contract.loanId}",
                value = formatCompactMoney(contract.principalCents, locale),
                valueColor = c.textPrimary,
            )
            Text(
                text = stringResource(
                    R.string.finance_term_contract_terms_fmt,
                    contract.rateText,
                    dueText,
                    formatCompactMoney(contract.totalDueAtMaturityCents, locale),
                ),
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
            )
            Text(
                text = stringResource(
                    R.string.finance_term_contract_early_fmt,
                    formatCompactMoney(contract.earlyRepayTotalCents, locale),
                    formatCompactMoney(contract.accruedInterestCents, locale),
                    formatCompactMoney(contract.penaltyCents, locale),
                ),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
            if (contract.shortfallCents > 0L) {
                Text(
                    text = stringResource(
                        R.string.finance_term_contract_shortfall_fmt,
                        formatCompactMoney(contract.shortfallCents, locale),
                    ),
                    color = c.statusOrange,
                    style = AlongTheme.typography.microLabel,
                )
            }
            AlongActionButton(
                text = stringResource(
                    R.string.finance_term_repay_action_fmt,
                    formatCompactMoney(contract.earlyRepayTotalCents, locale),
                ),
                style = CtaStyle.SECONDARY,
                enabled = contract.canRepayNow,
                modifier = Modifier.fillMaxWidth(),
                onClick = onRequestRepay,
            )
        }
    }
}

// endregion

// region Shared accessible building blocks & localized labels

@Composable
private fun StepperControlRow(
    label: String,
    decreaseLabel: String,
    increaseLabel: String,
    canDecrease: Boolean,
    canIncrease: Boolean,
    coarseMinusLabel: String,
    coarsePlusLabel: String,
    onCoarseDecrease: () -> Unit,
    onFineDecrease: () -> Unit,
    onFineIncrease: () -> Unit,
    onCoarseIncrease: () -> Unit,
) {
    val c = AlongTheme.colors
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = label,
            color = c.textPrimary,
            style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
        )
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            StepPillButton(text = coarseMinusLabel, description = "$decreaseLabel ($coarseMinusLabel)", enabled = canDecrease, onClick = onCoarseDecrease)
            StepPillButton(text = "−", description = decreaseLabel, enabled = canDecrease, onClick = onFineDecrease)
            StepPillButton(text = "+", description = increaseLabel, enabled = canIncrease, onClick = onFineIncrease)
            StepPillButton(text = coarsePlusLabel, description = "$increaseLabel ($coarsePlusLabel)", enabled = canIncrease, onClick = onCoarseIncrease)
        }
    }
}

@Composable
private fun StepPillButton(
    text: String,
    description: String,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    AlongTouchTargetBox(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.semantics { contentDescription = description },
    ) {
        Box(
            modifier = Modifier
                .size(width = 44.dp, height = 36.dp)
                .clip(shape)
                .background(if (enabled) c.surfaceCard else c.surfaceChip, shape)
                .border(1.dp, if (enabled) c.borderStrong else c.divider, shape),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = text,
                color = if (enabled) c.textPrimary else c.textTertiary,
                style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                maxLines = 1,
                softWrap = false,
            )
        }
    }
}

@Composable
private fun FinanceDetailKeyValueRow(
    label: String,
    value: String,
    valueColor: Color,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    AlongAdaptiveRow(
        stacked = policy.stackTrailingContent,
        spacing = if (policy.stackTrailingContent) 1.dp else 8.dp,
        leading = { mod ->
            Text(
                text = label,
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
                modifier = mod,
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

@Composable
private fun periodLabel(period: FinancePeriod): String = when (period) {
    FinancePeriod.DAY -> stringResource(R.string.finance_period_day)
    FinancePeriod.WEEK -> stringResource(R.string.finance_period_week)
    FinancePeriod.MONTH -> stringResource(R.string.finance_period_month)
    FinancePeriod.YEAR -> stringResource(R.string.finance_period_year)
}

@Composable
private fun reportRowLabel(kind: FinanceReportRowKind): String = when (kind) {
    FinanceReportRowKind.FARE_REVENUE -> stringResource(R.string.finance_row_fare_revenue)
    FinanceReportRowKind.FREIGHT_REVENUE -> stringResource(R.string.finance_row_freight_revenue)
    FinanceReportRowKind.PROPERTY_REVENUE -> stringResource(R.string.finance_row_property_revenue)
    FinanceReportRowKind.OPERATING_COST -> stringResource(R.string.finance_row_operating_cost)
    FinanceReportRowKind.MAINTENANCE_COST -> stringResource(R.string.finance_row_maintenance_cost)
    FinanceReportRowKind.ENERGY_COST -> stringResource(R.string.finance_row_energy_cost)
    FinanceReportRowKind.STAFF_COST -> stringResource(R.string.finance_row_staff_cost)
    FinanceReportRowKind.PROPERTY_COST -> stringResource(R.string.finance_row_property_cost)
    FinanceReportRowKind.OPERATING_PROFIT -> stringResource(R.string.finance_row_operating_profit)
    FinanceReportRowKind.INTEREST_COST -> stringResource(R.string.finance_row_interest_cost)
    FinanceReportRowKind.DEPRECIATION_WRITE_OFF -> stringResource(R.string.finance_row_depreciation)
    FinanceReportRowKind.REALIZED_GAIN -> stringResource(R.string.finance_row_realized_gain)
    FinanceReportRowKind.TAX_COST -> stringResource(R.string.finance_row_tax_cost)
    FinanceReportRowKind.NET_PROFIT -> stringResource(R.string.finance_row_net_profit)
    FinanceReportRowKind.OPERATING_CASH_FLOW -> stringResource(R.string.finance_row_operating_cf)
    FinanceReportRowKind.INVESTING_CASH_FLOW -> stringResource(R.string.finance_row_investing_cf)
    FinanceReportRowKind.FINANCING_CASH_FLOW -> stringResource(R.string.finance_row_financing_cf)
    FinanceReportRowKind.NET_CASH_FLOW -> stringResource(R.string.finance_row_net_cf)
}

@Composable
private fun ledgerKindLabel(kind: LedgerEntry.Kind): String = when (kind) {
    LedgerEntry.Kind.HOURLY_NET -> stringResource(R.string.finance_ledger_hourly_net)
    LedgerEntry.Kind.DAILY_ENERGY -> stringResource(R.string.finance_ledger_daily_energy)
    LedgerEntry.Kind.DAILY_STAFF -> stringResource(R.string.finance_ledger_daily_staff)
    LedgerEntry.Kind.DAILY_INTEREST -> stringResource(R.string.finance_ledger_daily_interest)
    LedgerEntry.Kind.DAILY_PROPERTY -> stringResource(R.string.finance_ledger_daily_property)
    LedgerEntry.Kind.BUILDING_DEMOLITION -> stringResource(R.string.finance_ledger_building_demolition)
    LedgerEntry.Kind.DAILY_TAX -> stringResource(R.string.finance_ledger_daily_tax)
    LedgerEntry.Kind.HOURLY_FREIGHT -> stringResource(R.string.finance_ledger_hourly_freight)
    LedgerEntry.Kind.DAILY_SUBSIDIARY -> stringResource(R.string.finance_ledger_daily_subsidiary)
    LedgerEntry.Kind.DAILY_TOURISM -> stringResource(R.string.finance_ledger_daily_tourism)
    LedgerEntry.Kind.MONTHLY_SUBSIDY -> stringResource(R.string.finance_ledger_monthly_subsidy)
    LedgerEntry.Kind.DAILY_DEPOT -> stringResource(R.string.finance_ledger_daily_depot)
    LedgerEntry.Kind.DAILY_STATION_COMMERCE -> stringResource(R.string.finance_ledger_daily_station_commerce)
    LedgerEntry.Kind.DAILY_DAY_PASS -> stringResource(R.string.finance_ledger_daily_day_pass)
    LedgerEntry.Kind.DAILY_BUSES -> stringResource(R.string.finance_ledger_daily_buses)
    LedgerEntry.Kind.DAILY_BUS_SUBSIDY -> stringResource(R.string.finance_ledger_daily_bus_subsidy)
    LedgerEntry.Kind.DAILY_CABLEWAYS -> stringResource(R.string.finance_ledger_daily_cableways)
    LedgerEntry.Kind.DAILY_FERRIES -> stringResource(R.string.finance_ledger_daily_ferries)
    LedgerEntry.Kind.DAILY_AIR_ROUTES -> stringResource(R.string.finance_ledger_daily_air_routes)
    LedgerEntry.Kind.DRIVEN_RUN -> stringResource(R.string.finance_ledger_driven_run)
    LedgerEntry.Kind.ANNUAL_INCOME_TAX -> stringResource(R.string.finance_ledger_annual_income_tax)
    LedgerEntry.Kind.ANNUAL_HOUSE_TAX -> stringResource(R.string.finance_ledger_annual_house_tax)
    LedgerEntry.Kind.ANNUAL_LAND_TAX -> stringResource(R.string.finance_ledger_annual_land_tax)
    LedgerEntry.Kind.DAILY_STATION_UPKEEP -> stringResource(R.string.finance_ledger_daily_station_upkeep)
    LedgerEntry.Kind.DAILY_LINE_FEE -> stringResource(R.string.finance_ledger_daily_line_fee)
    LedgerEntry.Kind.HOURLY_EXPORT -> stringResource(R.string.finance_ledger_hourly_export)
    LedgerEntry.Kind.DAILY_STORAGE -> stringResource(R.string.finance_ledger_daily_storage)
    LedgerEntry.Kind.DAILY_UNDERGROUND -> stringResource(R.string.finance_ledger_daily_underground)
}

// endregion
