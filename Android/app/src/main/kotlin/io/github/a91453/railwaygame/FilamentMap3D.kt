// Decision 1986: this lint check comes with MapLibre's own Timber, and asks an app
// that logs with Timber not to mix in Log. The app plants no Timber tree, so a
// line sent there would be lost.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.animation.ValueAnimator
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.view.Choreographer
import android.view.Display
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.PointerIcon
import android.view.Surface
import android.view.TextureView
import android.view.View as AndroidViewWidget
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.ZoneId
import java.time.ZoneOffset
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.distinctUntilChangedBy
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withContext
import com.google.android.filament.Box
import com.google.android.filament.Camera
import com.google.android.filament.ColorGrading
import com.google.android.filament.Engine
import com.google.android.filament.EntityManager
import com.google.android.filament.Filament
import com.google.android.filament.IndexBuffer
import com.google.android.filament.IndirectLight
import com.google.android.filament.LightManager
import com.google.android.filament.Material
import com.google.android.filament.MaterialInstance
import com.google.android.filament.RenderableManager
import com.google.android.filament.Renderer
import com.google.android.filament.Scene
import com.google.android.filament.Skybox
import com.google.android.filament.SwapChain
import com.google.android.filament.Texture
import com.google.android.filament.ToneMapper
import com.google.android.filament.VertexBuffer
import com.google.android.filament.View
import com.google.android.filament.Viewport
import com.google.android.filament.android.DisplayHelper
import com.google.android.filament.android.UiHelper
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficArea
import io.github.a91453.railwaygame.ui.components.SpeedLinesState
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.ArrayDeque
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tan

/**
 * The 3D map's camera presets. The names are Taiwan's; on another map TAIPEI is
 * its core station and TAIPEI_101 its landmark ([CameraPresets3D], decision 1838).
 */
enum class CameraPreset3D {
    OVERVIEW,
    TAIPEI,
    TAIPEI_101,
    LIVE_TRAIN,
}

/** Live rendering telemetry reported to the Compose HUD. */
data class Stats3D(
    val backend: String,
    val fps: Int,
    val frameMs: Float,
    val triangles: Int,
    /** Decision 1769: process PSS in MiB sampled at most once per 5 seconds (-1 before first sample). */
    val pssMb: Int = -1,
    /** Decision 1769: native heap allocated in MiB (-1 before first sample). */
    val nativeHeapMb: Int = -1,
    /** Decision 1769: system available RAM in MiB (-1 before first sample). */
    val availMb: Int = -1,
    /** Decision 1769: whether `ActivityManager.MemoryInfo.lowMemory` is currently true. */
    val lowMemory: Boolean = false,
    /** Decision 1769: latest `PowerManager.THERMAL_STATUS_*` code. */
    val thermalStatus: Int = RuntimeMemoryThermalGuard.THERMAL_STATUS_NONE,
    /** Decision 1769: cumulative `onTrimMemory` / `onLowMemory` count this process run. */
    val trimCount: Int = 0,
    /** Decision 1769: effective 3D render tier after 4 GB, thermal, and memory guards. */
    val effectiveTier: RenderTier3D = RenderTier3D.AUTO,
)

/** One-shot focus target for centering the 3D camera on a selected station. */
data class SceneFocusTarget(
    val x: Float,
    val y: Float,
    val z: Float,
    val distance: Float = 380f,
    val nonce: Long = 0L,
)

/**
 * Imperative bridge allowing external keyboard shortcuts (`WASD`/Arrows pan,
 * `+`/`-` zoom) to drive the live Filament camera without recomposing the HUD.
 */
class Camera3DControlBridge {
    private var panHandler: ((Float, Float) -> Unit)? = null
    private var zoomHandler: ((Double) -> Unit)? = null
    private var focusHandler: ((Float, Float) -> Unit)? = null
    private var northHandler: (() -> Unit)? = null
    private var viewHandler: ((Float, Float, Float, Float) -> Unit)? = null

    /** Decision 2325: the map as the photo mode uses it; `null` while there is none. */
    internal var photo: PhotoMapView? = null

    internal fun bind(
        onPan: (Float, Float) -> Unit,
        onZoom: (Double) -> Unit,
        onFocus: ((Float, Float) -> Unit)? = null,
        onResetNorth: (() -> Unit)? = null,
        onView: ((Float, Float, Float, Float) -> Unit)? = null,
    ) {
        panHandler = onPan
        zoomHandler = onZoom
        focusHandler = onFocus
        northHandler = onResetNorth
        viewHandler = onView
    }

    internal fun unbind() {
        panHandler = null
        zoomHandler = null
        focusHandler = null
        northHandler = null
        viewHandler = null
        photo = null
    }

    fun panScreenDp(dxDp: Float, dyDp: Float) {
        panHandler?.invoke(dxDp, dyDp)
    }

    fun zoomByFactor(factor: Double) {
        zoomHandler?.invoke(factor)
    }

    /**
     * Decision 1672: moves the camera's ground target to scene ([x], [z]),
     * keeping heading, pitch and distance (the 3D small map's tap and drag).
     */
    fun focusWorld(x: Float, z: Float) {
        if (!x.isFinite() || !z.isFinite()) return
        focusHandler?.invoke(x, z)
    }

    /**
     * Decision 1842: moves the camera's target to scene ([x], [y], [z]) seen
     * from [distance], keeping heading and pitch (a flight to a station).
     */
    fun focusView(x: Float, y: Float, z: Float, distance: Float) {
        if (!x.isFinite() || !y.isFinite() || !z.isFinite() || !distance.isFinite()) return
        viewHandler?.invoke(x, y, z, distance)
    }

    /** Decision 2006: turns the camera back to north where it is, keeping its place, distance and lean (the compass). */
    fun resetNorth() {
        northHandler?.invoke()
    }
}

/** Decision 2325: [PhotoMapPort] and what of the map is Android's own: its picture and the landmarks standing on it. */
internal interface PhotoMapView : PhotoMapPort {
    /** The picture last drawn, with nothing of the screen in it; `null` when there is none, or no memory for it. */
    fun photograph(): PhotoPicture<Bitmap>?

    fun landmarks(): PhotoLandmarks
}

/**
 * Decision 1184, 1185 & 1193: Google Filament 3D Taipei scene view (Vulkan with
 * automatic OpenGL ES 3.0 fallback), supporting adaptive foldable/tablet
 * viewport & projection resync, smooth camera framing offset when side/bottom
 * panels open, S-Pen hover/drag, mouse wheel & touchpad zoom, and multi-resume.
 */
@Composable
internal fun FilamentMap3D(
    frameFlow: StateFlow<WorldFrame?>,
    sceneMesh: Scene3DMeshData?,
    preset: CameraPreset3D,
    onRequestCorridor: (Float, Float) -> Unit,
    onStats: (Stats3D) -> Unit,
    modifier: Modifier = Modifier,
    /** Decision 2289: the regional landmarks now standing on [sceneMesh] ([GameSession.setDrawnLandmarks]). Runs on the main thread. */
    onLandmarksDrawn: (List<RegionalLandmarkAnchor>) -> Unit = {},
    /** Decision 2503: the platforms whose screen doors stand on [sceneMesh], each time they are worked out. Runs on the main thread. */
    onScreenDoors: (List<ScreenDoorSite>) -> Unit = {},
    lowPowerMode: Boolean = false,
    renderTier: RenderTier3D = if (lowPowerMode) RenderTier3D.LOW_POWER else RenderTier3D.AUTO,
    /** Decision 1419: the train to follow by its own number; `null` lets the map pick one. */
    trackedTrainId: Long? = null,
    /** [GameSession.followedTrain]: where that train is when its row is not in the frame. */
    followedTrainFlow: StateFlow<TrainFollowState?>? = null,
    /** Decision 1970: a followed train is seen from low over its own rails, looking ahead, not from behind. */
    railLevelView: Boolean = false,
    @Suppress("UNUSED_PARAMETER") dark: Boolean = false,
    preferOpenGL: Boolean = false,
    initialFocusX: Float? = null,
    initialFocusZ: Float? = null,
    initialFocusDistance: Float? = null,
    framingShiftX: Float = 0f,
    framingShiftY: Float = 0f,
    cameraBridge: Camera3DControlBridge? = null,
    stations: List<StationPlace> = emptyList(),
    focusTarget: SceneFocusTarget? = null,
    onStationTap: ((Int) -> Unit)? = null,
    onResolvedTrackedTrain: (Long) -> Unit = {},
    /**
     * Decision 1672: the orbit camera at most ten times a second, and only when
     * it moved (the 3D small map's field-of-view fan). Runs on the main thread.
     */
    onCameraOrbit: ((CameraOrbitalState) -> Unit)? = null,
    regionFlow: StateFlow<WorldRegionInfo?>? = null,
    /**
     * Decision 1702 (YEO-4, decision 1651): the clay overview, the city in warm
     * clay white with trains, lit track and water kept in colour. Off by default.
     */
    clayOverview: Boolean = false,
    /**
     * Decision 1712: the trains drawn this frame, by number, told only when the
     * set changes (and the empty set when the map closes), for
     * [GameSession.requestCarPoses]. Runs on the main thread.
     */
    onCarPoseTrainsChange: ((IntArray) -> Unit)? = null,
    /**
     * Decision 1719: [GameSession.lines] and [GameSession.trainLines], so each
     * live train is drawn with its line's kind of model ([TrainVariantResolver]);
     * without them a train is drawn by its length alone.
     */
    linesFlow: StateFlow<List<LineSummary>>? = null,
    trainLinesFlow: StateFlow<Map<Long, Int>>? = null,
    /** Decision 2376: [GameSession.trainBoards], what the drawn trains' lit destination signs say; `null` draws none. */
    trainBoardsFlow: StateFlow<Map<Long, TrainBoardSays>>? = null,
    /**
     * Decision 1721: where the other live regions' 3D packs are downloaded
     * ([RegionalM3daPackLocator.packRoot]); `null` draws every region with the
     * bundled trains.
     */
    regionalPackRoot: File? = null,
    /**
     * Decision 2232: optional Play Asset Delivery `assetsPath()` lookup per
     * regional 3D pack, tried before [regionalPackRoot].
     */
    regionalExternalRootFor: (RegionalM3daPack) -> File? = { null },
    /**
     * Decision 1734: the player's train look per line ([TrainLiveryPicker],
     * decision 1732's choices kept on the device), applied on the next frame.
     * Empty (the default) draws every line with its automatic model.
     */
    trainLiveryChoices: Map<String, TrainLiveryChoice> = emptyMap(),
    /**
     * Decision 2464: the train set each line of this index is drawn as
     * ([TrainAppearanceDesk.State.setKeysByLineIndex]), before any look of [trainLiveryChoices].
     */
    trainAppearances: Map<Int, String> = emptyMap(),
    /**
     * Decision 1769: shared memory/thermal/4 GB device guard driving effective
     * render tier, shadow cascades, cache trim, and telemetry sampling.
     */
    runtimeGuard: RuntimeMemoryThermalController? = null,
    /**
     * Decisions 1814 & 1829: persists which backend is being tried before its
     * native engine creation, and `null` once rendering has stabilized.
     */
    onGraphicsProbeChange: (GraphicsBackend3D?) -> Unit = {},
    /**
     * Decision 1814 (A2): invoked when neither Vulkan nor OpenGL ES 3.0 can
     * initialize a 3D engine, so the host safely falls back to 2D map mode.
     */
    on3DUnavailable: () -> Unit = {},
    /** Decision 1853: something covers the whole map (the station cutaway): it keeps its scene and draws nothing. */
    suspended: Boolean = false,
    /** Decision 1972: the lines of air of each frame, for the overlay above the map. */
    speedLines: SpeedLinesState? = null,
    /**
     * Decision 1972: what the followed train sounds like at each of GameCore's
     * ticks ([AudioEngine.ride]); `null` when none is followed and whenever the
     * map stops drawing or closes. Runs on the main thread.
     */
    onRideSound: ((RideSound?) -> Unit)? = null,
    /**
     * Decision 2007: goes up when a pack in [regionalPackRoot] was put in place
     * ([MapPackDownloadHub.scene3DReloadToken]): the region's trains and
     * landmarks are then read anew, with no need to close the map.
     */
    externalRegionalReloadToken: Int = 0,
    /**
     * Decision 2027: the player's "Festive Decorations" switch (decision 2017).
     * Off, Santa's sleigh and the New Year fireworks are gone at once.
     */
    festiveDecorationsEnabled: Boolean = FESTIVE_DECORATIONS_DEFAULT,
    /**
     * Decision 2027: a New Year shell that has just opened
     * ([AudioEngine.playFireworkBoom]); `null` once the fireworks are switched
     * off, and when the map stops drawing or closes. Runs on the main thread.
     */
    onFireworkBoom: ((FireworkBoom?) -> Unit)? = null,
    /**
     * Decision 2223: whether the opening's ten seconds of fireworks were asked for
     * since last asked. Asked on the frames drawn, on the main thread.
     */
    takeOpeningShow: (() -> Boolean)? = null,
    /**
     * Decision 2325: a tap on the map while the photo mode is open, wherever it falls; no
     * station is picked then. `null` picks stations.
     */
    onPhotoTap: (() -> Unit)? = null,
    /** Decision 2335: how much traffic the drawn roads have (decision 2330's setting); a change shows at once. */
    trafficDensity: Map3DTrafficDensity = Map3DTrafficDensity.NORMAL,
    /** Decision 2491: live unbought ambient real train consists; `null` or empty renders nothing with zero overhead. */
    unboughtConsistsFlow: StateFlow<List<UnboughtTrain3DConsist>>? = null,
    /** Decision 2491: sticky idle-follow unbought ambient consist when no player train is followed. */
    idleFollowConsistFlow: StateFlow<UnboughtTrain3DConsist?>? = null,
) {
    // Decision 2403: a land is taken once its roads are laid in its ground, which is slow; the last one stays
    // meanwhile. Everything below sees it at once, so what stands on it is set after its upload.
    val laidLand by produceState<Scene3DMeshData?>(null, sceneMesh) {
        if (sceneMesh != null) withContext(Dispatchers.Default) { sceneMesh.roadLand }
        value = sceneMesh
    }
    @Suppress("NAME_SHADOWING")
    val sceneMesh = laidLand
    val context = LocalContext.current
    // Decision 2287: Taiwan's landmarks and trains, installed with the game.
    val installedScenes = remember(context) { AndroidInstalledSceneAssets(context.applicationContext.assets) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val latestOnLandmarksDrawn by rememberUpdatedState(onLandmarksDrawn)
    val latestOnScreenDoors by rememberUpdatedState(onScreenDoors)
    val latestOnStationTap by rememberUpdatedState(onStationTap)
    val latestOnPhotoTap by rememberUpdatedState(onPhotoTap)
    val latestOnCameraOrbit by rememberUpdatedState(onCameraOrbit)
    val latestOnCarPoseTrains by rememberUpdatedState(onCarPoseTrainsChange)
    val latestOnRideSound by rememberUpdatedState(onRideSound)
    val latestOnFireworkBoom by rememberUpdatedState(onFireworkBoom)
    val latestTakeOpeningShow by rememberUpdatedState(takeOpeningShow)
    val latestRegionalExternalRootFor by rememberUpdatedState(regionalExternalRootFor)
    val latestOnGraphicsProbeChange by rememberUpdatedState(onGraphicsProbeChange)
    val latestOn3DUnavailable by rememberUpdatedState(on3DUnavailable)
    val latestSuspended by rememberUpdatedState(suspended)
    val controller = remember(preferOpenGL, runtimeGuard) {
        try {
            VulkanFallbackPolicy.createSceneWithFallback(
                preferOpenGL = preferOpenGL,
                onVulkanSceneError = { t ->
                    Log.w("FilamentMap3D", "3D scene failed on Vulkan; trying once on OpenGL ES 3.0", t)
                },
            ) { useOpenGL ->
                FilamentTaipeiController(
                    context = context,
                    preferOpenGL = useOpenGL,
                    onRequestCorridor = onRequestCorridor,
                    onStats = onStats,
                    onResolvedTrackedTrain = onResolvedTrackedTrain,
                    onStationTap = { stationIdx -> latestOnStationTap?.invoke(stationIdx) },
                    onPhotoTap = { latestOnPhotoTap?.invoke() != null },
                    onCameraOrbit = { orbit -> latestOnCameraOrbit?.invoke(orbit) },
                    onCarPoseTrains = { ids -> latestOnCarPoseTrains?.invoke(ids) },
                    speedLines = speedLines,
                    onRideSound = { sound -> latestOnRideSound?.invoke(sound) },
                    onFireworkBoom = { boom -> latestOnFireworkBoom?.invoke(boom) },
                    takeOpeningShow = { latestTakeOpeningShow?.invoke() == true },
                    runtimeGuard = runtimeGuard,
                    onGraphicsProbeChange = { backend -> latestOnGraphicsProbeChange(backend) },
                )
            }
        } catch (t: Throwable) {
            Log.e("FilamentMap3D", "3D engine unavailable on both Vulkan and OpenGL ES 3.0; requesting 2D fallback", t)
            null
        }
    }
    if (controller == null) {
        LaunchedEffect(preferOpenGL) {
            latestOn3DUnavailable()
        }
        return
    }
    // Decision 1769: bumped when returning to foreground (or exiting memory pressure)
    // after a trim released rebuildable regional train GPU buffers.
    var regionalReloadEpoch by remember(controller) { mutableIntStateOf(0) }
    // Decision 1979: the live region's landmarks as its downloaded pack lists them.
    var regionalLandmarks by remember(controller) { mutableStateOf<RegionalLandmarkPack?>(null) }
    // Decision 2335: the roads on the land now drawn, and the landmarks standing about them.
    var streetRoads by remember(controller) { mutableStateOf<StreetRoads3D?>(null) }
    var landmarkBoxes by remember(controller) { mutableStateOf<List<StreetRoads3D.Box>>(emptyList()) }

    LaunchedEffect(controller, regionFlow) {
        if (regionFlow == null) {
            controller.showTaipeiDecor(true) // Standalone demo without a session.
        } else {
            regionFlow.collect {
                controller.showTaipeiDecor(RegionalM3daRuntimeResolver.showsTaipeiLandmarks(it))
                controller.keepSleighOver(it)
            }
        }
    }
    // Decision 1721: the live region's own trains from its downloaded pack, read off
    // the main thread and uploaded on it; the bundled trains while it is missing.
    LaunchedEffect(controller, regionFlow, regionalPackRoot, regionalReloadEpoch, externalRegionalReloadToken) {
        if (regionFlow == null) {
            controller.applyRegionalTrains(null)
            return@LaunchedEffect
        }
        regionFlow
            .map { RegionalM3daRuntimeResolver.packFor(it) }
            .distinctUntilChanged()
            .collectLatest { pack ->
                // Another region: never the last region's trains while this one's load.
                controller.applyRegionalTrains(null)
                if (runtimeGuard?.state?.value?.memoryDegraded == true) {
                    if (pack != null && !pack.isBundledInApk) controller.markRegionalReloadNeeded()
                    return@collectLatest
                }
                val trains = withContext(Dispatchers.IO) {
                    RegionalM3daRuntimeResolver.loadTrainMeshes(
                        RegionalM3daRuntimeResolver.sourceFor(pack, regionalPackRoot, installedScenes, latestRegionalExternalRootFor),
                    )
                }
                if (runtimeGuard?.state?.value?.memoryDegraded == true ||
                    !lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
                ) {
                    if (trains != null) controller.markRegionalReloadNeeded()
                } else {
                    controller.applyRegionalTrains(trains)
                }
            }
    }
    // Decision 2464: the trains the lines wear, from whichever pack on the device has them; those drawn stay until these are read.
    val wornSets = remember(trainAppearances) { trainAppearances.values.toSet() }
    LaunchedEffect(controller, trainAppearances) { controller.updateWornTrains(trainAppearances) }
    LaunchedEffect(controller, wornSets, regionFlow, regionalPackRoot, regionalReloadEpoch, externalRegionalReloadToken) {
        if (wornSets.isEmpty() || regionFlow == null) {
            controller.applyWornTrains(emptyMap())
            return@LaunchedEffect
        }
        regionFlow.distinctUntilChangedBy { RegionalM3daRuntimeResolver.packFor(it) }.collectLatest { region ->
            val mayLoad = { runtimeGuard?.state?.value?.memoryDegraded != true && lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED) }
            val worn = if (!mayLoad()) null else withContext(Dispatchers.IO) {
                WornTrainModels.load(
                    wornSets,
                    RegionalM3daRuntimeResolver.wornTrainSources(region, regionalPackRoot, installedScenes, latestRegionalExternalRootFor),
                )
            }
            if (worn != null && mayLoad()) controller.applyWornTrains(worn) else controller.markRegionalReloadNeeded()
        }
    }
    // Decision 1979: which landmarks that pack has; the land drawn chooses among them below.
    LaunchedEffect(controller, regionFlow, regionalPackRoot, regionalReloadEpoch, externalRegionalReloadToken) {
        if (regionFlow == null) return@LaunchedEffect
        regionFlow
            .distinctUntilChangedBy { RegionalM3daRuntimeResolver.packFor(it) to RegionalM3daRuntimeResolver.supplementaryPackFor(it) }
            .collectLatest { region ->
                // Another region: never the last region's landmarks on this one's land.
                regionalLandmarks = null
                controller.clearRegionalLandmarks()
                val memoryDegraded = runtimeGuard?.state?.value?.memoryDegraded == true
                // Decision 1988: northern Taiwan's others, passed over now, are looked for once memory is back.
                if (memoryDegraded && RegionalM3daRuntimeResolver.supplementaryPackFor(region) != null) {
                    controller.markRegionalLandmarksNeeded()
                }
                regionalLandmarks = withContext(Dispatchers.IO) {
                    loadRegionalLandmarks(region, regionalPackRoot, memoryDegraded, installedScenes, latestRegionalExternalRootFor)
                }
            }
    }
    LaunchedEffect(controller, frameFlow) {
        frameFlow.collect { controller.updateFrame(it) }
    }
    LaunchedEffect(controller, linesFlow) {
        if (linesFlow == null) {
            controller.updateLines(emptyList())
        } else {
            linesFlow.collect { controller.updateLines(it) }
        }
    }
    LaunchedEffect(controller, trainLinesFlow) {
        if (trainLinesFlow == null) {
            controller.updateTrainLines(emptyMap())
        } else {
            trainLinesFlow.collect { controller.updateTrainLines(it) }
        }
    }
    LaunchedEffect(controller, trainBoardsFlow) {
        if (trainBoardsFlow == null) {
            controller.updateTrainBoards(emptyMap())
        } else {
            controller.loadTrainBoardLetters(
                withContext(Dispatchers.IO) {
                    runCatching { context.assets.open(TrainBoardGlyphFile.ASSET).use { TrainBoardGlyphFile.decode(it.readBytes()) } }.getOrNull()
                },
            )
            trainBoardsFlow.collect { controller.updateTrainBoards(it) }
        }
    }
    LaunchedEffect(controller, followedTrainFlow) {
        if (followedTrainFlow == null) {
            controller.updateFollowedTrain(null)
        } else {
            followedTrainFlow.collect { controller.updateFollowedTrain(it) }
        }
    }
    LaunchedEffect(controller, unboughtConsistsFlow) {
        if (unboughtConsistsFlow == null) {
            controller.updateUnboughtConsists(emptyList())
        } else {
            unboughtConsistsFlow.collect { controller.updateUnboughtConsists(it) }
        }
    }
    LaunchedEffect(controller, idleFollowConsistFlow) {
        if (idleFollowConsistFlow == null) {
            controller.updateIdleFollowConsist(null)
        } else {
            idleFollowConsistFlow.collect { controller.updateIdleFollowConsist(it) }
        }
    }
    LaunchedEffect(controller, sceneMesh) {
        if (sceneMesh != null) {
            controller.uploadCorridorMesh(sceneMesh)
            // Decision 1972: the rails in it, for the way ahead and the bridges.
            val rails = withContext(Dispatchers.Default) { RailTracks3D.of(sceneMesh.vertices, sceneMesh.vertexCount) }
            controller.updateRails(rails)
            // Decision 2035: the bought lines' platform screen doors on that land.
            val paving = withContext(Dispatchers.Default) { DrawnPaving.of(sceneMesh.vertices, sceneMesh.vertexCount) }
            sceneMesh.screenDoors.collectLatest { plan ->
                val sites = withContext(Dispatchers.Default) { ScreenDoorSite.of(plan, paving, rails) }
                latestOnScreenDoors(sites)
                if (controller.hasScreenDoors(sites)) return@collectLatest
                val meshes = withContext(Dispatchers.Default) { ScreenDoorSite.meshes(sites, sceneMesh.centerX, sceneMesh.centerZ) }
                controller.standScreenDoors(sites, meshes)
            }
        }
    }
    LaunchedEffect(controller, stations) {
        controller.updateStations(stations)
    }
    // Decision 1973: Santa's sleigh over Christmas. Out of season this sleeps, and nothing is loaded or drawn.
    LaunchedEffect(controller, regionFlow, lifecycle, festiveDecorationsEnabled) {
        // Decision 2027: switched off, the sleigh on its way and the fireworks go now.
        controller.setFestiveDecorations(festiveDecorationsEnabled)
        if (!festiveDecorationsEnabled) return@LaunchedEffect
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                val now = System.currentTimeMillis()
                val zone = ZoneId.systemDefault()
                val moment = ChristmasSleighEngine.moment(now, zone, AndroidMotionPolicy.isReduced)
                if (moment != null && !controller.hasLand) {
                    // The map has only just opened: a pass goes round the place looked at, over its ground.
                    delay(2_000L)
                    continue
                }
                if (moment != null && controller.mayFlySleigh()) {
                    if (controller.isSleighHeldBack(now, moment)) {
                        // Decision 2032: none sets off in a paused game; this pass is still there once it runs.
                        delay(2_000L)
                        continue
                    }
                    if (!controller.hasSleigh) {
                        val mesh = withContext(Dispatchers.IO) {
                            runCatching { context.assets.open(SantaSleighMesh.ASSET).use { SantaSleighMesh.decode(it.readBytes()) } }.getOrNull()
                        }
                        controller.loadSleigh(mesh)
                    }
                    controller.flySleigh(now, moment, if (regionFlow == null) BUNDLED_TAIPEI_REGION else regionFlow.value)
                }
                delay(ChristmasSleighEngine.millisUntilNextLook(System.currentTimeMillis(), zone))
            }
        }
    }
    LaunchedEffect(controller, renderTier, runtimeGuard) {
        if (runtimeGuard == null) {
            controller.setRenderTier(renderTier)
        }
    }
    // Decision 1769: observe guard state off the Compose body so 5 s memory polls
    // never recompose FilamentMap3D; apply effective tier, shadow cascades, and
    // safe main-thread cache trims directly to the Filament controller.
    LaunchedEffect(controller, runtimeGuard) {
        val guard = runtimeGuard ?: return@LaunchedEffect
        var lastHandledTrimSeq = guard.state.value.filamentCacheReleaseSeq
        guard.state.collect { snapshot ->
            controller.applyLook()
            // Decision 1979: memory may run short with no trim from the system.
            if (snapshot.memoryDegraded) controller.releaseRegionalLandmarks()
            if (snapshot.filamentCacheReleaseSeq > lastHandledTrimSeq) {
                lastHandledTrimSeq = snapshot.filamentCacheReleaseSeq
                controller.trimRebuildableCaches()
            } else if (!snapshot.memoryDegraded &&
                controller.hasPendingRegionalReload() &&
                lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
            ) {
                controller.clearPendingRegionalReload()
                regionalReloadEpoch += 1
            }
        }
    }
    LaunchedEffect(controller, clayOverview) {
        controller.setClayOverview(clayOverview)
    }
    LaunchedEffect(controller, trainLiveryChoices) {
        controller.updateTrainLiveryOverrides(TrainLiveryPicker.overridesOf(trainLiveryChoices))
    }
    LaunchedEffect(controller, framingShiftX, framingShiftY) {
        controller.setFramingShift(framingShiftX, framingShiftY)
    }
    LaunchedEffect(controller, regionalLandmarks) {
        controller.listLandmarks(regionalLandmarks?.anchors.orEmpty().map { it.name })
    }
    val appliedInitialFocus = remember(controller) { booleanArrayOf(false) }
    // Decision 1838: the preset's place on the live world's own map (Taipei's without a
    // session), looked at again when another map or another scene origin takes the screen.
    val liveRegion = regionFlow?.collectAsStateWithLifecycle()
    val presetRegion = if (liveRegion == null) BUNDLED_TAIPEI_REGION else liveRegion.value
    val sceneKey = remember(presetRegion, stations) { CameraPresets3D.sceneKey(presetRegion, stations) }
    LaunchedEffect(controller, preset, trackedTrainId, sceneKey) {
        controller.applyPreset(preset, CameraPresets3D.shot(preset, presetRegion, stations), trackedTrainId)
        if (!appliedInitialFocus[0] && initialFocusX != null && initialFocusZ != null) {
            appliedInitialFocus[0] = true
            controller.focusAt(initialFocusX, initialFocusZ, initialFocusDistance)
        }
    }
    // Decision 1979: the landmarks on the land now drawn, chosen again when that land is
    // built round another place or its metres are counted from another origin. This stands
    // after the effect that uploads [sceneMesh], whose ground they are set on.
    val landmarkFrame = remember(presetRegion, stations) { SceneGeoFrame.of(presetRegion, stations) }
    LaunchedEffect(controller, regionalLandmarks, sceneMesh, presetRegion, landmarkFrame?.originKey) {
        val landmarks = regionalLandmarks ?: return@LaunchedEffect
        if (sceneMesh == null || landmarkFrame == null) {
            controller.clearRegionalLandmarks()
            return@LaunchedEffect
        }
        fun mayLoad() = runtimeGuard?.state?.value?.memoryDegraded != true &&
            lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
        if (!mayLoad()) {
            controller.markRegionalLandmarksNeeded()
            return@LaunchedEffect
        }
        val standing = controller.regionalLandmarkNames()
        val (spots, meshes) = withContext(Dispatchers.IO) {
            val spots = selectRegionalLandmarksForRender(
                landmarks.anchors, landmarks.meshTriangles, landmarkFrame,
                sceneMesh.centerX.toDouble(), sceneMesh.centerZ.toDouble(), runtimeGuard?.state?.value,
                bundled = landmarks.besideBundled(controller.bundledLandmarkTriangles),
            ).map { it.copy(rails = sceneMesh.stationRails[it.anchor.name]) }
            // Decision 2289: a station's is made anew where its rails or its floor have moved, so its mesh is read again.
            val fitted = spots.filter { it.anchor.station?.railHeight != null }.mapTo(HashSet()) { it.anchor.name }
            spots to landmarks.loadMeshes(spots.mapTo(HashSet()) { it.anchor.name } - (standing - fitted))
        }
        if (mayLoad()) {
            controller.applyRegionalLandmarks(spots, meshes)
            landmarkBoxes = controller.regionalLandmarkBoxes()
            // Decision 2289: the generic stations under those standing go, and only under those.
            val drawn = controller.regionalLandmarkNames()
            latestOnLandmarksDrawn(spots.map { it.anchor }.filter { it.name in drawn })
        } else {
            controller.markRegionalLandmarksNeeded()
        }
    }
    // Decision 2357: the pack's tallest landmarks past that land, each by its far model.
    LaunchedEffect(controller, regionalLandmarks, sceneMesh != null, landmarkFrame?.originKey) {
        val landmarks = regionalLandmarks ?: return@LaunchedEffect
        if (sceneMesh == null || landmarkFrame == null || landmarks.skyline.isEmpty()) return@LaunchedEffect
        fun mayLoad() = runtimeGuard?.state?.value?.memoryDegraded != true &&
            lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
        val meshes = if (!mayLoad()) null else withContext(Dispatchers.IO) {
            landmarks.loadMeshes(landmarks.skyline.mapTo(HashSet()) { Map3DSkylineBeaconsEngine.MESH_PREFIX + it.name })
        }
        if (meshes != null && mayLoad()) controller.standSkyline(landmarkFrame, meshes) else controller.markRegionalLandmarksNeeded()
    }
    // Decision 2371: the mountains round the map, from its own heights.
    LaunchedEffect(controller, presetRegion, landmarkFrame?.originKey) {
        controller.showMountains(null)
        if (presetRegion == null || landmarkFrame == null || !controller.drawsMountains) return@LaunchedEffect
        controller.showMountains(withContext(Dispatchers.IO) { Map3DHorizonLand.load(context.assets, presetRegion, landmarkFrame) })
    }
    // Decision 2335: the streets' traffic. The roads are read back from the land, and who drives where is worked out
    // anew for another land, landmark, region or density, off the main thread; what there was drives on meanwhile.
    LaunchedEffect(controller, sceneMesh) {
        streetRoads = if (sceneMesh == null || sceneMesh.roadIndexCount == 0) null else withContext(Dispatchers.Default) {
            val laid = sceneMesh.roadLand
            StreetRoads3D.of(
                StreetRoads3D.Solid(
                    sceneMesh.vertices, sceneMesh.vertexCount, laid?.landIndices ?: sceneMesh.indices, laid?.landIndexCount ?: sceneMesh.indexCount,
                ),
                TerrainHeights3D.of(sceneMesh.vertices, sceneMesh.vertexCount),
                laid?.avenues,
            ) { Scene3DAsset.bundledLandmarks(context.assets).map { StreetRoads3D.Solid(it) } }
        }
    }
    val streetRegion = remember(presetRegion) {
        Map3DStreetLightEngine.region(presetRegion?.anchorLatitudeE7 ?: 0L, presetRegion?.anchorLongitudeE7 ?: 0L)
    }
    // Decision 2343: whose vehicles they are. In Finland they change with the game's months too.
    fun isStreetSummer(frame: WorldFrame?) = frame != null && streetRegion == StreetRegion.FINLAND &&
        TrafficArea.isFinnishSummer(DisplayTextEngine.gameTimeDate(GameTime(frame.seconds)).month)
    // Decision 2364: read once to begin with, not at every composition; the flow tells what changes after.
    val summerAtFirst = remember(frameFlow, streetRegion) { isStreetSummer(frameFlow.value) }
    val streetSummer by remember(frameFlow, streetRegion) { frameFlow.map(::isStreetSummer).distinctUntilChanged() }
        .collectAsStateWithLifecycle(summerAtFirst)
    // Taiwan's drawn roads are all in Taipei.
    val streetArea = TrafficArea.of(streetRegion, isTaipei = true, presetRegion?.anchorLongitudeE7 ?: 0L, streetSummer)
    LaunchedEffect(controller, streetRoads, landmarkBoxes, streetArea, trafficDensity) {
        controller.setTrafficDensity(trafficDensity)
        val roads = streetRoads?.takeUnless { it.isEmpty }
        if (roads == null || trafficDensity == Map3DTrafficDensity.NONE) {
            controller.driveStreets(null)
            return@LaunchedEffect
        }
        val streets = withContext(Dispatchers.Default) {
            Map3DStreetLifeEngine.Streets(roads.lanes(landmarkBoxes, streetArea), trafficDensity)
        }
        if (!controller.hasStreetVehicles) {
            controller.loadStreetVehicles(
                withContext(Dispatchers.IO) {
                    runCatching { context.assets.open(StreetVehicleMeshes.ASSET).use { StreetVehicleMeshes.decode(it.readBytes()) } }.getOrNull()
                },
            )
        }
        controller.driveStreets(streets)
    }
    // Decision 2027: the New Year fireworks' places on that land. After the upload too, for its ground.
    LaunchedEffect(controller, sceneMesh, presetRegion, landmarkFrame?.originKey) {
        controller.placeFireworks(CameraMapRegion.of(presetRegion?.regionId), landmarkFrame)
    }
    // Decision 2331: whose street lights the night has, and whether its rain is snow.
    LaunchedEffect(controller, presetRegion) {
        controller.lightStreetsOf(presetRegion)
    }
    LaunchedEffect(controller, railLevelView) {
        controller.setRailLevelView(railLevelView)
    }
    LaunchedEffect(controller, focusTarget) {
        if (focusTarget != null) {
            controller.focusAt(
                x = focusTarget.x,
                z = focusTarget.z,
                dist = focusTarget.distance,
                y = focusTarget.y.coerceAtLeast(12f),
                exitFollow = true,
            )
        }
    }

    DisposableEffect(controller, cameraBridge) {
        cameraBridge?.bind(controller::panByDp, controller::zoomByFactor, controller::focusKeepingOrbit, controller::turnNorth) { x, y, z, distance ->
            controller.focusAt(x, z, distance, y, exitFollow = true)
        }
        cameraBridge?.photo = controller
        onDispose {
            cameraBridge?.unbind()
        }
    }

    DisposableEffect(lifecycle, controller) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                // Multi-Resume (Play Tier 3): keep rendering while visible in split-screen/DeX
                Lifecycle.Event.ON_START -> {
                    if (!latestSuspended) controller.resume()
                    if (controller.hasPendingRegionalReload() && runtimeGuard?.state?.value?.memoryDegraded != true) {
                        controller.clearPendingRegionalReload()
                        regionalReloadEpoch += 1
                    }
                }
                Lifecycle.Event.ON_STOP -> controller.pause()
                else -> {}
            }
        }
        lifecycle.addObserver(observer)
        if (!latestSuspended && lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) {
            controller.resume()
        }
        onDispose {
            lifecycle.removeObserver(observer)
            controller.destroy()
            // Decision 1712: no 3D map, no per-car poses to read.
            latestOnCarPoseTrains?.invoke(IntArray(0))
        }
    }

    LaunchedEffect(controller, suspended) {
        if (suspended) {
            controller.pause()
        } else if (lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) {
            controller.resume()
        }
    }

    key(controller) {
        AndroidView(factory = { controller.surfaceView }, modifier = modifier)
    }
}

