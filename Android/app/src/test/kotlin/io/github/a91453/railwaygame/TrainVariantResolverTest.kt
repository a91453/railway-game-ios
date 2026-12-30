package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1719: a live train is drawn with its line's kind of model
 * (intercity, express or commuter), worked out from the line's flags, name
 * and code, then the train's length; never from its number.
 */
class TrainVariantResolverTest {
    private val all = BooleanArray(TrainModelVariant.entries.size) { true }

    private fun line(
        index: Int,
        name: String,
        code: String = "",
        highSpeed: Boolean = false,
        freight: Boolean = false,
    ) = LineSummary(
        index = index, id = index.toLong() + 100L, name = name, code = code, colorRgb = 0x3366CC,
        isRing = false, isFreight = freight, isHighSpeed = highSpeed, hasRuns = true, isOpenNow = true,
        stopCount = 8, assignedTrains = 4, activeTrains = 4, lateTrains = 0, maxLatenessSeconds = 0,
        headwayMinutes = 10, currentRiders = 0, waitingAlongLine = 0, todayBoardings = 0,
        todayRevenueCents = 0, todayCostCents = 0, yesterdayBoardings = 0, yesterdayRevenueCents = 0,
        yesterdayCostCents = 0, recordedPunctualityPermille = -1, runCount = 0,
        serviceLevel = ServiceLevelKind.entries.first(),
    )

    @Test
    fun intercityLines_areDrawnAsTheIntercityTrain() {
        for ((name, code) in listOf(
            "台灣高鐵" to "THSR",
            "臺鐵西部幹線" to "",
            "台鐵縱貫線" to "",
            "Western Trunk Line" to "TRA",
            "東海道新幹線" to "",
            "Tokaido Shinkansen" to "",
            "自強號" to "",
            "Limited Express Azusa" to "",
            "特急はるか" to "",
            "Intercity Express" to "",
            "High-Speed Rail" to "HSR",
        )) {
            assertEquals("$name / $code", TrainModelVariant.INTERCITY, TrainVariantResolver.fromLine(name, code))
        }
        // The flags decide whatever the name says.
        assertEquals(TrainModelVariant.INTERCITY, TrainVariantResolver.resolve(line(0, "Blue", highSpeed = true), 4))
        assertEquals(TrainModelVariant.INTERCITY, TrainVariantResolver.resolve(line(0, "Metro", freight = true), 2))
    }

    @Test
    fun airportAndRapidServices_areDrawnAsTheExpressTrain() {
        for ((name, code) in listOf(
            "桃園機場捷運" to "A",
            "Taoyuan Airport MRT" to "A",
            "Airport Express" to "",
            "成田空港線" to "",
            "中央線快速" to "",
            "Rapid Service" to "",
            "京急急行" to "",
        )) {
            assertEquals("$name / $code", TrainModelVariant.EXPRESS, TrainVariantResolver.fromLine(name, code))
        }
    }

    @Test
    fun metroAndStoppingServices_areDrawnAsTheCommuterTrain() {
        for ((name, code) in listOf(
            "台北捷運板南線" to "BL",
            "Taipei MRT Tamsui-Xinyi" to "R",
            "Tokyo Metro Ginza" to "G",
            "銀座線 メトロ" to "",
            "淡海輕軌" to "",
            "Danhai LRT" to "",
            "Kaohsiung Light Rail" to "C",
            "Subway Line 2" to "",
            "Airport MRT Commuter" to "A",
            "機場捷運普通車" to "",
        )) {
            assertEquals("$name / $code", TrainModelVariant.COMMUTER, TrainVariantResolver.fromLine(name, code))
        }
    }

    @Test
    fun shortCodes_matchOnlyAsWholeWords() {
        // "tra" inside "Central" or "Train", "hsr" inside a longer code, are not TRA or HSR.
        assertNull(TrainVariantResolver.fromLine("Central Line", ""))
        assertNull(TrainVariantResolver.fromLine("Green Train", "XHSRX"))
        assertEquals(TrainModelVariant.INTERCITY, TrainVariantResolver.fromLine("Line", "TRA-W"))
        // Upper or lower case alike.
        assertEquals(TrainModelVariant.COMMUTER, TrainVariantResolver.fromLine("METRO", ""))
    }

