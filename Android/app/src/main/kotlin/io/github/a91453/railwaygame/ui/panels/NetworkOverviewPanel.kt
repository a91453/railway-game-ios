package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.PointMode
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.CameraOrbitalState
import io.github.a91453.railwaygame.GameCoreNative
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.MiniMap2DViewport
import io.github.a91453.railwaygame.MiniMapCameraPose
import io.github.a91453.railwaygame.MiniMapLinePath
import io.github.a91453.railwaygame.MiniMapLineStops
import io.github.a91453.railwaygame.MiniMapPoint
import io.github.a91453.railwaygame.MiniMapProjection
import io.github.a91453.railwaygame.MiniMapSize
import io.github.a91453.railwaygame.NETWORK_OVERVIEW_WATER_ASSET
import io.github.a91453.railwaygame.NETWORK_OVERVIEW_ZOOM_STEP
import io.github.a91453.railwaygame.NetworkOverviewHit
import io.github.a91453.railwaygame.NetworkOverviewHitTest
import io.github.a91453.railwaygame.NetworkOverviewLayout
import io.github.a91453.railwaygame.NetworkOverviewMap
import io.github.a91453.railwaygame.NetworkOverviewStage
import io.github.a91453.railwaygame.NetworkOverviewStation
import io.github.a91453.railwaygame.NetworkOverviewStep
import io.github.a91453.railwaygame.NetworkOverviewViewport
import io.github.a91453.railwaygame.NetworkOverviewWater
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.SceneGeoFrame
import io.github.a91453.railwaygame.StationPlace
import io.github.a91453.railwaygame.WorldFrame
import io.github.a91453.railwaygame.WorldMap
import io.github.a91453.railwaygame.WorldRegionInfo
import io.github.a91453.railwaygame.buildMiniMapLinePaths
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import io.github.a91453.railwaygame.lineCodeLabel
import io.github.a91453.railwaygame.miniMapLineDisplayRgb
import io.github.a91453.railwaygame.networkOverviewStep
import io.github.a91453.railwaygame.networkOverviewTrains
import io.github.a91453.railwaygame.thinnedPolyline
import io.github.a91453.railwaygame.trainIdAt
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.AlongLineBadge
import io.github.a91453.railwaygame.ui.components.AlongUnderlineTabs
import io.github.a91453.railwaygame.ui.components.drawCameraCone
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withContext
import kotlin.math.pow

/** Decision 1842: what the network overview reads and does beyond what every panel is given. */
class NetworkOverviewProps(
    val map: WorldMap,
    val regionFlow: StateFlow<WorldRegionInfo?>,
    val lineStopsFlow: StateFlow<Map<Long, MiniMapLineStops>>,
    /** The 3D camera, drawn as the small map's fan. */
    val orbitFlow: StateFlow<CameraOrbitalState?>,
    /** Over the 2D map its visible area, drawn as a box; `null` over the 3D map. */
    val viewport2DFlow: StateFlow<MiniMap2DViewport?>?,
    /** Whether the player asked for the whole screen; the window decides whether it is given. */
    val fullRequested: Boolean,
    val onFullChange: (Boolean) -> Unit,
    /** Asks once, as the overview opens, for the stops of every line. */
    val onRequestLineStops: () -> Unit,
)

private const val TAB_MAP = 0
private const val TAB_LINES = 1
private const val TAB_STATIONS = 2

/** The land and the water of the game's own 2D map (`assets/basemap/style-*.json`). */
private val LAND_LIGHT = Color(0xFFECEEF6)
private val LAND_DARK = Color(0xFF262C57)
private val WATER_LIGHT = Color(0xFFC3CEEA)
private val WATER_DARK = Color(0xFF1A1F45)

/** Below this zoom the track and the water are drawn thinned; from it on, as they are. */
private const val DETAIL_FROM_ZOOM = 4.0

/**
 * [NetworkOverviewMap] with its long paths built, all off the main thread:
 * thinned for the network seen whole, and in full for a closer look, where
 * only the track in view is drawn.
 */
private class DrawnNetwork(val network: NetworkOverviewMap, val geo: SceneGeoFrame?) {
    /** Half a dp or less at [DETAIL_FROM_ZOOM] on a phone-sized map. */
    private val gap = maxOf(network.region.width, network.region.height) / 3000

