package io.github.a91453.railwaygame

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

/** A station of the loaded world. */
class StationPlace(val name: String, val longitude: Double, val latitude: Double, val isDepot: Boolean)

/** What does not change while the game runs: where the map is, the track and the stations. */
class WorldMap(val longitude: Double, val latitude: Double, val tracks: DoubleArray, val stations: List<StationPlace>)

/** The world at one moment: the trains as GameCore wrote them ([GameCoreNative.trains] and [GameCoreNative.trains3d]). */
class WorldFrame(
    val seconds: Long,
    val timeOfDaySeconds: Double,
    val lighting3d: FloatArray,
    val tenthsPerTick: Int,
    val trainCount: Int,
    val trains: DoubleArray,
    val train3dCount: Int,
    val trains3d: FloatArray,
    /** How long the last tick took through JNI: advancing the world, and reading the trains. */
    val advanceNanos: Long,
    val readNanos: Long,
)

/** Static 3D scene mesh built by GameCoreC around ([centerX], [centerZ]), ready for Filament. */
class Scene3DMeshData(
    val vertexCount: Int,
    val indexCount: Int,
    val vertices: ByteBuffer,
    val indices: ByteBuffer,
    val centerX: Float,
    val centerZ: Float,
    val buildNanos: Long,
)

/** How fast game time runs: [tenthsPerTick] tenths of a game second each tenth of a second. */
enum class Speed(val tenthsPerTick: Int) {
    PAUSED(0), X1(1), X10(10), X60(60), X600(600)
}

sealed interface SessionState {
    data object Loading : SessionState
    class Running(val map: WorldMap) : SessionState
    class Failed(val reason: String) : SessionState
}

/**
 * A game: GameCore's world on a thread of its own, a tick every tenth of a
 * second as on iOS. The world never leaves that thread; the screen reads
 * [state], [frame] and [scene3d].
 */
