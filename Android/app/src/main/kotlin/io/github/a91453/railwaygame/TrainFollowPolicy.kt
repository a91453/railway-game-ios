package io.github.a91453.railwaygame

import kotlin.math.roundToLong

/**
 * Decision 1419: a followed train is known by its number, never by its row.
 * [GameCoreNative.trains3d] lists the trains on the track, so a row shifts
 * whenever a train is bought, sold, or goes in or out of a depot; the number
 * (the row's first float) is the train's own and stays.
 */

/** The number of the train in row [index] of [trains3d]. */
internal fun trainIdAt(trains3d: FloatArray, index: Int): Long =
    trains3d[index * GameCoreNative.TRAIN_3D_STRIDE].roundToLong()

/**
 * The row of train [trainId] among the first [count] of [trains3d], or -1
 * when it is not on the track now: never another train's row.
 */
internal fun trainIndexOf(trains3d: FloatArray, count: Int, trainId: Long): Int {
    val rows = minOf(count, trains3d.size / GameCoreNative.TRAIN_3D_STRIDE)
    for (index in 0 until rows) {
        if (trainIdAt(trains3d, index) == trainId) return index
    }
    return -1
}

/**
 * The train to follow after [currentId]: the next row, back to the first
 * after the last. When [currentId] is not listed (it left the track), the
 * first train with a larger number, then the first row. `null` with no train,
 * or when the only train is [currentId] itself.
 */
internal fun nextTrainId(trains3d: FloatArray, count: Int, currentId: Long?): Long? {
    val rows = minOf(count, trains3d.size / GameCoreNative.TRAIN_3D_STRIDE)
    if (rows <= 0) return null
    if (currentId == null) return trainIdAt(trains3d, 0)
    val at = trainIndexOf(trains3d, rows, currentId)
    if (at >= 0) {
        return if (rows == 1) null else trainIdAt(trains3d, (at + 1) % rows)
    }
    for (index in 0 until rows) {
        val id = trainIdAt(trains3d, index)
        if (id > currentId) return id
    }
    return trainIdAt(trains3d, 0)
}

/**
 * Which train row the 3D map draws with model [slot] of its [slots]: the
 * rows in order, but the last model goes to the followed train when its row
 * ([followedIndex], -1 for none) lies past the models, so the camera never
 * follows a train that is not drawn.
 */
internal fun drawnTrainIndex(slot: Int, slots: Int, followedIndex: Int): Int =
    if (slot == slots - 1 && followedIndex >= slots) followedIndex else slot
