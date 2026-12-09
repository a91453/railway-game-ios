package io.github.a91453.railwaygame

import androidx.compose.ui.unit.dp
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.util.Locale

class Phase4BDispatchPolicyTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private fun sampleCatalog(): List<BuyableLineSummary> = listOf(
        BuyableLineSummary(
            key = "tymc:A",
            code = "A",
            defaultName = "Airport MRT",
            colorRgb = 0x8246AF,
            stationCount = 13,
            trackLengthMetres = 51_000L,
            costCents = 15_000_000_000L,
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
            key = "ntalrt:K",
            code = "K",
            defaultName = "Ankeng Light Rail",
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
            defaultName = "Tamsui-Xinyi Line",
            colorRgb = 0xE3002C,
            stationCount = 12,
            trackLengthMetres = 31_400L,
            costCents = 16_000_000_000L,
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

    @Test
    fun catalogFilter_partitionsAllAvailableAndOwnedLines() {
        val catalog = sampleCatalog()
        assertEquals(3, filterCatalogLines(catalog, BuildCatalogFilter.ALL).size)
        assertEquals(listOf("ntalrt:K", "trtc:R"), filterCatalogLines(catalog, BuildCatalogFilter.AVAILABLE).map { it.key })
        assertEquals(listOf("tymc:A"), filterCatalogLines(catalog, BuildCatalogFilter.OWNED).map { it.key })
    }

    @Test
    fun buyAffordability_blocksOwnedAndShortfallButAllowsUnlimitedFunds() {
        val catalog = sampleCatalog()
        val owned = catalog[0]
        val affordable = catalog[1]
        val expensive = catalog[2]

        assertFalse(canPurchaseCatalogLine(owned, balanceCents = 99_000_000_000L, unlimitedFunds = true))
        assertTrue(canPurchaseCatalogLine(affordable, balanceCents = affordable.costCents, unlimitedFunds = false))
        assertFalse(canPurchaseCatalogLine(affordable, balanceCents = affordable.costCents - 1L, unlimitedFunds = false))
        assertFalse(canPurchaseCatalogLine(expensive, balanceCents = 5_000_000_000L, unlimitedFunds = false))
        assertTrue(canPurchaseCatalogLine(expensive, balanceCents = 0L, unlimitedFunds = true))
    }

    @Test
    fun dispatchBounds_clampHeadwayAndFleetAdditions() {
        assertEquals(2, stepHeadwayMinutes(currentMinutes = 2, deltaMinutes = -1, minMinutes = 2, maxMinutes = 60))
        assertEquals(3, stepHeadwayMinutes(currentMinutes = 4, deltaMinutes = -1, minMinutes = 2, maxMinutes = 60))
        assertEquals(5, stepHeadwayMinutes(currentMinutes = 4, deltaMinutes = +1, minMinutes = 2, maxMinutes = 60))
        assertEquals(60, stepHeadwayMinutes(currentMinutes = 60, deltaMinutes = +1, minMinutes = 2, maxMinutes = 60))
        assertEquals(2, stepHeadwayMinutes(currentMinutes = 0, deltaMinutes = -1, minMinutes = 2, maxMinutes = 60))

        val normal = LineDispatchState(
            lineIndex = 0,
            isOperating = true,
            canAdjustHeadway = true,
            targetHeadwayMinutes = 5,
            minHeadwayMinutes = 2,
            maxHeadwayMinutes = 60,
            addTrainCostCents = 200_000_000L,
            canAffordAddTrain = true,
            assignedTrainCount = 4,
        )
        assertTrue(canAddTrainToLine(normal))
        assertTrue(canRemoveTrainFromLine(normal))

        assertFalse(canAddTrainToLine(normal.copy(canAffordAddTrain = false)))
        assertFalse(canAddTrainToLine(normal.copy(assignedTrainCount = 64)))
        assertFalse(canRemoveTrainFromLine(normal.copy(assignedTrainCount = 0)))
    }

    @Test
    fun saveSlotSorting_pinsAutosaveFirstThenMostRecentManual() {
        val slots = listOf(
            SaveSlotSummary("manual_old", "Day 1", isAutosave = false, savedAtEpochMillis = 1000L, 1, 100L, 1, 10, 4, 512L),
            SaveSlotSummary("manual_new", "Day 3", isAutosave = false, savedAtEpochMillis = 3000L, 3, 200L, 2, 20, 8, 1024L),
            SaveSlotSummary("autosave", "Autosave", isAutosave = true, savedAtEpochMillis = 2000L, 2, 150L, 2, 15, 6, 768L),
            SaveSlotSummary("manual_tie_a", "Day 3 A", isAutosave = false, savedAtEpochMillis = 3000L, 3, 200L, 2, 20, 8, 1024L),
        )
        val sorted = sortSaveSlots(slots)
        assertEquals(listOf("autosave", "manual_new", "manual_tie_a", "manual_old"), sorted.map { it.id })
    }

    @Test
    fun trackLengthAndTimestampFormatting_produceCleanLabels() {
        assertEquals("7.5 km", formatTrackLengthKm(7_500L, Locale.US))
        assertEquals("0.0 km", formatTrackLengthKm(-100L, Locale.US))
        assertEquals("—", formatSaveTimestamp(0L, Locale.US))
        assertTrue(formatSaveTimestamp(1_765_242_000_000L, Locale.US).isNotBlank())
    }

    @Test
    fun preferencesMapping_roundTripsThemeAndRenderTiersWithSafeFallbacks() {
        for (pref in ThemePreference.entries) {
            assertEquals(pref, parseThemePreference(themePreferenceToStorageKey(pref)))
        }
        assertEquals(ThemePreference.SYSTEM, parseThemePreference(null))
        assertEquals(ThemePreference.SYSTEM, parseThemePreference("unknown"))

        for (tier in RenderTier3D.entries) {
            assertEquals(tier, parseRenderTier3D(renderTierToStorageKey(tier)))
        }
        assertEquals(RenderTier3D.LOW_POWER, parseRenderTier3D("eco"))
        assertEquals(RenderTier3D.AUTO, parseRenderTier3D("invalid"))
    }

    @Test
    fun saveSlotRepository_persistsReadsAndDeletesRealBytes() {
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        assertTrue(repo.listSlots().isEmpty())

        val payloadA = "{\"saveVersion\":128,\"tag\":\"slotA\"}".toByteArray(Charsets.UTF_8)
        val payloadAuto = "{\"saveVersion\":128,\"tag\":\"auto\"}".toByteArray(Charsets.UTF_8)

        val manual = repo.saveSlot(
            name = "Taipei Day 2",
            isAutosave = false,
            bytes = payloadA,
            dayNumber = 2,
            balanceCents = 14_500_000_000L,
            lineCount = 3,
            stationCount = 31,
            trainCount = 24,
        )
        val auto = repo.saveSlot(
            name = "Autosave",
            isAutosave = true,
            bytes = payloadAuto,
            dayNumber = 3,
            balanceCents = 18_200_000_000L,
            lineCount = 4,
            stationCount = 42,
            trainCount = 30,
        )

        val listed = repo.listSlots()
        assertEquals(2, listed.size)
        assertEquals("autosave", listed[0].id)
        assertEquals(manual.id, listed[1].id)
        assertEquals("Taipei Day 2", listed[1].name)
        assertEquals(3, listed[1].lineCount)
        assertArrayEquals(payloadA, repo.readSlotBytes(manual.id))
        assertArrayEquals(payloadAuto, repo.readSlotBytes(auto.id))

        assertTrue(repo.deleteSlot(manual.id))
        assertNull(repo.readSlotBytes(manual.id))
        assertEquals(1, repo.listSlots().size)
    }

    @Test
    fun buildPanel_shifts3DCameraFramingAwayFromOpenPanel() {
        val shift = computeCameraFramingShift(
            layoutMode = HudLayoutMode.TABLET_FOLDABLE_DOCK,
            activePanel = HudPanel.BUILD,
            maxWidth = 1280.dp,
            sidePanelWidth = 380.dp,
            isRtl = false,
        )
        assertTrue("Expected negative horizontal framing shift for BUILD panel", shift.shiftX < 0f)
    }
}