class GameSession(
    private val save: () -> ByteArray,
    initialSpeed: Speed = Speed.X10,
    private val initialAdvanceTicks: Int = 0,
) {
    private val _state = MutableStateFlow<SessionState>(SessionState.Loading)
    val state: StateFlow<SessionState> = _state
    private val _frame = MutableStateFlow<WorldFrame?>(null)
    val frame: StateFlow<WorldFrame?> = _frame
    private val _speed = MutableStateFlow(initialSpeed)
    val speed: StateFlow<Speed> = _speed
    private val _scene3d = MutableStateFlow<Scene3DMeshData?>(null)
    val scene3d: StateFlow<Scene3DMeshData?> = _scene3d

    private class Scene3DRequest(val centerX: Float, val centerZ: Float, val radius: Float)

    @Volatile private var closed = false
    @Volatile private var foreground = true
    @Volatile private var pendingScene3D: Scene3DRequest? = Scene3DRequest(0f, 0f, 6500f)

    private val loop = thread(name = "GameCore") { run() }

    fun setSpeed(speed: Speed) {
        _speed.value = speed
    }

    /** Schedules a rebuild of the static 3D corridor mesh around ([centerX], [centerZ]) on the GameCore thread. */
    fun requestScene3D(centerX: Float, centerZ: Float, radius: Float = 6500f) {
        pendingScene3D = Scene3DRequest(centerX, centerZ, radius)
    }

    /** The app left the screen or came back: game time stands still meanwhile. */
    fun setForeground(foreground: Boolean) {
        this.foreground = foreground
    }

    fun close() {
        closed = true
        loop.interrupt()
    }

    private fun run() {
        val world = try {
            GameCoreNative.load(save())
        } catch (failure: Exception) {
            _state.value = SessionState.Failed(failure.message ?: failure.toString())
            return
        } catch (failure: UnsatisfiedLinkError) {
            _state.value = SessionState.Failed(failure.message ?: failure.toString())
            return
        }
        try {
            val anchor = GameCoreNative.anchor(world)
            if (anchor == null) {
                _state.value = SessionState.Failed("The save has no place on the Earth.")
                return
            }
            _state.value = SessionState.Running(WorldMap(anchor[0], anchor[1], GameCoreNative.tracks(world), stations(world)))

            pendingScene3D?.let { req ->
                pendingScene3D = null
                buildScene3D(world, req)?.let { _scene3d.value = it }
            }

            if (initialAdvanceTicks > 0) {
                GameCoreNative.setSpeed(world, 6000)
                GameCoreNative.advance(world, initialAdvanceTicks)
            }

            var capacity = 64
            var buffer = trainBuffer(capacity)
            var buffer3d = train3dBuffer(capacity)
            val lightingBuf = FloatArray(GameCoreNative.LIGHTING_3D_FLOATS)
            var applied: Speed? = null
            var next = System.nanoTime()
            while (!closed) {
                pendingScene3D?.let { req ->
                    pendingScene3D = null
                    buildScene3D(world, req)?.let { _scene3d.value = it }
                }

                val speed = _speed.value
                if (speed != applied) {
                    GameCoreNative.setSpeed(world, speed.tenthsPerTick)
                    applied = speed
                }
                val start = System.nanoTime()
                if (foreground && speed != Speed.PAUSED) GameCoreNative.advance(world, 1)
                val advanced = System.nanoTime()
                var count = GameCoreNative.trains(world, buffer)
                if (count > capacity) {
                    capacity = count * 2
                    buffer = trainBuffer(capacity)
                    buffer3d = train3dBuffer(capacity)
                    count = GameCoreNative.trains(world, buffer)
                }
                val count3d = GameCoreNative.trains3d(world, buffer3d)
                val read = System.nanoTime()
                val trains = DoubleArray(count * GameCoreNative.TRAIN_STRIDE)
                buffer.asDoubleBuffer().get(trains)
                val safe3d = minOf(count3d, capacity)
                val trains3d = FloatArray(safe3d * GameCoreNative.TRAIN_3D_STRIDE)
                buffer3d.asFloatBuffer().get(trains3d)
                val tod = GameCoreNative.timeOfDay(world)
                GameCoreNative.lighting3d(world, lightingBuf)
                _frame.value = WorldFrame(
                    seconds = GameCoreNative.seconds(world),
                    timeOfDaySeconds = tod,
                    lighting3d = lightingBuf.copyOf(),
                    tenthsPerTick = speed.tenthsPerTick,
                    trainCount = count,
                    trains = trains,
                    train3dCount = safe3d,
                    trains3d = trains3d,
                    advanceNanos = advanced - start,
                    readNanos = read - advanced,
                )

                // A tick every tenth of a second; a slow tick does not pile up more.
                next = maxOf(next + TICK_NANOS, System.nanoTime())
                val wait = next - System.nanoTime()
                if (wait > 0) Thread.sleep(wait / 1_000_000, (wait % 1_000_000).toInt())
            }
        } catch (_: InterruptedException) {
            // Closed.
        } finally {
            GameCoreNative.free(world)
        }
    }

    private fun buildScene3D(world: Long, req: Scene3DRequest): Scene3DMeshData? {
        val t0 = System.nanoTime()
        val counts = GameCoreNative.sceneMeshCounts(world, req.centerX, req.centerZ, req.radius) ?: return null
        val vCount = counts[0]
        val iCount = counts[1]
        if (vCount <= 0 || iCount <= 0) return null
        val vertices = ByteBuffer.allocateDirect(vCount * GameCoreNative.VERTEX_3D_BYTES).order(ByteOrder.nativeOrder())
        val indices = ByteBuffer.allocateDirect(iCount * Int.SIZE_BYTES).order(ByteOrder.nativeOrder())
        if (!GameCoreNative.sceneMeshCopy(world, req.centerX, req.centerZ, req.radius, vertices, indices)) return null
        val elapsed = System.nanoTime() - t0
        return Scene3DMeshData(vCount, iCount, vertices, indices, req.centerX, req.centerZ, elapsed)
    }

    private fun stations(world: Long): List<StationPlace> {
        val place = DoubleArray(3)
        return (0 until GameCoreNative.stationCount(world)).mapNotNull { index ->
            GameCoreNative.station(world, index, place)?.let { name ->
                StationPlace(String(name, Charsets.UTF_8), place[0], place[1], isDepot = place[2] == 2.0)
            }
        }
    }

    private fun trainBuffer(trains: Int): ByteBuffer =
        ByteBuffer.allocateDirect(trains * GameCoreNative.TRAIN_STRIDE * Double.SIZE_BYTES).order(ByteOrder.nativeOrder())

    private fun train3dBuffer(trains: Int): ByteBuffer =
        ByteBuffer.allocateDirect(trains * GameCoreNative.TRAIN_3D_STRIDE * Float.SIZE_BYTES).order(ByteOrder.nativeOrder())

    private companion object {
        const val TICK_NANOS = 100_000_000L
    }
}