    val coarseTrack: Path = Path().apply { network.tracks.forEach { addPolyline(thinnedPolyline(it, gap)) } }
    val coarseWater: Path = waterPath { thinnedPolyline(it, gap) }
    val water: Path = waterPath { it }
    val track: List<Pair<Path, Rect>> = network.tracks.map { piece ->
        val path = Path().apply { addPolyline(piece) }
        path to path.getBounds()
    }

    private fun waterPath(points: (DoubleArray) -> DoubleArray): Path = Path().apply {
        fillType = PathFillType.EvenOdd
        for (ring in network.water) {
            addPolyline(points(ring))
            close()
        }
    }
}

private fun Path.addPolyline(points: DoubleArray) {
    for (i in points.indices step 2) {
        val x = points[i].toFloat()
        val y = points[i + 1].toFloat()
        if (i == 0) moveTo(x, y) else lineTo(x, y)
    }
}

/**
 * Decision 1842: the network overview, the corner small map opened out: the
 * land, the track, each line in its colour, the stations and the trains as
 * they run, to zoom and pan; and the same lines and stations as two lists,
 * for TalkBack and large text. What a tap does is [networkOverviewStep].
 *
 * Nothing here runs while the overview is closed: it is composed only then,
 * and only the map tab reads the trains, in its drawing alone, so the ten
 * frames a second redraw the dots and recompose nothing.
 */
@Composable
internal fun NetworkOverviewPanelLeaf(
    props: NetworkOverviewProps,
    onStep: (NetworkOverviewStep) -> Unit,
    layout: NetworkOverviewLayout,
    frameFlow: StateFlow<WorldFrame?>,
    linesFlow: StateFlow<List<LineSummary>>,
    trainLinesFlow: StateFlow<Map<Long, Int>>,
    followedTrainId: Long?,
    selectedStationIndex: Int?,
    onOpenLine: (Int) -> Unit,
    onOpenStation: (Int) -> Unit,
    onClose: () -> Unit,
) {
    val map = props.map
    val assets = LocalContext.current.applicationContext.assets
    val region by props.regionFlow.collectAsStateWithLifecycle()
    val drawn by produceState<DrawnNetwork?>(initialValue = null, map, region) {
        value = withContext(Dispatchers.IO) {
            val live = region
            val geo = SceneGeoFrame.of(live, map.stations)
            val water = if (geo == null || live == null) {
                null
            } else {
                runCatching {
                    assets.open(NETWORK_OVERVIEW_WATER_ASSET).bufferedReader().useLines { lines ->
                        NetworkOverviewWater.at(live.anchorLongitudeE7 / 1e7, live.anchorLatitudeE7 / 1e7, lines)
                    }
                }.getOrNull()
            }
            NetworkOverviewMap.from(map, geo, water)?.let { DrawnNetwork(it, geo) }
        }
    }
    LaunchedEffect(map) { props.onRequestLineStops() }

    var tab by rememberSaveable { mutableIntStateOf(TAB_MAP) }
    val stage = layout.stage
    val places = remember(map) { map.stations.filter { !it.isDepot } }
    val onPickStation: (StationPlace) -> Unit = { station ->
        onStep(
            networkOverviewStep(
                stage,
                NetworkOverviewHit.Station(station.index, station.sceneX.toDouble(), station.sceneZ.toDouble()),
            ),
        )
    }

    // Kept while the lists are looked at; a change of the network's extent shows it whole again.
    val extent = drawn?.network?.region
    val view = remember(extent) {
        extent?.let { mutableStateOf(NetworkOverviewViewport.fit(it, MiniMapSize(0.0, 0.0))) }
    }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        NetworkOverviewHeader(
            stage = stage,
            canResize = layout.canResize,
            onFullChange = props.onFullChange,
            onClose = onClose,
        )
        AlongUnderlineTabs(
            tabs = listOf(
                stringResource(R.string.network_overview_tab_map),
                stringResource(R.string.tool_lines),
                stringResource(R.string.tool_stations),
            ),
            selectedIndex = tab,
            onSelect = { tab = it },
        )
        Column(
            modifier = Modifier.fillMaxWidth().height(layout.bodyHeight),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            val content = Modifier.fillMaxWidth().weight(1f)
            when (tab) {
                TAB_LINES -> NetworkLineList(linesFlow, onOpenLine, content)
                TAB_STATIONS -> NetworkStationList(places, selectedStationIndex, onPickStation, content)
                else -> {
                    val shown = drawn
                    if (shown == null || view == null) {
                        Box(content.background(AlongTheme.colors.surfaceInset, RoundedCornerShape(12.dp)))
                    } else {
                        NetworkMapView(
                            drawn = shown,
                            view = view,
                            props = props,
                            onStep = onStep,
                            stage = stage,
                            regionId = region?.regionId,
                            frameFlow = frameFlow,
                            linesFlow = linesFlow,
                            trainLinesFlow = trainLinesFlow,
                            followedTrainId = followedTrainId,
                            selectedStationIndex = selectedStationIndex,
                            modifier = content,
                        )
                    }
                }
            }
            if (tab != TAB_LINES) {
                places.firstOrNull { it.index == selectedStationIndex }?.let { station ->
                    SelectedStationStrip(station = station, onOpen = { onOpenStation(station.index) })
                }
            }
        }
    }
}

