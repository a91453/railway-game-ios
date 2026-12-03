package io.github.a91453.railwaygame

import java.nio.ByteBuffer

/**
 * GameCore (Swift) through its C interface: `Sources/GameCoreJNI/GameCoreJNI.c`
 * registers each of these when the library loads, and each calls the `rg_`
 * function of `Sources/GameCoreJNI/include/GameCoreC.h`.
 *
 * A world is a handle; one thread at a time uses it ([GameSession] keeps it
 * on its own thread).
 */
object GameCoreNative {
    /** How many doubles [trains] writes for a train: `RG_TRAIN_STRIDE`. */
    const val TRAIN_STRIDE = 5

    init {
        System.loadLibrary("GameCoreC")
    }

    /** A save file's world. Throws [IllegalArgumentException] with GameCore's reason. */
    @JvmStatic external fun load(save: ByteArray): Long

    @JvmStatic external fun free(world: Long)

    /** Tenths of a game second a tick is: 0 (paused), 1, 10, 60, 600, 1200 or 6000. */
    @JvmStatic external fun setSpeed(world: Long, tenthsPerTick: Int): Boolean

    @JvmStatic external fun advance(world: Long, ticks: Int): Boolean

    /** Game time, in seconds since the game's first midnight. */
    @JvmStatic external fun seconds(world: Long): Long

    /** The middle of the map: longitude, latitude. `null` for a blank map. */
    @JvmStatic external fun anchor(world: Long): DoubleArray?

    /**
     * Writes the trains on the track into [buffer] (direct, in the machine's
     * byte order), [TRAIN_STRIDE] doubles each: number, longitude, latitude,
     * bearing, state. How many trains there are, which may be more than fit.
     */
    @JvmStatic external fun trains(world: Long, buffer: ByteBuffer): Int

    /** Every piece of track: its point count, then each point's longitude and latitude. */
    @JvmStatic external fun tracks(world: Long): DoubleArray

    @JvmStatic external fun stationCount(world: Long): Int

    /**
     * Station [index]'s name in UTF-8; fills [place] with its longitude,
     * latitude and kind (1 station, 2 depot). `null` when there is none.
     */
    @JvmStatic external fun station(world: Long, index: Int, place: DoubleArray): ByteArray?
}
