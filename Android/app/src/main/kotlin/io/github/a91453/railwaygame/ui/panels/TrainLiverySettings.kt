package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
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
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.TrainLiveryChoice
import io.github.a91453.railwaygame.TrainLiveryPicker
import io.github.a91453.railwaygame.TrainLiveryPickerRow
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongTouchTargetBox
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/**
 * Decision 1734: the display tab's train look picker (decision 1732's
 * choices, kept on the device, never in a save). A line per owned line,
 * four choices each (automatic and the three models), and "Restore
 * defaults". Each choice is a 48 dp radio target named with its line.
 */
@Composable
internal fun TrainLiverySettingsSection(
    lines: List<LineSummary>,
    choices: Map<String, TrainLiveryChoice>,
    onChoose: (lineKey: String, choice: TrainLiveryChoice) -> Unit,
    onReset: () -> Unit,
) {
    val c = AlongTheme.colors
    val rows = remember(lines, choices) { TrainLiveryPicker.rows(lines, choices) }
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
        Text(
            text = stringResource(R.string.settings_livery_sub),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
        if (rows.isEmpty()) {
            Text(
                text = stringResource(R.string.settings_livery_empty),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        }
        rows.forEachIndexed { index, row ->
            if (index > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
            TrainLiveryRow(row = row, onChoose = { choice -> onChoose(row.lineKey, choice) })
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
    val policy = rememberPanelLayoutPolicy()
    val lineColor = if (row.colorRgb >= 0) Color(0xFF000000L or row.colorRgb.toLong()) else c.accentTeal
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Box(Modifier.size(10.dp).clip(CircleShape).background(lineColor))
            Text(
                text = row.name,
                color = c.textPrimary,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                maxLines = policy.titleMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
        }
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
            modifier = Modifier
                .clip(shape)
                .background(if (selected) c.accentTeal else c.surfaceChip, shape)
                .border(1.dp, if (selected) c.accentTeal else c.divider, shape)
                .padding(horizontal = 10.dp, vertical = 5.dp),
        )
    }
}
