package io.github.a91453.railwaygame.ui.components

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.border
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.AndroidMotionPolicy
import io.github.a91453.railwaygame.CameraOrbitalState
import io.github.a91453.railwaygame.LonLatToScene
import io.github.a91453.railwaygame.MINI_MAP_3D_BUTTON_SIZE_DP
import io.github.a91453.railwaygame.MINI_MAP_3D_DRAG_THRESHOLD_DP
import io.github.a91453.railwaygame.MiniMap2DViewport
import io.github.a91453.railwaygame.MiniMap3DContent
import io.github.a91453.railwaygame.MiniMapLatLon
import io.github.a91453.railwaygame.MiniMapLinePath
import io.github.a91453.railwaygame.MiniMapButtonSide
import io.github.a91453.railwaygame.MiniMapCameraCone
import io.github.a91453.railwaygame.MiniMapCameraPose
import io.github.a91453.railwaygame.MiniMapPoint
import io.github.a91453.railwaygame.MiniMapProjection
import io.github.a91453.railwaygame.NETWORK_BUTTON_PADDING_DP
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.latLonAt
import io.github.a91453.railwaygame.miniMapLineDisplayRgb
import io.github.a91453.railwaygame.miniMapFrame
import io.github.a91453.railwaygame.networkButtonShowsWord
import io.github.a91453.railwaygame.viewportBox
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

/** How long a tap on the small map flies the camera there. */
internal const val MINI_MAP_FLY_MILLIS = 380

/**
 * Decision 1708: the small map over the 2D map. [viewportFlow] is the 2D
 * camera's visible area; a touch goes back to it through [toScene]'s inverse
 * as [onFocus] (animated for a tap, at once while dragging).
 */
class MiniMap2DBinding(
    val viewportFlow: StateFlow<MiniMap2DViewport?>,
    val toScene: LonLatToScene,
    val onFocus: (target: MiniMapLatLon, animated: Boolean) -> Unit,
)

/**
 * Decision 1672 (Android port of iOS decision 1648, `YEO-2`): the 3D map's
 * corner small map. The track and stations over a plain ground, the camera's
 * field of view as a fan with a dot at the camera; a tap flies the camera
 * there, a drag of [MINI_MAP_3D_DRAG_THRESHOLD_DP] or more moves it with the
 * finger. Collapsed, it is a 44 dp round button in a 48 dp touch target in the
 * same corner.
 *
 * Only the fan reads [orbitFlow] (10 Hz at most), so the camera moving redraws
 * the fan alone: the track layer is cached and the screen above does not
 * recompose.
 *
 * Decision 1708: [linePaths] are drawn over the track in each line's colour
 * (lightened in the dark theme, darkened in the light one when too faint).
 * With [map2D] the same small map sits over the 2D map: the 2D camera's
 * visible area is a box instead of the fan, and a tap or drag moves the 2D
 * camera; [orbitFlow] and [onFocusWorld] are then unused.
 *
 * Decision 1838: with [lookOnly] (a train is followed) the camera belongs to
 * the train, so a tap closes the small map instead of flying it away.
 *
 * Decision 1842: beside the close button a second one opens the network
 * overview ([onOpenOverview]); [miniMapFrame] says where the two go.
 *
 * Decision 2607: collapsed, the overview's own button stands beside the map's, so the whole network
 * is one tap away whichever way the small map was left, as on iOS. With a train followed the corner
 * has room for the map's button alone (`resolveCoachCardPlacement`).
 */
