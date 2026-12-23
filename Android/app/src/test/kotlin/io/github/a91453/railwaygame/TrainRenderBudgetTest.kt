package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random

/**
 * Decision 1421: the 3D map draws up to [MAX_DRAWN_TRAINS] trains; with more
 * on the track the followed train and the ones nearest the camera's focus
 * are the ones drawn, and models are made only as trains need them.
 */
class TrainRenderBudgetTest {
    private val stride = GameCoreNative.TRAIN_3D_STRIDE

    /** Trains numbered from [firstId], each at the (x, z) [place] gives for its row. */
    private fun trains(count: Int, firstId: Long = 1L, place: (Int) -> Pair<Float, Float>): FloatArray {
        val out = FloatArray(count * stride)
        for (row in 0 until count) {
            val (x, z) = place(row)
            out[row * stride] = (firstId + row).toFloat()
            out[row * stride + 1] = x
            out[row * stride + 2] = 12f
            out[row * stride + 3] = z
            out[row * stride + 6] = 4f
            out[row * stride + 7] = 20.5f
        }
        return out
    }

    private fun picked(budget: TrainRenderBudget): List<Int> = (0 until budget.count).map(budget::rowAt)

    /** What the budget should pick, worked out the slow way. */
    private fun expected(trains3d: FloatArray, count: Int, cap: Int, followedRow: Int, fx: Float, fz: Float): List<Int> {
        if (count <= cap) return (0 until count).toList()
        fun squared(row: Int): Float {
            val dx = trains3d[row * stride + 1] - fx
            val dz = trains3d[row * stride + 3] - fz
            return dx * dx + dz * dz
        }
        val others = (0 until count).filter { it != followedRow }
            .sortedWith(compareBy<Int> { squared(it) }.thenBy { it })
        val first = if (followedRow in 0 until count) listOf(followedRow) else emptyList()
        return (first + others).take(cap)
    }

    @Test
    fun theCapIsRaisedFrom32_andStaysWithinWhatIsKept() {
        assertEquals(96, MAX_DRAWN_TRAINS)
        assertTrue(MAX_DRAWN_TRAINS > 32)
        assertTrue(MAX_POOLED_TRAIN_MODELS in MAX_DRAWN_TRAINS..128)
        assertEquals(MAX_DRAWN_TRAINS, TrainRenderBudget().maxDrawn)
    }

    @Test
    fun whileEveryTrainFits_allAreDrawnInTheirRowsOrder() {
        val budget = TrainRenderBudget()
        for (count in listOf(0, 1, 32, 33, 95, 96)) {
            val all = trains(count) { row -> (row * 1000f) to 0f }
            assertEquals(count, budget.select(all, count, followedRow = -1, focusX = 50_000f, focusZ = 0f))
            assertEquals((0 until count).toList(), picked(budget))
        }
        // Row 40 of 60 was not drawn with 32 models unless it was followed; now it is, followed or not.
        val sixty = trains(60) { row -> row.toFloat() to 0f }
        budget.select(sixty, 60, followedRow = -1, focusX = 0f, focusZ = 0f)
        assertTrue(40 in picked(budget))
    }

    @Test
    fun withMoreTrainsThanTheCap_theNearestToTheFocusAreDrawn_nearestFirst() {
        val budget = TrainRenderBudget(maxDrawn = 4)
        // Along a line, 100 m apart; the camera looks at 520 m.
        val line = trains(10) { row -> (row * 100f) to 0f }
        assertEquals(4, budget.select(line, 10, followedRow = -1, focusX = 520f, focusZ = 0f))
        assertEquals(listOf(5, 6, 4, 7), picked(budget))
        // The camera moves on: so do the trains drawn.
        budget.select(line, 10, followedRow = -1, focusX = 0f, focusZ = 0f)
        assertEquals(listOf(0, 1, 2, 3), picked(budget))
        // z counts as x does.
        val column = trains(10) { row -> 0f to (row * 100f) }
        budget.select(column, 10, followedRow = -1, focusX = 0f, focusZ = 900f)
        assertEquals(listOf(9, 8, 7, 6), picked(budget))
    }

