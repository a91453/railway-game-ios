package io.github.a91453.railwaygame.ui.mockups

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongFloatingCard
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.AlongMetricTile
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.AlongUnderlineTabs
import io.github.a91453.railwaygame.ui.components.alongHudSafeInsets
import io.github.a91453.railwaygame.ui.components.alongSheetSafeInsets
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.TaiwanMap2DBackdrop
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.SlateCockpitDarkColors

/**
 * Screen 4A Mockup: Start / New Game / Map Corridor Selection Modal
 * (corridor card selection + RealWorldPicker / NewGameOptions).
 */
@Composable
fun StartMapSelectionModalScreen(
    selectedCorridorId: String = "tpe-tyn",
) {
    val c = AlongTheme.colors
    val selected = DemoRailwayData.corridorOptions.first { it.id == selectedCorridorId }

    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        val isWide = maxWidth >= 640.dp

        TaiwanMap2DBackdrop()
        // Dim scrim behind modal
        Box(modifier = Modifier.fillMaxSize().background(Color(0x99060C14)))

        AlongFloatingCard(
            modifier = Modifier
                .align(Alignment.Center)
                .alongHudSafeInsets()
                .padding(horizontal = if (isWide) 24.dp else 14.dp, vertical = if (isWide) 18.dp else 24.dp)
                .fillMaxSize(),
            contentPadding = PaddingValues(16.dp),
        ) {
            Column(
                modifier = Modifier.fillMaxSize(),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                // Modal Header
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                        Box(
                            modifier = Modifier
                                .size(36.dp)
                                .background(c.accentTeal, RoundedCornerShape(10.dp)),
                            contentAlignment = Alignment.Center,
                        ) {
                            AlongGlyphIcon(glyph = AlongGlyph.Train, tint = c.onAccentTeal, size = 20.dp)
                        }
                        Column {
                            Text("鐵道新局與台灣地圖選擇", color = c.textPrimary, style = AlongTheme.typography.panelTitle)
                            Text("選擇營運廊帶、地圖模式與開局難度", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        AlongActionButton(
                            text = "繼續第3日存檔",
                            style = CtaStyle.SECONDARY,
                            leadingGlyph = AlongGlyph.Play,
                        )
                        AlongHudIconTile(
                            glyph = AlongGlyph.Settings,
                            contentDescription = "設定",
                            circular = true,
                            elevated = false,
                            tileSize = 36.dp,
                        )
                    }
                }

                if (isWide) {
                    Row(
                        modifier = Modifier.weight(1f).fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        // Left: Corridor cards
                        Column(
                            modifier = Modifier.weight(1f).fillMaxHeight(),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Text("真實台灣鐵道廊帶", color = c.textSecondary, style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp))
                            DemoRailwayData.corridorOptions.forEach { option ->
                                CorridorOptionCard(
                                    option = option,
                                    selected = option.id == selectedCorridorId,
                                )
                            }
                        }

                        // Right: Selected map telemetry & new game rules
                        Box(modifier = Modifier.weight(1.1f).fillMaxHeight()) {
                            NewGameSummaryPane(selected = selected)
                        }
                    }
                } else {
                    Column(
                        modifier = Modifier.weight(1f).fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        DemoRailwayData.corridorOptions.take(2).forEach { option ->
                            CorridorOptionCard(
                                option = option,
                                selected = option.id == selectedCorridorId,
                            )
                        }
                        Box(modifier = Modifier.weight(1f)) {
                            NewGameSummaryPane(selected = selected)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CorridorOptionCard(
    option: DemoRailwayData.CorridorOption,
    selected: Boolean,
) {
    val c = AlongTheme.colors
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(12.dp),
        color = if (selected) c.surfaceChip else c.surfaceInset,
        border = BorderStroke(if (selected) 1.5.dp else 1.dp, if (selected) c.accentTeal else c.divider),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        text = option.title,
                        color = c.textPrimary,
                        style = AlongTheme.typography.cardTitle,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (option.isRecommended) {
                        AlongStatusBadge(text = option.badge, tone = StatusTone.ON_TIME)
                    }
                }
                Text(text = option.subtitle, color = c.textTertiary, style = AlongTheme.typography.microLabel)
            }
            Column(horizontalAlignment = Alignment.End) {
                Text(text = "${option.stationsCount} 站 · ${option.trackKm}", color = c.accentTeal, style = AlongTheme.typography.chipLabel)
                Text(text = option.terrainMode, color = c.textSecondary, style = AlongTheme.typography.microLabel)
            }
        }
    }
}

@Composable
private fun NewGameSummaryPane(selected: DemoRailwayData.CorridorOption) {
    val c = AlongTheme.colors
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(c.surfaceInset, RoundedCornerShape(14.dp))
            .border(1.dp, c.divider, RoundedCornerShape(14.dp))
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column {
                Text("已選地圖：${selected.title}", color = c.textPrimary, style = AlongTheme.typography.cardTitle)
                Text("預載桃園機場捷運・台北都會區真實路網", color = c.textTertiary, style = AlongTheme.typography.microLabel)
            }
            AlongGlyphIcon(glyph = AlongGlyph.MapPin, tint = c.accentTeal, size = 18.dp)
        }

        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            AlongMetricTile(label = "既有車站", value = "${selected.stationsCount} 站", modifier = Modifier.weight(1f))
            AlongMetricTile(label = "既有里程", value = selected.trackKm, modifier = Modifier.weight(1f))
            AlongMetricTile(label = "開局資金", value = "$1.5 億", valueColor = c.statusGreen, modifier = Modifier.weight(1f))
        }

        // Game Rules & Rendering options
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("規則與顯示模式", color = c.textSecondary, style = AlongTheme.typography.microLabel)
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf("標準經營" to true, "寫實虧損" to false, "無限沙盒" to false).forEach { (label, active) ->
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .background(if (active) c.accentTeal.copy(alpha = 0.2f) else c.surfaceCard, RoundedCornerShape(8.dp))
                            .border(1.dp, if (active) c.accentTeal else c.divider, RoundedCornerShape(8.dp))
                            .padding(vertical = 7.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(label, color = if (active) c.accentTeal else c.textSecondary, style = AlongTheme.typography.chipLabel)
                    }
                }
            }
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf("3D 實景 + 2D 地圖" to true, "純 2D 策略省電" to false).forEach { (label, active) ->
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .background(if (active) c.surfaceChip else c.surfaceCard, RoundedCornerShape(8.dp))
                            .border(1.dp, if (active) c.borderStrong else c.divider, RoundedCornerShape(8.dp))
                            .padding(vertical = 7.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(label, color = c.textPrimary, style = AlongTheme.typography.chipLabel)
                    }
                }
            }
        }

        Spacer(Modifier.weight(1f))

        AlongActionButton(
            text = "開始營運 ${selected.title}",
            style = CtaStyle.GOLD,
            leadingGlyph = AlongGlyph.Play,
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

enum class ThemeSelectionPreview { SYSTEM, LIGHT, DARK }

/**
 * Screen 4B Mockup: Display Style & Game Settings Modal
 * (gold CTA + Railway Teal underline tabs + player-friendly labels + snug sheet height).
 */
@Composable
fun SettingsAppearanceModalScreen(
    selectedThemeChoice: ThemeSelectionPreview = if (AlongTheme.colors.isDark) ThemeSelectionPreview.DARK else ThemeSelectionPreview.SYSTEM,
) {
    val c = AlongTheme.colors

    Box(modifier = Modifier.fillMaxSize()) {
        TaiwanMap2DBackdrop()
        Box(modifier = Modifier.fillMaxSize().background(Color(0x8C060C14)))

        AlongFloatingCard(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .alongSheetSafeInsets()
                .fillMaxWidth()
                .wrapContentHeight()
                .padding(start = 12.dp, end = 12.dp, top = 16.dp, bottom = 24.dp),
            contentPadding = PaddingValues(16.dp),
        ) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                        AlongHudIconTile(
                            glyph = AlongGlyph.Settings,
                            contentDescription = "設定",
                            circular = true,
                            elevated = false,
                            tileSize = 36.dp,
                        )
                        Column {
                            Text("顯示風格與遊戲設定", color = c.textPrimary, style = AlongTheme.typography.panelTitle)
                            Text("介面主題、3D 場景品質與鐵道視覺偏好", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                        }
                    }
                    AlongHudIconTile(
                        glyph = AlongGlyph.Close,
                        contentDescription = "關閉",
                        circular = true,
                        elevated = false,
                        tileSize = 34.dp,
                    )
                }

                AlongUnderlineTabs(
                    tabs = listOf("顯示與風格", "地圖畫面", "音效通知", "關於"),
                    selectedIndex = 0,
                    accentColor = c.accentTeal,
                )

                // Theme Style Selection Cards (3 options: 跟隨系統, 日光路線圖, 夜間行控)
                Text("介面配色主題", color = c.textSecondary, style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp))
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                    ThemeChoiceCard(
                        title = "跟隨系統",
                        subtitle = "日間粉彩 / 夜間調度",
                        swatchBg = Color(0xFFEEF1F6),
                        swatchSplitRight = Color(0xFF111F2C),
                        swatchAccent = Color(0xFF0D766A),
                        selected = selectedThemeChoice == ThemeSelectionPreview.SYSTEM,
                        modifier = Modifier.weight(1f),
                    )
                    ThemeChoiceCard(
                        title = "日光路線圖",
                        subtitle = "日間經典柔和淺色",
                        swatchBg = Color(0xFFEEF1F6),
                        swatchSplitRight = null,
                        swatchAccent = Color(0xFF0D766A),
                        selected = selectedThemeChoice == ThemeSelectionPreview.LIGHT,
                        modifier = Modifier.weight(1f),
                    )
                    ThemeChoiceCard(
                        title = "夜間行控",
                        subtitle = "深海藍調高對比",
                        swatchBg = Color(0xFF111F2C),
                        swatchSplitRight = null,
                        swatchAccent = SlateCockpitDarkColors.accentTeal,
                        selected = selectedThemeChoice == ThemeSelectionPreview.DARK,
                        modifier = Modifier.weight(1f),
                    )
                }

                // Visual & 3D preferences (player-friendly labels, E500 copy)
                Text("地圖與 3D 場景選項", color = c.textSecondary, style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp))
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(c.surfaceInset, RoundedCornerShape(12.dp))
                        .border(1.dp, c.divider, RoundedCornerShape(12.dp))
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    SettingsToggleRow(
                        title = "3D 實景渲染模式",
                        subtitle = "依裝置效能選擇流暢 3D 或省電 2D 平面",
                        pillValue = "標準 3D",
                        isOn = true,
                    )
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                    SettingsToggleRow(
                        title = "雙指放大自動切換 3D 實景",
                        subtitle = "接近台北車站 / 台北101 走廊時無縫進入",
                        pillValue = "開啟",
                        isOn = true,
                    )
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                    SettingsToggleRow(
                        title = "日夜交替與颱風天氣光影",
                        subtitle = "依遊戲時間呈現黃昏高架、雨勢與列車頭燈",
                        pillValue = "開啟",
                        isOn = true,
                    )
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                    SettingsToggleRow(
                        title = "列車塗裝與台灣色盤",
                        subtitle = "套用 E500 推拉式自強號與機捷標準色",
                        pillValue = "台灣標準色",
                        isOn = true,
                    )
                    Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                    SettingsToggleRow(
                        title = "進階效能與幀率顯示",
                        subtitle = "僅於測試時顯示畫面統計（日常遊玩隱藏）",
                        pillValue = "關閉",
                        isOn = false,
                    )
                }

                Spacer(Modifier.height(6.dp))

                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AlongActionButton(text = "回復預設值", style = CtaStyle.SECONDARY, modifier = Modifier.weight(0.9f))
                    AlongActionButton(text = "套用並返回地圖", style = CtaStyle.GOLD, leadingGlyph = AlongGlyph.Check, modifier = Modifier.weight(1.3f))
                }
            }
        }
    }
}

