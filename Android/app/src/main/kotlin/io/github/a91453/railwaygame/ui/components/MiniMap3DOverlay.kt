package io.github.a91453.railwaygame.ui.components

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.border
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.CameraOrbitalState
import io.github.a91453.railwaygame.MINI_MAP_3D_BUTTON_SIZE_DP
import io.github.a91453.railwaygame.MINI_MAP_3D_DRAG_THRESHOLD_DP
import io.github.a91453.railwaygame.MiniMap3DContent
import io.github.a91453.railwaygame.MiniMapCameraPose
import io.github.a91453.railwaygame.MiniMapPoint
import io.github.a91453.railwaygame.MiniMapProjection
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.miniMapSize
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

/** How long a tap on the small map flies the camera there. */
private const val MINI_MAP_FLY_MILLIS = 380

/**
 * Decision 1672 (Android port of iOS decision 1648, `YEO-2`): the 3D map's
 * corner small map. The track and stations over a plain ground, the camera's
 * field of view as a fan with a dot at the camera; a tap flies the camera
 * there, a drag of [MINI_MAP_3D_DRAG_THRESHOLD_DP] or more moves it with the
 * finger. Collapsed, it is a 44 dp round button in the same corner.
 *
 * Only the fan reads [orbitFlow] (10 Hz at most), so the camera moving redraws
 * the fan alone: the track layer is cached and the screen above does not
 * recompose.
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
) {
    if (!expanded) {
        AlongHudIconTile(
            glyph = AlongGlyph.MapPin,
            contentDescription = stringResource(R.string.preset_overview),
            circular = true,
            tileSize = MINI_MAP_3D_BUTTON_SIZE_DP,
            onClick = { onExpandedChange(true) },
            modifier = modifier,
        )
        return
    }

    val c = AlongTheme.colors
    val mapSize = remember(content, longestSide) { miniMapSize(content.region, longestSide.value.toDouble()) }
    val projection = remember(content, mapSize) { MiniMapProjection(content.region, mapSize) }
    val latestFocus by rememberUpdatedState(onFocusWorld)
    val scope = rememberCoroutineScope()
    val flight = remember { arrayOfNulls<Job>(1) }
    val shape = RoundedCornerShape(12.dp)

    Box(
        modifier = modifier
            .size(mapSize.width.dp, mapSize.height.dp)
            .clip(shape)
            .background(c.surfaceInset, shape)
            .border(1.dp, c.borderSubtle, shape),
    ) {
        // Track and stations: built once per size and content.
        val trackColor = c.textTertiary
        val stationFill = c.badgeStationGold
        val stationRing = c.badgeStationInk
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
                    val trackStroke = Stroke(width = 1.4.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                    val dotRadius = 2.2.dp.toPx()
                    val ringRadius = 2.9.dp.toPx()
                    onDrawBehind {
                        drawPath(path, trackColor, style = trackStroke)
                        for (dot in dots) {
                            drawCircle(stationRing, ringRadius, dot)
                            drawCircle(stationFill, dotRadius, dot)
                        }
                    }
                }
                .pointerInput(projection) {
                    val perDp = size.width / mapSize.width.toFloat()
                    fun worldAt(position: Offset): MiniMapPoint =
                        projection.worldPoint(MiniMapPoint(position.x / perDp.toDouble(), position.y / perDp.toDouble()))
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        down.consume()
                        val slop = MINI_MAP_3D_DRAG_THRESHOLD_DP.toPx()
                        var dragging = false
                        while (true) {
                            val event = awaitPointerEvent()
                            val change = event.changes.firstOrNull { it.id == down.id } ?: break
                            if (!change.pressed) {
                                change.consume()
                                if (!dragging) {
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
                                                animationSpec = tween(MINI_MAP_FLY_MILLIS, easing = FastOutSlowInEasing),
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
                                val to = worldAt(change.position)
                                latestFocus(to.x.toFloat(), to.y.toFloat())
                            }
                            change.consume()
                        }
                    }
                },
        )

        MiniMap3DConeLayer(projection = projection, mapWidthDp = mapSize.width.toFloat(), orbitFlow = orbitFlow)

        AlongHudIconTile(
            glyph = AlongGlyph.Close,
            contentDescription = stringResource(R.string.action_close),
            circular = true,
            elevated = false,
            tileSize = 24.dp,
            onClick = { onExpandedChange(false) },
            modifier = Modifier.align(Alignment.TopEnd),
        )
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
    Canvas(modifier = Modifier.fillMaxSize()) {
        val perDp = size.width / mapWidthDp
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
}