    @Test
    fun theFollowedTrainIsAlwaysDrawn_first_howeverFarItIs() {
        val budget = TrainRenderBudget(maxDrawn = 4)
        val line = trains(10) { row -> (row * 100f) to 0f }
        // Row 9 is the farthest from the focus at 0 m, and followed.
        budget.select(line, 10, followedRow = 9, focusX = 0f, focusZ = 0f)
        assertEquals(listOf(9, 0, 1, 2), picked(budget))
        // A followed train that is near anyway is drawn once, not twice.
        budget.select(line, 10, followedRow = 1, focusX = 0f, focusZ = 0f)
        assertEquals(listOf(1, 0, 2, 3), picked(budget))
        // A followed row that is not in the frame (the train left the track) takes no place.
        budget.select(line, 10, followedRow = 25, focusX = 0f, focusZ = 0f)
        assertEquals(listOf(0, 1, 2, 3), picked(budget))
    }

    @Test
    fun atTheRealCap_theFollowedTrainAndTheNearestAreNeverLeftOut() {
        val random = Random(1421L)
        val budget = TrainRenderBudget()
        repeat(200) {
            val count = MAX_DRAWN_TRAINS + 1 + random.nextInt(400)
            val all = trains(count) { (random.nextFloat() * 40_000f - 20_000f) to (random.nextFloat() * 40_000f - 20_000f) }
            val followedRow = if (random.nextBoolean()) random.nextInt(count) else -1
            val fx = random.nextFloat() * 40_000f - 20_000f
            val fz = random.nextFloat() * 40_000f - 20_000f
            assertEquals(MAX_DRAWN_TRAINS, budget.select(all, count, followedRow, fx, fz))
            val rows = picked(budget)
            assertEquals(expected(all, count, MAX_DRAWN_TRAINS, followedRow, fx, fz), rows)
            assertEquals("a train drawn twice", rows.size, rows.toSet().size)
            if (followedRow >= 0) assertEquals(followedRow, rows.first())
        }
    }

    @Test
    fun trainsEquallyFar_keepTheirRowsOrder_soTheChoiceDoesNotFlicker() {
        val budget = TrainRenderBudget(maxDrawn = 3)
        val stacked = trains(8) { 100f to 100f }
        repeat(3) {
            budget.select(stacked, 8, followedRow = -1, focusX = 0f, focusZ = 0f)
            assertEquals(listOf(0, 1, 2), picked(budget))
        }
        // At the focus itself (distance nothing, of either sign of zero).
        val onFocus = trains(8) { row -> (if (row % 2 == 0) 0f else -0f) to 0f }
        budget.select(onFocus, 8, followedRow = -1, focusX = 0f, focusZ = 0f)
        assertEquals(listOf(0, 1, 2), picked(budget))
    }

    @Test
    fun aPositionThatIsNotANumber_isDrawnLast_andNothingBreaks() {
        val budget = TrainRenderBudget(maxDrawn = 3)
        val all = trains(6) { row -> (row * 10f) to 0f }
        all[0 * stride + 1] = Float.NaN
        all[1 * stride + 3] = Float.POSITIVE_INFINITY
        budget.select(all, 6, followedRow = -1, focusX = 0f, focusZ = 0f)
        assertEquals(listOf(2, 3, 4), picked(budget))
        // Followed, it is drawn all the same.
        budget.select(all, 6, followedRow = 0, focusX = 0f, focusZ = 0f)
        assertEquals(listOf(0, 2, 3), picked(budget))
    }

    @Test
    fun aCountPastTheArray_orBelowNothing_isHeldToWhatIsThere() {
        val budget = TrainRenderBudget(maxDrawn = 4)
        val six = trains(6) { row -> row.toFloat() to 0f }
        // The frame says 50 trains; the array holds 6.
        assertEquals(4, budget.select(six, 50, followedRow = 40, focusX = 0f, focusZ = 0f))
        assertEquals(listOf(0, 1, 2, 3), picked(budget))
        assertEquals(0, budget.select(six, -3, followedRow = -1, focusX = 0f, focusZ = 0f))
        assertEquals(0, budget.select(FloatArray(0), 9, followedRow = 2, focusX = 0f, focusZ = 0f))
        assertEquals(0, budget.count)
    }

