package io.github.a91453.railwaygame.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.displayCutoutPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.actionLabelMaxLines
import io.github.a91453.railwaygame.isLargeFontScale
import io.github.a91453.railwaygame.touchTargetFor
import io.github.a91453.railwaygame.ui.theme.AlongGlassFill
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.WithAlongColors
import io.github.a91453.railwaygame.ui.theme.inkOn

/**
 * Protects edge-floating HUD layers from Android system bars and display cutouts
 * (punch-hole cameras and notches in both portrait and landscape), while letting
 * full-bleed map/3D backdrops underneath draw edge-to-edge.
 */
fun Modifier.alongHudSafeInsets(
    simulatedSafePadding: PaddingValues = PaddingValues(0.dp),
): Modifier = this.safeDrawingPadding().padding(simulatedSafePadding)

/**
 * Protects bottom sheets and modal panels from the gesture navigation bar and
 * left/right display cutouts while preserving top edge-to-edge scrim coverage.
 */
fun Modifier.alongSheetSafeInsets(
    simulatedSafePadding: PaddingValues = PaddingValues(0.dp),
): Modifier = this.navigationBarsPadding().displayCutoutPadding().padding(simulatedSafePadding)

/**
 * Full-screen container whose children sit strictly inside [WindowInsets.safeDrawing]
 * (plus optional [simulatedSafePadding] for `@Preview` cutout verification).
 */
@Composable
fun AlongSafeHudBox(
    modifier: Modifier = Modifier,
    simulatedSafePadding: PaddingValues = PaddingValues(0.dp),
    content: @Composable BoxScope.() -> Unit,
) {
    Box(
        modifier = modifier
            .fillMaxSize()
            .alongHudSafeInsets(simulatedSafePadding),
        content = content,
    )
}

/**
 * Visual overlay helper used solely in cutout & hinge verification `@Preview`s to
 * render simulated Android punch-hole cameras, top-center tablet notches, status bar,
 * bottom gesture bar, and foldable hinge crease bands.
 */
@Composable
fun BoxScope.SimulatedDeviceCutoutOverlay(
    safePadding: PaddingValues,
    leftPunchHole: Boolean = true,
    rightPunchHole: Boolean = false,
    topCenterCutout: Boolean = false,
    hingeVerticalFraction: Float? = null,
    hingeHorizontalFraction: Float? = null,
) {
    val startPad = safePadding.calculateLeftPadding(androidx.compose.ui.unit.LayoutDirection.Ltr)
    val endPad = safePadding.calculateRightPadding(androidx.compose.ui.unit.LayoutDirection.Ltr)
    val topPad = safePadding.calculateTopPadding()
    val bottomPad = safePadding.calculateBottomPadding()

    if (hingeVerticalFraction != null) {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val bandWidth = 14.dp
            val xOffset = (maxWidth * hingeVerticalFraction) - (bandWidth / 2)
            Box(
                modifier = Modifier
                    .offset(x = xOffset)
                    .fillMaxHeight()
                    .width(bandWidth)
                    .background(Color(0x3338C6B4))
                    .border(0.5.dp, Color(0x6638C6B4)),
            )
        }
    }
    if (hingeHorizontalFraction != null) {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val bandHeight = 14.dp
            val yOffset = (maxHeight * hingeHorizontalFraction) - (bandHeight / 2)
            Box(
                modifier = Modifier
                    .offset(y = yOffset)
                    .fillMaxWidth()
                    .height(bandHeight)
                    .background(Color(0x3338C6B4))
                    .border(0.5.dp, Color(0x6638C6B4)),
            )
        }
    }

    if (topPad > 0.dp) {
        Box(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .height(topPad)
                .background(Color(0x55FF5252)),
        ) {
            if (topCenterCutout) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .width(126.dp)
                        .height(minOf(topPad, 28.dp))
                        .background(
                            Color(0xFF000000),
                            RoundedCornerShape(bottomStart = 12.dp, bottomEnd = 12.dp),
                        )
                        .border(
                            1.dp,
                            Color(0xFFFF6E6E),
                            RoundedCornerShape(bottomStart = 12.dp, bottomEnd = 12.dp),
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    Box(
                        modifier = Modifier
                            .size(9.dp)
                            .background(Color(0xFF1C2733), CircleShape)
                            .border(1.dp, Color(0xFFFF6E6E), CircleShape),
                    )
                }
            } else {
                Text(
                    text = "Status Bar Safe Inset (${topPad.value.toInt()}dp)",
                    color = Color(0xFFFFD6D6),
                    fontSize = 9.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.align(Alignment.Center),
                )
            }
        }
    }
    if (bottomPad > 0.dp) {
        Box(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .fillMaxWidth()
                .height(bottomPad)
                .background(Color(0x44FF5252)),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .width(96.dp)
                    .height(4.dp)
                    .background(Color(0xCCFFFFFF), RoundedCornerShape(2.dp)),
            )
        }
    }
    if (leftPunchHole && startPad > 0.dp) {
        Box(
            modifier = Modifier
                .align(Alignment.CenterStart)
                .width(startPad)
                .height(220.dp)
                .background(Color(0x44FF5252)),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .size(22.dp)
                    .background(Color(0xFF000000), CircleShape)
                    .border(1.5.dp, Color(0xFFFF6E6E), CircleShape),
            )
        }
    }
    if (rightPunchHole && endPad > 0.dp) {
        Box(
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .width(endPad)
                .height(220.dp)
                .background(Color(0x44FF5252)),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .size(22.dp)
                    .background(Color(0xFF000000), CircleShape)
                    .border(1.5.dp, Color(0xFFFF6E6E), CircleShape),
            )
        }
    }
}

