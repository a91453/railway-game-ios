package io.github.a91453.railwaygame

import kotlin.math.roundToLong

/**
 * Decision 1419: a followed train is known by its number, never by its row.
 * [GameCoreNative.trains3d] lists the trains on the track, so a row shifts
 * whenever a train is bought, sold, or goes in or out of a depot; the number
 * (the row's first float) is the train's own and stays.
 */

/** The number of the train in row [index] of [trains3d]; [Long.MIN_VALUE], which no train has, when the row is out of bounds or holds no number (decisions 2590, 2609). */
internal fun trainIdAt(trains3d: FloatArray, index: Int): Long {
    val offset = index * GameCoreNative.TRAIN_3D_STRIDE
    if (offset < 0 || offset >= trains3d.size) return Long.MIN_VALUE
    val raw = trains3d[offset]
    return if (raw.isFinite()) raw.roundToLong() else Long.MIN_VALUE
}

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
