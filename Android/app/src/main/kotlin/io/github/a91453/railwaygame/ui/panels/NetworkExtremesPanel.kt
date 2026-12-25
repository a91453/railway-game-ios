package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.AdvisorText
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.NetworkExtremes
import io.github.a91453.railwaygame.NetworkExtremesEngine
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme

// Decision 2028: the network's records (decision 2023) in words and on a
// panel, in the words of iOS decision 2011 (`NetworkExtremes.sections(in:)`,
// `NetworkExtremesView`). The words are pure Kotlin, JVM-testable.
// `NetworkRecordsPanels.kt` opens the panel (decision 2034).

/** The languages the records are told in: the game's three. */
typealias ExtremesLanguage = AdvisorLanguage

/** What the records panel says, ready to lay out. */
data class NetworkExtremesPresentation(
    val title: String,
    /** The kinds of record there are, in [Kind]'s order; one nobody holds is left out. */
    val blocks: List<Block>,
    /** How to get a first record; only where there is none. */
    val guide: Guide?,
) {
    enum class Kind { FARTHEST, SPAN, HUB, LONGEST_LINE, MOST_STATIONS, BUSIEST_LINES }

    /** One kind of record under its heading; never without a row. */
    data class Block(val kind: Kind, val title: String, val rows: List<Row>)

    data class Row(
        /** Which of the block's records this is; `null` where the heading says it. */
        val label: String?,
        /** The station, the two stations or the line that holds it. */
        val holder: String,
        /** With what; `null` when there is nothing more to say. */
        val detail: String?,
        /** Decision 2034: who holds it, to go to on the map: one, or the two stations of the span. */
        val targets: List<Target> = emptyList(),
    )

    /** A station or a line that holds a record, by the ID the engine was given. */
    sealed interface Target {
        val name: String

        data class Station(val stationId: Long, override val name: String) : Target
        data class Line(val lineId: Long, override val name: String) : Target
    }

    data class Guide(val title: String, val text: String)
}

/** [extremes] in words. They are told in the order given: who holds a record is the engine's to say. */
fun buildNetworkExtremesPresentation(extremes: NetworkExtremes, language: ExtremesLanguage): NetworkExtremesPresentation {
    val blocks = NetworkExtremesPresentation.Kind.entries.mapNotNull { kind ->
        rows(kind, extremes, language).takeIf { it.isNotEmpty() }
            ?.let { NetworkExtremesPresentation.Block(kind, blockTitle(kind, language), it) }
    }
    return NetworkExtremesPresentation(
        title = language.pick("Network Records", "路網之最", "路線網の記録"),
        blocks = blocks,
        guide = if (blocks.isNotEmpty()) {
            null
        } else {
            NetworkExtremesPresentation.Guide(
                title = language.pick("No Records Yet", "還沒有紀錄", "記録はまだありません"),
                text = language.pick(
                    "Run your first passenger line to set your network's records.",
                    "開通第一條載客路線，就會有路網紀錄。",
                    "最初の旅客路線を開業すると、路線網の記録が表示されます。",
                ),
            )
        },
    )
}

private fun blockTitle(kind: NetworkExtremesPresentation.Kind, language: ExtremesLanguage): String = when (kind) {
    NetworkExtremesPresentation.Kind.FARTHEST -> language.pick("Stations", "車站", "駅")
    NetworkExtremesPresentation.Kind.SPAN -> language.pick("Farthest apart", "相距最遠的兩站", "最も離れた2駅")
    NetworkExtremesPresentation.Kind.HUB -> language.pick("Busiest interchange", "最多路線交會的車站", "最も多くの路線が集まる駅")
    NetworkExtremesPresentation.Kind.LONGEST_LINE -> language.pick("Longest line", "最長的路線", "最長の路線")
    NetworkExtremesPresentation.Kind.MOST_STATIONS ->
        language.pick("Line with the most stations", "車站最多的路線", "駅が最も多い路線")
    NetworkExtremesPresentation.Kind.BUSIEST_LINES ->
        language.pick("Busiest Lines Yesterday", "昨日最熱門路線", "昨日の利用者数トップ路線")
}

