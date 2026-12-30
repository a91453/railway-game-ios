package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertTrue

/** A game standing at one save: its train is drawn at the scene's origin, and time passes as it is told to. */
internal class ManualDriveTestGame(var save: ByteArray, private val train: Long) : ManualDrivePort {
    private var seconds = MiniJson.parseObject(save)!!.obj("world")!!.obj("clock")!!.long("now")!!
    override val frame = MutableStateFlow<WorldFrame?>(null)
    override val followedTrain = MutableStateFlow<TrainFollowState?>(null)
    override val speed = MutableStateFlow(Speed.X10)
    val counted = ArrayList<DrivenRun>()
    var answer: DrivenRunSettlement? = null
    var counting: CompletableDeferred<Unit>? = null
    var snapshots = 0

    /** How many of the next snapshots get no answer. */
    var silent = 0
    val asked = ArrayList<Long>()

    init {
        tell()
    }

    fun tell(seconds: Long = this.seconds, state: Int = 1, next: Int = 7, waits: Boolean = false, id: Long = train, line: Int = 0, at: Int = -1) {
        this.seconds = seconds
        val row = FloatArray(GameCoreNative.TRAIN_3D_STRIDE * 2)
        row[0] = 4_000f
        row[GameCoreNative.TRAIN_3D_STRIDE] = id.toFloat()
        row[GameCoreNative.TRAIN_3D_STRIDE + 5] = state.toFloat()
        frame.value = WorldFrame(seconds, 0.0, FloatArray(0), 1, 2, DoubleArray(0), 2, row, 0, 0)
        followedTrain.value = TrainFollowState(id, 0.0, 0.0, 0.0, 0.0, 90.0, 40.0, state, line, at, next, seconds + 60, 0, 3, 20.0, waits)
    }

    /** The game a little later, seconds after the last, so that it is worth another look. */
    fun later(next: Int = 7, state: Int = 1, waits: Boolean = false, at: Int = -1, by: Long = 5) = tell(seconds + by, state, next, waits, at = at)

    override fun setSpeed(speed: Speed) {
        this.speed.value = speed
    }

    override fun follow(trainId: Long) {
        asked += trainId
    }

    override suspend fun snapshot(trainId: Long): ManualDriveSnapshot? {
        snapshots += 1
        if (silent > 0) {
            silent -= 1
            return null
        }
        return ManualDriveSnapshot(save, 0.0, 0.0)
    }

    override suspend fun settle(run: DrivenRun): DrivenRunSettlement? {
        counting?.await()
        counted += run
        return answer
    }

    override suspend fun <T> away(work: () -> T): T = work()
}

/** The screen's clock, and a driver who reads the figures. */
internal class ManualDriveTestClock {
    private var nanos = 1_000_000_000L

    fun pass(drive: ManualDriveController, seconds: Double) {
        nanos += (seconds * 1e9).toLong()
        drive.step(nanos)
    }

    /** Drives to the stop, by the figures the player reads; [frame] is asked after every step. */
    fun driveToTheStop(drive: ManualDriveController, frame: () -> Unit = {}) {
        val reading: () -> Reading = { requireNotNull(drive.state.value).reading }
        var steps = 0
        while (reading().phase == Reading.Phase.DRIVING) {
            val now = reading()
            val metres = (now.remainingTenths ?: 0) / 10.0
            val speed = now.speed / 3.6
            val limit = now.limit ?: 90
            drive.setNotch(
                when {
                    // The assist brings it in from where it can.
                    speed > 0.5 && speed * speed / (2 * 0.55) > metres -> Notch(-4)
                    now.protection != null || now.speed > limit - 4 -> Notch(-1)
                    now.speed < limit - 12 -> Notch.FULL_POWER
                    else -> Notch.NEUTRAL
                },
            )
            pass(drive, 0.1)
            frame()
            steps += 1
            assertTrue("no end to it: $now", steps < 20_000)
        }
    }
}

/** That [path] is still, but for its comments and spacing, the Swift source the Kotlin was carried over from. */
internal fun assertSwiftSource(path: String, expected: String) {
    val bare = StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
    val hash = java.security.MessageDigest.getInstance("SHA-256").digest(bare.encodeToByteArray()).joinToString("") { "%02x".format(it) }
    org.junit.Assert.assertEquals("$path changed: carry the change over to Kotlin, then update this lock", expected, hash)
}
