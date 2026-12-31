package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveEngine.Drive
import io.github.a91453.railwaygame.QuadVehiclePoseEngine.Point3D
import kotlin.math.min

/*
 * Decision 2451: what GameCore says of a run driven by hand, through `Sources/GameCoreC/ManualDriveBridge.swift`,
 * read into typed Kotlin and handed to the rules already here ([ManualDriveEngine], [DrivenRunEngine]'s
 * [DrivenRun]). GameCore reads the track, the limits, the timetable and the signals and settles the run; the train
 * itself moves here, every frame. The JSON is of whole numbers ([MiniJson]): lengths in micrometres, of which a
 * world unit is exactly 15,625. Whatever does not read as it should is `null`, never an exception.
 */

private const val MILLION = 1_000_000.0

/** The members [read] asks for, or `null` when the bytes are not that JSON. */
private fun <T> reading(json: ByteArray?, read: (MultiRegionJsonObject) -> T): T? = try {
    MiniJson.parseObject(json)?.let(::MultiRegionJsonObject)?.takeIf { it.long("schema") == 1L }?.let(read)
} catch (_: MultiRegionDecodingException) {
    null
}

private fun MultiRegionJsonObject.optionalLong(key: String): Long? = optional(key)?.let(MultiRegionJson::asLong)

private fun MultiRegionJsonObject.optionalText(key: String): String? = optional(key)?.let(MultiRegionJson::asText)

private fun MultiRegionJsonObject.metres(key: String): Double = long(key) / MILLION

