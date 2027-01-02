package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ui.panels.LineHeadwayChange
import io.github.a91453.railwaygame.ui.panels.LineHeadwayDesk
import io.github.a91453.railwaygame.ui.panels.LineHeadwaySnapshot
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.thread
import kotlin.concurrent.withLock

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
    /** Decision 2504: GameCore `StationID` when known (`0L` in standalone fixtures). */
    val id: Long = 0L,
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
    /** The player's colour, or the app's own for the line's ID ([LineBadge.colorOf]). */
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
    /** The app's own code for a line whose [code] is blank ([LineBadge]), `null` for none. */
    val automaticCode: String? = null,
    /** Decision 2518: which of the session's worlds this was read from, as [StationDetail.worldEpoch]; what is pressed on it is for that world. */
    val worldEpoch: Long = 0L,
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
    /** Decision 2441: the shops' next level; `null` where there can be none. */
    val commerceOffer: StationCommerceOffer? = null,
    /** Decision 2515: its room to wait and the next expansion; `null` where there can be none. */
    val expansionOffer: StationExpansionOffer? = null,
    /**
     * Decision 2515: which of the session's worlds this was read from. A tap on the card is a command
     * for that world: one waiting behind a new game or a save being opened must not change that game.
     */
    val worldEpoch: Long = 0L,
)

/** What stays steady between builds/loads: map anchor, track polylines, and stations. */
class WorldMap(
    val longitude: Double,
    val latitude: Double,
    val tracks: DoubleArray,
    val stations: List<StationPlace>,
    val revision: Long = 0L,
)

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
    /**
     * Decision 1712: the same tick's per-car poses of the trains the 3D map asked
     * for ([GameSession.requestCarPoses]); `null` when none were asked or GameCore
     * gave none, and the map then places every car from the train's head.
     */
    val carPoses: CarPoseFrame? = null,
    /** Decision 2331: whether today is a day of rain, a thunderstorm or a typhoon on the map (of snow, on a map under snow). */
    val rains: Boolean = false,
)

/** Static 3D scene mesh built by GameCoreC around ([centerX], [centerZ]), ready for Filament. */
class Scene3DMeshData internal constructor(
    val vertexCount: Int,
    val indexCount: Int,
    val vertices: ByteBuffer,
    val indices: ByteBuffer,
    val centerX: Float,
    val centerZ: Float,
    val buildNanos: Long,
    /** Decision 2035: the platforms with screen doors in the world it was built of, as they are now. */
    internal val screenDoors: StateFlow<ScreenDoorPlan> = MutableStateFlow(ScreenDoorPlan.EMPTY),
    /** Decision 2289: by a station landmark's name, the scene height of the drawn rails its own go on; none for one on the ground. */
    internal val stationRails: Map<String, Float> = emptyMap(),
    /** Decision 2403: the tunnels round there, which the mesh leaves out; `null` with none. */
    internal val tunnels: Tunnels3D? = null,
) {
    /** Decision 2331: how many of the [indices], the last ones, are the roads' ([NightStreets3D.moveRoadsLast]). */
    internal var roadIndexCount: Int = 0

    /** Decision 2403: the roads that run on decks, for their lamps and joints; GameCoreC draws none yet. */
    internal val elevatedRoads: List<Map3DRoadBedEngine.Road> = emptyList()

    /** Decision 2403: its roads laid in its ground, `null` without any. Takes a while the first time: off the main thread. */
    internal val roadLand: RoadLand3D? by lazy { RoadLand3D.of(this) }
}

/** How fast game time runs: [tenthsPerTick] tenths of a game second each tenth of a second. */
enum class Speed(val tenthsPerTick: Int) {
    PAUSED(0), X1(1), X10(10), X60(60), X600(600)
}

sealed interface SessionState {
    data object Loading : SessionState
    /** Decision 2559: the player cancelled the cold start; [GameSession.retry] loads again. */
    data object Stopped : SessionState
    class Running(val map: WorldMap) : SessionState
    /**
     * Decision 1419: [failure] is what the screen tells the player, in their
     * language; [detail] is GameCore's own words, for the log only.
     */
    class Failed(val failure: LoadFailure, val detail: String) : SessionState
}

/**
 * Decision 1296 (FOLLOW-TRAIN-STALE-AFTER-STOP): keeps [followedTrainId] and the
 * published [followedTrain] snapshot consistent across the UI and GameCore threads
 * so a stale in-flight snapshot read before `followTrain(null)` (or a target switch)
 * is never written back.
 */
internal class FollowedTrainTracker {
    private val lock = Any()
    @Volatile var followedTrainId: Long? = null
        private set
    private val _followedTrain = MutableStateFlow<TrainFollowState?>(null)
    val followedTrain: StateFlow<TrainFollowState?> = _followedTrain

    fun followTrain(trainId: Long?) {
        synchronized(lock) {
            followedTrainId = trainId
            if (trainId == null) _followedTrain.value = null
        }
    }

    fun publishIfMatching(id: Long, snapshot: TrainFollowState?): Boolean =
        synchronized(lock) {
            if (followedTrainId == id) {
                _followedTrain.value = snapshot
                true
            } else {
                false
            }
        }
}

/**
 * Decision 2437: the stack of the thread that runs GameCore. A thread made without a size gets
 * about 1 MiB on 64-bit Android, the main thread some 8 MiB. Swift keeps large values in its stack
 * frames, and advancing a world has run out of the 512 KiB of a Mac's worker threads in debug
 * builds (decisions 1210 and 1641), so 1 MiB leaves a large network little room. Running out is a
 * crash in native code: no `catch` sees it, and the game ends without its last save. Memory is
 * only taken for the pages that are used, so the larger size costs address space alone.
 */
internal const val GAMECORE_THREAD_STACK_BYTES = 4L * 1024 * 1024

/** Decision 2437: starts the thread every call of a world goes through, as `kotlin.concurrent.thread` would but for its stack. */
internal fun gameCoreThread(work: () -> Unit): Thread =
    Thread(null, work, "GameCore", GAMECORE_THREAD_STACK_BYTES).apply { start() }

/**
 * A game: GameCore's world on a thread of its own, a tick every tenth of a
 * second as on iOS. The world never leaves that thread; the screen reads
 * [state], [frame] and [scene3d].
 *
 * Decision 1419: it opens where the player left ([openColdStart]: the save
 * written last that still reads, else the bundled game [save]), and saves
 * what changed when the app leaves the screen ([autosaveIfChanged]) and once
 * more when it closes.
 */