@Composable
fun MiniMap3DOverlay(
    content: MiniMap3DContent,
    orbitFlow: StateFlow<CameraOrbitalState?>,
    expanded: Boolean,
    onExpandedChange: (Boolean) -> Unit,
    longestSide: Dp,
    onFocusWorld: (x: Float, z: Float) -> Unit,
    modifier: Modifier = Modifier,
    linePaths: List<MiniMapLinePath> = emptyList(),
    map2D: MiniMap2DBinding? = null,
    lookOnly: Boolean = false,
    onOpenOverview: () -> Unit = {},
) {
    if (!expanded) {
        Row(modifier = modifier, verticalAlignment = Alignment.CenterVertically) {
            AlongHudIconTile(
                glyph = AlongGlyph.MapPin,
                contentDescription = stringResource(R.string.preset_overview),
                circular = true,
                tileSize = MINI_MAP_3D_BUTTON_SIZE_DP,
                onClick = { onExpandedChange(true) },
            )
            if (!lookOnly) NetworkOverviewButton(showsWord = networkButtonShowsWord(longestSide, LocalDensity.current.fontScale), onClick = onOpenOverview)
        }
        return
    }

    val c = AlongTheme.colors
    val frame = remember(content, longestSide) { miniMapFrame(content.region, longestSide.value.toDouble()) }
    val mapSize = frame.mapSize
    val projection = remember(content, mapSize) { MiniMapProjection(content.region, mapSize) }
    val latestFocus by rememberUpdatedState(onFocusWorld)
    val latest2D by rememberUpdatedState(map2D)
    val latestExpandedChange by rememberUpdatedState(onExpandedChange)
    val is2D = map2D != null
    val scope = rememberCoroutineScope()
    val flight = remember { arrayOfNulls<Job>(1) }
    val shape = RoundedCornerShape(12.dp)

    val map: @Composable (Modifier, @Composable BoxScope.() -> Unit) -> Unit = { mapModifier, onMap ->
        Box(
            modifier = mapModifier
                .size(mapSize.width.dp, mapSize.height.dp)
                .clip(shape)
                .background(c.surfaceInset, shape)
                .border(1.dp, c.borderSubtle, shape),
        ) {
            // Track and stations: built once per size and content.
            val trackColor = c.textTertiary
            val stationFill = c.badgeStationGold
            val stationRing = c.badgeStationInk
            val lineCasing = c.surfaceHud
            val lineFallback = c.accentTeal
            val darkGround = c.isDark
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .drawWithCache {
                        val perDp = size.width / mapSize.width.toFloat()
                        val path = Path()
                        for (piece in content.tracks) {
                            var i = 0
                            while (i + 1 < piece.size) {
                                val p = projection.screenPoint(MiniMapPoint(piece[i], piece[i + 1]))
                                val x = (p.x * perDp).toFloat()
                                val y = (p.y * perDp).toFloat()
                                if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
                                i += 2
                            }
                        }
                        val dots = content.stations.map { s ->
                            val p = projection.screenPoint(s)
                            Offset((p.x * perDp).toFloat(), (p.y * perDp).toFloat())
                        }
                        val routes = linePaths.map { line ->
                            val route = Path()
                            line.points.forEachIndexed { i, point ->
                                val p = projection.screenPoint(point)
                                val x = (p.x * perDp).toFloat()
                                val y = (p.y * perDp).toFloat()
                                if (i == 0) route.moveTo(x, y) else route.lineTo(x, y)
                            }
                            val colour = line.colorRgb
                                ?.let { Color(0xFF000000L or miniMapLineDisplayRgb(it, darkGround).toLong()) }
                                ?: lineFallback
                            route to colour
                        }
                        val routeCasing = Stroke(width = 3.4.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                        val routeStroke = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                        val trackStroke = Stroke(width = 1.4.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                        val dotRadius = 2.2.dp.toPx()
                        val ringRadius = 2.9.dp.toPx()
                        onDrawBehind {
                            drawPath(path, trackColor, style = trackStroke)
                            for ((route, _) in routes) drawPath(route, lineCasing.copy(alpha = 0.85f), style = routeCasing)
                            for ((route, colour) in routes) drawPath(route, colour, style = routeStroke)
                            for (dot in dots) {
                                drawCircle(stationRing, ringRadius, dot)
                                drawCircle(stationFill, dotRadius, dot)
                            }
                        }
                    }
                    .pointerInput(projection, is2D, lookOnly) {
                        val perDp = size.width / mapSize.width.toFloat()
                        fun dpAt(position: Offset): MiniMapPoint =
                            MiniMapPoint(position.x / perDp.toDouble(), position.y / perDp.toDouble())
                        fun worldAt(position: Offset): MiniMapPoint = projection.worldPoint(dpAt(position))
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            down.consume()
                            val slop = MINI_MAP_3D_DRAG_THRESHOLD_DP.toPx()
                            var dragging = false
                            while (true) {
                                val event = awaitPointerEvent()
                                val change = event.changes.firstOrNull { it.id == down.id } ?: break
                                if (lookOnly) {
                                    change.consume()
                                    if (change.pressed) continue
                                    if ((change.position - down.position).getDistance() < slop) latestExpandedChange(false)
                                    break
                                }
                                if (!change.pressed) {
                                    change.consume()
                                    val binding = latest2D
                                    if (!dragging && binding != null) {
                                        projection.latLonAt(dpAt(change.position), binding.toScene)
                                            ?.let { binding.onFocus(it, true) }
                                    } else if (!dragging) {
                                        val to = worldAt(change.position)
                                        flight[0]?.cancel()
                                        val from = orbitFlow.value
                                        flight[0] = scope.launch {
                                            if (from == null || !from.targetX.isFinite() || !from.targetZ.isFinite()) {
                                                latestFocus(to.x.toFloat(), to.y.toFloat())
                                            } else {
                                                animate(
                                                    0f,
                                                    1f,
                                                    animationSpec = AndroidMotionPolicy.spec(AndroidMotionPolicy.isReduced, tween(MINI_MAP_FLY_MILLIS, easing = FastOutSlowInEasing)),
                                                ) { t, _ ->
                                                    latestFocus(
                                                        (from.targetX + (to.x - from.targetX) * t).toFloat(),
                                                        (from.targetZ + (to.y - from.targetZ) * t).toFloat(),
                                                    )
                                                }
                                            }
                                        }
                                    }
                                    break
                                }
                                if (!dragging && (change.position - down.position).getDistance() >= slop) {
                                    dragging = true
                                    flight[0]?.cancel()
                                }
                                if (dragging) {
                                    val binding = latest2D
                                    if (binding != null) {
                                        projection.latLonAt(dpAt(change.position), binding.toScene)
                                            ?.let { binding.onFocus(it, false) }
                                    } else {
                                        val to = worldAt(change.position)
                                        latestFocus(to.x.toFloat(), to.y.toFloat())
                                    }
                                }
                                change.consume()
                            }
                        }
                    },
            )

            if (map2D != null) {
                MiniMap2DViewportLayer(projection = projection, mapWidthDp = mapSize.width.toFloat(), binding = map2D)
            } else {
                MiniMap3DConeLayer(projection = projection, mapWidthDp = mapSize.width.toFloat(), orbitFlow = orbitFlow)
            }

            onMap()
        }
    }
    val expand: @Composable (Modifier) -> Unit = { at ->
        AlongHudIconTile(
            glyph = AlongGlyph.Expand,
            contentDescription = stringResource(R.string.network_overview_open),
            circular = true,
            elevated = frame.buttons != MiniMapButtonSide.INSIDE,
            tileSize = 32.dp,
            onClick = onOpenOverview,
            modifier = at,
        )
    }
    val close: @Composable (Modifier) -> Unit = { at ->
        AlongHudIconTile(
            glyph = AlongGlyph.Close,
            contentDescription = stringResource(R.string.action_close),
            circular = true,
            elevated = frame.buttons != MiniMapButtonSide.INSIDE,
            tileSize = 26.dp,
            onClick = { onExpandedChange(false) },
            modifier = at,
        )
    }
    when (frame.buttons) {
        MiniMapButtonSide.INSIDE -> map(modifier) {
            close(Modifier.align(Alignment.TopStart))
            expand(Modifier.align(Alignment.TopEnd))
        }
        MiniMapButtonSide.BESIDE -> Row(modifier = modifier) {
            map(Modifier) {}
            Column {
                expand(Modifier)
                close(Modifier)
            }
        }
        MiniMapButtonSide.ABOVE -> Column(modifier = modifier, horizontalAlignment = Alignment.End) {
            Row {
                close(Modifier)
                expand(Modifier)
            }
            map(Modifier) {}
        }
    }
}

