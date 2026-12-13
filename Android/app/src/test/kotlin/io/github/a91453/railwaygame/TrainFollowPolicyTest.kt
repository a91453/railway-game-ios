package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Decision 1419: a followed train is found by its number, whatever row it is in. */
class TrainFollowPolicyTest {
    /** A frame's trains as [GameCoreNative.trains3d] writes them: number, x, y, z, yaw, state, cars, pitch. */
    private fun rows(vararg ids: Long): FloatArray {
        val out = FloatArray(ids.size * GameCoreNative.TRAIN_3D_STRIDE)
        ids.forEachIndexed { row, id ->
            val base = row * GameCoreNative.TRAIN_3D_STRIDE
            out[base] = id.toFloat()
            out[base + 1] = id * 10f
            out[base + 6] = 4f
        }
        return out
    }

    private fun xOfFollowed(trains: FloatArray, count: Int, id: Long): Float? {
        val row = trainIndexOf(trains, count, id)
        return if (row < 0) null else trains[row * GameCoreNative.TRAIN_3D_STRIDE + 1]
    }

    @Test
    fun followedTrain_staysTheSameTrain_whenOthersAreAddedRemovedOrReordered() {
        val followed = 7L
        var trains = rows(3, 5, 7, 9)
        assertEquals(2, trainIndexOf(trains, 4, followed))
        assertEquals(70f, xOfFollowed(trains, 4, followed))

        // A train ahead of it was sold: its row moves up, the old row is train 9's now.
        trains = rows(3, 7, 9)
        assertEquals(1, trainIndexOf(trains, 3, followed))
        assertEquals(70f, xOfFollowed(trains, 3, followed))

        // Trains were bought, and one came out of a depot ahead of it.
        trains = rows(1, 3, 5, 7, 9, 11, 12)
        assertEquals(3, trainIndexOf(trains, 7, followed))
        assertEquals(70f, xOfFollowed(trains, 7, followed))

        // Another order altogether.
        trains = rows(12, 9, 7, 1)
        assertEquals(2, trainIndexOf(trains, 4, followed))
        assertEquals(7L, trainIdAt(trains, 2))
    }

    @Test
    fun followedTrainThatLeftTheTrack_isNoRow_neverTheFirstOne() {
        val trains = rows(3, 5, 9)
        assertEquals(-1, trainIndexOf(trains, 3, 7L))
        assertNull(xOfFollowed(trains, 3, 7L))
        assertEquals(-1, trainIndexOf(FloatArray(0), 0, 7L))
        // Fewer trains than the row it once had: no jump to row 0.
        assertEquals(-1, trainIndexOf(rows(3), 1, 7L))
        // Rows past the count are not this frame's.
        assertEquals(-1, trainIndexOf(rows(3, 5, 7), 2, 7L))
        // A count larger than the buffer holds reads only what is there.
        assertEquals(2, trainIndexOf(rows(3, 5, 7), 40, 7L))
        assertEquals(-1, trainIndexOf(rows(3, 5, 7), 40, 8L))
    }

    @Test
    fun trainNumbers_surviveTheFloatTheyTravelIn() {
        val trains = rows(1, 4_096, 1_000_000, 16_777_216)
        assertEquals(listOf(1L, 4_096L, 1_000_000L, 16_777_216L), (0 until 4).map { trainIdAt(trains, it) })
        assertEquals(2, trainIndexOf(trains, 4, 1_000_000L))
    }

    @Test
    fun nextTrain_walksTheListAndWraps_andNeedsNoRowToStartFrom() {
        val trains = rows(3, 5, 7)
        assertEquals(5L, nextTrainId(trains, 3, 3L))
        assertEquals(7L, nextTrainId(trains, 3, 5L))
        assertEquals(3L, nextTrainId(trains, 3, 7L))
        assertEquals(3L, nextTrainId(trains, 3, null))
        // The followed train left the track: the next larger number, else the first.
        assertEquals(7L, nextTrainId(trains, 3, 6L))
        assertEquals(3L, nextTrainId(trains, 3, 8L))
        // Nothing else to go to.
        assertNull(nextTrainId(rows(3), 1, 3L))
        assertEquals(3L, nextTrainId(rows(3), 1, 4L))
        assertNull(nextTrainId(FloatArray(0), 0, 3L))
        assertNull(nextTrainId(FloatArray(0), 0, null))
    }

    @Test
    fun followedTrainPastTheDrawnModels_takesTheLastModel() {
        val slots = 32
        // Not following, or following one of the first rows: the rows in order.
        assertEquals((0 until slots).toList(), (0 until slots).map { drawnTrainIndex(it, slots, -1) })
        assertEquals((0 until slots).toList(), (0 until slots).map { drawnTrainIndex(it, slots, 12) })
        assertEquals(31, drawnTrainIndex(31, slots, 31))
        // Following row 40 of 60: the last model draws it, the others stay.
        assertEquals(40, drawnTrainIndex(31, slots, 40))
        assertEquals(30, drawnTrainIndex(30, slots, 40))
        assertEquals(0, drawnTrainIndex(0, slots, 40))
    }

    @Test
    fun followTracker_keepsTheNumberAcrossFrames() {
        val tracker = FollowedTrainTracker()
        tracker.followTrain(7L)
        assertEquals(7L, tracker.followedTrainId)
        // The train is off the track for a tick: nothing is published in its name, and it is still followed.
        tracker.publishIfMatching(7L, null)
        assertNull(tracker.followedTrain.value)
        assertEquals(7L, tracker.followedTrainId)
    }
}