class GameSession internal constructor(
    private val save: () -> ByteArray,
    initialSpeed: Speed = Speed.X10,
    private val initialAdvanceTicks: Int = 0,
    private val saveRepository: SaveSlotRepository? = null,
    /** `false` opens the bundled game whatever saves there are, and leaves the autosave alone. */
    private val continueSavedGame: Boolean = true,
    /** The autosave's name in the player's language, read when it is written. */
    private val autosaveName: () -> String = { "Autosave" },
    private val saveBridge: SaveBridge = NativeSaveBridge,
    /** Decision 2214: the map's real railways; `null` while no map brings any, and none is for sale. */
    realLineSource: RealLineSource? = null,
    /** Decision 2314: the local-food passport's file; `null` collects nothing. */
    passportFile: File? = null,
    /** Decision 2323: the railway passport's file, and the real stations it counts; `null` collects nothing. */
    railPassportFile: File? = null,
    private val realStations: RealStationReader? = null,
    /** Decision 2507: the station stamps' and missions' file; `null` collects nothing. */
    stationStampFile: File? = null,
    /** Decision 2464: the device's record of the trains' appearances; without one a choice lasts as long as the app. */
    trainAppearanceStore: TrainAppearancePreferenceStore = InMemoryTrainAppearancePreferenceStore(),
    /** Decision 2479: company books and financial write commands (injectable for JVM tests). */
    economyCore: EconomyCore = EconomyBridge,
    /** Decision 2491: optional real-railway files for ambient unbought real trains (`null`: zero-overhead no-op). */
    private val realRailwayFiles: RealRailwayFiles? = null,
    /** Decision 2504: read-only signal waits, deadlocks and held departures (injectable for JVM tests). */
    private val deadlockCore: DeadlockCore = DeadlockBridge,
) {
    private val _state = MutableStateFlow<SessionState>(SessionState.Loading)
    val state: StateFlow<SessionState> = _state
    private val _frame = MutableStateFlow<WorldFrame?>(null)
    val frame: StateFlow<WorldFrame?> = _frame
    private val _speed = MutableStateFlow(initialSpeed)
    val speed: StateFlow<Speed> = _speed
    /** Decision 1938: kept here and not by the screen, so that no redrawn screen forgets a pause. Main thread. */
    private val realLineCardPause = RealLineCardPause()
    private val _scene3d = MutableStateFlow<Scene3DMeshData?>(null)
    val scene3d: StateFlow<Scene3DMeshData?> = _scene3d

    /** Decision 2035: told with each [scene3d], a moment after it. Read anew only when a line is built or a world opens. */
    private val screenDoors = MutableStateFlow(ScreenDoorPlan.EMPTY)
    /** Decision 2491: canonical + alias-expanded acquired real line IDs (prevents ambient unbought overlap). */
    private val _acquiredRealLineIds = MutableStateFlow<Set<String>>(emptySet())
    val acquiredRealLineIds: StateFlow<Set<String>> = _acquiredRealLineIds
    /** Decision 2491: unbought real-train 2D/3D frame projector and sticky idle-follow selector. */
    private val unboughtTrainsRuntime = UnboughtRealTrainsRuntime()
    internal val unboughtTrainMarkers2D: StateFlow<List<UnboughtTrain2DMarker>> = unboughtTrainsRuntime.markers2D
    internal val unboughtTrainConsists3D: StateFlow<List<UnboughtTrain3DConsist>> = unboughtTrainsRuntime.consists3D
    internal val idleFollowSelection: StateFlow<IdleFollowSelection?> = unboughtTrainsRuntime.idleFollowSelection
    internal val idleFollowConsist: StateFlow<UnboughtTrain3DConsist?> = unboughtTrainsRuntime.idleFollowConsist
    @Volatile private var idleFollowActive: Boolean = false
    @Volatile private var idleFollowFocusX: Double = 0.0
    @Volatile private var idleFollowFocusZ: Double = 0.0
    /** Map whose ambient unbought real-train traffic is loaded or loading. GameCore thread's own. */
    private var unboughtTrafficMapLoaded: RealRailwayMap? = null
    /** Decision 2331: the world's rainy days, read once a world; `null` until then. The GameCore thread's alone. */
    private var mapRain: MapRain? = null
    private val _economy = MutableStateFlow<WorldEconomySummary?>(null)
    val economy: StateFlow<WorldEconomySummary?> = _economy
    private val _lines = MutableStateFlow<List<LineSummary>>(emptyList())
    val lines: StateFlow<List<LineSummary>> = _lines
    private val _selectedLineDetail = MutableStateFlow<LineDetail?>(null)
    val selectedLineDetail: StateFlow<LineDetail?> = _selectedLineDetail
    private val _selectedLineDispatch = MutableStateFlow<LineDispatchState?>(null)
    val selectedLineDispatch: StateFlow<LineDispatchState?> = _selectedLineDispatch
    private val _selectedStationDetail = MutableStateFlow<StationDetail?>(null)
    val selectedStationDetail: StateFlow<StationDetail?> = _selectedStationDetail
    private val _buyableLines = MutableStateFlow<List<BuyableLineSummary>>(emptyList())
    val buyableLines: StateFlow<List<BuyableLineSummary>> = _buyableLines
    private val _saveSlots = MutableStateFlow<List<SaveSlotSummary>>(emptyList())
    val saveSlots: StateFlow<List<SaveSlotSummary>> = _saveSlots
    private val _actionFeedback = MutableStateFlow<InteractiveActionFeedback?>(null)
    val actionFeedback: StateFlow<InteractiveActionFeedback?> = _actionFeedback
    /** Decision 1283: the loaded world's region, read when a world is loaded or swapped. */
    private val _region = MutableStateFlow<WorldRegionInfo?>(null)
    val region: StateFlow<WorldRegionInfo?> = _region
    /** Decision 1283 / 1296: the followed train ([followTrain]) each tick, `null` while none is followed or it left the track. */
    private val followTracker = FollowedTrainTracker()
    val followedTrain: StateFlow<TrainFollowState?> = followTracker.followedTrain
    /** Decision 1419: what the player should know that no panel is open to say. */
    private val _notice = MutableStateFlow<SessionNotice?>(null)
    val notice: StateFlow<SessionNotice?> = _notice
    /** Decision 1419: whether the world moved on since it was last saved. */
    private val unsaved = UnsavedChanges()
    /**
     * Decision 1421: the line index of each train on the track, by the train's
     * number ([TrainLineDirectory]); a train not in it has not been asked yet.
     */
    /**
     * Decision 1741: GameCore's read-only advisor snapshots (decision 1736) for the
     * selected line and station, the bus routes and the airports and freight lines,
     * read on the GameCore thread with the panels' data; `null` while none was read.
     */
    private val _advisorTelemetry = MutableStateFlow<LiveAdvisorTelemetry?>(null)
    val advisorTelemetry: StateFlow<LiveAdvisorTelemetry?> = _advisorTelemetry
    /** Decision 1870: the selected line's headway in each period, asked and changed on the GameCore thread. */
    private val headwayDesk = LineHeadwayDesk(worldEpoch = { worldEpoch })
    private val commerceDesk = StationCommerceDesk()
    private val expansionDesk = StationExpansionDesk()
    /** Decision 2515: counts the worlds opened ([swapActiveWorld]); the GameCore thread's own. */
    private var worldEpoch = 0L
    /**
     * Decision 2518: the world whose lines, books and stations the screen was given last. It trails
     * [worldEpoch] while another is being put on the screen: what is pressed meanwhile, without
     * saying itself what it was read from, was still pressed on the one before.
     */
    @Volatile private var shownWorldEpoch = 0L
    /** Decision 2479: finance detail, term-loan quotes, and write commands on the single GameCore thread. */
    private val economyDesk = FinanceWriteDesk(economyCore) { worldEpoch }
    internal val economyDetail: StateFlow<EconomyDetail?> = economyDesk.detail
    internal val termLoanOffers: StateFlow<TermLoanOffers?> = economyDesk.termLoanOffers

    // Decision 2527: the money rules, contracts and freight (decisions 2490 and 2520), read while a card shows them.
    private val contractsFreightDesk = ContractsFreightDesk()
    private val _contractsFreight = MutableStateFlow<ContractsFreightState?>(null)
    internal val contractsFreight: StateFlow<ContractsFreightState?> = _contractsFreight

    /** Decision 2485: insolvency countdown, high-speed cash-crisis slowdown, and free-play lock state. */
    private val insolvencyMonitor = InsolvencyMonitor()
    private val _insolvencyBanner = MutableStateFlow<InsolvencyBannerState?>(null)
    val insolvencyBanner: StateFlow<InsolvencyBannerState?> = _insolvencyBanner
    private val _isFreePlayLocked = MutableStateFlow(false)
    val isFreePlayLockedFlow: StateFlow<Boolean> = _isFreePlayLocked
    /** Last game day whose scenario insolvency snapshot was refreshed from GameCore. GameCore thread's own. */
    private var insolvencyScenarioDay: Long = Long.MIN_VALUE

    /** Whether switching to free play is locked because an active challenge is running (iOS `isFreePlayLocked`). */
    val isFreePlayLocked: Boolean get() = _isFreePlayLocked.value

    /** Decision 2504: throttled read-only signal alerts, HUD banner state, and 2D map markers. */
    private val signalAlertDebouncer = SignalAlertDebouncer()
    private val _signalAlerts = MutableStateFlow<SignalAlertsSnapshot?>(null)
    internal val signalAlerts: StateFlow<SignalAlertsSnapshot?> = _signalAlerts
    private val _signalAlertState = MutableStateFlow(SignalAlertPresentationState.EMPTY)
    internal val signalAlertState: StateFlow<SignalAlertPresentationState> = _signalAlertState
    private val _signalAlertMarkers2D = MutableStateFlow<List<SignalAlertMapMarker>>(emptyList())
    internal val signalAlertMarkers2D: StateFlow<List<SignalAlertMapMarker>> = _signalAlertMarkers2D

    /** Decision 2455: runs driven by hand, asked of GameCore on its thread alone; there before [loop], which looks at it every tick. */
    private val manualDriveDesk = ManualDriveDesk()
    val lineHeadways: StateFlow<LineHeadwaySnapshot> = headwayDesk.snapshot
    private val _trainLines = MutableStateFlow<Map<Long, Int>>(emptyMap())
    val trainLines: StateFlow<Map<Long, Int>> = _trainLines
    /** Decision 2376: what the lit destination signs of the 3D map's drawn trains say, by the train's number; read once a second. */
    private val _trainBoards = MutableStateFlow<Map<Long, TrainBoardSays>>(emptyMap())
    internal val trainBoards: StateFlow<Map<Long, TrainBoardSays>> = _trainBoards
    /** The GameCore thread's own; before [loop]. */
    private val trainBoardDirectory = TrainBoardDirectory()
    /**
     * Decision 1962: each train on the track's service, by the train's number
     * ([TrainServiceDirectory]); read only while a screen collects it.
     */
    private val _trainServices = MutableStateFlow<Map<Long, Int>>(emptyMap())
    val trainServices: StateFlow<Map<Long, Int>> = _trainServices

    private val onTimeTrainLook = OnTimeTrainLook()
    private val _lineOnTime = MutableStateFlow(false)

    /** Decision 2223: whether a line has a train out on time, looked at once a second while this is collected. */
    val lineOnTime: StateFlow<Boolean> = _lineOnTime

    /** Decision 1842: every line's stops, by line id, as [requestNetworkLineStops] last read them; empty until it is asked. */
    private val _networkLineStops = MutableStateFlow<Map<Long, MiniMapLineStops>>(emptyMap())
    val networkLineStops: StateFlow<Map<Long, MiniMapLineStops>> = _networkLineStops

    /** Decision 2034: the network as [requestNetworkSnapshot] last read it; `null` until it is asked, and while it is read. */
    private val _networkSnapshot = MutableStateFlow<NetworkSnapshot?>(null)
    val networkSnapshot: StateFlow<NetworkSnapshot?> = _networkSnapshot

    /** Decision 1950: what the network overview's layers read from the running game, while one of them is shown. */
    private val _networkAnalysis = MutableStateFlow(NetworkAnalysis())
    val networkAnalysis: StateFlow<NetworkAnalysis> = _networkAnalysis

    /** Decision 1950: the layer the open network overview shows; `null` for none, and nothing is read for it. */
    @Volatile
    private var networkAnalysisLayer: NetworkOverviewLayer? = null
    private val trainLineDirectory = TrainLineDirectory()
    private val trainServiceDirectory = TrainServiceDirectory()
    @Volatile private var trainLinesDue = true
    /** Decision 1421: the saves a cold start marks while it reads them; none for a look at the bundled game. */
    private val launchGuard: SaveSlotRepository? get() = saveRepository.takeIf { continueSavedGame }

    private class Scene3DRequest(val centerX: Float, val centerZ: Float, val radius: Float)

    private class LoopContext(
        var world: Long,
        var stations: List<StationPlace>,
        var mapRevision: Long,
        var lastSceneRequest: Scene3DRequest,
        var appliedSpeed: Speed?,
        private val readLoadLine: (world: Long, lineIndex: Int) -> LoadLine?,
    ) {
        /** Decision 1950: the stations a passenger may use, by index. */
        val passengerStations: List<Int> get() = stations.filter { !it.isDepot }.map { it.index }

        /** Decision 1950. */
        val analysis = NetworkAnalysisReader(AnalysisSource())

        /** [GameCoreNative]'s answers for [analysis], of the world of the moment. */
        private inner class AnalysisSource : NetworkAnalysisSource {
            private val follow = DoubleArray(GameCoreNative.TRAIN_FOLLOW_STRIDE)
            private val metrics = LongArray(GameCoreNative.STATION_DETAIL_STRIDE)
            private val xyz = FloatArray(3)
            private val lines = HashMap<Int, LoadLine>()
            private var linesOf = Pair(-1L, -1L)

            override fun train(id: Long): TrainPlace? =
                TrainFollowState.fromFields(follow, GameCoreNative.trainFollow(world, id, follow))
                    // One running empty to its depot or its first station carries no one.
                    ?.takeIf { !it.isDeadheading }
                    ?.let { TrainPlace(it.lineIndex, it.currentStationIndex, it.nextStationIndex) }

            override fun arrivals(station: Int): List<TrainLoad> {
                val rows = GameCoreNative.stationArrivals(world, station, MOST_ARRIVALS) ?: return emptyList()
                return List(rows.size / GameCoreNative.STATION_ARRIVAL_STRIDE) { row ->
                    val base = row * GameCoreNative.STATION_ARRIVAL_STRIDE
                    TrainLoad(rows[base], permille = rows[base + 5], cars = rows[base + 6].toInt())
                }
            }

            override fun isClosed(station: Int): Boolean =
                GameCoreNative.stationDetail(world, station, metrics, xyz) &&
                    StationOperationKind.fromCode(metrics[2].toInt()) == StationOperationKind.CLOSED

            override fun line(index: Int): LoadLine? {
                // A line built or taken away changes the map with it.
                if (linesOf != Pair(world, mapRevision)) {
                    lines.clear()
                    linesOf = Pair(world, mapRevision)
                }
                return lines[index] ?: readLoadLine(world, index)?.also { lines[index] = it }
            }
        }
    }

    private val wakeLock = ReentrantLock()
    private val wakeCondition = wakeLock.newCondition()
    private val pendingCommands = ConcurrentLinkedQueue<(LoopContext) -> Unit>()
    private val feedbackNonce = AtomicLong(0L)

    @Volatile private var closed = false
    @Volatile private var foreground = true
    @Volatile private var pendingScene3D: Scene3DRequest? = Scene3DRequest(0f, 0f, 6500f)
    @Volatile private var selectedLineIndex: Int? = null
    @Volatile private var selectedStationIndex: Int? = null
    @Volatile private var operationalDirty = true
    /** Decision 1712: the trains whose per-car poses each tick reads (the 3D map's drawn trains). */
    @Volatile private var carPoseTrainIds: IntArray = IntArray(0)
    private val carPoseSource = CarPoseSource()
    /** Decision 2289: the station landmarks GameCoreC holds, in its order. The GameCore thread's own; before [loop], which reads it. */
    private var stationLandmarks: List<RegionalLandmarkAnchor> = emptyList()

    /** Decision 2314: the sights reached and the passport's files. Before [loop], which shows it the followed train. */
    private val passportDesk = PassportDesk(
        passportFile?.takeIf { continueSavedGame }?.let(::StationPassportJournalStore),
        railPassportFile?.takeIf { continueSavedGame }?.let(::RailPassportStore),
        stationStampFile?.takeIf { continueSavedGame }?.let(::StationStampRecordsStore),
    )
    /** The game day the passport was last read on, -1 for not yet in this world. GameCore thread; before [loop]. */
    private var passportDay = -1L
    internal val passport: StateFlow<PassportDesk.State> = passportDesk.state

    /** Decision 2314: the player looks from the followed train, not at it. */
    @Volatile var isRidingAtRailLevel: Boolean = false

    /** Decision 2559: the cold start, and the new game or save being opened over the game on the screen. Before [loop]. */
    private val opening = WorldLoadDesk()
    private val worldLoads = WorldLoadDesk()
    /** What the page of the cold start says; `null` once the game is open, or the start failed or was cancelled. */
    val openingProgress: StateFlow<WorldLoadProgress?> = opening.progress
    /** The new game or the save on its way, `null` for none. */
    val worldLoadProgress: StateFlow<WorldLoadProgress?> = worldLoads.progress

    private val firstOpening = opening.begin(WorldLoadKind.COLD_START)
    @Volatile private var loop = gameCoreThread { run(firstOpening) }

    private fun wakeLoop() {
        wakeLock.withLock { wakeCondition.signalAll() }
    }

    private fun enqueueCommand(block: (LoopContext) -> Unit) {
        if (closed) return
        pendingCommands.add(block)
        wakeLoop()
    }

    /**
     * Decision 2518: a command of the player's for the world counted [epoch], the one they pressed it
     * on: left undone where a new game or a save has taken its place before its turn ([forWorldOnly]).
     * Every command that changes the game goes through here or, as the stations' do and [askGameCore],
     * compares [worldEpoch] itself. [enqueueCommand] alone is for reading or saving the world as it
     * is, for opening another, and for what belongs to the device.
     */
    private fun enqueueForWorld(epoch: Long = shownWorldEpoch, block: (LoopContext) -> Unit) =
        enqueueCommand(forWorldOnly(epoch, { worldEpoch }, block))

    private fun emitFeedback(
        kind: FeedbackKind,
        tone: FeedbackTone,
        subject: String = "",
        amountCents: Long = 0L,
        numericValue: Int = 0,
    ) {
        _actionFeedback.value = InteractiveActionFeedback(
            kind = kind,
            tone = tone,
            subject = subject,
            amountCents = amountCents,
            numericValue = numericValue,
            nonce = feedbackNonce.incrementAndGet(),
        )
    }

    fun clearActionFeedback() {
        _actionFeedback.value = null
    }

    fun dismissNotice() {
        _notice.value = null
    }

    /** Decision 1421: whether the world on the screen changed since it was last saved. */
    val hasUnsavedChanges: Boolean get() = unsaved.pending

    /**
     * Decision 1421: whether to ask the player before a new game or another
     * save takes the screen ([worldSwitchGuard]): the game has unsaved
     * changes and is not one just begun that they never touched.
     */
    fun needsConfirmBeforeSwitch(): Boolean = unsaved.switchGuard == WorldSwitchGuard.CONFIRM

    /**
     * Decision 1421: the game opened and has run a while. Takes away the mark
     * the cold start left ([SaveSlotRepository.markLoading]), on the GameCore
     * thread, so it only goes while that thread still runs the world.
     */
    fun markLaunchStable() {
        val guard = launchGuard ?: return
        if (closed || _state.value !is SessionState.Running) return
        enqueueCommand { _ -> guard.markLaunchStable() }
    }

    /**
     * Decision 1419: opens the game again after it [SessionState.Failed] to
     * open, the same way a cold start does. Decision 2559: or after the player
     * cancelled it; the load cancelled ends first, so no two worlds are read at once.
     */
    @Synchronized
    fun retry() {
        if (closed || (_state.value !is SessionState.Failed && _state.value !is SessionState.Stopped)) return
        val load = opening.begin(WorldLoadKind.COLD_START) ?: return
        val ended = loop
        _state.value = SessionState.Loading
        loop = gameCoreThread {
            ended.join()
            run(load)
        }
    }

    /**
     * Decision 2559: the player cancels the cold start. The screen is theirs at once; the world still
     * being read is let go of when it comes ([run]). They stopped it, the app did not die: the save is
     * no suspect at the next start (decision 1421). `false` when it was too late.
     */
    @Synchronized
    fun cancelOpening(): Boolean {
        if (!opening.cancel()) return false
        _state.value = SessionState.Stopped
        launchGuard?.markLoadEnded()
        return true
    }

    /**
     * Decision 2559: the player cancels the new game or the save on its way: the game on the screen
     * stays, and no free map is used up (`onStarted` is not called). `false` when it was too late.
     */
    fun cancelWorldLoad(): Boolean = worldLoads.cancel()

    /** The player's choice of speed. */
    fun setSpeed(speed: Speed) {
        realLineCardPause.playerChoseSpeed()
        _insolvencyBanner.value = insolvencyMonitor.onManualSpeedChange(speed)
        _speed.value = speed
        wakeLoop()
    }

    /** Decision 2485: clears the cash-crisis high-speed slowdown header while keeping `10x` speed. */
    fun dismissInsolvencySlowdownNotice() {
        _insolvencyBanner.value = insolvencyMonitor.dismissSlowdown()
    }

    /** Decision 2485: restores the pre-slowdown speed (`60x` / `600x`) and clears the slowdown header. */
    fun resumeSpeedAfterInsolvencySlowdown() {
        val resumed = insolvencyMonitor.consumeResumeSpeed() ?: return
        _insolvencyBanner.value = resumed.second
        setSpeed(resumed.first)
    }

    /**
     * Decision 2485: evaluates switching company economy mode against iOS's five anti-escape guards
     * using live GameCore state (mode, active scenario lock, cash balance, revolving loan, and
     * active term loans outstanding). Returns `null` if the session closes or times out first.
     */
    internal suspend fun evaluateFreePlaySwitch(requestedMode: EconomyMode): FreePlaySwitchCheck? =
        askGameCore { ctx ->
            val detail = economyDesk.refreshDetail(ctx.world)
            val summary = readEconomySummary(ctx.world)
            val currentMode = detail?.mode ?: when (summary?.managementMode) {
                true -> EconomyMode.MANAGEMENT
                false -> EconomyMode.FREE
                null -> return@askGameCore null
            }
            val balanceCents = detail?.cash?.amount ?: summary?.balanceCents ?: 0L
            val revolvingLoanCents = detail?.loan?.owed?.amount ?: summary?.loanCents ?: 0L
            val termDebt = detail?.let(FinanceWritePresenter::debtSummary)
            InsolvencyGuard.evaluateFreePlaySwitch(
                currentMode = currentMode,
                requestedMode = requestedMode,
                isScenarioActive = insolvencyMonitor.isFreePlayLocked,
                balanceCents = balanceCents,
                revolvingLoanCents = revolvingLoanCents,
                termLoansOutstandingCents = termDebt?.termLoanTotalDueCents ?: 0L,
                hasActiveTermLoans = (termDebt?.termLoanCount ?: 0) > 0,
            )
        }

    /** Decision 1938: pauses the game while the real lines' prices are open, and gives back the speed it ran at. */
    fun setRealLineCardOpen(open: Boolean) {
        _speed.value = realLineCardPause.cardChanged(open, _speed.value)
        wakeLoop()
        // Decision 2214: what is for sale is worked out when the player comes to look.
        enqueueCommand { ctx -> if (open) realLineDesk.look(ctx.world) else realLineDesk.close() }
    }

    /** Decision 2214: buying real lines; the long work runs on a thread that ends when there is none. */
    private val realLineDesk = RealLineDesk(
        realLineSource, saveBridge,
        background = { work -> thread(name = "RealLines", isDaemon = true) { work() } },
        post = { answer -> enqueueCommand { answer() } },
    )
    internal val realLines: StateFlow<RealLineDesk.State> = realLineDesk.state

    internal fun offerRealLines(bundle: List<RealLineAcquisitionEngine.RealBranchLine>) = enqueueForWorld { ctx ->
        realLineDesk.offer(ctx.world, bundle, ctx.mapRevision)
    }

    internal fun closeRealLineOffer() = enqueueCommand { realLineDesk.close() }

    internal fun dismissRealLineAcquired() = enqueueCommand { realLineDesk.dismissAcquired() }

    /** Lets go of the worlds built for the prices shown, where the device has no room for them. */
    fun memoryRunsShort(tier: DeviceMemoryTier) = enqueueCommand { realLineDesk.memoryRunsShort(tier) }

    /** Buys the lines on the card, first borrowing what is short when [borrowing]. */
    internal fun acquireRealLines(borrowing: Boolean) = enqueueForWorld { ctx ->
        val bought = realLineDesk.acquire(ctx.world, borrowing) ?: return@enqueueForWorld
        goOnIn(ctx, bought.world)
        rebuildWorldGeometry(ctx)
        refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
        readScreenDoors(ctx.world)
        emitFeedback(
            FeedbackKind.LINE_BUILT, FeedbackTone.SUCCESS,
            subject = (listOf(bought.acquired) + bought.acquired.with).joinToString("・") { it.name }, amountCents = bought.price.amount,
        )
        realLineDesk.look(ctx.world)
    }

    /** The same game with a change of the player's in it, not another save: what they follow and have open stays. */
    private fun goOnIn(ctx: LoopContext, world: Long) {
        GameCoreNative.free(ctx.world)
        ctx.world = world
        // Decision 2289: nor have the landmarks standing on it gone.
        GameCoreNative.setSuppressedStations(ctx.world, StationLandmark.pack(stationLandmarks))
        ctx.appliedSpeed = null
        unsaved.markPlayerChange()
        trainAppearanceDesk.readAgain()
        ctx.analysis.clear()
        trainLinesDue = true
    }

    /** Decision 2314: how many cars a line's trains have; its plans are worked out on a thread of their own. */
    private val trainCarsDesk = TrainCarsDesk(
        saveBridge,
        background = { work -> thread(name = "TrainCars", isDaemon = true) { work() } },
        post = { answer -> enqueueCommand { answer() } },
    )
    internal val trainCars: StateFlow<TrainCarsDesk.State> = trainCarsDesk.state

    internal fun openTrainCars(lineId: Long) = enqueueForWorld { ctx -> trainCarsDesk.open(ctx.world, lineId) }

    internal fun lookAgainAtTrainCars() = enqueueCommand { ctx -> trainCarsDesk.lookAgain(ctx.world) }

    internal fun closeTrainCars() = enqueueCommand { trainCarsDesk.close() }

    internal fun pressTrainCars(scope: TrainCarsPlan.Scope, cars: Int) = enqueueForWorld { ctx ->
        goOnIn(ctx, trainCarsDesk.press(ctx.world, scope, cars) ?: return@enqueueForWorld)
        // The build panel is shut while a line's page is open; it asks what is for sale when it opens.
        realLineDesk.worldChanged()
        refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
        readScreenDoors(ctx.world)
    }

    /** Decision 2479: refreshes detailed books (reports, ledger, fares, day pass, loans) on the GameCore thread. */
    internal fun refreshEconomyDetail() {
        enqueueCommand { ctx -> economyDesk.refreshDetail(ctx.world) }
    }

    /** Decision 2479: fetches 1–10 year term-loan quotes for [principalCents] on the GameCore thread. */
    internal fun requestTermLoanOffers(principalCents: Long, worldEpoch: Long) {
        enqueueForWorld(worldEpoch) { ctx -> economyDesk.requestTermLoanOffers(ctx.world, principalCents) }
    }

    /** Decision 2479: applies flat or distance [FareRules] atomically on the GameCore thread. */
    internal fun setFares(rules: FareRules, worldEpoch: Long) {
        enqueueForWorld(worldEpoch) { ctx -> runEconomyWrite(ctx) { world -> economyDesk.setFares(world, rules) } }
    }

    /** Decision 2479: enables/updates (`price != null`) or disables (`null`) day pass sales. */
    internal fun setDayPass(price: Money?, worldEpoch: Long) {
        enqueueForWorld(worldEpoch) { ctx -> runEconomyWrite(ctx) { world -> economyDesk.setDayPass(world, price) } }
    }

    /** Decision 2479: borrows one revolving loan step against the [shown] quote snapshot. */
    internal fun borrowRevolvingLoan(shown: LoanStepQuoteSnapshot, worldEpoch: Long) {
        enqueueForWorld(worldEpoch) { ctx -> runEconomyWrite(ctx) { world -> economyDesk.borrowRevolving(world, shown) } }
    }

    /** Decision 2479: repays [amount] of the revolving loan against [shownOwed] to prevent stale/duplicate repayments. */
    internal fun repayRevolvingLoan(amount: Money, shownOwed: Money, worldEpoch: Long) {
        enqueueForWorld(worldEpoch) { ctx -> runEconomyWrite(ctx) { world -> economyDesk.repayRevolving(world, amount, shownOwed) } }
    }

    /** Decision 2479: signs a term loan matching [shown] and [contractId] with stale-quote protection. */
    internal fun takeTermLoan(shown: TermLoanQuoteSnapshot, contractId: Long, worldEpoch: Long) {
        enqueueForWorld(worldEpoch) { ctx -> runEconomyWrite(ctx) { world -> economyDesk.takeTermLoan(world, shown, contractId) } }
    }

    /** Decision 2479: pays off an active term loan early matching [shown] with stale-quote protection. */
    internal fun repayTermLoan(shown: TermLoanRepaymentSnapshot, worldEpoch: Long) {
        enqueueForWorld(worldEpoch) { ctx -> runEconomyWrite(ctx) { world -> economyDesk.repayTermLoan(world, shown) } }
    }

    private fun runEconomyWrite(ctx: LoopContext, execute: (Long) -> FinanceWriteOutcome) {
        val outcome = execute(ctx.world)
        if (outcome.mutated) {
            unsaved.markPlayerChange()
            realLineDesk.worldChanged()
        }
        refreshOperationalTelemetry(
            ctx.world,
            ctx.stations,
            includeCatalog = outcome.mutated,
            refreshEconomyDetail = false,
        )
        emitFeedback(
            kind = outcome.feedbackKind,
            tone = outcome.feedbackTone,
            amountCents = outcome.amountCents,
            numericValue = outcome.numericValue,
        )
    }

    /** Decision 2464: how each line's trains are drawn; kept on the device, by game. */
    private val trainAppearanceDesk = TrainAppearanceDesk(
        saveBridge, trainAppearanceStore,
        background = { work -> thread(name = "TrainAppearance", isDaemon = true) { work() } },
        post = { answer -> enqueueCommand { answer() } },
    )
    internal val trainAppearance: StateFlow<TrainAppearanceDesk.State> = trainAppearanceDesk.state

    internal fun watchTrainAppearance(isOpen: Boolean) = enqueueCommand { ctx -> trainAppearanceDesk.watch(ctx.world, isOpen) }

    /** What the player's maps let the trains be drawn as; the game itself and its saves never ask. */
    internal fun setTrainAppearanceAccess(access: TrainAppearanceAccess) = enqueueCommand { trainAppearanceDesk.setAccess(access) }

    /** Draws the trains of [line] as the appearance [id], or as their own again with `null`. */
    internal fun chooseTrainAppearance(line: LineSummary, id: String?) = enqueueForWorld(line.worldEpoch) {
        if (id == null) trainAppearanceDesk.restoreDefault(line.id)
        // The save says which record is this game's: one just begun is worth saving since.
        else if (trainAppearanceDesk.choose(id, line.id)?.madeRow == true) unsaved.markPlayerChange()
    }

    internal suspend fun lookAtDrivenTrain(trainId: Long, assists: Boolean, wantsRun: Boolean): ManualDriveLook? =
        askGameCore { ctx -> manualDriveDesk.look(ctx.world, trainId, assists, wantsRun) }

    internal suspend fun signalAhead(run: ManualDriveTakeOver): ManualDriveSignal? = askGameCore { ctx -> manualDriveDesk.signal(ctx.world, run) }

    /** The game written out, for the timetables of a trip challenge: a run driven stop by stop needs none (decision 2511). */
    internal suspend fun saveForTimetables(): ByteArray? = askGameCore { ctx -> saveBridge.saveWorld(ctx.world) }

    /** Decision 2405: counts a run driven by hand, in the world as it stands. Told once, whether or not the answer is still waited for. */
    internal suspend fun settleDrivenRun(run: DrivenRun): ManualDriveSettleAnswer? = askGameCore { ctx ->
        manualDriveDesk.settle(ctx.world, run).also { answer ->
            if (answer is ManualDriveSettleAnswer.Settled) {
                unsaved.markPlayerChange()
                realLineDesk.worldChanged()
                refreshOperationalTelemetry(ctx.world, ctx.stations)
            }
        }
    }

    /**
     * What [ask] answers on the GameCore thread; `null` when the game closes first or is too long about
     * it. Decision 2518: `null` too, at once and unasked, when another world was opened meanwhile: it
     * was asked of a train or a run of the one before.
     */
    private suspend fun <T : Any> askGameCore(ask: (LoopContext) -> T?): T? {
        if (closed) return null
        val answer = CompletableDeferred<T?>()
        val epoch = shownWorldEpoch
        enqueueCommand { ctx -> answer.complete(if (worldEpoch == epoch) ask(ctx) else null) }
        return withTimeoutOrNull(ASK_MILLIS) { answer.await() }
    }

    internal fun openPassport() = enqueueCommand { ctx -> readPassport(ctx) }

    /** Decision 2325: whether the pictures taken in this game fill the railway passport. */
    internal val keepsPostcards: Boolean get() = passportDesk.keepsPostcards

    /**
     * Decision 2325: keeps the postcards a picture is, on the GameCore thread, where the passport is.
     * Gives `null` where nothing is collected, or when the game closes first.
     */
    internal suspend fun keepPostcards(ids: List<String>): RailPassportStore.SaveResult? {
        if (closed) return null
        val answer = CompletableDeferred<RailPassportStore.SaveResult?>()
        enqueueCommand { answer.complete(passportDesk.keepPostcards(ids)) }
        return withTimeoutOrNull(KEEP_POSTCARDS_MILLIS) { answer.await() }
    }

    /**
     * Decision 2314: every station as the passport asks of it; as it is opened, and once a game day.
     * Decision 2507: returns whose stops of yesterday are still to be counted.
     */
    private fun readPassport(ctx: LoopContext): PassportDesk.Tally? {
        val lines = _lines.value
        val carries = lines.filter { !it.isFreight && it.assignedTrains > 0 }.mapTo(HashSet()) { it.index }
        val metrics = LongArray(GameCoreNative.STATION_DETAIL_STRIDE)
        val region = _region.value
        val stopsOfLine = HashMap<Int, MutableList<Long>>()
        val places = ArrayList<ExplorationBountyStation>()
        val stations = ctx.stations.mapNotNull { place ->
            if (!GameCoreNative.stationDetail(ctx.world, place.index, metrics, null)) return@mapNotNull null
            // Neither a depot nor a signal (bits 1 and 2), and not closed.
            val isStation = (metrics[1] and 3L) == 0L
            val isOpen = isStation && StationOperationKind.fromCode(metrics[2].toInt()) != StationOperationKind.CLOSED
            val calling = GameCoreNative.stationLines(ctx.world, place.index)
            calling?.forEach { stopsOfLine.getOrPut(it) { ArrayList() } += place.index.toLong() }
            places += ExplorationBountyStation(place.index.toLong(), place.name, !isStation, isStation && !isOpen, metrics[12], metrics[13])
            PassportStation(
                place.name, place.latitude, place.longitude,
                takesVisitors = isOpen && calling?.any { it in carries } == true,
                servedYesterday = isOpen && metrics[12] + metrics[13] > 0L,
                id = place.id,
                passengersYesterday = metrics[12] + metrics[13],
            )
        }
        return passportDesk.look(
            region?.regionId, (region?.anchorLatitudeE7 ?: 0L) / 1e7,
            stations,
            // Decision 2323: looked at again once they are in.
            realStations?.stations(region?.regionId) { enqueueCommand(::readPassport) },
            ExplorationBountyWorldSnapshot(
                StationMissions.countryCode(region?.regionId), (region?.anchorLongitudeE7 ?: 0L) / 1e7, places,
                lines.map { ExplorationBountyLine(it.id, stopsOfLine[it.index].orEmpty(), it.isFreight, it.assignedTrains > 0, it.hasRuns) },
            ),
        )
    }

    /**
     * Decision 2507: the first look at a new game day. Where the day before was played to its end in
     * this world, its stops are counted: GameCore's save is written here, on its thread, and read
     * through on another.
     */
    private fun passportDayBegins(ctx: LoopContext, day: Long) {
        val ended = passportDay.takeIf { it >= 0L && day == it + 1 }
        passportDay = day
        val tally = readPassport(ctx) ?: return
        if (ended == null) return
        val freight = _lines.value.filter { it.isFreight }.mapTo(HashSet()) { it.id }
        val save = saveBridge.saveWorld(ctx.world)
        thread(name = "PassportStops", isDaemon = true) {
            val stops = StationCallLog.stops(save, ended, freight) ?: return@thread
            enqueueCommand { passportDesk.count(tally, stops) }
        }
    }

    /** Selects a line index to stream detailed stop, dispatch & train status for (~1 Hz + immediate). */
    fun selectLine(index: Int?) {
        selectedLineIndex = index
        if (index == null) {
            _selectedLineDetail.value = null
            _selectedLineDispatch.value = null
        }
        operationalDirty = true
        wakeLoop()
    }

    /** Decision 1842: reads each line's stops once, for the network overview to draw as it opens. */
    fun requestNetworkLineStops() = enqueueCommand { ctx ->
        _networkLineStops.value = _lines.value.fold(emptyMap()) { known, line ->
            withMiniMapLineStops(known, readLineDetail(ctx.world, line))
        }
    }

    /** Decision 2034: reads the whole network once, as the records or the postcard open; what was read before goes at once. */
    fun requestNetworkSnapshot() {
        _networkSnapshot.value = null
        enqueueCommand { ctx ->
            val map = (_state.value as? SessionState.Running)?.map ?: return@enqueueCommand
            _networkSnapshot.value = NetworkSnapshot.read(
                map = map,
                region = _region.value,
                seconds = GameCoreNative.seconds(ctx.world),
                economy = readEconomySummary(ctx.world),
                lines = readLineSummaries(ctx.world),
                stopsOf = { GameCoreNative.lineStops(ctx.world, it) },
                capacityOf = { GameCoreNative.lineCapacityJson(ctx.world, it) },
            )
        }
    }

    /** Decision 1950: reads for [layer] from now on, a little every tick; `null` stops it. */
    fun setNetworkAnalysisLayer(layer: NetworkOverviewLayer?) {
        networkAnalysisLayer = layer
    }

    /** Selects a station index to stream flow, facility, serving-line and PIDS arrival details for. */
    fun selectStation(index: Int?) {
        selectedStationIndex = index
        if (index == null) _selectedStationDetail.value = null
        operationalDirty = true
        wakeLoop()
    }

    fun requestOperationalRefresh() {
        operationalDirty = true
        wakeLoop()
    }

    /** Schedules a rebuild of the static 3D corridor mesh around ([centerX], [centerZ]) on the GameCore thread. */
    fun requestScene3D(centerX: Float, centerZ: Float, radius: Float = 6500f) {
        pendingScene3D = Scene3DRequest(centerX, centerZ, radius)
        wakeLoop()
    }

    /**
     * Decision 2289: the landmarks the 3D map has stood on its land. Where the stations' own among
     * them are others than before, the land is built anew without the generic stations they take the
     * place of; told the same again, nothing is done.
     */
    fun setDrawnLandmarks(landmarks: List<RegionalLandmarkAnchor>) = enqueueCommand { ctx ->
        val stations = landmarks.filter { it.station != null }.sortedBy { it.name }
        if (GameCoreNative.setSuppressedStations(ctx.world, StationLandmark.pack(stations)) == 1) {
            stationLandmarks = stations
            buildScene3D(ctx.world, ctx.lastSceneRequest)?.let { _scene3d.value = it }
        }
    }

    /** Purchases & constructs a real Taiwan catalog corridor atomically on the GameCore thread. */
    fun buyCatalogLine(line: BuyableLineSummary, displayName: String, onBuiltLineIndex: ((Int) -> Unit)? = null) {
        enqueueForWorld(line.worldEpoch) { ctx ->
            unsaved.markPlayerChange()
            val result = GameCoreNative.buyLine(ctx.world, line.key)
            val status = result?.getOrNull(0)?.toInt() ?: GameCoreNative.STATUS_FAILED
            val spent = result?.getOrNull(1) ?: 0L
            val lineIdx = result?.getOrNull(2)?.toInt() ?: -1
            when (status) {
                GameCoreNative.STATUS_OK -> {
                    rebuildWorldGeometry(ctx)
                    refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
                    readScreenDoors(ctx.world)
                    emitFeedback(FeedbackKind.LINE_BUILT, FeedbackTone.SUCCESS, subject = displayName, amountCents = spent)
                    if (lineIdx >= 0) onBuiltLineIndex?.invoke(lineIdx)
                }
                GameCoreNative.STATUS_ALREADY_OWNED -> {
                    refreshCatalogLines(ctx.world)
                    emitFeedback(FeedbackKind.LINE_ALREADY_OWNED, FeedbackTone.WARNING, subject = displayName)
                }
                GameCoreNative.STATUS_INSUFFICIENT_FUNDS -> {
                    refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
                    emitFeedback(FeedbackKind.LINE_INSUFFICIENT_FUNDS, FeedbackTone.ERROR, subject = displayName)
                }
                else -> {
                    emitFeedback(FeedbackKind.LINE_BUILD_FAILED, FeedbackTone.ERROR, subject = displayName)
                }
            }
        }
    }

    /** Suspends or resumes service on [line] via real GameWorld service controls. */
    fun setLineOperating(line: LineSummary, operating: Boolean) {
        enqueueForWorld(line.worldEpoch) { ctx ->
            unsaved.markPlayerChange()
            val status = GameCoreNative.lineSetOperating(ctx.world, line.index, operating)
            refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = false)
            if (status == GameCoreNative.STATUS_OK) {
                emitFeedback(
                    kind = if (operating) FeedbackKind.DISPATCH_RESUMED else FeedbackKind.DISPATCH_SUSPENDED,
                    tone = if (operating) FeedbackTone.SUCCESS else FeedbackTone.WARNING,
                    subject = line.name,
                )
            } else {
                emitFeedback(FeedbackKind.DISPATCH_FAILED, FeedbackTone.ERROR, subject = line.name)
            }
        }
    }

    /** Buys, places, and assigns one consist to [line] atomically. */
    fun addTrainToLine(line: LineSummary) {
        enqueueForWorld(line.worldEpoch) { ctx ->
            unsaved.markPlayerChange()
            val res = GameCoreNative.lineAddTrain(ctx.world, line.index)
            val status = res?.getOrNull(0)?.toInt() ?: GameCoreNative.STATUS_FAILED
            val cost = res?.getOrNull(1) ?: 0L
            refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
            when (status) {
                GameCoreNative.STATUS_OK -> emitFeedback(
                    FeedbackKind.DISPATCH_TRAIN_ADDED, FeedbackTone.SUCCESS, subject = line.name, amountCents = cost,
                )
                GameCoreNative.STATUS_INSUFFICIENT_FUNDS -> emitFeedback(
                    FeedbackKind.DISPATCH_INSUFFICIENT_FUNDS, FeedbackTone.ERROR, subject = line.name,
                )
                else -> emitFeedback(FeedbackKind.DISPATCH_FAILED, FeedbackTone.ERROR, subject = line.name)
            }
        }
    }

    /** Unassigns, removes from track, and sells one consist from [line] atomically. */
    fun removeTrainFromLine(line: LineSummary) {
        enqueueForWorld(line.worldEpoch) { ctx ->
            unsaved.markPlayerChange()
            val res = GameCoreNative.lineRemoveTrain(ctx.world, line.index)
            val status = res?.getOrNull(0)?.toInt() ?: GameCoreNative.STATUS_FAILED
            val refund = res?.getOrNull(1) ?: 0L
            refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
            if (status == GameCoreNative.STATUS_OK) {
                emitFeedback(
                    FeedbackKind.DISPATCH_TRAIN_REMOVED, FeedbackTone.SUCCESS, subject = line.name, amountCents = refund,
                )
            } else {
                emitFeedback(FeedbackKind.DISPATCH_FAILED, FeedbackTone.ERROR, subject = line.name)
            }
        }
    }

    /** Updates target headway in minutes for headway-based lines. */
    fun setLineHeadway(line: LineSummary, headwayMinutes: Int) {
        enqueueForWorld(line.worldEpoch) { ctx ->
            unsaved.markPlayerChange()
            val status = GameCoreNative.lineSetHeadway(ctx.world, line.index, headwayMinutes)
            refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = false)
            if (status == GameCoreNative.STATUS_OK) {
                emitFeedback(
                    FeedbackKind.DISPATCH_HEADWAY_UPDATED, FeedbackTone.SUCCESS, subject = line.name, numericValue = headwayMinutes,
                )
            } else {
                emitFeedback(FeedbackKind.DISPATCH_FAILED, FeedbackTone.ERROR, subject = line.name)
            }
        }
    }

    /** Decision 1870: sets one period's headway of a line; the card says what became of it. */
    fun setLinePeriodHeadway(change: LineHeadwayChange) {
        enqueueForWorld(change.worldEpoch) { ctx ->
            unsaved.markPlayerChange()
            headwayDesk.apply(ctx.world, change)
            refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = false)
        }
    }

    /**
     * Decision 2441: builds, upgrades or demolishes a station's shops, and says what became of it.
     * The 3D map draws no shops, so the land is not built anew.
     */
    fun changeStationCommerce(request: StationCommerceRequest) {
        enqueueCommand { ctx ->
            val outcome = commerceDesk.apply(ctx.world, worldEpoch, request)
            if (outcome?.isDone == true) unsaved.markPlayerChange()
            refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
            if (outcome != null) {
                emitFeedback(
                    outcome.kind, outcome.tone, subject = request.stationName,
                    amountCents = outcome.priceCents, numericValue = outcome.level,
                )
            }
        }
    }

    /**
     * Decision 2515: expands a station a step, in the world as it is, and says what became of it.
     * The 3D map does not draw the expansion, so the land is not built anew.
     */
    fun expandStation(request: StationExpansionRequest) {
        enqueueCommand { ctx ->
            val outcome = expansionDesk.apply(ctx.world, worldEpoch, request)
            if (outcome?.isDone == true) unsaved.markPlayerChange()
            refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
            if (outcome != null) {
                emitFeedback(
                    outcome.kind, outcome.tone, subject = request.stationName,
                    amountCents = outcome.priceCents, numericValue = outcome.number.toInt(),
                )
            }
        }
    }

    /** Decision 2527: reads the rules, contracts and freight as a card of theirs opens; from then on they follow the clock. */
    internal fun refreshContractsFreight() {
        enqueueCommand { ctx -> _contractsFreight.value = contractsFreightDesk.state(ctx.world, worldEpoch) }
    }

    /**
     * Decision 2527: one press on the cards of the money rules, the deeper economy, the contracts and
     * freight, done in the world it was shown of and only while that still is as it was shown.
     * [subject] is the preset, contract, station or line as the card named it. The 3D map draws no
     * freight yard, so the land is not built anew.
     */
    internal fun changeContractsFreight(request: ContractsFreightRequest, subject: String = "") {
        enqueueForWorld(request.worldEpoch) { ctx ->
            val answer = contractsFreightDesk.apply(ctx.world, worldEpoch, request)
            if (answer == ContractsFreightAnswer.DONE) {
                unsaved.markPlayerChange()
                // What a line on offer costs, and whether the company can pay it, was worked out before this.
                realLineDesk.worldChanged()
            }
            refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
            if (answer != null) {
                val said = ContractsFreightFeedback.of(request, answer)
                emitFeedback(said.kind, said.tone, subject = subject, amountCents = said.amountCents)
            }
        }
    }

    /**
     * Exports real `SavedGame` JSON from GameCore and writes it to [SaveSlotRepository]. Decision 2518:
     * the game it was pressed in, never the next one under that game's name and day.
     */
    fun saveCurrentGame(slotName: String, isAutosave: Boolean = false) {
        val repo = saveRepository ?: return
        enqueueForWorld { ctx ->
            val saved = saveWorldToSlot(ctx, repo, slotName, isAutosave)
            if (saved != null) {
                // The world as it is lies on the disk: leaving now writes no second copy.
                if (isAutosave) unsaved.markSaved() else unsaved.markSavedByPlayer()
                _saveSlots.value = repo.listSlots()
                emitFeedback(FeedbackKind.SAVE_CREATED, FeedbackTone.SUCCESS, subject = saved.name)
            } else {
                emitFeedback(FeedbackKind.SAVE_FAILED, FeedbackTone.ERROR, subject = slotName)
            }
        }
    }

    private fun saveWorldToSlot(
        ctx: LoopContext,
        repo: SaveSlotRepository,
        slotName: String,
        isAutosave: Boolean,
    ): SaveSlotSummary? {
        val eco = readEconomySummary(ctx.world)
        val stats = SlotStats(
            dayNumber = (GameCoreNative.seconds(ctx.world) / 86_400L + 1L).toInt().coerceAtLeast(1),
            balanceCents = eco?.balanceCents ?: 0L,
            lineCount = eco?.lineCount ?: 0,
            stationCount = eco?.passengerStationCount ?: 0,
            trainCount = eco?.trainCount ?: 0,
        )
        // Decision 1283: the paused lines' file names this very save; writeSlot reads it before the world changes.
        val gameRow = if (isAutosave) trainAppearanceDesk.row else trainAppearanceDesk.rowForSaveByHand()
        return writeSlot(repo, saveBridge, ctx.world, slotName, isAutosave, stats, gameRow)
            ?.also { if (!isAutosave) trainAppearanceDesk.savedByHand(it.gameRow) }
    }

    /**
     * Decision 1419: saves the world to the autosave when it changed since it
     * was last saved, on the GameCore thread. A save that fails keeps the
     * autosave there was and tells the player ([notice]).
     */
    private fun autosave(ctx: LoopContext) {
        val repo = saveRepository ?: return
        // A look at the bundled game does not take the place of the player's own.
        if (!continueSavedGame) return
        val result = unsaved.saveIfPending {
            saveWorldToSlot(ctx, repo, autosaveName(), isAutosave = true) != null
        }
        when (result) {
            AutosaveResult.SAVED -> _saveSlots.value = repo.listSlots()
            AutosaveResult.FAILED -> _notice.value = SessionNotice.AUTOSAVE_FAILED
            AutosaveResult.NOTHING_TO_SAVE -> Unit
        }
    }

    /**
     * Decision 1419: the app left the screen. Saves what changed and waits up
     * to [waitMillis] for it, since the system may end the process any time
     * after; a save that takes longer goes on by itself, and one cut short
     * leaves the autosave before it ([SaveSlotRepository]). `true` when the
     * save is done (or there was nothing to save) within the wait.
     */
    fun autosaveIfChanged(waitMillis: Long = 0L): Boolean {
        if (saveRepository == null || !continueSavedGame || closed || _state.value !is SessionState.Running) return true
        val done = CountDownLatch(1)
        pendingCommands.add { ctx ->
            try {
                autosave(ctx)
            } finally {
                done.countDown()
            }
        }
        wakeLoop()
        if (waitMillis <= 0L) return false
        return try {
            done.await(waitMillis, TimeUnit.MILLISECONDS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
            false
        }
    }

    /**
     * Decision 1421: saves the game on the screen to a slot of its own named
     * [slotName] before another world takes its place (the player chose
     * "save and continue"). By hand, not the autosave: the next game's
     * autosaves would push an autosave out. `false` when it was not written.
     */
    private fun saveBeforeSwitch(ctx: LoopContext, slotName: String): Boolean {
        val repo = saveRepository
        val saved = if (repo != null) saveWorldToSlot(ctx, repo, slotName, isAutosave = false) else null
        if (saved == null || repo == null) {
            emitFeedback(FeedbackKind.SAVE_FAILED, FeedbackTone.ERROR, subject = slotName)
            return false
        }
        unsaved.markSavedByPlayer()
        _saveSlots.value = repo.listSlots()
        return true
    }

    /**
     * Loads a previously saved slot from disk and hot-swaps the active native GameWorld.
     * Decision 1421: with [saveFirstAs], the game on the screen is saved under
     * that name first, and stays when it cannot be.
     */
    fun loadSaveSlot(slot: SaveSlotSummary, saveFirstAs: String? = null, onLoaded: (() -> Unit)? = null) {
        val repo = saveRepository ?: return
        val leaving = shownWorldEpoch
        enqueueWorldLoad(WorldLoadKind.SAVE, slot.name) { ctx, load ->
            var opened: OpenedSave? = null
            val outcome = switchWorld(
                // Decision 2518: the game to keep, not one opened since: asked for twice, the first took it away.
                saveFirst = saveFirstAs?.takeIf { worldEpoch == leaving }?.let { name -> { saveBeforeSwitch(ctx, name) } },
                load = load,
                discard = { save -> saveBridge.free(save.world) },
                // Decision 1419: a save that cannot be read, or has no map, leaves the game as it is.
                open = { openSlot(repo, slot, saveBridge) },
                swap = { save ->
                    opened = save
                    swapActiveWorld(ctx, save.world, fresh = false, gameRow = save.slot.gameRow)
                },
            )
            val loaded = opened
            if (outcome != WorldSwitchOutcome.SWITCHED || loaded == null) {
                // A save that failed first has said so itself.
                if (outcome == WorldSwitchOutcome.OPEN_FAILED) {
                    emitFeedback(FeedbackKind.SAVE_FAILED, FeedbackTone.ERROR, subject = slot.name)
                }
                return@enqueueWorldLoad
            }
            // Decision 1283 / 1419: the save stays loaded whatever became of its
            // paused lines' file; when GameCore refused it (-1, -2) or it is
            // damaged, the player is told the lines will not resume as they ran.
            if (loaded.suspended.isIncomplete) {
                emitFeedback(FeedbackKind.SAVE_LOADED_PAUSED_LINES_LOST, FeedbackTone.WARNING, subject = slot.name)
            } else {
                emitFeedback(FeedbackKind.SAVE_LOADED, FeedbackTone.SUCCESS, subject = slot.name)
            }
            onLoaded?.invoke()
        }
    }

    /** Deletes a saved slot from disk and refreshes [saveSlots]. */
    fun deleteSaveSlot(slot: SaveSlotSummary) {
        val repo = saveRepository ?: return
        enqueueCommand { _ ->
            if (repo.deleteSlot(slot.id)) {
                _saveSlots.value = repo.listSlots()
                trainAppearanceDesk.deleted(slot.id, _saveSlots.value)
                emitFeedback(FeedbackKind.SAVE_DELETED, FeedbackTone.WARNING, subject = slot.name)
            } else {
                emitFeedback(FeedbackKind.SAVE_FAILED, FeedbackTone.ERROR, subject = slot.name)
            }
        }
    }

    /** Decision 2609: inspects the saves' health under the repository's own write lock. */
    fun inspectSaveHealth(): SaveHealthReport? = saveRepository?.inspectHealth()

    /**
     * Restarts the bundled Taipei–Taoyuan Airport MRT live demo world.
     * Decision 1421: [saveFirstAs] as for [loadSaveSlot].
     */
    fun startFreshDemo(label: String, saveFirstAs: String? = null, onStarted: (() -> Unit)? = null) {
        startNewWorld(label, saveFirstAs, onStarted) {
            runCatching { saveBridge.load(save()) }.getOrNull()
        }
    }

    /**
     * Starts a fresh Taipei–Taoyuan Taiwan game with NT$ 150M management capital (or free play).
     * Decision 1421: [saveFirstAs] as for [loadSaveSlot].
     * Decision 2534: [options] are the world's before it is opened.
     */
    internal fun startTaiwanNewGame(
        label: String,
        managementMode: Boolean = true,
        options: NewGameOptions = NewGameOptions(),
        saveFirstAs: String? = null,
        onStarted: (() -> Unit)? = null,
    ) {
        startNewWorld(label, saveFirstAs, onStarted) {
            options.begin(GameCoreNative.createTaiwanNewWorld(managementMode), managementMode)
        }
    }

    /**
     * Decision 1741: starts a fresh game on one of decision 1738's five launch maps
     * ([LaunchRegions.IDS]) in management mode or free play. A map the game does not
     * sell opens nothing and says the game could not start. Whether the player may
     * start it ([NewRegionPicker.decide]) is asked before; [onStarted] runs once the
     * world is open (the free first map is recorded then).
     * Decision 1421: [saveFirstAs] as for [loadSaveSlot].
     * Decision 2534: [options] are the world's before it is opened.
     */
    internal fun startRegionNewGame(
        label: String,
        regionId: String,
        managementMode: Boolean = true,
        options: NewGameOptions = NewGameOptions(),
        saveFirstAs: String? = null,
        onStarted: (() -> Unit)? = null,
    ) {
        startNewWorld(label, saveFirstAs, onStarted) {
            if (regionId !in LaunchRegions.IDS) {
                null
            } else {
                try {
                    options.begin(GameCoreNative.createRegionNewWorld(regionId, managementMode), managementMode)
                } catch (_: LinkageError) {
                    null
                }
            }
        }
    }

    /**
     * Decision 2559: [block] opens another world on the GameCore thread, with the ticket the player may
     * cancel it by. Pressed again while one is on its way, it does nothing. However it ends, the
     * screen's loading card goes with it.
     */
    private fun enqueueWorldLoad(kind: WorldLoadKind, label: String, block: (LoopContext, WorldLoadDesk.Ticket) -> Unit) {
        if (closed) return
        val load = worldLoads.begin(kind, label) ?: return
        enqueueCommand { ctx ->
            try {
                block(ctx, load)
            } finally {
                load.end()
            }
        }
    }

    private fun startNewWorld(label: String, saveFirstAs: String?, onStarted: (() -> Unit)?, create: () -> Long?) {
        val leaving = shownWorldEpoch
        enqueueWorldLoad(WorldLoadKind.NEW_GAME, label) { ctx, load ->
            val outcome = switchWorld(
                // Decision 2518: as in [loadSaveSlot].
                saveFirst = saveFirstAs?.takeIf { worldEpoch == leaving }?.let { name -> { saveBeforeSwitch(ctx, name) } },
                load = load,
                discard = { world -> saveBridge.free(world) },
                open = { create()?.takeIf { it != 0L } },
                swap = { world -> swapActiveWorld(ctx, world, fresh = true) },
            )
            when (outcome) {
                WorldSwitchOutcome.SWITCHED -> {
                    emitFeedback(FeedbackKind.NEW_GAME_STARTED, FeedbackTone.SUCCESS, subject = label)
                    onStarted?.invoke()
                }
                WorldSwitchOutcome.OPEN_FAILED -> emitFeedback(FeedbackKind.SAVE_FAILED, FeedbackTone.ERROR, subject = label)
                // The save that failed first has said so itself; the player knows what they cancelled.
                WorldSwitchOutcome.SAVE_FAILED, WorldSwitchOutcome.CANCELLED -> Unit
            }
        }
    }

    /**
     * Decision 1283 / 1296: follows train [trainId] ([followedTrain] each tick), or stops
     * following with `null`. Read-only: the world does not change.
     */
    fun followTrain(trainId: Long?) {
        if (trainId != null) {
            idleFollowActive = false
            unboughtTrainsRuntime.clearIdleFollow()
        }
        followTracker.followTrain(trainId)
        wakeLoop()
    }

    /**
     * Decision 2491: enables or disables sticky idle follow on unbought ambient real trains
     * when no player train is currently selected/on track, anchored around `(focusSceneX, focusSceneZ)`.
     */
    fun setIdleFollowUnbought(
        active: Boolean,
        focusSceneX: Double = idleFollowFocusX,
        focusSceneZ: Double = idleFollowFocusZ,
    ) {
        idleFollowActive = active
        if (focusSceneX.isFinite()) idleFollowFocusX = focusSceneX
        if (focusSceneZ.isFinite()) idleFollowFocusZ = focusSceneZ
        if (!active) {
            unboughtTrainsRuntime.clearIdleFollow()
        } else if (followTracker.followedTrainId == null && unboughtTrainsRuntime.hasTraffic) {
            unboughtTrainsRuntime.updateIdleFollow(
                enabled = true,
                focusSceneX = idleFollowFocusX,
                focusSceneZ = idleFollowFocusZ,
            )
        }
    }

    /**
     * Decision 1712: the trains the 3D map draws, by number; each tick then reads
     * their per-car poses into [WorldFrame.carPoses]. An empty set (the 3D map
     * closed) reads none. Read-only: the world does not change.
     */
    fun requestCarPoses(trainIds: IntArray) {
        carPoseTrainIds = trainIds.copyOf()
    }

    /** The app left the screen or came back: game time stands still meanwhile. */
    fun setForeground(foreground: Boolean) {
        this.foreground = foreground
        wakeLoop()
    }

    /**
     * Ends the game. Decision 1419: the GameCore thread saves what changed
     * since the last save before it frees the world, and [waitMillis] waits
     * for that (the thread is woken, not interrupted, so the save is not cut).
     */
    fun close(waitMillis: Long = 0L) {
        closed = true
        wakeLoop()
        if (waitMillis > 0L) {
            try {
                loop.join(waitMillis)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        }
    }

    private fun readRegion(world: Long): WorldRegionInfo? {
        val fields = LongArray(GameCoreNative.REGION_INFO_STRIDE)
        val id = GameCoreNative.region(world, fields) ?: return null
        return WorldRegionInfo.from(fields, id)
    }

    private fun rebuildWorldGeometry(ctx: LoopContext) {
        _region.value = readRegion(ctx.world)
        val anchor = GameCoreNative.anchor(ctx.world) ?: return
        ctx.stations = stations(ctx.world)
        ctx.mapRevision += 1L
        _state.value = SessionState.Running(
            WorldMap(anchor[0], anchor[1], GameCoreNative.tracks(ctx.world), ctx.stations, ctx.mapRevision),
        )
        buildScene3D(ctx.world, ctx.lastSceneRequest)?.let { _scene3d.value = it }
    }

    private fun swapActiveWorld(ctx: LoopContext, newWorld: Long, fresh: Boolean, gameRow: String? = null) {
        GameCoreNative.free(ctx.world)
        ctx.world = newWorld
        stationLandmarks = emptyList()
        worldEpoch += 1L
        // Decision 2507: read anew, though the other world may stand at the same day.
        passportDay = -1L
        ctx.appliedSpeed = null
        realLineDesk.worldChanged()
        trainCarsDesk.close()
        economyDesk.reset()
        _contractsFreight.value = null
        insolvencyMonitor.reset()
        _insolvencyBanner.value = null
        _isFreePlayLocked.value = false
        insolvencyScenarioDay = Long.MIN_VALUE
        signalAlertDebouncer.reset()
        _signalAlerts.value = null
        _signalAlertState.value = SignalAlertPresentationState.EMPTY
        _signalAlertMarkers2D.value = emptyList()
        trainAppearanceDesk.opened(gameRow)
        selectedLineIndex = null
        selectedStationIndex = null
        followTracker.followTrain(null)
        // Decision 1419: another world is on the screen than the one last saved.
        unsaved.mark()
        // Decision 1421: one just begun, or a save read back; its trains' lines are asked anew.
        unsaved.worldOpened(fresh)
        if (trainLineDirectory.clear()) _trainLines.value = emptyMap()
        trainBoardDirectory.clear()
        _trainBoards.value = emptyMap()
        trainLinesDue = true
        if (trainServiceDirectory.clear()) _trainServices.value = emptyMap()
        onTimeTrainLook.clear()
        _lineOnTime.value = false
        _networkLineStops.value = emptyMap()
        _networkSnapshot.value = null
        ctx.analysis.clear()
        _networkAnalysis.value = NetworkAnalysis()
        _selectedLineDetail.value = null
        _selectedLineDispatch.value = null
        _selectedStationDetail.value = null
        ctx.lastSceneRequest = Scene3DRequest(0f, 0f, 6500f)
        screenDoors.value = ScreenDoorPlan.EMPTY
        _acquiredRealLineIds.value = emptySet()
        unboughtTrafficMapLoaded = null
        unboughtTrainsRuntime.resetForWorldSwap()
        mapRain = null
        rebuildWorldGeometry(ctx)
        refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
        // Decision 2518: from here on the screen has this world's lines and books, not the last one's.
        shownWorldEpoch = worldEpoch
        readScreenDoors(ctx.world)
        ensureUnboughtTrafficLoaded(_region.value)
    }

    private fun run(load: WorldLoadDesk.Ticket?) {
        // Decision 2559: cancelled before its turn came.
        if (load?.isWanted != true) return
        try {
            openAndRun(load)
        } finally {
            load.end()
        }
    }

    private fun openAndRun(load: WorldLoadDesk.Ticket) {
        // Decision 2593 (AUD-07): first access runs SaveSlotRepository's lazy interrupted-write recovery off the main thread.
        saveRepository?.let { _saveSlots.value = it.listSlots() }
        // Decision 1419: where the player left, else the bundled game.
        val opened = try {
            openColdStart(saveRepository.takeIf { continueSavedGame }, saveBridge, save)
        } catch (failure: Exception) {
            openingFailed(load, LoadFailure.GAME_UNREADABLE, failure.message ?: failure.toString())
            return
        } catch (failure: LinkageError) {
            // The library is missing, or did not load an earlier time.
            openingFailed(load, LoadFailure.ENGINE_UNAVAILABLE, failure.message ?: failure.toString())
            return
        }
        // Decision 2559: cancelled while it was read. Nobody sees this world, and its save is no suspect.
        if (!load.take()) {
            launchGuard?.markLoadEnded()
            saveBridge.free(opened.world)
            return
        }
        val initialReq = pendingScene3D ?: Scene3DRequest(0f, 0f, 6500f)
        pendingScene3D = null
        val ctx = LoopContext(
            world = opened.world,
            stations = emptyList(),
            mapRevision = 0L,
            lastSceneRequest = initialReq,
            appliedSpeed = null,
            readLoadLine = { world, index ->
                _lines.value.firstOrNull { it.index == index }?.let { line ->
                    LoadLine(readLineDetail(world, line).stops.map { it.stationIndex }, line.isRing, line.isFreight)
                }
            },
        )
        var running = false
        var closedInOrder = false
        try {
            val anchor = GameCoreNative.anchor(ctx.world)
            if (anchor == null) {
                // The app lives and says what happened: no suspect for the next start.
                launchGuard?.markLoadEnded()
                openingFailed(load, LoadFailure.GAME_UNREADABLE, "The save has no place on the Earth.")
                return
            }
            // The save written last, read whole, is already on the disk; anything
            // else on the screen (an earlier save, the bundled game) is not.
            if (opened.isNewestSaveAsWritten) unsaved.markSaved() else unsaved.mark()
            unsaved.worldOpened(fresh = opened.slot == null)
            trainAppearanceDesk.opened(opened.slot?.gameRow)
            opened.notice?.let { _notice.value = it }
            running = true
            _region.value = readRegion(ctx.world)
            ctx.stations = stations(ctx.world)
            ctx.mapRevision = 1L
            _state.value = SessionState.Running(
                WorldMap(anchor[0], anchor[1], GameCoreNative.tracks(ctx.world), ctx.stations, ctx.mapRevision),
            )
            load.end()
            buildScene3D(ctx.world, ctx.lastSceneRequest)?.let { _scene3d.value = it }

            if (initialAdvanceTicks > 0) {
                GameCoreNative.setSpeed(ctx.world, 6000)
                GameCoreNative.advance(ctx.world, initialAdvanceTicks)
                unsaved.mark()
            }

            refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = true)
            readScreenDoors(ctx.world)
            ensureUnboughtTrafficLoaded(_region.value)
            operationalDirty = false

            var capacity = 64
            var buffer = trainBuffer(capacity)
            var buffer3d = train3dBuffer(capacity)
            val lightingBuf = FloatArray(GameCoreNative.LIGHTING_3D_FLOATS)
            // Decision 1980: the followed train alone is read with its turnouts, which counts them;
            // every other question (trainLineBuf, the analysis) keeps the shorter buffer.
            val followBuf = DoubleArray(GameCoreNative.TRAIN_FOLLOW_COUNTED_STRIDE)
            var countsTurnouts = false
            val trainLineBuf = DoubleArray(GameCoreNative.TRAIN_FOLLOW_STRIDE)
            // Decision 1421: a train's line index is field 8 of what trainFollow writes.
            val lineIndexOfTrain: (Long) -> Int? = { id ->
                if (GameCoreNative.trainFollow(ctx.world, id, trainLineBuf) > TRAIN_FOLLOW_LINE_FIELD) {
                    trainLineBuf[TRAIN_FOLLOW_LINE_FIELD].toInt()
                } else {
                    null
                }
            }
            // Decision 1962: how late a train runs is field 12, -1 for a train without a service.
            val serviceOfTrain: (Long) -> Int? = { id ->
                if (GameCoreNative.trainFollow(ctx.world, id, trainLineBuf) > TRAIN_FOLLOW_LATENESS_FIELD) {
                    FleetStatusMath.lateMinutes(trainLineBuf[TRAIN_FOLLOW_LATENESS_FIELD])
                } else {
                    null
                }
            }
            // Decision 2223: how many seconds late a train of a line runs, `null` for one of none or without a service.
            val latenessOfTrain: (Long) -> Double? = { id ->
                if (GameCoreNative.trainFollow(ctx.world, id, trainLineBuf) > TRAIN_FOLLOW_LATENESS_FIELD &&
                    trainLineBuf[TRAIN_FOLLOW_LINE_FIELD] >= 0
                ) {
                    trainLineBuf[TRAIN_FOLLOW_LATENESS_FIELD].takeIf { it >= 0 }
                } else {
                    null
                }
            }
            var telemetryTicks = 0
            var next = System.nanoTime()
            while (!closed) {
                // Drain queued interactive mutations immediately on the single GameCore thread.
                while (!closed) {
                    val cmd = pendingCommands.poll() ?: break
                    cmd(ctx)
                }

                pendingScene3D?.let { req ->
                    pendingScene3D = null
                    ctx.lastSceneRequest = req
                    buildScene3D(ctx.world, req)?.let { _scene3d.value = it }
                }

                val speed = _speed.value
                if (speed != ctx.appliedSpeed) {
                    GameCoreNative.setSpeed(ctx.world, speed.tenthsPerTick)
                    ctx.appliedSpeed = speed
                }
                val start = System.nanoTime()
                if (foreground && speed != Speed.PAUSED) {
                    GameCoreNative.advance(ctx.world, 1)
                    unsaved.mark()
                }
                val advanced = System.nanoTime()
                var count = GameCoreNative.trains(ctx.world, buffer)
                if (count > capacity) {
                    capacity = count * 2
                    buffer = trainBuffer(capacity)
                    buffer3d = train3dBuffer(capacity)
                    count = GameCoreNative.trains(ctx.world, buffer)
                }
                val count3d = GameCoreNative.trains3d(ctx.world, buffer3d)
                val read = System.nanoTime()
                val trains = DoubleArray(count * GameCoreNative.TRAIN_STRIDE)
                buffer.asDoubleBuffer().get(trains)
                val safe3d = minOf(count3d, capacity)
                val trains3d = FloatArray(safe3d * GameCoreNative.TRAIN_3D_STRIDE)
                buffer3d.asFloatBuffer().get(trains3d)
                // Decision 1712: the drawn trains' cars where GameCore stands them, this same tick.
                val carPoses = carPoseSource.fetch(ctx.world, carPoseTrainIds, scene3DRegionFor(_region.value))
                val tod = GameCoreNative.timeOfDay(ctx.world)
                GameCoreNative.lighting3d(ctx.world, lightingBuf)
                val seconds = GameCoreNative.seconds(ctx.world)
                _frame.value = WorldFrame(
                    seconds = seconds,
                    timeOfDaySeconds = tod,
                    lighting3d = lightingBuf.copyOf(),
                    tenthsPerTick = speed.tenthsPerTick,
                    trainCount = count,
                    trains = trains,
                    train3dCount = safe3d,
                    trains3d = trains3d,
                    advanceNanos = advanced - start,
                    readNanos = read - advanced,
                    carPoses = carPoses,
                    rains = mapRain?.falls(seconds) == true,
                )

                // Decision 2491: project unbought ambient real trains (strict zero-overhead no-op when absent).
                if (unboughtTrainsRuntime.hasTraffic) {
                    val wantIdleFollow = idleFollowActive && followTracker.followedTrainId == null && safe3d == 0
                    val pace = if (foreground && speed != Speed.PAUSED) speed.tenthsPerTick.toDouble() else 0.0
                    unboughtTrainsRuntime.step(
                        gameSeconds = seconds,
                        timeOfDaySeconds = tod,
                        region = _region.value,
                        stations = ctx.stations,
                        idleFollowEnabled = wantIdleFollow,
                        focusSceneX = idleFollowFocusX,
                        focusSceneZ = idleFollowFocusZ,
                        pace = pace,
                    )
                }

                val followedId = followTracker.followedTrainId
                if (followedId == null && countsTurnouts) {
                    // The same train followed again later is counted anew.
                    GameCoreNative.trainFollow(ctx.world, GameCoreNative.NO_TRAIN, followBuf)
                    countsTurnouts = false
                }
                var ridden: TrainFollowState? = null
                followedId?.let { id ->
                    countsTurnouts = true
                    val written = GameCoreNative.trainFollow(ctx.world, id, followBuf)
                    val snapshot = TrainFollowState.fromFields(followBuf, written)
                        ?.copy(canDriveByHand = manualDriveDesk.canDrive(ctx.world, id))
                    followTracker.publishIfMatching(id, snapshot)
                    ridden = snapshot
                }
                // Decision 2314.
                val carriesPassengers = ridden?.let { train ->
                    !train.isDeadheading && _lines.value.firstOrNull { it.index == train.lineIndex }?.isFreight != true
                } ?: true
                passportDesk.observe(_region.value?.regionId, ridden?.trainId, isRidingAtRailLevel, carriesPassengers) {
                    ridden?.takeIf { it.isWaitingAtStation }?.currentStationIndex?.let { at ->
                        ctx.stations.getOrNull(at)?.let { place -> at to PassportStation(place.name, place.latitude, place.longitude) }
                    }
                }
                val day = GameCoreNative.seconds(ctx.world) / SECONDS_PER_DAY
                if (day != passportDay) {
                    // What yesterday brought is known now.
                    passportDayBegins(ctx, day)
                }
                // Decision 2485: midnight scenario judgement updates `insolventDays` and `outcome`.
                // Only serialized once per game day while an active challenge is running.
                if (day != insolvencyScenarioDay) {
                    insolvencyScenarioDay = day
                    if (insolvencyMonitor.currentScenario?.isActive == true) {
                        insolvencyMonitor.setScenario(InsolvencyScenarioReader.parse(saveBridge.saveWorld(ctx.world)))
                        _isFreePlayLocked.value = insolvencyMonitor.isFreePlayLocked
                        _economy.value?.let { updateInsolvencyState(it) }
                    }
                }

                telemetryTicks += 1
                if (trainLinesDue || operationalDirty || telemetryTicks >= TELEMETRY_DIVISOR) {
                    // Decision 1421: once a second (and at once after a command), a few trains at a time.
                    trainLinesDue = false
                    if (trainLineDirectory.update(trains3d, safe3d, lineIndexOfTrain)) {
                        _trainLines.value = trainLineDirectory.snapshot()
                    }
                }
                // Decision 1962: only while the train panel is open, a few trains each tick.
                val servicesChanged = if (_trainServices.subscriptionCount.value > 0) {
                    trainServiceDirectory.update(trains3d, safe3d, serviceOfTrain)
                } else {
                    trainServiceDirectory.clear()
                }
                if (servicesChanged) _trainServices.value = trainServiceDirectory.snapshot()
                if (telemetryTicks >= TELEMETRY_DIVISOR && _lineOnTime.subscriptionCount.value > 0) {
                    _lineOnTime.value = onTimeTrainLook.look(trains3d, safe3d, latenessOfTrain)
                }
                if (operationalDirty || telemetryTicks >= TELEMETRY_DIVISOR) {
                    if (operationalDirty) trainBoardDirectory.clear()
                    readTrainBoards(ctx, trainLineBuf)
                    val includeCatalog = operationalDirty
                    operationalDirty = false
                    telemetryTicks = 0
                    refreshOperationalTelemetry(ctx.world, ctx.stations, includeCatalog = includeCatalog)
                }

                networkAnalysisLayer?.takeIf { foreground }?.let { layer ->
                    val until = System.nanoTime() + ANALYSIS_NANOS
                    ctx.analysis.step(
                        layer = layer,
                        seconds = GameCoreNative.seconds(ctx.world),
                        trainIds = { List(safe3d) { row -> trainIdAt(trains3d, row) } },
                        stationIndices = ctx.passengerStations,
                        mayAsk = { System.nanoTime() < until },
                    )?.let { _networkAnalysis.value = it }
                }

                // A tick every tenth of a second; wakes immediately if an interactive command arrives.
                next = maxOf(next + TICK_NANOS, System.nanoTime())
                val wait = next - System.nanoTime()
                if (wait > 0 && pendingCommands.isEmpty()) {
                    wakeLock.withLock {
                        if (!closed && pendingCommands.isEmpty() && !operationalDirty) {
                            wakeCondition.awaitNanos(wait)
                        }
                    }
                }
            }
            closedInOrder = true
        } catch (_: InterruptedException) {
            // Closed.
        } finally {
            // Decision 1419: nothing unsaved is lost when the game closes.
            if (running) {
                Thread.interrupted()
                try {
                    autosave(ctx)
                } catch (_: RuntimeException) {
                    // The world is freed all the same.
                }
                // Decision 1421: the game ran and was closed in order, so this start
                // leaves no suspect. A loop ended by an error keeps its mark.
                if (closedInOrder) launchGuard?.markLaunchStable()
            }
            GameCoreNative.free(ctx.world)
        }
    }

    /** Decision 2559: says why the cold start did not open, unless the player has cancelled it. The load ends first, so that [retry] can begin another. */
    private fun openingFailed(load: WorldLoadDesk.Ticket, failure: LoadFailure, detail: String) {
        if (!load.take()) return
        load.end()
        _state.value = SessionState.Failed(failure, detail)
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
        val tunnels = Tunnels3D.of(GameCoreNative.tunnels3D(world, req.centerX, req.centerZ, req.radius), GameCoreNative.tunnelOpenings(world))
        val elapsed = System.nanoTime() - t0
        return Scene3DMeshData(vCount, iCount, vertices, indices, req.centerX, req.centerZ, elapsed, screenDoors, stationRails(world), tunnels)
            .also { it.roadIndexCount = NightStreets3D.moveRoadsLast(vertices, indices, iCount) }
    }

    /** Decision 2289: [Scene3DMeshData.stationRails] of the land just built. */
    private fun stationRails(world: Long): Map<String, Float> {
        if (stationLandmarks.isEmpty()) return emptyMap()
        val heights = GameCoreNative.suppressedStationRails(world) ?: return emptyMap()
        return stationLandmarks.map { it.name }.zip(heights.asIterable()).filter { it.second.isFinite() }.toMap()
    }

    /** Decision 2035: after [refreshCatalogLines], whose names tell the lines built from the catalog. */
    private fun readScreenDoors(world: Long) {
        val hasLines = _lines.value.isNotEmpty()
        // Decision 2331: the weather's seed is in the same save, and never changes while the world is open.
        val save = if (hasLines || mapRain == null) GameCoreNative.saveWorld(world) else null
        if (mapRain == null) mapRain = MapRain.of(save)
        if (save != null) {
            insolvencyMonitor.setScenario(InsolvencyScenarioReader.parse(save))
            _isFreePlayLocked.value = insolvencyMonitor.isFreePlayLocked
            insolvencyScenarioDay = GameCoreNative.seconds(world).floorDiv(SECONDS_PER_DAY)
            _economy.value?.let { updateInsolvencyState(it) }
        }
        screenDoors.value = if (!hasLines) ScreenDoorPlan.EMPTY else ScreenDoorPlan.of(
            save,
            _buyableLines.value.map { CatalogLineName(it.key, it.defaultName, it.code) },
        )
        // Decision 2491: keep acquired real line IDs synchronized with GameCore acquisitions & owned catalog lines.
        val acquired = AcquiredRealLineIdsReader.read(save, _buyableLines.value)
        _acquiredRealLineIds.value = acquired
        unboughtTrainsRuntime.setAcquiredRealLineIds(acquired)
    }

    /** Decision 2491: loads the active region's bundled/PAD real-railway timetables off the GameCore thread. */
    private fun ensureUnboughtTrafficLoaded(region: WorldRegionInfo?) {
        val files = realRailwayFiles ?: return
        val map = UnboughtRealTrainsDataLoader.mapFor(region)
        if (map == null || region == null) {
            unboughtTrafficMapLoaded = null
            unboughtTrainsRuntime.setTraffic(null)
            return
        }
        if (map == unboughtTrafficMapLoaded) return
        unboughtTrafficMapLoaded = map
        val targetRegion = region
        val epoch = worldEpoch
        thread(name = "UnboughtRealTrains", isDaemon = true) {
            val built = runCatching {
                val data = RealRailwayData.read(
                    taiwan = map == RealRailwayMap.TAIWAN,
                    own = { name -> files.read(map, name) },
                    installed = { name -> files.read(RealRailwayMap.TAIWAN, name) },
                )
                UnboughtRealTrainsDataLoader.buildTraffic(data, targetRegion)
            }.getOrNull()
            // Decision 2518: another world of the same map may lie elsewhere on it, and reads its own.
            enqueueForWorld(epoch) { _ ->
                if (unboughtTrafficMapLoaded == map) {
                    unboughtTrainsRuntime.setTraffic(built)
                }
            }
        }
    }

    private fun stations(world: Long): List<StationPlace> {
        val place = DoubleArray(3)
        val detailMetrics = LongArray(GameCoreNative.STATION_DETAIL_STRIDE)
        val scenePos = GameCoreNative.stationsScenePos(world) ?: FloatArray(0)
        return (0 until GameCoreNative.stationCount(world)).mapNotNull { index ->
            GameCoreNative.station(world, index, place)?.let { name ->
                val p = index * 3
                val sx = if (p + 2 < scenePos.size) scenePos[p] else 0f
                val sy = if (p + 2 < scenePos.size) scenePos[p + 1] else 0f
                val sz = if (p + 2 < scenePos.size) scenePos[p + 2] else 0f
                val stationId = if (GameCoreNative.stationDetail(world, index, detailMetrics, null)) detailMetrics[0] else 0L
                StationPlace(
                    name = String(name, Charsets.UTF_8),
                    longitude = place[0],
                    latitude = place[1],
                    isDepot = place[2] == 2.0,
                    sceneX = sx,
                    sceneY = sy,
                    sceneZ = sz,
                    index = index,
                    id = stationId,
                )
            }
        }
    }

    private fun refreshOperationalTelemetry(
        world: Long,
        stations: List<StationPlace>,
        includeCatalog: Boolean = false,
        refreshEconomyDetail: Boolean = economyDesk.hasDetailSubscribers,
    ) {
        readEconomySummary(world)?.let { summary ->
            _economy.value = summary
            updateInsolvencyState(summary)
        }
        if (refreshEconomyDetail) economyDesk.refreshDetail(world)
        if (_contractsFreight.subscriptionCount.value > 0) _contractsFreight.value = contractsFreightDesk.state(world, worldEpoch)
        val linesSnapshot = readLineSummaries(world)
        _lines.value = linesSnapshot
        trainAppearanceDesk.lines(world, linesSnapshot, _region.value?.regionId)

        val lineIdx = selectedLineIndex
        if (lineIdx != null && lineIdx in linesSnapshot.indices) {
            _selectedLineDetail.value = readLineDetail(world, linesSnapshot[lineIdx])
            _selectedLineDispatch.value = readLineDispatchState(world, lineIdx)
        } else {
            _selectedLineDetail.value = null
            _selectedLineDispatch.value = null
        }
        headwayDesk.refresh(world, lineIdx?.takeIf { it in linesSnapshot.indices })

        val stationIdx = selectedStationIndex
        _selectedStationDetail.value = if (stationIdx != null && stationIdx in stations.indices) {
            readStationDetail(world, stations[stationIdx])
        } else {
            null
        }

        // Decision 1741: the advisor cards' live snapshots of the same moment.
        _advisorTelemetry.value = LiveAdvisorTelemetryReader.read(
            lineIndex = lineIdx?.takeIf { it in linesSnapshot.indices },
            stationIndex = stationIdx?.takeIf { it in stations.indices }?.let { stations[it].index },
            lineCapacity = { GameCoreNative.lineCapacityJson(world, it) },
            stationDwell = { GameCoreNative.stationDwellJson(world, it) },
            busRoutes = { GameCoreNative.busRoutesJson(world) },
            airFreight = { GameCoreNative.airFreightJson(world) },
        )

        // Decision 2504: throttled (1 Hz + post-mutation) signal waits, deadlocks
        // and held departures through DeadlockBridge (decision 2484).
        val signalSnapshot = readSignalAlerts(world)
        _signalAlerts.value = signalSnapshot
        val signalPresentation = signalAlertDebouncer.update(
            snapshot = signalSnapshot,
            stations = stations,
            lines = linesSnapshot,
            geoFrame = SceneGeoFrame.of(_region.value, stations),
        )
        _signalAlertState.value = signalPresentation
        _signalAlertMarkers2D.value = signalPresentation.mapMarkers

        if (includeCatalog || _buyableLines.value.isEmpty()) {
            refreshCatalogLines(world)
        }
    }

    private fun readSignalAlerts(world: Long): SignalAlertsSnapshot? {
        if (world == 0L) return null
        return try {
            deadlockCore.signalAlerts(world)
        } catch (_: LinkageError) {
            null
        }
    }

    private fun refreshCatalogLines(world: Long) {
        val count = GameCoreNative.catalogCount(world)
        if (count <= 0) {
            _buyableLines.value = emptyList()
            return
        }
        val metrics = LongArray(GameCoreNative.CATALOG_LINE_STRIDE)
        _buyableLines.value = (0 until count).mapNotNull { idx ->
            val packed = GameCoreNative.catalogInfo(world, idx, metrics) ?: return@mapNotNull null
            val firstNul = packed.indexOf(0.toByte())
            val secondNul = if (firstNul >= 0) {
                var found = -1
                for (i in (firstNul + 1) until packed.size) {
                    if (packed[i] == 0.toByte()) {
                        found = i
                        break
                    }
                }
                found
            } else -1
            val key = if (firstNul >= 0) String(packed, 0, firstNul, Charsets.UTF_8) else String(packed, Charsets.UTF_8)
            val name = if (firstNul >= 0 && secondNul > firstNul) {
                String(packed, firstNul + 1, secondNul - firstNul - 1, Charsets.UTF_8)
            } else {
                key
            }
            val code = if (secondNul >= 0 && secondNul + 1 < packed.size) {
                String(packed, secondNul + 1, packed.size - secondNul - 1, Charsets.UTF_8)
            } else {
                ""
            }
            val flags = metrics[4]
            BuyableLineSummary(
                key = key,
                code = code,
                defaultName = name,
                colorRgb = metrics[0].toInt(),
                stationCount = metrics[1].toInt(),
                trackLengthMetres = metrics[2],
                costCents = metrics[3],
                isOwned = (flags and 1L) != 0L,
                isAffordable = (flags and 2L) != 0L,
                isElevated = (flags and 4L) != 0L,
                isLightRail = (flags and 8L) != 0L,
                isUnderground = (flags and 16L) != 0L,
                initialTrains = metrics[5].toInt(),
                carsPerTrain = metrics[6].toInt(),
                defaultHeadwayMinutes = metrics[7].toInt(),
                worldEpoch = worldEpoch,
            )
        }
    }

    private fun readLineDispatchState(world: Long, lineIndex: Int): LineDispatchState? {
        val raw = GameCoreNative.lineDispatchInfo(world, lineIndex) ?: return null
        if (raw.size < GameCoreNative.LINE_DISPATCH_STRIDE) return null
        return LineDispatchState(
            lineIndex = lineIndex,
            isOperating = raw[0] != 0L,
            canAdjustHeadway = raw[1] != 0L,
            targetHeadwayMinutes = raw[2].toInt(),
            minHeadwayMinutes = raw[3].toInt().coerceAtLeast(2),
            maxHeadwayMinutes = raw[4].toInt().coerceAtLeast(2),
            addTrainCostCents = raw[5],
            canAffordAddTrain = raw[6] != 0L,
            assignedTrainCount = raw[7].toInt(),
        )
    }

    private fun updateInsolvencyState(summary: WorldEconomySummary) {
        val result = insolvencyMonitor.update(
            balanceCents = summary.balanceCents,
            unlimitedFunds = summary.unlimitedFunds,
            economyMode = if (summary.managementMode) EconomyMode.MANAGEMENT else EconomyMode.FREE,
            currentSpeed = _speed.value,
            guardrailEnabled = foreground,
        )
        if (result.stepDownTo != null) {
            _speed.value = result.stepDownTo
            wakeLoop()
        }
        _insolvencyBanner.value = result.banner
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
        val lines = (0 until count).mapNotNull { idx ->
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
                // Decision 2452: the app's own for a line the player gave
                // none, as iOS, so every screen draws the line in one colour.
                colorRgb = LineBadge.colorOf(metrics[0], metrics[1].toInt()),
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
                worldEpoch = worldEpoch,
            )
        }
        return LineBadge.withAutomaticCodes(lines)
    }

    /** Decision 2376: none while the 3D map draws no train. */
    private fun readTrainBoards(ctx: LoopContext, buffer: DoubleArray) {
        val trainIds = carPoseTrainIds
        val regionId = _region.value?.regionId
        _trainBoards.value = if (trainIds.isEmpty()) emptyMap() else trainBoardDirectory.read(
            trainIds = trainIds,
            region = RegionalBasemapMap.of(regionId),
            lines = _lines.value,
            stations = ctx.stations,
            // Read anew once they are in, as the passport is: whoever asks first has them read.
            real = realStations?.stations(regionId) { enqueueCommand(::readPassport) },
            trainOf = { id -> TrainFollowState.fromFields(buffer, GameCoreNative.trainFollow(ctx.world, id, buffer)) },
            stopsOf = { line -> GameCoreNative.lineStops(ctx.world, line) },
        )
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
            commerceOffer = commerceDesk.offer(world, metrics[0]),
            expansionOffer = expansionDesk.offer(world, metrics[0]),
            worldEpoch = worldEpoch,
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
        const val SECONDS_PER_DAY = 86_400L
        /** Where [GameCoreNative.trainFollow] writes the train's line index. */
        const val TRAIN_FOLLOW_LINE_FIELD = 8
        /** Where [GameCoreNative.trainFollow] writes how late the train runs, in seconds. */
        const val TRAIN_FOLLOW_LATENESS_FIELD = 12
        /** Decision 1950: how long a tick reads for the network overview's layer, past its last question. */
        const val ANALYSIS_NANOS = 3_000_000L
        /** Decision 1950: how many of a station's trains it reads; the most the C interface gives. */
        const val MOST_ARRIVALS = 64
        /** Decision 2325: how long the photo mode waits to hear of the postcards it handed over. */
        const val KEEP_POSTCARDS_MILLIS = 10_000L
        /** Decision 2405: how long the driving screen waits for the GameCore thread. */
        const val ASK_MILLIS = 20_000L
    }
}
