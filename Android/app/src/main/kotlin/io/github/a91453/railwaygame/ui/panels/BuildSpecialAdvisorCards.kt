package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.os.ConfigurationCompat
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.AirportApronCardState
import io.github.a91453.railwaygame.AirportApronPresenter
import io.github.a91453.railwaygame.ApronAirRoute
import io.github.a91453.railwaygame.ApronAirport
import io.github.a91453.railwaygame.BlueprintDraftCardState
import io.github.a91453.railwaygame.BlueprintDraftPresenter
import io.github.a91453.railwaygame.BlueprintMultilineDraftSelection
import io.github.a91453.railwaygame.BuyableLineSummary
import io.github.a91453.railwaygame.DegradedSignalCardState
import io.github.a91453.railwaygame.DegradedSignalRowState
import io.github.a91453.railwaygame.FreightTonnageCardState
import io.github.a91453.railwaygame.OperationalAdvisorLanguage
import io.github.a91453.railwaygame.SpecialAdvisorTone
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongLineBadge
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.AlongTouchTargetBox
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import java.util.Locale

/**
 * Decision 1731: the cards of decision 1728's four advisors. They only lay
 * out the states [io.github.a91453.railwaygame.BlueprintDraftPresenter],
 * [AirportApronPresenter], [io.github.a91453.railwaygame.FreightTonnagePresenter]
 * and [io.github.a91453.railwaygame.DegradedSignalPresenter] build; every
 * text comes from those states. Rows stack at large font scales and in
 * narrow panels (decision 1406), padding is start/end so right-to-left
 * layouts mirror, and every control sits in a 48 dp touch target.
 */

@Composable
private fun toneColor(tone: SpecialAdvisorTone): Color {
    val c = AlongTheme.colors
    return when (tone) {
        SpecialAdvisorTone.HEALTHY -> c.statusGreen
        SpecialAdvisorTone.WARNING -> c.statusOrange
        SpecialAdvisorTone.BLOCKED -> c.statusRed
    }
}

private fun statusTone(tone: SpecialAdvisorTone): StatusTone = when (tone) {
    SpecialAdvisorTone.HEALTHY -> StatusTone.ON_TIME
    SpecialAdvisorTone.WARNING -> StatusTone.WARNING
    SpecialAdvisorTone.BLOCKED -> StatusTone.DELAY
}

@Composable
private fun SpecialCardSurface(
    tone: SpecialAdvisorTone,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val c = AlongTheme.colors
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(10.dp),
        color = c.surfaceInset,
        border = BorderStroke(1.dp, toneColor(tone).copy(alpha = 0.45f)),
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
private fun SpecialHeading(title: String, badge: String?, tone: SpecialAdvisorTone) {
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
                textAlign = TextAlign.Start,
                modifier = leadingModifier,
            )
        },
    ) {
        if (badge != null) AlongStatusBadge(text = badge, tone = statusTone(tone))
    }
}

@Composable
private fun SpecialKeyValue(label: String, value: String, valueColor: Color) {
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
            style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
            maxLines = if (policy.stackTrailingContent) policy.titleMaxLines else 1,
            softWrap = policy.stackTrailingContent,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun SpecialLine(text: String, color: Color = AlongTheme.colors.textSecondary, bold: Boolean = false) {
    val policy = rememberPanelLayoutPolicy()
    Text(
        text = text,
        color = color,
        style = if (bold) {
            AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold)
        } else {
            AlongTheme.typography.microLabel
        },
        maxLines = policy.bodyMaxLines + 2,
        overflow = TextOverflow.Ellipsis,
        textAlign = TextAlign.Start,
    )
}

/** A line with a coloured dot for its tone, so the state is not told by colour alone (the text says it too). */
@Composable
private fun SpecialToneLine(text: String, tone: SpecialAdvisorTone) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.Top,
    ) {
        Text(
            text = "●",
            color = toneColor(tone),
            style = AlongTheme.typography.microLabel,
            modifier = Modifier.clearAndSetSemantics { },
        )
        SpecialLine(text = text, color = AlongTheme.colors.textPrimary)
    }
}

@Composable
internal fun SpecialChoiceChip(label: String, selected: Boolean, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    val policy = rememberPanelLayoutPolicy()
    AlongTouchTargetBox(
        onClick = onClick,
        modifier = Modifier.semantics {
            this.selected = selected
            role = Role.RadioButton
        },
    ) {
        Text(
            text = label,
            color = if (selected) c.onAccentTeal else c.textSecondary,
            style = AlongTheme.typography.chipLabel,
            maxLines = policy.titleMaxLines,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .clip(shape)
                .background(if (selected) c.accentTeal else c.surfaceChip, shape)
                .border(1.dp, if (selected) c.accentTeal else c.divider, shape)
                .padding(horizontal = 10.dp, vertical = 5.dp),
        )
    }
}

