package io.github.a91453.railwaygame

import android.content.Context
import android.content.pm.ApplicationInfo
import android.graphics.Color
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.graphics.toColorInt
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withContext
import kotlin.math.hypot
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression
import org.maplibre.android.style.layers.CircleLayer
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.Property
import org.maplibre.android.style.layers.PropertyFactory
import org.maplibre.android.style.layers.SymbolLayer
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point
import java.io.File

/**
 * The base map in the game's own style (`BaseMapStyle`, the JSON in
 * `assets/basemap/`, Taiwan's bundled tiles), with the world's track and
 * stations over it and a dot for every train, moved each tick that moves one.
 *
 * Decision 1708: [onViewportChanged] hears where the camera is and how much it
 * shows each time it moves (for the corner small map), and [cameraRequests]
 * moves it there: flown for a tap on the small map, at once while dragging.
 * The zoom and turn are kept.
 *
 * Decision 1744: [regionId] picks the launch map's own 2D base map and hill
 * shading ([RegionalBasemapPackLocator]: under [basemapExternalRoots] first,
 * then [basemapPackRoot]); Taiwan, a blank map or a pack not yet installed
 * draws Taiwan's bundled tiles. Another region or another pack reloads the
 * style, the game's track, stations and trains added over it again.
 *
 * Decision 2012: a change of [basemapReloadToken] looks at the region's files
 * again. Only when they are others (downloaded, replaced or gone) is the style
 * set anew, the camera staying where the player has it ([TrainMapFraming]).
 */