    @Test
    fun withNothingKnown_theTrainsLengthDecides_deterministically() {
        assertNull(TrainVariantResolver.fromLine("", ""))
        assertNull(TrainVariantResolver.fromLine("Blue Line", "B"))
        assertEquals(TrainModelVariant.COMMUTER, TrainVariantResolver.resolve(null, 0))
        assertEquals(TrainModelVariant.COMMUTER, TrainVariantResolver.resolve(null, -3))
        assertEquals(TrainModelVariant.COMMUTER, TrainVariantResolver.resolve(null, TrainVariantResolver.INTERCITY_MIN_CARS - 1))
        assertEquals(TrainModelVariant.INTERCITY, TrainVariantResolver.resolve(null, TrainVariantResolver.INTERCITY_MIN_CARS))
        assertEquals(TrainModelVariant.INTERCITY, TrainVariantResolver.resolve(line(0, "Blue Line"), 12))
        // A line whose name decides overrides the length.
        assertEquals(TrainModelVariant.COMMUTER, TrainVariantResolver.resolve(line(0, "Tokyo Metro Tozai"), 10))
        // Same answer every time.
        repeat(5) {
            assertEquals(TrainModelVariant.EXPRESS, TrainVariantResolver.resolve("Airport Express", "", false, false, 6))
        }
    }

    @Test
    fun aModelThatDidNotLoad_fallsBackToTheNearestThatDid() {
        fun only(vararg kinds: TrainModelVariant) =
            BooleanArray(TrainModelVariant.entries.size) { i -> TrainModelVariant.entries[i] in kinds }
        val i = TrainModelVariant.INTERCITY
        val e = TrainModelVariant.EXPRESS
        val c = TrainModelVariant.COMMUTER
        assertEquals(i, TrainVariantResolver.withAvailable(i, all))
        assertEquals(e, TrainVariantResolver.withAvailable(i, only(e, c)))
        assertEquals(c, TrainVariantResolver.withAvailable(i, only(c)))
        assertEquals(c, TrainVariantResolver.withAvailable(e, only(c, i)))
        assertEquals(i, TrainVariantResolver.withAvailable(e, only(i)))
        assertEquals(e, TrainVariantResolver.withAvailable(c, only(e, i)))
        // None loaded: the preferred one (it is not drawn).
        assertEquals(i, TrainVariantResolver.withAvailable(i, only()))
        assertEquals(c, TrainVariantResolver.withAvailable(c, BooleanArray(0)))
        for (kind in TrainModelVariant.entries) {
            val order = TrainVariantResolver.fallbackOrder(kind)
            assertEquals(kind, order.first())
            assertEquals(TrainModelVariant.entries.toSet(), order.toSet())
        }
    }