private class FilamentEngineUnavailableException(
    val vulkanError: Throwable?,
    openGLError: Throwable,
) : IllegalStateException("Filament 3D engine unavailable on Vulkan and OpenGL ES 3.0", openGLError)

/** Decision 2027: how a shell of [this] pattern sounds. No pattern is a string of small shells, so none is `RAPID`. */
internal val FireworkPattern.boomStyle: FireworkBoomStyle
    get() = when (this) {
        FireworkPattern.PEONY, FireworkPattern.RING -> FireworkBoomStyle.PEONY
        FireworkPattern.WILLOW -> FireworkBoomStyle.WILLOW
        FireworkPattern.TOWER_CASCADE -> FireworkBoomStyle.TOWER_CASCADE
    }

/**
 * Decision 2568: makes this the box round [batch]'s sparks. Never by `Box.set`,
 * `unionSelf`, `translateTo` or `transform`: Filament 1.82.0 declares their native
 * halves to give a `Box`, and they give none, so ART reads what is left in a
 * register as an object and the app dies. Nor would they change this one.
 */
internal fun Box.enclose(batch: NewYearFireworkScene3DBatch) {
    setCenter(batch.centerX, batch.centerY, batch.centerZ)
    setHalfExtent(batch.halfExtentX, batch.halfExtentY, batch.halfExtentZ)
}

/**
 * Decision 2027: whether the map shows the New Year fireworks on this frame,
 * with what, and which booms it gives. No Filament in it, so the JVM tests walk
 * it. Whether there are any at all is asked once a second; the rest of the year
 * a frame costs that comparison and no buffer is made.
 */
internal class NewYearFireworkMapShow(
    private val zoneNow: () -> ZoneId = ZoneId::systemDefault,
    /** Decision 2223: whether an opening's celebration was asked for since last asked; the map takes each once. */
    private val takeCelebration: () -> Boolean = { false },
    private val onBoom: (FireworkBoom?) -> Unit,
) {
    private var stages: List<FireworkStage> = emptyList()
    private var batch: NewYearFireworkScene3DBatch? = null
    private var askedSecond = NEVER
    private var zone: ZoneId = ZoneOffset.UTC
    private var conditions = FireworkConditions(festiveDecorationsEnabled = false, reduceMotion = false, isNight = false)
    private var isOn = false

    /** Decision 2223: the opening's celebration now on, and the ground it goes up from; none begins before there is any. */
    private var celebration: FireworkCelebration? = null
    private var ground: ((Double, Double) -> Double)? = null

    /** Whether a boom was given since the last hush, so may still be on its way. */
    private var mayBeHeard = false

    /** The shows of the land now drawn, and the height of its [ground]; another map's are heard no more. */
    fun place(next: List<FireworkStage>, ground: ((Double, Double) -> Double)? = null) {
        if (next.map { it.show } != stages.map { it.show }) {
            hush()
            celebration = null
        }
        stages = next
        this.ground = ground
    }

    /**
     * What to draw of the fireworks seen from [camera] at [epochMillis], which is
     * [clockSec] by [FireworkBoom.clockSeconds]; `null` for nothing. [lights] and
     * [gameSeconds] are the world's own, [mayDraw] whether the phone has the
     * strength to spare. The shells that opened are told to [onBoom], once each.
     */
    fun step(
        festiveDecorationsEnabled: Boolean, reduceMotion: Boolean, clayOverview: Boolean, mayDraw: Boolean,
        epochMillis: Long, clockSec: Double, lights: Float, gameSeconds: Long?,
        camera: SpeedSense3D.Eye, tier: Map3DRideTier?,
    ): NewYearFireworkScene3DBatch? {
        if (!festiveDecorationsEnabled || reduceMotion || clayOverview || !mayDraw) {
            hush()
            // Decision 2223: as on iOS, one asked for meanwhile is not kept for later.
            celebration = null
            if (takeCelebration()) Unit
            return null
        }
        celebrationAt(epochMillis, camera)?.let { now ->
            val drawn = batch ?: NewYearFireworkScene3DBatch().also { batch = it }
            drawn.updateCelebration(now, epochMillis, clockSec, lights, camera, tier)
            return drawn.heard()
        }
        if (stages.isEmpty()) return null
        ask(epochMillis, lights, gameSeconds)
        if (!isOn) return null
        val drawn = batch ?: NewYearFireworkScene3DBatch().also { batch = it }
        drawn.update(epochMillis, clockSec, zone, conditions, stages, camera, tier)
        return drawn.heard()
    }

    /** The celebration on at [epochMillis]; one asked for while another is on begins after it. */
    private fun celebrationAt(epochMillis: Long, camera: SpeedSense3D.Eye): FireworkCelebration? {
        celebration?.let { if (!it.isOver(epochMillis)) return it }
        celebration = null
        val land = ground ?: return null
        if (!takeCelebration()) return null
        return FireworkCelebration.beginning(
            epochMillis, FireworkPoint(camera.x, camera.y, camera.z), FireworkPoint(camera.targetX, camera.targetY, camera.targetZ),
            UNMAPPED_GROUND, land,
        ).also { celebration = it }
    }

    /** Tells [onBoom] of the shells that opened; [this] when there is anything to draw. */
    private fun NewYearFireworkScene3DBatch.heard(): NewYearFireworkScene3DBatch? {
        // Decision 2020 §5: these, and not decision 2014's own cues as well, or each shell would boom twice.
        for (index in 0 until cueCount) {
            val cue = this.cue(index)
            mayBeHeard = true
            onBoom(FireworkBoom(cue.pattern.boomStyle, cue.triggerTimeSec, cue.distanceMetres, cue.pan, cue.intensity))
        }
        return takeIf { it.isDrawable }
    }

    /** The fireworks are out of sight for another reason than their end: what is on its way is not heard. */
    fun hush() {
        askedSecond = NEVER
        isOn = false
        if (!mayBeHeard) return
        mayBeHeard = false
        onBoom(null)
    }

    private fun ask(epochMillis: Long, lights: Float, gameSeconds: Long?) {
        val second = Math.floorDiv(epochMillis, 1_000L)
        if (second == askedSecond) return
        askedSecond = second
        zone = zoneNow()
        conditions = FireworkConditions(
            festiveDecorationsEnabled = true,
            reduceMotion = false,
            isNight = Map3DNewYearFireworks.isNight(lights),
            gameSeconds = gameSeconds,
        )
        isOn = Map3DNewYearFireworks.mode(epochMillis, zone, conditions) != FireworkMode.OFF
    }

    private companion object {
        const val NEVER = Long.MIN_VALUE

        /** The ground where the land does not know its height, metres. */
        const val UNMAPPED_GROUND = 6.0
    }
}

/**
 * Decision 2032: the pass of Santa's sleigh the map shows, by [SleighFlightClock]:
 * it stands still while the game is paused and flies faster in a faster one. No
 * Filament in it, so the JVM tests walk it. The device's clock only says when a
 * pass begins and how far into it the map was opened; a sleigh on its way never
 * asks it again. `tenthsPerTick` is the world's own ([WorldFrame.tenthsPerTick]).
 */
internal class SleighMapFlight {
    private var clock = SleighFlightClock.GROUNDED

    /** When the pass last flown began, by the device's clock: none is flown twice, however soon it was over. */
    private var lastBegan: Long? = null

    val isFlying: Boolean get() = clock.isFlying

    /** Whether [moment], as it is at [epochMillis], is a pass to fly: not with one still on its way, nor one flown already. */
    private fun isDue(epochMillis: Long, moment: ChristmasSleighEngine.Moment): Boolean =
        !isFlying && moment.seconds < ChristmasSleighEngine.SECONDS && beganAt(epochMillis, moment) != lastBegan

    /** Whether only the pause keeps [moment]'s pass from setting off. */
    fun isHeldBack(epochMillis: Long, moment: ChristmasSleighEngine.Moment, tenthsPerTick: Int): Boolean =
        isStill(tenthsPerTick) && isDue(epochMillis, moment)

    fun mayBegin(epochMillis: Long, moment: ChristmasSleighEngine.Moment, tenthsPerTick: Int): Boolean =
        !isStill(tenthsPerTick) && isDue(epochMillis, moment)

    /** Sets off on [moment]'s pass, from as far into it as it is; nothing unless it [mayBegin]. */
    fun begin(epochMillis: Long, moment: ChristmasSleighEngine.Moment, tenthsPerTick: Int) {
        if (!mayBegin(epochMillis, moment, tenthsPerTick)) return
        clock = SleighFlightClock.start(moment.seconds)
        lastBegan = beganAt(epochMillis, moment)
    }

    /** Where the sleigh is on [track] at this frame; `null` once there is none to draw. */
    fun step(
        track: ChristmasSleighEngine.Track, frameTimeNanos: Long, tenthsPerTick: Int,
        festiveDecorationsEnabled: Boolean, reduceMotion: Boolean,
    ): ChristmasSleighEngine.Pose? {
        clock = clock.step(
            frameTimeNanos = frameTimeNanos,
            isPaused = isStill(tenthsPerTick),
            clockSpeedMultiplier = tenthsPerTick.toDouble(),
            festiveDecorationsEnabled = festiveDecorationsEnabled && !reduceMotion,
        )
        return clock.pose(track)
    }

    /** The sleigh is gone, and with it how far it was. */
    fun end() {
        clock = SleighFlightClock.GROUNDED
    }

    private fun isStill(tenthsPerTick: Int): Boolean = tenthsPerTick <= Speed.PAUSED.tenthsPerTick

    private fun beganAt(epochMillis: Long, moment: ChristmasSleighEngine.Moment): Long =
        epochMillis - Math.round(moment.seconds * 1_000.0)
}

/** The 3D map's surface. A tap on it is told as a click ([performClick]), so accessibility services hear of it. */
private class MapTextureView(context: Context) : TextureView(context) {
    override fun performClick(): Boolean = super.performClick()
}