@Composable
internal fun TrainMap(
    map: WorldMap,
    frameFlow: StateFlow<WorldFrame?>,
    dark: Boolean,
    modifier: Modifier = Modifier,
    onStationTap: ((Int) -> Unit)? = null,
    onViewportChanged: ((MiniMap2DViewport) -> Unit)? = null,
    cameraRequests: Flow<MiniMap2DCameraRequest>? = null,
    regionId: String? = null,
    basemapPackRoot: File? = null,
    basemapExternalRoots: Map<String, File> = emptyMap(),
    /** Decision 2012: goes up when 2D base maps came to the disk or left it ([MapPackDownloadHub.basemapReloadToken]). */
    basemapReloadToken: Int = 0,
    /** Decision 1769: forwards memory pressure trim signals to [MapView.onLowMemory] safely. */
    runtimeGuard: RuntimeMemoryThermalController? = null,
    /** Decision 2491: live unbought ambient real trains; `null` or empty renders nothing with zero overhead. */
    unboughtMarkersFlow: StateFlow<List<UnboughtTrain2DMarker>>? = null,
    /** Decision 2504: live deadlock, signal-wait, and held-departure markers; `null` or empty renders nothing with zero overhead. */
    signalAlertMarkersFlow: StateFlow<List<SignalAlertMapMarker>>? = null,
    /** Decision 2504: invoked when the player taps a signal alert marker on the 2D map. */
    onSignalAlertTap: ((SignalAlertFocusTarget) -> Unit)? = null,
) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var trains by remember { mutableStateOf<GeoJsonSource?>(null) }
    var unboughtTrains by remember { mutableStateOf<GeoJsonSource?>(null) }
    var signalAlertSource by remember { mutableStateOf<GeoJsonSource?>(null) }
    var trackSource by remember { mutableStateOf<GeoJsonSource?>(null) }
    var stationSource by remember { mutableStateOf<GeoJsonSource?>(null) }
    val latestOnStationTap by rememberUpdatedState(onStationTap)
    val latestOnSignalAlertTap by rememberUpdatedState(onSignalAlertTap)
    val latestSignalMarkersFlow by rememberUpdatedState(signalAlertMarkersFlow)
    val latestMap by rememberUpdatedState(map)
    // Decision 1986: read at each tap, so a display size changed while the map is open counts.
    val latestDensity by rememberUpdatedState(LocalDensity.current.density)
    val latestOnViewport by rememberUpdatedState(onViewportChanged)
    var cameraMap by remember { mutableStateOf<MapLibreMap?>(null) }
    var clickListener by remember { mutableStateOf<MapLibreMap.OnMapClickListener?>(null) }
    // Decision 1744: the sources resolved off the main thread (a few header
    // reads); `null` until then, so the style is set once, with the right tiles.
    // Decision 2012: read again with the token; the old answer stands until the new
    // one, and an equal one changes nothing below.
    val basemapSources by produceState<ResolvedBasemapSources?>(null, regionId, basemapPackRoot, basemapExternalRoots, basemapReloadToken) {
        value = withContext(Dispatchers.IO) { RegionalBasemapPackLocator.resolveLive(regionId, basemapPackRoot, basemapExternalRoots) }
    }

    val view = remember {
        MapLibre.getInstance(context)
        MapView(context).apply { onCreate(null) }
    }
    val viewDestroyed = remember(view) { booleanArrayOf(false) }
    val framing = remember(view) { TrainMapFraming() }
    val trainDots = remember(view) { TrainDotsGate() }
    val unboughtTrainDots = remember(view) { UnboughtTrainDotsGate() }
    val signalAlertMarkersGate = remember(view) { SignalAlertMarkersGate() }

    DisposableEffect(lifecycle, view) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_START -> view.onStart()
                Lifecycle.Event.ON_RESUME -> view.onResume()
                Lifecycle.Event.ON_PAUSE -> view.onPause()
                Lifecycle.Event.ON_STOP -> view.onStop()
                else -> {}
            }
        }
        lifecycle.addObserver(observer)
        onDispose {
            viewDestroyed[0] = true
            lifecycle.removeObserver(observer)
            view.onDestroy()
        }
    }

    // Decision 1769: forward low-memory signals to MapLibre on the main thread while MapView is alive.
    LaunchedEffect(view, runtimeGuard) {
        val guard = runtimeGuard ?: return@LaunchedEffect
        var lastHandledSeq = guard.state.value.mapLibreLowMemorySeq
        guard.state.collect { snapshot ->
            if (snapshot.mapLibreLowMemorySeq > lastHandledSeq) {
                lastHandledSeq = snapshot.mapLibreLowMemorySeq
                if (!viewDestroyed[0] && !view.isDestroyed) {
                    try {
                        view.onLowMemory()
                    } catch (_: Throwable) {
                        // Ignore if MapView native peer is already torn down.
                    }
                }
            }
        }
    }

    LaunchedEffect(view, dark, basemapSources) {
        val styleKey = basemapSources ?: return@LaunchedEffect
        trains = null
        unboughtTrains = null
        signalAlertSource = null
        trackSource = null
        stationSource = null
        view.getMapAsync { mapLibre ->
            mapLibre.setStyle(Style.Builder().fromJson(styleJson(context, dark, styleKey))) { style ->
                val colors = if (dark) MapColors.dark else MapColors.light
                val trkSrc = GeoJsonSource(TRACK, trackFeatures(latestMap))
                val stnSrc = GeoJsonSource(STATIONS, stationFeatures(latestMap))
                style.addSource(trkSrc)
                style.addSource(stnSrc)
                val unboughtSrc = GeoJsonSource(UNBOUGHT_TRAINS, FeatureCollection.fromFeatures(emptyList()))
                style.addSource(unboughtSrc)
                val source = GeoJsonSource(TRAINS, FeatureCollection.fromFeatures(emptyList()))
                style.addSource(source)
                val alertSrc = GeoJsonSource(SIGNAL_ALERTS, FeatureCollection.fromFeatures(emptyList()))
                style.addSource(alertSrc)

                style.addLayer(
                    LineLayer("track-casing", TRACK).withProperties(
                        PropertyFactory.lineColor(colors.trackCasing), PropertyFactory.lineWidth(4.5f),
                        PropertyFactory.lineCap(Property.LINE_CAP_ROUND), PropertyFactory.lineJoin(Property.LINE_JOIN_ROUND),
                    ),
                )
                style.addLayer(
                    LineLayer("track", TRACK).withProperties(
                        PropertyFactory.lineColor(colors.track), PropertyFactory.lineWidth(2.2f),
                        PropertyFactory.lineCap(Property.LINE_CAP_ROUND), PropertyFactory.lineJoin(Property.LINE_JOIN_ROUND),
                    ),
                )
                style.addLayer(
                    CircleLayer("stations", STATIONS).withProperties(
                        PropertyFactory.circleRadius(4.5f), PropertyFactory.circleColor(colors.station),
                        PropertyFactory.circleStrokeColor(colors.track), PropertyFactory.circleStrokeWidth(2f),
                    ),
                )
                style.addLayer(
                    SymbolLayer("station-names", STATIONS).withProperties(
                        PropertyFactory.textField(Expression.get("name")),
                        PropertyFactory.textFont(arrayOf("Noto Sans Regular")),
                        PropertyFactory.textSize(13f), PropertyFactory.textOffset(arrayOf(0f, 1.1f)),
                        PropertyFactory.textAnchor(Property.TEXT_ANCHOR_TOP),
                        PropertyFactory.textColor(colors.text), PropertyFactory.textHaloColor(colors.halo),
                        PropertyFactory.textHaloWidth(1.4f),
                    ).apply { minZoom = 10.5f },
                )
                style.addLayer(
                    CircleLayer("unbought-trains", UNBOUGHT_TRAINS).withProperties(
                        PropertyFactory.circleRadius(4.2f),
                        PropertyFactory.circleOpacity(0.65f),
                        PropertyFactory.circleColor(Expression.get("color")),
                        PropertyFactory.circleStrokeColor(Color.WHITE),
                        PropertyFactory.circleStrokeWidth(1.2f),
                        PropertyFactory.circleStrokeOpacity(0.75f),
                    ),
                )
                style.addLayer(
                    CircleLayer("trains", TRAINS).withProperties(
                        PropertyFactory.circleRadius(6.5f),
                        // Moving, standing, and running empty.
                        PropertyFactory.circleColor(
                            Expression.match(
                                Expression.get("state"),
                                Expression.literal(1), Expression.color(colors.trainMoving),
                                Expression.literal(3), Expression.color(colors.trainEmpty),
                                Expression.literal(2), Expression.color(colors.trainEmpty),
                                Expression.color(colors.trainStanding),
                            ),
                        ),
                        PropertyFactory.circleStrokeColor(Color.WHITE), PropertyFactory.circleStrokeWidth(2f),
                    ),
                )
                // Decision 2504: deadlock & signal-wait alert markers over trains (red critical / amber warning).
                style.addLayer(
                    CircleLayer("signal-alerts-halo", SIGNAL_ALERTS).withProperties(
                        PropertyFactory.circleRadius(
                            Expression.match(
                                Expression.get("severity"),
                                Expression.literal(0), Expression.literal(14.5f),
                                Expression.literal(11.5f),
                            ),
                        ),
                        PropertyFactory.circleColor(
                            Expression.match(
                                Expression.get("severity"),
                                Expression.literal(0), Expression.color(colors.alertCritical),
                                Expression.color(colors.alertWarning),
                            ),
                        ),
                        PropertyFactory.circleOpacity(
                            Expression.match(
                                Expression.get("severity"),
                                Expression.literal(0), Expression.literal(0.30f),
                                Expression.literal(0.22f),
                            ),
                        ),
                    ),
                )
                style.addLayer(
                    CircleLayer("signal-alerts-ring", SIGNAL_ALERTS).withProperties(
                        PropertyFactory.circleRadius(
                            Expression.match(
                                Expression.get("severity"),
                                Expression.literal(0), Expression.literal(9.5f),
                                Expression.literal(8.0f),
                            ),
                        ),
                        PropertyFactory.circleColor(
                            Expression.match(
                                Expression.get("severity"),
                                Expression.literal(0), Expression.color(colors.alertCritical),
                                Expression.color(colors.alertWarning),
                            ),
                        ),
                        PropertyFactory.circleStrokeColor(Color.WHITE),
                        PropertyFactory.circleStrokeWidth(2.4f),
                    ),
                )
                style.addLayer(
                    SymbolLayer("signal-alerts-symbol", SIGNAL_ALERTS).withProperties(
                        PropertyFactory.textField(Expression.get("symbol")),
                        PropertyFactory.textFont(arrayOf("Noto Sans Regular")),
                        PropertyFactory.textSize(11.5f),
                        PropertyFactory.textColor(Color.WHITE),
                        PropertyFactory.textAllowOverlap(true),
                        PropertyFactory.textIgnorePlacement(true),
                    ),
                )

                if (framing.isDue(styleKey.regionId)) {
                    bounds(latestMap)?.let { mapLibre.moveCamera(CameraUpdateFactory.newLatLngBounds(it, 96)) }
                }
                // Decision 1744: one tap listener per map, however often the style is set.
                clickListener?.let { mapLibre.removeOnMapClickListener(it) }
                val onClick = MapLibreMap.OnMapClickListener { clickedLatLng ->
                    val tapRadiusPx = 44f * latestDensity.coerceAtLeast(1f)
                    val projection = mapLibre.projection
                    val tapScreen = projection.toScreenLocation(clickedLatLng)
                    // Decision 2504: signal alert markers win over underlying station pins (matches iOS MapClutter).
                    val alertHandler = latestOnSignalAlertTap
                    val alertMarkers = latestSignalMarkersFlow?.value.orEmpty()
                    if (alertHandler != null && alertMarkers.isNotEmpty()) {
                        var bestAlert: SignalAlertMapMarker? = null
                        var bestAlertDist = tapRadiusPx
                        for (marker in alertMarkers) {
                            val pt = projection.toScreenLocation(LatLng(marker.latitude, marker.longitude))
                            val d = hypot(pt.x - tapScreen.x, pt.y - tapScreen.y)
                            if (d <= tapRadiusPx) {
                                val currentBest = bestAlert
                                val takesPriority = currentBest == null ||
                                    (marker.category.rank < currentBest.category.rank && d <= bestAlertDist + tapRadiusPx * 0.25f) ||
                                    (marker.category.rank == currentBest.category.rank && d < bestAlertDist)
                                if (takesPriority) {
                                    bestAlert = marker
                                    bestAlertDist = d
                                }
                            }
                        }
                        if (bestAlert != null) {
                            alertHandler(bestAlert.focusTarget)
                            return@OnMapClickListener true
                        }
                    }
                    val tapHandler = latestOnStationTap ?: return@OnMapClickListener false
                    var bestIdx: Int? = null
                    var bestDist = tapRadiusPx
                    var bestDepot = true
                    for (st in latestMap.stations) {
                        val pt = projection.toScreenLocation(LatLng(st.latitude, st.longitude))
                        val d = hypot(pt.x - tapScreen.x, pt.y - tapScreen.y)
                        if (d <= tapRadiusPx) {
                            val betterPassenger = !st.isDepot && bestDepot && d <= bestDist + tapRadiusPx * 0.3f
                            val closer = d < bestDist && !(st.isDepot && !bestDepot && bestDist <= d + tapRadiusPx * 0.3f)
                            if (betterPassenger || closer || bestIdx == null) {
                                bestIdx = st.index
                                bestDist = d
                                bestDepot = st.isDepot
                            }
                        }
                    }
                    if (bestIdx != null) {
                        tapHandler(bestIdx)
                        true
                    } else {
                        false
                    }
                }
                mapLibre.addOnMapClickListener(onClick)
                clickListener = onClick
                trackSource = trkSrc
                stationSource = stnSrc
                unboughtTrains = unboughtSrc
                trains = source
                signalAlertSource = alertSrc
            }
        }
    }

    // Decision 1708: the camera's visible area, once per view (a theme change
    // sets a new style, not a new camera, so the listeners are not added twice).
    DisposableEffect(view) {
        var disposed = false
        var registered: MapLibreMap? = null
        val onMove = MapLibreMap.OnCameraMoveListener { registered?.let { m -> viewportOf(m)?.let { latestOnViewport?.invoke(it) } } }
        val onIdle = MapLibreMap.OnCameraIdleListener { registered?.let { m -> viewportOf(m)?.let { latestOnViewport?.invoke(it) } } }
        view.getMapAsync { mapLibre ->
            if (disposed) return@getMapAsync
            registered = mapLibre
            mapLibre.addOnCameraMoveListener(onMove)
            mapLibre.addOnCameraIdleListener(onIdle)
            cameraMap = mapLibre
            viewportOf(mapLibre)?.let { latestOnViewport?.invoke(it) }
        }
        onDispose {
            disposed = true
            registered?.let { m ->
                m.removeOnCameraMoveListener(onMove)
                m.removeOnCameraIdleListener(onIdle)
            }
            registered = null
            cameraMap = null
        }
    }

    LaunchedEffect(cameraMap, cameraRequests) {
        val mapLibre = cameraMap ?: return@LaunchedEffect
        val requests = cameraRequests ?: return@LaunchedEffect
        requests.collect { request ->
            val target = request.target
            if (!target.latitude.isFinite() || !target.longitude.isFinite()) return@collect
            val update = CameraUpdateFactory.newLatLng(LatLng(target.latitude.coerceIn(-85.0, 85.0), target.longitude))
            if (request.animated && !AndroidMotionPolicy.isReduced) {
                mapLibre.easeCamera(update, MINI_MAP_2D_EASE_MILLIS)
            } else {
                mapLibre.cancelTransitions()
                mapLibre.moveCamera(update)
            }
        }
    }

    LaunchedEffect(trackSource, stationSource, map.revision) {
        trackSource?.setGeoJson(trackFeatures(map))
        stationSource?.setGeoJson(stationFeatures(map))
    }

    LaunchedEffect(unboughtTrains, unboughtMarkersFlow) {
        val source = unboughtTrains ?: return@LaunchedEffect
        val flow = unboughtMarkersFlow ?: return@LaunchedEffect
        flow.collect { markers ->
            // Decision 2491: zero-overhead no-op when no unbought ambient train data exists.
            if (unboughtTrainDots.isDue(source, markers)) {
                source.setGeoJson(unboughtTrainFeatures(markers))
            }
        }
    }

    LaunchedEffect(trains, frameFlow) {
        val source = trains ?: return@LaunchedEffect
        frameFlow.collect { current ->
            // Decision 2437: a paused game still gives a frame each tick, with the same trains.
            if (current != null && trainDots.isDue(source, latestMap.revision, current.trainCount, current.trains)) {
                source.setGeoJson(trainFeatures(current))
            }
        }
    }

    LaunchedEffect(signalAlertSource, signalAlertMarkersFlow) {
        val source = signalAlertSource ?: return@LaunchedEffect
        val flow = signalAlertMarkersFlow ?: return@LaunchedEffect
        flow.collect { markers ->
            // Decision 2504: strict zero-overhead no-op when there are no active signal alerts.
            if (signalAlertMarkersGate.isDue(source, markers)) {
                source.setGeoJson(signalAlertFeatures(markers))
            }
        }
    }

    AndroidView({ view }, modifier)
}

