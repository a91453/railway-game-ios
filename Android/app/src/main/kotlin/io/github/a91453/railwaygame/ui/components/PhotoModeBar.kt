package io.github.a91453.railwaygame.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.isTraversalGroup
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.PhotoCompositionGrid
import io.github.a91453.railwaygame.PhotoExposureBias
import io.github.a91453.railwaygame.PhotoLensPreset
import io.github.a91453.railwaygame.PhotoLightingOverride
import io.github.a91453.railwaygame.PhotoLook
import io.github.a91453.railwaygame.PhotoMode
import io.github.a91453.railwaygame.PhotoNotice
import io.github.a91453.railwaygame.PostcardSpot
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.RailPassportPhotoEvaluator
import io.github.a91453.railwaygame.RailPassportPhotoEvaluator.Step
import io.github.a91453.railwaygame.RailPassportPresenter
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/** How wide the buttons, the postcard and its tip are at the most, and the round shutter. */
private val CONTROLS_WIDTH = 520.dp
private val SHUTTER_SIZE = 68.dp

/** Under this height an open tip takes the rows' room, and the lights and lenses share one row. */
private val LOW_WINDOW = 480.dp

/** The rounded track the lenses, the lights and the dial stand on. */
private val TRACK = RoundedCornerShape(24.dp)

/** The words of each light, the game's own first. */
internal fun photoLightTitle(light: PhotoLightingOverride): Int = when (light) {
    PhotoLightingOverride.FOLLOW_WORLD -> R.string.photo_light_live
    PhotoLightingOverride.DAWN -> R.string.photo_light_dawn
    PhotoLightingOverride.NOON -> R.string.photo_light_noon
    PhotoLightingOverride.DUSK -> R.string.photo_light_dusk
    PhotoLightingOverride.NIGHT -> R.string.photo_light_night
}

/** Whether the lenses and the lights give their room to the open tip. */
internal fun photoTipTakesTheRows(height: Dp, isTipOpen: Boolean): Boolean = isTipOpen && height < LOW_WINDOW

/**
 * Decision 2325: the photo mode's buttons over the 3D map, as iOS's `Map3DPhotoBar` and
 * `Map3DPostcardGuide`. A tap on the map puts all of them away and brings them back, and leaves the
 * composition lines (decision 2333); none is ever in a picture, which is the map's own drawing. Nothing here moves by itself, so there is no motion to reduce.
 */