private class FilamentTaipeiController(
    context: Context,
    preferOpenGL: Boolean,
    private val onRequestCorridor: (Float, Float) -> Unit,
    private val onStats: (Stats3D) -> Unit,
    private val onResolvedTrackedTrain: (Long) -> Unit,
    private val onStationTap: (Int) -> Unit,
    /** Decision 2325: takes a tap for the photo mode; `false` when it is closed. */
    private val onPhotoTap: () -> Boolean = { false },
    private val onCameraOrbit: (CameraOrbitalState) -> Unit = {},
    private val onCarPoseTrains: (IntArray) -> Unit = {},
    private val speedLines: SpeedLinesState? = null,
    private val onRideSound: (RideSound?) -> Unit = {},
    private val onFireworkBoom: (FireworkBoom?) -> Unit = {},
    private val takeOpeningShow: () -> Boolean = { false },
    private val runtimeGuard: RuntimeMemoryThermalController? = null,
    private val onGraphicsProbeChange: (GraphicsBackend3D?) -> Unit = {},
) : PhotoMapView {
    private val appContext: Context = context.applicationContext
    private class GpuMesh(
        val vertexBuffer: VertexBuffer,
        val indexBuffer: IndexBuffer,
        val bounds: Box,
        val triangles: Int,
    ) {
        /** Decision 2376: where a train's car has its destination signs, once they are measured. */
        @Volatile var signs: List<TrainBoardSign> = emptyList()
    }

    private class ConsistEntities(
        val entities: IntArray,
        val carPitch: Float,
        val triangles: Int,
        val model: TrainModelMeshes,
    ) {
        /** Decision 2376: the train it draws this frame, and how far from its head its cars reach, metres. */
        var trainId = -1L
        var headX = 0f
        var headZ = 0f
        var length = 0f
        /** Decision 2474: whether this consist's entities currently hold non-hidden world transforms. */
        var isPlaced = false
    }

    /** The cars of one kind of train model; without a [tail] of its own it ends in its cab turned round (decision 2464). */
    private class TrainModelMeshes(val cab: GpuMesh, val mid: GpuMesh?, val tail: GpuMesh? = null) {
        fun carAt(place: Int, cars: Int): GpuMesh = when (WornTrainModels.carAt(place, cars, mid != null, tail != null)) {
            WornTrainModels.Car.CAB -> cab
            WornTrainModels.Car.MIDDLE -> mid ?: cab
            WornTrainModels.Car.TAIL -> tail ?: cab
        }
    }

    val surfaceView: MapTextureView = MapTextureView(context)
    private val uiHelper = UiHelper(UiHelper.ContextErrorPolicy.DONT_CHECK)
    private val displayHelper = DisplayHelper(context)
    private val choreographer = Choreographer.getInstance()

    private val engine: Engine
    private val backendLabel: String
    private val probeTracker = GraphicsStartupProbeTracker()
    private val renderer: Renderer
    private val scene: Scene
    private val view: View
    private val cameraEntity: Int
    private val camera: Camera
    private var swapChain: SwapChain? = null

    private val material: Material
    /** Decision 2371: the material that works out its own air, for the mountains and the skyline's landmarks; `null` where it cannot be had. */
    private val airMaterial: Material?
    /** Whether [material]'s package knows `ownAir`: setting what one does not know stops the game. */
    private val landReadsAir: Boolean
    private val matCity: MaterialInstance
    // Decision 2331: the roads of the land, lit by the region's street lights and wet in the rain.
    private val matRoad: MaterialInstance
    private val nightStreets = NightStreets3D()
    private var ambientKey: Int = 0
    private val matTrain: MaterialInstance
    private var skybox: Skybox
    // Decision 1719: the sky's cubemap (SkyboxGradientBuilder), uploaded only when
    // its key changes; `null` once it failed, and the sky is then one flat colour.
    private var skyboxTexture: Texture? = null
    private var skyboxKey: SkyboxPaletteKey? = null
    private val skyboxBytes = ByteArray(SkyboxGradientBuilder.byteCount())
    private var skyExposure: Float = 0f
    // Decision 1918: how brightly the sky shows its own colours ([Map3DEdgeFade.skyShown]).
    private var skyShown: Float = 1f
    private var indirectLight: IndirectLight
    private val retiredIndirectLights = ArrayDeque<Pair<Long, IndirectLight>>()
    private val sunEntity: Int
    private val colorGrading: ColorGrading
    private var renderedFrames: Long = 0L
    private var lastLightingFrameNanos: Long = 0L
    private var shaderTimeSec: Float = 0f
    private var lastIblHour: Float = Float.NaN
    private var lastIblSunHeight: Float = Float.NaN

    private val loadedMeshes = ArrayList<GpuMesh>()
    private var landmarkEntity: Int = 0
    private var landmarkTriangles: Int = 0

    /** Decision 1988: how many triangles Taipei's bundled landmarks have; 0 when they could not be read. */
    val bundledLandmarkTriangles: Int get() = landmarkTriangles

    /**
     * Decision 2357: one of the skyline's landmarks ([Map3DSkylineBeaconsEngine]) on the GPU, with the material
     * instance its haze is set on. [mesh] is `null` for one of the bundled pack's, whose buffers are the pack's.
     */
    private class SkylineLandmark(val placed: Map3DSkylineBeaconsEngine.Placed, val entity: Int, val haze: MaterialInstance, val mesh: GpuMesh?) {
        var isDrawn = false
    }

    /** Decision 2371: the mountains round the map ([Map3DHorizonKeeper]), about the eye they were worked out from. */
    private class Mountains(val entity: Int, val vertices: VertexBuffer, val indices: IndexBuffer, val material: MaterialInstance) {
        var isDrawn = false
    }

    private val mountainKeeper = Map3DHorizonKeeper()
    private var mountains: Mountains? = null
    /** Whether [mountains] has vertices of what [mountainKeeper] holds. */
    private var mountainsReady = false
    /** Made off the main thread, for the next frame to take. */
    @Volatile private var mountainsMade: Map3DHorizonKeeper.Made? = null
    private var mountainWork: ExecutorService? = null

    /** The bundled pack's, drawn on the land and past it, and a regional pack's far models, drawn past it alone. */
    private val bundledSkyline = ArrayList<SkylineLandmark>()
    private val regionalSkyline = ArrayList<SkylineLandmark>()
    private var skylineTriangles = 0
    private var skylineVisibility = 1f
    private var fogMaxOpacity = Map3DShaderContract.FOG_MAX_OPACITY_DAY

    /** Decision 1979: a downloaded region's landmark on the land; [box] is its mesh's own, about its middle. */
    private class RegionalLandmark(val entity: Int, val mesh: GpuMesh, val box: LandmarkBox) {
        /** Decision 2357: its own material instance, and what it is of the skyline; `null` for all others. */
        var haze: MaterialInstance? = null
        var beacon: Map3DSkylineBeaconsEngine.Beacon? = null

        /** Decision 2289: how [mesh] was changed to put its rails on the drawn ones; `null` for not at all. */
        var fit: StationRailFit? = null

        /** Decision 2018: how far across it is the longest way, metres. */
        val metres: Float = 2f * max(mesh.bounds.halfExtentX, max(mesh.bounds.halfExtentY, mesh.bounds.halfExtentZ))
        var x = 0.0
        var y = 0.0
        var z = 0.0

        /** Whether it is in the scene; not while it is too small to be seen ([showFarLandmarks]). */
        var isDrawn = true
    }

    private val regionalLandmarks = HashMap<String, RegionalLandmark>()
    private var regionalLandmarkTriangles: Int = 0
    private var regionalLandmarksNeeded = false

    /** Decision 2035: some stations' platform screen doors, in one mesh. */
    private class ScreenDoorPart(val entity: Int, val mesh: GpuMesh)

    private val screenDoors = ScreenDoorLayer(upload = ::makeScreenDoors, drop = ::dropScreenDoors)

    /** Decision 2376: the trains' lit destination signs, on the cars that carry them. */
    private var boardWork: ExecutorService? = null
    private val boardHand = TrainBoardHand()
    private val trainBoards = TrainBoardLayer(boardHand, ::submitBoardWork)
    /** How far the city's lights were on as the last frame was lit. */
    private var boardLights = 0f
    private var trainBoardSays: Map<Long, TrainBoardSays> = emptyMap()
    private val boardCarMatrix = FloatArray(16)

    // Decision 2403: the camera behind a followed train kept in the bore, and the bore round it.
    private val tunnelGuard = FollowTunnelGuard3D()
    private val boreKeeper = FollowTunnelGuard3D.BoreKeeper()
    private var boreEntity: Int = 0
    private var boreMesh: GpuMesh? = null
    private var boreWork: ExecutorService? = null
    /** Made off the main thread, for the next frame to take. */
    @Volatile private var boreMade: BoreMade? = null
    private var isBoreShown = false

    /** Decision 2461: what the bore last asked for is made round. */
    private var boreCenter: Map3DFollowEngine.Point? = null

    /** What the bore that stands was made round. */
    private var boreStandsAt: Map3DFollowEngine.Point? = null

    /** A bore of [tunnels] round [center], or `null` with none there. */
    private class BoreMade(val tunnels: Tunnels3D, val center: Map3DFollowEngine.Point, val mesh: PackedMesh3D?)

    private var corridorEntity: Int = 0
    private var corridorGpuMesh: GpuMesh? = null
    private var corridorTriangles: Int = 0
    private var lastCorridorCenterX: Float = 0f
    private var lastCorridorCenterZ: Float = 0f
    private val corridorRequest = CorridorRequest3D()

    // Train model meshes shared across all live & showcase consists
    private val trainMeshes = HashMap<String, GpuMesh>()
    // Decision 1421: the live trains' models are made as trains come to need
    // them ([pooledModelTargets]), a pool for each kind, and the trains drawn
    // in a frame are chosen by [trainBudget].
    // Decision 2464: after the ordinary kinds, one for each train a line can wear.
    private val trainModelMeshes = arrayOfNulls<TrainModelMeshes>(WornTrainModels.KINDS)
    private val wornTrainGpuMeshes = ArrayList<GpuMesh>()
    // Decision 1721: the APK's models of each kind, and a regional pack's that stand
    // in for them ([applyRegionalTrains]), whose buffers go with the region.
    private val bundledTrainModelMeshes = arrayOfNulls<TrainModelMeshes>(WornTrainModels.KINDS)
    private val regionalTrainGpuMeshes = ArrayList<GpuMesh>()
    private var regionalTrainsPack: RegionalM3daPack? = null
    private val livePools = Array(WornTrainModels.KINDS) { ArrayList<ConsistEntities>() }
    private val liveNeeded = IntArray(WornTrainModels.KINDS)
    private val liveUsed = IntArray(WornTrainModels.KINDS)
    private val livePlaced = IntArray(WornTrainModels.KINDS)
    private val trainBudget = TrainRenderBudget()
    // Decision 1719: each live train's model by its line (TrainVariantResolver),
    // which models loaded, and the model of each train drawn this frame.
    private val trainVariants = TrainVariantTable()
    private val trainModelAvailable = BooleanArray(TrainModelVariant.entries.size)
    private val drawnKinds = IntArray(trainBudget.maxDrawn)
    private val drawnTrainIds = LongArray(trainBudget.maxDrawn)
    private val drawnCars = IntArray(trainBudget.maxDrawn)
    private val livePoolCoordinator = DynamicConsistPoolCoordinator(WornTrainModels.KINDS)
    // Decision 2491: pooled unbought ambient real trains using DynamicConsistSizing (1..16 cars)
    // and Filament-native right-handed car transforms (+X east, +Y up, +Z south); 0-overhead no-op when empty.
    @Volatile private var latestUnboughtConsists: List<UnboughtTrain3DConsist> = emptyList()
    @Volatile private var latestIdleFollowConsist: UnboughtTrain3DConsist? = null
    private val unboughtPools = Array(WornTrainModels.KINDS) { ArrayList<ConsistEntities>() }
    private val unboughtNeeded = IntArray(WornTrainModels.KINDS)
    private val unboughtUsed = IntArray(WornTrainModels.KINDS)
    private val unboughtDrawnKinds = IntArray(UnboughtConsist3DPlanner.MAX_DRAWN_UNBOUGHT_TRAINS)
    private val unboughtDrawnIds = LongArray(UnboughtConsist3DPlanner.MAX_DRAWN_UNBOUGHT_TRAINS)
    private val unboughtDrawnCars = IntArray(UnboughtConsist3DPlanner.MAX_DRAWN_UNBOUGHT_TRAINS)
    private val unboughtPoolCoordinator = DynamicConsistPoolCoordinator(WornTrainModels.KINDS)
    private var unboughtAnyPlaced = false
    // Decision 1712: the drawn trains' numbers (told when they change) and one car's matrix.
    private val carPoseTrainScratch = IntArray(MAX_DRAWN_TRAINS)
    private val carPoseTrainRequest = CarPoseTrainRequest()
    private val carPoseMatrix = FloatArray(16)
    private val showcaseConsists = ArrayList<ConsistEntities>()
    private var trainTriangles: Int = 0

    // Camera orbital state (right-handed metres: x east, y up, z south)
    private var targetX = 195.0
    private var targetY = 24.0
    private var targetZ = 125.0
    private var yawDeg = -32.0
    // Decision 1918: the orbit's own angle and the lean two fingers add to it, and
    // the angle the camera is drawn at ([refreshPitch]), which everything else reads.
    private var tilt = Map3DTilt(orbitPitchDeg = 27.0)
    private var pitchDeg = tilt.orbitPitchDeg
    private var ground: TerrainHeights3D? = null
    private var distance = 580.0
    private var currentPreset = CameraPreset3D.TAIPEI

    // Decision 2325: what the photo mode lends the frames while it is open: an angle held at every
    // distance, a lens, and a light. [tilt] and GameCore's own light are never written by it.
    private var photoOn = false
    private var photoPitchDeg = 27.0
    private var photoLens: PhotoLensPreset? = null
    private var photoLight = PhotoLightingOverride.FOLLOW_WORLD
    private var photoExposure = PhotoExposureBias.ZERO
    private var listedLandmarks: Set<String> = emptySet()
    private var drawnLens = 0f

    /** How near and far the camera goes. */
    private val distances get() = if (photoOn) PhotoCamera3D.PHOTO_DISTANCES else PhotoCamera3D.MAP_DISTANCES

    /** How much less a finger moves a longer lens than the map's own. */
    private fun lensReach(): Double =
        photoLens?.let { PhotoCamera3D.reach(PhotoMode.lensDegrees(it), stillLens().toDouble()) } ?: 1.0

    private fun isFollowingTrain(): Boolean = currentPreset == CameraPreset3D.LIVE_TRAIN && trackedTrainId != null

    override fun stand(): PhotoStand? {
        if (destroyed || !surfaceView.isAvailable || viewportWidth <= 1 || viewportHeight <= 1) return null
        val heights = PhotoPostcards.ground(ground)
        return PhotoStand(
            camera = PhotoCamera3D(targetX, targetY, targetZ, yawDeg, distance, if (photoOn) photoPitchDeg else null, photoLens),
            seenPitchDeg = pitchDeg,
            // Not the last frame's while one is chosen: a second choice may come before it is drawn.
            lensDegrees = photoLens?.let(PhotoMode::lensDegrees) ?: stillLens().toDouble(),
            viewport = Map3DFollowEngine.Viewport(viewportWidth.toFloat(), viewportHeight.toFloat()),
            isFollowing = isFollowingTrain(),
            ground = heights::height,
            knowsGround = { x, z -> ground?.heightAt(x.toDouble(), z.toDouble())?.isFinite() == true },
        )
    }

    // Decision 2581: the next preset only ends the follow, and leaves the camera where the photo mode put it.
    private var leftTrainInPlace = false

    override fun leaveTrain() {
        if (destroyed) return
        currentPreset = CameraPreset3D.TAIPEI
        trackedTrainId = null
        leftTrainInPlace = true
    }

    override fun show(camera: PhotoCamera3D) {
        if (destroyed) return
        stopNorthTurn()
        photoOn = true
        targetX = camera.targetX
        targetY = camera.targetY
        targetZ = camera.targetZ
        yawDeg = camera.yawDeg
        distance = camera.distance.coerceIn(distances)
        photoPitchDeg = PhotoCamera3D.heldPitch(camera.pitchDeg ?: pitchDeg)
        photoLens = camera.lens
        refreshPitch()
        framePacer.noteMotion(System.nanoTime())
        maybeRequestCorridor(targetX.toFloat(), targetZ.toFloat())
    }

    override fun light(light: PhotoLightingOverride, exposure: PhotoExposureBias) {
        photoLight = light
        photoExposure = exposure
        // The hemisphere's colours are made anew for it, and a paused game draws it at once.
        lastIblHour = Float.NaN
        framePacer.noteMotion(System.nanoTime())
    }

    override fun end() {
        photoOn = false
        photoLens = null
        distance = distance.coerceIn(distances)
        light(PhotoLightingOverride.FOLLOW_WORLD, PhotoExposureBias.ZERO)
        if (!destroyed) refreshPitch()
    }

    override fun sight(): PhotoSight? {
        if (destroyed) return null
        val eye = eyeSeen ?: return null
        val seen = PhotoPostcards.camera(eye, drawnLens.toDouble(), viewportWidth, viewportHeight) ?: return null
        val id = trackedTrainId.takeIf { isFollowingTrain() }
        val isUnderground = id != null && rideSound.isNoseInTunnel(latestFrame?.carPoses?.posesFor(id)?.firstOrNull()?.visibility)
        return PhotoSight(
            seen,
            when {
                id == null -> PhotoPostcardSightlineEngine.Place.FREE
                isUnderground -> PhotoPostcardSightlineEngine.Place.UNDERGROUND_TRACK
                else -> PhotoPostcardSightlineEngine.Place.TRACK
            },
        )
    }

    override fun photograph(): PhotoPicture<Bitmap>? {
        if (destroyed || !surfaceView.isAvailable) return null
        val seen = sight()
        return try {
            // The map draws into a texture of its own, so none of the screen's buttons are in it.
            surfaceView.bitmap?.let { PhotoPicture(it, seen) }
        } catch (e: OutOfMemoryError) {
            Log.w(TAG, "No memory for a picture of the map", e)
            null
        }
    }

    override fun landmarks(): PhotoLandmarks {
        val bundled = if (taipeiDecorVisible && landmarkEntity != 0) BUNDLED_TAIPEI_LANDMARKS else emptySet()
        return PhotoLandmarks.of(drawn = regionalLandmarkNames() + bundled, listed = listedLandmarks)
    }

    /** What landmarks the region's installed scenes have. */
    fun listLandmarks(names: List<String>) {
        listedLandmarks = names.toHashSet()
    }
    // Decision 1419: the followed train's own number (`null`: none chosen yet),
    // looked up in each frame; its row moves when trains are added or removed.
    private var trackedTrainId: Long? = null
    @Volatile private var followedTrain: TrainFollowState? = null
    // Decision 1970: how fast the followed train feels, and the view low over its rails.
    // [railLevelEye] is where that view stands now, `null` while the camera is the orbit's.
    private val speedSense = SpeedSense3DState()
    private val ride = RailLevelRide()
    private var rideFrame: WorldFrame? = null
    private var railLevelView = false
    private var railLevelEye: SpeedSense3D.Eye? = null
    // Decision 1972: the posts beside its way, the drawn rails they stand along, and how it sounds.
    private var rails: RailTracks3D? = null
    private val opticalFlow = OpticalFlow3D()
    private var flowPosts = IntArray(0)
    private var flowPostsShown = 0
    private val flowPostMatrix = FloatArray(16)
    private var motionReduced = false

    // Decision 1973: Santa's sleigh, made the first time it flies; no way, no work.
    private var sleighEntity = 0
    private var sleighTrack: ChristmasSleighEngine.Track? = null
    private val sleighFlight = SleighMapFlight()
    private val sleighMatrix = FloatArray(16)
    private var sleighRegion: WorldRegionInfo? = null
    val hasSleigh: Boolean get() = sleighEntity != 0

    // Decision 2027: the New Year fireworks: one mesh, made the first time a spark is
    // seen and written anew each frame. The switch is told before the first is drawn.
    private var festiveDecorations = false
    private val fireworks = NewYearFireworkMapShow(takeCelebration = takeOpeningShow, onBoom = onFireworkBoom)
    private var fireworkEntity = 0
    private var fireworkMesh: GpuMesh? = null
    private var fireworkTriangles = 0
    val hasLand: Boolean get() = corridorEntity != 0

    // Decision 2335: the streets' vehicles, their models made as a frame first needs them.
    private class VehicleModel(val mesh: GpuMesh, val castsShadow: Boolean)

    private val streetTraffic = StreetTraffic3D(object : StreetTraffic3D.Stage<VehicleModel, Int> {
        override fun upload(mesh: PackedMesh3D, castsShadow: Boolean) = VehicleModel(uploadPackedMesh(mesh), castsShadow)
        override fun stand(model: VehicleModel): Int = makeStreetVehicle(model)
        override fun place(entity: Int, matrix: FloatArray) {
            engine.transformManager.setTransform(engine.transformManager.getInstance(entity), matrix)
        }
        override fun hide(entity: Int) = place(entity, HIDDEN_MATRIX)
        override fun drop(model: VehicleModel, entities: List<Int>) {
            entities.forEach(::destroyEntityIfAlive)
            engine.destroyVertexBuffer(model.mesh.vertexBuffer)
            engine.destroyIndexBuffer(model.mesh.indexBuffer)
        }
    })
    private val streetTier = Map3DDeviceTier.of(
        runtimeGuard?.state?.value?.deviceMemoryTier ?: DeviceMemoryTier.UNKNOWN,
        Build.VERSION.MEDIA_PERFORMANCE_CLASS,
    )
    private val rideSound = RideSoundTracker()
    private var lensDegrees = 0f
    private var appliedLens = Float.NaN
    private var appliedNear = Double.NaN
    private var appliedFar = Double.NaN
    private var viewportWidth = 1
    private var viewportHeight = 1
    private var attachedDisplayId = Display.INVALID_DISPLAY
    @Volatile private var targetShiftX = 0f
    @Volatile private var targetShiftY = 0f
    private var currentShiftX = 0f
    private var currentShiftY = 0f
    private var appliedShiftX = Float.NaN
    private var appliedShiftY = Float.NaN
    @Volatile private var lowPowerMode = false
    // Decision 2018: the look drawn, and what steps it down while a train is followed.
    private var appliedLook: Map3DFilamentLook? = null
    private var hostTier = RenderTier3D.AUTO
    private var appliedShadowCascades: Int =
        runtimeGuard?.state?.value?.shadowCascades ?: RuntimeMemoryThermalGuard.SHADOW_CASCADES_STANDARD
    private var appliedShadowMapSize = Map3DFilamentLook.SHADOW_MAP_SIZE
    private val rideQuality = Map3DRideAdaptiveQuality(
        base = rideBaseTier(context),
        quality = runtimeGuard?.state?.value?.requestedTier ?: RenderTier3D.AUTO,
        store = SharedPreferencesMap3DRideQualityStore(context),
        system = Build.FINGERPRINT,
    )
    private val rideWindow = Map3DRideWindow()
    // Filament writes into these: an empty place would be passed over.
    private val frameInfos = Array(GPU_FRAMES_READ) { Renderer.FrameInfo() }
    private val gpuNanos = LongArray(GPU_FRAMES_READ)
    private var eyeSeen: SpeedSense3D.Eye? = null
    private var regionalReloadNeeded = false
    // Decision 1883: which display refreshes are drawn, and when the sun's light turns.
    private val framePacer = Map3DFramePacer()
    private val sunHold = SunDirectionHold()
    private val powerManager: PowerManager? = appContext.getSystemService(PowerManager::class.java)
    private var powerSaveMode = false
    private var displayRefreshHz = Map3DFrameRates.DEFAULT_REFRESH_HZ

    // Touch / stylus / pointer gesture state
    private var prevX0 = 0f
    private var prevY0 = 0f
    private var prevMidX = 0f
    private var prevMidY = 0f
    private var prevPinchDist = 0f
    // Decision 1918: whether two fingers lean the map over, and the camera they touched.
    private var tiltDrag: TwoFingerTilt? = null
    private var tiltDragStartX = 0.0
    private var tiltDragStartZ = 0.0
    private var tiltDragStartDistance = 0.0
    private var tiltDragLastDp = 0f
    private var pointerCount = 0
    private var lastCameraFrameNanos = 0L
    private var tapDownX = 0f
    private var tapDownY = 0f
    private var tapDownUptimeMs = 0L
    private var tapDragExceeded = false
    @Volatile private var stationsSnapshot: List<StationPlace> = emptyList()

    @Volatile private var latestFrame: WorldFrame? = null
    private var running = false
    private var destroyed = false
    private var frameCounter = 0
    private var fpsWindowStartNanos = 0L
    private var lastRenderDurationMs = 0f
    private var startWallNanos = System.nanoTime()

    private val layoutListener = AndroidViewWidget.OnLayoutChangeListener { _, left, top, right, bottom, _, _, _, _ ->
        if (destroyed) return@OnLayoutChangeListener
        val w = right - left
        val h = bottom - top
        if (w > 0 && h > 0 && (w != viewportWidth || h != viewportHeight)) {
            updateViewportAndProjection(w, h)
        }
        syncDisplayIfChanged()
    }

    private val frameCallback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (!running || destroyed) return
            choreographer.postFrameCallback(this)
            if (isFrameDue(frameTimeNanos)) renderFrame(frameTimeNanos)
        }
    }

    init {
        ensureFilamentInitialized()
        val created = createEngine(
            preferOpenGL = preferOpenGL,
            onProbeStart = { backend ->
                probeTracker.beginProbe()
                onGraphicsProbeChange(backend)
            },
            onProbeAborted = ::clearActiveProbe,
        )
        engine = created.engine
        backendLabel = created.backend.statsLabel

        try {
            renderer = engine.createRenderer()
            scene = engine.createScene()
            view = engine.createView()
            cameraEntity = EntityManager.get().create()
            camera = engine.createCamera(cameraEntity)
            camera.setExposure(16.0f, 1.0f / 125.0f, 100.0f)

            view.scene = scene
            view.camera = camera
            view.isShadowingEnabled = true
            view.antiAliasing = View.AntiAliasing.FXAA
            view.dithering = View.Dithering.TEMPORAL

            colorGrading = ColorGrading.Builder()
                .toneMapper(ToneMapper.Filmic())
                .build(engine)
            view.colorGrading = colorGrading
            renderer.clearOptions = renderer.clearOptions.apply {
                clear = true
                setClearColor(0.75, 0.86, 0.94, 1.0)
            }

            view.fogOptions = View.FogOptions().apply {
                enabled = true
                distance = Map3DShaderContract.FOG_DISTANCE
                cutOffDistance = 18_000f
                // Decision 1702: with horizonFade the far land fades into the fog colour.
                maximumOpacity = Map3DShaderContract.FOG_MAX_OPACITY_DAY
                height = Map3DShaderContract.FOG_HEIGHT
                heightFalloff = Map3DShaderContract.FOG_HEIGHT_FALLOFF
                density = Map3DShaderContract.FOG_DENSITY
                color = floatArrayOf(0.80f, 0.88f, 0.94f)
            }

            // Decision 1719: a sky cubemap from horizon to zenith with the sun's glow,
            // driven by GameCore's time of day (Map3DLighting); one flat colour if the
            // device cannot make it.
            skyExposure = SkyboxGradientBuilder.filamentExposure(camera.aperture, camera.shutterSpeed, camera.sensitivity)
            skyboxTexture = createSkyboxTexture()
            skybox = skyboxTexture?.let { Skybox.Builder().environment(it).build(engine) }
                ?: Skybox.Builder().color(0.70f, 0.83f, 0.93f, 1.0f).build(engine)
            scene.skybox = skybox

            // Sky-to-ground 2-band Spherical Harmonics ambient light (updated dynamically)
            indirectLight = buildHemisphereIbl(
                upLin = floatArrayOf(0.55f, 0.72f, 0.88f),
                downLin = floatArrayOf(0.42f, 0.39f, 0.34f),
                intensity = 22_000f,
                daylight = 1f,
            )
            scene.indirectLight = indirectLight
            uploadSky(INITIAL_SKY.copy(linearScale = SkyboxGradientBuilder.fitLinearScale(
                INITIAL_SKY.zenith, INITIAL_SKY.horizon, INITIAL_SKY.ground, INITIAL_SKY.sunGlow,
                skyLuminance = 22_000f * skyExposure,
            )))

            // Warm Taipei sunlight with cascaded soft shadows (turned with GameCore's clock, [sunHold])
            sunEntity = EntityManager.get().create()
            val shadowOpts = buildSunShadowOptions(appliedShadowCascades)
            LightManager.Builder(LightManager.Type.SUN)
                .color(1.0f, 0.93f, 0.82f)
                .intensity(78_000f)
                .direction(0.46f, -0.74f, -0.49f)
                .castShadows(true)
                .shadowOptions(shadowOpts)
                .build(engine, sunEntity)
            scene.addEntity(sunEntity)

            // Procedural surface-detail material (Map3DVertex) matching Map3DShaders.metal
            val matBuf = Scene3DAsset.loadMaterial(context.assets)
            material = Material.Builder().payload(matBuf, matBuf.remaining()).build(engine)
            landReadsAir = material.hasParameter("ownAir")
            airMaterial = loadAirMaterial(context)
            matCity = initMaterialInstance(rough = NightStreets3D.DRY_ROUGHNESS, metal = 0.0f, refl = NightStreets3D.DRY_REFLECTANCE)
            // Decision 2592 (AUD-09): Filament turns polygon offset round for its reversed depth;
            // a conservative negative offset pulls roads gently towards the eye to stop distant Z-fighting
            // on both Vulkan and OpenGL ES 3.0 without clipping near geometry.
            matRoad = initMaterialInstance(rough = NightStreets3D.DRY_ROUGHNESS, metal = 0.0f, refl = NightStreets3D.DRY_REFLECTANCE).apply {
                setPolygonOffset(NightStreets3D.ROAD_POLYGON_OFFSET_SLOPE, NightStreets3D.ROAD_POLYGON_OFFSET_CONSTANT)
            }
            matTrain = initMaterialInstance(rough = 0.42f, metal = 0.12f, refl = 0.55f)

            // Load real GamePresentation Taipei landmarks & studio train car models
            loadTaipeiAssetPack(context)
            surfaceView.isFocusable = false
            surfaceView.isFocusableInTouchMode = false
            surfaceView.addOnLayoutChangeListener(layoutListener)
            setupInputGestures()
            setupSurface()
        } catch (t: Throwable) {
            boardWork?.shutdownNow()
            boardWork = null
            VulkanFallbackPolicy.abandonFailedScene(
                destroyEngine = { engine.destroy() },
                clearProbe = ::clearActiveProbe,
            )
            throw Scene3DInitException(created.backend, t)
        }
    }

    private fun clearActiveProbe() {
        if (probeTracker.cancelActiveProbe()) onGraphicsProbeChange(null)
    }

    /** Decision 2371: `null` when it is not in the app or is not one this engine reads; all else is drawn all the same. */
    private fun loadAirMaterial(context: Context): Material? = try {
        Scene3DAsset.loadMaterialOrNull(context.assets, Scene3DAsset.AIR_MATERIAL_PATH)?.let { payload ->
            val made = Material.Builder().payload(payload, payload.remaining()).build(engine)
            if (Map3DShaderContract.PARAMETERS.all(made::hasParameter)) made else null.also { engine.destroyMaterial(made) }
        }
    } catch (e: Exception) {
        Log.w(TAG, "No material with its own air: no mountains, and the skyline's landmarks fade whole", e)
        null
    }

    private fun loadTaipeiAssetPack(context: Context) {
        val pack = try {
            Scene3DAsset.loadPack(context.assets)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to load taipei_pack.m3da", e)
            return
        }

        pack["taipei_landmarks"]?.let { lm ->
            // Decision 2357: Taipei 101 and Shin Kong Life Tower are drawn by themselves, each in its own haze.
            val apart = Map3DSkylineBeaconsEngine.bundled(lm)
            val walls = apart.parts.map { Map3DSkylineBeaconsEngine.wallColour(lm, it.run) }
            if (airMaterial != null) for (part in apart.parts) Map3DSkylineBeaconsEngine.mark(lm, part.run)
            val gpu = uploadPackedMesh(lm)
            loadedMeshes.add(gpu)
            landmarkTriangles = gpu.triangles
            for ((part, colour) in apart.parts.zip(walls)) {
                val box = Box(
                    (part.low[0] + part.high[0]) / 2, (part.low[1] + part.high[1]) / 2, (part.low[2] + part.high[2]) / 2,
                    (part.high[0] - part.low[0]) / 2, (part.high[1] - part.low[1]) / 2, (part.high[2] - part.low[2]) / 2,
                )
                bundledSkyline += makeSkylineLandmark(part.placed.copy(colour = colour), gpu, part.run, box, isOwnMesh = false)
            }
            landmarkEntity = EntityManager.get().create()
            RenderableManager.Builder(apart.rest.size)
                .boundingBox(gpu.bounds)
                .apply {
                    apart.rest.forEachIndexed { index, run ->
                        geometry(index, RenderableManager.PrimitiveType.TRIANGLES, gpu.vertexBuffer, gpu.indexBuffer, run.offset, run.count)
                        material(index, matCity)
                    }
                }
                .castShadows(true)
                .receiveShadows(true)
                .culling(false)
                .build(engine, landmarkEntity)
        }

        val trainKeys = listOf(
            "tymetro_2000_cab", "tymetro_2000_mid",
            "tymetro_1000_cab", "tymetro_1000_mid",
            "emu3000_cab", "emu3000_mid",
        )
        for (key in trainKeys) {
            pack[key]?.let { m ->
                val gpu = uploadPackedMesh(m)
                loadedMeshes.add(gpu)
                trainMeshes[key] = gpu
                measureSigns(gpu, m, isCab = key.endsWith("_cab"))
            }
        }

        // The live trains' models are made when a frame first needs them (decision
        // 1421); only the 2 Taipei viaduct showcase consists are made here.
        val c2000 = trainMeshes["tymetro_2000_cab"]
        val m2000 = trainMeshes["tymetro_2000_mid"]
        val c1000 = trainMeshes["tymetro_1000_cab"]
        val m1000 = trainMeshes["tymetro_1000_mid"]
        val cEmu = trainMeshes["emu3000_cab"]
        val mEmu = trainMeshes["emu3000_mid"]

        if (c2000 != null && m2000 != null) {
            trainModelMeshes[TrainModelVariant.EXPRESS.ordinal] = TrainModelMeshes(c2000, m2000)
        }
        if (c1000 != null && m1000 != null) {
            trainModelMeshes[TrainModelVariant.COMMUTER.ordinal] = TrainModelMeshes(c1000, m1000)
        }
        // Decision 1719: the TRA EMU3000 for intercity trains (TrainVariantResolver);
        // without it they fall back to the express, then the commuter model.
        if (cEmu != null && mEmu != null) {
            trainModelMeshes[TrainModelVariant.INTERCITY.ordinal] = TrainModelMeshes(cEmu, mEmu)
        }
        for (kind in trainModelMeshes.indices) bundledTrainModelMeshes[kind] = trainModelMeshes[kind]
        for (kind in trainModelAvailable.indices) trainModelAvailable[kind] = trainModelMeshes[kind] != null
        wearBundledTrains()
        // Showcase consists gliding along the Taipei Main Station elevated viaduct (z = -58 m, y = 16.2 m)
        if (cEmu != null && mEmu != null) {
            showcaseConsists.add(createConsist(TrainModelMeshes(cEmu, mEmu), cars = 6, carPitch = 20.6f, attach = false))
        }
        if (c2000 != null && m2000 != null) {
            showcaseConsists.add(createConsist(TrainModelMeshes(c2000, m2000), cars = 4, carPitch = 20.5f, attach = false))
        }
    }

    /**
     * Decision 1721: draws the live trains with [trains]' meshes (a regional
     * pack's, [RegionalM3daRuntimeResolver.loadTrainMeshes]) where it has a
     * kind, the bundled ones elsewhere; `null` puts the bundled ones back. The
     * models made with outgoing meshes are destroyed before those meshes'
     * buffers; the next frames make new ones ([resizeLivePools]).
     */
    fun applyRegionalTrains(trains: RegionalTrainMeshes?) {
        if (destroyed) return
        if (trains == null && regionalTrainsPack == null) return
        for (kind in trainModelAvailable.indices) {
            val incoming = trains?.byVariant?.containsKey(TrainModelVariant.entries[kind]) == true
            if (incoming || trainModelMeshes[kind] !== bundledTrainModelMeshes[kind]) dropLivePool(kind)
            trainModelMeshes[kind] = bundledTrainModelMeshes[kind]
        }
        destroyRegionalTrainBuffers()
        if (trains != null) {
            try {
                for ((variant, pair) in trains.byVariant) {
                    val cab = uploadPackedMesh(pair.first).also(regionalTrainGpuMeshes::add)
                    val mid = if (pair.second === pair.first) cab else uploadPackedMesh(pair.second).also(regionalTrainGpuMeshes::add)
                    trainModelMeshes[variant.ordinal] = TrainModelMeshes(cab, mid)
                    measureSigns(cab, pair.first, isCab = true)
                    if (mid !== cab) measureSigns(mid, pair.second, isCab = false)
                }
                regionalTrainsPack = trains.pack
                regionalReloadNeeded = false
            } catch (e: Exception) {
                Log.w(TAG, "Regional train meshes of ${trains.pack.regionKey} could not be uploaded; bundled trains kept", e)
                for (kind in trainModelAvailable.indices) trainModelMeshes[kind] = bundledTrainModelMeshes[kind]
                destroyRegionalTrainBuffers()
            }
        }
        for (kind in trainModelAvailable.indices) trainModelAvailable[kind] = trainModelMeshes[kind] != null
    }

    /** Decision 2464: which line wears which train; one whose model is not here is drawn as if it had no choice. */
    fun updateWornTrains(setKeysByLineIndex: Map<Int, String>) {
        trainVariants.setWornKinds(WornTrainModels.kindsByLine(setKeysByLineIndex))
    }

    /** Decision 2464: draws the worn trains with [worn]'s meshes; the last ones' models go before their buffers. */
    fun applyWornTrains(worn: Map<String, WornTrainModels.Meshes>) {
        if (destroyed) return
        dropWornTrains()
        for ((key, set) in worn) {
            val kind = WornTrainModels.kindOf(key) ?: continue
            try {
                fun upload(mesh: PackedMesh3D, isCab: Boolean) =
                    uploadPackedMesh(mesh).also(wornTrainGpuMeshes::add).also { measureSigns(it, mesh, isCab) }
                trainModelMeshes[kind] = TrainModelMeshes(
                    // A tail is as it stands at the end of a train: the end the signs are looked for on is the coupled one.
                    upload(set.cab, isCab = true), set.middle?.let { upload(it, isCab = false) }, set.tail?.let { upload(it, isCab = false) },
                )
            } catch (e: Exception) {
                Log.w(TAG, "The train $key could not be uploaded; its lines keep their ordinary model", e)
            }
        }
    }

    private fun dropWornTrains() {
        for (kind in trainModelAvailable.size until livePools.size) {
            dropLivePool(kind)
            trainModelMeshes[kind] = null
        }
        for (m in wornTrainGpuMeshes) {
            engine.destroyVertexBuffer(m.vertexBuffer)
            engine.destroyIndexBuffer(m.indexBuffer)
        }
        wornTrainGpuMeshes.clear()
        wearBundledTrains()
    }

    /** The trains the game itself brings are worn without any region's pack. */
    private fun wearBundledTrains() {
        for ((key, variant) in WornTrainModels.BUNDLED) {
            WornTrainModels.kindOf(key)?.let { trainModelMeshes[it] = bundledTrainModelMeshes[variant.ordinal] }
        }
    }

    private fun dropLivePool(kind: Int) {
        val pool = livePools[kind]
        for (consist in pool) destroyConsist(consist)
        pool.clear()
        liveUsed[kind] = 0
        livePlaced[kind] = 0
        dropUnboughtPool(kind)
    }

    private fun dropUnboughtPool(kind: Int) {
        val pool = unboughtPools[kind]
        if (pool.isEmpty()) return
        for (consist in pool) destroyConsist(consist)
        pool.clear()
        unboughtUsed[kind] = 0
    }

    private fun destroyRegionalTrainBuffers() {
        for (m in regionalTrainGpuMeshes) {
            engine.destroyVertexBuffer(m.vertexBuffer)
            engine.destroyIndexBuffer(m.indexBuffer)
        }
        regionalTrainGpuMeshes.clear()
        regionalTrainsPack = null
    }

    /**
     * Decision 1769: safely drops live train pools before destroying regional
     * train GPU buffers on memory trim (`UI_HIDDEN`, `>= BACKGROUND`, or
     * `RUNNING_LOW`), then marks regional meshes for reload once foregrounded
     * and out of memory pressure. Never touches Filament handles after [destroy].
     */
    fun trimRebuildableCaches() {
        if (destroyed) return
        val hadRegional = regionalTrainsPack != null || regionalTrainGpuMeshes.isNotEmpty() || wornTrainGpuMeshes.isNotEmpty()
        for (kind in livePools.indices) {
            dropLivePool(kind)
            trainModelMeshes[kind] = bundledTrainModelMeshes[kind]
        }
        dropWornTrains()
        trainBoards.clear()
        destroyRegionalTrainBuffers()
        releaseRegionalLandmarks()
        letGoOfMountains()
        streetTraffic.release()
        for (kind in trainModelAvailable.indices) {
            trainModelAvailable[kind] = trainModelMeshes[kind] != null
        }
        if (hadRegional) {
            regionalReloadNeeded = true
        }
        Log.i(TAG, "Trimmed Filament rebuildable caches (hadRegional=$hadRegional)")
    }

    fun markRegionalReloadNeeded() {
        if (!destroyed) regionalReloadNeeded = true
    }

    fun hasPendingRegionalReload(): Boolean = !destroyed && (regionalReloadNeeded || regionalLandmarksNeeded)

    fun clearPendingRegionalReload() {
        regionalReloadNeeded = false
        regionalLandmarksNeeded = false
    }

    // Decision 1979: a downloaded region's landmarks.

    fun regionalLandmarkNames(): Set<String> = regionalLandmarks.keys.toSet()

    fun markRegionalLandmarksNeeded() {
        if (!destroyed) regionalLandmarksNeeded = true
    }

    /**
     * Stands [spots] on the ground of the land last uploaded and takes every
     * other landmark away: those already standing are only moved, the rest are
     * made of [meshes]. One with no mesh, or no ground under it, is not drawn.
     */
    fun applyRegionalLandmarks(spots: List<RegionalLandmarkSpot>, meshes: Map<String, PackedMesh3D>) {
        if (destroyed) return
        val land = ground
        val wanted = spots.mapTo(HashSet()) { it.anchor.name }
        for (name in regionalLandmarks.keys - wanted) dropRegionalLandmark(name)
        try {
            for (spot in spots) {
                val name = spot.anchor.name
                val box = regionalLandmarks[name]?.box ?: meshes[name]?.landmarkBox ?: continue
                val floor = regionalLandmarkFloor(spot.sceneX, spot.sceneZ, spot.anchor.baseHeight, box) { x, z ->
                    land?.heightAt(x, z) ?: Double.NaN
                }
                if (floor == null) {
                    dropRegionalLandmark(name)
                    continue
                }
                // Its mesh faces as it stands (x east, z south): it is only moved to its place.
                val matrix = floatArrayOf(
                    1f, 0f, 0f, 0f,
                    0f, 1f, 0f, 0f,
                    0f, 0f, 1f, 0f,
                    spot.sceneX.toFloat(), floor, spot.sceneZ.toFloat(), 1f,
                )
                val fit = StationRailFit.of(spot.anchor.station, floor, spot.rails)
                if (regionalLandmarks[name]?.let { it.fit != fit } == true && name in meshes) dropRegionalLandmark(name)
                val landmark = regionalLandmarks[name] ?: meshes.getValue(name)
                    .let { makeRegionalLandmark(fit?.fitted(it) ?: it).apply { this.fit = fit } }
                val tm = engine.transformManager
                tm.setTransform(tm.getInstance(landmark.entity), matrix)
                landmark.x = spot.sceneX
                landmark.y = floor.toDouble()
                landmark.z = spot.sceneZ
            }
            regionalLandmarksNeeded = false
        } catch (e: Exception) {
            Log.w(TAG, "Regional landmarks could not be uploaded; none drawn", e)
            clearRegionalLandmarks()
        }
        Log.i(TAG, "Regional landmarks: ${regionalLandmarks.size} standing, $regionalLandmarkTriangles tris")
    }

    /** Decision 2335: what stands where of them, so that no one drives through one. */
    fun regionalLandmarkBoxes(): List<StreetRoads3D.Box> = regionalLandmarks.values.map { landmark ->
        val x = landmark.x.toFloat()
        val y = landmark.y.toFloat()
        val z = landmark.z.toFloat()
        val box = landmark.box
        StreetRoads3D.Box(x + box.minX, y + box.minY, z + box.minZ, x + box.maxX, y + landmark.mesh.bounds.let { it.center[1] + it.halfExtent[1] }, z + box.maxZ)
    }

    private fun makeRegionalLandmark(packed: PackedMesh3D): RegionalLandmark {
        val beacon = Map3DSkylineBeaconsEngine.beacon(packed.name)
        if (beacon != null && airMaterial != null) Map3DSkylineBeaconsEngine.mark(packed)
        val mesh = uploadPackedMesh(packed)
        val entity = EntityManager.get().create()
        // Kept before it is built, so whatever fails after this is still destroyed with the rest.
        val landmark = RegionalLandmark(entity, mesh, packed.landmarkBox)
        regionalLandmarks[packed.name] = landmark
        regionalLandmarkTriangles += mesh.triangles
        // Decision 2357: one of the skyline's is in the layer's own haze on the land too, as iOS's in its chunk.
        landmark.beacon = beacon
        landmark.haze = if (beacon == null) null else landmarkMaterial()
        RenderableManager.Builder(1)
            .boundingBox(mesh.bounds)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer)
            .material(0, landmark.haze ?: matCity)
            .castShadows(true)
            .receiveShadows(true)
            .culling(true)
            .fog(landmark.haze == null)
            .build(engine, entity)
        engine.transformManager.create(entity, 0, HIDDEN_MATRIX)
        scene.addEntity(entity)
        return landmark
    }

    /** The entity before the buffers it draws. */
    private fun dropRegionalLandmark(name: String) {
        val landmark = regionalLandmarks.remove(name) ?: return
        destroyEntityIfAlive(landmark.entity)
        landmark.haze?.let(engine::destroyMaterialInstance)
        engine.destroyVertexBuffer(landmark.mesh.vertexBuffer)
        engine.destroyIndexBuffer(landmark.mesh.indexBuffer)
        regionalLandmarkTriangles -= landmark.mesh.triangles
    }

    private fun destroyRegionalLandmarks() {
        for (name in regionalLandmarks.keys.toList()) dropRegionalLandmark(name)
        for (landmark in regionalSkyline) dropSkylineLandmark(landmark)
        regionalSkyline.clear()
    }

    // Decision 2357: the tallest landmarks past the built land.

    /** [matCity]'s, with its own air where that can be had (decision 2371). */
    private fun landmarkMaterial(): MaterialInstance =
        initMaterialInstance(NightStreets3D.DRY_ROUGHNESS, metal = 0.0f, refl = NightStreets3D.DRY_REFLECTANCE, of = airMaterial ?: material)

    private fun makeSkylineLandmark(
        placed: Map3DSkylineBeaconsEngine.Placed, mesh: GpuMesh, run: Map3DSkylineBeaconsEngine.Run, box: Box, isOwnMesh: Boolean,
    ): SkylineLandmark {
        val landmark = SkylineLandmark(placed, EntityManager.get().create(), landmarkMaterial(), mesh.takeIf { isOwnMesh })
        RenderableManager.Builder(1)
            .boundingBox(box)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer, run.offset, run.count)
            .material(0, landmark.haze)
            .castShadows(!isOwnMesh)
            .receiveShadows(!isOwnMesh)
            .culling(true)
            // Its own air, or its haze, is all the fog it has.
            .fog(false)
            .build(engine, landmark.entity)
        return landmark
    }

    /** The entity before what it draws with. */
    private fun dropSkylineLandmark(landmark: SkylineLandmark) {
        destroyEntityIfAlive(landmark.entity)
        engine.destroyMaterialInstance(landmark.haze)
        landmark.mesh?.let {
            engine.destroyVertexBuffer(it.vertexBuffer)
            engine.destroyIndexBuffer(it.indexBuffer)
        }
    }

    /** Stands the region's far models ([meshes], by their names in the pack) where [frame] has them, in place of the last ones. */
    fun standSkyline(frame: SceneGeoFrame, meshes: Map<String, PackedMesh3D>) {
        if (destroyed) return
        for (landmark in regionalSkyline) dropSkylineLandmark(landmark)
        regionalSkyline.clear()
        try {
            for (beacon in Map3DSkylineBeaconsEngine.catalog) {
                val packed = meshes[Map3DSkylineBeaconsEngine.MESH_PREFIX + beacon.id] ?: continue
                val colour = Map3DSkylineBeaconsEngine.wallColour(packed)
                if (airMaterial != null) Map3DSkylineBeaconsEngine.mark(packed)
                val mesh = uploadPackedMesh(packed)
                val x = frame.sceneX(beacon.longitude)
                val z = frame.sceneZ(beacon.latitude)
                val placed = Map3DSkylineBeaconsEngine.Placed(beacon.id, x, z, beacon.floor, beacon.height, mesh.triangles, colour)
                val landmark = makeSkylineLandmark(placed, mesh, Map3DSkylineBeaconsEngine.Run(0, packed.indexCount), mesh.bounds, isOwnMesh = true)
                regionalSkyline += landmark
                val matrix = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, x.toFloat(), beacon.floor, z.toFloat(), 1f)
                engine.transformManager.create(landmark.entity, 0, matrix)
            }
        } catch (e: Exception) {
            Log.w(TAG, "The skyline's landmarks could not be uploaded", e)
        }
        Log.i(TAG, "Skyline: ${regionalSkyline.size} far landmarks")
    }

    /** Whether ([x], [z]) is on the land last uploaded, where [applyRegionalLandmarks] stands landmarks. */
    private fun isOnLand(x: Double, z: Double): Boolean =
        corridorEntity != 0 && max(abs(x - lastCorridorCenterX), abs(z - lastCorridorCenterZ)) <= REGIONAL_LANDMARK_REACH_METRES

    /**
     * Which of the skyline's landmarks this frame draws, and the haze of each. One on the land is the land's: its near
     * model is drawn there and its far one is not, so none is drawn twice, and none is left out in between.
     */
    private fun showSkyline() {
        val eye = eyeSeen ?: return
        if (bundledSkyline.isEmpty() && regionalSkyline.isEmpty() && regionalLandmarks.isEmpty()) return
        val land = landInAir()
        fun setHaze(inst: MaterialInstance, placed: Map3DSkylineBeaconsEngine.Placed) {
            // Decision 2371: the material works it out itself, from the land's own edge and horizon.
            if (airMaterial != null) return applyHorizonAndClay(inst)
            val haze = Map3DSkylineBeaconsEngine.haze(placed, land, eye.x, eye.y, eye.z, skylineVisibility)
            val edge = Map3DSkylineBeaconsEngine.edge(haze, placed.x, placed.z)
            inst.setParameter("horizonFade", land.horizonFrom, land.horizonTo, 0f, 0f)
            inst.setParameter("edgeFade", edge.x, edge.z, edge.reach, skyShown)
        }
        for (landmark in regionalLandmarks.values) {
            val haze = landmark.haze ?: continue
            val beacon = landmark.beacon ?: continue
            setHaze(haze, Map3DSkylineBeaconsEngine.Placed(beacon.id, landmark.x, landmark.z, landmark.y.toFloat(), beacon.height, landmark.mesh.triangles))
        }
        val all = bundledSkyline + regionalSkyline
        fun isHeld(one: Map3DSkylineBeaconsEngine.Placed) = one.id in regionalLandmarks || (bundledSkyline.any { it.placed.id == one.id } && isOnLand(one.x, one.z))
        val isPastLand = corridorEntity != 0
        val chosen = if (!isPastLand) emptySet() else Map3DSkylineBeaconsEngine.drawn(
            all.map { it.placed }, eye.x, eye.y, eye.z, skylineVisibility,
            isInView = { Map3DSkylineBeaconsEngine.isAhead(it.x, it.z, eye.x, eye.z, eye.targetX - eye.x, eye.targetZ - eye.z) &&
                (taipeiDecorVisible || bundledSkyline.none { own -> own.placed.id == it.id }) },
            isDrawn = ::isHeld,
        ).toSet()
        skylineTriangles = 0
        all.forEachIndexed { index, landmark ->
            val isBundled = index < bundledSkyline.size
            val drawn = index in chosen || (isBundled && taipeiDecorVisible && (!isPastLand || isOnLand(landmark.placed.x, landmark.placed.z)))
            if (drawn) setHaze(landmark.haze, landmark.placed)
            if (drawn && !isBundled) skylineTriangles += landmark.placed.triangles
            if (drawn == landmark.isDrawn) return@forEachIndexed
            landmark.isDrawn = drawn
            if (drawn) scene.addEntity(landmark.entity) else scene.remove(landmark.entity)
        }
    }

    /** What fades the land this frame. */
    private fun landInAir() = Map3DSkylineBeaconsEngine.Land(
        lastCorridorCenterX.toDouble(), lastCorridorCenterZ.toDouble(), landReach(),
        horizonFrom(), horizonFrom() + HORIZON_FADE_LENGTH, horizonPitchBoost(), fogMaxOpacity,
    )

    // Decision 2371: the mountains round the map.

    val drawsMountains: Boolean get() = airMaterial != null

    /** [land]'s from now on, `null` for none; the last map's go at once. */
    fun showMountains(land: Map3DHorizonLand?) {
        if (destroyed) return
        mountainKeeper.show(land)
        dropMountains()
    }

    /** Memory is short: they go now, and are worked out again for the next frame that sees them. */
    private fun letGoOfMountains() {
        mountainKeeper.letGo()
        dropMountains()
    }

    /** The mountains of this frame, in its light [l] and [fog], the colour the sky shows at the horizon. */
    private fun showMountains(l: FloatArray, fog: Map3DHorizonTriple, daylight: Float) {
        val land = mountainKeeper.land ?: return
        val eye = eyeSeen ?: return
        mountainsMade?.let { made ->
            mountainsMade = null
            if (mountainKeeper.finished(made)) fillMountains(made)
        }
        val view = Map3DHorizonView.of(
            eye, lensDegrees.toDouble(), aspect(), currentShiftX.toDouble(), currentShiftY.toDouble(),
            lastCorridorCenterX.toDouble(), lastCorridorCenterZ.toDouble(),
        )
        val isSeen = corridorEntity != 0 && view.showsMountains
        if (isSeen) {
            val job = mountainKeeper.job(view, System.nanoTime() / 1e9) {
                val placed = (if (taipeiDecorVisible) bundledSkyline else emptyList()) + regionalSkyline
                Map3DHorizonLook.of(l, fog, nightStreets.fogFar(daylight), land.region, placed.map { it.placed }, landInAir(), eye)
            }
            if (job != null) {
                val work = mountainWork ?: Executors.newSingleThreadExecutor { Thread(it, "mountains").apply { isDaemon = true } }.also { mountainWork = it }
                work.execute {
                    try {
                        mountainsMade = job.run()
                    } catch (e: Exception) {
                        // Not tried again until another map is shown or memory ran short.
                        Log.w(TAG, "The mountains could not be worked out", e)
                    }
                }
            }
        }
        val shown = mountains ?: return
        val drawn = isSeen && mountainsReady
        if (drawn) applyHorizonAndClay(shown.material)
        if (drawn == shown.isDrawn) return
        shown.isDrawn = drawn
        if (drawn) scene.addEntity(shown.entity) else scene.remove(shown.entity)
    }

    private fun fillMountains(made: Map3DHorizonKeeper.Made) {
        val rings = made.rings
        val vertices = made.vertices
        mountainsReady = rings != null && vertices != null
        if (rings == null || vertices == null) return
        val shown = mountains ?: makeMountains().also { mountains = it } ?: return
        shown.vertices.setBufferAt(engine, 0, vertices)
        val tm = engine.transformManager
        tm.setTransform(
            tm.getInstance(shown.entity),
            floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, rings.eyeX.toFloat(), 0f, rings.eyeZ.toFloat(), 1f),
        )
    }

    private fun makeMountains(): Mountains? {
        val air = airMaterial ?: return null
        val indices = Map3DHorizonMesh.indices()
        val count = Map3DHorizonRingsEngine.TRIANGLE_COUNT * 3
        val made = Mountains(
            EntityManager.get().create(),
            buildVertexBuffer(Map3DHorizonRingsEngine.VERTEX_COUNT),
            IndexBuffer.Builder().indexCount(count).bufferType(IndexBuffer.Builder.IndexType.UINT).build(engine).apply { setBuffer(engine, indices) },
            initMaterialInstance(rough = 1f, metal = 0f, refl = 0f, of = air),
        )
        val far = Map3DHorizonRingsEngine.FAR_PLANE.toFloat()
        RenderableManager.Builder(1)
            .boundingBox(Box(0f, 0f, 0f, far, far, far))
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, made.vertices, made.indices, 0, count)
            .material(0, made.material)
            .castShadows(false)
            .receiveShadows(false)
            // All round the eye, so always partly in view.
            .culling(false)
            .fog(false)
            // After all that may stand before them, so what is hidden of them is never shaded.
            .priority(7)
            .build(engine, made.entity)
        engine.transformManager.create(made.entity)
        return made
    }

    /** The entity before what it draws with. */
    private fun dropMountains() {
        mountainsReady = false
        val shown = mountains ?: return
        mountains = null
        destroyEntityIfAlive(shown.entity)
        engine.destroyMaterialInstance(shown.material)
        engine.destroyVertexBuffer(shown.vertices)
        engine.destroyIndexBuffer(shown.indices)
    }

    fun clearRegionalLandmarks() {
        if (!destroyed) destroyRegionalLandmarks()
    }

    /** Memory is short: they go now, and come back with the next regional reload. */
    fun releaseRegionalLandmarks() {
        if (destroyed || (regionalLandmarks.isEmpty() && regionalSkyline.isEmpty())) return
        destroyRegionalLandmarks()
        regionalLandmarksNeeded = true
    }

    private var taipeiDecorVisible = false

    // Decision 1702 (YEO-4): the clay overview's share in the shader (0 off, 1 on).
    @Volatile private var clayMode = 0f

    fun setClayOverview(on: Boolean) {
        clayMode = if (on) 1f else 0f
    }

    /**
     * Decision 1702 (YEO-1, decision 1651): where the far land starts and ends
     * fading into the horizon (metres along the ground from the eye), how much
     * a low camera lifts it beyond grazing views, and its strength. The fade
     * starts past the ground under the camera's target, so what the player
     * looks at is never faded.
     */
    private fun applyHorizonAndClay(inst: MaterialInstance) {
        val inner = horizonFrom()
        inst.setParameter("horizonFade", inner, inner + HORIZON_FADE_LENGTH, horizonPitchBoost(), 1f)
        val reach = landReach()
        inst.setParameter("edgeFade", lastCorridorCenterX, lastCorridorCenterZ, reach, skyShown)
        inst.setParameter("clayMode", clayMode)
        setOwnAir(inst, skylineVisibility, skyShown, fogMaxOpacity, clayMode)
    }

    /** Decision 2371: the shader's `ownAir`, on a package that has it. */
    private fun setOwnAir(inst: MaterialInstance, visibility: Float, sky: Float, mostFog: Float, clay: Float) {
        if (landReadsAir || inst.material === airMaterial) inst.setParameter("ownAir", visibility, sky, mostFog, clay)
    }

    private fun horizonFrom(): Float = max(
        Map3DShaderContract.HORIZON_FADE_INNER,
        (distance * cos(Math.toRadians(pitchDeg))).toFloat() + Map3DShaderContract.HORIZON_FADE_MARGIN,
    )

    private fun horizonPitchBoost(): Float = 1f - smoothstep(20f, 45f, pitchDeg.toFloat())

    /** Decision 1918: none until there is land with an edge. */
    private fun landReach(): Float {
        val offset = max(abs(targetX - lastCorridorCenterX), abs(targetZ - lastCorridorCenterZ)).toFloat()
        return if (corridorEntity == 0) 0f else Map3DEdgeFade.reach(offset)
    }

    /** The skyline's landmarks' own instances, which have [matCity]'s numbers but for their haze. */
    private inline fun forEachSkylineMaterial(act: (MaterialInstance) -> Unit) {
        for (landmark in bundledSkyline) act(landmark.haze)
        for (landmark in regionalSkyline) act(landmark.haze)
        for (landmark in regionalLandmarks.values) landmark.haze?.let(act)
    }

    fun showTaipeiDecor(visible: Boolean) {
        if (destroyed || taipeiDecorVisible == visible) return
        taipeiDecorVisible = visible
        fun update(entity: Int) {
            if (visible) scene.addEntity(entity) else scene.remove(entity)
        }
        if (landmarkEntity != 0) update(landmarkEntity)
        for (consist in showcaseConsists) {
            for (entity in consist.entities) update(entity)
            trainTriangles += if (visible) consist.triangles else -consist.triangles
        }
    }

    private fun createCarEntity(mesh: GpuMesh, attach: Boolean): Int {
        val tm = engine.transformManager
        val e = EntityManager.get().create()
        RenderableManager.Builder(1)
            .boundingBox(mesh.bounds)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer)
            .material(0, matTrain)
            .castShadows(true)
            .receiveShadows(true)
            .culling(true)
            .build(engine, e)
        tm.create(e)
        // Start parked far below ground until positioned
        tm.setTransform(tm.getInstance(e), HIDDEN_MATRIX)
        if (attach) scene.addEntity(e)
        return e
    }

    private fun createConsist(
        model: TrainModelMeshes, cars: Int, carPitch: Float, attach: Boolean = true,
    ): ConsistEntities {
        var triangles = 0
        val entities = IntArray(cars) { idx ->
            val mesh = model.carAt(idx, cars)
            triangles += mesh.triangles
            createCarEntity(mesh, attach)
        }
        if (attach) trainTriangles += triangles
        return ConsistEntities(entities, carPitch, triangles, model)
    }

    /**
     * Decision 2474: resizes an attached live [consist] to [newCars] in place, reusing existing
     * car entities whose [WornTrainModels.Car] role still appears, destroying surplus entities
     * after unmounting boards, and updating [trainTriangles] by the exact delta.
     */
    private fun resizeConsist(consist: ConsistEntities, newCars: Int): ConsistEntities {
        if (consist.entities.size == newCars) return consist
        val plan = DynamicConsistSizing.planEntityResize(
            oldEntities = consist.entities,
            newCars = newCars,
            hasMiddle = consist.model.mid != null,
            hasTail = consist.model.tail != null,
        )
        if (plan.destroy.isNotEmpty()) {
            // Its signs before the cars they hang on; the next frame hangs up the others' again.
            trainBoards.unmount()
            for (e in plan.destroy) destroyEntityIfAlive(e)
        }
        var triangles = 0
        val entities = IntArray(newCars) { idx ->
            val mesh = consist.model.carAt(idx, newCars)
            triangles += mesh.triangles
            val existing = plan.slots[idx]
            if (existing != EntityResizePlan.NEW_ENTITY) existing else createCarEntity(mesh, attach = true)
        }
        trainTriangles += triangles - consist.triangles
        return ConsistEntities(entities, consist.carPitch, triangles, consist.model).also {
            it.trainId = consist.trainId
            it.isPlaced = consist.isPlaced
        }
    }

    private fun destroyConsist(consist: ConsistEntities) {
        // Its signs before the cars they hang on; the next frame hangs up the others' again.
        trainBoards.unmount()
        for (e in consist.entities) destroyEntityIfAlive(e)
        trainTriangles -= consist.triangles
    }

    private fun destroyEntityIfAlive(entity: Int) {
        if (entity != 0) {
            scene.remove(entity)
            engine.destroyEntity(entity)
            EntityManager.get().destroy(entity)
        }
    }

    /**
     * Decision 1421 + Decision 2474: keeps pooled live consists within [pooledModelTargets],
     * matches this frame's [drawn] trains by affinity and car count (1–16 cars), resizes or
     * creates consists dynamically, and caps new Filament car entities per frame to
     * [MAX_TRAIN_CAR_ENTITIES_MADE_PER_FRAME]. A kind whose meshes did not load has none.
     */
    private fun resizeLivePools(drawn: Int) {
        for (kind in livePools.indices) {
            if (trainModelMeshes[kind] == null) liveNeeded[kind] = 0
        }
        val pooled = IntArray(livePools.size) { livePools[it].size }
        val targets = pooledModelTargets(pooled, liveNeeded, maxNew = TRAIN_MODELS_MADE_PER_FRAME)
        livePoolCoordinator.reconcile(
            pools = livePools,
            targets = targets,
            drawnCount = drawn,
            drawnKinds = drawnKinds,
            drawnTrainIds = drawnTrainIds,
            drawnCars = drawnCars,
            kindAvailable = { kind -> trainModelMeshes[kind] != null },
            hasMiddle = { kind -> trainModelMeshes[kind]?.mid != null },
            hasTail = { kind -> trainModelMeshes[kind]?.tail != null },
            carsOf = { consist -> consist.entities.size },
            trainIdOf = { consist -> consist.trainId },
            create = { kind, cars ->
                val meshes = requireNotNull(trainModelMeshes[kind]) { "kind $kind meshes missing" }
                createConsist(meshes, cars = cars, carPitch = DEFAULT_LIVE_CAR_PITCH_METRES)
            },
            resize = { _, consist, newCars -> resizeConsist(consist, newCars) },
            destroy = { _, consist -> destroyConsist(consist) },
            maxNewCarEntities = MAX_TRAIN_CAR_ENTITIES_MADE_PER_FRAME,
        )
        for (kind in livePools.indices) {
            livePlaced[kind] = minOf(livePlaced[kind], livePools[kind].size)
        }
    }

    /** Decision 2376: looks for the places of [mesh]'s signs off the main thread; until they are known it has none. */
    private fun measureSigns(mesh: GpuMesh, packed: PackedMesh3D, isCab: Boolean) {
        if (destroyed) return
        submitBoardWork {
            try {
                mesh.signs = TrainBoardAnchors.of(packed, isCab)
            } catch (e: Exception) {
                Log.w(TAG, "No places for the destination signs of ${packed.name}", e)
            }
        }
    }

    /** Decision 2592 (AUD-06): lazily spins up [boardWork] only while alive and swallows shutdown races. */
    private fun submitBoardWork(task: Runnable) {
        if (destroyed) return
        val work = boardWork ?: Executors.newSingleThreadExecutor { Thread(it, "train boards").apply { isDaemon = true } }.also { boardWork = it }
        try {
            work.execute(task)
        } catch (_: RejectedExecutionException) {
            // Shutting down concurrently with destroy(); ignore late destination-board work.
        }
    }

    fun loadTrainBoardLetters(glyphs: Map3DBoardGlyphs?) {
        if (glyphs == null) Log.w(TAG, "The destination signs' letters could not be read; no sign is drawn")
        if (!destroyed) trainBoards.glyphs = glyphs
    }

    fun updateTrainBoards(says: Map<Long, TrainBoardSays>) {
        trainBoardSays = says
    }

    fun updateUnboughtConsists(consists: List<UnboughtTrain3DConsist>) {
        latestUnboughtConsists = consists
    }

    fun updateIdleFollowConsist(consist: UnboughtTrain3DConsist?) {
        latestIdleFollowConsist = consist
    }

    /** Decision 2376: this frame's signs, the trains and the eye being where they are drawn. */
    private fun showTrainBoards(eye: SpeedSense3D.Eye, followedId: Long?, lights: Float, seconds: Double) {
        val tm = engine.transformManager
        val own = followedId ?: -1L
        for (kind in livePools.indices) {
            for (index in 0 until minOf(liveUsed[kind], livePools[kind].size)) {
                val consist = livePools[kind][index]
                val says = trainBoardSays[consist.trainId] ?: continue
                val reach = Map3DTrainBoardLOD.REACH + consist.length
                val x = eye.x - consist.headX
                val z = eye.z - consist.headZ
                if (!(x * x + z * z <= reach * reach)) continue
                val last = consist.entities.size - 1
                for ((car, entity) in consist.entities.withIndex()) {
                    val isEnd = car == 0 || car == last
                    val signs = consist.model.carAt(car, consist.entities.size).signs
                    if (signs.isEmpty()) continue
                    tm.getTransform(tm.getInstance(entity), boardCarMatrix)
                    for (sign in signs) {
                        val isFront = sign.place == TrainBoardSign.Place.FRONT
                        if (!isFront || isEnd) trainBoards.offer(entity, boardCarMatrix, sign, says, isOwnEnd = isFront && consist.trainId == own)
                    }
                }
            }
        }
        trainBoards.step(
            eye = Map3DTrainBoardLOD.Point(eye.x.toFloat(), eye.y.toFloat(), eye.z.toFloat()),
            hidesOwnEnds = Map3DTrainBoardLOD.hidesOwnEnds(if (railLevelEye != null) Map3DFollowEngine.View.CAB else null),
            seconds = seconds,
            reduceMotion = AndroidMotionPolicy.isReduced,
            lights = lights,
        )
    }

    /**
     * Decision 2376: [TrainBoardLayer]'s signs in Filament, each two entities whose parent is the car: a shallow box, and
     * the letters 2 mm before it. They wear [material] in instances of their own, whose `lights` is how
     * brightly that sign glows and whose `colourGrade` leaves next to nothing of the paint the sun would light.
     */
    private inner class TrainBoardHand : TrainBoardLayer.Hand<GpuMesh> {
        private inner class Sign {
            val face = BoardPart(-1f)
            val letters = BoardPart(-2f)
            var hasLetters = false
        }

        private inner class BoardPart(depthOffset: Float) {
            val entity: Int = EntityManager.get().create()
            val look: MaterialInstance = initMaterialInstance(rough = 1f, metal = 0f, refl = 0f).apply {
                // Filament turns it round for its reversed depth: below 0 is towards the eye.
                setPolygonOffset(depthOffset, depthOffset)
                setParameter("colourGrade", BOARD_GRADE, BOARD_GRADE, BOARD_GRADE, 0f)
            }

            init {
                val box = box()
                RenderableManager.Builder(1)
                    .boundingBox(box.bounds)
                    .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, box.vertexBuffer, box.indexBuffer)
                    .material(0, look)
                    .castShadows(false)
                    .receiveShadows(false)
                    .culling(true)
                    .build(engine, entity)
                engine.transformManager.create(entity)
            }

            fun hang(car: Int) = engine.transformManager.let { tm -> tm.setParent(tm.getInstance(entity), if (car == 0) 0 else tm.getInstance(car)) }

            fun place() = engine.transformManager.let { tm -> tm.setTransform(tm.getInstance(entity), matrix) }

            fun draw(mesh: GpuMesh) {
                val rm = engine.renderableManager
                val instance = rm.getInstance(entity)
                rm.setGeometryAt(instance, 0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer, 0, mesh.triangles * 3)
                rm.setAxisAlignedBoundingBox(instance, mesh.bounds)
            }

            fun release() {
                destroyEntityIfAlive(entity)
                engine.destroyMaterialInstance(look)
            }
        }

        private val signs = arrayOfNulls<Sign>(Map3DTrainBoardLOD.MOST)
        private val slotTriangles = IntArray(Map3DTrainBoardLOD.MOST)
        private val matrix = FloatArray(16)
        private var box: GpuMesh? = null

        /** Decision 2387: a full-colour sign's box, its face white. */
        private var whiteBox: GpuMesh? = null

        val triangles: Int get() = slotTriangles.sum()

        private fun box(): GpuMesh = box ?: upload(TrainBoardMesh.box()).also { box = it }

        private fun box(isFullColour: Boolean): GpuMesh =
            if (isFullColour) whiteBox ?: upload(TrainBoardMesh.box(TrainBoardMesh.WHITE)).also { whiteBox = it } else box()

        override fun upload(mesh: PackedMesh3D): GpuMesh = uploadPackedMesh(mesh)

        override fun drop(mesh: GpuMesh) {
            engine.destroyVertexBuffer(mesh.vertexBuffer)
            engine.destroyIndexBuffer(mesh.indexBuffer)
        }

        override fun mount(slot: Int, car: Int, sign: TrainBoardSign) {
            val made = signs[slot] ?: Sign().also { signs[slot] = it }
            sign.write(matrix, sign.width, sign.height, sign.depth + BOARD_SUNK)
            made.face.draw(box(sign.isFullColour))
            made.face.place()
            made.face.hang(car)
            made.letters.hang(car)
            scene.addEntity(made.face.entity)
            slotTriangles[slot] = box().triangles
        }

        override fun letters(slot: Int, sign: TrainBoardSign, mesh: GpuMesh?, columns: Int) {
            val made = signs[slot] ?: return
            slotTriangles[slot] = box().triangles + (mesh?.triangles ?: 0)
            made.letters.draw(mesh ?: box())
            if (mesh != null) {
                sign.write(matrix, sign.width / columns, sign.height / Map3DTrainBoardText.ROWS, off = BOARD_LETTERS_OUT)
                made.letters.place()
            }
            if ((mesh != null) == made.hasLetters) return
            made.hasLetters = mesh != null
            if (mesh != null) scene.addEntity(made.letters.entity) else scene.remove(made.letters.entity)
        }

        override fun light(slot: Int, letters: Float, face: Float) {
            val made = signs[slot] ?: return
            made.letters.look.setParameter("lights", letters)
            made.face.look.setParameter("lights", face)
        }

        override fun clear(slot: Int) {
            val made = signs[slot] ?: return
            scene.remove(made.face.entity)
            scene.remove(made.letters.entity)
            made.hasLetters = false
            made.letters.draw(box())
            made.face.hang(0)
            made.letters.hang(0)
            slotTriangles[slot] = 0
        }

        /** After [TrainBoardLayer.clear]: the entities, their materials, and the box they drew. */
        fun release() {
            for (made in signs) {
                made?.face?.release()
                made?.letters?.release()
            }
            signs.fill(null)
            box?.let(::drop)
            box = null
            whiteBox?.let(::drop)
            whiteBox = null
        }
    }

    private fun buildVertexBuffer(vertexCount: Int): VertexBuffer = VertexBuffer.Builder()
        .bufferCount(1)
        .vertexCount(vertexCount)
        .attribute(VertexBuffer.VertexAttribute.POSITION, 0, VertexBuffer.AttributeType.FLOAT3, 0, GameCoreNative.VERTEX_3D_BYTES)
        .attribute(VertexBuffer.VertexAttribute.TANGENTS, 0, VertexBuffer.AttributeType.SHORT4, 12, GameCoreNative.VERTEX_3D_BYTES)
        .normalized(VertexBuffer.VertexAttribute.TANGENTS)
        .attribute(VertexBuffer.VertexAttribute.COLOR, 0, VertexBuffer.AttributeType.UBYTE4, 20, GameCoreNative.VERTEX_3D_BYTES)
        .normalized(VertexBuffer.VertexAttribute.COLOR)
        .attribute(VertexBuffer.VertexAttribute.UV0, 0, VertexBuffer.AttributeType.FLOAT2, 24, GameCoreNative.VERTEX_3D_BYTES)
        .attribute(VertexBuffer.VertexAttribute.CUSTOM0, 0, VertexBuffer.AttributeType.UBYTE4, 32, GameCoreNative.VERTEX_3D_BYTES)
        .normalized(VertexBuffer.VertexAttribute.CUSTOM0)
        .build(engine)

    private fun initMaterialInstance(rough: Float, metal: Float, refl: Float, of: Material = material): MaterialInstance =
        of.createInstance().apply {
            setParameter("roughness", rough)
            setParameter("metallic", metal)
            setParameter("reflectance", refl)
            setParameter("time", 0f)
            setParameter("lights", 0f)
            setParameter("mirrorStrength", 1f)
            setParameter("skyHorizon", 0.72f, 0.79f, 0.81f)
            setParameter("skyZenith", 0.21f, 0.39f, 0.67f)
            setParameter("sunDir", 0.46f, 0.74f, 0.49f)
            setParameter("sunTint", 1.0f, 0.89f, 0.70f)
            setParameter("colourGrade", 1f, 1f, 1f, 0f)
            setParameter("horizonFade", Map3DShaderContract.HORIZON_FADE_INNER, Map3DShaderContract.HORIZON_FADE_OUTER, 0f, 1f)
            setParameter("edgeFade", 0f, 0f, 0f, 1f)
            setParameter("clayMode", 0f)
            setParameter("trackSpeed", 0f, 0f, 0f, 0f)
            setOwnAir(this, 1f, 1f, Map3DShaderContract.FOG_MAX_OPACITY_DAY, 0f)
        }

    private fun uploadPackedMesh(mesh: PackedMesh3D): GpuMesh {
        val vb = buildVertexBuffer(mesh.vertexCount)
        vb.setBufferAt(engine, 0, mesh.vertices)

        val ib = IndexBuffer.Builder()
            .indexCount(mesh.indexCount)
            .bufferType(IndexBuffer.Builder.IndexType.UINT)
            .build(engine)
        ib.setBuffer(engine, mesh.indices)

        val cx = 0.5f * (mesh.minX + mesh.maxX)
        val cy = 0.5f * (mesh.minY + mesh.maxY)
        val cz = 0.5f * (mesh.minZ + mesh.maxZ)
        val hx = max(1f, 0.5f * (mesh.maxX - mesh.minX))
        val hy = max(1f, 0.5f * (mesh.maxY - mesh.minY))
        val hz = max(1f, 0.5f * (mesh.maxZ - mesh.minZ))
        return GpuMesh(vb, ib, Box(cx, cy, cz, hx, hy, hz), mesh.indexCount / 3)
    }

    fun uploadCorridorMesh(data: Scene3DMeshData) {
        if (destroyed) return
        // Decision 2403: its roads in its ground, worked out already; `null` for a land drawn as GameCoreC made it.
        val laid = data.roadLand
        // Clean up previous corridor mesh if rebuilding around a distant train
        if (corridorEntity != 0) {
            scene.remove(corridorEntity)
            engine.destroyEntity(corridorEntity)
            EntityManager.get().destroy(corridorEntity)
            corridorEntity = 0
        }
        corridorGpuMesh?.let { old ->
            engine.destroyVertexBuffer(old.vertexBuffer)
            engine.destroyIndexBuffer(old.indexBuffer)
            corridorGpuMesh = null
        }

        dropRoadLand()
        data.vertices.rewind()
        val indices = laid?.landIndices ?: data.indices
        val indexCount = laid?.landIndexCount ?: data.indexCount
        indices.rewind()
        ground = TerrainHeights3D.of(data.vertices, data.vertexCount)
        tunnelGuard.tunnels = data.tunnels
        val vb = buildVertexBuffer(data.vertexCount)
        vb.setBufferAt(engine, 0, data.vertices)

        val ib = IndexBuffer.Builder()
            .indexCount(indexCount)
            .bufferType(IndexBuffer.Builder.IndexType.UINT)
            .build(engine)
        ib.setBuffer(engine, indices)

        val bounds = Box(data.centerX, 100f, data.centerZ, 24_000f, 500f, 24_000f)
        val gpu = GpuMesh(vb, ib, bounds, indexCount / 3)
        corridorGpuMesh = gpu
        corridorTriangles = gpu.triangles
        // Decision 2335: land with no roads has no traffic, from its first frame.
        if (data.roadIndexCount == 0) streetTraffic.drive(null)
        lastCorridorCenterX = data.centerX
        lastCorridorCenterZ = data.centerZ

        corridorEntity = EntityManager.get().create()
        // Decision 2331: the roads, last in the mesh, are drawn with their own light; most maps have none.
        // Decision 2403: not here once they are laid in the ground.
        val roads = if (laid == null) data.roadIndexCount else 0
        val land = indexCount - roads
        RenderableManager.Builder(if (roads > 0) 2 else 1)
            .boundingBox(bounds)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, vb, ib, 0, land)
            .material(0, matCity)
            .apply {
                if (roads > 0) geometry(1, RenderableManager.PrimitiveType.TRIANGLES, vb, ib, land, roads).material(1, matRoad)
            }
            .castShadows(true)
            .receiveShadows(true)
            .culling(false)
            .build(engine, corridorEntity)
        scene.addEntity(corridorEntity)
        laid?.let(::standRoadLand)
        Log.i(TAG, "Uploaded GameCoreC 3D mesh: ${data.vertexCount} verts, ${gpu.triangles} tris (built in ${data.buildNanos / 1_000_000} ms)")
        // Decision 1838: another world took the screen; the camera may look far from its origin.
        if (corridorRequest.arrived(data.centerX, data.centerZ)) {
            maybeRequestCorridor(targetX.toFloat(), targetZ.toFloat())
        }
    }

    /** Decision 2403: what of the land [RoadLand3D] made. */
    private class RoadLandPart(val entity: Int, val mesh: GpuMesh)

    /** The ground of a chunk its roads cut, and from afar its simple ground instead. */
    private class CutGround(ground: RoadLand3D.Ground, val near: RoadLandPart, val far: RoadLandPart?) {
        val swap = RoadLand3D.Swap(ground)
        val shown: RoadLandPart get() = if (swap.isFar && far != null) far else near
    }

    private val roadParts = ArrayList<RoadLandPart>()
    private val cutGrounds = ArrayList<CutGround>()

    private fun roadLandPart(packed: PackedMesh3D, of: MaterialInstance): RoadLandPart {
        val mesh = uploadPackedMesh(packed)
        val entity = EntityManager.get().create()
        RenderableManager.Builder(1)
            .boundingBox(mesh.bounds)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer)
            .material(0, of)
            .castShadows(true)
            .receiveShadows(true)
            .culling(true)
            .build(engine, entity)
        return RoadLandPart(entity, mesh)
    }

    private fun standRoadLand(laid: RoadLand3D) {
        laid.solids?.let { roadParts += roadLandPart(it, matCity) }
        // Decision 2331: the roads, with their own light.
        laid.roads?.let { roadParts += roadLandPart(it, matRoad) }
        for (part in roadParts) scene.addEntity(part.entity)
        for (ground in laid.grounds) {
            val cut = CutGround(ground, roadLandPart(ground.near, matCity), ground.far?.let { roadLandPart(it, matCity) })
            cutGrounds += cut
            scene.addEntity(cut.near.entity)
        }
        showCutGrounds()
        Log.i(
            TAG,
            "Roads laid: ${laid.avenues.size} roads, ${laid.grounds.size} cut chunks (${laid.grounds.count { it.far != null }} simple from afar), " +
                "${roadTriangles()} tris, ${laid.lampCount} parapet lamps, ${laid.jointCount} joints",
        )
    }

    private fun roadTriangles(): Int = roadParts.sumOf { it.mesh.triangles } + cutGrounds.sumOf { it.shown.mesh.triangles }

    /** Each cut chunk's ground by how far off it is ([RoadLand3D.Swap]). */
    private fun showCutGrounds() {
        if (cutGrounds.isEmpty()) return
        val eye = eyeSeen ?: return
        for (cut in cutGrounds) {
            val was = cut.shown
            if (!cut.swap.step(eye, distance.toFloat(), lensDegrees)) continue
            scene.addEntity(cut.shown.entity)
            scene.remove(was.entity)
        }
    }

    /** The entities before the buffers they draw. */
    private fun dropRoadLand() {
        for (part in roadParts + cutGrounds.flatMap { listOfNotNull(it.near, it.far) }) {
            scene.remove(part.entity)
            destroyEntityIfAlive(part.entity)
            engine.destroyVertexBuffer(part.mesh.vertexBuffer)
            engine.destroyIndexBuffer(part.mesh.indexBuffer)
        }
        roadParts.clear()
        cutGrounds.clear()
    }

    /**
     * Decision 2403: draws the bore round the followed train while it is in a tunnel or by its
     * mouth, made anew as it runs on. The last one stays until the next is there.
     * Decision 2461: else the bore behind the portal nearest where the camera looks, so none is
     * seen through into nothing; and one the camera is already in is made at once.
     */
    private fun showBore() {
        val tunnels = tunnelGuard.tunnels
        boreMade?.let { made ->
            boreMade = null
            // Not one asked for before the camera went elsewhere.
            if (made.tunnels === tunnels && made.center === boreCenter) {
                dropBore()
                made.mesh?.let(::standBore)
                boreStandsAt = made.center
            }
        }
        val center = if (tunnelGuard.wanted > 0f || tunnelGuard.isInside) {
            Map3DFollowEngine.Point(ride.x.toFloat(), ride.y.toFloat(), ride.z.toFloat())
        } else {
            tunnels?.openingInSight(targetX, targetZ)
        }
        if (center != null && tunnels != null && boreKeeper.needs(tunnels, center.x.toDouble(), center.z.toDouble())) {
            boreCenter = center
            val isRound = isBoreShown && boreStandsAt?.let { hypot(it.x - center.x, it.z - center.z) < Tunnels3D.REACH } == true
            if (tunnelGuard.isInside && !isRound) {
                dropBore()
                tunnels.boreAround(center)?.let(::standBore)
                boreStandsAt = center
            } else {
                val work = boreWork ?: Executors.newSingleThreadExecutor { Thread(it, "tunnel bore").apply { isDaemon = true } }.also { boreWork = it }
                work.execute { boreMade = BoreMade(tunnels, center, tunnels.boreAround(center)) }
            }
        }
        val isShown = center != null && boreEntity != 0
        if (isShown == isBoreShown) return
        isBoreShown = isShown
        if (boreEntity != 0) if (isShown) scene.addEntity(boreEntity) else scene.remove(boreEntity)
    }

    private fun standBore(packed: PackedMesh3D) {
        val mesh = uploadPackedMesh(packed)
        boreMesh = mesh
        boreEntity = EntityManager.get().create()
        RenderableManager.Builder(1)
            .boundingBox(mesh.bounds)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer)
            .material(0, matCity)
            // Its roof keeps the sun out of it.
            .castShadows(true)
            .receiveShadows(true)
            .culling(true)
            .build(engine, boreEntity)
    }

    /** The entity before the buffers it draws. */
    private fun dropBore() {
        isBoreShown = false
        destroyEntityIfAlive(boreEntity)
        boreEntity = 0
        boreMesh?.let {
            engine.destroyVertexBuffer(it.vertexBuffer)
            engine.destroyIndexBuffer(it.indexBuffer)
        }
        boreMesh = null
    }

    /** Decision 2331: the map is [world]'s; its night takes the street lights of that place. */
    fun lightStreetsOf(world: WorldRegionInfo?) = nightStreets.lookAt(world)

    fun updateFrame(frame: WorldFrame?) {
        latestFrame = frame
        stepRideSound(frame)
    }

    /** Decision 1972: the rails of the land last uploaded. */
    fun updateRails(next: RailTracks3D) {
        if (destroyed) return
        next.ground = ground
        next.stations = stationsSnapshot
        rails = next
        opticalFlow.wayChanged()
    }

    // Decision 2035: the platform screen doors.

    fun hasScreenDoors(sites: List<ScreenDoorSite>): Boolean = destroyed || screenDoors.isStanding(sites)

    /** [sites] in place of the doors there are; [meshes] is what [ScreenDoorSite.meshes] made of them. */
    fun standScreenDoors(sites: List<ScreenDoorSite>, meshes: List<PackedMesh3D>) {
        if (destroyed) return
        try {
            screenDoors.stand(sites, meshes)
        } catch (e: Exception) {
            Log.w(TAG, "Platform screen doors could not be uploaded; none drawn", e)
        }
        showNearScreenDoors()
        Log.i(TAG, "Platform screen doors: ${sites.size} platforms, ${screenDoors.parts.size} meshes, ${screenDoors.parts.sumOf { it.mesh.triangles }} tris")
    }

    private fun makeScreenDoors(packed: PackedMesh3D): ScreenDoorPart {
        val mesh = uploadPackedMesh(packed)
        val part = ScreenDoorPart(EntityManager.get().create(), mesh)
        try {
            RenderableManager.Builder(1)
                .boundingBox(mesh.bounds)
                .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer)
                .material(0, matCity)
                .castShadows(false)
                .receiveShadows(true)
                .culling(true)
                .build(engine, part.entity)
        } catch (e: Exception) {
            dropScreenDoors(part)
            throw e
        }
        scene.addEntity(part.entity)
        return part
    }

    /** The entity before the buffers it draws. */
    private fun dropScreenDoors(part: ScreenDoorPart) {
        destroyEntityIfAlive(part.entity)
        engine.destroyVertexBuffer(part.mesh.vertexBuffer)
        engine.destroyIndexBuffer(part.mesh.indexBuffer)
    }

    /** Takes them out of the scene while the camera is too far to see them. */
    private fun showNearScreenDoors() {
        val eye = eyeSeen ?: return
        if (!screenDoors.look(eye.x, eye.y, eye.z)) return
        for (part in screenDoors.parts) if (screenDoors.isShown) scene.addEntity(part.entity) else scene.remove(part.entity)
    }

    /** Decision 1972: how the followed train sounds at this tick, and what it meets. */
    private fun stepRideSound(frame: WorldFrame?) {
        val id = if (running && currentPreset == CameraPreset3D.LIVE_TRAIN) trackedTrainId else null
        val state = followedTrain?.takeIf { it.trainId == id }
        if (frame == null || id == null || state == null) {
            silenceRide()
            return
        }
        val rows = frame.trains3d
        var me = PassingTrain(id, state.sceneX, state.sceneY, state.sceneZ, state.yawRadians, state.speedKmh / 3.6)
        val row = trainIndexOf(rows, frame.train3dCount, id)
        fun trainAt(index: Int, speed: Double?): PassingTrain {
            val base = index * GameCoreNative.TRAIN_3D_STRIDE
            return PassingTrain(
                trainIdAt(rows, index), rows[base + 1].toDouble(), rows[base + 2].toDouble(), rows[base + 3].toDouble(),
                rows[base + 4].toDouble(), speed,
            )
        }
        if (row >= 0) me = trainAt(row, me.speed)
        val others = ArrayList<PassingTrain>()
        for (index in 0 until frame.train3dCount) {
            if (index == row) continue
            val base = index * GameCoreNative.TRAIN_3D_STRIDE
            // Farther than this it cannot be met by the next tick, even at 60 times.
            if (abs(rows[base + 1] - me.x) < MEETING_METRES && abs(rows[base + 3] - me.z) < MEETING_METRES) others += trainAt(index, null)
        }
        onRideSound(
            rideSound.step(
                me = me,
                train = trainVariants.acousticsOf(id, state.cars, state),
                section = sectionUnder(frame, me),
                others = others,
                inCab = railLevelView,
                tenthsPerTick = frame.tenthsPerTick,
                dayTime = frame.timeOfDaySeconds,
                now = System.nanoTime() / 1e9,
                turnoutsCrossed = state.turnoutsCrossed,
            ),
        )
    }

    private fun silenceRide() {
        rideSound.reset()
        onRideSound(null)
    }

    /** What carries the track under train [me]'s nose: a tunnel by how much of its first car is hidden, the rest from the drawn land. */
    private fun sectionUnder(frame: WorldFrame, me: PassingTrain): TrackSection {
        if (rideSound.isNoseInTunnel(frame.carPoses?.posesFor(me.id)?.firstOrNull()?.visibility)) return TrackSection.TUNNEL
        val place = TrackPoint(me.x, me.y, me.z, me.yaw)
        val tracks = rails ?: return TrackSection.GROUND
        return when {
            tracks.isOnBridge(place) -> TrackSection.BRIDGE
            tracks.isElevated(place) -> TrackSection.VIADUCT
            else -> TrackSection.GROUND
        }
    }

    /** Decision 1719: the lines, for each live train's model. */
    fun updateLines(lines: List<LineSummary>) {
        trainVariants.setLines(lines)
    }

    /** Decision 1734: the player's train look per line ([TrainVariantTable.variantOf]'s `liveryOverrides`). */
    @Volatile private var trainLiveryOverrides: Map<String, TrainModelVariant> = emptyMap()

    fun updateTrainLiveryOverrides(overrides: Map<String, TrainModelVariant>) {
        trainLiveryOverrides = overrides
    }

    /** Decision 1719: which line each train runs on, for its model. */
    fun updateTrainLines(trainLines: Map<Long, Int>) {
        trainVariants.setTrainLines(trainLines)
    }

    fun updateFollowedTrain(state: TrainFollowState?) {
        followedTrain = state
    }

    fun updateStations(stations: List<StationPlace>) {
        stationsSnapshot = stations
        rails?.stations = stations
    }

    fun focusAt(x: Float, z: Float, dist: Float?, y: Float = 12f, exitFollow: Boolean = false) {
        if (exitFollow && currentPreset == CameraPreset3D.LIVE_TRAIN) {
            currentPreset = CameraPreset3D.TAIPEI
            trackedTrainId = null
        }
        targetX = x.toDouble()
        targetY = y.toDouble()
        targetZ = z.toDouble()
        if (dist != null) distance = dist.toDouble().coerceIn(distances)
        maybeRequestCorridor(x, z)
    }

    /** Decision 1672: the 3D small map moves the ground target only; heading, pitch and distance stay. */
    fun focusKeepingOrbit(x: Float, z: Float) {
        if (destroyed || !x.isFinite() || !z.isFinite()) return
        framePacer.noteTouch(System.nanoTime())
        if (currentPreset == CameraPreset3D.LIVE_TRAIN) {
            currentPreset = CameraPreset3D.TAIPEI
            trackedTrainId = null
        }
        targetX = x.toDouble()
        targetZ = z.toDouble()
        maybeRequestCorridor(x, z)
    }

    // Decision 2006: the turn back to north under way. The system's animation speed is its own.
    private var northTurn: ValueAnimator? = null

    /** Decision 2006: back to north the shorter way round; at once when the system's animations are off. */
    fun turnNorth() {
        if (destroyed) return
        framePacer.noteTouch(System.nanoTime())
        if (currentPreset == CameraPreset3D.LIVE_TRAIN || railLevelEye != null) return
        stopNorthTurn()
        if (AndroidMotionPolicy.isReduced) {
            yawDeg = 0.0
            return
        }
        val from = yawDeg
        northTurn = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = Map3DCompassPolicy.TURN_NORTH_MILLIS
            interpolator = DecelerateInterpolator()
            addUpdateListener { yawDeg = Map3DCompassPolicy.yawTurningNorth(from, it.animatedFraction.toDouble()) }
            start()
        }
    }

    /** A finger on the map, or a camera sent elsewhere, takes over from the turn. */
    private fun stopNorthTurn() {
        northTurn?.cancel()
        northTurn = null
    }

    private var lastOrbitPublishNanos = 0L
    private var publishedOrbit: CameraOrbitalState? = null

    /** The camera as it is drawn, for whoever projects with it: the orbit, or the one that looks as the rail-level view does. */
    private fun seenOrbit(): CameraOrbitalState =
        railLevelEye?.let { SpeedSense3D.orbitOf(it, ride.yaw, lensDegrees, viewportWidth, viewportHeight) } ?: CameraOrbitalState(
            targetX = targetX,
            targetY = targetY,
            targetZ = targetZ,
            yawDeg = yawDeg,
            pitchDeg = pitchDeg,
            distance = distance,
            viewportWidth = viewportWidth,
            viewportHeight = viewportHeight,
            verticalFovDeg = lensDegrees.takeIf { it > 0f }?.toDouble(),
        )

    /** Decision 1672: hands the orbit to [onCameraOrbit] at most every 100 ms, and only when it changed. */
    private fun publishCameraOrbit(frameTimeNanos: Long) {
        if (frameTimeNanos - lastOrbitPublishNanos < 100_000_000L) return
        val orbit = seenOrbit()
        lastOrbitPublishNanos = frameTimeNanos
        if (orbit == publishedOrbit) return
        publishedOrbit = orbit
        onCameraOrbit(orbit)
    }

    private fun buildSunShadowOptions(cascades: Int): LightManager.ShadowOptions =
        LightManager.ShadowOptions().apply {
            mapSize = appliedShadowMapSize
            shadowCascades = cascades.coerceIn(1, 4)
            stable = true
            shadowFar = Map3DShaderContract.SHADOW_FAR
            constantBias = 0.0012f
            normalBias = 0.8f
        }

    /** The player's [tier], where no guard of decision 1769 has it. */
    fun setRenderTier(tier: RenderTier3D) {
        hostTier = tier
        applyLook()
    }

    /** Decision 2018: where this device starts the views that follow a train. */
    private fun rideBaseTier(context: Context): Map3DRideTier {
        val display = context.getSystemService(WindowManager::class.java).maximumWindowMetrics.bounds
        val smallestDp = min(display.width(), display.height()) / context.resources.displayMetrics.density
        return Map3DRideTier.base(
            Map3DDeviceTier.of(
                runtimeGuard?.state?.value?.deviceMemoryTier ?: DeviceMemoryTier.UNKNOWN,
                Build.VERSION.MEDIA_PERFORMANCE_CLASS,
            ),
            Map3DDeviceTier.isTablet(
                smallestDp.toInt(),
                hasHinge = context.packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_HINGE_ANGLE),
            ),
        )
    }

    /**
     * Decision 2018: works out the look anew ([Map3DFilamentLook.of]: the player's
     * choice, the guard's tier, the ride's) and tells Filament what changed of it.
     */
    fun applyLook() {
        if (destroyed) return
        val guard = runtimeGuard?.state?.value
        val look = Map3DFilamentLook.of(
            ride = rideQuality,
            chosen = guard?.requestedTier ?: hostTier,
            effective = guard?.effectiveTier ?: hostTier,
            cascades = guard?.shadowCascades ?: RuntimeMemoryThermalGuard.SHADOW_CASCADES_STANDARD,
            thermal = guard?.thermalLevel ?: ThermalLevel.NONE,
            density = surfaceView.resources.displayMetrics.density,
        )
        val last = appliedLook
        if (look == last) return
        appliedLook = look
        val eco = look.tier == RenderTier3D.LOW_POWER
        if (look.tier != last?.tier) {
            lowPowerMode = eco
            view.antiAliasing = if (eco) View.AntiAliasing.NONE else View.AntiAliasing.FXAA
            view.dithering = if (eco) View.Dithering.NONE else View.Dithering.TEMPORAL
            view.multiSampleAntiAliasingOptions = View.MultiSampleAntiAliasingOptions().apply {
                this.enabled = false
                sampleCount = 1
            }
            renderer.frameRateOptions = renderer.frameRateOptions.apply {
                interval = if (eco) 2 else 1
            }
        }
        if (look.tier != last?.tier || look.resolutionScale != last.resolutionScale) {
            view.dynamicResolutionOptions = View.DynamicResolutionOptions().apply {
                this.enabled = look.resolutionScale < 1f
                minScale = look.resolutionScale
                maxScale = look.resolutionScale
                homogeneousScaling = true
                quality = if (eco) View.QualityLevel.LOW else View.QualityLevel.MEDIUM
            }
        }
        if (last == null || look.sun != last.sun) applySunShadows(look.sun)
        if (look.leastLandmarkDp != last?.leastLandmarkDp) showFarLandmarks()
        Log.i(TAG, "3D render tier=${look.tier} ride=${rideQuality.tier} (shadows=${look.sun != null}, cascades=$appliedShadowCascades, map=$appliedShadowMapSize, aa=${view.antiAliasing}, scale=${look.resolutionScale}, interval=${if (eco) 2 else 1})")
    }

    /** Only for what [Map3DRideAdaptiveQuality.settle] let through: it is seen all over the picture at once. */
    private fun applySunShadows(sun: Map3DSunShadowPlan?) {
        view.isShadowingEnabled = sun != null
        if (sun == null) return
        val clampedCascades = sun.cascades
        if (clampedCascades == appliedShadowCascades && sun.mapSize == appliedShadowMapSize) return
        appliedShadowCascades = clampedCascades
        appliedShadowMapSize = sun.mapSize
        val lm = engine.lightManager
        val li = lm.getInstance(sunEntity)
        if (li != 0) lm.setShadowOptions(li, buildSunShadowOptions(clampedCascades))
    }

    /** Decision 2018: leaves out the landmarks too small to be seen from the train ([Map3DRideTier.leastLandmarkDp]). */
    private fun showFarLandmarks() {
        if (regionalLandmarks.isEmpty()) return
        val leastDp = appliedLook?.leastLandmarkDp ?: 0f
        val dpPerRadian = Map3DFarLandmark.dpPerRadian(viewportHeight, surfaceView.resources.displayMetrics.density, lensDegrees)
        val eye = eyeSeen
        for (landmark in regionalLandmarks.values) {
            // Decision 2357: the tallest are what is seen farthest.
            if (landmark.haze != null) continue
            val away = if (eye == null) 0.0 else {
                val dx = landmark.x - eye.x
                val dy = landmark.y - eye.y
                val dz = landmark.z - eye.z
                sqrt(dx * dx + dy * dy + dz * dz)
            }
            val drawn = Map3DFarLandmark.isDrawn(landmark.isDrawn, landmark.metres, away, dpPerRadian, leastDp)
            if (drawn == landmark.isDrawn) continue
            landmark.isDrawn = drawn
            if (drawn) scene.addEntity(landmark.entity) else scene.remove(landmark.entity)
        }
    }

    /** Decision 2018: a new half second begins, for how well the phone keeps up. */
    private fun startMeasuring() {
        frameCounter = 0
        fpsWindowStartNanos = System.nanoTime()
        rideWindow.restart()
    }

    /** A frame's time on the GPU, of the last few; negative where the phone does not tell it. */
    private fun gpuFrameNanos(): Long {
        gpuNanos.fill(-1L)
        val count = renderer.getFrameInfoHistory(frameInfos)
        for (index in 0 until min(count, frameInfos.size)) gpuNanos[index] = frameInfos[index].gpuFrameDuration
        return Map3DRideLoad.medianGpuNanos(gpuNanos)
    }

    /** Decision 2018: whether a train is followed, and stands at a station. Asked at every frame; only a change does anything. */
    private fun updateRideMotion() {
        val id = if (currentPreset == CameraPreset3D.LIVE_TRAIN) trackedTrainId else null
        val motion = Map3DRideAdaptiveQuality.rideMotion(isFollowing = id != null, trainId = id, train = followedTrain)
        if (rideQuality.move(motion, System.currentTimeMillis())) applyLook()
    }

    /** [shot]: where [preset] looks on the live map ([CameraPresets3D.shot]); `null` for [CameraPreset3D.LIVE_TRAIN]. */
    fun applyPreset(preset: CameraPreset3D, shot: CameraShot3D?, requestedTrainId: Long? = null) {
        stopNorthTurn()
        currentPreset = preset
        val staysInPlace = leftTrainInPlace
        leftTrainInPlace = false
        if (preset != CameraPreset3D.LIVE_TRAIN) {
            trackedTrainId = null
            if (shot == null || staysInPlace) return
            targetX = shot.targetX
            targetY = shot.targetY
            targetZ = shot.targetZ
            yawDeg = shot.yawDeg
            distance = shot.distance
            tilt = Map3DTilt(shot.pitchDeg)
            refreshPitch()
            maybeRequestCorridor(shot.corridorX, shot.corridorZ)
            return
        }
        yawDeg = -35.0
        distance = 220.0
        tilt = Map3DTilt(24.0)
        refreshPitch()
        // The asked train and no other: when it is not on the track now the
        // camera waits where it is, and the frame loop picks one only when
        // none was asked for.
        trackedTrainId = requestedTrainId
        val frame = latestFrame
        if (frame != null && requestedTrainId != null) {
            val index = trainIndexOf(frame.trains3d, frame.train3dCount, requestedTrainId)
            if (index >= 0) focusOnTrain(frame, index)
        }
    }

    private fun pickPreferredLiveTrain(frame: WorldFrame): Int {
        // Pick a moving elevated viaduct train (prefer one with state == 1 and y > 25 m)
        for (i in 0 until frame.train3dCount) {
            val base = i * GameCoreNative.TRAIN_3D_STRIDE
            val y = frame.trains3d[base + 2]
            val st = frame.trains3d[base + 5].toInt()
            if ((st and 1) == 1 && y > 25f) return i
        }
        for (i in 0 until frame.train3dCount) {
            val base = i * GameCoreNative.TRAIN_3D_STRIDE
            val st = frame.trains3d[base + 5].toInt()
            if ((st and 1) == 1) return i
        }
        return 0
    }

    private fun focusOnTrain(frame: WorldFrame, index: Int) {
        val base = index * GameCoreNative.TRAIN_3D_STRIDE
        val tx = frame.trains3d[base + 1]
        val ty = frame.trains3d[base + 2]
        val tz = frame.trains3d[base + 3]
        targetX = tx.toDouble()
        targetY = ty.toDouble()
        targetZ = tz.toDouble()
        maybeRequestCorridor(tx, tz)
    }

    private fun maybeRequestCorridor(cx: Float, cz: Float) {
        if (corridorRequest.shouldRequest(cx, cz)) onRequestCorridor(cx, cz)
    }

    private fun buildHemisphereIbl(
        upLin: FloatArray,
        downLin: FloatArray,
        intensity: Float,
        daylight: Float,
    ): IndirectLight {
        val sideScale = 0.4f + 0.6f * daylight
        val sh2 = floatArrayOf(
            0.46f * (upLin[0] + downLin[0]), 0.46f * (upLin[1] + downLin[1]), 0.46f * (upLin[2] + downLin[2]),
            0.28f * (upLin[0] - downLin[0]), 0.28f * (upLin[1] - downLin[1]), 0.28f * (upLin[2] - downLin[2]),
            0.03f * sideScale, 0.02f * sideScale, 0.01f * sideScale,
            0.04f * sideScale, 0.03f * sideScale, 0.01f * sideScale,
        )
        return IndirectLight.Builder()
            .irradiance(2, sh2)
            .intensity(intensity)
            .build(engine)
    }

    fun setFramingShift(shiftX: Float, shiftY: Float) {
        targetShiftX = shiftX.coerceIn(-0.30f, 0.30f)
        targetShiftY = shiftY.coerceIn(-0.30f, 0.30f)
    }

    fun panByDp(dxDp: Float, dyDp: Float) {
        framePacer.noteTouch(System.nanoTime())
        val density = surfaceView.resources.displayMetrics.density.coerceAtLeast(1f)
        panByPixels(dxDp * density, dyDp * density)
    }

    fun zoomByFactor(factor: Double) {
        if (!factor.isFinite() || factor <= 0.0) return
        framePacer.noteTouch(System.nanoTime())
        if (railLevelEye != null) return
        distance = (distance * factor).coerceIn(distances)
    }

    /** Decision 1918: the angle the camera is drawn at, from its orbit, its lean, its distance and the ground under it. */
    private fun refreshPitch() {
        if (photoOn) {
            pitchDeg = PhotoCamera3D.clearPitch(photoPitchDeg, targetX, targetY, targetZ, yawDeg, distance) { x, z ->
                ground?.heightAt(x, z) ?: Double.NaN
            }
            return
        }
        pitchDeg = tilt.clearPitchDeg(targetX, targetY, targetZ, yawDeg, distance, ground)
    }

    private fun beginTiltDrag(ev: MotionEvent, density: Float) {
        tiltDragStartX = targetX
        tiltDragStartZ = targetZ
        tiltDragStartDistance = distance
        // From so far out that no lean shows, two fingers only move and zoom.
        val leans = ev.pointerCount == 2 && (photoOn || Map3DTilt.leanShare(distance) > 0.0)
        tiltDrag = if (!leans) null else TwoFingerTilt(
            ev.getX(0) / density, ev.getY(0) / density, ev.getX(1) / density, ev.getY(1) / density,
        )
    }

    /** Leans the camera when that is what the two fingers do; `false`: they move and zoom it as before. */
    private fun leansWithTwoFingers(ev: MotionEvent, density: Float): Boolean {
        if (railLevelEye != null) return false
        val drag = tiltDrag ?: return false
        if (ev.pointerCount != 2) return false
        val y0 = ev.getY(0) / density
        val y1 = ev.getY(1) / density
        val wasUndecided = drag.verdict == TwoFingerTilt.Verdict.UNDECIDED
        if (drag.move(ev.getX(0) / density, y0, ev.getX(1) / density, y1) != TwoFingerTilt.Verdict.LEANS) return false
        if (wasUndecided) {
            // What they moved and zoomed before it was decided is taken back.
            targetX = tiltDragStartX
            targetZ = tiltDragStartZ
            distance = tiltDragStartDistance
            tiltDragLastDp = drag.drop(y0, y1)
        }
        // Decision 1938: each move from the angle seen, which the ground may hold up.
        val drop = drag.drop(y0, y1)
        refreshPitch()
        if (photoOn) {
            photoPitchDeg = PhotoCamera3D.heldPitch(pitchDeg + (drop - tiltDragLastDp) * Map3DTilt.LEAN_DEGREES_PER_DP * lensReach())
        } else {
            tilt = tilt.leanedFrom(pitchDeg, (drop - tiltDragLastDp).toDouble(), distance)
        }
        tiltDragLastDp = drop
        refreshPitch()
        return true
    }

    private fun panByPixels(panX: Float, panY: Float) {
        if (railLevelEye != null) return
        val scale = distance * 0.0014 * lensReach()
        val rad = Math.toRadians(yawDeg)
        val rightX = cos(rad)
        val rightZ = sin(rad)
        val fwdX = -sin(rad)
        val fwdZ = cos(rad)
        targetX -= (panX * rightX - panY * fwdX) * scale
        targetZ -= (panX * rightZ - panY * fwdZ) * scale
        maybeRequestCorridor(targetX.toFloat(), targetZ.toFloat())
    }

    private fun syncDisplayIfChanged() {
        val disp = surfaceView.display ?: return
        if (disp.displayId != attachedDisplayId) {
            attachedDisplayId = disp.displayId
            displayHelper.attach(renderer, disp)
            displayRefreshHz = disp.refreshRate
        }
    }

    private fun updateViewportAndProjection(width: Int, height: Int) {
        framePacer.noteMotion(System.nanoTime())
        viewportWidth = max(1, width)
        viewportHeight = max(1, height)
        view.viewport = Viewport(0, 0, viewportWidth, viewportHeight)
        appliedLens = Float.NaN
        if (lensDegrees <= 0f || railLevelEye == null) lensDegrees = photoLens?.let { PhotoMode.lensDegrees(it).toFloat() } ?: stillLens()
        applyLens()
        Log.i(TAG, "onResized: ${viewportWidth}x${viewportHeight} vFov=$lensDegrees")
    }

    private fun aspect(): Double = viewportWidth.toDouble() / viewportHeight.toDouble()

    /** The orbit camera's lens at rest. */
    private fun stillLens(): Float = computeAdaptiveVerticalFovDegrees(aspect()).toFloat()

    /** Decision 1970: gives the camera [lensDegrees] and its view's near plane, only when either changed. */
    private fun applyLens() {
        val near = if (railLevelEye != null || tunnelGuard.isInside) SpeedSense3D.RAIL_LEVEL_NEAR else Map3DShaderContract.CAMERA_NEAR
        // Decision 2371: out to the mountains while they are drawn. The sun's shadows end at their own distance.
        val far = if (mountains?.isDrawn == true) Map3DHorizonRingsEngine.FAR_PLANE else Map3DShaderContract.CAMERA_FAR
        if (abs(lensDegrees - appliedLens) < 0.01f && near == appliedNear && far == appliedFar) return
        appliedLens = lensDegrees
        appliedNear = near
        appliedFar = far
        camera.setProjection(lensDegrees.toDouble(), aspect(), near, far, Camera.Fov.VERTICAL)
    }

    /** Decision 1970: sees the followed train's way from low over its rails, or goes back to the camera behind it. */
    fun setRailLevelView(on: Boolean) {
        if (railLevelView == on) return
        railLevelView = on
        framePacer.noteMotion(System.nanoTime())
    }

    /**
     * Decision 1970: a frame of the followed train [id], for how fast it feels:
     * where its nose is between two ticks ([ride]), what that does to the eye
     * ([speedSense]), the lens, and where the rail-level view stands.
     */
    private fun followSpeed(frame: WorldFrame?, id: Long?, row: Int, elapsed: Float) {
        val state = followedTrain?.takeIf { it.trainId == id }
        val base = row * GameCoreNative.TRAIN_3D_STRIDE
        if (frame == null || id == null || (row < 0 && state == null)) {
            ride.reset()
            speedSense.reset()
            railLevelEye = null
            lensDegrees = stillLens()
            showTrackBeat(null, 0f)
            return
        }
        val heading = if (row >= 0) frame.trains3d[base + 4].toDouble() else (state ?: return).yawRadians
        // The front car's own way is smoother than the piece of track under its nose; not when it is no car of a train ahead.
        val car = frame.carPoses?.posesFor(id)?.firstOrNull()?.yawRadians?.takeIf { cos(it - heading) > 0.9 }
        ride.advance(
            id = id,
            headX = targetX,
            headY = targetY,
            headZ = targetZ,
            heading = car ?: heading,
            isNewTick = frame !== rideFrame,
            elapsed = elapsed,
        )
        rideFrame = frame
        val reduceMotion = AndroidMotionPolicy.isReduced
        motionReduced = reduceMotion
        val topSpeed = trainVariants.topSpeedOf(id, state)
        speedSense.advance(
            id = id,
            readSpeed = ((state?.speedKmh ?: 0.0) / 3.6).toFloat(),
            maxSpeed = topSpeed,
            curvature = ride.curvature,
            elapsed = elapsed,
            clock = frame.tenthsPerTick.toFloat(),
            railLevel = railLevelView,
            reduceMotion = reduceMotion,
        )
        railLevelEye = if (railLevelView) SpeedSense3D.railLevelEye(ride.x, ride.y, ride.z, ride.yaw) else null
        lensDegrees = SpeedSense3D.lens(
            base = if (railLevelView) SpeedSense3D.RAIL_LEVEL_LENS else stillLens(),
            speed = speedSense.speed,
            maxSpeed = topSpeed,
            width = viewportWidth,
            height = viewportHeight,
            reduceMotion = reduceMotion,
        )
        val view = if (railLevelView) SpeedSense3D.TrackView.RAIL_LEVEL else SpeedSense3D.orbitTrackView(pitchDeg, yawDeg, ride.yaw)
        showTrackBeat(view, frame.tenthsPerTick.toFloat())
    }

    /** Decision 1982: the rhythm of the track under the followed train seen as [view] (`null`: none followed), its speed eased. */
    private fun showTrackBeat(view: SpeedSense3D.TrackView?, clock: Float) {
        val row = SpeedSense3D.trackRow(view, speedSense.speed, clock, clayOverview = clayMode != 0f, reduceMotion = motionReduced)
        fun update(inst: MaterialInstance) {
            inst.setParameter("trackSpeed", row[0], row[1], row[2], row[3])
        }
        update(matCity)
        update(matTrain)
    }

    /** Decision 1972: the posts beside the way and the lines of air of this frame, both only seen from the train. */
    private fun showSpeed(frame: WorldFrame?) {
        val inCab = railLevelEye != null && frame != null
        val isFelt = inCab && frame.tenthsPerTick <= SpeedSense3D.FASTEST_CLOCK
        val tracks = rails
        val posts = if (isFelt && tracks != null && clayMode == 0f) {
            val drawnSpeed = SpeedSense3D.drawnSpeed(speedSense.speed, frame.tenthsPerTick.toFloat())
            opticalFlow.step(TrackPoint(ride.x, ride.y, ride.z, ride.yaw), drawnSpeed, motionReduced, tracks)
        } else {
            opticalFlow.reset()
            emptyList()
        }
        placeFlowPosts(posts)

        val lines = speedLines ?: return
        val strength = SpeedSense3D.airStrength(speedSense.speed, inCab, motionReduced)
        if (strength == 0f) {
            lines.clear()
            return
        }
        val night = frame?.lighting3d?.getOrNull(3)?.coerceIn(0f, 1f) ?: 0f
        val halfLens = tan(Math.toRadians(lensDegrees / 2.0))
        lines.show(
            SpeedSense3D.airLines(
                strength = strength * (1f - 0.55f * night),
                metres = speedSense.metres,
                vanishingX = currentShiftX,
                vanishingY = currentShiftY + (tan(Math.toRadians(SpeedSense3D.RAIL_LEVEL_LOOK_DOWN.toDouble())) / halfLens).toFloat(),
                into = lines.lines,
            ),
        )
    }

    private fun placeFlowPosts(posts: List<FlowAnchor>) {
        if (posts.isEmpty() && flowPostsShown == 0) return
        if (flowPosts.isEmpty()) {
            // Made once, when the first is seen: all of them stand on one mesh.
            val mesh = uploadPackedMesh(FlowPostMesh.build()).also(loadedMeshes::add)
            flowPosts = IntArray(SpeedSense3D.MOST_FLOW_ANCHORS) {
                val entity = EntityManager.get().create()
                RenderableManager.Builder(1)
                    .boundingBox(mesh.bounds)
                    .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer)
                    .material(0, matCity)
                    .castShadows(false)
                    .receiveShadows(true)
                    .culling(true)
                    .build(engine, entity)
                engine.transformManager.create(entity, 0, HIDDEN_MATRIX)
                scene.addEntity(entity)
                entity
            }
        }
        val tm = engine.transformManager
        val shown = min(posts.size, flowPosts.size)
        for (index in 0 until shown) {
            val post = posts[index]
            val forwardX = cos(post.yaw).toFloat()
            val forwardZ = sin(post.yaw).toFloat()
            flowPostMatrix.fill(0f)
            flowPostMatrix[0] = forwardX
            flowPostMatrix[2] = forwardZ
            // It sinks into the ground as it is farther, and grows out of it as the train comes.
            flowPostMatrix[5] = max((post.top - post.foot) * post.strength, 0.001f)
            flowPostMatrix[8] = -forwardZ
            flowPostMatrix[10] = forwardX
            flowPostMatrix[12] = post.x.toFloat()
            flowPostMatrix[13] = post.y.toFloat() + post.foot
            flowPostMatrix[14] = post.z.toFloat()
            flowPostMatrix[15] = 1f
            tm.setTransform(tm.getInstance(flowPosts[index]), flowPostMatrix)
        }
        for (index in shown until flowPostsShown) tm.setTransform(tm.getInstance(flowPosts[index]), HIDDEN_MATRIX)
        flowPostsShown = shown
    }

    // Decision 2335: the streets' traffic.

    val hasStreetVehicles: Boolean get() = streetTraffic.hasMeshes

    fun loadStreetVehicles(meshes: StreetVehicleMeshes?) {
        if (meshes == null) Log.w(TAG, "Street vehicles could not be read; the streets stay empty")
        streetTraffic.load(meshes)
    }

    fun setTrafficDensity(density: Map3DTrafficDensity) {
        if (streetTraffic.density == density) return
        streetTraffic.density = density
        // A paused game with nothing moving draws it at once too.
        framePacer.noteMotion(System.nanoTime())
    }

    fun driveStreets(streets: Map3DStreetLifeEngine.Streets?) {
        if (destroyed) return
        streetTraffic.drive(streets)
        framePacer.noteMotion(System.nanoTime())
        if (streets != null) {
            Log.i(TAG, "Street traffic: ${streets.lanes.size} stretches of road, ${streets.vehicleCount} vehicles, ${streets.region} ${streets.density}")
        }
    }

    private fun makeStreetVehicle(model: VehicleModel): Int {
        val entity = EntityManager.get().create()
        RenderableManager.Builder(1)
            .boundingBox(model.mesh.bounds)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, model.mesh.vertexBuffer, model.mesh.indexBuffer)
            .material(0, matCity)
            .castShadows(model.castsShadow)
            .receiveShadows(true)
            .culling(true)
            .build(engine, entity)
        engine.transformManager.create(entity, 0, HIDDEN_MATRIX)
        scene.addEntity(entity)
        return entity
    }

    /** The vehicles of this frame, [elapsed] seconds after the last, round where the camera looks. */
    private fun moveStreetTraffic(frame: WorldFrame?, elapsed: Float) {
        val guard = runtimeGuard?.state?.value
        val thermal = guard?.thermalLevel ?: ThermalLevel.NONE
        val quality = if (lowPowerMode) Map3DQuality.SAVING else Map3DQuality.AUTOMATIC
        streetTraffic.step(
            frame, elapsed, still = AndroidMotionPolicy.isReduced, targetX.toFloat(), targetZ.toFloat(), distance.toFloat(),
            Map3DMotionBudget(
                tier = quality.tier(streetTier),
                step = StreetTraffic3D.loadStep(guard?.memoryDegraded == true, thermal, Map3DFrameRates.isSavingPower(powerSaveMode, thermal)),
                trainTriangles = trainTriangles,
                simulationSpeed = Speed.entries.firstOrNull { it.tenthsPerTick == frame?.tenthsPerTick }?.let(GameSpeed::fromSessionSpeed) ?: GameSpeed.X1,
            ),
        )
    }

    /** Decision 1973: not while the phone is hot, short of memory or saving power, nor on the low power tier. */
    fun mayFlySleigh(): Boolean {
        val guard = runtimeGuard?.state?.value
        return !destroyed && !lowPowerMode && guard?.memoryDegraded != true &&
            !Map3DFrameRates.isSavingPower(powerSaveMode, guard?.thermalLevel ?: ThermalLevel.NONE)
    }

    fun loadSleigh(packed: PackedMesh3D?) {
        if (destroyed || packed == null || sleighEntity != 0) return
        val mesh = uploadPackedMesh(packed).also(loadedMeshes::add)
        val entity = EntityManager.get().create()
        RenderableManager.Builder(1)
            .boundingBox(mesh.bounds)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer)
            .material(0, matCity)
            .castShadows(false)
            .receiveShadows(false)
            .culling(true)
            .build(engine, entity)
        engine.transformManager.create(entity, 0, HIDDEN_MATRIX)
        sleighEntity = entity
    }

    /** Decision 2032: the game's own speed; before the world's first frame it stands still. */
    private val sleighTenthsPerTick: Int get() = latestFrame?.tenthsPerTick ?: Speed.PAUSED.tenthsPerTick

    /** Decision 2032: whether [moment]'s pass waits for the paused game to run, so is worth asking after soon. */
    fun isSleighHeldBack(epochMillis: Long, moment: ChristmasSleighEngine.Moment): Boolean =
        !destroyed && sleighFlight.isHeldBack(epochMillis, moment, sleighTenthsPerTick)

    /**
     * Begins the pass of [moment], as it is at [epochMillis], from as far into it
     * as it is, round the place now looked at. Decision 2032: not while the game
     * is paused, and a sleigh on its way is left to its own clock.
     */
    fun flySleigh(epochMillis: Long, moment: ChristmasSleighEngine.Moment, region: WorldRegionInfo?) {
        if (destroyed || sleighEntity == 0 || region == null) return
        if (!sleighFlight.mayBegin(epochMillis, moment, sleighTenthsPerTick)) return
        val land = ground
        sleighTrack = ChristmasSleighEngine.track(
            moment, targetX, targetZ, region.anchorLatitudeE7 / 1e7, region.anchorLongitudeE7 / 1e7, targetY,
        ) { x, z -> land?.heightAt(x, z) ?: Double.NaN } ?: return
        sleighFlight.begin(epochMillis, moment, sleighTenthsPerTick)
        sleighRegion = region
        scene.addEntity(sleighEntity)
    }

    /** Another map has other ground: a sleigh over the last one is gone, and the next pass is this one's. */
    fun keepSleighOver(region: WorldRegionInfo?) {
        if (sleighTrack == null || region == sleighRegion) return
        endSleigh()
    }

    private fun endSleigh() {
        sleighTrack = null
        sleighFlight.end()
        if (!destroyed) scene.remove(sleighEntity)
    }

    private fun moveSleigh(frameTimeNanos: Long) {
        val track = sleighTrack ?: return
        val pose = sleighFlight.step(
            track, frameTimeNanos, sleighTenthsPerTick,
            festiveDecorationsEnabled = festiveDecorations, reduceMotion = AndroidMotionPolicy.isReduced,
        )
        if (pose == null) return endSleigh()
        pose.matrix(sleighMatrix)
        engine.transformManager.setTransform(engine.transformManager.getInstance(sleighEntity), sleighMatrix)
    }

    private fun setupSurface() {
        uiHelper.renderCallback = object : UiHelper.RendererCallback {
            override fun onNativeWindowChanged(surface: Surface) {
                if (destroyed) return
                swapChain?.let {
                    engine.destroySwapChain(it)
                    engine.flushAndWait()
                }
                swapChain = engine.createSwapChain(surface, uiHelper.swapChainFlags)
                framePacer.noteMotion(System.nanoTime())
                attachedDisplayId = Display.INVALID_DISPLAY
                syncDisplayIfChanged()
                val w = max(1, surfaceView.width)
                val h = max(1, surfaceView.height)
                if (w > 1 && h > 1) updateViewportAndProjection(w, h)
                Log.i(TAG, "onNativeWindowChanged: view=${surfaceView.width}x${surfaceView.height}")
            }

            override fun onDetachedFromSurface() {
                if (destroyed) return
                displayHelper.detach()
                attachedDisplayId = Display.INVALID_DISPLAY
                swapChain?.let {
                    engine.destroySwapChain(it)
                    engine.flushAndWait()
                }
                swapChain = null
            }

            override fun onResized(width: Int, height: Int) {
                if (destroyed) return
                updateViewportAndProjection(width, height)
                syncDisplayIfChanged()
            }
        }
        uiHelper.attachTo(surfaceView)
    }

    /** Decision 2027: the player's switch. Off, the sleigh and the fireworks go now, not at the next look. */
    fun setFestiveDecorations(on: Boolean) {
        if (destroyed) return
        festiveDecorations = on
        if (on) return
        if (sleighTrack != null) endSleigh()
        fireworks.hush()
        hideFireworks()
    }

    /** Decision 2027: sets the fireworks of the map [region] on the land last uploaded; none before there is any. */
    fun placeFireworks(region: CameraMapRegion, frame: SceneGeoFrame?) {
        if (destroyed) return
        val land = ground
        fireworks.place(
            if (land == null) emptyList() else Map3DNewYearFireworks.stages(region, frame, UNMAPPED_GROUND, land::heightAt),
            land?.let { it::heightAt },
        )
    }

    /** Decision 2027: this frame's sparks as [eye] sees them, under the same limits as the sleigh ([mayFlySleigh]). */
    private fun showFireworks(frame: WorldFrame?, eye: SpeedSense3D.Eye, frameTimeNanos: Long) {
        if (destroyed) return
        val batch = fireworks.step(
            festiveDecorationsEnabled = festiveDecorations,
            reduceMotion = AndroidMotionPolicy.isReduced,
            clayOverview = clayMode != 0f,
            mayDraw = mayFlySleigh(),
            epochMillis = System.currentTimeMillis(),
            clockSec = FireworkBoom.clockSeconds(),
            lights = frame?.lighting3d?.getOrNull(3) ?: 0f,
            gameSeconds = frame?.seconds,
            camera = eye,
            tier = rideQuality.tier,
        ) ?: return hideFireworks()
        val mesh = fireworkMesh ?: makeFireworks(batch)
        mesh.bounds.enclose(batch)
        mesh.vertexBuffer.setBufferAt(engine, 0, batch.vertices)
        val rm = engine.renderableManager
        val instance = rm.getInstance(fireworkEntity)
        rm.setGeometryAt(
            instance, 0, RenderableManager.PrimitiveType.TRIANGLES, mesh.vertexBuffer, mesh.indexBuffer, 0, batch.indexCount,
        )
        rm.setAxisAlignedBoundingBox(instance, mesh.bounds)
        if (fireworkTriangles == 0) scene.addEntity(fireworkEntity)
        fireworkTriangles = batch.indexCount / 3
        // The sky moves though the camera rests; a panel, heat and power saving still hold the rate down.
        framePacer.noteMotion(frameTimeNanos)
    }

    /** Made once, with room for the most sparks; its buffers go with [loadedMeshes]. */
    private fun makeFireworks(first: NewYearFireworkScene3DBatch): GpuMesh {
        val vb = buildVertexBuffer(NewYearFireworkScene3DBatch.MOST_VERTICES)
        val ib = IndexBuffer.Builder()
            .indexCount(NewYearFireworkScene3DBatch.MOST_INDICES)
            .bufferType(IndexBuffer.Builder.IndexType.UINT)
            .build(engine)
        ib.setBuffer(engine, first.indices)
        // Its own box, written anew each frame; never an empty one, which Filament will not build with.
        val mesh = GpuMesh(vb, ib, Box().apply { enclose(first) }, NewYearFireworkScene3DBatch.MOST_INDICES / 3).also(loadedMeshes::add)
        fireworkMesh = mesh
        fireworkEntity = EntityManager.get().create()
        RenderableManager.Builder(1)
            .boundingBox(mesh.bounds)
            .geometry(0, RenderableManager.PrimitiveType.TRIANGLES, vb, ib)
            .material(0, matCity)
            .castShadows(false)
            .receiveShadows(false)
            .culling(true)
            .build(engine, fireworkEntity)
        return mesh
    }

    private fun hideFireworks() {
        if (fireworkTriangles == 0) return
        fireworkTriangles = 0
        scene.remove(fireworkEntity)
    }

    private fun setupInputGestures() {
        val ctx = surfaceView.context
        val grabIcon = PointerIcon.getSystemIcon(ctx, PointerIcon.TYPE_GRAB)
        val grabbingIcon = PointerIcon.getSystemIcon(ctx, PointerIcon.TYPE_GRABBING)
        val stylusIcon = PointerIcon.getSystemIcon(ctx, PointerIcon.TYPE_CROSSHAIR)
        val defaultIcon = PointerIcon.getSystemIcon(ctx, PointerIcon.TYPE_ARROW)

        surfaceView.setOnGenericMotionListener { _, ev ->
            when (ev.actionMasked) {
                MotionEvent.ACTION_SCROLL -> {
                    framePacer.noteTouch(System.nanoTime())
                    val vScroll = ev.getAxisValue(MotionEvent.AXIS_VSCROLL)
                    val hScroll = ev.getAxisValue(MotionEvent.AXIS_HSCROLL)
                    if (abs(vScroll) > 1e-4f) {
                        if ((ev.metaState and KeyEvent.META_SHIFT_ON) != 0) {
                            panByPixels(-vScroll * 42f, 0f)
                        } else {
                            zoomByFactor(exp(-vScroll.toDouble() * 0.14))
                        }
                    }
                    if (abs(hScroll) > 1e-4f) {
                        panByPixels(-hScroll * 42f, 0f)
                    }
                    true
                }
                MotionEvent.ACTION_HOVER_ENTER, MotionEvent.ACTION_HOVER_MOVE -> {
                    val toolType = ev.getToolType(0)
                    if (toolType == MotionEvent.TOOL_TYPE_STYLUS || toolType == MotionEvent.TOOL_TYPE_ERASER) {
                        // Read stylus hover distance without hard-gating core actions on exact hardware range.
                        ev.getAxisValue(MotionEvent.AXIS_DISTANCE)
                        surfaceView.pointerIcon = stylusIcon
                    } else if (toolType == MotionEvent.TOOL_TYPE_MOUSE) {
                        surfaceView.pointerIcon = grabIcon
                    }
                    true
                }
                MotionEvent.ACTION_HOVER_EXIT -> {
                    surfaceView.pointerIcon = defaultIcon
                    true
                }
                else -> false
            }
        }

        surfaceView.setOnTouchListener { _, ev ->
            framePacer.noteTouch(System.nanoTime())
            val canceledFlag = (ev.flags and MotionEvent.FLAG_CANCELED) != 0
            val density = surfaceView.resources.displayMetrics.density.coerceAtLeast(1f)
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    stopNorthTurn()
                    pointerCount = 1
                    prevX0 = ev.x
                    prevY0 = ev.y
                    tapDownX = ev.x
                    tapDownY = ev.y
                    tapDownUptimeMs = SystemClock.uptimeMillis()
                    tapDragExceeded = false
                    if (ev.getToolType(0) == MotionEvent.TOOL_TYPE_MOUSE) {
                        surfaceView.pointerIcon = grabbingIcon
                    }
                }
                MotionEvent.ACTION_POINTER_DOWN -> {
                    pointerCount = ev.pointerCount
                    tapDragExceeded = true
                    if (pointerCount >= 2) {
                        prevMidX = 0.5f * (ev.getX(0) + ev.getX(1))
                        prevMidY = 0.5f * (ev.getY(0) + ev.getY(1))
                        prevPinchDist = dist(ev.getX(0), ev.getY(0), ev.getX(1), ev.getY(1))
                    }
                    beginTiltDrag(ev, density)
                }
                MotionEvent.ACTION_MOVE -> {
                    if (!tapDragExceeded && dist(ev.x, ev.y, tapDownX, tapDownY) > 12f * density) {
                        tapDragExceeded = true
                    }
                    if (Build.VERSION.SDK_INT >= 34 && ev.classification == MotionEvent.CLASSIFICATION_PINCH) {
                        val pinchScale = ev.getAxisValue(MotionEvent.AXIS_GESTURE_PINCH_SCALE_FACTOR)
                        if (pinchScale > 0.01f) {
                            zoomByFactor(1.0 / pinchScale.toDouble())
                        }
                    } else if (ev.pointerCount == 1 && pointerCount == 1) {
                        val dx = ev.x - prevX0
                        val dy = ev.y - prevY0
                        prevX0 = ev.x
                        prevY0 = ev.y
                        val isPanDrag =
                            (ev.buttonState and (MotionEvent.BUTTON_SECONDARY or MotionEvent.BUTTON_TERTIARY or MotionEvent.BUTTON_STYLUS_PRIMARY)) != 0 ||
                                (ev.metaState and (KeyEvent.META_SHIFT_ON or KeyEvent.META_ALT_ON or KeyEvent.META_CTRL_ON)) != 0
                        if (isPanDrag) {
                            panByPixels(dx, dy)
                        } else if (railLevelEye == null) {
                            val reach = lensReach().coerceAtMost(1.0)
                            yawDeg = (yawDeg + dx * 0.28 * reach) % 360.0
                            refreshPitch()
                            if (photoOn) {
                                photoPitchDeg = PhotoCamera3D.heldPitch(pitchDeg + dy * 0.24 * reach)
                            } else {
                                tilt = tilt.orbitedFrom(pitchDeg, dy * 0.24, distance)
                            }
                            refreshPitch()
                        }
                    } else if (ev.pointerCount >= 2) {
                        val midX = 0.5f * (ev.getX(0) + ev.getX(1))
                        val midY = 0.5f * (ev.getY(0) + ev.getY(1))
                        val pinch = dist(ev.getX(0), ev.getY(0), ev.getX(1), ev.getY(1))
                        if (!leansWithTwoFingers(ev, density) && pointerCount >= 2) {
                            if (prevPinchDist > 10f && pinch > 10f) {
                                val factor = prevPinchDist / pinch
                                zoomByFactor(factor.toDouble())
                            }
                            panByPixels(midX - prevMidX, midY - prevMidY)
                        }
                        prevMidX = midX
                        prevMidY = midY
                        prevPinchDist = pinch
                        pointerCount = ev.pointerCount
                    }
                }
                MotionEvent.ACTION_UP -> {
                    pointerCount = 0
                    tiltDrag = null
                    val elapsed = SystemClock.uptimeMillis() - tapDownUptimeMs
                    if (canceledFlag) {
                        Log.d(TAG, "Palm-rejected / canceled touch stroke")
                    } else if (!tapDragExceeded && elapsed <= 320L) {
                        surfaceView.performClick()
                        if (!onPhotoTap() && stationsSnapshot.isNotEmpty()) {
                            val shiftX = if (appliedShiftX.isFinite()) appliedShiftX else 0f
                            val shiftY = if (appliedShiftY.isFinite()) appliedShiftY else 0f
                            val cameraState = seenOrbit().copy(shiftX = shiftX, shiftY = shiftY)
                            pickNearestStationScreen(
                                stations = stationsSnapshot,
                                tapX = ev.x,
                                tapY = ev.y,
                                camera = cameraState,
                                maxTapRadiusPx = 44f * density,
                            )?.let { hitIdx ->
                                onStationTap(hitIdx)
                            }
                        }
                    }
                    if (ev.getToolType(0) == MotionEvent.TOOL_TYPE_MOUSE) {
                        surfaceView.pointerIcon = grabIcon
                    }
                }
                MotionEvent.ACTION_CANCEL -> {
                    pointerCount = 0
                    tiltDrag = null
                    tapDragExceeded = true
                    if (canceledFlag) {
                        Log.d(TAG, "Palm-rejected / canceled touch stroke")
                    }
                    if (ev.getToolType(0) == MotionEvent.TOOL_TYPE_MOUSE) {
                        surfaceView.pointerIcon = grabIcon
                    }
                }
                MotionEvent.ACTION_POINTER_UP -> {
                    tiltDrag = null
                    if (canceledFlag) {
                        pointerCount = 0
                    } else {
                        pointerCount = max(0, ev.pointerCount - 1)
                        if (pointerCount == 1) {
                            val remaining = if (ev.actionIndex == 0) 1 else 0
                            prevX0 = ev.getX(remaining)
                            prevY0 = ev.getY(remaining)
                        }
                    }
                }
            }
            true
        }
    }

    fun resume() {
        if (destroyed || running) return
        running = true
        startMeasuring()
        framePacer.noteMotion(fpsWindowStartNanos)
        samplePowerAndRefresh()
        choreographer.postFrameCallback(frameCallback)
    }

    fun pause() {
        running = false
        silenceRide()
        fireworks.hush()
        speedLines?.clear()
        choreographer.removeFrameCallback(frameCallback)
    }

    /** Decision 1883: what may change while the map is open and has no callback here; read twice a second. */
    private fun samplePowerAndRefresh() {
        powerSaveMode = powerManager?.isPowerSaveMode == true
        surfaceView.display?.let { displayRefreshHz = it.refreshRate }
    }

    /**
     * Decision 1883: whether this display refresh is drawn ([Map3DFramePacer]).
     * An open panel moves the picture aside ([setFramingShift]), and a dialog
     * takes the window's focus: either way the map is partly covered.
     */
    private fun isFrameDue(frameTimeNanos: Long): Boolean {
        val shiftX = targetShiftX
        val shiftY = targetShiftY
        if (pointerCount > 0) framePacer.noteTouch(frameTimeNanos)
        if (shiftX != currentShiftX || shiftY != currentShiftY) framePacer.noteMotion(frameTimeNanos)
        refreshPitch()
        framePacer.observeCamera(frameTimeNanos, targetX, targetY, targetZ, yawDeg, pitchDeg, distance)
        val isDue = framePacer.isFrameDue(
            frameTimeNanos = frameTimeNanos,
            refreshHz = displayRefreshHz,
            following = currentPreset == CameraPreset3D.LIVE_TRAIN && trackedTrainId != null,
            gamePaused = latestFrame?.tenthsPerTick == 0,
            covered = shiftX != 0f || shiftY != 0f || !surfaceView.hasWindowFocus(),
            savingPower = Map3DFrameRates.isSavingPower(
                powerSaveMode,
                runtimeGuard?.state?.value?.thermalLevel ?: ThermalLevel.NONE,
            ),
            lowPowerTier = lowPowerMode,
        )
        rideWindow.aimed(framePacer.targetFps)
        return isDue
    }

    private fun renderFrame(frameTimeNanos: Long) {
        val sc = swapChain ?: return
        if (!uiHelper.isReadyToRender) return

        // Ensure viewport/projection track instant foldable/multi-window size changes even before a callback arrives.
        val viewW = surfaceView.width
        val viewH = surfaceView.height
        if (viewW > 0 && viewH > 0 && (viewW != viewportWidth || viewH != viewportHeight)) {
            updateViewportAndProjection(viewW, viewH)
        }
        syncDisplayIfChanged()

        while (true) {
            val retired = retiredIndirectLights.peekFirst() ?: break
            if (retired.first > renderedFrames) break
            engine.destroyIndirectLight(retiredIndirectLights.removeFirst().second)
        }

        val cpuStart = System.nanoTime()
        updateTrainsAndCamera(frameTimeNanos)
        updateRideMotion()
        publishCameraOrbit(frameTimeNanos)
        applyDayNightLighting(latestFrame, frameTimeNanos)

        val drew = renderer.beginFrame(sc, frameTimeNanos)
        if (drew) {
            renderer.render(view)
            renderer.endFrame()
            renderedFrames++
            if (probeTracker.onFrameRendered(SystemClock.elapsedRealtime())) {
                onGraphicsProbeChange(null)
                Log.i(TAG, "$backendLabel 3D startup probe confirmed stable; cleared probe marker")
            }
        }
        val cpuMs = (System.nanoTime() - cpuStart) / 1_000_000f
        lastRenderDurationMs = if (lastRenderDurationMs == 0f) cpuMs else lastRenderDurationMs * 0.85f + cpuMs * 0.15f

        if (drew) frameCounter++
        val elapsed = System.nanoTime() - fpsWindowStartNanos
        if (elapsed >= 500_000_000L) {
            samplePowerAndRefresh()
            val fps = ((frameCounter * 1_000_000_000L) / elapsed).toInt()
            val totalTris = corridorTriangles + roadTriangles() + (if (isBoreShown) boreMesh?.triangles ?: 0 else 0) + trainTriangles + (if (taipeiDecorVisible) landmarkTriangles else 0) +
                regionalLandmarkTriangles + skylineTriangles + fireworkTriangles + streetTraffic.triangles +
                (if (screenDoors.isShown) screenDoors.parts.sumOf { it.mesh.triangles } else 0) + boardHand.triangles
            val memSample = runtimeGuard?.sampleMemoryIfDue(appContext, SystemClock.elapsedRealtime())
            val guardSnap = runtimeGuard?.state?.value
            rideQuality.record(
                load = rideWindow.load(frameCounter, elapsed, gpuFrameNanos(), hasLand),
                thermal = guardSnap?.thermalLevel ?: ThermalLevel.NONE,
                powerSave = powerSaveMode,
                nowMillis = System.currentTimeMillis(),
            )
            applyLook()
            showFarLandmarks()
            showNearScreenDoors()
            val effectiveTier = guardSnap?.effectiveTier ?: hostTier
            val stats = Stats3D(
                backend = backendLabel,
                fps = fps,
                frameMs = lastRenderDurationMs,
                triangles = totalTris,
                pssMb = memSample?.pssMb ?: -1,
                nativeHeapMb = memSample?.nativeHeapMb ?: -1,
                availMb = memSample?.availMb ?: guardSnap?.availableMemoryMb ?: -1,
                lowMemory = memSample?.lowMemory ?: guardSnap?.systemLowMemory ?: false,
                thermalStatus = guardSnap?.thermalLevel?.code ?: RuntimeMemoryThermalGuard.THERMAL_STATUS_NONE,
                trimCount = guardSnap?.trimCount ?: 0,
                effectiveTier = effectiveTier,
            )
            onStats(stats)
            if (fpsWindowStartNanos > 0L) {
                Log.i(
                    TAG,
                    "stats: $backendLabel fps=$fps/${framePacer.targetFps} tier=$effectiveTier ride=${rideQuality.tier} lowPower=$lowPowerMode " +
                        "cpu=${"%.2f".format(lastRenderDurationMs)}ms vp=${viewportWidth}x${viewportHeight} " +
                        "tris=$totalTris pss=${stats.pssMb}MB nat=${stats.nativeHeapMb}MB avail=${stats.availMb}MB " +
                        "thermal=${stats.thermalStatus} trim=${stats.trimCount} drew=$drew",
                )
            }
            startMeasuring()
        }
    }

    private fun updateTrainsAndCamera(frameTimeNanos: Long) {
        val tm = engine.transformManager
        val frame = latestFrame

        // 1. Update live GameCore trains on real tracks/viaducts
        val trainRows = frame?.train3dCount ?: 0
        val following = currentPreset == CameraPreset3D.LIVE_TRAIN
        if (following && trackedTrainId == null && frame != null && trainRows > 0) {
            // "Follow" with no train asked for: pick one, and name it by its number.
            val picked = trainIdAt(frame.trains3d, pickPreferredLiveTrain(frame))
            trackedTrainId = picked
            onResolvedTrackedTrain(picked)
        }
        // Decision 1419: the followed train's row in this frame, or -1 while it is
        // off the track. Never row 0 or any other train's in its stead.
        val followedId = if (following) trackedTrainId else null
        val followedRow = if (frame != null && followedId != null) {
            trainIndexOf(frame.trains3d, trainRows, followedId)
        } else {
            -1
        }
        // Decision 1421: at most MAX_DRAWN_TRAINS trains a frame. With more on the
        // track, the followed train first, then those nearest where the camera looks.
        // Decision 1883: and none beyond where the camera could show one, but the followed.
        val drawn = if (frame != null) {
            val range = trainDrawRangeMetres(distance, pitchDeg)
            trainBudget.select(frame.trains3d, trainRows, followedRow, targetX.toFloat(), targetZ.toFloat(), range)
        } else {
            0
        }
        liveNeeded.fill(0)
        var poseTrains = 0
        if (frame != null) {
            val followedState = followedTrain
            val liveryOverrides = trainLiveryOverrides
            for (place in 0 until drawn) {
                val row = trainBudget.rowAt(place)
                val id = trainIdAt(frame.trains3d, row)
                // Decision 1719: by the train's line and length, never its number.
                val cars = frame.trains3d[row * GameCoreNative.TRAIN_3D_STRIDE + 6]
                // Decision 2464: the train its line wears first, once that is here.
                val worn = trainVariants.wornKindOf(id, followedState)
                val kind = if (worn >= 0 && trainModelMeshes[worn] != null) worn else trainVariants.variantOf(
                    id,
                    if (cars.isFinite()) cars.toInt() else 0,
                    followedState,
                    trainModelAvailable,
                    liveryOverrides,
                ).ordinal
                drawnKinds[place] = kind
                drawnTrainIds[place] = id
                drawnCars[place] = DynamicConsistSizing.desiredCars(frame.carPoses?.posesFor(id)?.size ?: 0, cars)
                liveNeeded[kind] += 1
                if (id in 0L..Int.MAX_VALUE.toLong() && poseTrains < carPoseTrainScratch.size) {
                    carPoseTrainScratch[poseTrains++] = id.toInt()
                }
            }
        }
        carPoseTrainRequest.update(carPoseTrainScratch, poseTrains)?.let(onCarPoseTrains)
        resizeLivePools(drawn)
        liveUsed.fill(0)
        if (frame != null) {
            for (place in 0 until drawn) {
                val row = trainBudget.rowAt(place)
                val base = row * GameCoreNative.TRAIN_3D_STRIDE
                val tx = frame.trains3d[base + 1]
                val ty = frame.trains3d[base + 2]
                val tz = frame.trains3d[base + 3]
                // The camera goes with the followed train whether or not its model is made yet.
                if (row == followedRow) {
                    targetX = tx.toDouble()
                    targetY = ty.toDouble()
                    targetZ = tz.toDouble()
                    maybeRequestCorridor(tx, tz)
                }
                val kind = drawnKinds[place]
                val pool = livePools[kind]
                // No model for it this frame (the next frames make more, the nearest
                // trains first; or its meshes did not load): the train is not drawn.
                if (liveUsed[kind] >= pool.size) continue
                val consist = pool[liveUsed[kind]]
                liveUsed[kind] += 1
                // Decision 1712: each car where GameCore stands it, else straight from the head.
                val poses = frame.carPoses?.posesFor(trainIdAt(frame.trains3d, row))
                consist.trainId = trainIdAt(frame.trains3d, row)
                consist.headX = tx
                consist.headZ = tz
                consist.isPlaced = true
                consist.length = DynamicConsistSizing.consistReachLengthMetres(
                    drawnCars = consist.entities.size,
                    frameCars = frame.trains3d[base + 6],
                    fallbackPitch = consist.carPitch,
                    framePitch = frame.trains3d[base + 7],
                )
                if (!poses.isNullOrEmpty()) {
                    // Decision 2403: seen in the bore that is drawn.
                    val isInBore = isBoreShown && boreStandsAt?.let { hypot(tx - it.x, tz - it.z) < Tunnels3D.REACH } == true
                    placeConsistFromPoses(tm, consist, poses, isInBore)
                } else {
                    val yaw = frame.trains3d[base + 4]
                    val pitch = DynamicConsistSizing.safeStraightCarPitch(frame.trains3d[base + 7], consist.carPitch)
                    placeConsist(tm, consist, tx, ty, tz, yaw, pitch)
                }
            }
        }
        // Only the models that drew a train last frame and draw none now are put away.
        for (kind in livePools.indices) {
            val pool = livePools[kind]
            for (i in liveUsed[kind] until pool.size) {
                val idle = pool[i]
                if (!idle.isPlaced) continue
                for (e in idle.entities) {
                    tm.setTransform(tm.getInstance(e), HIDDEN_MATRIX)
                }
                idle.isPlaced = false
                idle.trainId = -1L
            }
            livePlaced[kind] = liveUsed[kind]
        }

        // Decision 2491: render ambient unbought real trains (zero-overhead no-op when absent).
        updateUnboughtTrains(tm)

        if (followedId != null && followedRow < 0) {
            // Its row is not in the frame: GameCore's own answer for that number, if any.
            followedTrain?.takeIf { it.trainId == followedId }?.let { state ->
                targetX = state.sceneX
                targetY = state.sceneY
                targetZ = state.sceneZ
                maybeRequestCorridor(state.sceneX.toFloat(), state.sceneZ.toFloat())
            }
        } else if (following && followedId == null && trainRows == 0) {
            // Decision 2491: follow the selected unbought real train when no player train is active.
            latestIdleFollowConsist?.let { ambient ->
                if (ambient.centerX.isFinite() && ambient.centerY.isFinite() && ambient.centerZ.isFinite()) {
                    val landY = ground?.heightAt(ambient.centerX.toDouble(), ambient.centerZ.toDouble())
                    val resolvedY = if (landY != null && landY.isFinite()) {
                        landY + Map3DRealTrainsEngine.RAIL_LIFT.toDouble()
                    } else {
                        ambient.centerY.toDouble()
                    }
                    targetX = ambient.centerX.toDouble()
                    targetY = resolvedY
                    targetZ = ambient.centerZ.toDouble()
                    maybeRequestCorridor(ambient.centerX, ambient.centerZ)
                }
            }
        }

        // 2. Smooth showcase studio trains gliding on Taipei Main Station elevated viaduct
        //    (z = -58 +/- 2.2 m, y = 16.2 m) right beside Taipei Main Station & Shin Kong Tower
        val elapsedSec = ((frameTimeNanos - startWallNanos) / 1_000_000_000.0).toFloat()
        if (taipeiDecorVisible && showcaseConsists.size >= 1) {
            // Westbound TRA EMU3000 (6 cars) gliding past Taipei Main Station
            val xEmu = 320f - ((elapsedSec * 22f) % 1400f)
            placeConsist(tm, showcaseConsists[0], xEmu, 16.2f, -60.2f, PI.toFloat(), 20.6f)
        }
        if (taipeiDecorVisible && showcaseConsists.size >= 2) {
            // Eastbound Taoyuan Airport MRT 2000 Express (4 cars)
            val xMrt = -60f + ((elapsedSec * 26f) % 1400f)
            placeConsist(tm, showcaseConsists[1], xMrt, 16.2f, -55.8f, 0f, 20.5f)
        }

        moveSleigh(frameTimeNanos)

        // 3. Position orbital camera + smoothly interpolate safe framing shift
        refreshPitch()
        val yawRad = Math.toRadians(yawDeg)
        val pitchRad = Math.toRadians(pitchDeg)
        val horiz = distance * cos(pitchRad)
        val eyeX = targetX - horiz * sin(yawRad)
        val eyeY = targetY + distance * sin(pitchRad)
        val eyeZ = targetZ + horiz * cos(yawRad)
        val sinceLast = if (lastCameraFrameNanos == 0L) 0.016f else (frameTimeNanos - lastCameraFrameNanos) / 1_000_000_000f
        val camDt = sinceLast.coerceIn(0.001f, 0.1f)
        lastCameraFrameNanos = frameTimeNanos
        moveStreetTraffic(frame, sinceLast)
        followSpeed(frame, followedId, followedRow, sinceLast)
        // Decision 2325: the photo mode's lens over whichever the camera has.
        photoLens?.let { lensDegrees = PhotoMode.lensDegrees(it).toFloat() }
        drawnLens = lensDegrees
        val open = SpeedSense3D.Eye(eyeX, eyeY, eyeZ, targetX, targetY, targetZ)
        val guarded = if (followedId != null && ride.trainId == followedId) {
            tunnelGuard.step(
                followedId, ride, ((followedTrain?.takeIf { it.trainId == followedId }?.speedKmh ?: 0.0) / 3.6).toFloat(), ground?.heightAt(ride.x, ride.z) ?: Double.NaN, open,
                distance, yawDeg, pitchDeg, sinceLast, isGuarded = railLevelEye == null && !photoOn,
            )
        } else {
            tunnelGuard.reset()
            open
        }
        showCutGrounds()
        showBore()
        // Decision 1970: moved only as it is drawn, so nothing adds up from frame to frame.
        val seen = SpeedSense3D.sensed(railLevelEye ?: guarded, speedSense.motion, ride.yaw)
        eyeSeen = seen
        camera.lookAt(seen.x, seen.y, seen.z, seen.targetX, seen.targetY, seen.targetZ, seen.upX, seen.upY, seen.upZ)
        showFireworks(frame, seen, frameTimeNanos)
        showTrainBoards(seen, followedId, boardLights, elapsedSec.toDouble())
        applyLens()

        val alpha = 1f - exp(-camDt * 10f)
        val tx = targetShiftX
        val ty = targetShiftY
        currentShiftX = if (abs(tx - currentShiftX) < 0.0005f) tx else currentShiftX + (tx - currentShiftX) * alpha
        currentShiftY = if (abs(ty - currentShiftY) < 0.0005f) ty else currentShiftY + (ty - currentShiftY) * alpha
        if (currentShiftX != appliedShiftX || currentShiftY != appliedShiftY) {
            appliedShiftX = currentShiftX
            appliedShiftY = currentShiftY
            camera.setShift(currentShiftX.toDouble(), currentShiftY.toDouble())
        }
        showSpeed(frame)
    }

    private fun applyDayNightLighting(frame: WorldFrame?, frameTimeNanos: Long) {
        val dt = if (lastLightingFrameNanos == 0L) 0.016f
        else ((frameTimeNanos - lastLightingFrameNanos) / 1_000_000_000f).coerceIn(0f, 0.1f)
        lastLightingFrameNanos = frameTimeNanos

        val speed = frame?.tenthsPerTick ?: 10
        val timeScale = when {
            speed <= 0 -> 0f
            speed <= 10 -> 1.0f
            speed <= 60 -> 1.5f
            else -> 2.2f
        }
        shaderTimeSec = (shaderTimeSec + dt * timeScale) % 3600f

        // Decision 2325: the game's own numbers, or those the photo mode lends for this frame alone.
        val lent = frame?.lighting3d?.let { PhotoLighting3D.lent(it, photoLight, photoExposure) }
        if (lent == null || lent.size < GameCoreNative.LIGHTING_3D_FLOATS) {
            matCity.setParameter("time", shaderTimeSec)
            matRoad.setParameter("time", shaderTimeSec)
            matTrain.setParameter("time", shaderTimeSec)
            applyHorizonAndClay(matCity)
            applyHorizonAndClay(matRoad)
            applyHorizonAndClay(matTrain)
            showSkyline()
            return
        }
        // Decision 2331: the night under the day's rain or snow; by day the very same numbers.
        nightStreets.step(frame.rains, frame.seconds, isPaused = speed <= 0, elapsed = dt)
        val l = nightStreets.weathered(lent)

        // Decision 1883: the light, the sky and the shader share one direction, turned in steps.
        val sunTurned = sunHold.update(l[0], l[1], l[2], targetX, targetZ)
        val sunDirX = sunHold.x
        val sunDirY = sunHold.y
        val sunDirZ = sunHold.z
        val lights = l[3]
        boardLights = lights
        val sunLightR = l[4]
        val sunLightG = l[5]
        val sunLightB = l[6]
        val skyLightR = l[8]
        val skyLightG = l[9]
        val skyLightB = l[10]
        val hour = l[11]
        val groundLightR = l[12]
        val groundLightG = l[13]
        val groundLightB = l[14]
        val skyHorizonR = l[16]
        val skyHorizonG = l[17]
        val skyHorizonB = l[18]
        val skyZenithR = l[20]
        val skyZenithG = l[21]
        val skyZenithB = l[22]
        val gradeR = l[24]
        val gradeG = l[25]
        val gradeB = l[26]
        val warmGlow = l[27]
        val sunTintR = l[28]
        val sunTintG = l[29]
        val sunTintB = l[30]
        val daylight = l[31]

        // Match Map3DShaders.metal nightDim curve: dusk dims scene ambient/sun so
        // warm glowing windows, amber streetlight pools & lit rails stand out cleanly.
        val nightFall = smoothstep(0.45f, 0.60f, lights)
        val nightSceneScale = 1.0f - 0.64f * nightFall

        // 1. Directional sunlight / moonlight
        val lm = engine.lightManager
        val li = lm.getInstance(sunEntity)
        if (sunTurned) lm.setDirection(li, -sunDirX, -sunDirY, -sunDirZ)
        val maxSun = max(0.001f, max(sunLightR, max(sunLightG, sunLightB)))
        lm.setColor(
            li,
            srgbToLinear(sunLightR / maxSun),
            srgbToLinear(sunLightG / maxSun),
            srgbToLinear(sunLightB / maxSun),
        )
        lm.setIntensity(li, maxSun * 168_000f * nightSceneScale)

        // 2. Hemisphere ambient IndirectLight (smooth intensity per frame; SH hue rebuilt on clock drift)
        val maxHemi = max(0.05f, max(skyLightR, max(skyLightG, skyLightB)))
        val ambientLux = maxHemi * 30_000f * nightSceneScale
        indirectLight.setIntensity(ambientLux)
        val hourDelta = if (lastIblHour.isNaN()) 24f else {
            val d = abs(hour - lastIblHour)
            min(d, 24f - d)
        }
        // Decision 2331: the ground throws the street lights' colour back up, snow the most of it.
        val nextAmbientKey = nightStreets.ambientKey(lights)
        // Decision 2512: the same hour of another day or place has another sun; it climbs at most 3° in those 0.2 hours.
        if (hourDelta >= 0.20f || abs(l[23] - lastIblSunHeight) > 3f || nextAmbientKey != ambientKey) {
            lastIblHour = hour
            lastIblSunHeight = l[23]
            ambientKey = nextAmbientKey
            val bounce = nightStreets.bounced(Map3DStreetLightEngine.Rgb(groundLightR, groundLightG, groundLightB), lights, warmGlow)
            val upLin = floatArrayOf(
                srgbToLinear(skyLightR / maxHemi),
                srgbToLinear(skyLightG / maxHemi),
                srgbToLinear(skyLightB / maxHemi),
            )
            val downLin = floatArrayOf(
                srgbToLinear(bounce.red / maxHemi),
                srgbToLinear(bounce.green / maxHemi),
                srgbToLinear(bounce.blue / maxHemi),
            )
            val nextIbl = buildHemisphereIbl(upLin, downLin, ambientLux, daylight)
            retiredIndirectLights.addLast((renderedFrames + 6L) to indirectLight)
            indirectLight = nextIbl
            scene.indirectLight = nextIbl
        }

        // 3. Skybox, clear color, and horizon fog tinted with 50% of Map3DNightGlow grade
        val fogGradeR = 1f + (gradeR - 1f) * 0.50f
        val fogGradeG = 1f + (gradeG - 1f) * 0.50f
        val fogGradeB = 1f + (gradeB - 1f) * 0.50f
        val horLinR = srgbToLinear((skyHorizonR * fogGradeR).coerceIn(0f, 1f))
        val horLinG = srgbToLinear((skyHorizonG * fogGradeG).coerceIn(0f, 1f))
        val horLinB = srgbToLinear((skyHorizonB * fogGradeB).coerceIn(0f, 1f))
        val zenLinR = srgbToLinear((skyZenithR * fogGradeR).coerceIn(0f, 1f))
        val zenLinG = srgbToLinear((skyZenithG * fogGradeG).coerceIn(0f, 1f))
        val zenLinB = srgbToLinear((skyZenithB * fogGradeB).coerceIn(0f, 1f))

        updateSky(
            zenith = SkyRgb((skyZenithR * fogGradeR).coerceIn(0f, 1f), (skyZenithG * fogGradeG).coerceIn(0f, 1f), (skyZenithB * fogGradeB).coerceIn(0f, 1f)),
            horizon = SkyRgb((skyHorizonR * fogGradeR).coerceIn(0f, 1f), (skyHorizonG * fogGradeG).coerceIn(0f, 1f), (skyHorizonB * fogGradeB).coerceIn(0f, 1f)),
            groundLight = SkyRgb(groundLightR, groundLightG, groundLightB),
            sunDirX = sunDirX, sunDirY = sunDirY, sunDirZ = sunDirZ,
            sunGlow = max(sunTintR, max(sunTintG, sunTintB)),
            ambientLux = ambientLux,
            flatR = horLinR, flatG = horLinG, flatB = horLinB,
        )
        renderer.clearOptions = renderer.clearOptions.apply {
            setClearColor(horLinR.toDouble(), horLinG.toDouble(), horLinB.toDouble(), 1.0)
        }
        view.fogOptions = view.fogOptions.apply {
            fogMaxOpacity = Map3DShaderContract.FOG_MAX_OPACITY_DAY + (Map3DShaderContract.FOG_MAX_OPACITY_NIGHT - Map3DShaderContract.FOG_MAX_OPACITY_DAY) * nightFall
            maximumOpacity = fogMaxOpacity
            // Decision 1918: the colour the sky shows, at night too.
            val fogScale = Map3DEdgeFade.fogScale(skyShown, ambientLux * skyExposure)
            color = floatArrayOf(horLinR * fogScale, horLinG * fogScale, horLinB * fogScale)
        }

        // 4. Shader parameters for Map3DVertex (city & trains)
        val tintLinR = srgbToLinear(sunTintR.coerceIn(0f, 1f))
        val tintLinG = srgbToLinear(sunTintG.coerceIn(0f, 1f))
        val tintLinB = srgbToLinear(sunTintB.coerceIn(0f, 1f))
        val roads = nightStreets.roads(lights, warmGlow, nightFall)
        fun updateParams(inst: MaterialInstance) {
            inst.setParameter("time", shaderTimeSec)
            inst.setParameter("lights", lights)
            inst.setParameter("mirrorStrength", 1.0f)
            inst.setParameter("skyHorizon", horLinR, horLinG, horLinB)
            inst.setParameter("skyZenith", zenLinR, zenLinG, zenLinB)
            inst.setParameter("sunDir", sunDirX, sunDirY, sunDirZ)
            inst.setParameter("sunTint", tintLinR, tintLinG, tintLinB)
            // Decision 2331: of the four, w is the street lights' hue alone, not how deep the night is.
            inst.setParameter("colourGrade", gradeR, gradeG, gradeB, roads.hue)
            applyHorizonAndClay(inst)
        }
        skylineVisibility = nightStreets.visibility(daylight)
        updateParams(matCity)
        forEachSkylineMaterial(::updateParams)
        updateParams(matRoad)
        matRoad.setParameter("lights", lights * roads.brightness)
        matRoad.setParameter("colourGrade", gradeR * roads.shade, gradeG * roads.shade, gradeB * roads.shade, roads.hue)
        matRoad.setParameter("roughness", roads.roughness)
        matRoad.setParameter("reflectance", roads.reflectance)
        updateParams(matTrain)
        showSkyline()
        showMountains(
            l,
            Map3DHorizonTriple(
                (skyHorizonR * fogGradeR).coerceIn(0f, 1f).toDouble(),
                (skyHorizonG * fogGradeG).coerceIn(0f, 1f).toDouble(),
                (skyHorizonB * fogGradeB).coerceIn(0f, 1f).toDouble(),
            ),
            daylight,
        )
    }

    /**
     * Decision 1719: the sky for this frame. The ground below the horizon is
     * the horizon darkened as iOS's mirrors see it (× 0.55), a little toward the
     * hemisphere's ground colour; the sun's glow is how much of the sun shows
     * (its tint, 0 below the horizon). The cubemap is uploaded only when its
     * key changes; with no cubemap, the flat horizon colour as before.
     */
    private fun updateSky(
        zenith: SkyRgb,
        horizon: SkyRgb,
        groundLight: SkyRgb,
        sunDirX: Float, sunDirY: Float, sunDirZ: Float,
        sunGlow: Float,
        ambientLux: Float,
        flatR: Float, flatG: Float, flatB: Float,
    ) {
        // A flat sky shows its colour as it is, whatever the light.
        skyShown = 1f
        if (skyboxTexture == null) {
            skybox.setColor(flatR, flatG, flatB, 1.0f)
            return
        }
        val groundPeak = groundLight.peak()
        fun groundOf(h: Float, g: Float): Float {
            val hue = if (groundPeak > 0.001f) (g / groundPeak).coerceIn(0f, 1f) else 1f
            return (h * 0.55f * (0.7f + 0.3f * hue)).coerceIn(0f, 1f)
        }
        val ground = SkyRgb(groundOf(horizon.r, groundLight.r), groundOf(horizon.g, groundLight.g), groundOf(horizon.b, groundLight.b))
        val glow = if (sunGlow.isFinite()) sunGlow.coerceIn(0f, 1f) else 0f
        val scale = SkyboxGradientBuilder.fitLinearScale(zenith, horizon, ground, glow, ambientLux * skyExposure)
        if (uploadSky(SkyboxPalette(zenith, horizon, ground, sunDirX, sunDirY, sunDirZ, glow, scale))) {
            skyShown = Map3DEdgeFade.skyShown(scale, ambientLux * skyExposure)
        } else {
            skybox.setColor(flatR, flatG, flatB, 1.0f)
        }
    }

    private fun createSkyboxTexture(): Texture? = try {
        Texture.Builder()
            .width(SkyboxGradientBuilder.FACE_SIZE)
            .height(SkyboxGradientBuilder.FACE_SIZE)
            .levels(1)
            .sampler(Texture.Sampler.SAMPLER_CUBEMAP)
            .format(Texture.InternalFormat.SRGB8_A8)
            .build(engine)
    } catch (t: Throwable) {
        Log.w(TAG, "Sky cubemap unavailable; flat sky colour", t)
        null
    }

    /**
     * Uploads [palette]'s cubemap unless its key is the one uploaded last.
     * `false` when there is no cubemap (any more): an upload that fails puts
     * the flat sky back for good.
     */
    private fun uploadSky(palette: SkyboxPalette): Boolean {
        val texture = skyboxTexture ?: return false
        val key = SkyboxPaletteKey.of(palette)
        if (key == skyboxKey) return true
        return try {
            SkyboxGradientBuilder.build(palette, out = skyboxBytes)
            // A buffer of its own each time: Filament reads it after this returns.
            val buffer = ByteBuffer.allocateDirect(skyboxBytes.size).order(ByteOrder.nativeOrder())
            buffer.put(skyboxBytes).flip()
            val size = SkyboxGradientBuilder.FACE_SIZE
            // Filament 1.81 marks Texture.PixelBufferDescriptor deprecated, yet
            // Texture.setImage takes only it.
            @Suppress("DEPRECATION")
            val pixels = Texture.PixelBufferDescriptor(buffer, Texture.Format.RGBA, Texture.Type.UBYTE)
            // A cubemap's z offset is its first face and its depth the faces (+X, −X, +Y, −Y, +Z, −Z).
            texture.setImage(engine, 0, 0, 0, 0, size, size, SkyboxGradientBuilder.FACES, pixels)
            skyboxKey = key
            true
        } catch (t: Throwable) {
            Log.w(TAG, "Sky cubemap upload failed; flat sky colour from now on", t)
            fallBackToFlatSky()
            false
        }
    }

    private fun fallBackToFlatSky() {
        val texture = skyboxTexture ?: return
        val flat = Skybox.Builder().color(0.70f, 0.83f, 0.93f, 1.0f).build(engine)
        scene.skybox = flat
        engine.destroySkybox(skybox)
        engine.destroyTexture(texture)
        skybox = flat
        skyboxTexture = null
        skyboxKey = null
    }

    private fun srgbToLinear(c: Float): Float {
        val x = c.coerceIn(0f, 1f)
        return if (x <= 0.04045f) x / 12.92f else ((x + 0.055f) / 1.055f).pow(2.4f)
    }

    private fun smoothstep(lo: Float, hi: Float, x: Float): Float {
        val t = ((x - lo) / (hi - lo)).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }

    private fun placeConsist(
        tm: com.google.android.filament.TransformManager,
        consist: ConsistEntities,
        headX: Float, y: Float, headZ: Float,
        yaw: Float, carPitch: Float,
    ) {
        val cars = consist.entities.size
        if (!headX.isFinite() || !y.isFinite() || !headZ.isFinite() || !yaw.isFinite() || !carPitch.isFinite()) {
            for (cIdx in 0 until cars) {
                tm.setTransform(tm.getInstance(consist.entities[cIdx]), HIDDEN_MATRIX)
            }
            return
        }
        val fwdX = cos(yaw)
        val fwdZ = sin(yaw)
        val hasOwnTail = consist.model.tail != null
        for (cIdx in 0 until cars) {
            val offset = -cIdx * carPitch
            val cx = headX + fwdX * offset
            val cz = headZ + fwdZ * offset
            // Flip the rear cab car 180° so tail lamps face backward; single-car trains and sets with their own tail stay forward.
            val carYaw = if (DynamicConsistSizing.straightCarFlipped(cIdx, cars, hasOwnTail)) yaw + PI.toFloat() else yaw
            val cy = cos(carYaw)
            val sy = sin(carYaw)
            // Column-major 4x4: col0 = (cos,0,sin,0), col1 = (0,1,0,0), col2 = (-sin,0,cos,0), col3 = (cx,y,cz,1)
            carPoseMatrix[0] = cy
            carPoseMatrix[1] = 0f
            carPoseMatrix[2] = sy
            carPoseMatrix[3] = 0f
            carPoseMatrix[4] = 0f
            carPoseMatrix[5] = 1f
            carPoseMatrix[6] = 0f
            carPoseMatrix[7] = 0f
            carPoseMatrix[8] = -sy
            carPoseMatrix[9] = 0f
            carPoseMatrix[10] = cy
            carPoseMatrix[11] = 0f
            carPoseMatrix[12] = cx
            carPoseMatrix[13] = y
            carPoseMatrix[14] = cz
            carPoseMatrix[15] = 1f
            tm.setTransform(tm.getInstance(consist.entities[cIdx]), carPoseMatrix)
        }
    }

    /**
     * Decision 1712: places [consist]'s models on the train's own cars
     * ([carPoseSlotFor], [writeCarPoseTransform]); a model with no car, or whose
     * car a tunnel hides whole (not [isInBore]), is put away.
     */
    private fun placeConsistFromPoses(
        tm: com.google.android.filament.TransformManager,
        consist: ConsistEntities,
        poses: List<CarPose3DV1>,
        isInBore: Boolean,
    ) {
        val models = consist.entities.size
        val hasOwnTail = consist.model.tail != null
        for (entity in 0 until models) {
            val instance = tm.getInstance(consist.entities[entity])
            val slot = carPoseSlotFor(entity, models, poses.size)
            val pose = if (slot >= 0) poses[slot] else null
            if (pose == null || !(isInBore || isCarPoseDrawn(pose))) {
                tm.setTransform(instance, HIDDEN_MATRIX)
                continue
            }
            val flipped = DynamicConsistSizing.poseCarFlipped(entity, models, poses.size, pose, hasOwnTail)
            writeCarPoseTransform(pose, flipped, carPoseMatrix)
            tm.setTransform(instance, carPoseMatrix)
        }
    }

    /**
     * Decision 2491: renders [UnboughtTrain3DConsist] instances using [DynamicConsistSizing]
     * and Filament-native right-handed car transforms (`+X` east, `+Y` up, `+Z` south).
     * Strictly zero-allocation no-op when [latestUnboughtConsists] is empty and nothing was placed.
     */
    private fun updateUnboughtTrains(tm: com.google.android.filament.TransformManager) {
        val consists = latestUnboughtConsists
        if (consists.isEmpty()) {
            if (unboughtAnyPlaced) hideAllUnboughtTrains(tm)
            return
        }
        val idleKey = if (currentPreset == CameraPreset3D.LIVE_TRAIN && trackedTrainId == null) {
            latestIdleFollowConsist?.trainKey
        } else {
            null
        }
        val range = trainDrawRangeMetres(distance, pitchDeg)
        val slots = UnboughtConsist3DPlanner.select(
            consists = consists,
            idleFollowTrainKey = idleKey,
            focusX = targetX.toFloat(),
            focusZ = targetZ.toFloat(),
            maxRangeMetres = range,
            kindAvailable = { kind -> trainModelMeshes[kind] != null },
        )
        if (slots.isEmpty()) {
            if (unboughtAnyPlaced) hideAllUnboughtTrains(tm)
            return
        }
        unboughtNeeded.fill(0)
        val drawn = min(slots.size, unboughtDrawnKinds.size)
        for (i in 0 until drawn) {
            val slot = slots[i]
            unboughtDrawnKinds[i] = slot.kind
            unboughtDrawnIds[i] = slot.syntheticTrainId
            unboughtDrawnCars[i] = slot.desiredCars
            unboughtNeeded[slot.kind] += 1
        }
        val pooled = IntArray(unboughtPools.size) { unboughtPools[it].size }
        val targets = pooledModelTargets(pooled, unboughtNeeded, maxNew = TRAIN_MODELS_MADE_PER_FRAME)
        unboughtPoolCoordinator.reconcile(
            pools = unboughtPools,
            targets = targets,
            drawnCount = drawn,
            drawnKinds = unboughtDrawnKinds,
            drawnTrainIds = unboughtDrawnIds,
            drawnCars = unboughtDrawnCars,
            kindAvailable = { kind -> trainModelMeshes[kind] != null },
            hasMiddle = { kind -> trainModelMeshes[kind]?.mid != null },
            hasTail = { kind -> trainModelMeshes[kind]?.tail != null },
            carsOf = { consist -> consist.entities.size },
            trainIdOf = { consist -> consist.trainId },
            create = { kind, cars ->
                val meshes = requireNotNull(trainModelMeshes[kind]) { "unbought kind $kind meshes missing" }
                createConsist(meshes, cars = cars, carPitch = DEFAULT_LIVE_CAR_PITCH_METRES)
            },
            resize = { _, consist, newCars -> resizeConsist(consist, newCars) },
            destroy = { _, consist -> destroyConsist(consist) },
            maxNewCarEntities = UnboughtConsist3DPlanner.MAX_NEW_CAR_ENTITIES_PER_FRAME,
        )
        unboughtUsed.fill(0)
        var anyPlacedNow = false
        for (i in 0 until drawn) {
            val slot = slots[i]
            val pool = unboughtPools[slot.kind]
            if (unboughtUsed[slot.kind] >= pool.size) continue
            val consist = pool[unboughtUsed[slot.kind]]
            unboughtUsed[slot.kind] += 1
            val snapshot = consists[slot.consistIndex]
            consist.trainId = slot.syntheticTrainId
            consist.headX = snapshot.headX
            consist.headZ = snapshot.headZ
            consist.isPlaced = true
            consist.length = snapshot.totalLengthMetres
            placeUnboughtConsist(tm, consist, snapshot)
            anyPlacedNow = true
        }
        for (kind in unboughtPools.indices) {
            val pool = unboughtPools[kind]
            for (i in unboughtUsed[kind] until pool.size) {
                val idle = pool[i]
                if (!idle.isPlaced) continue
                for (e in idle.entities) {
                    tm.setTransform(tm.getInstance(e), HIDDEN_MATRIX)
                }
                idle.isPlaced = false
                idle.trainId = -1L
            }
        }
        unboughtAnyPlaced = anyPlacedNow
    }

    private fun hideAllUnboughtTrains(tm: com.google.android.filament.TransformManager) {
        for (pool in unboughtPools) {
            for (idle in pool) {
                if (!idle.isPlaced) continue
                for (e in idle.entities) {
                    tm.setTransform(tm.getInstance(e), HIDDEN_MATRIX)
                }
                idle.isPlaced = false
                idle.trainId = -1L
            }
        }
        unboughtAnyPlaced = false
    }

    private fun placeUnboughtConsist(
        tm: com.google.android.filament.TransformManager,
        consist: ConsistEntities,
        snapshot: UnboughtTrain3DConsist,
    ) {
        val models = consist.entities.size
        val cars = snapshot.cars
        val hasOwnTail = consist.model.tail != null
        val land = ground
        for (entity in 0 until models) {
            val instance = tm.getInstance(consist.entities[entity])
            val slot = carPoseSlotFor(entity, models, cars.size)
            val pose = if (slot >= 0) cars[slot] else null
            if (pose == null || pose.tunnelVisibility == TunnelVisibility.HIDDEN || pose.filamentMatrix.size < 16) {
                tm.setTransform(instance, HIDDEN_MATRIX)
                continue
            }
            val src = pose.filamentMatrix
            val needUnflip = hasOwnTail && pose.isFlipped
            val landY = land?.heightAt(pose.centerX.toDouble(), pose.centerZ.toDouble())
            val adjustY = landY != null && landY.isFinite()
            if (!needUnflip && !adjustY) {
                tm.setTransform(instance, src)
            } else {
                if (needUnflip) {
                    // Rotate 180° around local +Y (negate +X and +Z basis columns, preserving det = +1).
                    carPoseMatrix[0] = -src[0]
                    carPoseMatrix[1] = -src[1]
                    carPoseMatrix[2] = -src[2]
                    carPoseMatrix[3] = 0f
                    carPoseMatrix[4] = src[4]
                    carPoseMatrix[5] = src[5]
                    carPoseMatrix[6] = src[6]
                    carPoseMatrix[7] = src[7]
                    carPoseMatrix[8] = -src[8]
                    carPoseMatrix[9] = -src[9]
                    carPoseMatrix[10] = -src[10]
                    carPoseMatrix[11] = 0f
                    carPoseMatrix[12] = src[12]
                    carPoseMatrix[13] = src[13]
                    carPoseMatrix[14] = src[14]
                    carPoseMatrix[15] = src[15]
                } else {
                    src.copyInto(carPoseMatrix, destinationOffset = 0, startIndex = 0, endIndex = 16)
                }
                if (landY != null && landY.isFinite()) {
                    carPoseMatrix[13] = landY.toFloat() + Map3DRealTrainsEngine.RAIL_LIFT
                }
                tm.setTransform(instance, carPoseMatrix)
            }
        }
    }

    fun destroy() {
        if (destroyed) return
        destroyed = true
        stopNorthTurn()
        pause()
        surfaceView.removeOnLayoutChangeListener(layoutListener)
        uiHelper.detach()
        displayHelper.detach()

        // Decision 2376: the signs before the cars they hang on.
        // Decision 2592 (AUD-06): only shut down boardWork if it was ever created.
        boardWork?.shutdownNow()
        boardWork = null
        trainBoards.clear()
        boardHand.release()
        destroyEntityIfAlive(landmarkEntity)
        destroyEntityIfAlive(corridorEntity)
        dropRoadLand()
        boreWork?.shutdownNow()
        dropBore()
        destroyEntityIfAlive(sunEntity)
        for (pool in livePools) {
            for (consist in pool) {
                for (e in consist.entities) destroyEntityIfAlive(e)
            }
            pool.clear()
        }
        for (pool in unboughtPools) {
            for (consist in pool) {
                for (e in consist.entities) destroyEntityIfAlive(e)
            }
            pool.clear()
        }
        unboughtAnyPlaced = false
        for (consist in showcaseConsists) {
            for (e in consist.entities) destroyEntityIfAlive(e)
        }
        trainTriangles = 0
        for (e in flowPosts) destroyEntityIfAlive(e)
        destroyEntityIfAlive(sleighEntity)
        destroyEntityIfAlive(fireworkEntity)
        fireworkEntity = 0
        fireworkMesh = null
        fireworkTriangles = 0
        streetTraffic.release()
        corridorGpuMesh?.let {
            engine.destroyVertexBuffer(it.vertexBuffer)
            engine.destroyIndexBuffer(it.indexBuffer)
        }
        for (landmark in bundledSkyline) dropSkylineLandmark(landmark)
        bundledSkyline.clear()
        for (m in loadedMeshes) {
            engine.destroyVertexBuffer(m.vertexBuffer)
            engine.destroyIndexBuffer(m.indexBuffer)
        }
        // Decision 1721: the regional trains' buffers, their models already gone above.
        destroyRegionalTrainBuffers()
        dropWornTrains()
        destroyRegionalLandmarks()
        mountainWork?.shutdownNow()
        dropMountains()
        screenDoors.clear()
        engine.destroyMaterialInstance(matCity)
        engine.destroyMaterialInstance(matRoad)
        engine.destroyMaterialInstance(matTrain)
        engine.destroyMaterial(material)
        airMaterial?.let(engine::destroyMaterial)
        engine.destroySkybox(skybox)
        skyboxTexture?.let { engine.destroyTexture(it) }
        skyboxTexture = null
        engine.destroyIndirectLight(indirectLight)
        while (retiredIndirectLights.isNotEmpty()) {
            engine.destroyIndirectLight(retiredIndirectLights.removeFirst().second)
        }
        engine.destroyColorGrading(colorGrading)
        engine.destroyRenderer(renderer)
        engine.destroyView(view)
        engine.destroyScene(scene)
        engine.destroyCameraComponent(cameraEntity)
        EntityManager.get().destroy(cameraEntity)
        swapChain?.let {
            engine.destroySwapChain(it)
            engine.flushAndWait()
        }
        swapChain = null
        engine.destroy()
        clearActiveProbe()
    }

    private fun createEngine(
        preferOpenGL: Boolean,
        onProbeStart: (GraphicsBackend3D) -> Unit,
        onProbeAborted: () -> Unit,
    ): Engine3DCreationResult.Created<Engine> {
        return when (
            val result = VulkanFallbackPolicy.createEngineWithFallback(
                preferOpenGL = preferOpenGL,
                onProbeStart = onProbeStart,
                onProbeAborted = onProbeAborted,
                onVulkanError = { t ->
                    Log.w(TAG, "Filament Vulkan unavailable, falling back to GLES 3.0", t)
                },
                createVulkan = {
                    val vk = Engine.Builder().backend(Engine.Backend.VULKAN).build()
                    Log.i(TAG, "Filament initialized with Vulkan backend")
                    vk
                },
                createOpenGL = {
                    val gl = Engine.Builder().backend(Engine.Backend.OPENGL).build()
                    Log.i(TAG, "Filament initialized with OpenGL ES 3.0 backend")
                    gl
                },
            )
        ) {
            is Engine3DCreationResult.Created -> result
            is Engine3DCreationResult.Unavailable -> {
                Log.e(TAG, "Filament OpenGL ES 3.0 unavailable; falling back to 2D", result.openGLError)
                throw FilamentEngineUnavailableException(result.vulkanError, result.openGLError)
            }
        }
    }

    private fun dist(x0: Float, y0: Float, x1: Float, y1: Float): Float {
        val dx = x1 - x0
        val dy = y1 - y0
        return sqrt(dx * dx + dy * dy)
    }

    private companion object {
        const val TAG = "FilamentMap3D"

        const val HORIZON_FADE_LENGTH = Map3DShaderContract.HORIZON_FADE_OUTER - Map3DShaderContract.HORIZON_FADE_INNER

        /** Decision 1972: how near a train is before it is watched for passing the followed one, metres. */
        const val MEETING_METRES = 1_500.0

        /** Decision 2027: GameCoreC's ground height where the ground is not mapped, metres. */
        const val UNMAPPED_GROUND = 6.0

        /** Decision 2018: how many of the last frames' GPU times are read, twice a second. */
        const val GPU_FRAMES_READ = 15

        /** Decision 1719: the sky before GameCore's first lighting, a clear midday. */
        val INITIAL_SKY = SkyboxPalette(
            zenith = SkyRgb(0.42f, 0.62f, 0.88f),
            horizon = SkyRgb(0.85f, 0.92f, 0.97f),
            ground = SkyRgb(0.47f, 0.50f, 0.52f),
            sunDirX = -0.46f, sunDirY = 0.74f, sunDirZ = 0.49f,
            sunGlow = 0.6f,
        )
        /** Decision 2376: how far a sign's box goes on into the car, and its letters stand before it, metres. */
        const val BOARD_SUNK = 0.02f
        const val BOARD_LETTERS_OUT = 0.002f

        /**
         * `colourGrade` of a sign: the material keeps 0.45 of a glowing surface's own paint and grades the
         * rest, so this leaves 0.05 of it. A dark screen by day; what it glows is not graded.
         */
        const val BOARD_GRADE = (0.05f - 0.45f) / 0.55f

        val HIDDEN_MATRIX = floatArrayOf(
            1f, 0f, 0f, 0f,
            0f, 1f, 0f, 0f,
            0f, 0f, 1f, 0f,
            0f, -5000f, 0f, 1f,
        )

        @Volatile private var initialized = false

        @Synchronized
        fun ensureFilamentInitialized() {
            if (!initialized) {
                Filament.init()
                initialized = true
            }
        }
    }
}

