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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.DistrictJournalPresenter
import io.github.a91453.railwaygame.KansaiPrefecture
import io.github.a91453.railwaygame.KansaiSight
import io.github.a91453.railwaygame.OperationalAdvisorLanguage
import io.github.a91453.railwaygame.PanelHeader
import io.github.a91453.railwaygame.PassportDesk
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.SightFilter
import io.github.a91453.railwaygame.SightsPassportEngine
import io.github.a91453.railwaygame.SightsPassportText
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.AlongUnderlineTabs
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.StateFlow

// Decision 2314: the passport: the sights the company's trains reach (Kansai's 75, decision 2304)
// and the local food of the districts along the lines (decision 2261).

enum class PassportTab { SIGHTS, FOOD }

/** What the passport panel and its ways in read and do. */
class PassportPanelProps internal constructor(
    internal val state: StateFlow<PassportDesk.State>,
    internal val regionId: String?,
    internal val tab: PassportTab,
    internal val onTab: (PassportTab) -> Unit,
    /** Reads the stations anew. */
    internal val onLook: () -> Unit,
    /** Opens the panel at a tab. */
    internal val onOpen: (PassportTab) -> Unit,
) {
    /** Only a map with sights lists them. */
    internal val hasSights: Boolean get() = SightsPassportEngine.hasSights(regionId)
}

@Composable
private fun rememberPassportLanguage(): AdvisorLanguage {
    val locales = LocalConfiguration.current.locales
    return OperationalAdvisorLanguage.of(if (locales.isEmpty) null else locales[0].language)
}

/** Decision 2314: iOS's ★ in the 3D map's top bar (decision 2303): the way to the sights, where the map has some. */
@Composable
internal fun SightsHudTile(props: PassportPanelProps?, active: Boolean, modifier: Modifier = Modifier) {
    if (props?.hasSights != true) return
    AlongHudIconTile(
        glyph = AlongGlyph.Star,
        contentDescription = stringResource(R.string.tool_sights),
        isActive = active,
        tileSize = 38.dp,
        modifier = modifier,
        onClick = { props.onOpen(PassportTab.SIGHTS) },
    )
}

/** The goals' way to the passport: how far it has come, and what else is there. */
@Composable
internal fun PassportEntry(props: PassportPanelProps) {
    val state by props.state.collectAsStateWithLifecycle()
    val latestOnLook by rememberUpdatedState(props.onLook)
    LaunchedEffect(Unit) { latestOnLook() }
    val opened = remember(state.payload) { DistrictJournalPresenter.opened(state.payload) }
    PassportCard {
        PassportTitle(stringResource(R.string.passport_title))
        PassportNote(stringResource(R.string.passport_food_count_fmt, opened.reached, opened.total))
        AlongActionButton(
            text = stringResource(R.string.passport_open_food),
            style = CtaStyle.SECONDARY,
            modifier = Modifier.fillMaxWidth(),
            onClick = { props.onOpen(PassportTab.FOOD) },
        )
        if (props.hasSights) {
            val sights = SightsPassportEngine.progress(null, state.reached)
            PassportNote(stringResource(R.string.passport_sights_count_fmt, sights.reached, sights.total))
            AlongActionButton(
                text = stringResource(R.string.passport_open_sights),
                style = CtaStyle.SECONDARY,
                leadingGlyph = AlongGlyph.Star,
                modifier = Modifier.fillMaxWidth(),
                onClick = { props.onOpen(PassportTab.SIGHTS) },
            )
        }
    }
}

