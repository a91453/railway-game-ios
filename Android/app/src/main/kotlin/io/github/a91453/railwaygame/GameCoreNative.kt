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
    /** How many floats [trains3d] writes for a train: `RG_TRAIN_3D_STRIDE`. */
    const val TRAIN_3D_STRIDE = 8
    /** Byte stride of one Filament-ready vertex from [sceneMeshCopy]: `RG_VERTEX_3D_BYTES`. */
    const val VERTEX_3D_BYTES = 36
    /** Float count written by [lighting3d]: `RG_LIGHTING_3D_FLOATS`. */
    const val LIGHTING_3D_FLOATS = 32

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

    /** Simulation time of day in seconds since midnight `[0, 86400)`, including sub-second tenths. */
    @JvmStatic external fun timeOfDay(world: Long): Double

    /** Writes [LIGHTING_3D_FLOATS] floats of solar, ambient hemisphere, sky/fog, night and colour-grade state into [out]. */
    @JvmStatic external fun lighting3d(world: Long, out: FloatArray): Boolean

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

    /**
     * Decision 1184 (Android Spike 3): writes trains in 3D scene metres into
     * [buffer] (direct, native byte order), [TRAIN_3D_STRIDE] floats each:
     * id, x (east), y (up), z (south), yawRadians, state, cars, carPitchMetres.
     */
    @JvmStatic external fun trains3d(world: Long, buffer: ByteBuffer): Int

    /**
     * Builds (or reuses cached) static 3D Taipei/corridor scene mesh centred at
     * ([centerX], [centerZ]) with detail [radius] metres, returning
     * `[vertexCount, indexCount]`.
     */
    const val ECONOMY_SUMMARY_STRIDE = 16
    const val LINE_INFO_STRIDE = 20
    const val LINE_STOP_STRIDE = 6
    const val STATION_DETAIL_STRIDE = 16
    const val STATION_ARRIVAL_STRIDE = 8

    @JvmStatic external fun sceneMeshCounts(world: Long, centerX: Float, centerZ: Float, radius: Float): IntArray?

    /**
     * Copies the cached 3D scene mesh into direct [vertices] (`36 B × vertexCount`)
     * and [indices] (`4 B × indexCount`) buffers.
     */
    @JvmStatic external fun sceneMeshCopy(
        world: Long, centerX: Float, centerZ: Float, radius: Float,
        vertices: ByteBuffer, indices: ByteBuffer,
    ): Boolean

    @JvmStatic external fun economySummary(world: Long): LongArray?
    @JvmStatic external fun stationsScenePos(world: Long): FloatArray?
    @JvmStatic external fun lineCount(world: Long): Int
    @JvmStatic external fun lineInfo(world: Long, index: Int, outMetrics: LongArray): ByteArray?
    @JvmStatic external fun lineStops(world: Long, lineIndex: Int): LongArray?
    @JvmStatic external fun stationDetail(
        world: Long,
        stationIndex: Int,
        outMetrics: LongArray,
        outSceneXyz: FloatArray?,
    ): Boolean
    @JvmStatic external fun stationLines(world: Long, stationIndex: Int): IntArray?
    @JvmStatic external fun stationArrivals(world: Long, stationIndex: Int, maxArrivals: Int): LongArray?
}