/**
 * Decision 2012: when the 2D map is framed on the whole network: once for each
 * region it opens on. A style set again for the same one (new tiles, light or
 * dark) leaves the camera alone.
 */
internal class TrainMapFraming {
    private var isFramed = false
    private var framedRegion: String? = null

    fun isDue(regionId: String?): Boolean {
        if (isFramed && framedRegion == regionId) return false
        isFramed = true
        framedRegion = regionId
        return true
    }
}

/**
 * Decision 2437: whether the 2D map's trains are to be handed to MapLibre again.
 * Making their GeoJSON and passing it over is main-thread work, ten times a
 * second, and a paused game (or one whose trains all stand) has nothing new to
 * show. They are due when any train, or what is drawn of it, is another; when
 * the style was set again, whose new source is empty; and when the map is
 * another ([WorldMap.revision]: a save opened, a line built).
 *
 * It looks at the trains and never at the speed, so a change the player makes
 * during a pause is shown at once. Main thread only. It keeps the array it was
 * given: a [WorldFrame]'s is new each tick and nobody writes to it after.
 */
internal class TrainDotsGate {
    private var source: Any? = null
    private var revision = 0L
    private var count = 0
    private var trains: DoubleArray? = null

    fun isDue(source: Any, revision: Long, count: Int, trains: DoubleArray): Boolean {
        if (this.source === source && this.revision == revision && this.count == count && trains.contentEquals(this.trains)) return false
        this.source = source
        this.revision = revision
        this.count = count
        this.trains = trains
        return true
    }
}