@Composable
private fun NetworkOverviewHeader(
    stage: NetworkOverviewStage,
    canResize: Boolean,
    onFullChange: (Boolean) -> Unit,
    onClose: () -> Unit,
) {
    val c = AlongTheme.colors
    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        // One line, so the header is as tall as its buttons at every font scale.
        Text(
            text = stringResource(R.string.network_overview_title),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f).semantics { heading() },
        )
        if (canResize) {
            val full = stage == NetworkOverviewStage.FULL
            AlongHudIconTile(
                glyph = if (full) AlongGlyph.Shrink else AlongGlyph.Expand,
                contentDescription = stringResource(if (full) R.string.network_overview_to_half else R.string.network_overview_to_full),
                circular = true,
                elevated = false,
                tileSize = 32.dp,
                onClick = { onFullChange(!full) },
            )
        }
        AlongHudIconTile(
            glyph = AlongGlyph.Close,
            contentDescription = stringResource(R.string.action_close),
            circular = true,
            elevated = false,
            tileSize = 32.dp,
            onClick = onClose,
        )
    }
}

@Composable
private fun NetworkMapView(
    drawn: DrawnNetwork,
    view: MutableState<NetworkOverviewViewport>,
    props: NetworkOverviewProps,
    onStep: (NetworkOverviewStep) -> Unit,
    stage: NetworkOverviewStage,
    regionId: String?,
    frameFlow: StateFlow<WorldFrame?>,
    linesFlow: StateFlow<List<LineSummary>>,
    trainLinesFlow: StateFlow<Map<Long, Int>>,
    followedTrainId: Long?,
    selectedStationIndex: Int?,
    modifier: Modifier,
) {
    val c = AlongTheme.colors
    val network = drawn.network
    val linesState = linesFlow.collectAsStateWithLifecycle()
    val stopsState = props.lineStopsFlow.collectAsStateWithLifecycle()
    val linePaths by remember(props.map) {
        derivedStateOf { buildMiniMapLinePaths(linesState.value, stopsState.value, props.map.stations) }
    }
    val lineCount by remember { derivedStateOf { linesState.value.size } }
    val latestStage by rememberUpdatedState(stage)
    val latestStep by rememberUpdatedState(onStep)
    val description = stringResource(R.string.network_overview_map_a11y_fmt, lineCount, network.stations.size)
    val shape = RoundedCornerShape(12.dp)

    BoxWithConstraints(
        modifier = modifier
            .clip(shape)
            .background(c.surfaceInset, shape)
            .border(1.dp, c.borderSubtle, shape),
    ) {
        val room = MiniMapSize(maxWidth.value.toDouble(), maxHeight.value.toDouble())
        // Read only while drawing and by the finger: a pan recomposes nothing.
        val shown = remember(view, room) { derivedStateOf { view.value.resized(room) } }

        NetworkStillLayer(drawn, linePaths) { shown.value }
        NetworkLiveLayer(
            drawn = drawn,
            props = props,
            shown = { shown.value },
            frameFlow = frameFlow,
            linesFlow = linesFlow,
            trainLinesFlow = trainLinesFlow,
            followedTrainId = followedTrainId,
            selected = network.stations.firstOrNull { it.stationIndex == selectedStationIndex },
        )
        Box(
            modifier = Modifier
                .fillMaxSize()
                .semantics { contentDescription = description }
                .pointerInput(drawn, shown) {
                    fun dp(at: Offset) = MiniMapPoint(at.x.toDouble() / density, at.y.toDouble() / density)
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        down.consume()
                        var last = down.position
                        var travelled = Offset.Zero
                        var moving = false
                        while (true) {
                            val event = awaitPointerEvent()
                            val pressed = event.changes.filter { it.pressed }
                            if (pressed.isEmpty()) {
                                event.changes.forEach { it.consume() }
                                if (!moving) {
                                    val frame = frameFlow.value
                                    val trains = if (frame == null) emptyList() else networkOverviewTrains(frame.trains3d, frame.train3dCount)
                                    val hit = NetworkOverviewHitTest.hit(dp(last), shown.value, network.stations, trains)
                                    latestStep(networkOverviewStep(latestStage, hit))
                                }
                                break
                            }
                            last = pressed.first().position
                            var pan = event.calculatePan()
                            if (!moving) {
                                travelled += pan
                                if (pressed.size > 1 || travelled.getDistance() > viewConfiguration.touchSlop) {
                                    moving = true
                                    pan = travelled
                                }
                            }
                            if (moving) {
                                var next = shown.value.panned(pan.x.toDouble() / density, pan.y.toDouble() / density)
                                val centroid = event.calculateCentroid()
                                if (pressed.size > 1 && centroid.isSpecified) {
                                    next = next.zoomed(event.calculateZoom().toDouble(), dp(centroid))
                                }
                                view.value = next
                            }
                            // The panel round the map scrolls; this finger is the map's.
                            event.changes.forEach { it.consume() }
                        }
                    }
                }
                .pointerInput(shown) {
                    awaitPointerEventScope {
                        while (true) {
                            val event = awaitPointerEvent()
                            if (event.type != PointerEventType.Scroll) continue
                            val change = event.changes.firstOrNull() ?: continue
                            val at = MiniMapPoint(change.position.x.toDouble() / density, change.position.y.toDouble() / density)
                            view.value = shown.value.zoomed(1.25.pow(-change.scrollDelta.y.toDouble()), at)
                            change.consume()
                        }
                    }
                },
        )
        // The land and the track are OpenStreetMap's; the whole-screen overview covers the 3D map's own credit.
        Text(
            text = DataSourceCreditsCatalog.map3DCorner(regionId, rememberCreditLanguage()),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel.copy(fontSize = 9.sp),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.align(Alignment.TopStart).padding(horizontal = 8.dp, vertical = 4.dp),
        )
        Row(modifier = Modifier.align(Alignment.BottomEnd)) {
            AlongHudIconTile(
                glyph = AlongGlyph.WholeView,
                contentDescription = stringResource(R.string.network_overview_show_all),
                circular = true,
                tileSize = 36.dp,
                onClick = { view.value = NetworkOverviewViewport.fit(network.region, room) },
            )
            AlongHudIconTile(
                glyph = AlongGlyph.Minus,
                contentDescription = stringResource(R.string.network_overview_zoom_out),
                circular = true,
                tileSize = 36.dp,
                onClick = { view.value = shown.value.zoomed(1 / NETWORK_OVERVIEW_ZOOM_STEP) },
            )
            AlongHudIconTile(
                glyph = AlongGlyph.Plus,
                contentDescription = stringResource(R.string.network_overview_zoom_in),
                circular = true,
                tileSize = 36.dp,
                onClick = { view.value = shown.value.zoomed(NETWORK_OVERVIEW_ZOOM_STEP) },
            )
        }
    }
}

