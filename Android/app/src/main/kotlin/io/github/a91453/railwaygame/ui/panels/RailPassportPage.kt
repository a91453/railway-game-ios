package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Matrix
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.RailPassportPresenter
import io.github.a91453.railwaygame.RailPassportStampEmblem
import io.github.a91453.railwaygame.RailPassportStampEmblem.Command
import io.github.a91453.railwaygame.RailPassportStore
import io.github.a91453.railwaygame.StationPassportFrame
import io.github.a91453.railwaygame.StationPassportRegion
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.theme.AlongColors
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.TransitLineColors
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/**
 * Decision 2323: the railway passport's page (iOS's `RailPassportPage`, decision 2322): how much of it
 * is done, then each region's city stamps and postcards. The player's own region is open, the others a
 * tap away. The panel that holds it keeps clear of the screen's safe area and scrolls it. Decision
 * 2339: a stamp and a postcard each open a page of their own (RailPassportDetailDialog.kt).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun RailPassportPage(opened: RailPassportStore.Opened, regionId: String?, language: AdvisorLanguage) {
    val c = AlongTheme.colors
    val page = remember(opened.progress, language) { RailPassportPresenter(opened.progress, language) }
    var unfolded by rememberSaveable(regionId) { mutableStateOf(listOf(RailPassportPresenter.homeRegion(regionId))) }
    var stampShown by rememberSaveable { mutableStateOf<String?>(null) }
    var postcardShown by rememberSaveable { mutableStateOf<String?>(null) }
    opened.notice?.let { PassportNote(RailPassportPresenter.text(it, language), c.statusOrange) }
    // The rarest of what was completed last.
    opened.events.lastOrNull()?.let {
        Text(
            text = RailPassportPresenter.text(it, language),
            color = c.statusGreen,
            style = AlongTheme.typography.cardTitle,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        )
    }
    PassportCard {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.semantics(mergeDescendants = true) {}) {
            Text(text = page.percent, color = c.textPrimary, style = AlongTheme.typography.metricValueLarge)
            AlongMeterBar(fraction = page.share.toFloat(), fillColor = c.accentTeal, trackColor = c.surfaceChip)
            // Side by side where they fit, else one under the other.
            FlowRow(horizontalArrangement = Arrangement.spacedBy(20.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                for (count in listOf(page.stamps, page.postcards)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(text = count.title, color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
                        Text(text = count.figure, color = c.textPrimary, style = AlongTheme.typography.metricValue)
                    }
                }
            }
        }
    }
    PassportNote(stringResource(R.string.passport_rail_hint))
    for (region in page.regions) key(region.id) {
        val isOpen = region.id in unfolded
        RegionHeader(region, isOpen) { unfolded = if (isOpen) unfolded - region.id else unfolded + region.id }
        if (isOpen) {
            for (stamp in region.stamps) key(stamp.id) { StampRow(stamp, language) { stampShown = stamp.id } }
            for (postcard in region.postcards) key(postcard.id) { PostcardRow(postcard, language) { postcardShown = postcard.id } }
        }
    }
    stampShown?.let { id ->
        remember(id, opened.progress, language) { RailPassportPresenter.stampDetail(id, opened.progress, language) }
            ?.let { RailPassportStampDialog(it, language) { stampShown = null } }
    }
    postcardShown?.let { id ->
        remember(id, opened.progress, language) { RailPassportPresenter.postcardDetail(id, opened.progress, language) }
            ?.let { RailPassportPostcardDialog(it, language) { postcardShown = null } }
    }
}

/** A row's card: read out as one, [read], and opening what [hint] says. */
@Composable
private fun OpeningCard(read: String, hint: String, onOpen: () -> Unit, content: @Composable RowScope.() -> Unit) {
    Box(
        Modifier
            .clip(RoundedCornerShape(12.dp))
            .clickable(role = Role.Button, onClickLabel = hint, onClick = onOpen)
            .clearAndSetSemantics { contentDescription = read },
    ) {
        PassportCard {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(modifier = Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(12.dp), content = content)
                AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = AlongTheme.colors.textSecondary, size = 14.dp)
            }
        }
    }
}