/**
 * Corner-16dp floating panel, a glass surface ([alongGlass]), adapted to AlongTheme light/dark
 * tokens. [backgroundColor] fills it with one colour instead.
 *
 * Decision 2607: one that stands over the map while the game goes on (a dock, the followed train)
 * is clear glass with [isSeeThrough]. One that is read or filled in (a panel, a dialog) is nearly
 * solid, as it is by default.
 */
@Composable
fun AlongFloatingCard(
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(AlongTheme.dimens.cornerCard),
    backgroundColor: Color? = null,
    isSeeThrough: Boolean = false,
    borderColor: Color = AlongTheme.colors.borderSubtle,
    shadowElevation: Dp = 8.dp,
    contentPadding: PaddingValues = PaddingValues(14.dp),
    content: @Composable BoxScope.() -> Unit,
) {
    Surface(
        modifier = modifier.alongGlass(
            shape = shape,
            fill = backgroundColor?.let(::AlongGlassFill)
                ?: if (isSeeThrough) AlongTheme.colors.glassCard else AlongTheme.colors.glassCardHighContrast,
            elevation = shadowElevation,
            borderColor = borderColor,
        ),
        shape = shape,
        // The glass is drawn by the modifier; the Surface clips, and keeps a finger off the map under it.
        color = Color.Transparent,
    ) {
        WithAlongColors(if (isSeeThrough) AlongTheme.colorsOnCardGlass else AlongTheme.colors) {
            Box(modifier = Modifier.padding(contentPadding), content = content)
        }
    }
}

/**
 * Compact floating HUD capsule used in top status & budget strips: a true capsule of glass, as
 * iOS's. One that holds 48 dp touch targets needs no vertical [contentPadding]; one of several
 * lines takes a rounded [shape]. [backgroundColor] fills it with one colour instead.
 */
