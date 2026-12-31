package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.DistrictJournalPresenter
import io.github.a91453.railwaygame.ExplorationBounty
import io.github.a91453.railwaygame.PassportDesk
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.StationMissionPresenter
import io.github.a91453.railwaygame.StationPassportLevel
import io.github.a91453.railwaygame.StationPassportPresenter
import io.github.a91453.railwaygame.StationPassportRegion
import io.github.a91453.railwaygame.StationStampRecords
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongColors
import io.github.a91453.railwaygame.ui.theme.AlongTheme

// Decision 2507: the passport's pages of station stamps and of exploration missions. The panel that
// holds them (PassportPanel.kt) has the other three: local food, the railway passport and the sights.

/** How many stamps the page begins with, and how many more a tap shows: a long journey has hundreds. */
internal const val STAMPS_PER_PAGE = 20

/** The rank, each region's badge, the stations nearest their next level, and the stamps collected. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ColumnScope.StationStampsPage(state: PassportDesk.State, regionId: String?, language: AdvisorLanguage) {
    val c = AlongTheme.colors
    val records = state.stamps?.records ?: StationStampRecords()
    val home = StationPassportPresenter.home(regionId)
    val page = remember(records, state.stations, home, language) { StationPassportPresenter(records, state.stations, home, language) }
    state.stamps?.notice?.let { PassportNote(DistrictJournalPresenter.text(it, language), c.statusOrange) }
    StationPassportPresenter.news(state.news, language)?.let {
        Text(
            text = it,
            color = c.statusGreen,
            style = AlongTheme.typography.cardTitle,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        )
    }
    PassportCard {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.semantics(mergeDescendants = true) {}) {
            Text(text = page.rank.title, color = c.textPrimary, style = AlongTheme.typography.metricValueLarge)
            AlongMeterBar(fraction = page.rank.share, fillColor = c.accentTeal, trackColor = c.surfaceChip)
            PassportNote("${page.rank.points} · ${page.rank.next}")
            Text(text = page.rank.stamps, color = c.textPrimary, style = AlongTheme.typography.chipLabel)
        }
    }
    PassportTitle(stringResource(R.string.passport_stamps_regions))
    PassportCard { for (region in page.regions) key(region.id) { RegionRow(region) } }
    if (page.suggestions.isNotEmpty()) {
        PassportTitle(stringResource(R.string.passport_stamps_next))
        PassportCard {
            for (each in page.suggestions) key(each.id) { MeterRow(each.name, each.state, each.next, each.share, c.textSecondary) }
        }
    }
    PassportTitle(stringResource(R.string.passport_stamps_collected))
    if (page.stamps.isEmpty()) {
        PassportNote(stringResource(R.string.passport_stamps_empty))
    } else {
        var shown by rememberSaveable { mutableStateOf<StationPassportRegion?>(null) }
        var limit by rememberSaveable(shown) { mutableIntStateOf(STAMPS_PER_PAGE) }
        val places = page.regions.filter { it.collected > 0 }
        if (places.size > 1) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                InteractiveFilterChip(stringResource(R.string.passport_filter_all), selected = shown == null, onClick = { shown = null })
                for (each in places) key(each.id) {
                    InteractiveFilterChip("${each.title} ${each.collected}", selected = shown == each.id, onClick = { shown = each.id })
                }
            }
        }
        val stamps = page.stamps.filter { shown == null || it.region == shown }
        PassportCard { for (stamp in stamps.take(limit)) key(stamp.id) { StationStampRow(stamp) } }
        if (stamps.size > limit) {
            AlongActionButton(
                text = stringResource(R.string.passport_stamps_more),
                style = CtaStyle.SECONDARY,
                modifier = Modifier.fillMaxWidth(),
                onClick = { limit += STAMPS_PER_PAGE },
            )
        }
    }
    PassportNote(stringResource(R.string.passport_stamps_footer))
}

@Composable
private fun RegionRow(region: StationPassportPresenter.Region) = MeterRow(
    region.title, region.figure, listOfNotNull(region.badge, region.next).joinToString(" · "), region.share,
    if (region.isComplete) AlongTheme.colors.statusGreen else AlongTheme.colors.textSecondary,
)

/** A name with its figure beside it, how far it is, and what comes next. Read out as one. */
@Composable
private fun MeterRow(name: String, figure: String, next: String, share: Float, figureColor: Color) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    Column(
        verticalArrangement = Arrangement.spacedBy(4.dp),
        modifier = Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "$name\n$figure\n$next" },
    ) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            modifier = Modifier.fillMaxWidth(),
            leading = { leading ->
                Text(name, color = c.textPrimary, style = AlongTheme.typography.bodyCompact, fontWeight = FontWeight.SemiBold, modifier = leading)
            },
            trailing = { Text(figure, color = figureColor, style = AlongTheme.typography.chipLabel) },
        )
        AlongMeterBar(fraction = share, fillColor = c.accentTeal, trackColor = c.surfaceChip)
        PassportNote(next)
    }
}

