package io.github.a91453.railwaygame.ui.mockups

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.tooling.preview.Preview
import io.github.a91453.railwaygame.BuyableLineSummary
import io.github.a91453.railwaygame.CameraPreset3D
import io.github.a91453.railwaygame.FeedbackKind
import io.github.a91453.railwaygame.FeedbackTone
import io.github.a91453.railwaygame.GameHudOverlay
import io.github.a91453.railwaygame.HudPanel
import io.github.a91453.railwaygame.InteractiveActionFeedback
import io.github.a91453.railwaygame.LineDetail
import io.github.a91453.railwaygame.LineDispatchState
import io.github.a91453.railwaygame.LineStopDetail
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.RenderTier3D
import io.github.a91453.railwaygame.SaveSlotSummary
import io.github.a91453.railwaygame.ServiceLevelKind
import io.github.a91453.railwaygame.Speed
import io.github.a91453.railwaygame.StationPlace
import io.github.a91453.railwaygame.Stats3D
import io.github.a91453.railwaygame.ThemePreference
import io.github.a91453.railwaygame.ViewMode
import io.github.a91453.railwaygame.WorldEconomySummary
import io.github.a91453.railwaygame.WorldFrame
import io.github.a91453.railwaygame.ui.components.Taipei3DSceneBackdrop
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.MutableStateFlow

private object Phase4BPreviewData {
    val stations = listOf(
        StationPlace("BL12 板橋", 121.463, 25.014, isDepot = false, sceneX = -4900f, sceneY = 6f, sceneZ = 3400f, index = 0),
        StationPlace("BL11 西門", 121.508, 25.042, isDepot = false, sceneX = -600f, sceneY = 6f, sceneZ = 600f, index = 1),
        StationPlace("BL12 台北車站", 121.517, 25.046, isDepot = false, sceneX = 0f, sceneY = 6f, sceneZ = 0f, index = 2),
        StationPlace("BL15 忠孝復興", 121.544, 25.042, isDepot = false, sceneX = 2700f, sceneY = 6f, sceneZ = 500f, index = 3),
        StationPlace("BL18 市政府", 121.566, 25.041, isDepot = false, sceneX = 4900f, sceneY = 6f, sceneZ = 600f, index = 4),
        StationPlace("BL23 南港展覽館", 121.617, 25.055, isDepot = false, sceneX = 9900f, sceneY = 6f, sceneZ = -900f, index = 5),
    )

    val economy = WorldEconomySummary(
        balanceCents = 14_820_000_000L, // NT$ 148.2M
        unlimitedFunds = false,
        managementMode = true,
        loanCents = 0L,
        todayRevenueCents = 48_250_000L,
        todayCostCents = 31_420_000L,
        yesterdayRevenueCents = 192_600_000L,
        yesterdayCostCents = 166_069_100L,
        ridersInTransit = 1840L,
        waitingTotal = 512L,
        todayFareTrips = 24_610L,
        yesterdayFareTrips = 72_400L,
        lineCount = 2,
        passengerStationCount = 34,
        depotCount = 2,
        trainCount = 38,
    )