@Composable
fun AlongHudPill(
    modifier: Modifier = Modifier,
    shape: Shape = CircleShape,
    backgroundColor: Color? = null,
    borderColor: Color = AlongTheme.colors.borderSubtle,
    contentPadding: PaddingValues = PaddingValues(horizontal = 14.dp, vertical = 6.dp),
    content: @Composable () -> Unit,
) {
    Surface(
        modifier = modifier.alongGlass(
            shape = shape,
            fill = backgroundColor?.let(::AlongGlassFill) ?: AlongTheme.colors.glassHud,
            elevation = 6.dp,
            borderColor = borderColor,
        ),
        shape = shape,
        color = Color.Transparent,
    ) {
        WithAlongColors(AlongTheme.colorsOnHudGlass) {
            Box(modifier = Modifier.padding(contentPadding), contentAlignment = Alignment.Center) {
                content()
            }
        }
    }
}

/**
 * Enables S-Pen / mouse cursor tracking and pointer-hover state observation on
 * interactive HUD controls.
 */
fun Modifier.alongPointerHover(
    interactionSource: MutableInteractionSource,
    pointerIcon: PointerIcon = PointerIcon.Hand,
): Modifier = this
    .pointerHoverIcon(pointerIcon)
    .hoverable(interactionSource = interactionSource)

/**
 * Decision 1406: gives a compact visual control (a chip, a pill, a stepper, a
 * small close glyph) a touch target of at least 48 × 48 dp without enlarging what
 * is drawn. [content] draws the visual part, centred in the target.
 */
@Composable
fun AlongTouchTargetBox(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    role: Role? = Role.Button,
    onClickLabel: String? = null,
    interactionSource: MutableInteractionSource = remember { MutableInteractionSource() },
    content: @Composable BoxScope.() -> Unit,
) {
    Box(
        modifier = modifier
            .sizeIn(minWidth = MIN_TOUCH_TARGET_DP, minHeight = MIN_TOUCH_TARGET_DP)
            .then(if (enabled) Modifier.alongPointerHover(interactionSource) else Modifier)
            .clickable(
                enabled = enabled,
                onClickLabel = onClickLabel,
                role = role,
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
        content = content,
    )
}

/**
 * Tactile icon button with >=48dp hit target (decision 1406), a rounded square or [circular]:
 * glass over the map, or flat inside sheets and cards ([elevated] off). Optional subtle teal
 * highlight ring, S-Pen/mouse hover feedback, and red badge.
 *
 * Decision 1955: [isActive] is null for a plain button. A tile that opens a panel or keeps a
 * mode passes true or false, and TalkBack says whether it is chosen unless [saysSelection] is off.
 */
@Composable
fun AlongHudIconTile(
    glyph: AlongGlyph,
    contentDescription: String,
    modifier: Modifier = Modifier,
    isActive: Boolean? = null,
    saysSelection: Boolean = isActive != null,
    circular: Boolean = false,
    elevated: Boolean = true,
    hasBadgeDot: Boolean = false,
    badgeCount: Int? = null,
    tileSize: Dp = 40.dp,
    onClick: () -> Unit = {},
) {
    val c = AlongTheme.colors
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val shape = if (circular) CircleShape else RoundedCornerShape(AlongTheme.dimens.cornerControl)
    val baseBg = if (elevated) c.surfaceHud.copy(alpha = 1f) else c.surfaceInset
    val lit = isActive == true
    val bg = when {
        lit -> c.accentTeal.copy(alpha = if (c.isDark) 0.24f else 0.14f).compositeOver(baseBg)
        hovered -> c.accentTeal.copy(alpha = if (c.isDark) 0.14f else 0.08f).compositeOver(baseBg)
        else -> baseBg
    }
    val fg = when {
        lit || hovered -> c.accentTealOnTint
        else -> c.textPrimary
    }
    val border = when {
        lit -> c.accentTeal
        hovered -> c.accentTeal.copy(alpha = 0.72f)
        else -> c.borderSubtle
    }
    val borderWidth = if (lit || hovered) 1.5.dp else if (elevated) AlongTheme.dimens.hairline else 1.dp
    val hitSize = touchTargetFor(tileSize)

    Box(
        modifier = modifier
            .size(hitSize)
            .alongPointerHover(interactionSource)
            // Decision 1748: TalkBack reads the tile's name as one button; the glyph inside draws only.
            .semantics {
                this.contentDescription = contentDescription
                role = Role.Button
                if (saysSelection) selected = lit
            }
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                role = Role.Button,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        if (elevated) {
            Box(
                modifier = Modifier
                    .size(tileSize)
                    .alongGlass(
                        shape = shape,
                        fill = if (lit || hovered) AlongGlassFill(bg) else c.glassHud,
                        elevation = 4.dp,
                        borderColor = border,
                        borderWidth = borderWidth,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                AlongGlyphIcon(glyph = glyph, tint = fg, size = 18.dp)
            }
        } else {
            Box(
                modifier = Modifier
                    .size(tileSize)
                    .clip(shape)
                    .background(bg, shape)
                    .border(borderWidth, border, shape),
                contentAlignment = Alignment.Center,
            ) {
                AlongGlyphIcon(glyph = glyph, tint = fg, size = (tileSize.value * 0.45f).dp)
            }
        }
        if (badgeCount != null && badgeCount > 0) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .background(c.statusRed, CircleShape)
                    .border(1.dp, c.surfaceHud, CircleShape)
                    .padding(horizontal = 4.dp, vertical = 1.dp),
            ) {
                Text(
                    text = badgeCount.toString(),
                    color = inkOn(c.statusRed),
                    fontSize = 9.sp,
                    fontWeight = FontWeight.Bold,
                )
            }
        } else if (hasBadgeDot) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(2.dp)
                    .size(9.dp)
                    .background(c.statusRed, CircleShape)
                    .border(1.5.dp, c.surfaceHud, CircleShape),
            )
        }
    }
}