/**
 * Decision 2491: gates MapLibre GeoJSON updates for unbought ambient real trains.
 * Returns `false` with zero allocations when the marker list is empty on a fresh
 * or already-empty source, returns `true` once on non-empty -> empty transition
 * to clear stale dots, and skips redundant identical emissions.
 */
internal class UnboughtTrainDotsGate {
    private var source: Any? = null
    private var hasDrawnMarkers = false
    private var lastMarkers: List<UnboughtTrain2DMarker>? = null

    fun isDue(source: Any, markers: List<UnboughtTrain2DMarker>): Boolean {
        if (markers.isEmpty()) {
            if (this.source === source && !hasDrawnMarkers) return false
            if (this.source !== source) {
                this.source = source
                hasDrawnMarkers = false
                lastMarkers = null
                return false
            }
            hasDrawnMarkers = false
            lastMarkers = null
            return true
        }
        if (this.source === source && hasDrawnMarkers && lastMarkers == markers) return false
        this.source = source
        hasDrawnMarkers = true
        lastMarkers = markers
        return true
    }
}

/**
 * Decision 2504: gates MapLibre GeoJSON updates for signal-alert map markers.
 * Returns `false` with zero allocations when [markers] is empty on a fresh or
 * already-empty source, returns `true` once on non-empty -> empty transition
 * to clear stale pins, and skips redundant identical emissions.
 */