    @Test
    fun theTable_followsEachTrainsLine_andTheFollowedTrainsOwnAnswer() {
        val table = TrainVariantTable()
        table.setLines(listOf(line(0, "台灣高鐵", "THSR", highSpeed = true), line(1, "桃園機場捷運", "A"), line(2, "板南線", "BL")))
        table.setTrainLines(mapOf(10L to 0, 11L to 1, 12L to 2, 13L to TrainLineBadgeResolver.NO_LINE, 14L to 9))
        assertEquals(TrainModelVariant.INTERCITY, table.variantOf(10L, 12, null, all))
        assertEquals(TrainModelVariant.EXPRESS, table.variantOf(11L, 5, null, all))
        // A line whose name says nothing: by length.
        assertEquals(TrainModelVariant.COMMUTER, table.variantOf(12L, 6, null, all))
        assertEquals(TrainModelVariant.INTERCITY, table.variantOf(12L, 10, null, all))
        // On no line, an unknown line index, or never told: by length.
        assertEquals(TrainModelVariant.COMMUTER, table.variantOf(13L, 4, null, all))
        assertEquals(TrainModelVariant.COMMUTER, table.variantOf(14L, 4, null, all))
        assertEquals(TrainModelVariant.COMMUTER, table.variantOf(99L, 4, null, all))
        // The followed train's own state is read first; another train's is not used.
        val followed = TrainFollowState(
            trainId = 12L, sceneX = 0.0, sceneY = 0.0, sceneZ = 0.0, yawRadians = 0.0, bearingDegrees = 0.0,
            speedKmh = 0.0, state = 0, lineIndex = 1, currentStationIndex = -1, nextStationIndex = -1,
            nextArrivalSeconds = -1, latenessSeconds = -1, cars = 6, carPitchMetres = 20.0, isWaitingAtStation = false,
        )
        assertEquals(TrainModelVariant.EXPRESS, table.variantOf(12L, 6, followed, all))
        assertEquals(TrainModelVariant.INTERCITY, table.variantOf(10L, 12, followed, all))
        // The intercity model missing: the express.
        val noIntercity = BooleanArray(TrainModelVariant.entries.size) { it != TrainModelVariant.INTERCITY.ordinal }
        assertEquals(TrainModelVariant.EXPRESS, table.variantOf(10L, 12, null, noIntercity))
    }

    @Test
    fun theTable_reworksALineOnlyWhenItsKindChanges() {
        val table = TrainVariantTable()
        table.setTrainLines(mapOf(1L to 0))
        table.setLines(listOf(line(0, "Blue Line")))
        assertEquals(TrainModelVariant.COMMUTER, table.variantOf(1L, 4, null, all))
        // Riders and revenue move each tick; the answer stays.
        table.setLines(listOf(line(0, "Blue Line").copy(currentRiders = 500, todayBoardings = 40)))
        assertEquals(TrainModelVariant.COMMUTER, table.variantOf(1L, 4, null, all))
        // Renamed to an express: the answer follows.
        table.setLines(listOf(line(0, "Airport Express")))
        assertEquals(TrainModelVariant.EXPRESS, table.variantOf(1L, 4, null, all))
        // Lines removed: by length again.
        table.setLines(emptyList())
        assertEquals(TrainModelVariant.INTERCITY, table.variantOf(1L, 12, null, all))
    }