/** The land, track, lines and stations: drawn again only when the view or the network changes, never by a train. */
@Composable
private fun NetworkStillLayer(
    drawn: DrawnNetwork,
    linePaths: List<MiniMapLinePath>,
    shown: () -> NetworkOverviewViewport,
) {
    val c = AlongTheme.colors
    val land = if (c.isDark) LAND_DARK else LAND_LIGHT
    val water = if (c.isDark) WATER_DARK else WATER_LIGHT
    val routes = remember(linePaths, c) {
        linePaths.map { line ->
            val route = Path()
            line.points.forEachIndexed { i, p ->
                if (i == 0) route.moveTo(p.x.toFloat(), p.y.toFloat()) else route.lineTo(p.x.toFloat(), p.y.toFloat())
            }
            route to lineColor(line.colorRgb, c.isDark, c.accentTeal)
        }
    }
    // A layer of its own, so the trains over it do not draw it again.
    Canvas(modifier = Modifier.fillMaxSize().graphicsLayer()) {
        val view = shown()
        val pxPerMetre = (view.scale * density).toFloat()
        val closeUp = view.zoom >= DETAIL_FROM_ZOOM
        fun stroke(width: Float) = Stroke(width * density / pxPerMetre, cap = StrokeCap.Round, join = StrokeJoin.Round)
        withTransform({
            translate(size.width / 2, size.height / 2)
            scale(pxPerMetre, pxPerMetre, Offset.Zero)
            translate(-view.centerX.toFloat(), -view.centerY.toFloat())
        }) {
            drawn.network.land?.let { box ->
                drawRect(land, Offset(box.minX.toFloat(), box.minY.toFloat()), Size(box.width.toFloat(), box.height.toFloat()))
                drawPath(if (closeUp) drawn.water else drawn.coarseWater, water)
            }
            if (closeUp) {
                val seen = view.visible
                for ((piece, box) in drawn.track) {
                    if (box.right < seen.minX || box.left > seen.maxX || box.bottom < seen.minY || box.top > seen.maxY) continue
                    drawPath(piece, c.textTertiary, style = stroke(1.4f))
                }
            } else {
                drawPath(drawn.coarseTrack, c.textTertiary, style = stroke(1.4f))
            }
            for ((route, _) in routes) drawPath(route, c.surfaceHud, alpha = 0.85f, style = stroke(4f))
            for ((route, colour) in routes) drawPath(route, colour, style = stroke(2.4f))
        }
        val dots = ArrayList<Offset>()
        for (station in drawn.network.stations) {
            val at = view.screenPoint(station.x, station.y)
            if (at.x in -8.0..view.size.width + 8 && at.y in -8.0..view.size.height + 8) {
                dots.add(Offset((at.x * density).toFloat(), (at.y * density).toFloat()))
            }
        }
        // A network seen whole has its stations close together; closer in there is room for a bigger dot.
        val dot = (if (view.zoom < 3.0) 5f else 8f) * density
        drawPoints(dots, PointMode.Points, c.badgeStationInk, strokeWidth = dot + 2 * density, cap = StrokeCap.Round)
        drawPoints(dots, PointMode.Points, c.badgeStationGold, strokeWidth = dot, cap = StrokeCap.Round)
    }
}