/** Decision 2607: opens the whole network, in a word where the small map's place has room for it. */
@Composable
private fun NetworkOverviewButton(showsWord: Boolean, onClick: () -> Unit) {
    val label = stringResource(R.string.network_overview_open)
    if (!showsWord) {
        AlongHudIconTile(
            glyph = AlongGlyph.Expand,
            contentDescription = label,
            circular = true,
            tileSize = MINI_MAP_3D_BUTTON_SIZE_DP,
            onClick = onClick,
        )
        return
    }
    val interactionSource = remember { MutableInteractionSource() }
    AlongTouchTargetBox(
        onClick = onClick,
        interactionSource = interactionSource,
        modifier = Modifier.testTag("network-overview-open").semantics { contentDescription = label },
    ) {
        AlongHudPill(contentPadding = PaddingValues(horizontal = NETWORK_BUTTON_PADDING_DP), modifier = Modifier.height(MINI_MAP_3D_BUTTON_SIZE_DP)) {
            Text(
                text = stringResource(R.string.network_overview_button),
                color = AlongTheme.colors.textPrimary,
                style = AlongTheme.typography.chipLabel,
                maxLines = 1,
                softWrap = false,
                modifier = Modifier.clearAndSetSemantics {},
            )
        }
    }
}

/** The fan and the camera dot: the only part that follows the camera. */
@Composable
private fun MiniMap3DConeLayer(
    projection: MiniMapProjection,
    mapWidthDp: Float,
    orbitFlow: StateFlow<CameraOrbitalState?>,
) {
    val orbit by orbitFlow.collectAsStateWithLifecycle()
    val cone = remember(orbit, projection) {
        orbit?.let { MiniMapCameraPose.fromOrbit(it) }?.let { projection.cameraCone(it) }
    } ?: return
    val c = AlongTheme.colors
    val accent = c.accentTeal
    val ring = c.surfaceHud
    Canvas(modifier = Modifier.fillMaxSize()) { drawCameraCone(cone, size.width / mapWidthDp, accent, ring) }
}

