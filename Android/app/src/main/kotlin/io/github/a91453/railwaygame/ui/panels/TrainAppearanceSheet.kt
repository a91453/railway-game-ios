package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.LaunchRegions
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.OperationalAdvisorLanguage
import io.github.a91453.railwaygame.PanelHeader
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.TrainAppearanceDesk
import io.github.a91453.railwaygame.TrainAppearanceGateVerdict
import io.github.a91453.railwaygame.TrainAppearanceMenuEntry
import io.github.a91453.railwaygame.TrainAppearanceMenuSnapshot
import io.github.a91453.railwaygame.TrainAppearanceOverrideRegistry
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.StateFlow

/** What the line page's appearance row reads, and how a choice reaches the GameCore thread (decision 2464). */
internal class TrainAppearanceEditing(
    val state: StateFlow<TrainAppearanceDesk.State>,
    val watch: (isOpen: Boolean) -> Unit,
    /** `null` for the line's own trains. */
    val choose: (line: LineSummary, id: String?) -> Unit,
    /** The train sets the 3D map can draw on this device. */
    val drawableSets: suspend () -> Set<String>,
    /** Whether the one-time tip was seen (iOS `hints.trainAppearance.seen`). */
    val tipSeen: () -> Boolean,
    val rememberTipSeen: () -> Unit,
)

/** `null` (nothing provides it) leaves the row out. */
internal val LocalTrainAppearanceEditing = staticCompositionLocalOf<TrainAppearanceEditing?> { null }

/** Whether [line]'s trains are drawn as another train: how they look by kind has no say then, as on iOS. */
@Composable
internal fun wearsAnotherTrain(line: LineSummary): Boolean {
    val state by (LocalTrainAppearanceEditing.current ?: return false).state.collectAsStateWithLifecycle()
    return line.index in state.setKeysByLineIndex
}

/**
 * iOS's `trainAppearanceRow` on [line]'s page: what its trains look like now, what the choice does,
 * and the button that opens the picker. A line with nothing to choose has none.
 */
@Composable
internal fun TrainAppearanceLeaf(line: LineSummary) {
    val editing = LocalTrainAppearanceEditing.current ?: return
    DisposableEffect(editing, line.id) {
        editing.watch(true)
        onDispose { editing.watch(false) }
    }
    val state by editing.state.collectAsStateWithLifecycle()
    if (!state.offers(line.id)) return
    val language = appearanceLanguage()
    var isOpen by rememberSaveable(line.id) { mutableStateOf(false) }
    var tipSeen by remember(editing) { mutableStateOf(editing.tipSeen()) }
    val drawable by rememberDrawableSets(editing)
    val now = remember(state, line.id) { state.appearance(line.id) }
    val worn = now?.effectiveOption
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.divider) {
        AdvisorHeading(TrainAppearanceOverrideRegistry.PICKER_SECTION_TITLE.text(language)) {
            Text(
                text = worn?.displayName(language) ?: TrainAppearanceOverrideRegistry.DEFAULT_APPEARANCE_TITLE.text(language),
                color = c.textSecondary,
                style = AlongTheme.typography.bodyCompact,
                modifier = Modifier.testTag("train-appearance-now"),
            )
        }
        // A choice kept but not usable now says so.
        AdvisorCaption(
            if (now?.didFallbackToSystemDefault == true) {
                TrainAppearanceGateVerdict.FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION.message(language)
            } else {
                stringResource(R.string.train_appearance_note)
            },
            c.textSecondary,
        )
        if (worn != null && drawable?.contains(worn.trainSetKey) == false) {
            AdvisorCaption(stringResource(R.string.train_appearance_needs_map), c.statusOrange)
        }
        if (!tipSeen && remember(state, line.id) { state.canWearBoughtLook(line.id) }) {
            AdvisorCaption(stringResource(R.string.train_appearance_tip), c.accentTeal)
        }
        AlongActionButton(
            text = stringResource(R.string.train_appearance_change),
            style = CtaStyle.SECONDARY,
            modifier = Modifier.fillMaxWidth().testTag("train-appearance-change"),
            onClick = {
                tipSeen = true
                editing.rememberTipSeen()
                isOpen = true
            },
        )
    }
    val menu = if (isOpen) remember(state, line.id) { state.menu(line.id) } else null
    if (menu != null) {
        TrainAppearanceSheet(
            lineName = line.name,
            menu = menu,
            drawable = drawable,
            language = language,
            onChoose = { id -> editing.choose(line, id) },
            onClose = { isOpen = false },
        )
    }
}