internal class SignalAlertMarkersGate {
    private var source: Any? = null
    private var hasDrawnMarkers = false
    private var lastMarkers: List<SignalAlertMapMarker>? = null

    fun isDue(source: Any, markers: List<SignalAlertMapMarker>): Boolean {
        if (markers.isEmpty()) {
            if (this.source === source && !hasDrawnMarkers) return false
            if (this.source !== source) {
                this.source = source
                hasDrawnMarkers = false
                lastMarkers = null
                return false
            }
            hasDrawnMarkers = false
            lastMarkers = null
            return true
        }
        if (this.source === source && hasDrawnMarkers && lastMarkers == markers) return false
        this.source = source
        hasDrawnMarkers = true
        lastMarkers = markers
        return true
    }
}

/** How long a tap on the small map flies the 2D camera there (as the 3D one, decision 1672). */
private const val MINI_MAP_2D_EASE_MILLIS = 380

/** Decision 1708: the visible area of [mapLibre]'s camera, `null` before it has one. */
private fun viewportOf(mapLibre: MapLibreMap): MiniMap2DViewport? {
    val bounds = runCatching { mapLibre.projection.visibleRegion.latLngBounds }.getOrNull() ?: return null
    return MiniMap2DViewport.fromBounds(
        south = bounds.latitudeSouth,
        west = bounds.longitudeWest,
        north = bounds.latitudeNorth,
        east = bounds.longitudeEast,
    )
}

