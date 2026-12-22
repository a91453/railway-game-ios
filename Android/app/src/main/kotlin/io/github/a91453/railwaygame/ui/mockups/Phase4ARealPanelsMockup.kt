package io.github.a91453.railwaygame.ui.mockups

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.tooling.preview.Preview
import io.github.a91453.railwaygame.CameraPreset3D
import io.github.a91453.railwaygame.GameHudOverlay
import io.github.a91453.railwaygame.HudPanel
import io.github.a91453.railwaygame.LineDetail
import io.github.a91453.railwaygame.LineStopDetail
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.ServiceLevelKind
import io.github.a91453.railwaygame.Speed
import io.github.a91453.railwaygame.StationArrivalInfo
import io.github.a91453.railwaygame.StationDetail
import io.github.a91453.railwaygame.StationOperationKind
import io.github.a91453.railwaygame.StationPlace
import io.github.a91453.railwaygame.Stats3D
import io.github.a91453.railwaygame.ThemePreference
import io.github.a91453.railwaygame.ViewMode
import io.github.a91453.railwaygame.WorldEconomySummary
import io.github.a91453.railwaygame.WorldFrame
import io.github.a91453.railwaygame.ui.components.Taipei3DSceneBackdrop
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.MutableStateFlow

private object Phase4APreviewData {
    val stations = listOf(
        StationPlace("A1 台北車站", 121.514, 25.048, isDepot = false, sceneX = 0f, sceneY = 8f, sceneZ = 0f, index = 0),
        StationPlace("A2 三重", 121.484, 25.056, isDepot = false, sceneX = -2900f, sceneY = 12f, sceneZ = -800f, index = 1),
        StationPlace("A3 新北產業園區", 121.459, 25.061, isDepot = false, sceneX = -5200f, sceneY = 14f, sceneZ = -1300f, index = 2),
        StationPlace("A8 長庚醫院", 121.369, 25.060, isDepot = false, sceneX = -14100f, sceneY = 38f, sceneZ = -1200f, index = 3),
        StationPlace("A12 機場第一航廈", 121.238, 25.081, isDepot = false, sceneX = -26800f, sceneY = 18f, sceneZ = -3200f, index = 4),
        StationPlace("BL12 板橋", 121.463, 25.014, isDepot = false, sceneX = -4900f, sceneY = 6f, sceneZ = 3400f, index = 5),
        StationPlace("青埔機廠", 121.215, 25.012, isDepot = true, sceneX = -29100f, sceneY = 22f, sceneZ = 3600f, index = 6),
    )

    val economy = WorldEconomySummary(
        balanceCents = 78_934_178_100L,
        unlimitedFunds = false,
        managementMode = true,
        loanCents = 0L,
        todayRevenueCents = 48_250_000L,
        todayCostCents = 31_420_000L,
        yesterdayRevenueCents = 192_600_000L,
        yesterdayCostCents = 166_069_100L,
        ridersInTransit = 1482L,
        waitingTotal = 635L,
        todayFareTrips = 18_420L,
        yesterdayFareTrips = 64_180L,
        lineCount = 2,
        passengerStationCount = 22,
        depotCount = 2,
        trainCount = 32,
    )

    val lines = listOf(
        LineSummary(
            index = 0,
            id = 1L,
            name = "桃園機場捷運",
            code = "A",
            colorRgb = 0x8246AF,
            isRing = false,
            isFreight = false,
            isHighSpeed = false,
            hasRuns = true,
            isOpenNow = true,
            stopCount = 22,
            assignedTrains = 32,
            activeTrains = 25,
            lateTrains = 0,
            maxLatenessSeconds = 180L,
            headwayMinutes = 7L,
            currentRiders = 942L,
            waitingAlongLine = 418L,
            todayBoardings = 12_840L,
            todayRevenueCents = 31_500_000L,
            todayCostCents = 19_200_000L,
            yesterdayBoardings = 46_200L,
            yesterdayRevenueCents = 124_000_000L,
            yesterdayCostCents = 98_400_000L,
            recordedPunctualityPermille = 968L,
            runCount = 403,
            serviceLevel = ServiceLevelKind.PEAK,
        ),
        LineSummary(
            index = 1,
            id = 2L,
            name = "板南線",
            code = "BL",
            colorRgb = 0x0070BD,
            isRing = false,
            isFreight = false,
            isHighSpeed = false,
            hasRuns = false,
            isOpenNow = true,
            stopCount = 23,
            assignedTrains = 24,
            activeTrains = 20,
            lateTrains = 2,
            maxLatenessSeconds = 360L,
            headwayMinutes = 3L,
            currentRiders = 1540L,
            waitingAlongLine = 217L,
            todayBoardings = 22_900L,
            todayRevenueCents = 16_750_000L,
            todayCostCents = 12_220_000L,
            yesterdayBoardings = 58_100L,
            yesterdayRevenueCents = 68_600_000L,
            yesterdayCostCents = 54_100_000L,
            recordedPunctualityPermille = 935L,
            runCount = 0,
            serviceLevel = ServiceLevelKind.PEAK,
        ),
    )

