package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.CabAnnouncerFollowCoordinator
import io.github.a91453.railwaygame.GameHolidayCalendar
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.MiniMapLineStops
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.SeasonalTourismBoard
import io.github.a91453.railwaygame.SeasonalTourismCard
import io.github.a91453.railwaygame.SeasonalTourismDestination
import io.github.a91453.railwaygame.SeasonalTourismScene
import io.github.a91453.railwaygame.SeasonalTourismSpecialSpec
import io.github.a91453.railwaygame.StationPlace
import io.github.a91453.railwaygame.WorldFrame
import io.github.a91453.railwaygame.WorldRegionInfo
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

// Decision 2584: the seasonal sightseeing specials in the goals panel (iOS's
// sights panel, decision 1618), each with its "View now".

/** What the section reads, and what "View now" does. */
class SeasonalSpecialsProps internal constructor(
    internal val frameFlow: StateFlow<WorldFrame?>,
    internal val linesFlow: StateFlow<List<LineSummary>>,
    internal val lineStopsFlow: StateFlow<Map<Long, MiniMapLineStops>>,
    internal val trainLinesFlow: StateFlow<Map<Long, Int>>,
    internal val stations: List<StationPlace>,
    internal val region: WorldRegionInfo?,
    /** The sets the player dressed the lines as, by line index. */
    internal val wornSetKeys: Map<Int, String>,
    internal val onFollow: (Long) -> Unit,
    internal val onShowStation: (StationPlace) -> Unit,
) {
    /** The game as it is at this moment. */
    internal fun scene(): SeasonalTourismScene {
        val frame = frameFlow.value
        val stops = lineStopsFlow.value
        return SeasonalTourismScene(
            region = region,
            stations = stations,
            trains = frame?.let { SeasonalTourismScene.trainsOf(it.trains3d, it.train3dCount, trainLinesFlow.value) }.orEmpty(),
            wornSetKeys = wornSetKeys,
            stopsByLineIndex = linesFlow.value.mapNotNull { line -> stops[line.id]?.let { line.index to it.stationIndices } }.toMap(),
        )
    }
}

@Composable
internal fun SeasonalSpecialsSection(props: SeasonalSpecialsProps) {
    // The frame changes many times a second, the month once in thirty days.
    val monthFlow = remember(props.frameFlow) { props.frameFlow.map { it?.let(::monthOf) }.distinctUntilChanged() }
    val month by monthFlow.collectAsStateWithLifecycle(initialValue = props.frameFlow.value?.let(::monthOf))
    val lines by props.linesFlow.collectAsStateWithLifecycle()
    val stops by props.lineStopsFlow.collectAsStateWithLifecycle()
    val trainLines by props.trainLinesFlow.collectAsStateWithLifecycle()
    val shownMonth = month ?: return
    val lineKey = remember(lines) { lines.map { it.id to it.stopCount } }
    val board = remember(shownMonth, props.stations, props.region, props.wornSetKeys, lineKey, stops, trainLines) {
        val scene = props.scene()
        SeasonalTourismBoard(
            month = shownMonth,
            openedStationNames = props.stations.filterNot { it.isDepot }.map { it.name },
            mapRegion = SeasonalTourismBoard.mapRegion(CabAnnouncerFollowCoordinator.regionOf(props.region?.regionId)),
            visits = SeasonalTourismSpecialSpec.catalog.associate { it.id to scene.visit(it) },
        )
    }
    val language = rememberPassportLanguage()
    val visit: (String) -> Unit = { id ->
        when (val to = SeasonalTourismSpecialSpec.spec(id)?.let { props.scene().destination(it) }) {
            is SeasonalTourismDestination.Train -> props.onFollow(to.id)
            is SeasonalTourismDestination.Station -> props.onShowStation(to.station)
            null -> Unit
        }
    }
    PassportCard {
        PassportTitle(SeasonalTourismBoard.HEADER.text(language))
        board.emptyText(language)?.let { PassportNote(it) }
        for (card in board.featuredCards(language)) key(card.id) { SeasonalSpecialCard(card) { visit(card.id) } }
        if (board.elsewhere.isNotEmpty()) {
            var showsElsewhere by rememberSaveable { mutableStateOf(false) }
            val state = stringResource(if (showsElsewhere) R.string.sources_section_expanded else R.string.sources_section_collapsed)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
                    .clickable(
                        role = Role.Button,
                        onClickLabel = stringResource(if (showsElsewhere) R.string.a11y_collapse else R.string.a11y_expand),
                    ) { showsElsewhere = !showsElsewhere }
                    .semantics { stateDescription = state },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = board.elsewhereTitle(language),
                    color = AlongTheme.colors.textPrimary,
                    style = AlongTheme.typography.bodyCompact.copy(fontWeight = FontWeight.Bold),
                    modifier = Modifier.weight(1f),
                )
                Text(
                    text = if (showsElsewhere) "▾" else "▸",
                    color = AlongTheme.colors.textSecondary,
                    style = AlongTheme.typography.cardTitle,
                    modifier = Modifier.clearAndSetSemantics {},
                )
            }
            if (showsElsewhere) {
                for (card in board.elsewhereCards(language)) key(card.id) { SeasonalSpecialCard(card) { visit(card.id) } }
            }
        }
        PassportNote(SeasonalTourismBoard.FOOTER.text(language))
    }
}

private fun monthOf(frame: WorldFrame): Int = GameHolidayCalendar.dateOfDay(Math.floorDiv(frame.seconds, 86_400L)).month

/** One special: its words as iOS has them, then why it cannot be seen, and the button. */
@Composable
private fun SeasonalSpecialCard(card: SeasonalTourismCard, onVisit: () -> Unit) {
    val c = AlongTheme.colors
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(3.dp), modifier = Modifier.semantics(mergeDescendants = true) {}) {
            Text(text = card.title, color = c.textPrimary, style = AlongTheme.typography.bodyCompact.copy(fontWeight = FontWeight.Bold))
            Text(
                text = card.phaseText,
                color = if (card.isInSeason) c.accentTeal else c.textSecondary,
                style = AlongTheme.typography.chipLabel,
            )
            PassportNote(card.scheduleText)
            PassportNote(card.trainText)
            PassportNote(card.readinessText, color = if (card.isEligible) c.textPrimary else c.textSecondary)
            card.forecastText?.let { PassportNote(it) }
            PassportNote(card.summary)
        }
        card.visitNote?.let { PassportNote(it, color = c.textPrimary) }
        AlongActionButton(
            text = card.visitText,
            style = CtaStyle.TEAL,
            enabled = card.canVisit,
            modifier = Modifier.fillMaxWidth(),
            onClick = onVisit,
        )
    }
}