@Composable
internal fun PassportPanelLeaf(props: PassportPanelProps, onClose: () -> Unit) {
    val state by props.state.collectAsStateWithLifecycle()
    val latestOnLook by rememberUpdatedState(props.onLook)
    LaunchedEffect(Unit) { latestOnLook() }
    val language = rememberPassportLanguage()
    // A map without sights has the food alone.
    val tab = if (props.hasSights) props.tab else PassportTab.FOOD
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PanelHeader(
            glyph = if (tab == PassportTab.SIGHTS) AlongGlyph.Star else AlongGlyph.MapPin,
            title = stringResource(R.string.passport_title),
            subtitle = stringResource(R.string.passport_subtitle),
            onClose = onClose,
        )
        if (props.hasSights) {
            AlongUnderlineTabs(
                tabs = listOf(stringResource(R.string.passport_tab_sights), stringResource(R.string.passport_tab_food)),
                selectedIndex = tab.ordinal,
                onSelect = { props.onTab(PassportTab.entries[it]) },
            )
        }
        when (tab) {
            PassportTab.SIGHTS -> SightsPage(state.reached, language)
            PassportTab.FOOD -> FoodPage(state, props.regionId, language)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ColumnScope.SightsPage(reached: Set<String>, language: AdvisorLanguage) {
    val c = AlongTheme.colors
    val text = remember(language) { SightsPassportText(language) }
    var prefecture by rememberSaveable { mutableStateOf<KansaiPrefecture?>(null) }
    var filter by rememberSaveable { mutableStateOf(SightFilter.ALL) }
    val progress = remember(prefecture, reached) { SightsPassportEngine.progress(prefecture, reached) }
    Text(
        text = stringResource(R.string.passport_sights_count_fmt, progress.reached, progress.total),
        color = c.textPrimary,
        style = AlongTheme.typography.chipLabel,
        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
    )
    AlongMeterBar(fraction = progress.fraction, fillColor = c.statusGreen, trackColor = c.surfaceChip)
    PassportNote(stringResource(R.string.passport_sights_hint))
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (place in listOf(null) + KansaiPrefecture.entries) {
            val count = SightsPassportEngine.progress(place, reached)
            InteractiveFilterChip(
                label = "${place?.let(text::name) ?: stringResource(R.string.passport_filter_all)} ${count.reached}/${count.total}",
                selected = prefecture == place,
                onClick = { prefecture = place },
            )
        }
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (each in SightFilter.entries) {
            InteractiveFilterChip(
                label = stringResource(
                    when (each) {
                        SightFilter.ALL -> R.string.passport_filter_all
                        SightFilter.REACHED -> R.string.passport_filter_reached
                        SightFilter.NOT_REACHED -> R.string.passport_filter_not_reached
                    },
                ),
                selected = filter == each,
                onClick = { filter = each },
            )
        }
    }
    val shown = remember(prefecture, filter, reached) { SightsPassportEngine.shown(prefecture, filter, reached) }
    if (shown.isEmpty()) PassportNote(stringResource(R.string.passport_sights_none))
    else PassportCard { for (sight in shown) key(sight.id) { SightRow(sight, sight.id in reached, text) } }
}

/** One sight: its name with its rating beside it, what and where it is, and whether trains reach it. Read out as one. */
@Composable
private fun SightRow(sight: KansaiSight, isReached: Boolean, text: SightsPassportText) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val read = text.read(sight, isReached)
    Column(
        verticalArrangement = Arrangement.spacedBy(2.dp),
        modifier = Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = read },
    ) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            modifier = Modifier.fillMaxWidth(),
            leading = { leading ->
                Text(
                    text = text.name(sight),
                    color = c.textPrimary,
                    style = AlongTheme.typography.bodyCompact,
                    fontWeight = FontWeight.SemiBold,
                    modifier = leading,
                )
            },
            trailing = {
                Text(text = text.stars(sight), color = c.accentGoldText, style = AlongTheme.typography.chipLabel, maxLines = 1, softWrap = false)
            },
        )
        PassportNote("${text.title(sight.kind)} · ${text.name(sight.prefecture)}")
        PassportNote(text.state(isReached), if (isReached) c.statusGreen else c.textTertiary)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ColumnScope.FoodPage(state: PassportDesk.State, regionId: String?, language: AdvisorLanguage) {
    val c = AlongTheme.colors
    val home = DistrictJournalPresenter.homeRegion(regionId)
    var region by rememberSaveable(regionId) { mutableStateOf(DistrictJournalPresenter.firstRegion(home)) }
    val journal = remember(state.payload, region, language) { DistrictJournalPresenter(state.payload, region, language) }
    state.notice?.let { PassportNote(DistrictJournalPresenter.text(it, language), c.statusOrange) }
    DistrictJournalPresenter.elsewhereNote(home, language)?.let { PassportNote(it) }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (each in DistrictJournalPresenter.regions) {
            InteractiveFilterChip(DistrictJournalPresenter.title(each, language), selected = each == region, onClick = { region = each })
        }
    }
    Text(text = journal.summary, color = c.textPrimary, style = AlongTheme.typography.chipLabel)
    for (line in journal.lines) key(line.id) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.semantics(mergeDescendants = true) {}) {
            PassportTitle(line.name)
            PassportNote(line.progress, if (line.isEarned) c.statusGreen else c.textSecondary)
            AlongMeterBar(fraction = line.fraction, fillColor = c.statusGreen, trackColor = c.surfaceChip)
        }
        PassportCard { for (card in line.cards) key(card.id) { FoodRow(card) } }
    }
    PassportNote(stringResource(R.string.passport_footer))
}

@Composable
private fun FoodRow(card: DistrictJournalPresenter.Card) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    Column(
        verticalArrangement = Arrangement.spacedBy(2.dp),
        modifier = Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = card.read },
    ) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            modifier = Modifier.fillMaxWidth(),
            leading = { leading ->
                Text(
                    text = card.name,
                    color = c.textPrimary,
                    style = AlongTheme.typography.bodyCompact,
                    fontWeight = FontWeight.SemiBold,
                    modifier = leading,
                )
            },
            trailing = {
                Text(
                    text = "${card.stateTitle} ${card.doneSteps}/${card.totalSteps}",
                    color = if (card.isComplete) c.statusGreen else c.textSecondary,
                    style = AlongTheme.typography.chipLabel,
                )
            },
        )
        PassportNote(card.place)
        PassportNote(card.food, c.textPrimary)
        card.foodStory?.let { PassportNote(it) }
        card.clue?.let { PassportNote(it, c.accentTeal) }
    }
}

@Composable
private fun PassportCard(content: @Composable ColumnScope.() -> Unit) {
    val c = AlongTheme.colors
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.surfaceInset, RoundedCornerShape(12.dp))
            .border(1.dp, c.divider, RoundedCornerShape(12.dp))
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        content = content,
    )
}

@Composable
private fun PassportTitle(text: String) = Text(
    text = text,
    color = AlongTheme.colors.textPrimary,
    style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
    modifier = Modifier.semantics { heading() },
)

@Composable
private fun PassportNote(text: String, color: Color = AlongTheme.colors.textSecondary) =
    Text(text = text, color = color, style = AlongTheme.typography.microLabel)
