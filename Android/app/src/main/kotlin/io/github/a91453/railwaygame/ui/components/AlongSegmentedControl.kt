package io.github.a91453.railwaygame.ui.components

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.SpringSpec
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.AndroidMotionPolicy
import io.github.a91453.railwaygame.LocalReduceMotion
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.tagInk

/**
 * The widths of a row of segments whose labels need [natural], in [available]: all alike where
 * that holds every label, else each its own and a share of what is left. `null` when the labels
 * do not fit in one row.
 */
internal fun segmentWidths(natural: List<Int>, available: Int): List<Int>? {
    if (natural.isEmpty()) return emptyList()
    val spare = available - natural.sum()
    if (spare < 0) return null
    val equal = available / natural.size
    // The pixels a division leaves over go to the first ones.
    fun shared(total: Int, index: Int) = total / natural.size + if (index < total % natural.size) 1 else 0
    return if (natural.max() <= equal) natural.indices.map { shared(available, it) } else natural.mapIndexed { i, width -> width + shared(spare, i) }
}

/** Where each segment is, for the raised one to be drawn under its label. */
@Immutable
private data class SegmentFrames(val rects: List<Rect> = emptyList(), val stacked: Boolean = false)

private val GROOVE_RADIUS = 20.dp
/** The groove is drawn this much inside the 48 dp touch targets. */
private val GROOVE_MARGIN = 4.dp
private val THUMB_MARGIN = 3.dp

/**
 * Decision 2564: one of a few choices, as iOS's segmented picker: a groove and a raised piece that
 * slides to the chosen label. Labels that do not fit side by side go one under the other, or with
 * [scrolls] stay in a row that scrolls sideways. Each is at least 48 dp each way.
 */
@Composable
fun AlongSegmentedControl(
    labels: List<String>,
    selectedIndex: Int,
    modifier: Modifier = Modifier,
    role: Role = Role.RadioButton,
    scrolls: Boolean = false,
    accentColor: Color = AlongTheme.colors.accentTeal,
    onSelect: (Int) -> Unit,
) {
    val c = AlongTheme.colors
    var frames by remember { mutableStateOf(SegmentFrames()) }
    val reduceMotion = LocalReduceMotion.current
    val position = animateFloatAsState(
        targetValue = selectedIndex.toFloat(),
        animationSpec = AndroidMotionPolicy.spec(reduceMotion, spring(dampingRatio = 0.9f, stiffness = Spring.StiffnessMediumLow)),
        label = "segment",
    )
    val scroll = rememberScrollState()
    if (scrolls) {
        LaunchedEffect(selectedIndex, frames, scroll.viewportSize) {
            val chosen = frames.rects.getOrNull(selectedIndex) ?: return@LaunchedEffect
            val to = (chosen.center.x - scroll.viewportSize / 2f).toInt().coerceIn(0, scroll.maxValue)
            scroll.animateScrollTo(to, AndroidMotionPolicy.spec(reduceMotion, SpringSpec()))
        }
    }
    val chosenInk = remember(accentColor, c) { c.tagInk(accentColor, alpha = 0f) }
    val thumb = if (c.isDark) c.surfaceChip else c.surfaceCard
    Box(
        modifier = modifier
            .fillMaxWidth()
            .drawBehind {
                val margin = if (frames.stacked) 0f else GROOVE_MARGIN.toPx()
                drawPiece(Rect(Offset(0f, margin), Size(size.width, size.height - 2 * margin)), c.surfaceInset, c.divider)
            }
            .clip(RoundedCornerShape(GROOVE_RADIUS))
            .then(if (scrolls) Modifier.horizontalScroll(scroll) else Modifier),
        // The row that scrolls is told the width in view, to fill it where its labels are short.
        propagateMinConstraints = true,
    ) {
        Layout(
            modifier = Modifier
                .fillMaxWidth()
                .selectableGroup()
                .drawBehind {
                    val rects = frames.rects
                    if (rects.isEmpty()) return@drawBehind
                    val at = position.value.coerceIn(0f, rects.lastIndex.toFloat())
                    val from = at.toInt()
                    val between = lerp(rects[from], rects[minOf(from + 1, rects.lastIndex)], at - from)
                    val vertical = THUMB_MARGIN.toPx() + if (frames.stacked) 0f else GROOVE_MARGIN.toPx()
                    val side = THUMB_MARGIN.toPx()
                    val piece = Rect(between.left + side, between.top + vertical, between.right - side, between.bottom - vertical)
                    drawPiece(piece.translate(0f, 1.dp.toPx()), Color.Black.copy(alpha = if (c.isDark) 0.28f else 0.10f), null)
                    drawPiece(piece, thumb, if (c.isDark) c.borderStrong else c.borderSubtle)
                },
            content = {
                labels.forEachIndexed { index, label ->
                    val selected = index == selectedIndex
                    val interactionSource = remember { MutableInteractionSource() }
                    val hovered by interactionSource.collectIsHoveredAsState()
                    Box(
                        modifier = Modifier
                            .alongPointerHover(interactionSource)
                            .selectable(
                                selected = selected,
                                interactionSource = interactionSource,
                                indication = null,
                                role = role,
                                onClick = { onSelect(index) },
                            )
                            .padding(horizontal = 8.dp, vertical = 8.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = label,
                            color = if (selected) chosenInk else if (hovered) c.textPrimary else c.textSecondary,
                            style = AlongTheme.typography.chipLabel.copy(
                                fontWeight = if (selected) FontWeight.Bold else FontWeight.SemiBold,
                            ),
                            textAlign = TextAlign.Center,
                        )
                    }
                }
            },
        ) { measurables, constraints ->
            val least = MIN_TOUCH_TARGET_DP.roundToPx()
            val natural = measurables.map { maxOf(least, it.maxIntrinsicWidth(Constraints.Infinity)) }
            // A row that scrolls is measured without a limit, and told the width in view as its least.
            val available = if (constraints.hasBoundedWidth) constraints.maxWidth else constraints.minWidth
            val widths = segmentWidths(natural, available) ?: if (scrolls) natural else null
            val stacked = widths == null
            val placeables = measurables.mapIndexed { i, measurable ->
                val width = widths?.get(i) ?: available
                measurable.measure(Constraints(minWidth = width, maxWidth = width, minHeight = least))
            }
            val width = widths?.sum() ?: available
            val height = if (stacked) placeables.sumOf { it.height } else placeables.maxOfOrNull { it.height } ?: 0
            var along = 0
            val rects = placeables.map { placeable ->
                if (stacked) {
                    Rect(0f, along.toFloat(), width.toFloat(), (along + placeable.height).toFloat()).also { along += placeable.height }
                } else {
                    val x = if (layoutDirection == LayoutDirection.Rtl) width - along - placeable.width else along
                    Rect(x.toFloat(), 0f, (x + placeable.width).toFloat(), height.toFloat()).also { along += placeable.width }
                }
            }
            val measured = SegmentFrames(rects, stacked)
            if (frames != measured) frames = measured
            layout(width, height) {
                placeables.forEachIndexed { i, placeable ->
                    placeable.place(rects[i].left.toInt(), rects[i].top.toInt() + ((rects[i].height - placeable.height) / 2).toInt())
                }
            }
        }
    }
}