private const val TRACK = "game-track"
private const val STATIONS = "game-stations"
private const val UNBOUGHT_TRAINS = "game-unbought-trains"
private const val TRAINS = "game-trains"
private const val SIGNAL_ALERTS = "game-signal-alerts"

/** The colours of what the game draws over the base map (`docs/UI_THEME.md`'s indigo and cream). */
private class MapColors(
    val track: Int, val trackCasing: Int, val station: Int, val text: Int, val halo: Int,
    val trainMoving: Int, val trainStanding: Int, val trainEmpty: Int,
    val alertCritical: Int, val alertWarning: Int,
) {
    companion object {
        val light = MapColors(
            track = "#262C57".toColorInt(), trackCasing = "#ECEEF6".toColorInt(), station = Color.WHITE,
            text = "#262C57".toColorInt(), halo = "#ECEEF6".toColorInt(),
            trainMoving = "#E8503A".toColorInt(), trainStanding = "#F2A93B".toColorInt(), trainEmpty = "#8D95BA".toColorInt(),
            alertCritical = "#C62828".toColorInt(), alertWarning = "#D97706".toColorInt(),
        )
        val dark = MapColors(
            track = "#ECEEF6".toColorInt(), trackCasing = "#171B3D".toColorInt(), station = "#262C57".toColorInt(),
            text = "#ECEEF6".toColorInt(), halo = "#262C57".toColorInt(),
            trainMoving = "#FF7A62".toColorInt(), trainStanding = "#F2A93B".toColorInt(), trainEmpty = "#8D95BA".toColorInt(),
            alertCritical = "#FF6B6B".toColorInt(), alertWarning = "#F59E0B".toColorInt(),
        )
    }
}

