package io.github.a91453.railwaygame.ui.mockups

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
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
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.AlongMetricTile
import io.github.a91453.railwaygame.ui.components.AlongSafeHudBox
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.AlongUnderlineTabs
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.TaiwanMap2DBackdrop
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.TransitLineColors

/**
 * Screen 2 Mockup: Line & Station Detail Sheet (side-panel on landscape/tablet,
 * half-height sheet on portrait phone) displaying stops, headway, punctuality & live arrivals.
 */
@Composable
fun LineStationDetailScreen(
    showStationInsteadOfLine: Boolean = false,
    simulatedSafePadding: PaddingValues = PaddingValues(0.dp),
) {
    val c = AlongTheme.colors

    Box(modifier = Modifier.fillMaxSize()) {
        TaiwanMap2DBackdrop()

        AlongSafeHudBox(simulatedSafePadding = simulatedSafePadding) {
            BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
                val isWideSideLayout = maxWidth >= 640.dp

        // Subtle top-left contextual pill showing live simulation remains active behind sheet
        AlongHudPill(
            modifier = Modifier
                .align(Alignment.TopStart)
                .padding(12.dp),
            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("第 3 日 · 16:40", color = c.textPrimary, style = AlongTheme.typography.hudClock)
                Box(Modifier.size(1.dp, 14.dp).background(c.divider))
                Text("NT$ 128.4M", color = c.statusGreen, style = AlongTheme.typography.chipLabel)
            }
        }

        if (isWideSideLayout) {
            // Side drawer leaving left 54% of the map visible for picking stops/stations
            Box(
                modifier = Modifier
                    .align(Alignment.CenterEnd)
                    .fillMaxHeight()
                    .width(410.dp)
                    .padding(12.dp),
            ) {
                AlongFloatingCard(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(14.dp),
                ) {
                    if (showStationInsteadOfLine) StationDetailContent(compact = true) else LineDetailContent(compact = true)
                }
            }
        } else {
            // Half-to-two-thirds bottom sheet over live map on portrait phones with clean nav-bar clearance
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .fillMaxHeight(0.68f)
                    .padding(start = 10.dp, end = 10.dp, top = 10.dp, bottom = 24.dp),
            ) {
                AlongFloatingCard(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                ) {
                    Column(modifier = Modifier.fillMaxSize()) {
                        // Drag handle indicator
                        Box(
                            modifier = Modifier
                                .align(Alignment.CenterHorizontally)
                                .width(38.dp)
                                .height(4.dp)
                                .background(c.borderStrong, RoundedCornerShape(2.dp)),
                        )
                        Spacer(Modifier.height(10.dp))
                        if (showStationInsteadOfLine) StationDetailContent(compact = false) else LineDetailContent(compact = false)
                    }
                }
            }
        }
            }
        }
    }
}