/** What moves: the trains, where the camera is, and the ring round the selected station. */
@Composable
private fun NetworkLiveLayer(
    drawn: DrawnNetwork,
    props: NetworkOverviewProps,
    shown: () -> NetworkOverviewViewport,
    frameFlow: StateFlow<WorldFrame?>,
    linesFlow: StateFlow<List<LineSummary>>,
    trainLinesFlow: StateFlow<Map<Long, Int>>,
    followedTrainId: Long?,
    selected: NetworkOverviewStation?,
) {
    val c = AlongTheme.colors
    val frame = frameFlow.collectAsStateWithLifecycle()
    val orbit = props.orbitFlow.collectAsStateWithLifecycle()
    val viewport2D = props.viewport2DFlow?.collectAsStateWithLifecycle()
    val lines = linesFlow.collectAsStateWithLifecycle()
    val trainLines = trainLinesFlow.collectAsStateWithLifecycle()
    val colours = remember(c) {
        derivedStateOf { lines.value.associate { it.index to lineColor(it.colorRgb.takeIf { rgb -> rgb >= 0 }, c.isDark, c.accentTeal) } }
    }
    Canvas(modifier = Modifier.fillMaxSize()) {
        val view = shown()
        fun at(x: Double, y: Double): Offset {
            val p = view.screenPoint(x, y)
            return Offset((p.x * density).toFloat(), (p.y * density).toFloat())
        }

        if (viewport2D != null) {
            val area = viewport2D.value
            val geo = drawn.geo
            if (area != null && area.isUsable && geo != null) {
                val corner = at(
                    geo.sceneX(area.centerLongitude - area.halfSpanLongitude),
                    geo.sceneZ(area.centerLatitude + area.halfSpanLatitude),
                )
                val opposite = at(
                    geo.sceneX(area.centerLongitude + area.halfSpanLongitude),
                    geo.sceneZ(area.centerLatitude - area.halfSpanLatitude),
                )
                drawRect(
                    c.accentTeal,
                    corner,
                    Size(opposite.x - corner.x, opposite.y - corner.y),
                    alpha = 0.9f,
                    style = Stroke(1.4.dp.toPx()),
                )
            }
        } else {
            orbit.value
                ?.let { MiniMapCameraPose.fromOrbit(it) }
                ?.let { MiniMapProjection(view.visible, view.size).cameraCone(it) }
                // Only where the camera is in view: at the edge the dot would say it is somewhere it is not.
                ?.takeIf { !it.isApexClamped }
                ?.let { drawCameraCone(it, density, c.accentTeal, c.surfaceHud) }
        }

        if (selected != null) {
            drawCircle(c.accentTeal, 9.dp.toPx(), at(selected.x, selected.y), style = Stroke(2.5.dp.toPx()))
        }

        val live = frame.value
        if (live != null) {
            val stride = GameCoreNative.TRAIN_3D_STRIDE
            val lineOf = trainLines.value
            val colourOf = colours.value
            for (row in 0 until minOf(live.train3dCount, live.trains3d.size / stride)) {
                val x = live.trains3d[row * stride + 1]
                val z = live.trains3d[row * stride + 3]
                if (!x.isFinite() || !z.isFinite()) continue
                val centre = at(x.toDouble(), z.toDouble())
                if (centre.x !in 0f..size.width || centre.y !in 0f..size.height) continue
                val id = trainIdAt(live.trains3d, row)
                val radius = (if (id == followedTrainId) 6.dp else 4.dp).toPx()
                drawCircle(if (c.isDark) c.badgeStationInk else Color.White, radius + 1.5.dp.toPx(), centre)
                drawCircle(colourOf[lineOf[id]] ?: c.accentTeal, radius, centre)
            }
        }
    }
}