@Composable
internal fun PhotoModeBar(mode: PhotoMode, language: AdvisorLanguage, onClose: () -> Unit, onScenic: () -> Unit, onShutter: () -> Unit) {
    val look = mode.look ?: return
    // Decision 2333: under the buttons and there without them.
    if (mode.grid != PhotoCompositionGrid.OFF) CompositionGrid(mode.grid)
    if (!mode.showsControls) {
        // The buttons are away; a finger goes through to the map, and TalkBack finds the way back.
        val show = stringResource(R.string.photo_controls_show)
        Box(
            Modifier.fillMaxSize().semantics {
                contentDescription = show
                role = Role.Button
                onClick(label = show) {
                    mode.showControls()
                    true
                }
            },
        )
        return
    }
    AlongSafeHudBox {
        BoxWithConstraints(Modifier.fillMaxSize().semantics { isTraversalGroup = true }) {
            val height = maxHeight
            Row(
                Modifier.align(Alignment.TopCenter).fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Scenic(onScenic)
                Spacer(Modifier.weight(1f))
                val words = DisplayLanguage.fromAdvisorLanguage(language)
                AlongHudIconTile(
                    glyph = AlongGlyph.PhotoGrid,
                    contentDescription = PhotoCompositionGrid.name(words),
                    isActive = mode.grid != PhotoCompositionGrid.OFF,
                    saysSelection = false,
                    circular = true,
                    onClick = mode::changeGrid,
                    modifier = Modifier.testTag("photoModeGrid").semantics {
                        stateDescription = mode.grid.title(words)
                        // The tile's own tap, with these words for it.
                        onClick(label = PhotoCompositionGrid.hint(words), action = null)
                    },
                )
                AlongHudIconTile(
                    glyph = AlongGlyph.Close,
                    contentDescription = stringResource(R.string.photo_mode_close),
                    circular = true,
                    onClick = onClose,
                    modifier = Modifier.testTag("photoModeClose"),
                )
            }
            // Decision 2581: what a scenic spot shows is read under the picture, over the buttons.
            val caption = mode.notice?.takeIf { it.kind == PhotoNotice.Kind.SCENIC }
            mode.notice?.takeIf { it != caption }?.let { Notice(it, Modifier.align(Alignment.TopCenter).padding(start = 16.dp, end = 16.dp, top = 64.dp)) }
            Column(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .widthIn(max = CONTROLS_WIDTH)
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                caption?.let { Notice(it, Modifier) }
                val guidance = mode.guidance
                if (guidance != null) {
                    if (mode.showsTip) {
                        Tip(guidance.spot, language, mode.isApplied(guidance.spot), Modifier.heightIn(max = height * 0.42f)) { mode.apply(guidance.spot) }
                    }
                    Postcard(guidance, mode.showsTip, language, mode::toggleTip)
                }
                if (!photoTipTakesTheRows(height, mode.showsTip && guidance != null)) {
                    if (height < LOW_WINDOW) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Lights(look, mode::choose, Modifier.weight(1f))
                            Lenses(look, language, mode::choose, Modifier.weight(1f))
                        }
                    } else {
                        Lights(look, mode::choose)
                        Lenses(look, language, mode::choose)
                    }
                }
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Exposure(look.exposure, mode::adjustExposure, mode::zeroExposure, Modifier.weight(1f, fill = false))
                    Shutter(isReady = !mode.isTaking, onShutter)
                    Reset(isOn = look.isChanged, mode::reset)
                }
            }
        }
    }
}

/**
 * Decision 2333: the composition lines, over the whole map as the picture is. For the eye alone: no
 * finger and no TalkBack finds them, and the shutter reads the map's own texture, which they are not in.
 */
@Composable
private fun CompositionGrid(grid: PhotoCompositionGrid) {
    Canvas(Modifier.fillMaxSize()) {
        val path = Path()
        for (line in grid.lines(size.width.toDouble(), size.height.toDouble())) {
            path.moveTo((line.x1 * size.width).toFloat(), (line.y1 * size.height).toFloat())
            path.lineTo((line.x2 * size.width).toFloat(), (line.y2 * size.height).toFloat())
        }
        for (stroke in PhotoCompositionGrid.STROKES) {
            drawPath(path, Color(stroke.rgb).copy(alpha = stroke.opacity.toFloat()), style = Stroke(stroke.width.dp.toPx()))
        }
    }
}