    @Test
    fun aSmallerFrameAfterALargerOne_leavesNothingOfTheLargerBehind() {
        val budget = TrainRenderBudget(maxDrawn = 4)
        budget.select(trains(40) { row -> row.toFloat() to 0f }, 40, followedRow = 39, focusX = 0f, focusZ = 0f)
        budget.select(trains(2) { row -> row.toFloat() to 0f }, 2, followedRow = -1, focusX = 0f, focusZ = 0f)
        assertEquals(listOf(0, 1), picked(budget))
    }

    @Test
    fun aTrainKeepsItsModel_whateverItsRow() {
        // Decision 1719: by its line and length, never its number or row; rows shift
        // when trains are bought, sold or sorted by distance.
        val table = TrainVariantTable()
        table.setTrainLines(mapOf(7L to 0))
        val all = BooleanArray(TrainModelVariant.entries.size) { true }
        val first = table.variantOf(7L, cars = 4, followed = null, available = all)
        for (id in 0L..300L) {
            assertEquals(TrainModelVariant.COMMUTER, table.variantOf(id, cars = 4, followed = null, available = all))
        }
        assertEquals(first, table.variantOf(7L, cars = 4, followed = null, available = all))
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map.contains("trainVariants.variantOf("))
        assertTrue(map.contains("val kind = drawnKinds[place]"))
        assertFalse(map.contains("trainModelVariant("))
    }

    // MARK: Decision 1883, the range

    @Test
    fun aTrainOutOfRange_isNotPicked_andTheRestKeepTheirRowsOrder() {
        val budget = TrainRenderBudget(maxDrawn = 6)
        // 100 m apart; the camera looks at 500 m and sees 200 m either way, the edge included.
        val line = trains(10) { row -> (row * 100f) to 0f }
        assertEquals(5, budget.select(line, 10, followedRow = -1, focusX = 500f, focusZ = 0f, maxDistanceMetres = 200f))
        assertEquals(listOf(3, 4, 5, 6, 7), picked(budget))
        // Fewer trains than the cap are held to the range too, and z counts as x does.
        val column = trains(3) { row -> 0f to (row * 300f) }
        assertEquals(2, budget.select(column, 3, followedRow = -1, focusX = 0f, focusZ = 0f, maxDistanceMetres = 300f))
        assertEquals(listOf(0, 1), picked(budget))
        // More in range than the cap: the nearest first, as ever.
        val near = TrainRenderBudget(maxDrawn = 3)
        assertEquals(3, near.select(line, 10, followedRow = -1, focusX = 520f, focusZ = 0f, maxDistanceMetres = 350f))
        assertEquals(listOf(5, 6, 4), picked(near))
    }

    @Test
    fun theFollowedTrain_isDrawnHoweverFarOutOfRange() {
        val budget = TrainRenderBudget(maxDrawn = 4)
        val line = trains(10) { row -> (row * 100f) to 0f }
        budget.select(line, 10, followedRow = 9, focusX = 0f, focusZ = 0f, maxDistanceMetres = 100f)
        assertEquals(listOf(0, 1, 9), picked(budget))
        budget.select(line, 10, followedRow = 9, focusX = 0f, focusZ = 0f, maxDistanceMetres = 0f)
        assertEquals(listOf(0, 9), picked(budget))
        // Followed past the cap it still comes first; and with nowhere to stand it is drawn all the same.
        budget.select(line, 10, followedRow = 9, focusX = 0f, focusZ = 0f, maxDistanceMetres = 500f)
        assertEquals(listOf(9, 0, 1, 2), picked(budget))
        line[9 * stride + 1] = Float.NaN
        line[1 * stride + 1] = Float.NaN
        budget.select(line, 10, followedRow = 9, focusX = 0f, focusZ = 0f, maxDistanceMetres = 200f)
        assertEquals(listOf(0, 2, 9), picked(budget))
    }

    @Test
    fun noRange_orOneThatIsNotANumber_picksAsBefore() {
        val random = Random(1883L)
        val asked = TrainRenderBudget(maxDrawn = 24)
        val plain = TrainRenderBudget(maxDrawn = 24)
        repeat(200) {
            val count = random.nextInt(80)
            val all = trains(count) { (random.nextFloat() * 90_000f) to (random.nextFloat() * 90_000f) }
            val followedRow = random.nextInt(81) - 1
            plain.select(all, count, followedRow, 45_000f, 45_000f)
            for (range in listOf(Float.POSITIVE_INFINITY, Float.NaN, 1e9f)) {
                asked.select(all, count, followedRow, 45_000f, 45_000f, range)
                assertEquals(picked(plain), picked(asked))
            }
        }
    }

    @Test
    fun theRange_coversWhatTheCameraMayShow_fromTheEye_atEveryDistanceAndPitch() {
        for (distance in listOf(110.0, 220.0, 580.0, 2_000.0, 5_200.0)) {
            for (pitch in listOf(12.0, 27.0, 45.0, 80.0)) {
                val range = trainDrawRangeMetres(distance, pitch)
                val eyeBack = distance * kotlin.math.cos(Math.toRadians(pitch))
                // Straight ahead of the eye is the nearest the edge comes to the point looked at.
                assertTrue(range - eyeBack >= distance * 6.0 + 4_000.0 + 400.0)
                assertTrue(range - eyeBack >= Map3DShaderContract.HORIZON_FADE_OUTER + 400.0)
                // And past where the land has faded for this camera (applyHorizonAndClay).
                val inner = maxOf(Map3DShaderContract.HORIZON_FADE_INNER.toDouble(), eyeBack + Map3DShaderContract.HORIZON_FADE_MARGIN)
                val faded = inner + Map3DShaderContract.HORIZON_FADE_OUTER - Map3DShaderContract.HORIZON_FADE_INNER
                assertTrue("$distance m at $pitch", range - eyeBack > faded)
            }
        }
    }

    @Test
    fun aWholeIslandOfTrains_withTheCameraInOneCity_drawsThatCitys() {
        // 219 trains over 400 km, 22 of them within 10 km of the camera: iOS's measured case (decision 1864).
        val all = trains(219) { row -> (if (row < 22) row * 900f - 9_450f else 12_000f + (row - 22) * 1_900f) to 0f }
        val budget = TrainRenderBudget()
        assertEquals(96, budget.select(all, 219, followedRow = 11, focusX = 450f, focusZ = 0f))
        val drawn = budget.select(all, 219, 11, 450f, 0f, trainDrawRangeMetres(220.0, 24.0))
        assertEquals(15, drawn)
        assertTrue(11 in picked(budget))
    }

    // MARK: The models kept

    @Test
    fun noModelIsMadeBeforeATrainNeedsIt() {
        assertArrayEquals(intArrayOf(0, 0), pooledModelTargets(intArrayOf(0, 0), intArrayOf(0, 0)))
        // One train: one step of its kind, none of the other.
        assertArrayEquals(intArrayOf(0, 8), pooledModelTargets(intArrayOf(0, 0), intArrayOf(0, 1)))
        assertArrayEquals(intArrayOf(8, 16), pooledModelTargets(intArrayOf(0, 8), intArrayOf(3, 9)))
        // Exactly a step is not rounded past it.
        assertArrayEquals(intArrayOf(8, 0), pooledModelTargets(intArrayOf(0, 0), intArrayOf(8, 0)))
    }

    @Test
    fun modelsAreKeptWhileUnderTheCap_notMadeAndThrownAwayEachFrame() {
        // Fewer trains this frame: what is made stays.
        assertArrayEquals(intArrayOf(32, 64), pooledModelTargets(intArrayOf(32, 64), intArrayOf(1, 2)))
        assertArrayEquals(intArrayOf(32, 64), pooledModelTargets(intArrayOf(32, 64), intArrayOf(0, 0)))
    }

    @Test
    fun pastTheCap_onlyUnusedModelsAreGivenBack_andNeverOneATrainNeeds() {
        // 96 commuters were drawn once; now 96 expresses are: the commuters' models go.
        val targets = pooledModelTargets(intArrayOf(0, 96), intArrayOf(96, 0))
        assertArrayEquals(intArrayOf(96, 32), targets)
        assertEquals(MAX_POOLED_TRAIN_MODELS, targets.sum())
        // The step's rounding is given back before a model in use.
        assertArrayEquals(intArrayOf(64, 64), pooledModelTargets(intArrayOf(64, 60), intArrayOf(64, 61)).also {
            assertTrue(it[1] >= 61)
        })
        val tight = pooledModelTargets(intArrayOf(70, 50), intArrayOf(70, 58))
        assertArrayEquals(intArrayOf(70, 58), tight)
    }

    @Test
    fun whateverTheFramesNeed_theKeptModelsCoverThem_withinTheCap() {
        val random = Random(96L)
        var pooled = intArrayOf(0, 0)
        repeat(2_000) {
            val drawn = random.nextInt(MAX_DRAWN_TRAINS + 1)
            val express = random.nextInt(drawn + 1)
            val needed = intArrayOf(express, drawn - express)
            val targets = pooledModelTargets(pooled, needed)
            assertTrue("a train without a model", targets[0] >= needed[0] && targets[1] >= needed[1])
            assertTrue("more models than the cap: ${targets.sum()}", targets.sum() <= MAX_POOLED_TRAIN_MODELS)
            pooled = targets
        }
    }

    @Test
    fun noFrameMakesMoreThanAFewModels_andTheNextFramesMakeTheRest() {
        // 96 trains at once (a cold start into a large game): 16 a frame, both kinds served.
        val needed = intArrayOf(32, 64)
        var pooled = intArrayOf(0, 0)
        var frames = 0
        while (pooled[0] < needed[0] || pooled[1] < needed[1]) {
            val next = pooledModelTargets(pooled, needed, maxNew = TRAIN_MODELS_MADE_PER_FRAME)
            val made = (next[0] - pooled[0]) + (next[1] - pooled[1])
            assertTrue("a frame made $made", made in 1..TRAIN_MODELS_MADE_PER_FRAME)
            if (frames == 0) assertArrayEquals("each kind gets its share", intArrayOf(8, 8), next)
            pooled = next
            frames += 1
            assertTrue("never done", frames < 50)
        }
        assertEquals(6, frames)
        assertArrayEquals(intArrayOf(32, 64), pooled)
        // One kind only: all of the frame's share goes to it.
        assertArrayEquals(intArrayOf(0, 16), pooledModelTargets(intArrayOf(0, 0), intArrayOf(0, 40), maxNew = 16))
        // Fewer wanted than the share: all made at once, rounded to the step as ever.
        assertArrayEquals(intArrayOf(8, 8), pooledModelTargets(intArrayOf(0, 0), intArrayOf(3, 5), maxNew = 16))
        // Giving back is not held up by the pace: the cap holds on the very frame.
        val swapped = pooledModelTargets(intArrayOf(0, 128), intArrayOf(96, 0), maxNew = 16)
        assertArrayEquals(intArrayOf(16, 32), swapped)
        assertEquals(0, pooledModelTargets(intArrayOf(0, 0), intArrayOf(9, 9), maxNew = 0).sum())
    }

    @Test
    fun theMapDrawsThroughTheBudget_andMakesNoModelsUpFront() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertFalse(map.contains("MAX_LIVE_TRAINS"))
        assertFalse(map.contains("repeat(MAX_"))
        assertTrue(map.contains("private val trainBudget = TrainRenderBudget()"))
        assertTrue(map.contains("val range = trainDrawRangeMetres(distance, pitchDeg)"))
        assertTrue(map.contains("trainBudget.select(frame.trains3d, trainRows, followedRow, targetX.toFloat(), targetZ.toFloat(), range)"))
        assertTrue(map.contains("pooledModelTargets(pooled, liveNeeded, maxNew = TRAIN_MODELS_MADE_PER_FRAME)"))
        // The camera follows the followed train before its model is asked for.
        val loop = map.substring(map.indexOf("liveUsed.fill(0)"), map.indexOf("// Only the models that drew a train last frame"))
        assertTrue(loop.indexOf("if (row == followedRow)") < loop.indexOf("if (liveUsed[kind] >= pool.size) continue"))
    }
}
