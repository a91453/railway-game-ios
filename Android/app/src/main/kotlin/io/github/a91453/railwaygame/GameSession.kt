package io.github.a91453.railwaygame

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

/** A station of the loaded world. */
class StationPlace(
    val name: String,
    val longitude: Double,
    val latitude: Double,
    val isDepot: Boolean,
    val sceneX: Float = 0f,
    val sceneY: Float = 0f,
    val sceneZ: Float = 0f,
    val index: Int = 0,
)

/** World operational financial & passenger summary (updated ~1 Hz + on selection). */
data class WorldEconomySummary(
    val balanceCents: Long,
    val unlimitedFunds: Boolean,
    val managementMode: Boolean,
    val loanCents: Long,
    val todayRevenueCents: Long,
    val todayCostCents: Long,
    val yesterdayRevenueCents: Long,
    val yesterdayCostCents: Long,
    val ridersInTransit: Long,
    val waitingTotal: Long,
    val todayFareTrips: Long,
    val yesterdayFareTrips: Long,
    val lineCount: Int,
    val passengerStationCount: Int,
    val depotCount: Int,
    val trainCount: Int,
) {
    val todayNetCents: Long get() = todayRevenueCents - todayCostCents
    val yesterdayNetCents: Long get() = yesterdayRevenueCents - yesterdayCostCents
}

enum class ServiceLevelKind(val code: Int) {
    CLOSED(-1),
    PEAK(0),
    OFF_PEAK(1),
    LOW(2);

    companion object {
        fun fromCode(code: Int): ServiceLevelKind = entries.firstOrNull { it.code == code } ?: CLOSED
    }
}

data class LineSummary(
    val index: Int,
    val id: Long,
    val name: String,
    val code: String,
    val colorRgb: Int,
    val isRing: Boolean,
    val isFreight: Boolean,
    val isHighSpeed: Boolean,
    val hasRuns: Boolean,
    val isOpenNow: Boolean,
    val stopCount: Int,
    val assignedTrains: Int,
    val activeTrains: Int,
    val lateTrains: Int,
    val maxLatenessSeconds: Long,
    val headwayMinutes: Long,
    val currentRiders: Long,
    val waitingAlongLine: Long,
    val todayBoardings: Long,
    val todayRevenueCents: Long,
    val todayCostCents: Long,
    val yesterdayBoardings: Long,
    val yesterdayRevenueCents: Long,
    val yesterdayCostCents: Long,
    val recordedPunctualityPermille: Long,
    val runCount: Int,
    val serviceLevel: ServiceLevelKind,
) {
    val liveOnTimePermille: Long?
        get() = if (activeTrains > 0) (((activeTrains - lateTrains).coerceAtLeast(0)) * 1000L) / activeTrains else null

    val effectivePunctualityPermille: Long?
        get() = if (recordedPunctualityPermille >= 0L) recordedPunctualityPermille else liveOnTimePermille

    val todayNetCents: Long get() = todayRevenueCents - todayCostCents
    val yesterdayNetCents: Long get() = yesterdayRevenueCents - yesterdayCostCents
}

data class LineStopDetail(
    val stopOrder: Int,
    val stationIndex: Int,
    val waitingForLine: Long,
    val waitingTotal: Long,
    val trainsAtStop: Int,
    val nextArrivalEtaSeconds: Long,
    val otherLineCount: Int,
)

data class LineDetail(
    val summary: LineSummary,
    val stops: List<LineStopDetail>,
)

enum class StationOperationKind(val code: Int) {
    NORMAL_FLOW(0),
    FLOW_CONTROL(1),
    CLOSED(2);

    companion object {
        fun fromCode(code: Int): StationOperationKind = entries.firstOrNull { it.code == code } ?: NORMAL_FLOW
    }
}

data class StationArrivalInfo(
    val trainId: Long,
    val lineIndex: Int,
    val destStationIndex: Int,
    val etaSeconds: Long,
    val latenessSeconds: Long,
    val loadPermille: Long,
    val cars: Int,
    val isAtStation: Boolean,
)

