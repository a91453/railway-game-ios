package io.github.a91453.railwaygame.ui.mockups

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.a91453.railwaygame.ui.components.AlongFloatingCard
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.AlongHudPill
import io.github.a91453.railwaygame.ui.components.AlongLineBadge
import io.github.a91453.railwaygame.ui.components.AlongSafeHudBox
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.AlongTrainProgressBar
import io.github.a91453.railwaygame.ui.components.SimulatedDeviceCutoutOverlay
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.Taipei3DSceneBackdrop
import io.github.a91453.railwaygame.ui.components.TaiwanMap2DBackdrop
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.TransitLineColors

/**
 * Screen 1 Mockup: Main Map HUD (2D/3D toggle, time/budget/punctuality status strip,
 * calm perimeter floating rail & dock, and floating train-follow mini-card).
 */
@Composable
fun MainMapHudScreen(
    is3DMode: Boolean = false,
    selectedSpeed: String = "10×",
    selectedCameraPreset: String = "台北101",
    showFollowCard: Boolean = true,
    showLayerStrip: Boolean = false,
    isBuildModeActive: Boolean = false,
    showDevTelemetry: Boolean = false,
    simulatedSafePadding: PaddingValues = PaddingValues(0.dp),
    showCutoutOverlay: Boolean = false,
) {
    val c = AlongTheme.colors

    Box(modifier = Modifier.fillMaxSize()) {
        if (is3DMode) {
            Taipei3DSceneBackdrop()
        } else {
            TaiwanMap2DBackdrop()
        }

        if (showCutoutOverlay) {
            SimulatedDeviceCutoutOverlay(safePadding = simulatedSafePadding)
        }

        AlongSafeHudBox(simulatedSafePadding = simulatedSafePadding) {
            BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
                val isCompactPortrait = maxWidth < 560.dp

        // Top HUD Perimeter
        if (isCompactPortrait) {
            Column(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        AlongHudIconTile(
                            glyph = AlongGlyph.Menu,
                            contentDescription = "選單",
                            hasBadgeDot = true,
                            tileSize = 38.dp,
                        )
                        CompactClockChip(timeText = "第 3 日 · 16:40", onTimeText = "96.4% 準點")
                    }
                    BudgetPill(cashText = "128.4M", deltaText = "+1.42M")
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    SpeedSelectorPill(selected = selectedSpeed)
                    ViewModeSegmentedPill(is3DMode = is3DMode)
                }
            }
        } else {
            Row(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.Top,
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        AlongHudIconTile(
                            glyph = AlongGlyph.Menu,
                            contentDescription = "選單",
                            hasBadgeDot = true,
                            tileSize = 40.dp,
                        )
                        StatusBarPill(selectedSpeed = selectedSpeed)
                    }
                    if (is3DMode) {
                        CameraPresetStrip(selected = selectedCameraPreset)
                    } else if (showLayerStrip) {
                        QuickLayerChipStrip()
                    }
                }

                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    BudgetPill(cashText = "128.4M", deltaText = "+1.42M")
                    ViewModeSegmentedPill(is3DMode = is3DMode)
                    if (is3DMode && showDevTelemetry) {
                        AlongHudPill(contentPadding = PaddingValues(horizontal = 10.dp, vertical = 7.dp)) {
                            Text(
                                text = "60 fps",
                                color = c.accentTeal,
                                style = AlongTheme.typography.chipLabel,
                            )
                        }
                    }
                }
            }
        }

        // Right-edge floating utility rail (subtle highlight ring when following a train)
        Column(
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .padding(end = 12.dp, top = if (isCompactPortrait) 36.dp else 0.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            AlongHudIconTile(
                glyph = AlongGlyph.Layers,
                contentDescription = "圖層",
                circular = true,
                isActive = showLayerStrip,
                tileSize = 36.dp,
            )
            AlongHudIconTile(
                glyph = AlongGlyph.Target,
                contentDescription = "追蹤中心",
                circular = true,
                isActive = showFollowCard,
                tileSize = 36.dp,
            )
            AlongHudIconTile(
                glyph = AlongGlyph.Bell,
                contentDescription = "調度通知",
                circular = true,
                badgeCount = 2,
                tileSize = 36.dp,
            )
            AlongHudIconTile(
                glyph = AlongGlyph.Eye,
                contentDescription = "隱藏介面",
                circular = true,
                tileSize = 36.dp,
            )
        }

        // Bottom Perimeter: Train Follow Mini-Card + Bottom Action Dock
        if (isCompactPortrait) {
            Column(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .padding(start = 12.dp, end = 12.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                if (showFollowCard) {
                    TrainFollowMiniCard(
                        modifier = Modifier.fillMaxWidth(),
                        is3DMode = is3DMode,
                    )
                }
                BottomNavigationDock(
                    modifier = Modifier.fillMaxWidth(),
                    compact = true,
                    isBuildModeActive = isBuildModeActive,
                )
            }
        } else {
            Row(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.Bottom,
            ) {
                if (showFollowCard) {
                    TrainFollowMiniCard(
                        modifier = Modifier.widthIn(min = 276.dp, max = 310.dp),
                        is3DMode = is3DMode,
                    )
                } else {
                    Spacer(Modifier.width(1.dp))
                }
                BottomNavigationDock(
                    compact = false,
                    isBuildModeActive = isBuildModeActive,
                )
            }
        }
            }
        }
    }
}