/**
 * Decision 1702: what [FilamentTaipeiController] and
 * `Android/materials/map3d_vertex.mat` (built into `map3d_vertex.filamat`
 * and, for decision 2371's own air, `map3d_vertex_air.filamat`)
 * agree on. `FilamentShaderContractTest` reads the material's source and
 * checks these against it.
 */
internal object Map3DShaderContract {
    /** `RGVertexSurface` codes in the packed vertices' `meta` byte 0. */
    const val SURF_GLOWING = 4
    const val SURF_TRAIN_GLASS = 12
    const val SURF_TRAIN_GLASS_LIT = 15
    const val SURF_ROAD_MARKING = 16
    const val SURF_ICE = 17

    /** Metres in which ripples and street-light pools repeat (Metal `patternWrap`). */
    const val PATTERN_WRAP = 7488f

    /** YEO-1: where the far land starts and ends fading at the least (metres). */
    const val HORIZON_FADE_INNER = 2600f
    const val HORIZON_FADE_OUTER = 6200f

    /** YEO-1: how far past the ground under the camera's target the fade may start. */
    const val HORIZON_FADE_MARGIN = 1400f

    /** The camera's near and far planes, and how far from it the sun's shadows go (metres). */
    const val CAMERA_NEAR = 4.0
    const val CAMERA_FAR = 18_000.0
    const val SHADOW_FAR = 2600f