@Composable
private fun ThemeChoiceCard(
    title: String,
    subtitle: String,
    swatchBg: Color,
    swatchSplitRight: Color?,
    swatchAccent: Color,
    selected: Boolean,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    Surface(
        modifier = modifier,
        shape = RoundedCornerShape(12.dp),
        color = if (selected) c.surfaceChip else c.surfaceInset,
        border = BorderStroke(if (selected) 1.5.dp else 1.dp, if (selected) c.accentTeal else c.divider),
    ) {
        Column(
            modifier = Modifier.padding(9.dp),
            verticalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(width = 38.dp, height = 20.dp)
                        .clip(RoundedCornerShape(5.dp))
                        .background(swatchBg, RoundedCornerShape(5.dp))
                        .border(1.dp, c.borderStrong, RoundedCornerShape(5.dp)),
                    contentAlignment = Alignment.Center,
                ) {
                    if (swatchSplitRight != null) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.CenterEnd)
                                .fillMaxHeight()
                                .fillMaxWidth(0.5f)
                                .background(swatchSplitRight),
                        )
                    }
                    Box(Modifier.size(width = 18.dp, height = 5.dp).background(swatchAccent, RoundedCornerShape(3.dp)))
                }
                if (selected) {
                    Box(
                        modifier = Modifier
                            .size(16.dp)
                            .clip(CircleShape)
                            .background(c.accentTeal, CircleShape),
                        contentAlignment = Alignment.Center,
                    ) {
                        AlongGlyphIcon(glyph = AlongGlyph.Check, tint = c.onAccentTeal, size = 10.dp)
                    }
                }
            }
            Text(
                text = title,
                color = c.textPrimary,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel.copy(fontSize = 9.sp, lineHeight = 12.sp),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun SettingsToggleRow(
    title: String,
    subtitle: String,
    pillValue: String,
    isOn: Boolean,
) {
    val c = AlongTheme.colors
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f).padding(end = 10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, color = c.textPrimary, style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp))
            Text(subtitle, color = c.textTertiary, style = AlongTheme.typography.microLabel)
        }
        Box(
            modifier = Modifier
                .background(if (isOn) c.accentTeal.copy(alpha = 0.2f) else c.surfaceCard, RoundedCornerShape(8.dp))
                .border(1.dp, if (isOn) c.accentTeal else c.divider, RoundedCornerShape(8.dp))
                .padding(horizontal = 10.dp, vertical = 5.dp),
        ) {
            Text(
                text = pillValue,
                color = if (isOn) c.accentTeal else c.textTertiary,
                style = AlongTheme.typography.chipLabel,
            )
        }
    }
}

@Preview(name = "Map Select & Start Modal Dark", widthDp = 900, heightDp = 460, showBackground = true)
@Composable
fun MapSelectStartModalLandscapePreview() {
    AlongTheme(darkTheme = true) {
        StartMapSelectionModalScreen()
    }
}

@Preview(name = "Settings & Appearance Portrait Dark", widthDp = 412, heightDp = 915, showBackground = true)
@Composable
fun SettingsAppearanceModalPortraitPreview() {
    AlongTheme(darkTheme = true) {
        SettingsAppearanceModalScreen(selectedThemeChoice = ThemeSelectionPreview.DARK)
    }
}

@Preview(name = "Settings & Appearance Portrait Light", widthDp = 412, heightDp = 915, showBackground = true)
@Composable
fun SettingsAppearanceModalLightPreview() {
    AlongTheme(darkTheme = false) {
        SettingsAppearanceModalScreen(selectedThemeChoice = ThemeSelectionPreview.SYSTEM)
    }
}
