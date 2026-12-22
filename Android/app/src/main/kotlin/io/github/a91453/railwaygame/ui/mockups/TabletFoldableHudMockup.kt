package io.github.a91453.railwaygame.ui.mockups

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.CameraPreset3D
import io.github.a91453.railwaygame.FoldPostureInfo
import io.github.a91453.railwaygame.GameHudOverlay
import io.github.a91453.railwaygame.HudPanel
import io.github.a91453.railwaygame.Speed
import io.github.a91453.railwaygame.Stats3D
import io.github.a91453.railwaygame.ThemePreference
import io.github.a91453.railwaygame.ViewMode
import io.github.a91453.railwaygame.WorldFrame
import io.github.a91453.railwaygame.ui.components.SimulatedDeviceCutoutOverlay
import io.github.a91453.railwaygame.ui.components.Taipei3DSceneBackdrop
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.MutableStateFlow

private const val PREVIEW_TRAIN_STRIDE = 5
private const val PREVIEW_TRAIN_3D_STRIDE = 8

private fun createDemoWorldFrame(): WorldFrame {
    val trainCount = 6
    val trains = DoubleArray(trainCount * PREVIEW_TRAIN_STRIDE) { idx ->
        when (idx % PREVIEW_TRAIN_STRIDE) {
            0 -> (1001 + idx / PREVIEW_TRAIN_STRIDE).toDouble()
            4 -> if (idx / PREVIEW_TRAIN_STRIDE == 2) 0.0 else 1.0
            else -> 0.0
        }
    }
    val trains3d = FloatArray(trainCount * PREVIEW_TRAIN_3D_STRIDE)
    for (i in 0 until trainCount) {
        val base = i * PREVIEW_TRAIN_3D_STRIDE
        trains3d[base + 0] = (1001 + i).toFloat()
        trains3d[base + 1] = (120 + i * 180).toFloat()
        trains3d[base + 2] = if (i % 2 == 0) 16f else 8f
        trains3d[base + 3] = (-58 + i * 40).toFloat()
        trains3d[base + 4] = 0f
        trains3d[base + 5] = if (i == 2) 0f else 1f
        trains3d[base + 6] = if (i % 3 == 0) 4f else 6f
        trains3d[base + 7] = 20.5f
    }
    return WorldFrame(
        seconds = 2L * 86_400L + 16L * 3600L + 40L * 60L + 18L,
        timeOfDaySeconds = 16.0 * 3600.0 + 40.0 * 60.0,
        lighting3d = FloatArray(32),
        tenthsPerTick = 10,
        trainCount = trainCount,
        trains = trains,
        train3dCount = trainCount,
        trains3d = trains3d,
        advanceNanos = 420_000L,
        readNanos = 35_000L,
    )
}

@Composable
private fun AdaptivePhase3PreviewHost(
    activePanel: HudPanel = HudPanel.NONE,
    preset: CameraPreset3D = CameraPreset3D.TAIPEI_101,
    isFollowingTrain: Boolean = false,
    darkTheme: Boolean = true,
    safePadding: PaddingValues = PaddingValues(0.dp),
    showCutoutOverlay: Boolean = false,
    leftPunchHole: Boolean = false,
    rightPunchHole: Boolean = false,
    topCenterCutout: Boolean = false,
    hingeVerticalFraction: Float? = null,
    hingeHorizontalFraction: Float? = null,
    foldPosture: FoldPostureInfo = FoldPostureInfo(),
) {
    val frameFlow = remember { MutableStateFlow<WorldFrame?>(createDemoWorldFrame()) }
    val statsFlow = remember { MutableStateFlow<Stats3D?>(Stats3D("Vulkan", 60, 1.1f, 142_000)) }

    AlongTheme(darkTheme = darkTheme) {
        Box(modifier = Modifier.fillMaxSize()) {
            Taipei3DSceneBackdrop()
            if (showCutoutOverlay) {
                SimulatedDeviceCutoutOverlay(
                    safePadding = safePadding,
                    leftPunchHole = leftPunchHole,
                    rightPunchHole = rightPunchHole,
                    topCenterCutout = topCenterCutout,
                    hingeVerticalFraction = hingeVerticalFraction,
                    hingeHorizontalFraction = hingeHorizontalFraction,
                )
            }
            GameHudOverlay(
                activeRegionId = "taiwan",
                frameFlow = frameFlow,
                stats3dFlow = statsFlow,
                speed = Speed.X10,
                mode = ViewMode.MAP_3D,
                preset = preset,
                activePanel = activePanel,
                themePreference = if (darkTheme) ThemePreference.DARK else ThemePreference.LIGHT,
                lowPower3D = false,
                showDevTelemetry = false,
                hudHidden = false,
                isFollowingTrain = isFollowingTrain,
                followedTrainId = if (isFollowingTrain) 1001L else null,
                foldPostureOverride = foldPosture,
                simulatedSafePadding = safePadding,
            )
        }
    }
}

/**
 * Galaxy Tab S12 Ultra (2960x1848 @ 2.0 -> 1480x924 dp, 16:10 Landscape):
 * No permanent sidebar; clean top notch safe inset + bottom floating tool dock.
 */
@Preview(name = "Tab S12 Ultra 16:10 No Panel", widthDp = 1480, heightDp = 924, showBackground = true)
@Composable
fun TabS12UltraLandscapeNoPanelPreview() {
    AdaptivePhase3PreviewHost(
        activePanel = HudPanel.NONE,
        preset = CameraPreset3D.OVERVIEW,
        safePadding = PaddingValues(top = 34.dp, bottom = 16.dp),
        showCutoutOverlay = true,
        topCenterCutout = true,
    )
}