@Composable
private fun CompactClockChip(timeText: String, onTimeText: String) {
    val c = AlongTheme.colors
    AlongHudPill(contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp)) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(text = timeText, color = c.textPrimary, style = AlongTheme.typography.hudClock)
            Box(Modifier.size(1.dp, 14.dp).background(c.divider))
            Text(text = onTimeText, color = c.statusGreen, style = AlongTheme.typography.chipLabel)
        }
    }
}

@Composable
private fun StatusBarPill(selectedSpeed: String) {
    val c = AlongTheme.colors
    AlongHudPill(contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp)) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column {
                Text(text = "第 3 日 · 16:40:18", color = c.textPrimary, style = AlongTheme.typography.hudClock)
                Text(text = "線上 14 列 · 準點率 96.4%", color = c.statusGreen, style = AlongTheme.typography.microLabel)
            }
            Box(Modifier.size(1.dp, 24.dp).background(c.divider))
            SpeedChipsRow(selected = selectedSpeed)
        }
    }
}

@Composable
private fun SpeedSelectorPill(selected: String) {
    AlongHudPill(contentPadding = PaddingValues(horizontal = 6.dp, vertical = 4.dp)) {
        SpeedChipsRow(selected = selected)
    }
}

@Composable
private fun SpeedChipsRow(selected: String) {
    val c = AlongTheme.colors
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        for (option in listOf("暫停", "1×", "10×", "60×")) {
            val active = option == selected
            Box(
                modifier = Modifier
                    .background(if (active) c.accentTeal else c.surfaceInset, RoundedCornerShape(7.dp))
                    .border(1.dp, if (active) c.accentTeal else c.divider, RoundedCornerShape(7.dp))
                    .padding(horizontal = 8.dp, vertical = 5.dp),
            ) {
                Text(
                    text = option,
                    color = if (active) c.onAccentTeal else c.textSecondary,
                    style = AlongTheme.typography.chipLabel,
                )
            }
        }
    }
}

@Composable
private fun BudgetPill(cashText: String, deltaText: String) {
    val c = AlongTheme.colors
    AlongHudPill(contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp)) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(7.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier
                    .size(22.dp)
                    .background(c.statusGreenBg, CircleShape)
                    .border(1.dp, c.statusGreen, CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                Text(text = "$", color = c.statusGreen, fontSize = 11.sp, fontWeight = FontWeight.ExtraBold)
            }
            Column {
                Text(text = "NT$ $cashText", color = c.textPrimary, style = AlongTheme.typography.metricValue)
                Text(text = "今日淨利 $deltaText", color = c.statusGreen, style = AlongTheme.typography.microLabel)
            }
        }
    }
}

/** Neutral-teal segmented view switch that never competes with primary gold CTAs. */
@Composable
private fun ViewModeSegmentedPill(is3DMode: Boolean) {
    val c = AlongTheme.colors
    AlongHudPill(contentPadding = PaddingValues(3.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            listOf("2D" to !is3DMode, "3D" to is3DMode).forEach { (label, active) ->
                val bg = if (active) c.accentTeal.copy(alpha = 0.20f) else Color.Transparent
                val border = if (active) c.accentTeal else Color.Transparent
                Box(
                    modifier = Modifier
                        .background(bg, RoundedCornerShape(9.dp))
                        .border(1.dp, border, RoundedCornerShape(9.dp))
                        .padding(horizontal = 11.dp, vertical = 6.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = label,
                        color = if (active) c.accentTeal else c.textSecondary,
                        style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.ExtraBold),
                    )
                }
            }
        }
    }
}

