package io.github.a91453.railwaygame

import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.AlongSafeHudBox

/** Opens the photo mode from the panels that offer it; `null` (the 2D map, previews) offers it nowhere. */
internal val LocalOpenPhotoMode = staticCompositionLocalOf<(() -> Unit)?> { null }

/** Where the photo mode's button stands on the 3D map; from the bottom or the top start corner of the HUD. */
internal data class PhotoEntryPlacement(
    val visible: Boolean,
    val fromBottom: Boolean = false,
    val startMargin: Dp = 0.dp,
    val verticalMargin: Dp = 0.dp,
)

/**
 * Decision 2325: on a phone held upright, the bottom start corner over the dock (and over the followed
 * train's card), across from the small map, where the thumb is. Elsewhere it stands under the compass
 * ([resolveMap3DCompassPlacement]), or beside it where a low window has no room under. Hidden where the
 * compass has no place either; the camera panel offers the photo mode then.
 */
internal fun resolvePhotoEntryPlacement(
    layoutMode: HudLayoutMode,
    activePanel: HudPanel,
    isFollowingTrain: Boolean,
    maxWidth: Dp,
    maxHeight: Dp,
    fontScale: Float = 1f,
    foldPosture: FoldPostureInfo = FoldPostureInfo(),
    isRtl: Boolean = false,
): PhotoEntryPlacement {
    val hidden = PhotoEntryPlacement(visible = false)
    val compass = resolveMap3DCompassPlacement(layoutMode, activePanel, maxWidth, maxHeight, fontScale, foldPosture, isRtl)
    if (!compass.visible) return hidden
    val underCompass = compass.topMargin + MAP_3D_COMPASS_TOUCH_DP + PHOTO_ENTRY_GAP_DP
    if (layoutMode == HudLayoutMode.NARROW_BOTTOM_SHEET) {
        val bottom = (if (isLargeFontScale(fontScale)) 100.dp else 84.dp) +
            if (isFollowingTrain) followCardReserve(fontScale) + 8.dp else 0.dp
        if (maxHeight - bottom - MAP_3D_COMPASS_TOUCH_DP < underCompass) return hidden
        return PhotoEntryPlacement(visible = true, fromBottom = true, startMargin = 12.dp, verticalMargin = bottom)
    }
    // What is at the start edge below: the small map or the followed train's card, and the dock.
    val small = resolveMiniMap3DPlacement(
        layoutMode = layoutMode, activePanel = activePanel, hudHidden = false, isFollowingTrain = isFollowingTrain,
        maxWidth = maxWidth, maxHeight = maxHeight, fontScale = fontScale, foldPosture = foldPosture, isRtl = isRtl,
    )
    val smallTop = if (small.visible && small.corner == MiniMap3DCorner.BOTTOM_START) {
        maxHeight - small.verticalMargin - small.longestSide
    } else {
        maxHeight
    }
    val foot = if (layoutMode == HudLayoutMode.PHONE_LANDSCAPE_RAIL) 12.dp else 82.dp
    val cardTop = maxHeight - foot - if (isFollowingTrain) followCardReserve(fontScale) + 8.dp else 0.dp
    val hinge = if (foldPosture.isTabletop && foldPosture.hingeBoundsTopDp > 0.dp) foldPosture.hingeBoundsTopDp else maxHeight
    val floor = minOf(minOf(smallTop, cardTop), hinge)
    if (underCompass + MAP_3D_COMPASS_TOUCH_DP + PHOTO_ENTRY_GAP_DP <= floor) {
        return PhotoEntryPlacement(visible = true, startMargin = compass.startMargin, verticalMargin = underCompass)
    }
    val beside = compass.startMargin + MAP_3D_COMPASS_TOUCH_DP + PHOTO_ENTRY_GAP_DP
    val isClear = compass.topMargin + MAP_3D_COMPASS_TOUCH_DP + PHOTO_ENTRY_GAP_DP <= floor
    // A side panel and the trailing rail take at most the far half of the window.
    if (!isClear || beside + MAP_3D_COMPASS_TOUCH_DP > maxWidth / 2) return hidden
    return PhotoEntryPlacement(visible = true, startMargin = beside, verticalMargin = compass.topMargin)
}

private val PHOTO_ENTRY_GAP_DP: Dp = 4.dp

/** The photo mode's button on the 3D map, as its other tools'. */
@Composable
internal fun PhotoModeEntryHudSlot(
    activePanel: HudPanel,
    hudHidden: Boolean,
    isFollowingTrain: Boolean,
    covered: Boolean,
    onOpen: () -> Unit,
) {
    if (hudHidden || covered) return
    val foldPosture = rememberFoldPostureInfo()
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    AlongSafeHudBox {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val fontScale = LocalDensity.current.fontScale
            val placement = resolvePhotoEntryPlacement(
                layoutMode = resolveHudLayoutMode(maxWidth, maxHeight, fontScale),
                activePanel = activePanel,
                isFollowingTrain = isFollowingTrain,
                maxWidth = maxWidth,
                maxHeight = maxHeight,
                fontScale = fontScale,
                foldPosture = foldPosture,
                isRtl = isRtl,
            )
            if (!placement.visible) return@BoxWithConstraints
            AlongHudIconTile(
                glyph = AlongGlyph.PhotoCamera,
                contentDescription = stringResource(R.string.photo_mode_open),
                circular = true,
                tileSize = MAP_3D_COMPASS_SIZE_DP,
                onClick = onOpen,
                modifier = Modifier
                    .align(if (placement.fromBottom) Alignment.BottomStart else Alignment.TopStart)
                    .padding(
                        start = placement.startMargin,
                        top = if (placement.fromBottom) 0.dp else placement.verticalMargin,
                        bottom = if (placement.fromBottom) placement.verticalMargin else 0.dp,
                    )
                    .testTag("photoModeEntry"),
            )
        }
    }
}