/**
 * Decision 1406: a label–trailing row that becomes a column when [stacked]
 * (narrow panels or `fontScale >= 1.3f`, see `PanelLayoutPolicy`), so the
 * trailing part (a badge, a stepper, an action) never pushes the label to zero
 * width or off the card. [leading] gets the modifier that sizes it.
 */
@Composable
fun AlongAdaptiveRow(
    stacked: Boolean,
    modifier: Modifier = Modifier,
    spacing: Dp = 6.dp,
    leading: @Composable (Modifier) -> Unit,
    trailing: @Composable () -> Unit,
) {
    if (stacked) {
        Column(
            modifier = modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(spacing),
        ) {
            leading(Modifier.fillMaxWidth())
            trailing()
        }
    } else {
        Row(
            modifier = modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            leading(Modifier.weight(1f).padding(end = spacing))
            trailing()
        }
    }
}

/** Transit route badge (e.g. A, BL, R, TRA, HSR) with crisp contrast. */
@Composable
fun AlongLineBadge(
    code: String,
    color: Color,
    modifier: Modifier = Modifier,
    compact: Boolean = false,
) {
    val shape = RoundedCornerShape(if (compact) 6.dp else 8.dp)
    Box(
        modifier = modifier
            .background(color, shape)
            .padding(
                horizontal = if (compact) 6.dp else 8.dp,
                vertical = if (compact) 2.dp else 3.dp,
            ),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = code,
            color = inkOn(color),
            style = AlongTheme.typography.chipLabel.copy(
                fontSize = if (compact) 10.sp else 11.sp,
                fontWeight = FontWeight.ExtraBold,
            ),
            maxLines = 1,
        )
    }
}

enum class StatusTone { ON_TIME, WARNING, DELAY }

/** Compact punctuality / capacity status pill. */
@Composable
fun AlongStatusBadge(
    text: String,
    tone: StatusTone,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val (fg, bg) = when (tone) {
        StatusTone.ON_TIME -> c.statusGreen to c.statusGreenBg
        StatusTone.WARNING -> c.statusOrange to c.statusOrangeBg
        StatusTone.DELAY -> c.statusRed to c.statusRedBg
    }
    Box(
        modifier = modifier
            .background(bg, RoundedCornerShape(999.dp))
            .border(1.dp, fg.copy(alpha = 0.35f), RoundedCornerShape(999.dp))
            .padding(horizontal = 8.dp, vertical = 3.dp),
    ) {
        Text(
            text = text,
            color = fg,
            style = AlongTheme.typography.chipLabel,
            maxLines = 1,
            softWrap = false,
        )
    }
}