@Composable
private fun QuickLayerChipStrip() {
    val c = AlongTheme.colors
    AlongHudPill(contentPadding = PaddingValues(horizontal = 8.dp, vertical = 5.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            listOf("站名" to true, "候車數" to true, "客流熱區" to false, "高程軌" to true).forEach { (name, on) ->
                Box(
                    modifier = Modifier
                        .background(if (on) c.accentTeal.copy(alpha = 0.18f) else c.surfaceInset, RoundedCornerShape(7.dp))
                        .border(1.dp, if (on) c.accentTeal else c.divider, RoundedCornerShape(7.dp))
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                ) {
                    Text(
                        text = name,
                        color = if (on) c.accentTeal else c.textTertiary,
                        style = AlongTheme.typography.chipLabel,
                    )
                }
            }
        }
    }
}

@Composable
private fun CameraPresetStrip(selected: String) {
    val c = AlongTheme.colors
    AlongHudPill(contentPadding = PaddingValues(horizontal = 8.dp, vertical = 5.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            AlongGlyphIcon(glyph = AlongGlyph.Camera3D, tint = c.accentTeal, size = 14.dp)
            listOf("台北車站", "台北101", "追隨列車").forEach { name ->
                val active = name == selected
                Box(
                    modifier = Modifier
                        .background(if (active) c.accentTeal.copy(alpha = 0.18f) else c.surfaceInset, RoundedCornerShape(7.dp))
                        .border(1.dp, if (active) c.accentTeal else c.divider, RoundedCornerShape(7.dp))
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                ) {
                    Text(
                        text = name,
                        color = if (active) c.accentTeal else c.textSecondary,
                        style = AlongTheme.typography.chipLabel,
                    )
                }
            }
        }
    }
}

/**
 * Floating Train Follow Mini-Card: blends compact cockpit telemetry card
 * with AlongTheLine FollowBar trip progress & speed telemetry.
 */
@Composable
private fun TrainFollowMiniCard(
    modifier: Modifier = Modifier,
    is3DMode: Boolean,
) {
    val c = AlongTheme.colors
    AlongFloatingCard(
        modifier = modifier,
        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    AlongLineBadge(code = "A", color = TransitLineColors.AirportPurple, compact = true)
                    Text(
                        text = "1007 次 直達車",
                        color = c.textPrimary,
                        style = AlongTheme.typography.cardTitle,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                AlongStatusBadge(text = "準點 +0分", tone = StatusTone.ON_TIME)
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(text = "A1 台北車站 → A13 機場二航", color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
                Text(text = "16:28 - 17:04", color = c.textTertiary, style = AlongTheme.typography.microLabel)
            }

            AlongTrainProgressBar(progress = 0.68f, lineColor = TransitLineColors.AirportPurple)

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Column {
                        Text(text = "時速", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                        Text(text = "98 km/h", color = c.textPrimary, style = AlongTheme.typography.chipLabel)
                    }
                    Column {
                        Text(text = "下一站", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                        Text(text = "A8 長庚醫院", color = c.textPrimary, style = AlongTheme.typography.chipLabel)
                    }
                    Column {
                        Text(text = "載客率", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                        Text(text = "82%", color = c.accentTeal, style = AlongTheme.typography.chipLabel)
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Surface(
                        shape = RoundedCornerShape(8.dp),
                        color = if (is3DMode) c.accentTeal else c.surfaceInset,
                        border = BorderStroke(1.dp, if (is3DMode) c.accentTeal else c.borderStrong),
                    ) {
                        Text(
                            text = if (is3DMode) "3D 跟車中" else "切換 3D",
                            color = if (is3DMode) c.onAccentTeal else c.textPrimary,
                            style = AlongTheme.typography.chipLabel,
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp),
                        )
                    }
                    Box(
                        modifier = Modifier
                            .size(28.dp)
                            .clip(CircleShape)
                            .background(c.surfaceInset, CircleShape)
                            .border(1.dp, c.divider, CircleShape)
                            .clickable {},
                        contentAlignment = Alignment.Center,
                    ) {
                        AlongGlyphIcon(glyph = AlongGlyph.Close, tint = c.textSecondary, size = 12.dp)
                    }
                }
            }
        }
    }
}

/** Floating bottom icon + label action dock (uniform calm tone in normal play). */
@Composable
private fun BottomNavigationDock(
    modifier: Modifier = Modifier,
    compact: Boolean,
    isBuildModeActive: Boolean,
) {
    val c = AlongTheme.colors
    val items = listOf(
        Triple(AlongGlyph.Lines, "路線", false),
        Triple(AlongGlyph.Timetable, "調度", true),
        Triple(AlongGlyph.Fleet, "車隊", false),
        Triple(AlongGlyph.Build, "建造", false),
        Triple(AlongGlyph.Station, "車站", false),
        Triple(AlongGlyph.Undo, "撤銷", false),
    )
    AlongFloatingCard(
        modifier = modifier,
        contentPadding = PaddingValues(horizontal = if (compact) 6.dp else 8.dp, vertical = 6.dp),
    ) {
        Row(
            modifier = if (compact) Modifier.fillMaxWidth() else Modifier,
            horizontalArrangement = if (compact) Arrangement.SpaceEvenly else Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            items.forEachIndexed { index, (glyph, label, hasDot) ->
                val isHighlightedBuild = isBuildModeActive && index == 3
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (isHighlightedBuild) c.accentGoldCta else c.surfaceInset, RoundedCornerShape(10.dp))
                        .border(1.dp, if (isHighlightedBuild) c.accentGoldCta else c.divider, RoundedCornerShape(10.dp))
                        .padding(horizontal = if (compact) 8.dp else 11.dp, vertical = 6.dp),
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        AlongGlyphIcon(
                            glyph = glyph,
                            tint = if (isHighlightedBuild) c.onAccentGoldCta else c.textPrimary,
                            size = 17.dp,
                        )
                        Text(
                            text = label,
                            color = if (isHighlightedBuild) c.onAccentGoldCta else c.textSecondary,
                            style = AlongTheme.typography.microLabel.copy(
                                fontWeight = if (isHighlightedBuild) FontWeight.Bold else FontWeight.SemiBold,
                            ),
                        )
                    }
                    if (hasDot) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.TopEnd)
                                .size(7.dp)
                                .background(c.statusRed, CircleShape),
                        )
                    }
                }
            }
        }
    }
}