private fun lineColor(rgb: Int?, dark: Boolean, fallback: Color): Color =
    rgb?.let { Color(0xFF000000L or miniMapLineDisplayRgb(it, dark).toLong()) } ?: fallback

@Composable
private fun NetworkLineList(
    linesFlow: StateFlow<List<LineSummary>>,
    onOpenLine: (Int) -> Unit,
    modifier: Modifier,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val lines by linesFlow.collectAsStateWithLifecycle()
    if (lines.isEmpty()) {
        NetworkEmptyText(stringResource(R.string.lines_empty_state), modifier)
        return
    }
    LazyColumn(modifier = modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        items(lines, key = { it.index }) { line ->
            NetworkRow(selected = false, clickLabel = stringResource(R.string.network_overview_open_line), onClick = { onOpenLine(line.index) }) {
                AlongLineBadge(
                    code = lineCodeLabel(line),
                    color = if (line.colorRgb >= 0) Color(0xFF000000L or line.colorRgb.toLong()) else c.accentTeal,
                )
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = line.name,
                        color = c.textPrimary,
                        style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                        maxLines = policy.titleMaxLines,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = "${line.stopCount} ${stringResource(R.string.tool_stations)} · " +
                            "${line.activeTrains}/${line.assignedTrains} ${stringResource(R.string.line_metric_trains)}",
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                        maxLines = policy.bodyMaxLines,
                    )
                }
                AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = c.textTertiary, size = 14.dp)
            }
        }
    }
}

@Composable
private fun NetworkStationList(
    stations: List<StationPlace>,
    selectedStationIndex: Int?,
    onPick: (StationPlace) -> Unit,
    modifier: Modifier,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    if (stations.isEmpty()) {
        NetworkEmptyText(stringResource(R.string.stations_empty_state), modifier)
        return
    }
    LazyColumn(modifier = modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        items(stations, key = { it.index }) { station ->
            NetworkRow(
                selected = station.index == selectedStationIndex,
                clickLabel = stringResource(R.string.network_overview_fly_here),
                onClick = { onPick(station) },
            ) {
                StationDot()
                Text(
                    text = station.name,
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                    maxLines = policy.titleMaxLines,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}

/** The station last tapped, by name, and the way to its page. */
@Composable
private fun SelectedStationStrip(station: StationPlace, onOpen: () -> Unit) {
    val c = AlongTheme.colors
    NetworkRow(selected = true, clickLabel = stringResource(R.string.network_overview_open_station), onClick = onOpen) {
        StationDot()
        Text(
            text = station.name,
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = c.accentTeal, size = 16.dp)
    }
}

@Composable
private fun NetworkRow(
    selected: Boolean,
    clickLabel: String,
    onClick: () -> Unit,
    content: @Composable RowScope.() -> Unit,
) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(10.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .clip(shape)
            .background(c.surfaceInset, shape)
            .border(1.dp, if (selected) c.accentTeal else c.divider, shape)
            .semantics { this.selected = selected }
            .clickable(onClickLabel = clickLabel, role = Role.Button, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
        content = content,
    )
}

@Composable
private fun StationDot() {
    val c = AlongTheme.colors
    Box(Modifier.size(12.dp).background(c.badgeStationGold, CircleShape).border(2.dp, c.badgeStationInk, CircleShape))
}

@Composable
private fun NetworkEmptyText(text: String, modifier: Modifier) {
    Box(modifier = modifier) {
        Text(text = text, color = AlongTheme.colors.textTertiary, style = AlongTheme.typography.microLabel)
    }
}