    val lineDetail = LineDetail(
        summary = lines[0],
        stops = listOf(
            LineStopDetail(0, stationIndex = 0, waitingForLine = 142L, waitingTotal = 260L, trainsAtStop = 1, nextArrivalEtaSeconds = 0L, otherLineCount = 2),
            LineStopDetail(1, stationIndex = 1, waitingForLine = 48L, waitingTotal = 95L, trainsAtStop = 0, nextArrivalEtaSeconds = 110L, otherLineCount = 1),
            LineStopDetail(2, stationIndex = 2, waitingForLine = 64L, waitingTotal = 64L, trainsAtStop = 0, nextArrivalEtaSeconds = 240L, otherLineCount = 1),
            LineStopDetail(3, stationIndex = 3, waitingForLine = 92L, waitingTotal = 92L, trainsAtStop = 1, nextArrivalEtaSeconds = 0L, otherLineCount = 0),
            LineStopDetail(4, stationIndex = 4, waitingForLine = 72L, waitingTotal = 72L, trainsAtStop = 0, nextArrivalEtaSeconds = 390L, otherLineCount = 0),
        ),
    )

    val stationDetail = StationDetail(
        stationIndex = 0,
        stationId = 1L,
        name = "A1 台北車站",
        isDepot = false,
        isSignal = false,
        operationMode = StationOperationKind.NORMAL_FLOW,
        platformCount = 4,
        waitingCount = 260L,
        capacity = 8000L,
        expansionLevel = 2,
        commerceLevel = 3,
        transferPoints = 120L,
        todayBoarded = 8420L,
        todayAlighted = 7910L,
        todayTransferred = 3180L,
        yesterdayBoarded = 31_200L,
        yesterdayAlighted = 30_450L,
        servingLineIndices = listOf(0, 1),
        arrivals = listOf(
            StationArrivalInfo(trainId = 104L, lineIndex = 0, destStationIndex = 4, etaSeconds = 0L, latenessSeconds = 0L, loadPermille = 680L, cars = 4, isAtStation = true),
            StationArrivalInfo(trainId = 208L, lineIndex = 1, destStationIndex = 5, etaSeconds = 95L, latenessSeconds = 120L, loadPermille = 840L, cars = 6, isAtStation = false),
            StationArrivalInfo(trainId = 109L, lineIndex = 0, destStationIndex = 3, etaSeconds = 360L, latenessSeconds = 0L, loadPermille = 420L, cars = 4, isAtStation = false),
        ),
        sceneX = 0f,
        sceneY = 8f,
        sceneZ = 0f,
    )

    fun worldFrame(): WorldFrame {
        val count = 4
        val trains = DoubleArray(count * 5)
        val trains3d = FloatArray(count * 8)
        for (i in 0 until count) {
            trains[i * 5] = (101 + i).toDouble()
            trains[i * 5 + 4] = 1.0
            trains3d[i * 8] = (101 + i).toFloat()
            trains3d[i * 8 + 5] = 1f
            trains3d[i * 8 + 6] = 4f
            trains3d[i * 8 + 7] = 20f
        }
        return WorldFrame(
            seconds = 146400L,
            timeOfDaySeconds = 16.0 * 3600.0 + 40.0 * 60.0,
            lighting3d = FloatArray(32),
            tenthsPerTick = 10,
            trainCount = count,
            trains = trains,
            train3dCount = count,
            trains3d = trains3d,
            advanceNanos = 350_000L,
            readNanos = 25_000L,
        )
    }
}