/** iOS's `TrainAppearanceSheet`: the line's own trains, then the appearances that suit it, this map's region first. */
@Composable
private fun TrainAppearanceSheet(
    lineName: String,
    menu: TrainAppearanceMenuSnapshot,
    drawable: Set<String>?,
    language: AdvisorLanguage,
    onChoose: (String?) -> Unit,
    onClose: () -> Unit,
) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(16.dp)
    val groups = menu.regionGroups
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(
            modifier = Modifier
                .padding(16.dp)
                .widthIn(max = 520.dp)
                .fillMaxWidth()
                .clip(shape)
                .background(c.surfaceCard)
                .border(1.dp, c.divider, shape)
                .padding(14.dp)
                .testTag("train-appearance-sheet"),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            PanelHeader(
                glyph = AlongGlyph.Train,
                title = TrainAppearanceOverrideRegistry.PICKER_SECTION_TITLE.text(language),
                subtitle = lineName,
                onClose = onClose,
            )
            LazyColumn(modifier = Modifier.weight(1f, fill = false), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                item(key = "default") {
                    AppearanceRow(
                        name = TrainAppearanceOverrideRegistry.DEFAULT_APPEARANCE_TITLE.text(language),
                        isChosen = menu.activeResolution.usesSystemDefault,
                        tag = "default",
                        onClick = { onChoose(null) },
                    )
                }
                item(key = "which") {
                    AdvisorCaption(
                        stringResource(if (groups.isEmpty()) R.string.train_appearance_none else R.string.train_appearance_listed),
                        c.textSecondary,
                    )
                }
                for (group in groups) {
                    item(key = "region-${group.region.rawValue}") {
                        Text(
                            text = stringResource(regionNameRes(LaunchRegions.regionIdOf(group.region))),
                            color = c.textSecondary,
                            style = AlongTheme.typography.cardTitle,
                            modifier = Modifier.padding(top = 6.dp).semantics { heading() },
                        )
                    }
                    items(group.entries, key = { it.id }) { entry ->
                        AppearanceRow(
                            name = entry.option.displayName(language),
                            detail = entry.option.formationSummary(language),
                            note = noteOf(entry, drawable, language),
                            isChosen = entry.isSelected,
                            isLocked = !entry.isSelectable,
                            tag = entry.id,
                            onClick = { onChoose(entry.id) },
                        )
                    }
                }
            }
            AlongActionButton(
                text = stringResource(R.string.train_appearance_done),
                style = CtaStyle.TEAL,
                modifier = Modifier.fillMaxWidth().testTag("train-appearance-done"),
                onClick = onClose,
            )
        }
    }
}

/** How to unlock a locked one; for another, what its picture still waits for. */
@Composable
private fun noteOf(entry: TrainAppearanceMenuEntry, drawable: Set<String>?, language: AdvisorLanguage): String? = when {
    !entry.isSelectable -> entry.statusText(language)
    drawable != null && entry.option.trainSetKey !in drawable -> stringResource(R.string.train_appearance_needs_map)
    else -> null
}

/** One appearance; a locked one says how to unlock it and takes no tap. */
@Composable
private fun AppearanceRow(
    name: String,
    isChosen: Boolean,
    tag: String,
    onClick: () -> Unit,
    detail: String? = null,
    note: String? = null,
    isLocked: Boolean = false,
) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(10.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (isChosen) c.accentTeal.copy(alpha = 0.20f) else c.surfaceInset, shape)
            .border(1.dp, if (isChosen) c.accentTeal else c.divider, shape)
            .selectable(selected = isChosen, enabled = !isLocked, role = Role.RadioButton, onClick = onClick)
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .padding(horizontal = 10.dp, vertical = 8.dp)
            .testTag("train-appearance-$tag"),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = name,
                color = if (isLocked) c.textSecondary else c.textPrimary,
                style = AlongTheme.typography.bodyCompact.copy(fontWeight = FontWeight.SemiBold),
            )
            if (detail != null) Text(text = detail, color = c.textSecondary, style = AlongTheme.typography.microLabel)
            if (note != null) Text(text = note, color = c.textPrimary, style = AlongTheme.typography.microLabel)
        }
        if (isLocked) {
            Text(text = stringResource(R.string.train_appearance_locked), color = c.textSecondary, style = AlongTheme.typography.chipLabel)
        } else if (isChosen) {
            AlongGlyphIcon(glyph = AlongGlyph.Check, tint = c.accentTealOnTint, size = 16.dp)
        }
    }
}

/** `null` until the device's 3D maps are looked at. */
@Composable
private fun rememberDrawableSets(editing: TrainAppearanceEditing): State<Set<String>?> =
    produceState<Set<String>?>(initialValue = null, editing) { value = editing.drawableSets() }

@Composable
private fun appearanceLanguage(): AdvisorLanguage {
    val locales = LocalConfiguration.current.locales
    return OperationalAdvisorLanguage.of(if (locales.isEmpty) null else locales[0].language)
}