/**
 * The style: the app's own, or in a debuggable build the file
 * `style-override.json` in the app's external files folder when there is
 * one (`adb push`), to try a change to the style without building again.
 * Decision 1744: the app's own is pointed at [sources]
 * ([TrainMapStyleRewriter]); an override is drawn as it is written.
 */
private fun styleJson(context: Context, dark: Boolean, sources: ResolvedBasemapSources): String {
    if (RuntimeIntegrityPolicy.isGenuineDebugBuild(
            isDebugBuild = BuildConfig.DEBUG,
            isFlagDebuggable = (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0,
        )
    ) {
        val override = File(context.getExternalFilesDir(null), "style-override.json")
        if (override.isFile) return override.readText()
    }
    val bundled = context.assets.open("basemap/style-${if (dark) "dark" else "light"}.json").use { it.readBytes().toString(Charsets.UTF_8) }
    return TrainMapStyleRewriter.rewrite(bundled, sources)
}

/** [WorldMap.tracks]: for each piece its point count, then longitude and latitude of each point. */
private fun trackFeatures(map: WorldMap): FeatureCollection {
    val features = ArrayList<Feature>()
    var index = 0
    while (index < map.tracks.size) {
        val count = map.tracks[index].toInt()
        index += 1
        val points = ArrayList<Point>(count)
        repeat(count) {
            points.add(Point.fromLngLat(map.tracks[index], map.tracks[index + 1]))
            index += 2
        }
        if (points.size >= 2) features.add(Feature.fromGeometry(LineString.fromLngLats(points)))
    }
    return FeatureCollection.fromFeatures(features)
}

private fun stationFeatures(map: WorldMap): FeatureCollection =
    FeatureCollection.fromFeatures(
        map.stations.filter { !it.isDepot }.map { station ->
            Feature.fromGeometry(Point.fromLngLat(station.longitude, station.latitude)).apply { addStringProperty("name", station.name) }
        },
    )

private fun trainFeatures(frame: WorldFrame): FeatureCollection {
    val features = ArrayList<Feature>(frame.trainCount)
    for (train in 0 until frame.trainCount) {
        val at = train * GameCoreNative.TRAIN_STRIDE
        val feature = Feature.fromGeometry(Point.fromLngLat(frame.trains[at + 1], frame.trains[at + 2]))
        feature.addNumberProperty("id", frame.trains[at].toInt())
        feature.addNumberProperty("bearing", frame.trains[at + 3])
        feature.addNumberProperty("state", frame.trains[at + 4].toInt())
        features.add(feature)
    }
    return FeatureCollection.fromFeatures(features)
}

/** Decision 2491: encodes live [UnboughtTrain2DMarker] items as MapLibre GeoJSON features. */
internal fun unboughtTrainFeatures(markers: List<UnboughtTrain2DMarker>): FeatureCollection {
    if (markers.isEmpty()) return FeatureCollection.fromFeatures(emptyList())
    val features = ArrayList<Feature>(markers.size)
    for (marker in markers) {
        if (!marker.latitude.isFinite() || !marker.longitude.isFinite()) continue
        val feature = Feature.fromGeometry(Point.fromLngLat(marker.longitude, marker.latitude))
        feature.addStringProperty("key", marker.trainKey)
        feature.addStringProperty("line", marker.lineKey)
        feature.addStringProperty("color", formatRgbHex(marker.colorRgb))
        feature.addNumberProperty("bearing", marker.bearingDegrees)
        feature.addBooleanProperty("dwelling", marker.isDwelling)
        features.add(feature)
    }
    return FeatureCollection.fromFeatures(features)
}

/**
 * Decision 2504: encodes live [SignalAlertMapMarker] items as MapLibre GeoJSON
 * features (`Point.fromLngLat(longitude, latitude)`, Y-axis south-positive
 * verified against `WorldFrame`). Invalid or out-of-range coordinates are
 * skipped defensively.
 */
internal fun signalAlertFeatures(markers: List<SignalAlertMapMarker>): FeatureCollection {
    if (markers.isEmpty()) return FeatureCollection.fromFeatures(emptyList())
    val features = ArrayList<Feature>(markers.size)
    for (marker in markers) {
        if (!marker.latitude.isFinite() || !marker.longitude.isFinite()) continue
        if (marker.latitude !in -85.05112878..85.05112878 || marker.longitude !in -180.0..180.0) continue
        val feature = Feature.fromGeometry(Point.fromLngLat(marker.longitude, marker.latitude))
        feature.addStringProperty("id", marker.id)
        feature.addNumberProperty("trainId", marker.trainId)
        feature.addNumberProperty("severity", if (marker.tone == SignalAlertTone.CRITICAL) 0 else 1)
        feature.addStringProperty("symbol", marker.symbolText)
        features.add(feature)
    }
    return FeatureCollection.fromFeatures(features)
}

internal fun formatRgbHex(rgb: Int): String {
    val hex = "0123456789ABCDEF"
    val value = rgb and 0xFFFFFF
    val chars = CharArray(7)
    chars[0] = '#'
    for (i in 0 until 6) {
        chars[6 - i] = hex[(value shr (i * 4)) and 0xF]
    }
    return String(chars)
}

/** The track's extent, or the stations', to open the map on. */
private fun bounds(map: WorldMap): LatLngBounds? {
    val builder = LatLngBounds.Builder()
    var points = 0
    var index = 0
    while (index < map.tracks.size) {
        val count = map.tracks[index].toInt()
        index += 1
        repeat(count) {
            builder.include(LatLng(map.tracks[index + 1], map.tracks[index]))
            points += 1
            index += 2
        }
    }
    return if (points >= 2) builder.build() else null
}