/** The camera's fan and dot, at [perDp] pixels a dp; the network overview (decision 1842) draws the same. */
internal fun DrawScope.drawCameraCone(cone: MiniMapCameraCone, perDp: Float, accent: Color, ring: Color) {
    fun at(p: MiniMapPoint) = Offset((p.x * perDp).toFloat(), (p.y * perDp).toFloat())
    val apex = at(cone.apex)
    if (cone.polygon.size >= 3) {
        val fan = Path().apply {
            val first = at(cone.polygon[0])
            moveTo(first.x, first.y)
            for (i in 1 until cone.polygon.size) {
                val p = at(cone.polygon[i])
                lineTo(p.x, p.y)
            }
            close()
        }
        drawPath(
            fan,
            Brush.radialGradient(
                colors = listOf(accent.copy(alpha = 0.46f), accent.copy(alpha = 0.10f)),
                center = apex,
                radius = (cone.radius * perDp).toFloat().coerceAtLeast(1f),
            ),
        )
    }
    val edge = Stroke(width = 1.dp.toPx(), cap = StrokeCap.Round)
    if (cone.arcPoints.isNotEmpty()) {
        for (end in listOf(cone.arcPoints.first(), cone.arcPoints.last())) {
            val p = at(end)
            drawLine(accent.copy(alpha = 0.85f), apex, p, strokeWidth = edge.width, cap = StrokeCap.Round)
        }
    }
    drawCircle(ring, 4.6.dp.toPx(), apex)
    drawCircle(accent, 3.2.dp.toPx(), apex)
}

/** Decision 1708: the 2D map's visible area and centre: the only part that follows the 2D camera. */
@Composable
private fun MiniMap2DViewportLayer(
    projection: MiniMapProjection,
    mapWidthDp: Float,
    binding: MiniMap2DBinding,
) {
    val viewport by binding.viewportFlow.collectAsStateWithLifecycle()
    val box = remember(viewport, projection, binding.toScene) {
        viewport?.let { projection.viewportBox(it, binding.toScene) }
    } ?: return
    val c = AlongTheme.colors
    val accent = c.accentTeal
    val ring = c.surfaceHud
    Canvas(modifier = Modifier.fillMaxSize()) {
        val perDp = size.width / mapWidthDp
        val topLeft = Offset((box.left * perDp).toFloat(), (box.top * perDp).toFloat())
        val boxSize = Size((box.width * perDp).toFloat(), (box.height * perDp).toFloat())
        drawRect(accent.copy(alpha = 0.22f), topLeft, boxSize)
        drawRect(accent.copy(alpha = 0.9f), topLeft, boxSize, style = Stroke(width = 1.4.dp.toPx()))
        val centre = Offset((box.center.x * perDp).toFloat(), (box.center.y * perDp).toFloat())
        drawCircle(ring, 3.6.dp.toPx(), centre)
        drawCircle(accent, 2.4.dp.toPx(), centre)
    }
}