/** A run taken over at [atSecond] as GameCore read it (`rg_manual_drive_take_over`). Metres are from the take-over. */
internal class ManualDriveTakeOver private constructor(
    val trainId: Long,
    val lineId: Long?,
    val atSecond: Long,
    /** The game second the train left its last stop at, which tells one leg from the next. */
    val departureSecond: Long?,
    /** The stop driven to and the trip, for [GameCoreNative.manualDriveClearEnd]. */
    val stop: Int,
    val cycle: Long,
    /** Decision 2511: whether the train's service goes on from [stop]; `null` when it is not told (JSON from before the decision). */
    val hasMoreStops: Boolean?,
    /** The game second the timetable has it leave [stop] at; `null` where its service ends, and when it is not told. */
    val nextDepartureSecond: Long?,
    val assists: Boolean,
    val protects: Boolean,
    val trainType: TrainType?,
    val performance: TrainPerformance,
    val cars: Int,
    val carPitchMetres: Double,
    val lengthMetres: Double,
    /** m/s. */
    val speed: Double,
    /** World units, tail end first. */
    val points: List<WorldCoordinate>,
    /** How far along the track each point is, and the head was. */
    val distances: List<Double>,
    val originMetres: Double,
    val scene: ManualDriveScene,
    val stopMetres: Double,
    val bridges: List<ClosedFloatingPointRange<Double>>,
    val tunnels: List<ClosedFloatingPointRange<Double>>,
    /** The tunnels the cars behind the head are in: up to 0, the head. */
    val tunnelsBehind: List<ClosedFloatingPointRange<Double>>,
    val surfaces: List<ClosedFloatingPointRange<Double>>,
    val turnouts: List<Double>,
    val limits: List<ManualDriveEngine.Limit>,
    val grades: List<Double>,
    val rail: ManualDriveEngine.Rail,
    val scheduledSeconds: Long,
    /** The timetable's train in each second to its arrival, m/s. */
    val timetableSpeeds: List<Double>,
    /** Where the track kept clear ends; `null` when it is clear to the stop. */
    val clearEndMetres: Double?,
) {
    val train: ManualDriveEngine.Train = ManualDriveEngine.Train.of(performance, trainType)

    /** The track to stand the train along. */
    val track: ManualDriveTrack = run {
        val units = ManualDriveTrack.UNITS
        val origin = originMetres * units
        ManualDriveTrack(points.map(::Point3D), origin, (tunnelsBehind + tunnels).map { origin + it.start * units..origin + it.endInclusive * units })
    }

    /** The way to the stop, with the time the timetable is put back by (`ManualDriveRun.takeOver`). */
    fun course(): ManualDriveEngine.Course {
        val timetable = ManualDriveEngine.Course(
            stop = stopMetres, limits = limits, scheduled = scheduledSeconds.toDouble(), grades = grades, rail = rail,
        )
        return timetable.copy(scheduled = timetable.scheduled + ManualDriveEngine.allowance(train, timetable, timetableSpeeds))
    }

    /** What the driving rules, which are not GameCore's, make of it. */
    sealed interface Start {
        class Taken(val drive: Drive) : Start

        /** Faster than it could still be stopped from by hand; it may not be a moment later. */
        data object TooFast : Start
    }

    fun start(): Start {
        val drive = Drive(train = train, course = course(), speed = speed, assists = assists, protects = protects)
        val allowed = drive.pattern()
        if (allowed != null && drive.speed > allowed.speed) return Start.TooFast
        drive.setSignal(clearEndMetres)
        return Start.Taken(drive)
    }

    /**
     * [cars], as GameCore stands them now, stood along [track] instead with the head at [head]: each its
     * pitch long less half a gap at either end, the first half a car ahead of the head. A car's lean is left
     * out: it is the track's where the world's own train is.
     */
    fun stand(cars: List<CarPose3DV1>, head: Double): List<CarPose3DV1> {
        return cars.map { car ->
            val (front, back) = ends(car.carIndex, head)
            val a = track.at(front)
            val b = track.at(back)
            val hidden = listOf(front, back).count(track::isInTunnel)
            car.copy(
                tunnelVisibilityRaw = when (hidden) {
                    0 -> TunnelVisibility.VISIBLE
                    1 -> TunnelVisibility.PARTIAL
                    else -> TunnelVisibility.HIDDEN
                }.rawValue,
                flags = car.flags and (1 shl CarPose3DV1.CANT_SPAN_SHIFT) - 1,
                frontX = scene.x(a).toFloat(), frontY = scene.y(a).toFloat(), frontZ = scene.z(a).toFloat(),
                backX = scene.x(b).toFloat(), backY = scene.y(b).toFloat(), backZ = scene.z(b).toFloat(),
            )
        }
    }

    /** Where car [index]'s two ends are along [track] with the head at [head], the one ahead first. */
    fun ends(index: Int, head: Double): Pair<Double, Double> {
        val pitch = carPitchMetres * ManualDriveTrack.UNITS
        val trim = min(CAR_GAP, pitch / 2) / 2
        val front = head + pitch / 2 - index * pitch - trim
        return front to front + 2 * trim - pitch
    }

    companion object {
        /** GameCore's `DrivenRunTakeOver.shortestMetres`: with less of it left a run is not taken over. */
        const val SHORTEST_METRES: Int = 300

        /** `QuadCarPoseStream.defaultGap`, world units. */
        private const val CAR_GAP = 0.6 * ManualDriveTrack.UNITS

        fun parse(json: ByteArray?): ManualDriveTakeOver? = reading(json) { it.read() }

        private fun MultiRegionJsonObject.metresList(key: String): List<Double> = longs(key).map { it / MILLION }

        private fun MultiRegionJsonObject.spans(key: String): List<ClosedFloatingPointRange<Double>> = list(key) { span ->
            val ends = MultiRegionJson.list(span, MultiRegionJson::asLong)
            demand(ends.size == 2 && ends[0] <= ends[1]) { key }
            ends[0] / MILLION..ends[1] / MILLION
        }

        private fun demand(holds: Boolean, what: () -> String) {
            if (!holds) throw MultiRegionDecodingException("\"${what()}\" is not what a run has.")
        }

        private fun MultiRegionJsonObject.read(): ManualDriveTakeOver {
            val numbers = longs("points")
            demand(numbers.size >= 6 && numbers.size % 3 == 0) { "points" }
            val points = numbers.chunked(3) { (x, y, z) -> WorldCoordinate(x, y, z) }
            val distances = metresList("distanceMicrometres")
            demand(distances.size == points.size && distances.zipWithNext().all { (a, b) -> a < b }) { "distanceMicrometres" }
            demand(long("gradeStepMicrometres") == (ManualDriveEngine.GRADE_STEP_METRES * MILLION).toLong()) { "gradeStepMicrometres" }
            val scene = longs("sceneOriginMicrometres")
            demand(scene.size == 2) { "sceneOriginMicrometres" }
            val unit = MILLION / ManualDriveTrack.UNITS
            val type = optionalText("trainType")
            val rail = text("rail")
            return ManualDriveTakeOver(
                trainId = long("trainId"),
                lineId = optionalLong("lineId"),
                atSecond = long("atSecond"),
                departureSecond = optionalLong("departureSecond"),
                stop = int("stop"),
                cycle = long("cycle"),
                hasMoreStops = optional("hasMoreStops")?.let { bool("hasMoreStops") },
                nextDepartureSecond = optionalLong("nextDepartureSecond"),
                assists = bool("assists"),
                protects = bool("protects"),
                trainType = type?.let { TrainType.fromRawValue(it) ?: throw MultiRegionDecodingException("No train type has the code $it.") },
                performance = TrainPerformance.fromJson(value("performance")),
                cars = int("cars"),
                carPitchMetres = metres("carPitchMicrometres"),
                lengthMetres = metres("lengthMicrometres"),
                speed = metres("speedMicrometresPerSecond"),
                points = points,
                distances = distances,
                originMetres = metres("originMicrometres"),
                scene = ManualDriveScene(scene[0] / unit, scene[1] / unit),
                stopMetres = metres("stopMicrometres"),
                bridges = spans("bridges"),
                tunnels = spans("tunnels"),
                tunnelsBehind = spans("tunnelsBehind"),
                surfaces = spans("surfaces"),
                turnouts = metresList("turnouts"),
                limits = list("limits") {
                    val limit = MultiRegionJsonObject(it)
                    ManualDriveEngine.Limit(limit.metres("startMicrometres"), limit.metres("endMicrometres"), limit.long("speedKmh") / 3.6)
                },
                grades = longs("gradeBillionths").map { it / 1e9 },
                rail = ManualDriveEngine.Rail.entries.firstOrNull { it.name.lowercase() == rail }
                    ?: throw MultiRegionDecodingException("\"$rail\" is no rail."),
                scheduledSeconds = long("scheduledSeconds"),
                timetableSpeeds = metresList("timetableMicrometresPerSecond"),
                clearEndMetres = optionalLong("clearEndMicrometres")?.let { it / MILLION },
            )
        }
    }
}