@Preview(name = "HUD Dark Landscape", widthDp = 854, heightDp = 393, showBackground = true)
@Composable
fun MainHudLandscapeDarkPreview() {
    AlongTheme(darkTheme = true) {
        MainMapHudScreen(is3DMode = false, selectedSpeed = "10×", showLayerStrip = false)
    }
}

@Preview(name = "HUD Light Landscape", widthDp = 854, heightDp = 393, showBackground = true)
@Composable
fun MainHudLandscapeLightPreview() {
    AlongTheme(darkTheme = false) {
        MainMapHudScreen(is3DMode = false, selectedSpeed = "10×", showLayerStrip = false)
    }
}

@Preview(name = "HUD Dark Portrait", widthDp = 412, heightDp = 915, showBackground = true)
@Composable
fun MainHudPortraitDarkPreview() {
    AlongTheme(darkTheme = true) {
        MainMapHudScreen(is3DMode = false, selectedSpeed = "10×", showLayerStrip = false)
    }
}

@Preview(name = "HUD 3D Mode Dark Landscape", widthDp = 854, heightDp = 393, showBackground = true)
@Composable
fun MainHud3DModeDarkPreview() {
    AlongTheme(darkTheme = true) {
        MainMapHudScreen(is3DMode = true, selectedSpeed = "1×", selectedCameraPreset = "台北101", showDevTelemetry = false)
    }
}

@Preview(name = "HUD Cutout-Safe Landscape", widthDp = 854, heightDp = 393, showBackground = true)
@Composable
fun MainHudLandscapeCutoutSafePreview() {
    AlongTheme(darkTheme = true) {
        MainMapHudScreen(
            is3DMode = false,
            selectedSpeed = "10×",
            simulatedSafePadding = PaddingValues(start = 44.dp, top = 24.dp, end = 12.dp, bottom = 16.dp),
            showCutoutOverlay = true,
        )
    }
}

/**
 * Decision 892 & 1191 verification preview: 3D-First landscape HUD with a
 * right-edge camera cutout (landscape-right orientation), verifying that both
 * the trailing vertical tool rail and the trailing-side expanding panel stay
 * completely clear of the 44dp right punch-hole inset.
 */