private fun rows(
    kind: NetworkExtremesPresentation.Kind,
    extremes: NetworkExtremes,
    language: ExtremesLanguage,
): List<NetworkExtremesPresentation.Row> = when (kind) {
    NetworkExtremesPresentation.Kind.FARTHEST -> NetworkExtremes.Direction.entries.mapNotNull { direction ->
        extremes.farthest[direction]?.let { station ->
            NetworkExtremesPresentation.Row(
                label = directionTitle(direction, language),
                holder = station.name,
                detail = station.coordinate?.let { NetworkExtremesEngine.coordinateText(it, language) },
                targets = targets(station),
            )
        }
    }
    NetworkExtremesPresentation.Kind.SPAN -> only(extremes.span, { targets(it.from, it.to) }) { span ->
        val apart = spanText(span.metres, language)
        "${span.from.name} ↔ ${span.to.name}" to
            language.pick("$apart in a straight line", "直線距離 $apart", "直線距離 $apart")
    }
    NetworkExtremesPresentation.Kind.HUB -> only(extremes.hub, { targets(it.station) }) { hub ->
        hub.station.name to
            language.pick("Change between ${hub.lines} lines", "可轉乘 ${hub.lines} 條路線", "${hub.lines}路線を乗り換え可能")
    }
    NetworkExtremesPresentation.Kind.LONGEST_LINE -> only(extremes.longestLine, ::targets) { line ->
        line.name to NetworkExtremesEngine.distanceText(line.figure, language)
    }
    NetworkExtremesPresentation.Kind.MOST_STATIONS -> only(extremes.mostStations, ::targets) { line ->
        val count = AdvisorText.grouped(line.figure)
        line.name to language.pick("$count stations", "$count 座車站", "${count}駅")
    }
    NetworkExtremesPresentation.Kind.BUSIEST_LINES -> extremes.busiestLines.mapIndexed { index, line ->
        val place = index + 1
        NetworkExtremesPresentation.Row(
            label = language.pick("Rank $place", "第 $place 名", "${place}位"),
            holder = line.name,
            detail = ridersText(line.figure, language),
            targets = targets(line),
        )
    }
}

/** The one row of a record its block's heading names, as who holds it and with what; none where nobody does. */
private fun <Record : Any> only(
    record: Record?,
    targets: (Record) -> List<NetworkExtremesPresentation.Target>,
    say: (Record) -> Pair<String, String>,
): List<NetworkExtremesPresentation.Row> = listOfNotNull(
    record?.let { held -> say(held).let { (holder, detail) -> NetworkExtremesPresentation.Row(null, holder, detail, targets(held)) } },
)

private fun targets(vararg stations: NetworkExtremes.StationRecord): List<NetworkExtremesPresentation.Target> =
    stations.map { NetworkExtremesPresentation.Target.Station(it.stationId, it.name) }

private fun targets(line: NetworkExtremes.LineRecord): List<NetworkExtremesPresentation.Target> =
    listOf(NetworkExtremesPresentation.Target.Line(line.lineId, line.name))

private fun directionTitle(direction: NetworkExtremes.Direction, language: ExtremesLanguage): String = when (direction) {
    NetworkExtremes.Direction.NORTH -> language.pick("Northernmost station", "最北端車站", "最北端の駅")
    NetworkExtremes.Direction.SOUTH -> language.pick("Southernmost station", "最南端車站", "最南端の駅")
    NetworkExtremes.Direction.EAST -> language.pick("Easternmost station", "最東端車站", "最東端の駅")
    NetworkExtremes.Direction.WEST -> language.pick("Westernmost station", "最西端車站", "最西端の駅")
}

private fun ridersText(riders: Long, language: ExtremesLanguage): String {
    val count = AdvisorText.grouped(riders)
    return language.pick(if (riders == 1L) "1 rider" else "$count riders", "$count 人次", "${count}人")
}

/** Whole metres below a kilometre, which a tenth of one would tell too roughly; from there on, kilometres. */
private fun spanText(metres: Long, language: ExtremesLanguage): String =
    if (metres < 1_000) {
        language.pick("$metres m", "$metres 公尺", "$metres m")
    } else {
        NetworkExtremesEngine.distanceText(metres, language)
    }

/**
 * The network's records, a card for each kind. Where the height is limited
 * the title stays and the cards scroll under it; inside a host that already
 * scrolls, as the HUD's panels are, it is as tall as its cards.
 *
 * Decision 2034: with [onLocate] a record is pressed to go to who holds it, the
 * span's two stations each by a button of its own; a line's own colour
 * ([lineColors], by its ID) stands beside its name, as on iOS.
 */