@Composable
private fun LineDetailContent(compact: Boolean) {
    val c = AlongTheme.colors
    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(if (compact) 8.dp else 10.dp),
    ) {
        // Header row
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Row(
                modifier = Modifier.weight(1f),
                horizontalArrangement = Arrangement.spacedBy(9.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                AlongLineBadge(code = "A", color = TransitLineColors.AirportPurple)
                Column {
                    Text(
                        text = "桃園機場捷運 · 直達系統",
                        color = c.textPrimary,
                        style = AlongTheme.typography.panelTitle,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = "A1 台北車站 ↔ A21 環北 · 複線電氣化",
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                    )
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                AlongStatusBadge(text = "準點 96.8%", tone = StatusTone.ON_TIME)
                AlongHudIconTile(glyph = AlongGlyph.Close, contentDescription = "關閉", circular = true, elevated = false, tileSize = 32.dp)
            }
        }

        AlongUnderlineTabs(
            tabs = listOf("停靠站點", "班距調度", "運行圖", "收支分析"),
            selectedIndex = 0,
            accentColor = c.accentTeal,
        )

        // Key metrics strip (4-up or 2x2 grid)
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            AlongMetricTile(label = "目前班距", value = "7 分", modifier = Modifier.weight(1f))
            AlongMetricTile(label = "線上列車", value = "8 列", modifier = Modifier.weight(1f))
            AlongMetricTile(
                label = "平均載客",
                value = "84%",
                valueColor = c.accentTeal,
                progress = 0.84f,
                modifier = Modifier.weight(1f),
            )
            AlongMetricTile(
                label = "今日損益",
                value = "+48.2萬",
                valueColor = c.statusGreen,
                modifier = Modifier.weight(1f),
            )
        }

        // Stop Spine List with continuous vertical route track
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .background(c.surfaceInset, RoundedCornerShape(12.dp))
                .border(1.dp, c.divider, RoundedCornerShape(12.dp))
                .padding(horizontal = 12.dp, vertical = 6.dp),
        ) {
            val stops = if (compact) DemoRailwayData.airportLineStops.take(4) else DemoRailwayData.airportLineStops
            stops.forEachIndexed { idx, stop ->
                val isFirst = idx == 0
                val isLast = idx == stops.lastIndex
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Canvas(
                        modifier = Modifier
                            .width(18.dp)
                            .fillMaxHeight(),
                    ) {
                        val cx = size.width / 2f
                        val cy = size.height / 2f
                        val lineColor = TransitLineColors.AirportPurple.copy(alpha = 0.85f)
                        val strokeW = 3.5.dp.toPx()
                        if (!isFirst) {
                            drawLine(lineColor, Offset(cx, 0f), Offset(cx, cy), strokeWidth = strokeW)
                        }
                        if (!isLast) {
                            drawLine(lineColor, Offset(cx, cy), Offset(cx, size.height), strokeWidth = strokeW)
                        }
                        drawCircle(
                            color = c.surfaceCard,
                            radius = if (stop.hasTrainHere) 8.dp.toPx() else 6.dp.toPx(),
                            center = Offset(cx, cy),
                        )
                        drawCircle(
                            color = if (stop.hasTrainHere) c.accentGoldCta else TransitLineColors.AirportPurple,
                            radius = if (stop.hasTrainHere) 6.dp.toPx() else 4.5.dp.toPx(),
                            center = Offset(cx, cy),
                        )
                    }

                    // Station name & transfer badges
                    Row(
                        modifier = Modifier.weight(1f),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = "${stop.code} ${stop.name}",
                            color = c.textPrimary,
                            style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        stop.transferCodes.take(2).forEach { (code, color) ->
                            AlongLineBadge(code = code, color = color, compact = true)
                        }
                    }

                    // Waiting & punctuality status
                    Column(horizontalAlignment = Alignment.End) {
                        Text(
                            text = stop.etaText,
                            color = if (stop.tone == StatusTone.WARNING) c.statusOrange else c.statusGreen,
                            style = AlongTheme.typography.chipLabel,
                        )
                        Text(
                            text = "${stop.waitingPassengers} 人候車",
                            color = c.textTertiary,
                            style = AlongTheme.typography.microLabel,
                        )
                    }
                }
            }
        }

        // Bottom CTA row
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            AlongActionButton(
                text = "調整班距 (7分)",
                style = CtaStyle.SECONDARY,
                leadingGlyph = AlongGlyph.Timetable,
                modifier = Modifier.weight(1f),
            )
            AlongActionButton(
                text = "增派列車上線",
                style = CtaStyle.GOLD,
                leadingGlyph = AlongGlyph.Train,
                modifier = Modifier.weight(1.15f),
            )
        }
    }
}

