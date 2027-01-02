package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.core.os.ConfigurationCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.ContractsFreightPresenter
import io.github.a91453.railwaygame.ContractsFreightQuestion
import io.github.a91453.railwaygame.ContractsFreightRequest
import io.github.a91453.railwaygame.ContractsFreightState
import io.github.a91453.railwaygame.FeedbackKind
import io.github.a91453.railwaygame.InteractiveActionFeedback
import io.github.a91453.railwaygame.LineFreightControl
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.NewGameOptions
import io.github.a91453.railwaygame.NewGameOptionsEditing
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.StationFreightControl
import io.github.a91453.railwaygame.WorldEconomySummary
import io.github.a91453.railwaygame.WorldRuleControl
import io.github.a91453.railwaygame.WorldRuleModifiers
import io.github.a91453.railwaygame.WorldRulePreset
import io.github.a91453.railwaygame.WorldRulesEditor
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongFloatingCard
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import java.util.Locale
import kotlinx.coroutines.flow.StateFlow

/*
 * Decision 2527: the cards of decision 2490 on the panels that hold them, with
 * their controls: the money rules and the deeper economy in Settings, the
 * contracts and the freight totals in Finance, a yard on its station's page and
 * the freight switch on its line's page, as on iOS. The panel scrolls; only a
 * question in a window of its own scrolls by itself. Decision 2534: a new game's
 * rules and deeper economy, above the maps it can start on.
 */

/** What the cards read, and how a press reaches the GameCore thread. */
internal class ContractsFreightEditing(
    val state: StateFlow<ContractsFreightState?>,
    val feedback: StateFlow<InteractiveActionFeedback?>,
    val refresh: () -> Unit,
    /** With the preset, contract, station or line as the card names it. */
    val request: (ContractsFreightRequest, String) -> Unit,
    val dismissFeedback: () -> Unit,
)

/** `null` (nothing provides it) leaves the cards out. */
internal val LocalContractsFreight = staticCompositionLocalOf<ContractsFreightEditing?> { null }

/** The game's state, read as the card opens and followed while it shows. */
@Composable
private fun ContractsFreightEditing.shown(): ContractsFreightState? {
    LaunchedEffect(this) { refresh() }
    val shown by state.collectAsStateWithLifecycle()
    return shown
}

@Composable
private fun ContractsFreightEditing.Banner(kinds: Set<FeedbackKind>) {
    val said by feedback.collectAsStateWithLifecycle()
    ActionFeedbackBanner(feedback = said, allowedKinds = kinds, onDismiss = dismissFeedback)
}

@Composable
private fun shownLanguage(): AdvisorLanguage =
    contractsFreightLanguageFor(ConfigurationCompat.getLocales(LocalConfiguration.current).get(0) ?: Locale.ROOT)

// region Settings: the money rules and the deeper economy

/** iOS's `WorldRulesSection` in Settings. */
@Composable
internal fun WorldRulesLeaf() {
    val editing = LocalContractsFreight.current ?: return
    val state = editing.shown() ?: return
    val language = shownLanguage()
    // Another game's rules are not being customised.
    var picksCustom by rememberSaveable(state.worldEpoch) { mutableStateOf(false) }
    var asksAboutDepth by remember(state.worldEpoch) { mutableStateOf(false) }
    val editor = remember(state, picksCustom) { WorldRulesEditor(state.rules, picksCustom, state.rulesAreFixed) }
    val model = remember(state, editor.preset, language) {
        ContractsFreightPresenter.present(state.input(), language).worldRules
            .copy(presetTitle = editor.preset.title(language), presetExplanation = editor.preset.explanation(language))
    }
    val isOn = state.economyDepth != null
    val depth = state.economyDepthRequest(!isOn)
    fun ask(request: ContractsFreightRequest?) {
        if (request == null) return
        val rules = (request as? ContractsFreightRequest.SetRules)?.rules
        editing.request(request, rules?.let { WorldRulePreset.of(it).title(language) }.orEmpty())
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        WorldRulesSummaryCard(
            model = model,
            showsModifiers = editor.preset != WorldRulePreset.CUSTOM || state.rulesAreFixed,
            onToggleEconomyDepth = depth?.let { request ->
                { if (isOn && state.economyDepthHoldsSomething) asksAboutDepth = true else ask(request) }
            },
        ) {
            if (!state.rulesAreFixed) {
                WorldRulesControls(
                    editor, language, tag = "world-rules-controls",
                    onCustom = { picksCustom = it },
                    onRules = { rules -> ask(state.rulesRequest(rules)) },
                )
            }
        }
        editing.Banner(WORLD_RULES_FEEDBACK_KINDS)
    }
    if (asksAboutDepth) {
        ContractsFreightDialog(
            question = ContractsFreightQuestion.turningDepthOff(language),
            tag = "economy-depth-off-dialog",
            onConfirm = {
                asksAboutDepth = false
                ask(state.economyDepthRequest(false))
            },
            onCancel = { asksAboutDepth = false },
        )
    }
}

