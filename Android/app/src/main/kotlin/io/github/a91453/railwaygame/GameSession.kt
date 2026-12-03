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

/** The world at one moment: the trains as GameCore wrote them ([GameCoreNative.trains]). */
class WorldFrame(
    val seconds: Long,
    val trainCount: Int,
    val trains: DoubleArray,
    /** How long the last tick took through JNI: advancing the world, and reading the trains. */
    val advanceNanos: Long,
    val readNanos: Long,
)

/** How fast game time runs: [tenthsPerTick] tenths of a game second each tenth of a second. */
enum class Speed(val tenthsPerTick: Int) {
    PAUSED(0), X1(1), X10(10), X60(60)
}

sealed interface SessionState {
    data object Loading : SessionState
    class Running(val map: WorldMap) : SessionState
    class Failed(val reason: String) : SessionState
}

/**
 * A game: GameCore's world on a thread of its own, a tick every tenth of a
 * second as on iOS. The world never leaves that thread; the screen reads
 * [state] and [frame].
 */
class GameSession(private val save: () -> ByteArray) {
    private val _state = MutableStateFlow<SessionState>(SessionState.Loading)
    val state: StateFlow<SessionState> = _state
    private val _frame = MutableStateFlow<WorldFrame?>(null)
    val frame: StateFlow<WorldFrame?> = _frame
    private val _speed = MutableStateFlow(Speed.X10)
    val speed: StateFlow<Speed> = _speed

    @Volatile private var closed = false
    @Volatile private var foreground = true

    private val loop = thread(name = "GameCore") { run() }

    fun setSpeed(speed: Speed) {
        _speed.value = speed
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

            var capacity = 64
            var buffer = trainBuffer(capacity)
            var applied: Speed? = null
            var next = System.nanoTime()
            while (!closed) {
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
                    count = GameCoreNative.trains(world, buffer)
                }
                val read = System.nanoTime()
                val trains = DoubleArray(count * GameCoreNative.TRAIN_STRIDE)
                buffer.asDoubleBuffer().get(trains)
                _frame.value = WorldFrame(GameCoreNative.seconds(world), count, trains, advanced - start, read - advanced)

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

    private companion object {
        const val TICK_NANOS = 100_000_000L
    }
}
