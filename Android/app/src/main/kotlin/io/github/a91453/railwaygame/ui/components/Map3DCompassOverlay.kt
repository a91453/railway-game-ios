package io.github.a91453.railwaygame.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.AndroidMotionPolicy
import io.github.a91453.railwaygame.CameraOrbitalState
import io.github.a91453.railwaygame.MAP_3D_COMPASS_SIZE_DP
import io.github.a91453.railwaygame.Map3DCompassPolicy
import io.github.a91453.railwaygame.Map3DCompassState
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.ui.theme.AlongGlassFill
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlin.math.cos
import kotlin.math.sin

/** [CameraOrbitalState] comes every 100 ms at most; the needle glides from one to the next. */
private const val NEEDLE_GLIDE_MILLIS = 100

/**
 * Decision 2006 (iOS decision 1997): the 3D map's compass, there only while the
 * map is turned from north ([Map3DCompassPolicy.shouldShowCompass]). A 44 dp
 * disc in a 48 dp touch target; the needle's red end and its N point to where
 * north is on the screen, and a tap turns the map back ([onResetNorth]).
 *
 * Only this reads [orbitFlow]: it recomposes when the map comes to face north
 * or leaves it, and a turning camera redraws the needle alone.
 */
@Composable
fun Map3DCompassOverlay(
    orbitFlow: StateFlow<CameraOrbitalState?>,
    mode3D: Boolean,
    isFollowingTrain: Boolean,
    inspectionMode: Boolean,
    hasBlockingSheet: Boolean,
    onResetNorth: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val orbit = orbitFlow.collectAsStateWithLifecycle()
    val compass = remember(orbit) { derivedStateOf { Map3DCompassState.of(orbit.value) } }
    val facesNorth by remember(compass) { derivedStateOf { compass.value.facesNorth } }
    val shown = Map3DCompassPolicy.shouldShowCompass(
        mode3D = mode3D,
        isFollowingTrain = isFollowingTrain,
        inspectionMode = inspectionMode,
        facesNorth = facesNorth,
        hasBlockingSheet = hasBlockingSheet,
    )
    if (shown) Map3DCompassButton(compass, onResetNorth, modifier)
}

@Composable
private fun Map3DCompassButton(compass: State<Map3DCompassState>, onResetNorth: () -> Unit, modifier: Modifier) {
    val c = AlongTheme.colors
    val description = stringResource(R.string.map3d_compass_reset_north)
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val needle = remember(compass) { Animatable(compass.value.needleDegrees.toFloat()) }
    LaunchedEffect(compass, needle) {
        snapshotFlow { compass.value.needleDegrees }.collectLatest { degrees ->
            val target = Map3DCompassPolicy.nearestTurn(needle.value.toDouble(), degrees).toFloat()
            needle.animateTo(target, AndroidMotionPolicy.spec(AndroidMotionPolicy.isReduced, tween(NEEDLE_GLIDE_MILLIS, easing = LinearEasing)))
        }
    }
    AlongTouchTargetBox(
        onClick = onResetNorth,
        interactionSource = interactionSource,
        modifier = modifier
            .testTag("map3d-compass")
            .semantics { contentDescription = description },
    ) {
        Box(
            modifier = Modifier
                .size(MAP_3D_COMPASS_SIZE_DP)
                .alongGlass(
                    shape = CircleShape,
                    fill = if (hovered) {
                        AlongGlassFill(c.accentTeal.copy(alpha = if (c.isDark) 0.14f else 0.08f).compositeOver(c.surfaceHud.copy(alpha = 1f)))
                    } else {
                        c.glassHud
                    },
                    elevation = 4.dp,
                    borderColor = if (hovered) c.accentTeal.copy(alpha = 0.72f) else c.borderSubtle,
                    borderWidth = if (hovered) 1.5.dp else AlongTheme.dimens.hairline,
                ),
        ) {
            CompassNeedle(needle.asState())
        }
    }
}

/** The needle and its N at [turn] degrees clockwise. The N goes round with the needle and stays upright. */
@Composable
private fun CompassNeedle(turn: State<Float>) {
    val c = AlongTheme.colorsOnHudGlass
    val north = c.statusRed
    val south = c.textTertiary
    val ink = c.textPrimary
    val measurer = rememberTextMeasurer()
    Box(
        Modifier
            .fillMaxSize()
            .drawWithCache {
                val centre = Offset(size.width / 2, size.height / 2)
                val reach = 10.5.dp.toPx()
                val half = 4.5.dp.toPx()
                fun end(direction: Float) = Path().apply {
                    moveTo(centre.x, centre.y + direction * reach)
                    lineTo(centre.x + half, centre.y)
                    lineTo(centre.x - half, centre.y)
                    close()
                }
                val northEnd = end(-1f)
                val southEnd = end(1f)
                // The disc keeps its size whatever the font scale, so the letter does too.
                val letter = measurer.measure("N", TextStyle(color = ink, fontSize = 10.dp.toSp(), fontWeight = FontWeight.Bold))
                val letterAt = 15.5.dp.toPx()
                onDrawBehind {
                    rotate(turn.value, centre) {
                        drawPath(southEnd, south)
                        drawPath(northEnd, north)
                    }
                    val angle = Math.toRadians(turn.value.toDouble())
                    drawText(
                        letter,
                        topLeft = Offset(
                            centre.x + letterAt * sin(angle).toFloat() - letter.size.width / 2f,
                            centre.y - letterAt * cos(angle).toFloat() - letter.size.height / 2f,
                        ),
                    )
                }
            },
    )
}
