package io.github.a91453.railwaygame.ui.mockups

import androidx.compose.ui.graphics.Color
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.theme.TransitLineColors

/** Authentic Taiwan railway demo models for Compose @Preview design reviews. */
object DemoRailwayData {
    data class StopStatus(
        val code: String,
        val name: String,
        val transferCodes: List<Pair<String, Color>>,
        val waitingPassengers: Int,
        val etaText: String,
        val hasTrainHere: Boolean = false,
        val tone: StatusTone = StatusTone.ON_TIME,
    )

    data class ArrivalItem(
        val lineCode: String,
        val lineColor: Color,
        val trainName: String,
        val destination: String,
        val minutesAway: Int,
        val loadPercent: Int,
        val tone: StatusTone,
    )

    data class CorridorOption(
        val id: String,
        val title: String,
        val subtitle: String,
        val stationsCount: Int,
        val trackKm: String,
        val terrainMode: String,
        val badge: String,
        val isRecommended: Boolean = false,
    )

    val airportLineStops = listOf(
        StopStatus(
            code = "A1",
            name = "台北車站",
            transferCodes = listOf("BL" to TransitLineColors.BannanBlue, "R" to TransitLineColors.TamsuiRed, "TRA" to TransitLineColors.TraNavy),
            waitingPassengers = 186,
            etaText = "發車 16:42",
            hasTrainHere = false,
        ),
        StopStatus(
            code = "A3",
            name = "新北產業園區",
            transferCodes = listOf("Y" to Color(0xFFD4A600)),
            waitingPassengers = 64,
            etaText = "準點 +0分",
            hasTrainHere = true,
        ),
        StopStatus(
            code = "A8",
            name = "長庚醫院",
            transferCodes = emptyList(),
            waitingPassengers = 112,
            etaText = "2 分後進站",
            hasTrainHere = false,
        ),
        StopStatus(
            code = "A12",
            name = "機場第一航廈",
            transferCodes = emptyList(),
            waitingPassengers = 94,
            etaText = "直達停靠",
            hasTrainHere = false,
        ),
        StopStatus(
            code = "A13",
            name = "機場第二航廈",
            transferCodes = emptyList(),
            waitingPassengers = 78,
            etaText = "誤點 +1分",
            hasTrainHere = false,
            tone = StatusTone.WARNING,
        ),
        StopStatus(
            code = "A21",
            name = "環北站",
            transferCodes = emptyList(),
            waitingPassengers = 42,
            etaText = "終點折返",
            hasTrainHere = false,
        ),
    )

    val taipeiStationArrivals = listOf(
        ArrivalItem("A", TransitLineColors.AirportPurple, "1009 直達車", "往 機場第二航廈", 2, 82, StatusTone.ON_TIME),
        ArrivalItem("A", TransitLineColors.AirportPurple, "2015 普通車", "往 環北站", 5, 64, StatusTone.ON_TIME),
        ArrivalItem("BL", TransitLineColors.BannanBlue, "板南線 312", "往 南港展覽館", 1, 94, StatusTone.WARNING),
        ArrivalItem("TRA", TransitLineColors.TraNavy, "自強 138 次", "往 七堵（經松山）", 4, 76, StatusTone.DELAY),
    )

    val corridorOptions = listOf(
        CorridorOption(
            id = "tpe-tyn",
            title = "桃園機場・大台北廊帶",
            subtitle = "實景 3D 地形 · 含既有台鐵與北捷路段",
            stationsCount = 42,
            trackKm = "118.4 km",
            terrainMode = "3D 地形＋策略平面",
            badge = "推薦開局",
            isRecommended = true,
        ),
        CorridorOption(
            id = "taiwan-full",
            title = "全台灣環島鐵路網",
            subtitle = "台北・台中・高雄・花東跨區調度",
            stationsCount = 241,
            trackKm = "1,065 km",
            terrainMode = "高程地形實景",
            badge = "大型地圖",
        ),
        CorridorOption(
            id = "kaohsiung-port",
            title = "高雄港都・屏東幹線",
            subtitle = "輕軌・捷運・港口貨運雙網營運",
            stationsCount = 38,
            trackKm = "74.2 km",
            terrainMode = "平坦策略 2D",
            badge = "貨運挑戰",
        ),
    )
}