@Composable
private fun StationDetailContent(compact: Boolean) {
    val c = AlongTheme.colors
    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(if (compact) 8.dp else 10.dp),
    ) {
        // Header
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Row(
                modifier = Modifier.weight(1f),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(38.dp)
                        .background(c.badgeStationGold, RoundedCornerShape(10.dp))
                        .border(1.5.dp, c.badgeStationInk, RoundedCornerShape(10.dp)),
                    contentAlignment = Alignment.Center,
                ) {
                    AlongGlyphIcon(glyph = AlongGlyph.Station, tint = c.badgeStationInk, size = 20.dp)
                }
                Column {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(text = "A1 台北車站", color = c.textPrimary, style = AlongTheme.typography.panelTitle)
                        AlongLineBadge(code = "A", color = TransitLineColors.AirportPurple, compact = true)
                        AlongLineBadge(code = "BL", color = TransitLineColors.BannanBlue, compact = true)
                    }
                    Text(text = "特等轉乘樞紐 · 地下雙島四月台", color = c.textTertiary, style = AlongTheme.typography.microLabel)
                }
            }
            AlongHudIconTile(glyph = AlongGlyph.Close, contentDescription = "關閉", circular = true, elevated = false, tileSize = 32.dp)
        }

        AlongUnderlineTabs(
            tabs = listOf("即時到離站", "旅運需求", "月台擴建", "接駁巴士"),
            selectedIndex = 0,
            accentColor = c.accentTeal,
        )

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            AlongMetricTile(label = "日均旅次", value = "68,400", modifier = Modifier.weight(1f))
            AlongMetricTile(label = "月台佔用", value = "4 / 4 線", valueColor = c.statusOrange, modifier = Modifier.weight(1f))
            AlongMetricTile(label = "候車人數", value = "310 人", modifier = Modifier.weight(1f))
            AlongMetricTile(label = "滿意度", value = "94%", valueColor = c.statusGreen, modifier = Modifier.weight(1f))
        }

        Text(
            text = "即時列車進站看板 (PIDS)",
            color = c.textSecondary,
            style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
        )

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            DemoRailwayData.taipeiStationArrivals.forEach { item ->
                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(10.dp),
                    color = c.surfaceInset,
                    border = BorderStroke(1.dp, c.divider),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Row(
                            modifier = Modifier.weight(1f),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            AlongLineBadge(code = item.lineCode, color = item.lineColor, compact = true)
                            Column {
                                Text(text = item.trainName, color = c.textPrimary, style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp))
                                Text(text = item.destination, color = c.textTertiary, style = AlongTheme.typography.microLabel)
                            }
                        }
                        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(
                                    text = "${item.minutesAway} 分鐘",
                                    color = c.textPrimary,
                                    style = AlongTheme.typography.metricValue,
                                )
                                AlongStatusBadge(
                                    text = when (item.tone) {
                                        StatusTone.ON_TIME -> "準點"
                                        StatusTone.WARNING -> "擁擠"
                                        StatusTone.DELAY -> "+3分"
                                    },
                                    tone = item.tone,
                                )
                            }
                            Box(Modifier.width(74.dp)) {
                                AlongMeterBar(
                                    fraction = item.loadPercent / 100f,
                                    fillColor = if (item.loadPercent > 85) c.statusOrange else c.accentTeal,
                                    trackColor = c.surfaceChip,
                                    height = 4.dp,
                                )
                            }
                        }
                    }
                }
            }
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            AlongActionButton(
                text = "設接駁巴士",
                style = CtaStyle.SECONDARY,
                leadingGlyph = AlongGlyph.Bus,
                modifier = Modifier.weight(1f),
            )
            AlongActionButton(
                text = "擴建月台 $1,200萬",
                style = CtaStyle.GOLD,
                leadingGlyph = AlongGlyph.Build,
                modifier = Modifier.weight(1.25f),
            )
        }
    }
}

@Preview(name = "Line Detail Side Sheet Dark", widthDp = 900, heightDp = 460, showBackground = true)
@Composable
fun LineDetailLandscapeSideSheetPreview() {
    AlongTheme(darkTheme = true) {
        LineStationDetailScreen(showStationInsteadOfLine = false)
    }
}

@Preview(name = "Line Detail Bottom Sheet Dark", widthDp = 412, heightDp = 915, showBackground = true)
@Composable
fun LineDetailPortraitBottomSheetPreview() {
    AlongTheme(darkTheme = true) {
        LineStationDetailScreen(showStationInsteadOfLine = false)
    }
}

@Preview(name = "Station Detail Bottom Sheet Light", widthDp = 412, heightDp = 915, showBackground = true)
@Composable
fun StationDetailPortraitLightPreview() {
    AlongTheme(darkTheme = false) {
        LineStationDetailScreen(showStationInsteadOfLine = true)
    }
}