/** What GameCore made of a run told to it (`rg_settle_driven_run`). */
internal sealed interface ManualDriveSettleAnswer {
    data class Settled(val settlement: DrivenRunSettlement) : ManualDriveSettleAnswer

    /** It is not counted, and is not to be told again: its marks are shown and nothing more. */
    data class Refused(val reason: Reason) : ManualDriveSettleAnswer

    enum class Reason(override val rawValue: String) : MultiRegionRawValue {
        UNKNOWN_TRAIN("unknownTrain"),

        /** Figures no run has, a train that runs no timetable, or a run too soon after the last. */
        INVALID_DRIVEN_RUN("invalidDrivenRun"),
        UNREADABLE("unreadable"),
    }

    companion object {
        fun parse(json: ByteArray?): ManualDriveSettleAnswer? = reading(json) { it.read() }

        private fun MultiRegionJsonObject.read(): ManualDriveSettleAnswer {
            if (!bool("isSettled")) return Refused(enum<Reason>("reason"))
            val marks = MultiRegionJsonObject(value("marks"))
            val record = MultiRegionJsonObject(value("record"))
            return Settled(
                DrivenRunSettlement(
                    marks = DrivenRun.Marks(marks.long("position"), marks.long("time"), marks.long("handling")),
                    riders = long("riders"),
                    bonus = Money(long("bonusCents")),
                    keepsAccounts = bool("keepsAccounts"),
                    isBest = bool("isBest"),
                    isCapped = bool("isCapped"),
                    record = DrivingRecord(
                        runs = record.long("runs"), arrivals = record.long("arrivals"), best = record.long("best"),
                        earned = Money(record.long("earnedCents")), last = record.long("last"), assisted = record.long("assisted"),
                    ),
                ),
            )
        }
    }
}