@Composable
private fun Phase4APreviewHost(
    activePanel: HudPanel,
    darkTheme: Boolean,
    selectedLineIndex: Int? = 0,
    selectedStationIndex: Int? = 0,
) {
    val frameFlow = remember { MutableStateFlow<WorldFrame?>(Phase4APreviewData.worldFrame()) }
    val statsFlow = remember { MutableStateFlow<Stats3D?>(Stats3D("Vulkan", 60, 1.2f, 128_000)) }
    val economyFlow = remember { MutableStateFlow<WorldEconomySummary?>(Phase4APreviewData.economy) }
    val linesFlow = remember { MutableStateFlow(Phase4APreviewData.lines) }
    val lineDetailFlow = remember { MutableStateFlow<LineDetail?>(Phase4APreviewData.lineDetail) }
    val stationDetailFlow = remember { MutableStateFlow<StationDetail?>(Phase4APreviewData.stationDetail) }

    AlongTheme(darkTheme = darkTheme) {
        Box(modifier = Modifier.fillMaxSize()) {
            Taipei3DSceneBackdrop()
            GameHudOverlay(
                activeRegionId = "taiwan",
                frameFlow = frameFlow,
                stats3dFlow = statsFlow,
                speed = Speed.X10,
                mode = ViewMode.MAP_3D,
                preset = CameraPreset3D.TAIPEI,
                activePanel = activePanel,
                themePreference = if (darkTheme) ThemePreference.DARK else ThemePreference.LIGHT,
                lowPower3D = false,
                showDevTelemetry = false,
                hudHidden = false,
                isFollowingTrain = false,
                followedTrainId = null,
                stations = Phase4APreviewData.stations,
                economyFlow = economyFlow,
                linesFlow = linesFlow,
                lineDetailFlow = lineDetailFlow,
                stationDetailFlow = stationDetailFlow,
                selectedLineIndex = selectedLineIndex,
                selectedStationIndex = selectedStationIndex,
            )
        }
    }
}

@Preview(name = "Phase 4A · Tab 16:10 · Line Detail (Light)", widthDp = 1280, heightDp = 800, showBackground = true)
@Composable
private fun PreviewPhase4ATabletLineDetailLight() {
    Phase4APreviewHost(activePanel = HudPanel.LINES, darkTheme = false, selectedLineIndex = 0)
}

@Preview(name = "Phase 4A · Tab 16:10 · Station Detail (Dark)", widthDp = 1280, heightDp = 800, showBackground = true)
@Composable
private fun PreviewPhase4ATabletStationDetailDark() {
    Phase4APreviewHost(activePanel = HudPanel.STATIONS, darkTheme = true, selectedStationIndex = 0)
}

@Preview(name = "Phase 4A · Foldable · Finance Overview", widthDp = 880, heightDp = 760, showBackground = true)
@Composable
private fun PreviewPhase4AFoldableFinanceDark() {
    Phase4APreviewHost(activePanel = HudPanel.FINANCE, darkTheme = true)
}

@Preview(name = "Phase 4A · Z Flip Portrait · Lines Overview", widthDp = 393, heightDp = 854, showBackground = true)
@Composable
private fun PreviewPhase4APortraitLinesLight() {
    Phase4APreviewHost(activePanel = HudPanel.LINES, darkTheme = false, selectedLineIndex = null)
}

@Preview(name = "Phase 4A · Phone Landscape · Station PIDS", widthDp = 854, heightDp = 393, showBackground = true)
@Composable
private fun PreviewPhase4APhoneLandscapeStationDark() {
    Phase4APreviewHost(activePanel = HudPanel.STATIONS, darkTheme = true, selectedStationIndex = 0)
}

@Preview(name = "Phase 4A · Tab 16:10 · Station zh-TW (Dark)", locale = "zh-rTW", widthDp = 1280, heightDp = 800, showBackground = true)
@Composable
private fun PreviewPhase4ATabletStationDetailZhDark() {
    Phase4APreviewHost(activePanel = HudPanel.STATIONS, darkTheme = true, selectedStationIndex = 0)
}