/** A new game's money rules and deeper economy, and what becomes of a choice. */
internal val LocalNewGameOptions = staticCompositionLocalOf<NewGameOptionsEditing?> { null }

/** iOS's `WorldRulesSection` in the new game's options: nothing of a game is lost here, so nothing is asked. */
@Composable
internal fun NewGameOptionsLeaf(managementMode: Boolean) {
    val editing = LocalNewGameOptions.current ?: return
    val options = editing.options
    val language = shownLanguage()
    var picksCustom by rememberSaveable { mutableStateOf(false) }
    val editor = remember(options, picksCustom) { WorldRulesEditor(options.worldRules, picksCustom) }
    Text(
        text = NewGameOptions.heading(language),
        color = AlongTheme.colors.textSecondary,
        style = AlongTheme.typography.cardTitle,
        modifier = Modifier.semantics { heading() },
    )
    WorldRulesSummaryCard(
        model = remember(options, editor.preset, managementMode, language) { options.card(editor.preset, managementMode, language) },
        showsModifiers = editor.preset != WorldRulePreset.CUSTOM,
        onToggleEconomyDepth = if (managementMode) {
            { editing.choose(options, options.copy(economyDepth = !options.economyDepth)) }
        } else {
            null
        },
    ) {
        WorldRulesControls(
            editor, language, tag = "new-game-rules-controls",
            onCustom = { picksCustom = it },
            onRules = { rules -> editing.choose(options, options.copy(worldRules = rules)) },
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun WorldRulesControls(
    editor: WorldRulesEditor,
    language: AdvisorLanguage,
    tag: String,
    onCustom: (Boolean) -> Unit,
    onRules: (WorldRuleModifiers) -> Unit,
) {
    val c = AlongTheme.colors
    val on = stringResource(R.string.toggle_on)
    val off = stringResource(R.string.toggle_off)
    Column(verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.testTag(tag)) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            for (preset in WorldRulePreset.entries) {
                InteractiveFilterChip(label = preset.title(language), selected = preset == editor.preset) {
                    // "Custom" keeps the rules there are, to change from.
                    onCustom(preset == WorldRulePreset.CUSTOM)
                    editor.choose(preset)?.let(onRules)
                }
            }
        }
        for (control in editor.controls(language)) {
            when (control) {
                is WorldRuleControl.Switch -> InteractiveSwitchRow(
                    title = control.label,
                    subtitle = null,
                    stateText = if (control.isOn) on else off,
                    isOn = control.isOn,
                    onToggle = { control.rules?.let(onRules) },
                )
                is WorldRuleControl.Choices -> {
                    Text(
                        text = control.label,
                        color = c.textPrimary,
                        style = AlongTheme.typography.bodyCompact,
                        modifier = Modifier.semantics { heading() },
                    )
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        for (option in control.options) {
                            InteractiveFilterChip(label = option.text, selected = option.selected) { option.rules?.let(onRules) }
                        }
                    }
                }
            }
        }
    }
}

// endregion

// region Finance: the contracts and the freight totals

/** The contracts while the deeper economy is on, and the freight totals in a game with freight. */
@Composable
internal fun ContractsAndFreightLeaf() {
    val editing = LocalContractsFreight.current ?: return
    val state = editing.shown() ?: return
    val language = shownLanguage()
    val snapshot = remember(state, language) { ContractsFreightPresenter.present(state.input(), language) }
    if (snapshot.contracts.isDeeperEconomyEnabled) {
        fun title(id: Long) = snapshot.contracts.cards.firstOrNull { it.governmentContractId == id }?.title.orEmpty()
        editing.Banner(CONTRACTS_FEEDBACK_KINDS)
        ContractsBoardSection(
            model = snapshot.contracts,
            onAcceptContract = { id -> state.acceptRequest(id)?.let { editing.request(it, title(id)) } },
            onDeclineContract = { id -> state.declineRequest(id)?.let { editing.request(it, title(id)) } },
        )
    }
    if (snapshot.freight.hasFreight) FreightExpressSummarySection(model = snapshot.freight)
}

// endregion

// region A station's yard and a line's freight