/** A region's name and count; folds and unfolds its stamps and postcards. */
@Composable
private fun RegionHeader(region: RailPassportPresenter.Region, isOpen: Boolean, onToggle: () -> Unit) {
    val c = AlongTheme.colors
    val state = stringResource(if (isOpen) R.string.sources_section_expanded else R.string.sources_section_collapsed)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .clickable(
                role = Role.Button,
                onClickLabel = stringResource(if (isOpen) R.string.a11y_collapse else R.string.a11y_expand),
                onClick = onToggle,
            )
            .semantics {
                heading()
                stateDescription = state
            },
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        AlongGlyphIcon(glyph = glyph(region.id), tint = c.accentTeal)
        Text(text = region.title, color = c.textPrimary, style = AlongTheme.typography.cardTitle, modifier = Modifier.weight(1f))
        Text(text = region.figure, color = c.textSecondary, style = AlongTheme.typography.metricValue)
        AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = c.textSecondary, size = 14.dp, modifier = Modifier.rotate(if (isOpen) -90f else 90f))
    }
}

/** A city's stamp: grey with how far it is and what to do, then in its ink with what it gave. Read out as one. */
@Composable
private fun StampRow(stamp: RailPassportPresenter.Stamp, language: AdvisorLanguage, onOpen: () -> Unit) {
    val c = AlongTheme.colors
    val read = (listOfNotNull(stamp.name, stamp.emblemLabel, stamp.state) + (if (stamp.isUnlocked) emptyList() else stamp.counts) + stamp.detail).joinToString("\n")
    OpeningCard(read, RailPassportPresenter.stampHint(language), onOpen) {
        StampMark(stamp.frame, stamp.emblem, stamp.isUnlocked)
        Column(verticalArrangement = Arrangement.spacedBy(5.dp), modifier = Modifier.weight(1f)) {
            Text(text = stamp.name, color = c.textPrimary, style = AlongTheme.typography.cardTitle)
            stamp.emblemLabel?.let { PassportNote(it) }
            Text(
                text = stamp.state,
                color = if (stamp.isUnlocked) c.statusGreen else c.textSecondary,
                style = AlongTheme.typography.chipLabel,
            )
            if (!stamp.isUnlocked) {
                AlongMeterBar(fraction = stamp.share.toFloat(), fillColor = c.accentTeal, trackColor = c.surfaceChip)
                Text(text = stamp.counts.joinToString(" · "), color = c.textPrimary, style = AlongTheme.typography.chipLabel)
            }
            Text(text = stamp.detail, color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
        }
    }
}

/** A postcard: its landmark, from where, with what settings, and its tip. Read out as one. */
@Composable
private fun PostcardRow(postcard: RailPassportPresenter.Postcard, language: AdvisorLanguage, onOpen: () -> Unit) {
    val c = AlongTheme.colors
    val read = listOf(postcard.title, postcard.state, postcard.vantage, postcard.settings, postcard.tip).joinToString("\n")
    OpeningCard(read, RailPassportPresenter.postcardHint(language), onOpen) {
        AlongGlyphIcon(
            glyph = if (postcard.isCollected) AlongGlyph.Check else if (postcard.isFromTheTrain) AlongGlyph.Train else AlongGlyph.Camera3D,
            tint = if (postcard.isCollected) c.statusGreen else c.textSecondary,
            size = 22.dp,
        )
        Column(verticalArrangement = Arrangement.spacedBy(3.dp), modifier = Modifier.weight(1f)) {
            Text(text = postcard.title, color = c.textPrimary, style = AlongTheme.typography.cardTitle)
            Text(
                text = "${postcard.state} · ${postcard.vantage}",
                color = if (postcard.isCollected) c.statusGreen else c.textSecondary,
                style = AlongTheme.typography.chipLabel,
            )
            Text(text = postcard.settings, color = c.textPrimary, style = AlongTheme.typography.bodyCompact, fontWeight = FontWeight.SemiBold)
            Text(text = postcard.tip, color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
        }
    }
}

// The stamp

/** A stamp in one of the passport's five frames, a heavy line and a thin one inside it, round its emblem. The row says what it is. */
@Composable
internal fun StampMark(frame: StationPassportFrame, emblem: RailPassportStampEmblem?, isUnlocked: Boolean, side: Dp = 68.dp) {
    val c = AlongTheme.colors
    val ink = if (isUnlocked) stampInk(frame, c) else c.textTertiary
    // Its lines are as heavy at any size.
    val unit = side / 68f
    Box(modifier = Modifier.size(side).rotate(if (isUnlocked) -6f else 0f).clearAndSetSemantics {}) {
        Canvas(Modifier.fillMaxSize().padding(unit * 3)) {
            val outline = outline(frame, size)
            drawPath(outline, ink.copy(alpha = if (isUnlocked) 0.14f else 0.06f))
            drawPath(outline, ink, style = Stroke(width = (unit * 3).toPx(), join = StrokeJoin.Round))
            val dashes = if (isUnlocked) null else PathEffect.dashPathEffect(floatArrayOf((unit * 3).toPx(), (unit * 3).toPx()))
            scale(0.8f) { drawPath(outline, ink, style = Stroke(width = unit.toPx(), join = StrokeJoin.Round, pathEffect = dashes)) }
        }
        emblem?.let { EmblemMark(it, frame, ink, isUnlocked) }
    }
}

/** Decision 2329: a stamp's emblem, in the whole stamp's square: in the frame's ink and one accent, or grey dashes until it is unlocked. */
@Composable
private fun EmblemMark(emblem: RailPassportStampEmblem, frame: StationPassportFrame, ink: Color, isUnlocked: Boolean) {
    val c = AlongTheme.colors
    val marks = remember(emblem, isUnlocked) { emblem.marks(isUnlocked) }
    // The whole of it at once: no darker where two lines cross.
    Canvas(Modifier.fillMaxSize().alpha(if (isUnlocked) 1f else RailPassportStampEmblem.LOCKED_OPACITY)) {
        val square = emblemSquare(size.minDimension, frame)
        val dash = RailPassportStampEmblem.LOCKED_DASH * square.width
        val dashes = PathEffect.dashPathEffect(floatArrayOf(dash, dash))
        for (mark in marks) {
            val style = mark.width?.let {
                Stroke(it * square.width, cap = StrokeCap.Round, join = StrokeJoin.Round, pathEffect = if (mark.isDashed) dashes else null)
            } ?: Fill
            drawPath(emblemPath(mark.commands, square), emblemColor(mark.tone, ink, c), style = style)
        }
    }
}

/** An emblem's square in a stamp [side] wide: in the middle, or lower in the gate, under the lintel. */
internal fun emblemSquare(side: Float, frame: StationPassportFrame): Rect {
    val corner = side * (1 - RailPassportStampEmblem.SIDE) / 2f
    val drop = if (frame == StationPassportFrame.VERMILION_TORII) side * RailPassportStampEmblem.GATE_DROP else 0f
    return Rect(Offset(corner, corner + drop), Size(side * RailPassportStampEmblem.SIDE, side * RailPassportStampEmblem.SIDE))
}

/** An emblem's colour: the frame's [ink] or one of the theme's own. */
internal fun emblemColor(tone: RailPassportStampEmblem.Tone, ink: Color, c: AlongColors): Color = when (tone) {
    RailPassportStampEmblem.Tone.PRIMARY -> ink
    RailPassportStampEmblem.Tone.GOLD_FILL -> c.accentAmber
    RailPassportStampEmblem.Tone.GOLD_LINE -> c.accentAmberText
    RailPassportStampEmblem.Tone.RED -> c.statusRed
    RailPassportStampEmblem.Tone.GREEN -> c.statusGreen
    RailPassportStampEmblem.Tone.TEAL -> c.accentTeal
    RailPassportStampEmblem.Tone.ORANGE -> c.statusOrange
}

/** An emblem's path, its unit square drawn in [square]. */
private fun emblemPath(commands: List<Command>, square: Rect): Path {
    val side = square.width
    fun x(point: RailPassportStampEmblem.Point) = square.left + point.x * side
    fun y(point: RailPassportStampEmblem.Point) = square.top + point.y * side
    val path = Path()
    for (command in commands) {
        when (command) {
            is Command.Move -> path.moveTo(x(command.to), y(command.to))
            is Command.Line -> path.lineTo(x(command.to), y(command.to))
            is Command.Quad -> path.quadraticTo(x(command.control), y(command.control), x(command.to), y(command.to))
            is Command.Cubic ->
                path.cubicTo(x(command.first), y(command.first), x(command.second), y(command.second), x(command.to), y(command.to))
            Command.Close -> path.close()
            is Command.Arc -> path.arcTo(
                Rect(Offset(x(command.center), y(command.center)), command.radius * side),
                startAngleDegrees = command.start, sweepAngleDegrees = command.end - command.start, forceMoveTo = true,
            )
            is Command.Oval -> {
                val oval = Path()
                oval.addOval(Rect(-command.radiusX * side, -command.radiusY * side, command.radiusX * side, command.radiusY * side))
                oval.transform(Matrix().apply { rotateZ(command.degrees) })
                path.addPath(oval, Offset(x(command.center), y(command.center)))
            }
        }
    }
    return path
}

/** A region's glyph (iOS's `RailPassportPresenter.symbol(of:)`), out of the glyphs there are. */
private fun glyph(region: StationPassportRegion): AlongGlyph = when (region) {
    StationPassportRegion.TAIWAN -> AlongGlyph.Train
    StationPassportRegion.HONG_KONG -> AlongGlyph.MapPin
    StationPassportRegion.KYUSHU_YAMAGUCHI -> AlongGlyph.Spark
    StationPassportRegion.KANSAI -> AlongGlyph.Station
    StationPassportRegion.ROVANIEMI -> AlongGlyph.Star
}

/** A stamp pad's ink for each frame, all the theme's own; a line's colour is lightened for the dark theme. */
internal fun stampInk(frame: StationPassportFrame, c: AlongColors): Color {
    fun line(color: Color) = if (c.isDark) lerp(color, Color.White, 0.42f) else color
    return when (frame) {
        StationPassportFrame.CIRCLE -> line(TransitLineColors.BannanBlue)
        StationPassportFrame.OCTAGON -> line(TransitLineColors.AirportPurple)
        StationPassportFrame.STATION_WINDOW -> c.statusGreen
        StationPassportFrame.SNOWFLAKE_ARCTIC -> c.accentTeal
        StationPassportFrame.VERMILION_TORII -> c.statusOrange
    }
}

/** The five frames' outlines, in the middle of [size], with iOS's own corners. */
private fun outline(frame: StationPassportFrame, size: Size): Path {
    val side = min(size.width, size.height)
    val left = (size.width - side) / 2f
    val top = (size.height - side) / 2f
    val path = Path()
    val corners = frameCorners(frame)
    when {
        corners != null -> {
            corners.forEachIndexed { index, at ->
                val x = left + at.x * side
                val y = top + at.y * side
                if (index == 0) path.moveTo(x, y) else path.lineTo(x, y)
            }
            path.close()
        }
        frame == StationPassportFrame.CIRCLE -> path.addOval(Rect(Offset(left, top), Size(side, side)))
        else -> {
            // An old station's arched window.
            val arch = CornerRadius(side * 0.41f)
            val foot = CornerRadius(side * 0.05f)
            path.addRoundRect(RoundRect(Rect(Offset(left + side * 0.09f, top), Size(side * 0.82f, side)), arch, arch, foot, foot))
        }
    }
    return path
}

/** The corners of a frame of straight sides, each from 0 to 1; `null` for the two that are round. */
internal fun frameCorners(frame: StationPassportFrame): List<Offset>? = when (frame) {
    StationPassportFrame.CIRCLE, StationPassportFrame.STATION_WINDOW -> null
    StationPassportFrame.OCTAGON -> {
        val cut = 0.293f
        listOf(
            Offset(cut, 0f), Offset(1 - cut, 0f), Offset(1f, cut), Offset(1f, 1 - cut),
            Offset(1 - cut, 1f), Offset(cut, 1f), Offset(0f, 1 - cut), Offset(0f, cut),
        )
    }
    // Six points, as a snow crystal's plate.
    StationPassportFrame.SNOWFLAKE_ARCTIC -> List(12) { i ->
        val angle = i * PI.toFloat() / 6f
        val reach = if (i % 2 == 0) 0.5f else 0.36f
        Offset(0.5f + reach * sin(angle), 0.5f - reach * cos(angle))
    }
    // A gate: the lintel's ends turned up over two posts and the ground between them.
    StationPassportFrame.VERMILION_TORII -> listOf(
        Offset(0f, 0.02f), Offset(0.5f, 0.09f), Offset(1f, 0.02f), Offset(0.96f, 0.24f), Offset(0.86f, 0.24f),
        Offset(0.9f, 1f), Offset(0.1f, 1f), Offset(0.14f, 0.24f), Offset(0.04f, 0.24f),
    )
}