data class StationDetail(
    val stationIndex: Int,
    val stationId: Long,
    val name: String,
    val isDepot: Boolean,
    val isSignal: Boolean,
    val operationMode: StationOperationKind,
    val platformCount: Int,
    val waitingCount: Long,
    val capacity: Long,
    val expansionLevel: Int,
    val commerceLevel: Int,
    val transferPoints: Long,
    val todayBoarded: Long,
    val todayAlighted: Long,
    val todayTransferred: Long,
    val yesterdayBoarded: Long,
    val yesterdayAlighted: Long,
    val servingLineIndices: List<Int>,
    val arrivals: List<StationArrivalInfo>,
    val sceneX: Float,
    val sceneY: Float,
    val sceneZ: Float,
)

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
    private val _economy = MutableStateFlow<WorldEconomySummary?>(null)
    val economy: StateFlow<WorldEconomySummary?> = _economy
    private val _lines = MutableStateFlow<List<LineSummary>>(emptyList())
    val lines: StateFlow<List<LineSummary>> = _lines
    private val _selectedLineDetail = MutableStateFlow<LineDetail?>(null)
    val selectedLineDetail: StateFlow<LineDetail?> = _selectedLineDetail
    private val _selectedStationDetail = MutableStateFlow<StationDetail?>(null)
    val selectedStationDetail: StateFlow<StationDetail?> = _selectedStationDetail

    private class Scene3DRequest(val centerX: Float, val centerZ: Float, val radius: Float)

    @Volatile private var closed = false
    @Volatile private var foreground = true
    @Volatile private var pendingScene3D: Scene3DRequest? = Scene3DRequest(0f, 0f, 6500f)
    @Volatile private var selectedLineIndex: Int? = null
    @Volatile private var selectedStationIndex: Int? = null
    @Volatile private var operationalDirty = true

    private val loop = thread(name = "GameCore") { run() }

    fun setSpeed(speed: Speed) {
        _speed.value = speed
    }

    /** Selects a line index to stream detailed stop & train status for (~1 Hz + immediate). */
    fun selectLine(index: Int?) {
        selectedLineIndex = index
        if (index == null) _selectedLineDetail.value = null
        operationalDirty = true
    }

    /** Selects a station index to stream flow, facility, serving-line and PIDS arrival details for. */
    fun selectStation(index: Int?) {
        selectedStationIndex = index
        if (index == null) _selectedStationDetail.value = null
        operationalDirty = true
    }

    fun requestOperationalRefresh() {
        operationalDirty = true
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
            val loadedStations = stations(world)
            _state.value = SessionState.Running(
                WorldMap(anchor[0], anchor[1], GameCoreNative.tracks(world), loadedStations)
            )

            pendingScene3D?.let { req ->
                pendingScene3D = null
                buildScene3D(world, req)?.let { _scene3d.value = it }
            }

            if (initialAdvanceTicks > 0) {
                GameCoreNative.setSpeed(world, 6000)
                GameCoreNative.advance(world, initialAdvanceTicks)
            }

            refreshOperationalTelemetry(world, loadedStations)
            operationalDirty = false

            var capacity = 64
            var buffer = trainBuffer(capacity)
            var buffer3d = train3dBuffer(capacity)
            val lightingBuf = FloatArray(GameCoreNative.LIGHTING_3D_FLOATS)
            var applied: Speed? = null
            var telemetryTicks = 0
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

                telemetryTicks += 1
                if (operationalDirty || telemetryTicks >= TELEMETRY_DIVISOR) {
                    operationalDirty = false
                    telemetryTicks = 0
                    refreshOperationalTelemetry(world, loadedStations)
                }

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
        val scenePos = GameCoreNative.stationsScenePos(world) ?: FloatArray(0)
        return (0 until GameCoreNative.stationCount(world)).mapNotNull { index ->
            GameCoreNative.station(world, index, place)?.let { name ->
                val p = index * 3
                val sx = if (p + 2 < scenePos.size) scenePos[p] else 0f
                val sy = if (p + 2 < scenePos.size) scenePos[p + 1] else 0f
                val sz = if (p + 2 < scenePos.size) scenePos[p + 2] else 0f
                StationPlace(
                    name = String(name, Charsets.UTF_8),
                    longitude = place[0],
                    latitude = place[1],
                    isDepot = place[2] == 2.0,
                    sceneX = sx,
                    sceneY = sy,
                    sceneZ = sz,
                    index = index,
                )
            }
        }
    }

    private fun refreshOperationalTelemetry(world: Long, stations: List<StationPlace>) {
        readEconomySummary(world)?.let { _economy.value = it }
        val linesSnapshot = readLineSummaries(world)
        _lines.value = linesSnapshot

        val lineIdx = selectedLineIndex
        _selectedLineDetail.value = if (lineIdx != null && lineIdx in linesSnapshot.indices) {
            readLineDetail(world, linesSnapshot[lineIdx])
        } else {
            null
        }

        val stationIdx = selectedStationIndex
        _selectedStationDetail.value = if (stationIdx != null && stationIdx in stations.indices) {
            readStationDetail(world, stations[stationIdx])
        } else {
            null
        }
    }

    private fun readEconomySummary(world: Long): WorldEconomySummary? {
        val raw = GameCoreNative.economySummary(world) ?: return null
        if (raw.size < GameCoreNative.ECONOMY_SUMMARY_STRIDE) return null
        return WorldEconomySummary(
            balanceCents = raw[0],
            unlimitedFunds = raw[1] != 0L,
            managementMode = raw[2] != 0L,
            loanCents = raw[3],
            todayRevenueCents = raw[4],
            todayCostCents = raw[5],
            yesterdayRevenueCents = raw[6],
            yesterdayCostCents = raw[7],
            ridersInTransit = raw[8],
            waitingTotal = raw[9],
            todayFareTrips = raw[10],
            yesterdayFareTrips = raw[11],
            lineCount = raw[12].toInt(),
            passengerStationCount = raw[13].toInt(),
            depotCount = raw[14].toInt(),
            trainCount = raw[15].toInt(),
        )
    }

    private fun readLineSummaries(world: Long): List<LineSummary> {
        val count = GameCoreNative.lineCount(world)
        if (count <= 0) return emptyList()
        val metrics = LongArray(GameCoreNative.LINE_INFO_STRIDE)
        return (0 until count).mapNotNull { idx ->
            val packed = GameCoreNative.lineInfo(world, idx, metrics) ?: return@mapNotNull null
            val nulIdx = packed.indexOf(0.toByte())
            val name = if (nulIdx >= 0) String(packed, 0, nulIdx, Charsets.UTF_8) else String(packed, Charsets.UTF_8)
            val code = if (nulIdx >= 0 && nulIdx + 1 < packed.size) {
                String(packed, nulIdx + 1, packed.size - nulIdx - 1, Charsets.UTF_8)
            } else {
                ""
            }
            val flags = metrics[2]
            LineSummary(
                index = idx,
                id = metrics[0],
                name = name,
                code = code,
                colorRgb = metrics[1].toInt(),
                isRing = (flags and 1L) != 0L,
                isFreight = (flags and 2L) != 0L,
                isHighSpeed = (flags and 4L) != 0L,
                hasRuns = (flags and 8L) != 0L,
                isOpenNow = (flags and 16L) != 0L,
                stopCount = metrics[3].toInt(),
                assignedTrains = metrics[4].toInt(),
                activeTrains = metrics[5].toInt(),
                lateTrains = metrics[6].toInt(),
                maxLatenessSeconds = metrics[7],
                headwayMinutes = metrics[8],
                currentRiders = metrics[9],
                waitingAlongLine = metrics[10],
                todayBoardings = metrics[11],
                todayRevenueCents = metrics[12],
                todayCostCents = metrics[13],
                yesterdayBoardings = metrics[14],
                yesterdayRevenueCents = metrics[15],
                yesterdayCostCents = metrics[16],
                recordedPunctualityPermille = metrics[17],
                runCount = metrics[18].toInt(),
                serviceLevel = ServiceLevelKind.fromCode(metrics[19].toInt()),
            )
        }
    }

    private fun readLineDetail(world: Long, summary: LineSummary): LineDetail {
        val raw = GameCoreNative.lineStops(world, summary.index) ?: LongArray(0)
        val stride = GameCoreNative.LINE_STOP_STRIDE
        val stopCount = raw.size / stride
        val stops = List(stopCount) { order ->
            val base = order * stride
            LineStopDetail(
                stopOrder = order,
                stationIndex = raw[base].toInt(),
                waitingForLine = raw[base + 1],
                waitingTotal = raw[base + 2],
                trainsAtStop = raw[base + 3].toInt(),
                nextArrivalEtaSeconds = raw[base + 4],
                otherLineCount = raw[base + 5].toInt(),
            )
        }
        return LineDetail(summary = summary, stops = stops)
    }

    private fun readStationDetail(world: Long, place: StationPlace): StationDetail? {
        val metrics = LongArray(GameCoreNative.STATION_DETAIL_STRIDE)
        val xyz = FloatArray(3)
        if (!GameCoreNative.stationDetail(world, place.index, metrics, xyz)) return null
        val lineIndices = GameCoreNative.stationLines(world, place.index)?.toList() ?: emptyList()
        val rawArrivals = GameCoreNative.stationArrivals(world, place.index, MAX_STATION_ARRIVALS) ?: LongArray(0)
        val arrivalStride = GameCoreNative.STATION_ARRIVAL_STRIDE
        val arrivals = List(rawArrivals.size / arrivalStride) { i ->
            val base = i * arrivalStride
            StationArrivalInfo(
                trainId = rawArrivals[base],
                lineIndex = rawArrivals[base + 1].toInt(),
                destStationIndex = rawArrivals[base + 2].toInt(),
                etaSeconds = rawArrivals[base + 3],
                latenessSeconds = rawArrivals[base + 4],
                loadPermille = rawArrivals[base + 5],
                cars = rawArrivals[base + 6].toInt(),
                isAtStation = rawArrivals[base + 7] != 0L,
            )
        }
        val kindFlags = metrics[1]
        return StationDetail(
            stationIndex = place.index,
            stationId = metrics[0],
            name = place.name,
            isDepot = (kindFlags and 1L) != 0L,
            isSignal = (kindFlags and 2L) != 0L,
            operationMode = StationOperationKind.fromCode(metrics[2].toInt()),
            platformCount = metrics[3].toInt(),
            waitingCount = metrics[4],
            capacity = metrics[5],
            expansionLevel = metrics[6].toInt(),
            commerceLevel = metrics[7].toInt(),
            transferPoints = metrics[8],
            todayBoarded = metrics[9],
            todayAlighted = metrics[10],
            todayTransferred = metrics[11],
            yesterdayBoarded = metrics[12],
            yesterdayAlighted = metrics[13],
            servingLineIndices = lineIndices,
            arrivals = arrivals,
            sceneX = xyz[0],
            sceneY = xyz[1],
            sceneZ = xyz[2],
        )
    }

    private fun trainBuffer(trains: Int): ByteBuffer =
        ByteBuffer.allocateDirect(trains * GameCoreNative.TRAIN_STRIDE * Double.SIZE_BYTES).order(ByteOrder.nativeOrder())

    private fun train3dBuffer(trains: Int): ByteBuffer =
        ByteBuffer.allocateDirect(trains * GameCoreNative.TRAIN_3D_STRIDE * Float.SIZE_BYTES).order(ByteOrder.nativeOrder())

    private companion object {
        const val TICK_NANOS = 100_000_000L
        const val TELEMETRY_DIVISOR = 10
        const val MAX_STATION_ARRIVALS = 8
    }
}