/** A station's stamp in its own frame, its level, when it was collected and what its next level takes. Read out as one. */
@Composable
private fun StationStampRow(stamp: StationPassportPresenter.Stamp) {
    val c = AlongTheme.colors
    Row(
        modifier = Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = stamp.read },
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        StampMark(stamp.frame, emblem = null, isUnlocked = true, side = 48.dp)
        Column(verticalArrangement = Arrangement.spacedBy(3.dp), modifier = Modifier.weight(1f)) {
            Text(text = stamp.name, color = c.textPrimary, style = AlongTheme.typography.cardTitle)
            Text(text = stamp.levelTitle, color = levelColor(stamp.level, c), style = AlongTheme.typography.chipLabel)
            PassportNote(stamp.detail)
            stamp.counts?.let { PassportNote(it) }
            AlongMeterBar(fraction = stamp.share, fillColor = levelColor(stamp.level, c), trackColor = c.surfaceChip)
            PassportNote(stamp.next)
        }
    }
}

/** A level's colour, the theme's own; its name is always beside it. */
private fun levelColor(level: StationPassportLevel, c: AlongColors): Color = when (level) {
    StationPassportLevel.UNCOLLECTED -> c.textTertiary
    StationPassportLevel.INK -> c.accentTeal
    StationPassportLevel.BRONZE -> c.statusOrange
    StationPassportLevel.SILVER -> c.textSecondary
    StationPassportLevel.GOLD -> c.accentGoldText
}

/** The sixteen missions: those of the map in play and of every map, and the other regions' a tap away. */
@Composable
internal fun ColumnScope.ExplorationMissionsPage(state: PassportDesk.State, language: AdvisorLanguage) {
    val c = AlongTheme.colors
    val records = state.stamps?.records ?: StationStampRecords()
    val page = remember(records, state.world, language) { StationMissionPresenter(state.world, records, language) }
    var showsOthers by rememberSaveable { mutableStateOf(false) }
    state.stamps?.notice?.let { PassportNote(DistrictJournalPresenter.text(it, language), c.statusOrange) }
    Text(
        text = ExplorationBounty.summary(page.completed, page.total, language),
        color = c.textPrimary,
        style = AlongTheme.typography.chipLabel,
        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
    )
    AlongMeterBar(fraction = if (page.total == 0) 0f else page.completed.toFloat() / page.total, fillColor = c.statusGreen, trackColor = c.surfaceChip)
    for (mission in page.featured) key(mission.id) { MissionCard(mission) }
    if (page.others.isNotEmpty()) {
        AlongActionButton(
            text = ExplorationBounty.otherRegionsToggle(showsOthers, page.others.size, language),
            style = CtaStyle.SECONDARY,
            modifier = Modifier.fillMaxWidth(),
            onClick = { showsOthers = !showsOthers },
        )
        if (showsOthers) for (mission in page.others) key(mission.id) { MissionCard(mission) }
    }
    PassportNote(stringResource(R.string.passport_missions_footer))
}

/** A mission: what it asks for, how far it is, its stations ticked off, and what to do next. Read out as one. */
@Composable
private fun MissionCard(mission: StationMissionPresenter.Mission) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    Column(Modifier.clearAndSetSemantics { contentDescription = mission.read }) {
        PassportCard {
            AlongAdaptiveRow(
                stacked = policy.stackTrailingContent,
                modifier = Modifier.fillMaxWidth(),
                leading = { leading -> Text(mission.title, color = c.textPrimary, style = AlongTheme.typography.cardTitle, modifier = leading) },
                trailing = {
                    Text(mission.figure, color = if (mission.isCompleted) c.statusGreen else c.textSecondary, style = AlongTheme.typography.chipLabel)
                },
            )
            PassportNote(mission.region)
            PassportNote(mission.description, c.textPrimary)
            AlongMeterBar(
                fraction = mission.share,
                fillColor = if (mission.isCompleted) c.statusGreen else c.accentTeal,
                trackColor = c.surfaceChip,
            )
            PassportSteps(mission.stops.map { it.name to it.isReached })
            PassportNote(mission.hint, if (mission.isCompleted) c.statusGreen else c.accentTeal)
        }
    }
}

/** Steps or stations side by side, those done with a tick. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun PassportSteps(steps: List<Pair<String, Boolean>>) {
    if (steps.isEmpty()) return
    val c = AlongTheme.colors
    FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        for ((name, isDone) in steps) {
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                AlongGlyphIcon(glyph = if (isDone) AlongGlyph.Check else AlongGlyph.Minus, tint = if (isDone) c.statusGreen else c.textTertiary, size = 11.dp)
                PassportNote(name, if (isDone) c.textPrimary else c.textSecondary)
            }
        }
    }
}

/** The goals' line of the passport: the rank, the stamps and the missions done. */
@Composable
internal fun PassportStampsLine(state: PassportDesk.State, language: AdvisorLanguage) {
    val records = state.stamps?.records ?: StationStampRecords()
    val stamps = remember(records, language) { StationPassportPresenter(records, emptyList(), null, language).rank }
    val missions = remember(records, state.world, language) { StationMissionPresenter(state.world, records, language) }
    PassportNote("${stamps.title} · ${stamps.stamps}")
    PassportNote(ExplorationBounty.summary(missions.completed, missions.total, language))
}