/** The freight part of iOS's station panel: the yard built, taken away, sending goods or building materials, or express. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun StationFreightLeaf(stationId: Long, stationName: String, economy: WorldEconomySummary?) {
    val editing = LocalContractsFreight.current ?: return
    val state = editing.shown() ?: return
    val language = shownLanguage()
    val control = remember(state, stationId, language) { StationFreightControl.of(state, stationId, language) } ?: return
    val c = AlongTheme.colors
    // Another station's yard, or one built since, is another question.
    var asksAboutRemoval by remember(stationId, state.worldEpoch, control.remove) { mutableStateOf(false) }
    AdvisorCardSurface(accent = c.accentTeal) {
        AdvisorHeading(control.heading) {}
        control.yard?.let { yard ->
            AdvisorCaption(yard.waitingText, c.textPrimary)
            AdvisorCaption(yard.dailySupplyText, c.textSecondary)
            yard.storageRentText?.let { AdvisorKeyValue(control.rentLabel, it, c.statusOrange) }
        }
        control.sellsOutside?.let { ContractsFreightNote(it) }
        editing.Banner(FREIGHT_YARD_FEEDBACK_KINDS)
        control.build?.let { build ->
            val canPay = economy == null || economy.unlimitedFunds || economy.balanceCents >= control.priceCents
            AlongActionButton(
                text = control.buildTitle,
                style = CtaStyle.GOLD,
                enabled = canPay,
                modifier = Modifier.fillMaxWidth().testTag("station-freight-build"),
                onClick = { editing.request(build, stationName) },
            )
            if (!canPay) AdvisorCaption(stringResource(R.string.station_commerce_short_of_money), c.statusOrange)
        }
        if (control.products.isNotEmpty()) {
            Text(
                text = control.productTitle,
                color = c.textPrimary,
                style = AlongTheme.typography.bodyCompact,
                modifier = Modifier.semantics { heading() },
            )
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.testTag("station-freight-product")) {
                for (option in control.products) {
                    InteractiveFilterChip(label = option.text, selected = option.selected) {
                        option.request?.let { editing.request(it, stationName) }
                    }
                }
            }
        }
        control.express?.let { express ->
            val isExpress = control.isExpress == true
            InteractiveSwitchRow(
                title = control.expressTitle,
                subtitle = null,
                stateText = stringResource(if (isExpress) R.string.toggle_on else R.string.toggle_off),
                isOn = isExpress,
                onToggle = { editing.request(express, stationName) },
            )
            ContractsFreightNote(control.expressHelp)
        }
        if (control.remove != null) {
            AlongActionButton(
                text = control.removeTitle,
                style = CtaStyle.SECONDARY,
                modifier = Modifier.fillMaxWidth().testTag("station-freight-remove"),
                onClick = { asksAboutRemoval = true },
            )
        }
        ContractsFreightNote(control.help)
    }
    if (asksAboutRemoval) {
        ContractsFreightDialog(
            question = ContractsFreightQuestion.removingYard(language),
            tag = "station-freight-remove-dialog",
            onConfirm = {
                asksAboutRemoval = false
                control.remove?.let { editing.request(it, stationName) }
            },
            onCancel = { asksAboutRemoval = false },
        )
    }
}

/** The freight switch of iOS's line panel; what to do first while there is no yard. */
@Composable
internal fun LineFreightLeaf(line: LineSummary) {
    val editing = LocalContractsFreight.current ?: return
    val state = editing.shown() ?: return
    val language = shownLanguage()
    val control = remember(state, line.id, language) { LineFreightControl.of(state, line.id, language) } ?: return
    AdvisorCardSurface(accent = AlongTheme.colors.divider) {
        editing.Banner(LINE_FREIGHT_FEEDBACK_KINDS)
        when (val isFreight = control.isFreight) {
            null -> AdvisorHeading(control.title) {}
            else -> InteractiveSwitchRow(
                title = control.title,
                subtitle = null,
                stateText = stringResource(if (isFreight) R.string.toggle_on else R.string.toggle_off),
                isOn = isFreight,
                enabled = control.change != null,
                onToggle = { control.change?.let { editing.request(it, line.name) } },
            )
        }
        ContractsFreightNote(control.note)
    }
}

// endregion

/** A help text kept whole at every text size. */
@Composable
private fun ContractsFreightNote(text: String) {
    Text(text = text, color = AlongTheme.colors.textSecondary, style = AlongTheme.typography.microLabel)
}

/** iOS's confirmation: the back button and a tap outside change nothing. */
@Composable
private fun ContractsFreightDialog(question: ContractsFreightQuestion, tag: String, onConfirm: () -> Unit, onCancel: () -> Unit) {
    val c = AlongTheme.colors
    Dialog(onDismissRequest = onCancel) {
        AlongFloatingCard(modifier = Modifier.widthIn(max = 420.dp).testTag(tag), borderColor = c.statusRed) {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(text = question.title, color = c.textPrimary, style = AlongTheme.typography.cardTitle)
                question.note?.let { Text(text = it, color = c.textSecondary, style = AlongTheme.typography.bodyCompact) }
                AlongActionButton(text = question.confirm, style = CtaStyle.SECONDARY, modifier = Modifier.fillMaxWidth(), onClick = onConfirm)
                AlongActionButton(
                    text = stringResource(R.string.action_cancel),
                    style = CtaStyle.SECONDARY,
                    modifier = Modifier.fillMaxWidth(),
                    onClick = onCancel,
                )
            }
        }
    }
}