    /** Filament's fog: from how far off, how thick at which height, and how fast it thins above that. */
    const val FOG_DISTANCE = 2400f
    const val FOG_DENSITY = 0.00009f
    const val FOG_HEIGHT = 140f
    const val FOG_HEIGHT_FALLOFF = 0.008f

    /** The fog's furthest opacity by day and at night. */
    const val FOG_MAX_OPACITY_DAY = 0.92f
    const val FOG_MAX_OPACITY_NIGHT = 0.96f

    /**
     * Decision 1982, iOS's `Map3DSpeedSense` (decision 1966): every how many metres
     * a sleeper, a slab's joint and a tunnel's ring come. GameCore's mesh says which
     * in `meta` byte 2 (`RGTrackBeat`: 1, 2, 3).
     */
    const val TRACK_BEAT_SLEEPERS = 0.6f
    const val TRACK_BEAT_SLABS = 5f
    const val TRACK_BEAT_RINGS = 6f

    /** How much lighter and darker they make the track, how much more low over the rails, and the share of it from farther off. */
    const val TRACK_BEAT_STRENGTH = 0.08f
    const val TRACK_BEAT_RAIL_LEVEL = 0.25f
    const val TRACK_BEAT_FAR = 0.6f

    /** From how far off they fade, and where they are gone (metres). */
    const val TRACK_BEAT_FADE_FROM = 18f
    const val TRACK_BEAT_FADE_TO = 45f

