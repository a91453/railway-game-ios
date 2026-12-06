package io.github.a91453.railwaygame.ui.mockups

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongFloatingCard
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.AlongHudPill
import io.github.a91453.railwaygame.ui.components.AlongLineBadge
import io.github.a91453.railwaygame.ui.components.AlongMetricTile
import io.github.a91453.railwaygame.ui.components.AlongSafeHudBox
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.AlongTrainConsistDiagram
import io.github.a91453.railwaygame.ui.components.AlongUnderlineTabs
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.SimulatedDeviceCutoutOverlay
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.TaiwanMap2DBackdrop
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.TransitLineColors

/**
 * Screen 3A Mockup: Track & Station Construction Control Mode
 * (build rail, elevation/cost capsule, system/gauge options & confirm card).
 */
@Composable
fun BuildTrackControlScreen(
    simulatedSafePadding: PaddingValues = PaddingValues(0.dp),
    showCutoutOverlay: Boolean = false,
) {
    val c = AlongTheme.colors

    Box(modifier = Modifier.fillMaxSize()) {
        TaiwanMap2DBackdrop(highlightBuildSegment = true)

        if (showCutoutOverlay) {
            SimulatedDeviceCutoutOverlay(safePadding = simulatedSafePadding)
        }

        AlongSafeHudBox(simulatedSafePadding = simulatedSafePadding) {

        // Top HUD Perimeter: Left mode/budget pill + Right construction dimension capsule (zero overlap)
        Row(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            AlongHudPill(contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("建造 · 暫停", color = c.accentAmber, style = AlongTheme.typography.chipLabel)
                    Box(Modifier.size(1.dp, 14.dp).background(c.divider))
                    Text("NT$ 128.4M", color = c.statusGreen, style = AlongTheme.typography.chipLabel)
                }
            }

            // Construction Dimension & Elevation Capsule (MapConstructionHUD redesign)
            AlongHudPill(
                backgroundColor = c.surfaceCard,
                borderColor = c.accentTeal.copy(alpha = 0.65f),
                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
            ) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column {
                        Text("預覽長度", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                        Text("2.48 km", color = c.textPrimary, style = AlongTheme.typography.metricValue)
                    }
                    Box(Modifier.size(1.dp, 22.dp).background(c.divider))
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                        AlongGlyphIcon(glyph = AlongGlyph.Elevation, tint = c.accentTeal, size = 14.dp)
                        Column {
                            Text("終點高程", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                            Text("+12 m 高架橋", color = c.accentTeal, style = AlongTheme.typography.metricValue)
                        }
                    }
                    Box(Modifier.size(1.dp, 22.dp).background(c.divider))
                    Column {
                        Text("預估工程費", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                        Text("NT$ 4,850 萬", color = c.textPrimary, style = AlongTheme.typography.metricValue)
                    }
                    AlongStatusBadge(text = "銜接既有軌 ✓", tone = StatusTone.ON_TIME)
                }
            }
        }

        // Left Vertical Build Tool Rail
        AlongFloatingCard(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .padding(start = 12.dp, bottom = 12.dp),
            contentPadding = PaddingValues(5.dp),
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(5.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                val tools = listOf(
                    Triple(AlongGlyph.Build, "鋪軌", true),
                    Triple(AlongGlyph.Station, "設站", false),
                    Triple(AlongGlyph.Lines, "待避", false),
                    Triple(AlongGlyph.Fleet, "購車", false),
                    Triple(AlongGlyph.Bus, "接駁", false),
                )
                tools.forEach { (glyph, label, active) ->
                    Box(
                        modifier = Modifier
                            .width(50.dp)
                            .background(if (active) c.accentTeal else c.surfaceInset, RoundedCornerShape(9.dp))
                            .border(1.dp, if (active) c.accentTeal else c.divider, RoundedCornerShape(9.dp))
                            .padding(vertical = 5.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(1.dp),
                        ) {
                            AlongGlyphIcon(
                                glyph = glyph,
                                tint = if (active) c.onAccentTeal else c.textPrimary,
                                size = 15.dp,
                            )
                            Text(
                                text = label,
                                color = if (active) c.onAccentTeal else c.textSecondary,
                                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
                            )
                        }
                    }
                }
                Box(Modifier.width(34.dp).height(1.dp).background(c.divider))
                Box(
                    modifier = Modifier
                        .width(50.dp)
                        .background(c.accentGoldCta, RoundedCornerShape(9.dp))
                        .padding(vertical = 6.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "完成",
                        color = c.onAccentGoldCta,
                        style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.ExtraBold),
                    )
                }
            }
        }

        // Bottom-Left Undo/Redo Floating Pill
        AlongHudPill(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .padding(start = 82.dp, bottom = 12.dp),
            contentPadding = PaddingValues(horizontal = 8.dp, vertical = 5.dp),
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                    AlongGlyphIcon(glyph = AlongGlyph.Undo, tint = c.textPrimary, size = 14.dp)
                    Text("撤銷上一段", color = c.textPrimary, style = AlongTheme.typography.chipLabel)
                }
            }
        }

        // Right-Side Floating Build Options & Confirm Card
        AlongFloatingCard(
            modifier = Modifier
                .align(Alignment.BottomEnd)
                .padding(end = 12.dp, bottom = 12.dp)
                .widthIn(min = 310.dp, max = 336.dp),
            contentPadding = PaddingValues(13.dp),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column {
                        Text("鋪設新軌道 · A8 → A9 林口延伸", color = c.textPrimary, style = AlongTheme.typography.cardTitle)
                        Text("起點連接 A8 長庚醫院高架月台", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                    }
                    AlongHudIconTile(glyph = AlongGlyph.Close, contentDescription = "關閉", circular = true, elevated = false, tileSize = 30.dp)
                }

                // System / Gauge selector chips
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("捷運標準軌" to true, "台鐵窄軌" to false, "高鐵專線" to false).forEach { (title, active) ->
                        Box(
                            modifier = Modifier
                                .background(if (active) c.accentTeal.copy(alpha = 0.2f) else c.surfaceInset, RoundedCornerShape(8.dp))
                                .border(1.dp, if (active) c.accentTeal else c.divider, RoundedCornerShape(8.dp))
                                .padding(horizontal = 9.dp, vertical = 6.dp),
                        ) {
                            Text(
                                text = title,
                                color = if (active) c.accentTeal else c.textSecondary,
                                style = AlongTheme.typography.chipLabel,
                            )
                        }
                    }
                }

                // Toggles row
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("複線施工 ON" to true, "自動橋隧 ON" to true, "曲線 R650m" to false).forEach { (title, active) ->
                        Box(
                            modifier = Modifier
                                .background(if (active) c.surfaceChip else c.surfaceInset, RoundedCornerShape(8.dp))
                                .border(1.dp, if (active) c.borderStrong else c.divider, RoundedCornerShape(8.dp))
                                .padding(horizontal = 8.dp, vertical = 5.dp),
                        ) {
                            Text(text = title, color = c.textPrimary, style = AlongTheme.typography.microLabel)
                        }
                    }
                }

                // Cost breakdown 2-up
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AlongMetricTile(label = "軌道與道碴", value = "NT$ 3,600 萬", modifier = Modifier.weight(1f))
                    AlongMetricTile(label = "高架橋墩結構", value = "NT$ 1,250 萬", modifier = Modifier.weight(1f))
                }

                // Confirm CTA footer
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AlongActionButton(text = "取消草稿", style = CtaStyle.SECONDARY, modifier = Modifier.weight(0.75f))
                    AlongActionButton(
                        text = "確認鋪設 $4,850萬",
                        style = CtaStyle.GOLD,
                        leadingGlyph = AlongGlyph.Check,
                        modifier = Modifier.weight(1.35f),
                    )
                }
            }
        }
        }
    }
}

