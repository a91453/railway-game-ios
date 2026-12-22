package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1734: the settings panel's train look picker over decision 1732's choices. */
class TrainLiveryPickerTest {
    private fun line(index: Int, name: String, code: String, color: Int = -1) = LineSummary(
        index = index, id = index.toLong(), name = name, code = code, colorRgb = color, isRing = false, isFreight = false,
        isHighSpeed = false, hasRuns = false, isOpenNow = true, stopCount = 2, assignedTrains = 1,
        activeTrains = 1, lateTrains = 0, maxLatenessSeconds = 0, headwayMinutes = 5, currentRiders = 0,
        waitingAlongLine = 0, todayBoardings = 0, todayRevenueCents = 0, todayCostCents = 0,
        yesterdayBoardings = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0,
        recordedPunctualityPermille = -1, runCount = 0, serviceLevel = ServiceLevelKind.PEAK,
    )

    private val lines = listOf(
        line(0, "台北捷運 板南線", "BL", 0x0070BD),
        line(1, "板南線支線", " bl "),
        line(2, "自強號", ""),
        line(3, "", ""),
        line(4, "Harbour", "H"),
    )

    @Test
    fun rows_oneALineKey_inTheLinesOrder_withTheAutomaticModel() {
        val rows = TrainLiveryPicker.rows(lines, mapOf("name:自強號" to TrainLiveryChoice.EXPRESS))
        assertEquals(listOf("code:bl", "name:自強號", "code:h"), rows.map { it.lineKey })
        assertEquals("台北捷運 板南線", rows[0].name)
        assertEquals(0x0070BD, rows[0].colorRgb)
        assertEquals(TrainLiveryChoice.COMMUTER, rows[0].automatic)
        assertEquals(TrainLiveryChoice.AUTO, rows[0].chosen)
        assertEquals(TrainLiveryChoice.INTERCITY, rows[1].automatic)
        assertEquals(TrainLiveryChoice.EXPRESS, rows[1].chosen)
        // A name that says nothing: the model follows each train's length.
        assertEquals(TrainLiveryChoice.AUTO, rows[2].automatic)
        assertTrue(TrainLiveryPicker.rows(emptyList(), emptyMap()).isEmpty())
    }

    @Test
    fun aLinesOwnPage_showsItsRow_andAChoiceThereIsKeptOnTheDevice() {
        // Decision 1842: the page's row is the one the settings listed, for the same line key.
        assertEquals(TrainLiveryPicker.rows(lines, emptyMap()).first(), TrainLiveryPicker.row(lines[0], emptyMap()))
        assertNull("no code and no name: nothing to keep a choice under", TrainLiveryPicker.row(lines[3], emptyMap()))

        val store = InMemoryTrainLiveryPreferenceStore()
        val row = TrainLiveryPicker.row(lines[0], TrainLiveryPicker.choicesOf(store.load()))!!
        assertEquals(TrainLiveryChoice.AUTO, row.chosen)
        val after = TrainLiveryPicker.choose(store, row.lineKey, TrainLiveryChoice.INTERCITY)
        // At once on the page, and for the 3D map.
        assertEquals(TrainLiveryChoice.INTERCITY, TrainLiveryPicker.row(lines[0], TrainLiveryPicker.choicesOf(after))!!.chosen)
        assertEquals(TrainModelVariant.INTERCITY, TrainLiveryPicker.overridesOf(TrainLiveryPicker.choicesOf(after))[row.lineKey])
        // The app opened again reads the same, and no other line's.
        val reopened = InMemoryTrainLiveryPreferenceStore(TrainLiveryOverride.encode(store.load()))
        val kept = TrainLiveryPicker.choicesOf(reopened.load())
        assertEquals(TrainLiveryChoice.INTERCITY, TrainLiveryPicker.row(lines[0], kept)!!.chosen)
        assertEquals(TrainLiveryChoice.AUTO, TrainLiveryPicker.row(lines[4], kept)!!.chosen)
        // Automatic again takes it out; the settings' "Restore defaults" takes every one.
        assertTrue(TrainLiveryPicker.choose(reopened, row.lineKey, TrainLiveryChoice.AUTO).isEmpty())
        assertTrue(TrainLiveryPicker.reset(store).isEmpty())
        assertTrue(store.load().isEmpty())
    }

