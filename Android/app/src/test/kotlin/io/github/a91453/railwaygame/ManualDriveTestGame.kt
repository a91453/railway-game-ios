package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertTrue

/** What GameCore says of a run, out of the samples under `manual-drive/` that it wrote itself (decision 2451). */
internal object ManualDriveSamples {
    const val ISLAND = "v107-full-end-south-island"
    const val CURVES = "v58-curve-speed-limits"

    fun bytes(name: String): ByteArray = requireNotNull(javaClass.getResourceAsStream("/manual-drive/$name.json")) { name }.use { it.readBytes() }

    /** Sample [name] with the numbers of [fields] changed; each is in it once. */
    fun with(name: String, vararg fields: Pair<String, Long>): ByteArray = fields.fold(bytes(name).decodeToString()) { text, (key, value) ->
        val member = Regex("\"$key\":-?\\d+")
        check(member.findAll(text).count() == 1) { "$name: $key" }
        text.replace(member, "\"$key\":$value")
    }.encodeToByteArray()

    fun run(name: String, vararg fields: Pair<String, Long>): ManualDriveTakeOver = requireNotNull(ManualDriveTakeOver.parse(with("take-over-$name", *fields))) { name }
}

/** GameCore without its library: the samples' answers, for the trains as [game]'s save has them. */
internal class ManualDriveTestCore(private val game: ManualDriveTestGame) : ManualDriveCore {
    val settled = ArrayList<DrivenRun>()
    var answer = ManualDriveSamples.bytes("refused")

    /** What is said of the way kept clear: GameCore's NaN is `null`. */
    var clearEnd: Double? = null
    var signals = 0
    var takeOvers = 0

    /** The sample's fields to change, as in another weather or nearer the stop. */
    var changes: (String) -> String = { it }

    override fun canDrive(world: Long, trainId: Long): Boolean = game.trainOf(trainId)?.position != null

    override fun takeOver(world: Long, trainId: Long, assists: Boolean, protects: Boolean): ManualDriveTakeOver? {
        val train = game.trainOf(trainId) ?: return null
        val execution = train.execution as? ServiceDwellExecution.TravellingToStop ?: return null
        takeOvers += 1
        val goesOn = ManualDriveTimetable.goesOnFrom(train, execution.stop)
        val json = ManualDriveSamples.with(
            "take-over-${ManualDriveSamples.ISLAND}", "trainId" to trainId, "atSecond" to game.seconds, "stop" to execution.stop.toLong(),
            "cycle" to execution.cycle, "departureSecond" to requireNotNull(train.times?.departure).seconds,
        ).decodeToString().replace("\"hasMoreStops\":true", "\"hasMoreStops\":$goesOn").replace(
            Regex("\"nextDepartureSecond\":\\d+"),
            "\"nextDepartureSecond\":${if (goesOn) ManualDriveTimetable.leaves(train, execution.stop, execution.cycle) else null}",
        ).replace("\"assists\":true", "\"assists\":$assists").replace("\"protects\":true", "\"protects\":$protects")
        return ManualDriveTakeOver.parse(changes(json).encodeToByteArray())
    }

    override fun clearEnd(world: Long, run: ManualDriveTakeOver): Double? {
        signals += 1
        return clearEnd
    }

    override fun settle(world: Long, run: DrivenRun): ManualDriveSettleAnswer? {
        settled += run
        return ManualDriveSettleAnswer.parse(answer)
    }

    override fun hud(world: Long, trainId: Long): DriverHudFacts? {
        val train = game.trainOf(trainId) ?: return null
        // As `DriverReadout` has a train whose service is over: no stop, and nothing to say of one.
        val execution = train.execution ?: return DriverHudFacts.parse(
            ManualDriveSamples.with("hud-${ManualDriveSamples.ISLAND}", "trainId" to trainId).decodeToString()
                .replace("\"place\":\"next\"", "\"place\":null").replace("\"stationId\":3", "\"stationId\":null").replace("\"黃竹坑\"", "null").encodeToByteArray(),
        )
        val station = train.timetable[execution.stop].station.rawValue
        val place = if (execution is ServiceDwellExecution.WaitingAtStop) "at" else "next"
        val json = ManualDriveSamples.with("hud-${ManualDriveSamples.ISLAND}", "trainId" to trainId, "stationId" to station).decodeToString()
        return DriverHudFacts.parse(json.replace("\"place\":\"next\"", "\"place\":\"$place\"").replace("黃竹坑", game.stationName(station)).encodeToByteArray())
    }
}