/** Decision 2581: to the next of the map's scenic spots. */
@Composable
private fun Scenic(onClick: () -> Unit) {
    val c = AlongTheme.colors
    AlongTouchTargetBox(
        onClick = onClick,
        onClickLabel = stringResource(R.string.photo_scenic_hint),
        modifier = Modifier.testTag("photoModeScenic").semantics(mergeDescendants = true) {},
    ) {
        Row(
            Modifier
                .clip(TRACK)
                .background(c.surfaceHud, TRACK)
                .border(1.dp, c.borderSubtle, TRACK)
                .heightIn(min = 44.dp)
                .padding(horizontal = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            AlongGlyphIcon(glyph = AlongGlyph.Star, tint = c.accentTealOnTint, size = 18.dp)
            Text(
                stringResource(R.string.photo_scenic),
                color = c.textPrimary,
                style = AlongTheme.typography.chipLabel,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

// The postcard

@Composable
private fun Postcard(guidance: RailPassportPhotoEvaluator.Guidance, isTipOpen: Boolean, language: AdvisorLanguage, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val title = guidance.spot.title.text(DisplayLanguage.fromAdvisorLanguage(language))
    val step = RailPassportPresenter.text(guidance, language)
    val state = RailPassportPresenter.collected(guidance.isCollected, language)
    val hint = RailPassportPresenter.tipHint(isTipOpen, language)
    val isReady = guidance.step == Step.Ready
    Surface(
        modifier = Modifier
            .clip(TRACK)
            .testTag("photoModePostcard")
            .semantics(mergeDescendants = true) { stateDescription = state },
        shape = TRACK,
        color = c.surfaceHud,
        border = BorderStroke(if (isReady) 1.5.dp else 1.dp, if (isReady) c.statusGreen else c.borderSubtle),
        shadowElevation = 4.dp,
    ) {
        AlongTouchTargetBox(onClick = onClick, onClickLabel = hint) {
            Row(
                Modifier.padding(horizontal = 14.dp, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                AlongGlyphIcon(
                    glyph = if (guidance.isCollected) AlongGlyph.Check else AlongGlyph.PhotoCamera,
                    tint = if (guidance.isCollected) c.statusGreen else c.accentTealOnTint,
                )
                Column(Modifier.weight(1f, fill = false)) {
                    Text(title, color = c.textPrimary, style = AlongTheme.typography.cardTitle, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(
                        step,
                        color = if (isReady) c.statusGreen else c.textSecondary,
                        style = AlongTheme.typography.bodyCompact.copy(fontWeight = if (isReady) FontWeight.Bold else FontWeight.Normal),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                AlongGlyphIcon(glyph = if (isTipOpen) AlongGlyph.Minus else AlongGlyph.Plus, tint = c.textSecondary, size = 14.dp)
            }
        }
    }
}

/** How to frame the postcard, and one button for its lens and exposure. The hour is chosen among the lights. */
@Composable
private fun Tip(spot: PostcardSpot, language: AdvisorLanguage, isApplied: Boolean, modifier: Modifier, onApply: () -> Unit) {
    val c = AlongTheme.colors
    AlongFloatingCard(modifier = modifier.fillMaxWidth().testTag("photoModeTip")) {
        Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(RailPassportPresenter.settings(spot, language), color = c.textPrimary, style = AlongTheme.typography.cardTitle)
            Text(
                spot.tip.text(DisplayLanguage.fromAdvisorLanguage(language)),
                color = c.textSecondary,
                style = AlongTheme.typography.bodyCompact,
            )
            AlongActionButton(
                text = RailPassportPresenter.apply(spot, language),
                style = CtaStyle.TEAL,
                leadingGlyph = if (isApplied) AlongGlyph.Check else AlongGlyph.PhotoCamera,
                enabled = !isApplied,
                modifier = Modifier.fillMaxWidth().testTag("photoModeApply"),
                onClick = onApply,
            )
        }
    }
}

// The lights, the lenses and the dial

@Composable
private fun Track(modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) {
    val c = AlongTheme.colors
    Row(
        modifier = modifier
            .clip(TRACK)
            .background(c.surfaceHud, TRACK)
            .border(1.dp, c.borderSubtle, TRACK)
            .horizontalScroll(rememberScrollState())
            .padding(horizontal = 4.dp)
            .selectableGroup(),
        verticalAlignment = Alignment.CenterVertically,
        content = content,
    )
}

/** One of a [Track]'s choices. */
@Composable
private fun Choice(isChosen: Boolean, description: String, onClick: () -> Unit, content: @Composable () -> Unit) {
    val c = AlongTheme.colors
    Box(
        modifier = Modifier
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .widthIn(min = MIN_TOUCH_TARGET_DP)
            .selectable(selected = isChosen, role = Role.RadioButton, onClick = onClick)
            .semantics { contentDescription = description },
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier
                .clip(CircleShape)
                .background(if (isChosen) c.accentTeal else c.surfaceHud, CircleShape)
                .heightIn(min = 38.dp)
                .widthIn(min = 40.dp)
                .padding(horizontal = 8.dp, vertical = 4.dp)
                .clearAndSetSemantics {},
            contentAlignment = Alignment.Center,
        ) { content() }
    }
}

@Composable
private fun Lights(look: PhotoLook, onChoose: (PhotoLightingOverride) -> Unit, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    Track(modifier.testTag("photoModeLights")) {
        for (light in PhotoLightingOverride.entries) {
            val title = stringResource(photoLightTitle(light))
            val isChosen = look.light == light
            Choice(isChosen, stringResource(R.string.photo_light_fmt, title), { onChoose(light) }) {
                Text(
                    title,
                    color = if (isChosen) c.onAccentTeal else c.textPrimary,
                    style = AlongTheme.typography.chipLabel,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** A tap on the lens chosen gives the map's own back. */
@Composable
private fun Lenses(look: PhotoLook, language: AdvisorLanguage, onChoose: (PhotoLensPreset?) -> Unit, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val words = DisplayLanguage.fromAdvisorLanguage(language)
    Track(modifier.testTag("photoModeLenses")) {
        for (lens in PhotoLensPreset.entries) {
            val isChosen = look.lens == lens
            val ink = if (isChosen) c.onAccentTeal else c.textPrimary
            Choice(isChosen, "${lens.title(words)}. ${lens.hint(words)}", { onChoose(lens.takeUnless { isChosen }) }) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(
                        "${lens.focalLength}",
                        color = ink,
                        style = AlongTheme.typography.chipLabel,
                        maxLines = 1,
                        softWrap = false,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        "mm",
                        color = ink,
                        style = AlongTheme.typography.microLabel,
                        maxLines = 1,
                        softWrap = false,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
private fun Exposure(exposure: PhotoExposureBias, onAdjust: (Int) -> Unit, onZero: () -> Unit, modifier: Modifier) {
    val c = AlongTheme.colors
    val says = stringResource(R.string.photo_exposure_fmt, exposure.text)
    Row(
        modifier.clip(TRACK).background(c.surfaceHud, TRACK).border(1.dp, c.borderSubtle, TRACK).testTag("photoModeExposure"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        DialButton(AlongGlyph.Minus, stringResource(R.string.photo_exposure_darker), exposure.steps > PhotoExposureBias.MINIMUM_STEPS) { onAdjust(-1) }
        AlongTouchTargetBox(
            onClick = onZero,
            onClickLabel = stringResource(R.string.photo_exposure_zero),
            modifier = Modifier.weight(1f, fill = false).semantics(mergeDescendants = true) {
                contentDescription = says
                liveRegion = LiveRegionMode.Polite
            },
        ) {
            Text(
                exposure.text,
                color = if (exposure == PhotoExposureBias.ZERO) c.textPrimary else c.accentTealOnTint,
                style = AlongTheme.typography.chipLabel,
                textAlign = TextAlign.Center,
                maxLines = 1,
                softWrap = false,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(min = 56.dp).clearAndSetSemantics {},
            )
        }
        DialButton(AlongGlyph.Plus, stringResource(R.string.photo_exposure_brighter), exposure.steps < PhotoExposureBias.MAXIMUM_STEPS) { onAdjust(1) }
    }
}

@Composable
private fun DialButton(glyph: AlongGlyph, description: String, isOn: Boolean, onClick: () -> Unit) {
    val c = AlongTheme.colors
    AlongTouchTargetBox(onClick = onClick, enabled = isOn, modifier = Modifier.semantics { contentDescription = description }) {
        AlongGlyphIcon(glyph = glyph, tint = if (isOn) c.textPrimary else c.textTertiary, size = 16.dp)
    }
}

@Composable
private fun Shutter(isReady: Boolean, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val description = stringResource(R.string.photo_shutter)
    AlongTouchTargetBox(
        onClick = onClick,
        enabled = isReady,
        modifier = Modifier.testTag("photoModeShutter").semantics { contentDescription = description },
    ) {
        Box(
            Modifier.size(SHUTTER_SIZE).clip(CircleShape).background(c.surfaceHud, CircleShape).border(2.dp, c.accentTeal, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                Modifier.size(SHUTTER_SIZE - 14.dp).clip(CircleShape).background(if (isReady) c.accentTeal else c.surfaceChip, CircleShape),
                contentAlignment = Alignment.Center,
            ) { AlongGlyphIcon(glyph = AlongGlyph.PhotoCamera, tint = if (isReady) c.onAccentTeal else c.textTertiary, size = 26.dp) }
        }
    }
}

@Composable
private fun Reset(isOn: Boolean, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val description = stringResource(R.string.photo_reset)
    AlongTouchTargetBox(
        onClick = onClick,
        enabled = isOn,
        modifier = Modifier.testTag("photoModeReset").semantics { contentDescription = description },
    ) {
        Box(
            Modifier.size(44.dp).clip(CircleShape).background(c.surfaceHud, CircleShape).border(1.dp, c.borderSubtle, CircleShape),
            contentAlignment = Alignment.Center,
        ) { AlongGlyphIcon(glyph = AlongGlyph.Undo, tint = if (isOn) c.textPrimary else c.textTertiary, modifier = Modifier.alpha(if (isOn) 1f else 0.6f)) }
    }
}

// What is said for a few seconds

@Composable
private fun Notice(notice: PhotoNotice, modifier: Modifier) {
    val c = AlongTheme.colors
    val isGood = notice.kind == PhotoNotice.Kind.SAVED || notice.kind == PhotoNotice.Kind.PASSPORT
    val isBad = notice.kind == PhotoNotice.Kind.NOT_SAVED || notice.kind == PhotoNotice.Kind.PASSPORT_NOT_KEPT
    // A new node for each, so TalkBack reads each once.
    key(notice.serial) {
        AlongFloatingCard(
            modifier = modifier.widthIn(max = 420.dp).testTag("photoModeNotice").semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
            borderColor = if (isBad) c.statusOrange else if (isGood) c.statusGreen else c.borderSubtle,
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                AlongGlyphIcon(
                    glyph = when (notice.kind) {
                        PhotoNotice.Kind.HINT -> AlongGlyph.Eye
                        PhotoNotice.Kind.SAVED -> AlongGlyph.Check
                        PhotoNotice.Kind.PASSPORT, PhotoNotice.Kind.SCENIC -> AlongGlyph.Star
                        PhotoNotice.Kind.NOT_SAVED, PhotoNotice.Kind.PASSPORT_NOT_KEPT, PhotoNotice.Kind.NO_SCENIC -> AlongGlyph.Close
                    },
                    tint = if (isBad) c.statusOrange else if (isGood) c.statusGreen else c.textSecondary,
                )
                Column {
                    notice.title?.let { Text(it, color = c.textPrimary, style = AlongTheme.typography.cardTitle) }
                    Text(photoNoticeText(notice), color = c.textPrimary, style = AlongTheme.typography.bodyCompact)
                }
            }
        }
    }
}

@Composable
private fun photoNoticeText(notice: PhotoNotice): String {
    val own = when (notice.kind) {
        PhotoNotice.Kind.HINT -> stringResource(R.string.photo_hint)
        PhotoNotice.Kind.SAVED -> stringResource(R.string.photo_saved)
        PhotoNotice.Kind.NOT_SAVED -> stringResource(R.string.photo_not_saved)
        PhotoNotice.Kind.NO_SCENIC -> stringResource(R.string.photo_scenic_none)
        PhotoNotice.Kind.PASSPORT, PhotoNotice.Kind.PASSPORT_NOT_KEPT, PhotoNotice.Kind.SCENIC -> null
    }
    return listOfNotNull(own, notice.text).joinToString("\n")
}