@Suppress("ModifierParameter") // The order the task fixed; callers name what they pass.
@Composable
fun NetworkExtremesPanel(
    presentation: NetworkExtremesPresentation,
    onClose: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
    lineColors: Map<Long, Int> = emptyMap(),
    onLocate: ((NetworkExtremesPresentation.Target) -> Unit)? = null,
) {
    BoxWithConstraints(modifier = modifier.fillMaxWidth()) {
        // One scroller inside another of the same direction is measured without a limit, which Compose refuses.
        val scrolls = constraints.hasBoundedHeight
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            ExtremesHeader(presentation.title, onClose)
            Column(
                modifier = if (scrolls) Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()) else Modifier,
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                presentation.guide?.let { ExtremesGuide(it) }
                for (block in presentation.blocks) ExtremesBlockCard(block, lineColors, onLocate)
            }
        }
    }
}

@Composable
internal fun ExtremesHeader(title: String, onClose: (() -> Unit)?) {
    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(
            text = title,
            color = AlongTheme.colors.textPrimary,
            style = AlongTheme.typography.panelTitle,
            modifier = Modifier.weight(1f).semantics { heading() },
        )
        if (onClose != null) {
            AlongHudIconTile(
                glyph = AlongGlyph.Close,
                contentDescription = stringResource(R.string.action_close),
                circular = true,
                elevated = false,
                tileSize = 32.dp,
                onClick = onClose,
            )
        }
    }
}

@Composable
private fun ExtremesGuide(guide: NetworkExtremesPresentation.Guide) {
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.accentTeal) {
        Text(
            text = guide.title,
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.semantics { heading() },
        )
        Text(text = guide.text, color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
    }
}

@Composable
private fun ExtremesBlockCard(
    block: NetworkExtremesPresentation.Block,
    lineColors: Map<Long, Int>,
    onLocate: ((NetworkExtremesPresentation.Target) -> Unit)?,
) {
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.borderStrong) {
        Text(
            text = block.title,
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.semantics { heading() },
        )
        block.rows.forEachIndexed { index, row ->
            if (index > 0) HorizontalDivider(color = c.divider)
            ExtremesRow(row, lineColors, onLocate)
        }
    }
}

/** One record, read out as one; the figure goes under the name where the two do not fit side by side. */
@Composable
private fun ExtremesRow(
    row: NetworkExtremesPresentation.Row,
    lineColors: Map<Long, Int>,
    onLocate: ((NetworkExtremesPresentation.Target) -> Unit)?,
) {
    val c = AlongTheme.colors
    val only = row.targets.singleOrNull()
    val showOnMap = stringResource(
        if (only is NetworkExtremesPresentation.Target.Line) R.string.network_overview_show_line else R.string.network_overview_fly_here,
    )
    val press = if (only != null && onLocate != null) {
        Modifier.heightIn(min = MIN_TOUCH_TARGET_DP).clickable(onClickLabel = showOnMap, role = Role.Button) { onLocate(only) }
    } else {
        Modifier
    }
    Row(
        modifier = Modifier.fillMaxWidth().then(press).semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            row.label?.let { Text(text = it, color = c.textTertiary, style = AlongTheme.typography.chipLabel) }
            // Names and figures are read whole: never cut short.
            FlowRow(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Row(
                    modifier = Modifier.padding(end = 12.dp).align(Alignment.CenterVertically),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    (only as? NetworkExtremesPresentation.Target.Line)?.let { lineColors[it.lineId] }?.let { rgb ->
                        Box(Modifier.size(width = 6.dp, height = 16.dp).background(Color(0xFF000000.toInt() or rgb), RoundedCornerShape(2.dp)))
                    }
                    Text(text = row.holder, color = c.textPrimary, style = AlongTheme.typography.metricValue)
                }
                row.detail?.let {
                    Text(
                        text = it,
                        color = c.textSecondary,
                        style = AlongTheme.typography.bodyCompact,
                        modifier = Modifier.align(Alignment.CenterVertically),
                    )
                }
            }
        }
        if (only != null && onLocate != null) AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = c.accentTeal, size = 14.dp)
    }
    if (row.targets.size > 1 && onLocate != null) {
        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            for (target in row.targets) {
                AlongActionButton(text = target.name, style = CtaStyle.SECONDARY, leadingGlyph = AlongGlyph.MapPin) { onLocate(target) }
            }
        }
    }
}