@Preview(name = "HUD 3D-First Right-Cutout Trailing Rail", widthDp = 854, heightDp = 393, showBackground = true)
@Composable
fun MainHudLandscapeRightCutoutTrailingRailPreview() {
    val safePadding = PaddingValues(start = 12.dp, top = 24.dp, end = 44.dp, bottom = 16.dp)
    AlongTheme(darkTheme = true) {
        val c = AlongTheme.colors
        Box(modifier = Modifier.fillMaxSize()) {
            Taipei3DSceneBackdrop()
            SimulatedDeviceCutoutOverlay(
                safePadding = safePadding,
                leftPunchHole = false,
                rightPunchHole = true,
            )
            AlongSafeHudBox(simulatedSafePadding = safePadding) {
                // Top HUD: Menu + Clock/Speed on start, 3D Camera View Modes on end
                Row(
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .fillMaxWidth()
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        AlongHudIconTile(
                            glyph = AlongGlyph.Menu,
                            contentDescription = "選單",
                            tileSize = 38.dp,
                        )
                        StatusBarPill(selectedSpeed = "10×")
                    }
                    CameraPresetStrip3DFirst(selected = "台北101")
                }

                // Decision 892: Expanding panel + primary vertical tool rail on the SAME trailing edge
                Row(
                    modifier = Modifier
                        .align(Alignment.CenterEnd)
                        .padding(end = 10.dp, top = 56.dp, bottom = 10.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    AlongFloatingCard(
                        modifier = Modifier
                            .width(252.dp)
                            .wrapContentHeight()
                            .heightIn(max = 260.dp),
                        contentPadding = PaddingValues(11.dp),
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    text = "3D 視角與省電檔",
                                    color = c.textPrimary,
                                    style = AlongTheme.typography.cardTitle,
                                )
                                AlongStatusBadge(text = "標準 3D", tone = StatusTone.ON_TIME)
                            }
                            listOf(
                                Triple("俯瞰戰略", "高空俯瞰台北盆地", false),
                                Triple("台北車站", "台北車站與高架鐵道群", false),
                                Triple("台北101", "信義區天際線與台北101", true),
                                Triple("追蹤列車", "鎖定線上列車即時跟拍", false),
                            ).forEach { (title, sub, active) ->
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .background(
                                            if (active) c.accentTeal.copy(alpha = 0.16f) else c.surfaceInset,
                                            RoundedCornerShape(8.dp),
                                        )
                                        .border(
                                            if (active) 1.5.dp else 1.dp,
                                            if (active) c.accentTeal else c.divider,
                                            RoundedCornerShape(8.dp),
                                        )
                                        .padding(horizontal = 9.dp, vertical = 6.dp),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Column {
                                        Text(
                                            text = title,
                                            color = if (active) c.accentTeal else c.textPrimary,
                                            style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                                        )
                                        Text(
                                            text = sub,
                                            color = c.textTertiary,
                                            style = AlongTheme.typography.microLabel,
                                        )
                                    }
                                    if (active) {
                                        AlongGlyphIcon(glyph = AlongGlyph.Check, tint = c.accentTeal, size = 14.dp)
                                    }
                                }
                            }
                        }
                    }

                    Column(
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        AlongHudIconTile(
                            glyph = AlongGlyph.Camera3D,
                            contentDescription = "視角",
                            circular = true,
                            isActive = true,
                            tileSize = 36.dp,
                        )
                        AlongHudIconTile(
                            glyph = AlongGlyph.Train,
                            contentDescription = "列車",
                            circular = true,
                            tileSize = 36.dp,
                        )
                        AlongHudIconTile(
                            glyph = AlongGlyph.Target,
                            contentDescription = "追蹤",
                            circular = true,
                            isActive = true,
                            tileSize = 36.dp,
                        )
                        AlongHudIconTile(
                            glyph = AlongGlyph.Settings,
                            contentDescription = "設定",
                            circular = true,
                            tileSize = 36.dp,
                        )
                        AlongHudIconTile(
                            glyph = AlongGlyph.Eye,
                            contentDescription = "隱藏介面",
                            circular = true,
                            tileSize = 36.dp,
                        )
                    }
                }

                // Bottom-start: Selected train follow mini-card
                TrainFollowMiniCard(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .padding(start = 12.dp, bottom = 10.dp)
                        .widthIn(min = 256.dp, max = 286.dp),
                    is3DMode = true,
                )
            }
        }
    }
}

@Composable
private fun CameraPresetStrip3DFirst(selected: String) {
    val c = AlongTheme.colors
    AlongHudPill(contentPadding = PaddingValues(horizontal = 6.dp, vertical = 4.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            AlongGlyphIcon(glyph = AlongGlyph.Camera3D, tint = c.accentTeal, size = 14.dp)
            listOf("俯瞰戰略", "台北車站", "台北101", "追蹤列車").forEach { name ->
                val active = name == selected
                Box(
                    modifier = Modifier
                        .background(if (active) c.accentTeal.copy(alpha = 0.20f) else Color.Transparent, RoundedCornerShape(7.dp))
                        .border(1.dp, if (active) c.accentTeal else Color.Transparent, RoundedCornerShape(7.dp))
                        .padding(horizontal = 7.dp, vertical = 4.dp),
                ) {
                    Text(
                        text = name,
                        color = if (active) c.accentTeal else c.textSecondary,
                        style = AlongTheme.typography.chipLabel,
                    )
                }
            }
        }
    }
}