    val buyableLines = listOf(
        BuyableLineSummary(
            key = "tymc:A",
            code = "A",
            defaultName = "桃園機場捷運",
            colorRgb = 0x8246AF,
            stationCount = 13,
            trackLengthMetres = 51_000L,
            costCents = 15_400_000_000L,
            isOwned = true,
            isAffordable = false,
            isElevated = true,
            isLightRail = false,
            isUnderground = false,
            initialTrains = 4,
            carsPerTrain = 4,
            defaultHeadwayMinutes = 10,
        ),
        BuyableLineSummary(
            key = "trtc:BL",
            code = "BL",
            defaultName = "台北捷運 板南線",
            colorRgb = 0x0070BD,
            stationCount = 11,
            trackLengthMetres = 26_100L,
            costCents = 8_160_000_000L,
            isOwned = false,
            isAffordable = true,
            isElevated = false,
            isLightRail = false,
            isUnderground = true,
            initialTrains = 4,
            carsPerTrain = 6,
            defaultHeadwayMinutes = 4,
        ),
        BuyableLineSummary(
            key = "ntalrt:K",
            code = "K",
            defaultName = "安坑輕軌",
            colorRgb = 0xC8963E,
            stationCount = 6,
            trackLengthMetres = 7_500L,
            costCents = 1_409_520_000L,
            isOwned = false,
            isAffordable = true,
            isElevated = true,
            isLightRail = true,
            isUnderground = false,
            initialTrains = 2,
            carsPerTrain = 2,
            defaultHeadwayMinutes = 8,
        ),
        BuyableLineSummary(
            key = "trtc:R",
            code = "R",
            defaultName = "台北捷運 淡水信義線",
            colorRgb = 0xE3002C,
            stationCount = 12,
            trackLengthMetres = 31_400L,
            costCents = 16_200_000_000L,
            isOwned = false,
            isAffordable = false,
            isElevated = true,
            isLightRail = false,
            isUnderground = true,
            initialTrains = 4,
            carsPerTrain = 6,
            defaultHeadwayMinutes = 5,
        ),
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
            maxLatenessSeconds = 120L,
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
            name = "台北捷運 板南線",
            code = "BL",
            colorRgb = 0x0070BD,
            isRing = false,
            isFreight = false,
            isHighSpeed = false,
            hasRuns = false,
            isOpenNow = true,
            stopCount = 11,
            assignedTrains = 6,
            activeTrains = 6,
            lateTrains = 0,
            maxLatenessSeconds = 60L,
            headwayMinutes = 4L,
            currentRiders = 1120L,
            waitingAlongLine = 195L,
            todayBoardings = 18_400L,
            todayRevenueCents = 16_750_000L,
            todayCostCents = 12_220_000L,
            yesterdayBoardings = 52_100L,
            yesterdayRevenueCents = 68_600_000L,
            yesterdayCostCents = 54_100_000L,
            recordedPunctualityPermille = 982L,
            runCount = 0,
            serviceLevel = ServiceLevelKind.PEAK,
        ),
    )

    val bannanDetail = LineDetail(
        summary = lines[1],
        stops = listOf(
            LineStopDetail(0, stationIndex = 0, waitingForLine = 64L, waitingTotal = 120L, trainsAtStop = 1, nextArrivalEtaSeconds = 0L, otherLineCount = 1),
            LineStopDetail(1, stationIndex = 1, waitingForLine = 42L, waitingTotal = 90L, trainsAtStop = 0, nextArrivalEtaSeconds = 115L, otherLineCount = 1),
            LineStopDetail(2, stationIndex = 2, waitingForLine = 88L, waitingTotal = 210L, trainsAtStop = 0, nextArrivalEtaSeconds = 210L, otherLineCount = 2),
            LineStopDetail(3, stationIndex = 3, waitingForLine = 54L, waitingTotal = 94L, trainsAtStop = 1, nextArrivalEtaSeconds = 0L, otherLineCount = 1),
            LineStopDetail(4, stationIndex = 4, waitingForLine = 39L, waitingTotal = 55L, trainsAtStop = 0, nextArrivalEtaSeconds = 160L, otherLineCount = 0),
        ),
    )

    val bannanDispatch = LineDispatchState(
        lineIndex = 1,
        isOperating = true,
        canAdjustHeadway = true,
        targetHeadwayMinutes = 4,
        minHeadwayMinutes = 2,
        maxHeadwayMinutes = 60,
        addTrainCostCents = 240_000_000L, // NT$ 2.4M
        canAffordAddTrain = true,
        assignedTrainCount = 6,
    )

    val saveSlots = listOf(
        SaveSlotSummary(
            id = "autosave",
            name = "Autosave",
            isAutosave = true,
            savedAtEpochMillis = 1_765_242_000_000L,
            dayNumber = 4,
            balanceCents = 14_820_000_000L,
            lineCount = 3,
            stationCount = 41,
            trainCount = 42,
            fileSizeBytes = 1_128_000L,
        ),
        SaveSlotSummary(
            id = "slot_1765240000000",
            name = "Taipei Day 3",
            isAutosave = false,
            savedAtEpochMillis = 1_765_235_400_000L,
            dayNumber = 3,
            balanceCents = 22_950_000_000L,
            lineCount = 2,
            stationCount = 34,
            trainCount = 38,
            fileSizeBytes = 980_400L,
        ),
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
            trains3d[i * 8 + 6] = 6f
            trains3d[i * 8 + 7] = 20f
        }
        return WorldFrame(
            seconds = 285_600L,
            timeOfDaySeconds = 7.0 * 3600.0 + 20.0 * 60.0,
            lighting3d = FloatArray(32),
            tenthsPerTick = 10,
            trainCount = count,
            trains = trains,
            train3dCount = count,
            trains3d = trains3d,
            advanceNanos = 320_000L,
            readNanos = 22_000L,
        )
    }
}