/**
 * Galaxy Tab S12 Ultra (1480x924 dp, 16:10 Landscape) with side floating panel open:
 * Single trailing floating card capped strictly at min(380dp, 45% width) = 380dp,
 * bottom tool dock never stacked side-by-side with the panel, and follow mini-card at bottom-start.
 */
@Preview(name = "Tab S12 Ultra 16:10 Side Panel 380dp", widthDp = 1480, heightDp = 924, showBackground = true)
@Composable
fun TabS12UltraLandscapeSidePanelPreview() {
    AdaptivePhase3PreviewHost(
        activePanel = HudPanel.CAMERA,
        preset = CameraPreset3D.LIVE_TRAIN,
        isFollowingTrain = true,
        safePadding = PaddingValues(top = 34.dp, bottom = 16.dp),
        showCutoutOverlay = true,
        topCenterCutout = true,
    )
}

/**
 * Galaxy Tab S12+ (2800x1752 @ 2.0 -> 1400x876 dp, 16:10 Landscape) Daylight Light Theme:
 * Live Trains panel capped at 380dp with bottom floating tool dock.
 */
@Preview(name = "Tab S12+ 16:10 Light Trains Panel", widthDp = 1400, heightDp = 876, showBackground = true)
@Composable
fun TabS12PlusLandscapeLightPreview() {
    AdaptivePhase3PreviewHost(
        activePanel = HudPanel.TRAINS,
        preset = CameraPreset3D.TAIPEI,
        darkTheme = false,
        safePadding = PaddingValues(top = 28.dp, bottom = 16.dp),
        showCutoutOverlay = true,
        topCenterCutout = true,
    )
}

/**
 * Galaxy Z Fold 8 (4:3 Landscape-first inner screen, 1024x768 dp):
 * Panel width = min(380dp, 1024 * 0.45) = 380dp, clear of vertical fold hinge crease.
 */
@Preview(name = "Z Fold 8 4:3 Inner Landscape", widthDp = 1024, heightDp = 768, showBackground = true)
@Composable
fun ZFold8Inner4x3LandscapePreview() {
    AdaptivePhase3PreviewHost(
        activePanel = HudPanel.CAMERA,
        preset = CameraPreset3D.TAIPEI_101,
        safePadding = PaddingValues(top = 24.dp, bottom = 16.dp),
        showCutoutOverlay = true,
        hingeVerticalFraction = 0.5f,
        foldPosture = FoldPostureInfo(
            isSeparating = true,
            isBookMode = true,
            hingeBoundsLeftDp = 506.dp,
            hingeBoundsRightDp = 518.dp,
        ),
    )
}

/**
 * Galaxy Z Fold 8 Ultra (10:9 near-square inner screen, 802x802 dp):
 * Panel width = min(380dp, 802 * 0.45) = 360.9dp (< 380dp, leaving > 55% map visible).
 */
@Preview(name = "Z Fold 8 Ultra 10:9 Inner", widthDp = 802, heightDp = 802, showBackground = true)
@Composable
fun ZFold8UltraInner10x9Preview() {
    AdaptivePhase3PreviewHost(
        activePanel = HudPanel.SETTINGS,
        preset = CameraPreset3D.TAIPEI,
        safePadding = PaddingValues(top = 24.dp, bottom = 16.dp),
        showCutoutOverlay = true,
        hingeVerticalFraction = 0.5f,
        foldPosture = FoldPostureInfo(
            isSeparating = false,
            isBookMode = false,
        ),
    )
}

/**
 * Galaxy Z Flip 8 (22:9 Portrait, 393x866 dp):
 * Narrow width (< 680dp) renders compact 2-row top HUD + snug wrapContentHeight() bottom drawer.
 */
@Preview(name = "Z Flip 8 22:9 Portrait Bottom Drawer", widthDp = 393, heightDp = 866, showBackground = true)
@Composable
fun ZFlip8PortraitPreview() {
    AdaptivePhase3PreviewHost(
        activePanel = HudPanel.CAMERA,
        preset = CameraPreset3D.TAIPEI_101,
        safePadding = PaddingValues(top = 28.dp, bottom = 16.dp),
        showCutoutOverlay = true,
    )
}

/**
 * Galaxy Z Flip 8 (22:9 Landscape, 866x393 dp):
 * Compact height (< 480dp) uses Decision 892 trailing rail to protect the wide 22:9 horizon.
 */
@Preview(name = "Z Flip 8 22:9 Landscape Rail", widthDp = 866, heightDp = 393, showBackground = true)
@Composable
fun ZFlip8LandscapePreview() {
    AdaptivePhase3PreviewHost(
        activePanel = HudPanel.CAMERA,
        preset = CameraPreset3D.TAIPEI,
        safePadding = PaddingValues(start = 42.dp, top = 20.dp, end = 12.dp, bottom = 14.dp),
        showCutoutOverlay = true,
        leftPunchHole = true,
    )
}

/**
 * Multi-Window / Split-Screen narrowed below 680dp (620x840 dp):
 * Automatically degrades the side floating card into a snug wrapContentHeight() bottom drawer
 * above the bottom dock so narrow windows never render crushed side columns.
 */
@Preview(name = "Split-Screen <680dp Degraded Bottom Drawer", widthDp = 620, heightDp = 840, showBackground = true)
@Composable
fun SplitScreenNarrowBottomDrawerPreview() {
    AdaptivePhase3PreviewHost(
        activePanel = HudPanel.TRAINS,
        preset = CameraPreset3D.TAIPEI,
        safePadding = PaddingValues(top = 24.dp, bottom = 16.dp),
        showCutoutOverlay = true,
    )
}
