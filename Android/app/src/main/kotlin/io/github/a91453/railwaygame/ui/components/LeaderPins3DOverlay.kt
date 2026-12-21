package io.github.a91453.railwaygame.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.CameraFramingShift
import io.github.a91453.railwaygame.CameraOrbitalState
import io.github.a91453.railwaygame.LeaderLinePinCandidate
import io.github.a91453.railwaygame.LeaderLinePinKind
import io.github.a91453.railwaygame.LeaderLinePinLayout
import io.github.a91453.railwaygame.LeaderLinePinLayoutResult
import io.github.a91453.railwaygame.LeaderLinePinWorldAnchor
import io.github.a91453.railwaygame.LeaderPinInsets
import io.github.a91453.railwaygame.LeaderPinSize
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.StationPinClass
import io.github.a91453.railwaygame.StationPlace
import io.github.a91453.railwaygame.plannedFontScale
import io.github.a91453.railwaygame.stationIndexOfPinId
import io.github.a91453.railwaygame.stationPinId
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.StateFlow

/** How far above its scene position a station's pin is anchored, as the 3D map's station taps measure it. */
private const val STATION_PIN_LIFT_METERS = 8.0

/**
 * Decision 1703 (Android port of iOS decision 1657, `YEO-3`): station names
 * over the 3D map as capsules on thin leader lines with a dot where the
 * station stands, laid out by [LeaderLinePinLayout] every time the orbit
 * camera ([orbitFlow], 10 Hz at most) moves. Last frame's names keep their
 * place on small camera moves. Only the capsules take taps
 * ([onSelectStation]); the rest of the map still pans and pinches underneath.
 */
@Composable
fun LeaderPins3DOverlay(
    stations: List<StationPlace>,
    stationClasses: List<StationPinClass?>,
    orbitFlow: StateFlow<CameraOrbitalState?>,
    framingShift: CameraFramingShift,
    safeInsets: LeaderPinInsets,
    selectedStationIndex: Int?,
    onSelectStation: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val orbit by orbitFlow.collectAsStateWithLifecycle()
    val density = LocalDensity.current
    val scale = plannedFontScale(density.fontScale).toDouble()
    val latestSelect by rememberUpdatedState(onSelectStation)

    val anchors = remember(stations, stationClasses, selectedStationIndex, scale) {
        buildList {
            for ((i, station) in stations.withIndex()) {
                val cls = stationClasses.getOrNull(i) ?: continue
                add(
                    LeaderLinePinWorldAnchor(
                        id = stationPinId(station.index),
                        kind = cls.kind,
                        x = station.sceneX.toDouble(),
                        y = station.sceneY.toDouble() + STATION_PIN_LIFT_METERS,
                        z = station.sceneZ.toDouble(),
                        capsuleSize = LeaderLinePinCandidate.estimateCapsuleSize(
                            title = station.name,
                            fontSize = 12.0 * scale,
                            height = 24.0 * scale,
                        ),
                        priority = cls.connectedPieces.toDouble(),
                        isSelected = station.index == selectedStationIndex,
                    ),
                )
            }
        }
    }
    val names = remember(stations) { stations.associate { stationPinId(it.index) to it.name } }
    val previousVisible = remember { arrayOf<Set<String>>(emptySet()) }

    val result = remember(orbit, anchors, safeInsets, framingShift, density.density) {
        val camera = orbit ?: return@remember LeaderLinePinLayoutResult.EMPTY
        val shifted = camera.copy(shiftX = framingShift.shiftX, shiftY = framingShift.shiftY)
        val px = density.density.toDouble()
        LeaderLinePinLayout.layout(
            candidates = LeaderLinePinLayout.projectCandidates(anchors, shifted, px),
            viewport = LeaderPinSize(camera.viewportWidth / px, camera.viewportHeight / px),
            safeInsets = safeInsets,
            previouslyVisibleIds = previousVisible[0],
        )
    }
    SideEffect { previousVisible[0] = result.visibleIds }
    if (result.placed.isEmpty()) return

    val c = AlongTheme.colors
    val stem = c.textPrimary
    val dotFill = c.badgeStationGold
    val dotRing = c.badgeStationInk
    val hubRing = c.accentGoldCta
    val selectedRing = c.accentTeal
    val openStationLabel = stringResource(R.string.a11y_open_station)

    Box(modifier = modifier.fillMaxSize()) {
        // Stems and dots under the capsules, lowest priority first.
        Canvas(modifier = Modifier.fillMaxSize()) {
            for (pin in result.placed.asReversed()) {
                val alpha = pin.opacity.toFloat()
                val anchor = Offset(pin.anchor.x.dp.toPx(), pin.anchor.y.dp.toPx())
                val top = Offset(pin.leaderTop.x.dp.toPx(), pin.leaderTop.y.dp.toPx())
                drawLine(
                    color = stem.copy(alpha = 0.72f * alpha),
                    start = anchor,
                    end = top,
                    strokeWidth = pin.lineWidth.toFloat().dp.toPx().coerceAtLeast(1f),
                )
                val r = pin.anchorDotRadius.toFloat().dp.toPx()
                drawCircle(dotRing.copy(alpha = alpha), r + 1.dp.toPx(), anchor)
                drawCircle(dotFill.copy(alpha = alpha), r, anchor)
            }
        }
        for (pin in result.placed.asReversed()) {
            val name = names[pin.id] ?: continue
            key(pin.id) {
                val shape = RoundedCornerShape(50)
                val ring = when {
                    pin.isSelected -> selectedRing
                    pin.kind == LeaderLinePinKind.MAJOR_HUB -> hubRing
                    else -> c.borderStrong
                }
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .offset { IntOffset(pin.capsuleFrame.x.dp.roundToPx(), pin.capsuleFrame.y.dp.roundToPx()) }
                        // Decision 1748: the capsule stays as drawn; a finger may land within 48 dp of it.
                        .minimumInteractiveComponentSize()
                        .size(pin.capsuleFrame.width.dp, pin.capsuleFrame.height.dp)
                        .graphicsLayer { alpha = pin.opacity.toFloat() }
                        .clip(shape)
                        .background(c.surfaceHud, shape)
                        .border(if (pin.isSelected) 1.5.dp else 1.dp, ring, shape)
                        .clickable(role = Role.Button, onClickLabel = openStationLabel) {
                            stationIndexOfPinId(pin.id)?.let { latestSelect(it) }
                        }
                        .padding(horizontal = 6.dp),
                ) {
                    Text(
                        text = name,
                        color = c.textPrimary,
                        style = AlongTheme.typography.microLabel.copy(
                            fontSize = 12.sp,
                            fontWeight = if (pin.kind == LeaderLinePinKind.MAJOR_HUB) FontWeight.Bold else FontWeight.SemiBold,
                        ),
                        textAlign = TextAlign.Center,
                        maxLines = 1,
                        softWrap = false,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}