@Composable
private fun Phase4BPreviewHost(
    activePanel: HudPanel,
    darkTheme: Boolean,
    selectedLineIndex: Int? = null,
    settingsInitialTab: Int = 0,
    renderTier: RenderTier3D = RenderTier3D.AUTO,
    feedback: InteractiveActionFeedback? = null,
) {
    val frameFlow = remember { MutableStateFlow<WorldFrame?>(Phase4BPreviewData.worldFrame()) }
    val statsFlow = remember { MutableStateFlow<Stats3D?>(Stats3D("Vulkan", 60, 1.4f, 134_000)) }
    val economyFlow = remember { MutableStateFlow<WorldEconomySummary?>(Phase4BPreviewData.economy) }
    val linesFlow = remember { MutableStateFlow(Phase4BPreviewData.lines) }
    val lineDetailFlow = remember { MutableStateFlow<LineDetail?>(Phase4BPreviewData.bannanDetail) }
    val lineDispatchFlow = remember { MutableStateFlow<LineDispatchState?>(Phase4BPreviewData.bannanDispatch) }
    val buyableLinesFlow = remember { MutableStateFlow(Phase4BPreviewData.buyableLines) }
    val saveSlotsFlow = remember { MutableStateFlow(Phase4BPreviewData.saveSlots) }
    val feedbackFlow = remember { MutableStateFlow(feedback) }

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
                lowPower3D = renderTier == RenderTier3D.LOW_POWER,
                renderTier = renderTier,
                showDevTelemetry = false,
                hudHidden = false,
                isFollowingTrain = false,
                followedTrainId = null,
                stations = Phase4BPreviewData.stations,
                economyFlow = economyFlow,
                linesFlow = linesFlow,
                lineDetailFlow = lineDetailFlow,
                lineDispatchFlow = lineDispatchFlow,
                buyableLinesFlow = buyableLinesFlow,
                saveSlotsFlow = saveSlotsFlow,
                actionFeedbackFlow = feedbackFlow,
                selectedLineIndex = selectedLineIndex,
                settingsInitialTab = settingsInitialTab,
            )
        }
    }
}

@Preview(name = "Phase 4B · Tab 16:10 · Build Network (Light)", widthDp = 1280, heightDp = 800, showBackground = true)
@Composable
private fun PreviewPhase4BTabletBuildLight() {
    Phase4BPreviewHost(
        activePanel = HudPanel.BUILD,
        darkTheme = false,
        feedback = InteractiveActionFeedback(
            kind = FeedbackKind.LINE_BUILT,
            tone = FeedbackTone.SUCCESS,
            subject = "Ankeng Light Rail",
            amountCents = 1_409_520_000L,
            nonce = 1L,
        ),
    )
}

@Preview(name = "Phase 4B · Tab 16:10 · Build Network zh-TW (Dark)", locale = "zh-rTW", widthDp = 1280, heightDp = 800, showBackground = true)
@Composable
private fun PreviewPhase4BTabletBuildZhDark() {
    Phase4BPreviewHost(
        activePanel = HudPanel.BUILD,
        darkTheme = true,
    )
}

@Preview(name = "Phase 4B · Tab 16:10 · Line Dispatch Controls (Dark)", widthDp = 1280, heightDp = 800, showBackground = true)
@Composable
private fun PreviewPhase4BTabletLineDispatchDark() {
    Phase4BPreviewHost(
        activePanel = HudPanel.LINES,
        darkTheme = true,
        selectedLineIndex = 1,
        feedback = InteractiveActionFeedback(
            kind = FeedbackKind.DISPATCH_HEADWAY_UPDATED,
            tone = FeedbackTone.SUCCESS,
            subject = "Bannan Line",
            numericValue = 4,
            nonce = 2L,
        ),
    )
}

@Preview(name = "Phase 4B · Foldable · Settings Display & Theme (Dark)", widthDp = 880, heightDp = 760, showBackground = true)
@Composable
private fun PreviewPhase4BFoldableSettingsDisplayDark() {
    Phase4BPreviewHost(
        activePanel = HudPanel.SETTINGS,
        darkTheme = true,
        settingsInitialTab = 0,
        renderTier = RenderTier3D.BALANCED,
    )
}

@Preview(name = "Phase 4B · Portrait · Build Bottom Sheet (Light)", widthDp = 393, heightDp = 854, showBackground = true)
@Composable
private fun PreviewPhase4BPortraitBuildLight() {
    Phase4BPreviewHost(
        activePanel = HudPanel.BUILD,
        darkTheme = false,
    )
}

@Preview(name = "Phase 4B · Phone Landscape · Settings Saves & New Game (Dark)", widthDp = 854, heightDp = 393, showBackground = true)
@Composable
private fun PreviewPhase4BPhoneLandscapeSettingsSavesDark() {
    Phase4BPreviewHost(
        activePanel = HudPanel.SETTINGS,
        darkTheme = true,
        settingsInitialTab = 1,
        feedback = InteractiveActionFeedback(
            kind = FeedbackKind.SAVE_CREATED,
            tone = FeedbackTone.SUCCESS,
            subject = "Taipei Day 4",
            nonce = 3L,
        ),
    )
}