/** A game standing at one save: its train is drawn at the scene's origin, and time passes as it is told to. */
internal class ManualDriveTestGame(save: ByteArray, private val train: Long) : ManualDrivePort {
    var save: ByteArray = save
        set(value) {
            field = value
            trains.clear()
        }
    private val trains = HashMap<Long, Train?>()
    private val world = MiniJson.parseObject(save)!!.obj("world")!!
    private val names = world.objects("stations")!!.associate { it.long("id")!! to it.string("name")!! }
    var seconds = world.obj("clock")!!.long("now")!!
        private set
    val core = ManualDriveTestCore(this)
    private val desk = ManualDriveDesk(core)
    override val frame = MutableStateFlow<WorldFrame?>(null)
    override val followedTrain = MutableStateFlow<TrainFollowState?>(null)
    override val speed = MutableStateFlow(Speed.X10)
    val counted get() = core.settled
    var counting: CompletableDeferred<Unit>? = null
    var looks = 0
    var saves = 0

    /** How many of the next questions get no answer. */
    var silent = 0
    val asked = ArrayList<Long>()

    init {
        tell()
    }

    fun trainOf(id: Long): Train? = trains.getOrPut(id) { ManualDriveTimetable.trainOf(save, id) }

    fun stationName(id: Long): String = names.getValue(id)

    fun tell(seconds: Long = this.seconds, state: Int = 1, next: Int = 7, waits: Boolean = false, id: Long = train, line: Int = 0, at: Int = -1) {
        this.seconds = seconds
        val row = FloatArray(GameCoreNative.TRAIN_3D_STRIDE * 2)
        row[0] = 4_000f
        row[GameCoreNative.TRAIN_3D_STRIDE] = id.toFloat()
        row[GameCoreNative.TRAIN_3D_STRIDE + 5] = state.toFloat()
        frame.value = WorldFrame(seconds, 0.0, FloatArray(0), 1, 2, DoubleArray(0), 2, row, 0, 0)
        followedTrain.value = TrainFollowState(id, 0.0, 0.0, 0.0, 0.0, 90.0, 40.0, state, line, at, next, seconds + 60, 0, 3, 20.0, waits, canDriveByHand = true)
    }

    /** The game a little later, seconds after the last, so that it is worth another look. */
    fun later(next: Int = 7, state: Int = 1, waits: Boolean = false, at: Int = -1, by: Long = 5) = tell(seconds + by, state, next, waits, at = at)

    override fun setSpeed(speed: Speed) {
        this.speed.value = speed
    }

    override fun follow(trainId: Long) {
        asked += trainId
    }

    private fun <T> answer(ask: () -> T): T? {
        if (silent <= 0) return ask()
        silent -= 1
        return null
    }

    override suspend fun look(trainId: Long, assists: Boolean, wantsRun: Boolean): ManualDriveLook? {
        looks += 1
        return answer { desk.look(WORLD, trainId, assists, wantsRun) }
    }

    override suspend fun signal(run: ManualDriveTakeOver): ManualDriveSignal? = answer { desk.signal(WORLD, run) }

    override suspend fun save(): ByteArray? {
        saves += 1
        return answer { save }
    }

    override suspend fun settle(run: DrivenRun): ManualDriveSettleAnswer? {
        counting?.await()
        return desk.settle(WORLD, run)
    }

    override suspend fun <T> away(work: suspend () -> T): T = work()

    private companion object {
        const val WORLD = 1L
    }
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
