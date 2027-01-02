package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.TrainLiveryChoice
import io.github.a91453.railwaygame.TrainLiveryPicker
import io.github.a91453.railwaygame.TrainLiveryPickerRow
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongTouchTargetBox
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/**
 * Decision 1842: the display tab's way to the train looks (decision 1732's
 * choices, kept on the device, never in a save): each is chosen on its
 * line's page ([LineLiverySection]), so here is only a button to the lines
 * and "Restore defaults" for all of them.
 */
@Composable
internal fun TrainLiverySettingsSection(
    hasLines: Boolean,
    choices: Map<String, TrainLiveryChoice>,
    onOpenLines: () -> Unit,
    onReset: () -> Unit,
) {
    LiveryCard(
        note = stringResource(if (hasLines) R.string.settings_livery_sub else R.string.settings_livery_empty),
    ) {
        if (hasLines) {
            AlongActionButton(
                text = stringResource(R.string.settings_livery_open_lines),
                style = CtaStyle.SECONDARY,
                modifier = Modifier.fillMaxWidth(),
                onClick = onOpenLines,
            )
        }
        AlongActionButton(
            text = stringResource(R.string.livery_reset_action),
            style = CtaStyle.SECONDARY,
            enabled = TrainLiveryPicker.hasChoices(choices),
            modifier = Modifier.fillMaxWidth(),
            onClick = onReset,
        )
    }
}

/**
 * Decision 1842: a line's own train look on its page: the four choices
 * (automatic and the three models), each a 48 dp radio target named with the
 * line.
 */
@Composable
internal fun LineLiverySection(row: TrainLiveryPickerRow, onChoose: (TrainLiveryChoice) -> Unit) {
    LiveryCard(note = stringResource(R.string.livery_line_sub)) {
        TrainLiveryRow(row = row, onChoose = onChoose)
    }
}

@Composable
private fun LiveryCard(note: String, content: @Composable ColumnScope.() -> Unit) {
    val c = AlongTheme.colors
    Text(
        text = stringResource(R.string.settings_livery_heading),
        color = c.textSecondary,
        style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
    )
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.surfaceInset, RoundedCornerShape(12.dp))
            .border(1.dp, c.divider, RoundedCornerShape(12.dp))
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(text = note, color = c.textTertiary, style = AlongTheme.typography.microLabel)
        content()
    }
}

@Composable
private fun liveryChoiceName(choice: TrainLiveryChoice): String = stringResource(
    when (choice) {
        TrainLiveryChoice.AUTO -> R.string.livery_option_auto
        TrainLiveryChoice.INTERCITY -> R.string.livery_option_intercity
        TrainLiveryChoice.EXPRESS -> R.string.livery_option_express
        TrainLiveryChoice.COMMUTER -> R.string.livery_option_commuter
    },
)

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TrainLiveryRow(row: TrainLiveryPickerRow, onChoose: (TrainLiveryChoice) -> Unit) {
    val c = AlongTheme.colors
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(
            text = if (row.automatic == TrainLiveryChoice.AUTO) {
                stringResource(R.string.livery_auto_by_length)
            } else {
                stringResource(R.string.livery_auto_now_fmt, liveryChoiceName(row.automatic))
            },
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
        FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            TrainLiveryPicker.OPTIONS.forEach { choice ->
                val name = liveryChoiceName(choice)
                LiveryChoiceChip(
                    label = name,
                    description = stringResource(R.string.livery_option_a11y_fmt, row.name, name),
                    selected = row.chosen == choice,
                    onClick = { onChoose(choice) },
                )
            }
        }
    }
}

@Composable
private fun LiveryChoiceChip(label: String, description: String, selected: Boolean, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    AlongTouchTargetBox(
        onClick = onClick,
        modifier = Modifier.semantics(mergeDescendants = true) {
            contentDescription = description
            this.selected = selected
            role = Role.RadioButton
        },
    ) {
        Text(
            text = label,
            color = if (selected) c.onAccentTeal else c.textSecondary,
            style = AlongTheme.typography.chipLabel.copy(fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .clip(shape)
                .background(if (selected) c.accentTeal else c.surfaceChip, shape)
                .border(1.dp, if (selected) c.accentTeal else c.divider, shape)
                .padding(horizontal = 10.dp, vertical = 5.dp),
        )
    }
}