    @Test
    fun options_areAutoThenTheThreeModels() {
        assertEquals(
            listOf(TrainLiveryChoice.AUTO, TrainLiveryChoice.INTERCITY, TrainLiveryChoice.EXPRESS, TrainLiveryChoice.COMMUTER),
            TrainLiveryPicker.OPTIONS,
        )
        for (choice in TrainLiveryChoice.entries) assertEquals(choice, TrainLiveryChoice.of(choice.variant))
        assertNull(TrainLiveryChoice.AUTO.variant)
    }

    @Test
    fun choicesAndOverrides_convertBothWays_leavingOutAutoAndBlankKeys() {
        val choices = mapOf(
            "code:bl" to TrainLiveryChoice.EXPRESS,
            "code:h" to TrainLiveryChoice.AUTO,
            " " to TrainLiveryChoice.COMMUTER,
        )
        val overrides = TrainLiveryPicker.overridesOf(choices)
        assertEquals(mapOf("code:bl" to TrainModelVariant.EXPRESS), overrides)
        assertEquals(mapOf("code:bl" to TrainLiveryChoice.EXPRESS), TrainLiveryPicker.choicesOf(overrides))
        assertTrue(TrainLiveryPicker.hasChoices(choices))
        assertFalse(TrainLiveryPicker.hasChoices(mapOf("code:h" to TrainLiveryChoice.AUTO)))
        assertFalse(TrainLiveryPicker.hasChoices(emptyMap()))
    }

    @Test
    fun choose_writesTheStoreAtOnce_autoRemoves_andResetClears() {
        val store = InMemoryTrainLiveryPreferenceStore()
        assertEquals(mapOf("code:bl" to TrainModelVariant.EXPRESS), TrainLiveryPicker.choose(store, "code:bl", TrainLiveryChoice.EXPRESS))
        assertEquals("code:bl=express", store.raw)
        TrainLiveryPicker.choose(store, "name:自強號", TrainLiveryChoice.COMMUTER)
        assertEquals("code:bl=express\nname:自強號=commuter", store.raw)
        // A blank key changes nothing.
        assertEquals(store.load(), TrainLiveryPicker.choose(store, "  ", TrainLiveryChoice.INTERCITY))
        assertEquals(mapOf("name:自強號" to TrainModelVariant.COMMUTER), TrainLiveryPicker.choose(store, "code:bl", TrainLiveryChoice.AUTO))
        assertEquals(emptyMap<String, TrainModelVariant>(), TrainLiveryPicker.reset(store))
        assertNull(store.raw)
    }

    @Test
    fun aChoiceKeptOnTheDevice_drawsTheLinesTrains_afterARestart() {
        val store = InMemoryTrainLiveryPreferenceStore()
        TrainLiveryPicker.choose(store, TrainLiveryOverride.lineKey(lines[0]), TrainLiveryChoice.INTERCITY)
        // The app opens again: a new store reads what was kept.
        val reopened = InMemoryTrainLiveryPreferenceStore(store.raw)
        val choices = TrainLiveryPicker.choicesOf(reopened.load())
        assertEquals(TrainLiveryChoice.INTERCITY, TrainLiveryPicker.rows(lines, choices)[0].chosen)
        val overrides = TrainLiveryPicker.overridesOf(choices)
        assertEquals(TrainModelVariant.INTERCITY, TrainVariantResolver.resolve(lines[0], 6, overrides))
        // The line sharing its code follows the same choice; others keep their own.
        assertEquals(TrainModelVariant.INTERCITY, TrainVariantResolver.resolve(lines[1], 6, overrides))
        assertEquals(TrainModelVariant.INTERCITY, TrainVariantResolver.resolve(lines[2], 6, overrides))
        assertEquals(TrainModelVariant.COMMUTER, TrainVariantResolver.resolve(lines[4], 6, overrides))

        // The 3D map's table draws the choice when its model loaded.
        val table = TrainVariantTable()
        table.setLines(lines)
        table.setTrainLines(mapOf(10L to 0))
        val all = booleanArrayOf(true, true, true)
        assertEquals(TrainModelVariant.INTERCITY, table.variantOf(10L, 6, null, all, overrides))
        assertEquals(TrainModelVariant.COMMUTER, table.variantOf(10L, 6, null, all))
    }
}