    /** How long the shutter stands open (seconds), and the repeats run past in that time between which a wave eases out. */
    const val TRACK_SHUTTER_SECONDS = 1f / 45f
    const val TRACK_SHUTTER_HOLDS_FROM = 0.45f
    const val TRACK_SHUTTER_HOLDS_TO = 0.667f

    /** Every material parameter the controller sets. */
    val PARAMETERS = listOf(
        "roughness", "metallic", "reflectance", "time", "lights", "mirrorStrength",
        "skyHorizon", "skyZenith", "sunDir", "sunTint", "colourGrade", "horizonFade", "edgeFade", "clayMode",
        "trackSpeed", "ownAir",
    )
}

/** The world the map draws when no session gives one: the bundled Taipei pack's. */
private val BUNDLED_TAIPEI_REGION = WorldRegionInfo(
    regionId = "taiwan",
    isJapan = false,
    isOpenForGameplay = true,
    boundsWidth = 4_194_304,
    boundsHeight = 4_194_304,
    anchorLatitudeE7 = 250_414_751,
    anchorLongitudeE7 = 1_213_111_694,
    portalCount = 0,
    neighbourCount = 0,
)

// Inclusive E7 bounds mirror Scene3DBuilder.isTaipeiWorld.
internal fun isTaipeiBasinRegion(region: WorldRegionInfo?): Boolean =
    region?.regionId == "taiwan" &&
        region.anchorLongitudeE7 in 1_205_000_000L..1_222_000_000L &&
        region.anchorLatitudeE7 in 245_000_000L..256_000_000L