    @Test
    fun theMap_drawsEveryKindFromItsOwnPool() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map.contains("trainModelMeshes[TrainModelVariant.INTERCITY.ordinal] = TrainModelMeshes(cEmu, mEmu)"))
        assertTrue(map.contains("trainModelAvailable[kind] = trainModelMeshes[kind] != null"))
        for (sized in listOf("livePools", "liveNeeded", "liveUsed", "livePlaced", "trainModelMeshes")) {
            assertTrue(sized, Regex("""private val $sized = [\w<>]+\(WornTrainModels\.KINDS""").containsMatchIn(map))
        }
        // Decision 2464: the ordinary kinds first, then one for each train a line can wear.
        assertTrue(WornTrainModels.KINDS > TrainModelVariant.entries.size)
        assertTrue(map.contains("linesFlow.collect { controller.updateLines(it) }"))
        assertTrue(map.contains("trainLinesFlow.collect { controller.updateTrainLines(it) }"))
        assertFalse(map.contains("% 2"))
        assertEquals(3, TrainModelVariant.entries.size)
    }

    @Test
    fun aPlayersLiveryChoice_comesBeforeTheAutomaticModel() {
        val bannan = line(2, "板南線", "BL")
        val thsr = line(0, "台灣高鐵", "THSR", highSpeed = true)
        val overrides = mapOf(
            TrainLiveryOverride.lineKey(bannan) to TrainModelVariant.EXPRESS,
            TrainLiveryOverride.lineKey(thsr) to TrainModelVariant.COMMUTER,
        )
        // No choice (the default): unchanged.
        assertEquals(TrainModelVariant.COMMUTER, TrainVariantResolver.resolve(bannan, 6))
        assertEquals(TrainModelVariant.INTERCITY, TrainVariantResolver.resolve(thsr, 12))
        // A choice wins over the name, the flags and the length.
        assertEquals(TrainModelVariant.EXPRESS, TrainVariantResolver.resolve(bannan, 6, overrides))
        assertEquals(TrainModelVariant.COMMUTER, TrainVariantResolver.resolve(thsr, 12, overrides))
        assertEquals(
            TrainModelVariant.COMMUTER,
            TrainVariantResolver.resolve("台灣高鐵", "THSR", isHighSpeed = true, isFreight = false, cars = 12, liveryOverrides = overrides),
        )
        // Another line, or no line, keeps its automatic model.
        assertEquals(TrainModelVariant.EXPRESS, TrainVariantResolver.resolve(line(1, "Airport Express"), 4, overrides))
        assertEquals(TrainModelVariant.INTERCITY, TrainVariantResolver.resolve(null, 12, overrides))
        // The key follows the code (any case), else the name; a line with neither has none.
        assertEquals("code:bl", TrainLiveryOverride.lineKey(bannan))
        assertEquals(TrainLiveryOverride.lineKey("Other name", " bl "), TrainLiveryOverride.lineKey(bannan))
        assertEquals("name:Blue Line", TrainLiveryOverride.lineKey("Blue Line", ""))
        assertEquals("", TrainLiveryOverride.lineKey("  ", " "))
        assertNull(TrainVariantResolver.overrideOf("", mapOf("" to TrainModelVariant.EXPRESS)))
    }

    @Test
    fun aChosenModelThatDidNotLoad_fallsBackToTheAutomaticAnswer() {
        fun only(vararg kinds: TrainModelVariant) =
            BooleanArray(TrainModelVariant.entries.size) { i -> TrainModelVariant.entries[i] in kinds }
        val i = TrainModelVariant.INTERCITY
        val e = TrainModelVariant.EXPRESS
        val c = TrainModelVariant.COMMUTER
        assertEquals(e, TrainVariantResolver.withOverride(e, c, all))
        // The chosen express is missing: the automatic commuter, as if nothing were chosen.
        assertEquals(c, TrainVariantResolver.withOverride(e, c, only(c, i)))
        // Neither the choice nor the automatic answer loaded: the automatic answer's nearest.
        assertEquals(e, TrainVariantResolver.withOverride(c, i, only(e)))
        assertEquals(TrainVariantResolver.withAvailable(i, only(e)), TrainVariantResolver.withOverride(null, i, only(e)))
        // Nothing loaded: the automatic answer (it is not drawn).
        assertEquals(i, TrainVariantResolver.withOverride(c, i, BooleanArray(0)))

        val table = TrainVariantTable()
        table.setLines(listOf(line(0, "台灣高鐵", "THSR", highSpeed = true), line(1, "板南線", "BL")))
        table.setTrainLines(mapOf(10L to 0, 11L to 1, 12L to TrainLineBadgeResolver.NO_LINE))
        val overrides = mapOf("code:bl" to i, "code:thsr" to e)
        // Without the map the table answers as before.
        assertEquals(i, table.variantOf(10L, 12, null, all))
        assertEquals(c, table.variantOf(11L, 6, null, all))
        assertEquals(e, table.variantOf(10L, 12, null, all, overrides))
        assertEquals(i, table.variantOf(11L, 6, null, all, overrides))
        // A train on no line has no choice to follow.
        assertEquals(c, table.variantOf(12L, 4, null, all, overrides))
        // The chosen intercity missing for the Bannan line: its automatic commuter.
        assertEquals(c, table.variantOf(11L, 6, null, only(e, c), overrides))
        // A renamed line keeps a choice made by its code; a new code loses it.
        table.setLines(listOf(line(0, "台灣高鐵", "THSR", highSpeed = true), line(1, "藍線", "BL")))
        assertEquals(i, table.variantOf(11L, 6, null, all, overrides))
        table.setLines(listOf(line(0, "台灣高鐵", "THSR", highSpeed = true), line(1, "藍線", "BR")))
        assertEquals(c, table.variantOf(11L, 6, null, all, overrides))
    }
}