@Composable
internal fun SpecialStepButton(forward: Boolean, description: String, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(7.dp)
    // The arrow points the way the list moves, mirrored in right-to-left layouts.
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val glyph = if (forward != rtl) "›" else "‹"
    AlongTouchTargetBox(
        onClick = onClick,
        modifier = Modifier.semantics {
            contentDescription = description
            role = Role.Button
        },
    ) {
        Text(
            text = glyph,
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontSize = 16.sp, fontWeight = FontWeight.Bold),
            textAlign = TextAlign.Center,
            modifier = Modifier
                .size(34.dp)
                .clip(shape)
                .background(c.surfaceCard, shape)
                .border(1.dp, c.borderStrong, shape)
                .padding(top = 5.dp),
        )
    }
}

// MARK: - Multi-line blueprint

/** Decision 1731 (decision 1627's planner): a catalogue plan's total, the money, shared sections and whether it can all start. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun BlueprintMultilineDraftCard(
    state: BlueprintDraftCardState,
    onStepScenario: (Int) -> Unit,
    onSelectPhase: (BlueprintMultilineDraftSelection) -> Unit,
    onUseScenarioFunds: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    SpecialCardSurface(tone = state.tone, modifier = modifier) {
        SpecialHeading(state.title, state.badge, state.tone)
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            SpecialStepButton(forward = false, description = state.previousPlanLabel) { onStepScenario(-1) }
            Column(modifier = Modifier.weight(1f)) {
                SpecialLine(state.scenarioTitle, color = c.textPrimary, bold = true)
                SpecialLine(state.scenarioPosition, color = c.textTertiary)
            }
            SpecialStepButton(forward = true, description = state.nextPlanLabel) { onStepScenario(1) }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            state.phases.forEach { choice ->
                SpecialChoiceChip(choice.title, choice.selected) {
                    BlueprintMultilineDraftSelection.entries.firstOrNull { it.raw == choice.id }?.let(onSelectPhase)
                }
            }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            state.fundsChoices.forEach { choice ->
                SpecialChoiceChip(choice.title, choice.selected) {
                    onUseScenarioFunds(choice.id == BlueprintDraftPresenter.FUNDS_EXAMPLE)
                }
            }
        }
        SpecialKeyValue(state.totalLabel, state.totalText, c.textPrimary)
        SpecialKeyValue(state.fundsLabel, state.fundsText, toneColor(state.tone))
        SpecialLine(state.estimateText)
        SpecialToneLine(state.readiness, state.tone)
        state.blockers.forEach { SpecialToneLine(it, SpecialAdvisorTone.BLOCKED) }
        state.sharedWarning?.let { SpecialToneLine(it, SpecialAdvisorTone.WARNING) }
        state.notes.forEach { SpecialToneLine(it, SpecialAdvisorTone.WARNING) }
        state.catalogDraft?.let { draft ->
            SpecialLine(draft.summary, color = c.textPrimary, bold = true)
            SpecialToneLine(draft.verdict, if (draft.affordable) SpecialAdvisorTone.HEALTHY else SpecialAdvisorTone.BLOCKED)
        }
        SpecialLine(state.atomicNote, color = c.textTertiary)
    }
}

// MARK: - Airport apron turnaround

/** Decision 1731 (decision 1630's card): each airport's least turnaround, its adjacent stand and overnight stands. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun AirportApronTurnaroundCard(state: AirportApronCardState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    SpecialCardSurface(tone = state.tone, modifier = modifier) {
        SpecialHeading(state.title, null, state.tone)
        state.links.forEach { link ->
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(2.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                val accent = if (link.colorRgb >= 0) Color(0xFF000000L or link.colorRgb.toLong()) else c.accentTeal
                AlongLineBadge(code = link.code, color = accent, compact = true)
                SpecialLine("${link.airportName} · ${link.readiness}", color = c.textPrimary)
            }
        }
        state.rows.forEach { row ->
            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(8.dp),
                color = c.surfaceCard,
                border = BorderStroke(1.dp, c.divider),
            ) {
                Column(
                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 7.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    SpecialHeading(row.name, row.badge, row.tone)
                    row.turnaround.split('\n').forEach { SpecialLine(it) }
                    SpecialToneLine(row.adjacent, row.tone)
                    row.capacity.split('\n').forEach { SpecialLine(it, color = c.textTertiary) }
                }
            }
        }
        SpecialLine(state.note, color = c.textTertiary)
    }
}

// MARK: - Freight tonnage and siding

/** Decision 1731 (decision 1629's card): the selected freight train's traction verdict and its siding check. */
@Composable
fun FreightTonnageShuntingCard(state: FreightTonnageCardState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    when (state) {
        FreightTonnageCardState.Hidden -> Unit
        is FreightTonnageCardState.Unavailable -> SpecialCardSurface(tone = SpecialAdvisorTone.WARNING, modifier = modifier) {
            SpecialHeading(state.title, null, SpecialAdvisorTone.WARNING)
            SpecialLine(state.message)
        }
        is FreightTonnageCardState.Ready -> SpecialCardSurface(tone = state.tone, modifier = modifier) {
            SpecialHeading(state.title, state.badge, state.tone)
            SpecialToneLine(state.traction, state.tractionTone)
            SpecialLine(state.tonnage)
            SpecialLine(state.summary)
            SpecialToneLine(state.shunting, state.shuntingTone)
            state.sidingDetails.forEach { SpecialLine(it, color = c.textTertiary) }
            SpecialLine(state.note, color = c.textTertiary)
        }
    }
}