private fun DrawScope.drawPiece(rect: Rect, fill: Color, edge: Color?) {
    val radius = CornerRadius(minOf(GROOVE_RADIUS.toPx(), rect.height / 2))
    drawRoundRect(fill, rect.topLeft, rect.size, radius)
    if (edge != null) {
        val line = 1.dp.toPx()
        val inside = rect.deflate(line / 2)
        drawRoundRect(edge, inside.topLeft, inside.size, CornerRadius(radius.x - line / 2), Stroke(line))
    }
}

/** Decision 2564: a switch drawn as iOS's. Draws only: the row it stands in is the control and says its state. */
@Composable
fun AlongSwitchMark(isOn: Boolean, modifier: Modifier = Modifier, enabled: Boolean = true) {
    val c = AlongTheme.colors
    val at by animateFloatAsState(
        if (isOn) 1f else 0f,
        AndroidMotionPolicy.spec(LocalReduceMotion.current, spring(dampingRatio = 0.9f, stiffness = Spring.StiffnessMedium)), label = "switch",
    )
    val track = if (!isOn) c.surfaceChip else if (enabled) c.accentTeal else c.textTertiary
    val edge = if (isOn) track else c.textTertiary
    val knob = if (isOn) c.onAccentTeal else c.textTertiary
    Canvas(modifier.size(width = 42.dp, height = 24.dp)) {
        drawPiece(Rect(Offset.Zero, size), track, edge)
        val rtl = layoutDirection == LayoutDirection.Rtl
        val far = size.width - size.height / 2
        val near = size.height / 2
        val x = near + (far - near) * if (rtl) 1f - at else at
        drawCircle(knob, radius = (7 + 2 * at).dp.toPx(), center = Offset(x, size.height / 2))
    }
}
