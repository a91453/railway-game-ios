package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.OperationalAdvisorLanguage
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.TrainCarsDesk
import io.github.a91453.railwaygame.TrainCarsPlan
import io.github.a91453.railwaygame.TrainCarsPlanEngine
import io.github.a91453.railwaygame.TrainCarsText
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.StateFlow

/** What the line page's train length control reads, and how a tap reaches the GameCore thread (decision 2314). */
internal class TrainCarsEditing(
    val state: StateFlow<TrainCarsDesk.State>,
    val open: (lineId: Long) -> Unit,
    val lookAgain: () -> Unit,
    val close: () -> Unit,
    val press: (TrainCarsPlan.Scope, Int) -> Unit,
)

/** `null` (nothing provides it) leaves the control out. */
internal val LocalTrainCarsEditing = staticCompositionLocalOf<TrainCarsEditing?> { null }

/**
 * iOS's `TrainCarsControl` on [line]'s page: the whole line's trains or one of them, − and +, what
 * that does and costs, and the button. Shut until asked for: its plans are read from a copy of the game.
 */
@Composable
internal fun TrainCarsLeaf(line: LineSummary) {
    val editing = LocalTrainCarsEditing.current ?: return
    if (line.assignedTrains == 0) return
    var isOpen by rememberSaveable(line.id) { mutableStateOf(false) }
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.divider) {
        Text(
            text = stringResource(R.string.train_cars_heading),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.semantics { heading() },
        )
        if (isOpen) {
            // Read anew when trains were bought or sold meanwhile.
            LaunchedEffect(line.id, line.assignedTrains) { editing.open(line.id) }
            DisposableEffect(line.id) { onDispose { editing.close() } }
            val state by editing.state.collectAsStateWithLifecycle()
            TrainCarsEditor(state.takeIf { it.lineId == line.id }, editing)
        } else {
            CarsNote(stringResource(R.string.train_cars_hint), c.textTertiary)
        }
        AlongActionButton(
            text = stringResource(if (isOpen) R.string.train_cars_done else R.string.train_cars_open),
            style = CtaStyle.SECONDARY,
            modifier = Modifier.fillMaxWidth(),
            onClick = { isOpen = !isOpen },
        )
    }
}

@Composable
private fun TrainCarsEditor(state: TrainCarsDesk.State?, editing: TrainCarsEditing) {
    val c = AlongTheme.colors
    val locales = LocalConfiguration.current.locales
    val language = OperationalAdvisorLanguage.of(if (locales.isEmpty) null else locales[0].language)
    val text = remember(language) { TrainCarsText(language) }
    val rows = state?.rows
    if (rows == null) {
        CarsNote(stringResource(R.string.train_cars_reading), c.textTertiary, announced = true)
        return
    }
    var scope by remember { mutableStateOf<TrainCarsPlan.Scope?>(null) }
    val row = rows.firstOrNull { it.scope == scope } ?: rows.firstOrNull()
    if (row != null) {
        var chosen by remember(row.scope) { mutableStateOf<Int?>(null) }
        if (rows.size > 1) {
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                for (each in rows) {
                    InteractiveFilterChip(
                        label = if (each.scope is TrainCarsPlan.Scope.Line) stringResource(R.string.train_cars_whole_line)
                        else "${each.name} · ${text.carsText(each.cars)}",
                        selected = each.scope == row.scope,
                        onClick = {
                            scope = each.scope
                            editing.lookAgain()
                        },
                    )
                }
            }
        }
        val plan = row.plans.getValue((chosen ?: row.cars).coerceIn(TrainCarsPlanEngine.CARS))
        CarsStepper(plan, text, chosen != null) {
            chosen = it
            editing.lookAgain()
        }
        CarsNote(text.changeText(plan), c.textSecondary, announced = true)
        text.scopeText(plan)?.let { CarsNote(it, if (plan.changing == 0) c.statusOrange else c.textSecondary) }
        text.platformText(plan)?.let { CarsNote(it, c.statusOrange) }
        val confirming = state.confirmation.isWaiting(plan)
        AlongActionButton(
            text = text.actionTitle(plan, confirming),
            // On a trip a moment ago may be waiting now: the press looks again.
            enabled = plan.asksForChange,
            style = if (confirming) CtaStyle.GOLD else CtaStyle.TEAL,
            modifier = Modifier.fillMaxWidth(),
            onClick = { editing.press(plan.scope, plan.target) },
        )
    }
    state.answer?.let { CarsNote(text.answerText(it), if (it.isGood) c.statusGreen else c.statusRed, announced = true) }
}

@Composable
private fun CarsStepper(plan: TrainCarsPlan, text: TrainCarsText, chosen: Boolean, onStep: (Int) -> Unit) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    AlongAdaptiveRow(
        stacked = policy.stackTrailingContent,
        leading = { leading ->
            Text(
                text = stringResource(R.string.train_cars_label),
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
                modifier = leading,
            )
        },
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            StepperButton(
                label = "−",
                description = stringResource(R.string.a11y_train_cars_fewer),
                enabled = plan.target > TrainCarsPlanEngine.CARS.first,
                onClick = { onStep(plan.target - 1) },
            )
            Text(
                text = text.countText(plan, chosen),
                color = c.accentTeal,
                style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            )
            StepperButton(
                label = "+",
                description = stringResource(R.string.a11y_train_cars_more),
                enabled = plan.target < TrainCarsPlanEngine.CARS.last,
                onClick = { onStep(plan.target + 1) },
            )
        }
    }
}

@Composable
private fun CarsNote(text: String, color: Color, announced: Boolean = false) = Text(
    text = text,
    color = color,
    style = AlongTheme.typography.microLabel,
    modifier = if (announced) Modifier.semantics { liveRegion = LiveRegionMode.Polite } else Modifier,
)