/**
 * Screen 3B Mockup: Fleet Purchase, Consist Builder & Dispatch Control Panel
 * (consist schematic + AlongTheLine TrainControls).
 */
@Composable
fun DispatchConsistControlScreen(
    simulatedSafePadding: PaddingValues = PaddingValues(0.dp),
) {
    val c = AlongTheme.colors

    Box(modifier = Modifier.fillMaxSize()) {
        TaiwanMap2DBackdrop()

        AlongSafeHudBox(simulatedSafePadding = simulatedSafePadding) {

        // Top HUD bar keeping balance visible
        Row(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 14.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            AlongHudPill(contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp)) {
                Text("調度與購車中心", color = c.textPrimary, style = AlongTheme.typography.cardTitle)
            }
            AlongHudPill(contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp)) {
                Text("可用 NT$ 128.4M", color = c.statusGreen, style = AlongTheme.typography.metricValue)
            }
        }

        // Snug Bottom Sheet for Portrait ergonomics with clean bottom safe-area clearance
        Box(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .fillMaxWidth()
                .wrapContentHeight()
                .padding(start = 10.dp, end = 10.dp, top = 10.dp, bottom = 24.dp),
        ) {
            AlongFloatingCard(
                modifier = Modifier.fillMaxWidth().wrapContentHeight(),
                contentPadding = PaddingValues(14.dp),
            ) {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    // Drag handle indicator
                    Box(
                        modifier = Modifier
                            .align(Alignment.CenterHorizontally)
                            .width(38.dp)
                            .height(4.dp)
                            .background(c.borderStrong, RoundedCornerShape(2.dp)),
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column {
                            Text("採購新列車與編組調度", color = c.textPrimary, style = AlongTheme.typography.panelTitle)
                            Text("選擇車型、車廂編組節數與派發路線", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                        }
                        AlongHudIconTile(glyph = AlongGlyph.Close, contentDescription = "關閉", circular = true, elevated = false, tileSize = 32.dp)
                    }

                    AlongUnderlineTabs(
                        tabs = listOf("新購派車", "現役調度 (14)", "機廠整備"),
                        selectedIndex = 0,
                        accentColor = c.accentTeal,
                    )

                    // Rolling stock model pills
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        listOf("機捷 2000 直達" to true, "EMU900 通勤" to false, "TEMU 普悠瑪" to false).forEach { (model, active) ->
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .background(if (active) c.accentTeal else c.surfaceInset, RoundedCornerShape(9.dp))
                                    .border(1.dp, if (active) c.accentTeal else c.divider, RoundedCornerShape(9.dp))
                                    .padding(vertical = 8.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = model,
                                    color = if (active) c.onAccentTeal else c.textPrimary,
                                    style = AlongTheme.typography.chipLabel,
                                    maxLines = 1,
                                )
                            }
                        }
                    }

                    // Visual consist schematic + car length stepper
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("車廂編組預覽（直達＋預辦登機行李車）", color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            Box(
                                modifier = Modifier
                                    .size(26.dp)
                                    .background(c.surfaceInset, CircleShape)
                                    .border(1.dp, c.borderStrong, CircleShape),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text("−", color = c.textPrimary, fontWeight = FontWeight.Bold)
                            }
                            Text("6 節", color = c.accentTeal, style = AlongTheme.typography.metricValue)
                            Box(
                                modifier = Modifier
                                    .size(26.dp)
                                    .background(c.surfaceInset, CircleShape)
                                    .border(1.dp, c.borderStrong, CircleShape),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text("+", color = c.textPrimary, fontWeight = FontWeight.Bold)
                            }
                        }
                    }

                    AlongTrainConsistDiagram(
                        carCount = 6,
                        carKinds = listOf("駕駛", "動力", "行李", "動力", "客車", "駕駛"),
                        accentColor = TransitLineColors.AirportPurple,
                    )

                    // Performance & Economics 2x2 Grid
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        AlongMetricTile(label = "編組運能", value = "744 旅客", modifier = Modifier.weight(1f))
                        AlongMetricTile(label = "設計極速", value = "110 km/h", modifier = Modifier.weight(1f))
                    }
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        AlongMetricTile(label = "購車總價", value = "NT$ 3,600 萬", valueColor = c.textPrimary, modifier = Modifier.weight(1f))
                        AlongMetricTile(label = "預估日營收", value = "+NT$ 14.5 萬", valueColor = c.statusGreen, modifier = Modifier.weight(1f))
                    }

                    // Dispatch Assignment Box
                    Surface(
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(12.dp),
                        color = c.surfaceInset,
                        border = BorderStroke(1.dp, c.divider),
                    ) {
                        Column(
                            modifier = Modifier.padding(10.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text("配屬營運路線", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                    AlongLineBadge(code = "A", color = TransitLineColors.AirportPurple, compact = true)
                                    Text("桃園機場捷運（直達班次）", color = c.textPrimary, style = AlongTheme.typography.chipLabel)
                                }
                            }
                            Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text("投入發車站 / 月台", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                                Text("A1 台北車站 · 第 2 月台（下行往機場）", color = c.accentTeal, style = AlongTheme.typography.chipLabel)
                            }
                            Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text("自動發車班距目標", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                                Text("每 6 分鐘一班（自動均衡排班）", color = c.textPrimary, style = AlongTheme.typography.chipLabel)
                            }
                        }
                    }

                    Spacer(Modifier.height(6.dp))

                    AlongActionButton(
                        text = "購車並立即派車上線 · NT$ 3,600 萬",
                        style = CtaStyle.GOLD,
                        leadingGlyph = AlongGlyph.Train,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
        }
    }
}

@Preview(name = "Build Track Mode Dark Landscape", widthDp = 854, heightDp = 393, showBackground = true)
@Composable
fun BuildTrackModeLandscapePreview() {
    AlongTheme(darkTheme = true) {
        BuildTrackControlScreen()
    }
}

@Preview(name = "Build Track Cutout-Safe Landscape", widthDp = 854, heightDp = 393, showBackground = true)
@Composable
fun BuildTrackLandscapeCutoutSafePreview() {
    AlongTheme(darkTheme = true) {
        BuildTrackControlScreen(
            simulatedSafePadding = PaddingValues(start = 44.dp, top = 24.dp, end = 12.dp, bottom = 16.dp),
            showCutoutOverlay = true,
        )
    }
}

@Preview(name = "Dispatch Consist Portrait Dark", widthDp = 412, heightDp = 915, showBackground = true)
@Composable
fun DispatchConsistPortraitPreview() {
    AlongTheme(darkTheme = true) {
        DispatchConsistControlScreen()
    }
}