/** The figures of the driving display (`rg_driver_hud`, GameCore's `DriverReadout`). */
internal data class DriverHudFacts(
    val trainId: Long,
    val lineId: Long?,
    val lineName: String?,
    val place: Place?,
    val stationId: Long?,
    val stationName: String?,
    /** `null` while it stands. */
    val metresToNext: Long?,
    /** Seconds late, negative early; `null` for a train without a service. */
    val latenessSeconds: Long?,
    val speedKmh: Long,
    val limitHereKmh: Long?,
    val limitAhead: LimitAhead?,
    val prompt: Prompt?,
) {
    /** Whether [stationName] is the stop it runs to or the one it stands at. */
    enum class Place(override val rawValue: String) : MultiRegionRawValue {
        NEXT("next"),
        AT("at"),
    }

    data class LimitAhead(val speedKmh: Long, val metres: Long)

    sealed interface Prompt {
        data class Approaching(val metres: Long) : Prompt
        data class Arrived(val latenessSeconds: Long) : Prompt
    }

    companion object {
        fun parse(json: ByteArray?): DriverHudFacts? = reading(json) { it.read() }

        private fun MultiRegionJsonObject.read() = DriverHudFacts(
            trainId = long("trainId"),
            lineId = optionalLong("lineId"),
            lineName = optionalText("lineName"),
            place = optional("place")?.let { MultiRegionJson.asEnum<Place>(it) },
            stationId = optionalLong("stationId"),
            stationName = optionalText("stationName"),
            metresToNext = optionalLong("metresToNext"),
            latenessSeconds = optionalLong("latenessSeconds"),
            speedKmh = long("speedKmh"),
            limitHereKmh = optionalLong("limitHereKmh"),
            limitAhead = optional("limitAhead")?.let(::MultiRegionJsonObject)?.let { LimitAhead(it.long("speedKmh"), it.long("metres")) },
            prompt = optional("prompt")?.let(::MultiRegionJsonObject)?.let {
                when (val kind = it.text("kind")) {
                    "approaching" -> Prompt.Approaching(it.long("metres"))
                    "arrived" -> Prompt.Arrived(it.long("latenessSeconds"))
                    else -> throw MultiRegionDecodingException("\"$kind\" is no prompt.")
                }
            },
        )
    }
}

/** What GameCore is asked of a run driven by hand, on a world's handle and only on the thread that keeps the world. */
internal interface ManualDriveCore {
    fun canDrive(world: Long, trainId: Long): Boolean

    /** `null` while the train stands at a stop or is too near its next one: asked again a second later. */
    fun takeOver(world: Long, trainId: Long, assists: Boolean, protects: Boolean): ManualDriveTakeOver?

    /** For [Drive.setSignal], once the world has gone on; `null` when it is clear to the stop. Of the run taken over last alone. */
    fun clearEnd(world: Long, run: ManualDriveTakeOver): Double?

    /** Tells the world of a run once it has ended; once only, whatever the answer. */
    fun settle(world: Long, run: DrivenRun): ManualDriveSettleAnswer?

    fun hud(world: Long, trainId: Long): DriverHudFacts?
}

/** The five functions themselves. */
internal object ManualDriveBridge : ManualDriveCore {
    override fun canDrive(world: Long, trainId: Long): Boolean = GameCoreNative.canManualDrive(world, trainId)

    override fun takeOver(world: Long, trainId: Long, assists: Boolean, protects: Boolean): ManualDriveTakeOver? =
        ManualDriveTakeOver.parse(GameCoreNative.manualDriveTakeOverJson(world, trainId, assists, protects))

    override fun clearEnd(world: Long, run: ManualDriveTakeOver): Double? =
        GameCoreNative.manualDriveClearEnd(world, run.trainId, run.stop, run.cycle).takeUnless(Double::isNaN)

    override fun settle(world: Long, run: DrivenRun): ManualDriveSettleAnswer? =
        ManualDriveSettleAnswer.parse(GameCoreNative.settleDrivenRunJson(world, MultiRegionJson.encode(run).encodeToByteArray()))

    /** The names and figures are the same in every language; [DriverHudFacts] puts the words to them. */
    override fun hud(world: Long, trainId: Long): DriverHudFacts? = DriverHudFacts.parse(GameCoreNative.driverHudJson(world, trainId, "en"))
}