/**
 * Label-above-value metric tile with high-readability
 * tabular-digit data cards, with optional miniature progress bar.
 */
@Composable
fun AlongMetricTile(
    label: String,
    value: String,
    modifier: Modifier = Modifier,
    valueColor: Color = AlongTheme.colors.textPrimary,
    progress: Float? = null,
    progressColor: Color = AlongTheme.colors.accentTeal,
) {
    val c = AlongTheme.colors
    val largeFont = isLargeFontScale(LocalDensity.current.fontScale)
    Column(
        modifier = modifier
            .background(c.surfaceInset, RoundedCornerShape(10.dp))
            .border(1.dp, c.divider, RoundedCornerShape(10.dp))
            .padding(horizontal = 10.dp, vertical = 7.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(
            text = label,
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
            maxLines = if (largeFont) 2 else 1,
            overflow = TextOverflow.Ellipsis,
        )
        Text(
            text = value,
            color = valueColor,
            style = AlongTheme.typography.metricValue,
            maxLines = if (largeFont) 2 else 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (progress != null) {
            Spacer(Modifier.height(2.dp))
            AlongMeterBar(
                fraction = progress,
                fillColor = progressColor,
                trackColor = c.surfaceChip,
            )
        }
    }
}

@Composable
fun AlongMeterBar(
    fraction: Float,
    fillColor: Color,
    trackColor: Color,
    modifier: Modifier = Modifier,
    height: Dp = 5.dp,
) {
    val clamped = fraction.coerceIn(0f, 1f)
    Canvas(modifier = modifier.fillMaxWidth().height(height)) {
        val r = CornerRadius(size.height / 2f, size.height / 2f)
        drawRoundRect(color = trackColor, cornerRadius = r)
        if (clamped > 0f) {
            drawRoundRect(
                color = fillColor,
                size = Size(size.width * clamped, size.height),
                cornerRadius = r,
            )
        }
    }
}

/** Train journey progress track with warm station gold node marker. */
@Composable
fun AlongTrainProgressBar(
    progress: Float,
    lineColor: Color,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val clamped = progress.coerceIn(0f, 1f)
    Canvas(modifier = modifier.fillMaxWidth().height(16.dp)) {
        val trackHeight = 6.dp.toPx()
        val y = (size.height - trackHeight) / 2f
        val r = CornerRadius(trackHeight / 2f, trackHeight / 2f)
        drawRoundRect(color = c.surfaceChip, topLeft = Offset(0f, y), size = Size(size.width, trackHeight), cornerRadius = r)
        drawRoundRect(
            color = lineColor,
            topLeft = Offset(0f, y),
            size = Size(size.width * clamped, trackHeight),
            cornerRadius = r,
        )
        val cx = (size.width * clamped).coerceIn(7.dp.toPx(), size.width - 7.dp.toPx())
        val cy = size.height / 2f
        drawCircle(color = c.badgeStationInk, radius = 7.dp.toPx(), center = Offset(cx, cy))
        drawCircle(color = c.badgeStationGold, radius = 5.dp.toPx(), center = Offset(cx, cy))
    }
}

enum class CtaStyle { GOLD, TEAL, SECONDARY }

/** Primary action CTA: Gold (high-visibility cockpit CTA) or Teal (AlongTheLine signature). */
@Composable
fun AlongActionButton(
    text: String,
    modifier: Modifier = Modifier,
    style: CtaStyle = CtaStyle.GOLD,
    leadingGlyph: AlongGlyph? = null,
    enabled: Boolean = true,
    onClick: () -> Unit = {},
) {
    val c = AlongTheme.colors
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val (baseBg, fg, baseBorder) = if (!enabled) {
        Triple(c.surfaceChip, c.textTertiary, c.divider)
    } else {
        when (style) {
            CtaStyle.GOLD -> Triple(c.accentGoldCta, c.onAccentGoldCta, c.accentGoldCta)
            CtaStyle.TEAL -> Triple(c.accentTeal, c.onAccentTeal, c.accentTeal)
            CtaStyle.SECONDARY -> Triple(c.surfaceInset, c.textPrimary, c.borderStrong)
        }
    }
    val bg = if (enabled && hovered && style == CtaStyle.SECONDARY) {
        c.accentTeal.copy(alpha = 0.12f).compositeOver(baseBg)
    } else {
        baseBg
    }
    val border = if (enabled && hovered) c.accentTeal else baseBorder
    val labelLines = actionLabelMaxLines(LocalDensity.current.fontScale)
    Surface(
        modifier = modifier
            .defaultMinSize(minHeight = MIN_TOUCH_TARGET_DP)
            .clip(RoundedCornerShape(AlongTheme.dimens.cornerControl))
            .then(if (enabled) Modifier.alongPointerHover(interactionSource) else Modifier)
            .clickable(
                enabled = enabled,
                role = Role.Button,
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick,
            ),
        shape = RoundedCornerShape(AlongTheme.dimens.cornerControl),
        color = bg,
        border = BorderStroke(if (enabled && hovered) 1.5.dp else 1.dp, border),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 9.dp),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (leadingGlyph != null) {
                AlongGlyphIcon(glyph = leadingGlyph, tint = fg, size = 15.dp)
                Spacer(Modifier.width(6.dp))
            }
            Text(
                text = text,
                color = fg,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold),
                maxLines = labelLines,
                softWrap = labelLines > 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/** Decision 2564: a panel's tabs, as a segmented control; more than fit in a row scroll sideways. */
@Composable
fun AlongSegmentedTabs(
    tabs: List<String>,
    selectedIndex: Int,
    modifier: Modifier = Modifier,
    accentColor: Color = AlongTheme.colors.accentTeal,
    onSelect: (Int) -> Unit = {},
) {
    AlongSegmentedControl(
        labels = tabs,
        selectedIndex = selectedIndex,
        modifier = modifier,
        role = Role.Tab,
        scrolls = true,
        accentColor = accentColor,
        onSelect = onSelect,
    )
}

/** Visual coupled train consist diagram (cab + motor + passenger cars) for Dispatch/Fleet views. */
@Composable
fun AlongTrainConsistDiagram(
    carCount: Int,
    carKinds: List<String>,
    accentColor: Color,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(c.surfaceInset, RoundedCornerShape(12.dp))
            .border(1.dp, c.divider, RoundedCornerShape(12.dp))
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            for (i in 0 until carCount) {
                val isCab = i == 0 || i == carCount - 1
                val kind = carKinds.getOrElse(i) { if (isCab) "駕駛" else "客車" }
                val carShape = when {
                    i == 0 -> RoundedCornerShape(topStart = 10.dp, bottomStart = 4.dp, topEnd = 4.dp, bottomEnd = 4.dp)
                    i == carCount - 1 -> RoundedCornerShape(topStart = 4.dp, bottomStart = 4.dp, topEnd = 10.dp, bottomEnd = 4.dp)
                    else -> RoundedCornerShape(4.dp)
                }
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .height(30.dp)
                        .background(if (isCab) accentColor else c.surfaceChip, carShape)
                        .border(1.dp, if (isCab) accentColor else c.borderStrong, carShape),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    Text(
                        text = kind,
                        color = if (isCab) inkOn(accentColor) else c.textSecondary,
                        fontSize = 9.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                    )
                }
            }
        }
        // Stylized rail bed below cars
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(3.dp)
                .background(c.accentTeal.copy(alpha = 0.65f), RoundedCornerShape(2.dp)),
        )
    }
}