// MARK: - Degraded signalling on single track

@Composable
private fun DegradedSignalRow(row: DegradedSignalRowState) {
    Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
        SpecialToneLine(row.title, row.tone)
        SpecialLine(row.metrics, color = AlongTheme.colors.textTertiary)
    }
}

/** Decision 1731 (decision 1635's card): the selected track now, and if its signals fail or it closes. */
@Composable
fun DegradedSignalSingleTrackCard(state: DegradedSignalCardState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    when (state) {
        DegradedSignalCardState.Hidden -> Unit
        is DegradedSignalCardState.Ready -> SpecialCardSurface(tone = state.tone, modifier = modifier) {
            SpecialHeading(state.title, state.badge, state.tone)
            SpecialLine(state.section, color = c.textTertiary)
            DegradedSignalRow(state.current)
            if (state.comparisons.isNotEmpty()) {
                SpecialLine(state.comparisonTitle, color = c.textPrimary, bold = true)
                state.comparisons.forEach { DegradedSignalRow(it) }
            }
            SpecialLine(state.token)
            SpecialLine(state.bus, color = c.textTertiary)
        }
    }
}

// MARK: - The build panel's section

/**
 * The build panel's two cards: the multi-line blueprint, priced against the
 * company's cash and the catalogue's unbuilt lines, and, when a catalogue
 * line reaches an airport (or the caller hands in the world's airports),
 * the apron turnaround card. The plan, phase and funding the player picks
 * survive rotation.
 */
@Composable
fun BuildSpecialAdvisorSection(
    catalog: List<BuyableLineSummary>,
    balanceCents: Long,
    unlimitedFunds: Boolean,
    modifier: Modifier = Modifier,
    airports: List<ApronAirport> = emptyList(),
    routes: List<ApronAirRoute> = emptyList(),
    standCounts: Map<String, Int> = emptyMap(),
) {
    val configuration = LocalConfiguration.current
    val locale = ConfigurationCompat.getLocales(configuration).get(0) ?: Locale.getDefault()
    val language: AdvisorLanguage = OperationalAdvisorLanguage.of(locale.language)
    var scenarioId by rememberSaveable { mutableStateOf("fullNetworkOnCredit") }
    var phaseRaw by rememberSaveable { mutableStateOf<String?>(null) }
    var useScenarioFunds by rememberSaveable { mutableStateOf(false) }

    val blueprint = remember(scenarioId, phaseRaw, useScenarioFunds, balanceCents, unlimitedFunds, catalog, language) {
        BlueprintDraftPresenter.present(
            scenarioId = scenarioId,
            phase = BlueprintMultilineDraftSelection.entries.firstOrNull { it.raw == phaseRaw },
            useScenarioFunds = useScenarioFunds,
            balanceCents = balanceCents,
            unlimitedFunds = unlimitedFunds,
            catalog = catalog,
            language = language,
        )
    }
    val apron = remember(catalog, airports, routes, standCounts, language) {
        AirportApronPresenter.present(catalog, language, airports, routes, standCounts)
    }
    Column(modifier = modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(7.dp)) {
        blueprint?.let { state ->
            BlueprintMultilineDraftCard(
                state = state,
                onStepScenario = { step ->
                    scenarioId = BlueprintDraftPresenter.step(state.scenarioId, step)
                    phaseRaw = null
                },
                onSelectPhase = { phaseRaw = it.raw },
                onUseScenarioFunds = { useScenarioFunds = it },
            )
        }
        apron?.let { AirportApronTurnaroundCard(it) }
    }
}
