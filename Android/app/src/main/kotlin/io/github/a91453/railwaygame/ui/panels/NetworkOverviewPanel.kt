package io.github.a91453.railwaygame.ui.panels

import android.app.UiModeManager
import android.content.res.AssetManager
import android.os.Build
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
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.PointMode
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.CATCHMENT_RADIUS_METRES
import io.github.a91453.railwaygame.CameraOrbitalState
import io.github.a91453.railwaygame.CoverageColors
import io.github.a91453.railwaygame.CoverageShare
import io.github.a91453.railwaygame.GameCoreNative
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.MapTileId
import io.github.a91453.railwaygame.MiniMap2DViewport
import io.github.a91453.railwaygame.MiniMapBounds
import io.github.a91453.railwaygame.MiniMapCameraPose
import io.github.a91453.railwaygame.MiniMapLinePath
import io.github.a91453.railwaygame.MiniMapLineStops
import io.github.a91453.railwaygame.MiniMapPoint
import io.github.a91453.railwaygame.MiniMapProjection
import io.github.a91453.railwaygame.MiniMapSize
import io.github.a91453.railwaygame.NETWORK_OVERVIEW_GAP
import io.github.a91453.railwaygame.NETWORK_OVERVIEW_MIN_BODY_DP
import io.github.a91453.railwaygame.NETWORK_OVERVIEW_WATER_ASSET
import io.github.a91453.railwaygame.NETWORK_OVERVIEW_ZOOM_STEP
import io.github.a91453.railwaygame.NetworkAnalysis
import io.github.a91453.railwaygame.NetworkOverviewBackdrop
import io.github.a91453.railwaygame.NetworkOverviewBackdropStyle
import io.github.a91453.railwaygame.NetworkOverviewBackdropTiles
import io.github.a91453.railwaygame.NetworkOverviewHit
import io.github.a91453.railwaygame.NetworkOverviewHitTest
import io.github.a91453.railwaygame.NetworkOverviewLayer
import io.github.a91453.railwaygame.NetworkLayerLabels
import io.github.a91453.railwaygame.NetworkOverviewLayout
import io.github.a91453.railwaygame.NetworkOverviewLineLink
import io.github.a91453.railwaygame.NetworkOverviewMap
import io.github.a91453.railwaygame.NetworkOverviewPlace
import io.github.a91453.railwaygame.NetworkOverviewPlaceNames
import io.github.a91453.railwaygame.NetworkOverviewStage
import io.github.a91453.railwaygame.NetworkOverviewStation
import io.github.a91453.railwaygame.NetworkOverviewStep
import io.github.a91453.railwaygame.NetworkOverviewViewport
import io.github.a91453.railwaygame.NetworkOverviewWater
import io.github.a91453.railwaygame.OverviewRoad
import io.github.a91453.railwaygame.PassengerLoadColors
import io.github.a91453.railwaygame.PlacedPopulation
import io.github.a91453.railwaygame.PmtilesArchive
import io.github.a91453.railwaygame.PopulationColors
import io.github.a91453.railwaygame.PopulationGrid
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.RegionalBasemapMap
import io.github.a91453.railwaygame.RegionalBasemapPackLocator
import io.github.a91453.railwaygame.RegionalBasemapStorage
import io.github.a91453.railwaygame.SceneGeoFrame
import io.github.a91453.railwaygame.SectionLoad
import io.github.a91453.railwaygame.StationPlace
import io.github.a91453.railwaygame.WorldFrame
import io.github.a91453.railwaygame.WorldMap
import io.github.a91453.railwaygame.WorldRegionInfo
import io.github.a91453.railwaygame.buildMiniMapLinePaths
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import io.github.a91453.railwaygame.lineCodeLabel
import io.github.a91453.railwaygame.loadStroke
import io.github.a91453.railwaygame.miniMapLineDisplayRgb
import io.github.a91453.railwaygame.networkOverviewMapFills
import io.github.a91453.railwaygame.networkOverviewStep
import io.github.a91453.railwaygame.networkOverviewTrains
import io.github.a91453.railwaygame.plannedFontScale
import io.github.a91453.railwaygame.thinnedPolyline
import io.github.a91453.railwaygame.trainIdAt
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.AlongLineBadge
import io.github.a91453.railwaygame.ui.components.AlongTouchTargetBox
import io.github.a91453.railwaygame.ui.components.AlongUnderlineTabs
import io.github.a91453.railwaygame.ui.components.drawCameraCone
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import java.io.File
import java.nio.channels.FileChannel
import java.nio.file.StandardOpenOption
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.withContext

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
    /** Decision 1950: the layer the player chose to see, `null` for none. */
    val layer: NetworkOverviewLayer?,
    val onLayerChange: (NetworkOverviewLayer?) -> Unit,
    /** What the running game says for the layer, and which layer to read for (`null`: none). */
    val analysisFlow: StateFlow<NetworkAnalysis>,
    val onReadLayer: (NetworkOverviewLayer?) -> Unit,
    /** Decision 1970: the line shown alone, by its own id, `null` for all of them. */
    val focusedLineId: Long? = null,
    val onFocusLine: (Long?) -> Unit = {},
    /** Opens the page of the line shown alone. */
    val onOpenFocusedLine: () -> Unit = {},
    /** Decision 2012: where the downloaded base maps are, and a number that goes up when they change. */
    val basemapPackRoot: File? = null,
    /** Decision 2232: optional Play Asset Delivery unpacked base map roots, tried before [basemapPackRoot]. */
    val basemapExternalRoots: Map<String, File> = emptyMap(),
    val basemapReloadToken: Int = 0,
)

private const val TAB_MAP = 0
private const val TAB_LINES = 1
private const val TAB_STATIONS = 2

/** The credit's letters in the map's top corner. */
private const val CREDIT_SP = 9

/** Decision 1950: a stretch of track in the passenger load layer, dp: its width, wider past full, and how far off the middle. */
private const val LOAD_WIDTH_DP = 3.0
private const val LOAD_OVER_WIDTH_DP = 4.5
private const val LOAD_OFFSET_DP = 2.6

/** Decision 1970: how much of the other lines shows beside the one shown alone (iOS's). */
private const val UNFOCUSED_ALPHA = 0.3f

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

/** Decision 2012: a tile of the backdrop with its paths built, off the main thread, in the units of its own points. */
private class DrawnTile(tile: NetworkOverviewBackdrop.Tile) {
    val squares: List<Rect> = tile.squares.map { (left, top, side) -> Rect(left, top, left + side, top + side) }
    val water: Path = path(tile.water, isClosed = true)
    val coast: Path = path(tile.coast)
    val rivers: Path = path(tile.rivers)
    val roads: List<Pair<OverviewRoad, Path>> = OverviewRoad.entries.mapNotNull { road -> tile.roads[road]?.let { road to path(it) } }
    val places: List<NetworkOverviewPlace> = tile.places

    private fun path(lines: List<FloatArray>, isClosed: Boolean = false): Path = Path().apply {
        for (line in lines) {
            moveTo(line[0], line[1])
            for (i in 2 until line.size step 2) lineTo(line[i], line[i + 1])
            if (isClosed) close()
        }
    }
}

/** Decision 2012: the real place under the network, and what is read of it; read and drawn on the main thread, filled from others. */
private class DrawnBackdrop(val backdrop: NetworkOverviewBackdrop) {
    private val tiles = NetworkOverviewBackdropTiles<DrawnTile>(backdrop.wholeMap)

    /** Goes up with each tile read, so what draws them draws again. */
    private var revision by mutableIntStateOf(0)

    /** Reads those of [wanted] not read yet; one begun is finished and kept, though the view has moved on. */
    suspend fun read(wanted: List<MapTileId>) {
        for (id in wanted) {
            currentCoroutineContext().ensureActive()
            if (tiles.has(id)) continue
            val (tile, drawing) = withContext(NonCancellable + Dispatchers.Default) { backdrop.read(id).let { it to DrawnTile(it) } }
            tiles.keep(tile, drawing, shown = wanted)
            revision += 1
        }
    }

    fun ground(view: NetworkOverviewViewport): DrawnGround {
        val wanted = backdrop.tiles(view)
        return DrawnGround(if (revision == 0) emptyList() else tiles.pieces(wanted), backdrop.holds(view) && tiles.covers(wanted))
    }
}

/** What to draw of the backdrop in a view, and whether nothing else is needed under it. */
private data class DrawnGround(val pieces: List<NetworkOverviewBackdropTiles.Piece<DrawnTile>>, val isWhole: Boolean)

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
    val people = remember(drawn?.geo?.originKey, region?.regionId) { PopulationSource(assets, region?.regionId, drawn?.geo) }
    val backdrop = rememberBackdrop(
        people,
        region,
        drawn?.network?.land,
        props.basemapPackRoot,
        props.basemapReloadToken,
        props.basemapExternalRoots,
    )

    var tab by rememberSaveable { mutableIntStateOf(TAB_MAP) }
    // Decision 1950: read only while the layer can be seen.
    val readFor = props.layer.takeIf { tab == TAB_MAP }
    val onReadLayer by rememberUpdatedState(props.onReadLayer)
    LaunchedEffect(readFor) { onReadLayer(readFor) }
    DisposableEffect(Unit) { onDispose { onReadLayer(null) } }
    val population = rememberPopulation(drawn, people, wanted = props.layer?.needsPopulation == true)
    val fills = networkOverviewMapFills(layout.bodyHeight, LocalDensity.current.fontScale)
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
    // Decision 1970: the line [view] was last framed for, so coming back from a list does not undo a pan.
    val framedFor = remember(extent) { mutableStateOf<Long?>(null) }
    val linesState = linesFlow.collectAsStateWithLifecycle()
    val stopsState = props.lineStopsFlow.collectAsStateWithLifecycle()
    val linePaths = remember(map) {
        derivedStateOf { buildMiniMapLinePaths(linesState.value, stopsState.value, map.stations) }
    }
    // Opened from a line's page, or a line picked in the list: on the map.
    LaunchedEffect(props.focusedLineId) { if (props.focusedLineId != null) tab = TAB_MAP }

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
        val fixed = tab != TAB_MAP || fills
        Column(
            modifier = Modifier.fillMaxWidth().then(if (fixed) Modifier.height(layout.bodyHeight) else Modifier),
            verticalArrangement = Arrangement.spacedBy(NETWORK_OVERVIEW_GAP),
        ) {
            val content = Modifier.fillMaxWidth().then(if (fixed) Modifier.weight(1f) else Modifier.height(NETWORK_OVERVIEW_MIN_BODY_DP))
            when (tab) {
                TAB_LINES -> NetworkLineList(
                    linesFlow = linesFlow,
                    linePaths = linePaths.value,
                    focusedLineId = props.focusedLineId,
                    onFocusLine = { id ->
                        props.onFocusLine(id)
                        tab = TAB_MAP
                    },
                    onOpenLine = onOpenLine,
                    modifier = content,
                )
                TAB_STATIONS -> NetworkStationList(places, selectedStationIndex, onPickStation, content)
                else -> {
                    val shown = drawn
                    val analysis by props.analysisFlow.collectAsStateWithLifecycle()
                    val reached = remember(shown, analysis.closedStations) {
                        analysis.closedStations?.let { closed ->
                            shown?.network?.stations?.filter { it.stationIndex !in closed }?.map { MiniMapPoint(it.x, it.y) }
                        }
                    }
                    NetworkLayerButtons(shown = props.layer, onLayerChange = props.onLayerChange)
                    if (shown == null || view == null) {
                        Box(content.background(AlongTheme.colors.surfaceInset, RoundedCornerShape(12.dp)))
                    } else {
                        NetworkMapView(
                            drawn = shown,
                            view = view,
                            framedFor = framedFor,
                            linePathsState = linePaths,
                            props = props,
                            onStep = onStep,
                            stage = stage,
                            regionId = region?.regionId,
                            frameFlow = frameFlow,
                            linesFlow = linesFlow,
                            trainLinesFlow = trainLinesFlow,
                            followedTrainId = followedTrainId,
                            selectedStationIndex = selectedStationIndex,
                            population = population?.placed,
                            backdrop = backdrop,
                            reached = reached,
                            loads = analysis.loads,
                            modifier = content,
                        )
                    }
                    props.layer?.let { NetworkLayerKey(it, population, reached, analysis.loads) }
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
    framedFor: MutableState<Long?>,
    linePathsState: State<List<MiniMapLinePath>>,
    props: NetworkOverviewProps,
    onStep: (NetworkOverviewStep) -> Unit,
    stage: NetworkOverviewStage,
    regionId: String?,
    frameFlow: StateFlow<WorldFrame?>,
    linesFlow: StateFlow<List<LineSummary>>,
    trainLinesFlow: StateFlow<Map<Long, Int>>,
    followedTrainId: Long?,
    selectedStationIndex: Int?,
    population: PlacedPopulation?,
    backdrop: DrawnBackdrop?,
    reached: List<MiniMapPoint>?,
    loads: List<SectionLoad>,
    modifier: Modifier,
) {
    val c = AlongTheme.colors
    val network = drawn.network
    val linesState = linesFlow.collectAsStateWithLifecycle()
    val linePaths by linePathsState
    val lineCount by remember { derivedStateOf { linesState.value.size } }
    // Decision 1970: the line shown alone, once its stops are read; none for one that is gone or has fewer than two.
    val focusedPath = props.focusedLineId?.let { id -> linePaths.firstOrNull { it.lineId == id } }
    val focusedName by remember(props.focusedLineId) {
        derivedStateOf { linesState.value.firstOrNull { it.id == props.focusedLineId }?.name }
    }
    val latestStage by rememberUpdatedState(stage)
    val latestStep by rememberUpdatedState(onStep)
    val description = listOfNotNull(
        stringResource(
            R.string.network_overview_map_a11y_fmt,
            pluralStringResource(R.plurals.network_overview_map_lines_fmt, lineCount, lineCount),
            pluralStringResource(R.plurals.network_overview_map_stations_fmt, network.stations.size, network.stations.size),
        ),
        props.layer?.let { stringResource(R.string.network_overview_map_layer_a11y_fmt, stringResource(layerName(it))) },
        focusedName?.takeIf { focusedPath != null }?.let { stringResource(R.string.network_overview_map_line_a11y_fmt, it) },
    ).joinToString(" ")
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
        val focusedBounds = remember(focusedPath) { NetworkOverviewLineLink.bounds(focusedPath) }
        LaunchedEffect(props.focusedLineId, focusedBounds == null, view) {
            if (framedFor.value == props.focusedLineId) return@LaunchedEffect
            // Its stops may still be on their way; every line again is the whole network.
            view.value = if (props.focusedLineId == null) {
                NetworkOverviewViewport.fit(network.region, room)
            } else {
                shown.value.showing(focusedBounds ?: return@LaunchedEffect)
            }
            framedFor.value = props.focusedLineId
        }

        val layer = props.layer
        val isStrong = rememberIsStrongContrast()
        val style = remember(c.isDark, layer != null, isStrong) { NetworkOverviewBackdropStyle(c.isDark, isQuiet = layer != null, isStrong) }
        // Decision 2012: the whole map's few tiles first, then those of each place looked at.
        LaunchedEffect(backdrop, shown) {
            if (backdrop == null) return@LaunchedEffect
            backdrop.read(backdrop.backdrop.wholeMap)
            snapshotFlow { backdrop.backdrop.tiles(shown.value) }.collectLatest { backdrop.read(it) }
        }
        // Read only while drawing; the same tiles are the same answer, so a pan sorts no names again.
        val ground = remember(backdrop, shown) { derivedStateOf { backdrop?.ground(shown.value) } }
        NetworkGroundLayer(drawn, backdrop?.backdrop, { ground.value }, style) { shown.value }
        if (population != null && layer?.needsPopulation == true) {
            NetworkTileLayer(population, layer, reached.orEmpty()) { shown.value }
        }
        if (backdrop != null) {
            NetworkPlaceNamesLayer(backdrop.backdrop, ground, network.stations, style, isQuiet = layer != null) { shown.value }
        }
        NetworkStillLayer(drawn, linePaths, loads.takeIf { layer == NetworkOverviewLayer.PASSENGER_LOAD }, focusedPath?.lineId) { shown.value }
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
        Column(modifier = Modifier.align(Alignment.TopStart)) {
            Text(
                text = DataSourceCreditsCatalog.networkOverviewCorner(regionId, rememberCreditLanguage(), hasBaseMap = backdrop != null),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel.copy(fontSize = CREDIT_SP.sp),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
            )
            val name = focusedName
            if (focusedPath != null && name != null) {
                FocusedLineChips(
                    name = name,
                    onShowAll = { props.onFocusLine(null) },
                    onDetails = props.onOpenFocusedLine,
                )
            }
        }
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

/**
 * Decision 1970: the line shown alone. Its name is the way back to every line,
 * "Details" the way to its page; one under the other where a row has no room.
 */
@Composable
private fun FocusedLineChips(name: String, onShowAll: () -> Unit, onDetails: () -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(999.dp)
    val capsule = Modifier
        .clip(shape)
        .background(c.surfaceHud, shape)
        .border(1.dp, c.borderStrong, shape)
        .padding(horizontal = 12.dp, vertical = 7.dp)
    FlowRow(
        modifier = Modifier.padding(horizontal = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(NETWORK_OVERVIEW_GAP),
    ) {
        AlongTouchTargetBox(onClick = onShowAll, onClickLabel = stringResource(R.string.network_overview_show_every_line)) {
            Row(modifier = capsule, horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = name,
                    color = c.textPrimary,
                    style = AlongTheme.typography.chipLabel,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                AlongGlyphIcon(glyph = AlongGlyph.Close, tint = c.textSecondary, size = 10.dp)
            }
        }
        val details = stringResource(R.string.network_overview_line_details_a11y_fmt, name)
        AlongTouchTargetBox(
            onClick = onDetails,
            modifier = Modifier.semantics(mergeDescendants = true) { contentDescription = details },
        ) {
            Row(modifier = capsule, horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = stringResource(R.string.network_overview_line_details),
                    color = c.textPrimary,
                    style = AlongTheme.typography.chipLabel,
                    maxLines = 1,
                    softWrap = false,
                    modifier = Modifier.clearAndSetSemantics {},
                )
                AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = c.textSecondary, size = 12.dp)
            }
        }
    }
}

/** Draws in scene metres: what [view] shows of them, over the whole canvas. */
private inline fun DrawScope.inScene(view: NetworkOverviewViewport, draw: DrawScope.(pxPerMetre: Float) -> Unit) {
    val pxPerMetre = (view.scale * density).toFloat()
    withTransform({
        translate(size.width / 2, size.height / 2)
        scale(pxPerMetre, pxPerMetre, Offset.Zero)
        translate(-view.centerX.toFloat(), -view.centerY.toFloat())
    }) { draw(pxPerMetre) }
}

/**
 * The land and the water, under everything: the app's own outline of the map
 * and over it, decision 2012, the base map's tiles, with the main roads. The
 * outline is left out where the tiles cover all there is to see.
 */
@Composable
private fun NetworkGroundLayer(
    drawn: DrawnNetwork,
    backdrop: NetworkOverviewBackdrop?,
    ground: () -> DrawnGround?,
    style: NetworkOverviewBackdropStyle,
    shown: () -> NetworkOverviewViewport,
) {
    Canvas(modifier = Modifier.fillMaxSize().graphicsLayer()) {
        val view = shown()
        val tiles = ground()
        if (tiles?.isWhole != true) {
            inScene(view) {
                drawn.network.land?.let { box ->
                    drawRect(rgbColor(style.land), Offset(box.minX.toFloat(), box.minY.toFloat()), Size(box.width.toFloat(), box.height.toFloat()))
                    drawPath(if (view.zoom >= DETAIL_FROM_ZOOM) drawn.water else drawn.coarseWater, rgbColor(style.water))
                }
            }
        }
        if (backdrop != null && tiles != null) {
            // Past where it is known the base map calls everything sea.
            val from = view.screenPoint(backdrop.region.minX, backdrop.region.minY)
            val to = view.screenPoint(backdrop.region.maxX, backdrop.region.maxY)
            clipRect((from.x * density).toFloat(), (from.y * density).toFloat(), (to.x * density).toFloat(), (to.y * density).toFloat()) {
                drawTiles(tiles.pieces, backdrop, style, view)
            }
        }
    }
}

/** Level by level, the largest tiles first; of one level each kind whole before the next, so no tile's land hides its neighbour's roads. */
private fun DrawScope.drawTiles(
    pieces: List<NetworkOverviewBackdropTiles.Piece<DrawnTile>>,
    backdrop: NetworkOverviewBackdrop,
    style: NetworkOverviewBackdropStyle,
    view: NetworkOverviewViewport,
) {
    for ((zoom, level) in pieces.groupBy { it.id.zoom }) {
        fun each(draw: DrawScope.(tile: DrawnTile, pxPerUnit: Float) -> Unit) {
            for (piece in level) {
                val area = backdrop.area(piece.id)
                val corner = view.screenPoint(area.minX, area.minY).let { Offset((it.x * density).toFloat(), (it.y * density).toFloat()) }
                val pxPerUnit = (area.width * view.scale * density / NetworkOverviewBackdrop.Tile.SIDE).toFloat()
                withTransform({
                    translate(corner.x, corner.y)
                    scale(pxPerUnit, pxPerUnit, Offset.Zero)
                }) { draw(piece.drawing, pxPerUnit) }
            }
        }
        fun stroke(widthDp: Double, pxPerUnit: Float) =
            Stroke((widthDp * density / pxPerUnit).toFloat(), cap = StrokeCap.Round, join = StrokeJoin.Round)

        for (piece in level) {
            val area = backdrop.area(piece.id)
            val perUnit = area.width / NetworkOverviewBackdrop.Tile.SIDE
            // Whole pixels, so neighbours neither overlap nor leave a line between them.
            fun x(at: Float) = (view.screenPoint(area.minX + at * perUnit, 0.0).x * density).roundToInt().toFloat()
            fun y(at: Float) = (view.screenPoint(0.0, area.minY + at * perUnit).y * density).roundToInt().toFloat()
            for (square in piece.drawing.squares) {
                val left = x(square.left)
                val top = y(square.top)
                drawRect(rgbColor(style.land), Offset(left, top), Size(x(square.right) - left, y(square.bottom) - top))
            }
        }
        each { tile, _ -> drawPath(tile.water, rgbColor(style.water)) }
        each { tile, px -> drawPath(tile.coast, rgbColor(style.coast), style = stroke(style.coastWidthDp, px)) }
        each { tile, px -> drawPath(tile.rivers, rgbColor(style.water), style = stroke(NetworkOverviewBackdropStyle.riverWidthDp(zoom), px)) }
        for (road in OverviewRoad.entries) {
            each { tile, px ->
                for ((kind, path) in tile.roads) {
                    if (kind == road) drawPath(path, rgbColor(style.color(road)), style = stroke(NetworkOverviewBackdropStyle.widthDp(road, zoom), px))
                }
            }
        }
    }
}

/** Decision 2012: the towns' names, over the land and a layer and under the track. TalkBack has the stations' list for finding a place. */
@Composable
private fun NetworkPlaceNamesLayer(
    backdrop: NetworkOverviewBackdrop,
    ground: State<DrawnGround?>,
    stations: List<NetworkOverviewStation>,
    style: NetworkOverviewBackdropStyle,
    isQuiet: Boolean,
    shown: () -> NetworkOverviewViewport,
) {
    val language = rememberCreditLanguage()
    val textScale = plannedFontScale(LocalDensity.current.fontScale).toDouble()
    val ranked = remember(backdrop, ground) {
        derivedStateOf { NetworkOverviewPlaceNames.ranked(ground.value?.pieces.orEmpty(), backdrop) { it.places } }
    }
    val measurer = rememberTextMeasurer(cacheSize = NAMES_MEASURED)
    Canvas(modifier = Modifier.fillMaxSize().graphicsLayer()) {
        val view = shown()
        // The credit's line: text on text can be read by no one.
        val credit = MiniMapBounds(0.0, 0.0, view.size.width, CREDIT_SP * 1.4 * textScale + 8)
        val labels = NetworkOverviewPlaceNames.labels(ranked.value, stations, view, isQuiet, language, textScale, listOf(credit))
        for (label in labels) {
            val isLarge = label.kind <= NetworkOverviewPlace.Kind.COUNTY
            val text = measurer.measure(
                label.name,
                TextStyle(fontSize = label.size.dp.toSp(), fontWeight = if (isLarge) FontWeight.SemiBold else FontWeight.Normal),
                softWrap = false,
                maxLines = 1,
            )
            val middle = Offset((label.point.x * density).toFloat(), (label.point.y * density).toFloat())
            drawText(text, rgbColor(style.name), middle - Offset(text.size.width / 2f, text.size.height / 2f))
        }
    }
}

/** How many names stay measured: those in view and as many again as a drag brings. */
private const val NAMES_MEASURED = 64

/** Whether the player has asked Android for more contrast; before Android 14 there is no such setting. */
@Composable
private fun rememberIsStrongContrast(): Boolean {
    val context = LocalContext.current
    return remember(context, LocalConfiguration.current) {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            NetworkOverviewBackdropStyle.isStrong(context.getSystemService(UiModeManager::class.java)?.contrast ?: 0f)
    }
}

/** The files a map's backdrop is read from. Equal ones are the very same: [addresses] tell a file from one put in its place. */
private data class BackdropFiles(val isBundled: Boolean, val files: List<File>, val addresses: List<String>)

/**
 * Decision 2012: the real place under the network, from the 2D base map the
 * device has of this very map; `null` until it is open, and for a map without
 * one. Opened again only for another world or for other files.
 */
@Composable
private fun rememberBackdrop(
    people: PopulationSource,
    region: WorldRegionInfo?,
    /** Where the base map is known ([NetworkOverviewMap.land]). */
    known: MiniMapBounds?,
    packRoot: File?,
    reloadToken: Int,
    externalRoots: Map<String, File> = emptyMap(),
): DrawnBackdrop? {
    val assets = LocalContext.current.applicationContext.assets
    val latestExternalRoots by rememberUpdatedState(externalRoots)
    val files by produceState<BackdropFiles?>(null, region?.regionId, packRoot, reloadToken) {
        value = withContext(Dispatchers.IO) {
            val found = RegionalBasemapPackLocator.basemapFiles(region?.regionId, packRoot, latestExternalRoots)
            BackdropFiles(
                isBundled = RegionalBasemapMap.of(region?.regionId)?.isBundledInApk == true,
                files = found,
                addresses = found.map(RegionalBasemapPackLocator::pmtilesVersionUrl),
            )
        }
    }
    val opened = remember(people, files) { mutableStateOf<DrawnBackdrop?>(null) }
    LaunchedEffect(opened) {
        val from = files ?: return@LaunchedEffect
        val geo = people.geo ?: return@LaunchedEffect
        val within = known ?: return@LaunchedEffect
        opened.value = withContext(Dispatchers.IO) {
            val archives = if (from.isBundled) {
                listOfNotNull(runCatching { assets.mapArchive(RegionalBasemapStorage.BUNDLED_BASEMAP_ASSET) }.getOrNull())
            } else {
                from.files.mapNotNull { runCatching { it.mapArchive() }.getOrNull() }
            }
            runCatching {
                NetworkOverviewBackdrop.open(archives, geo, within, isJapan = region?.isJapan == true) { at ->
                    people.placed?.let { NetworkOverviewPlace.peopleNear(at, it) } ?: 0L
                }
            }.getOrNull()?.let(::DrawnBackdrop)
        }
    }
    return opened.value
}

/** The archive, mapped read-only: a tile's bytes are read when it is, and a file replaced meanwhile stays whole for who has it open. */
private fun File.mapArchive(): PmtilesArchive =
    FileChannel.open(toPath(), StandardOpenOption.READ).use { PmtilesArchive(it.map(FileChannel.MapMode.READ_ONLY, 0, it.size())) }

/** As [File.mapArchive], of an asset the APK stores as it is. */
private fun AssetManager.mapArchive(path: String): PmtilesArchive =
    openFd(path).use { asset ->
        asset.createInputStream().use { PmtilesArchive(it.channel.map(FileChannel.MapMode.READ_ONLY, asset.startOffset, asset.length)) }
    }

/**
 * The track, lines and stations: drawn again only when the view or the
 * network changes, never by a train. With [loads] (decision 1950) the lines
 * step back and each stretch has the colour of how full its trains are, the
 * two ways side by side. Line [focused] (decision 1970) is over the others,
 * which are faint.
 */
@Composable
private fun NetworkStillLayer(
    drawn: DrawnNetwork,
    linePaths: List<MiniMapLinePath>,
    loads: List<SectionLoad>?,
    focused: Long?,
    shown: () -> NetworkOverviewViewport,
) {
    val c = AlongTheme.colors
    val routes = remember(linePaths, c) {
        linePaths.map { line ->
            val route = Path()
            line.points.forEachIndexed { i, p ->
                if (i == 0) route.moveTo(p.x.toFloat(), p.y.toFloat()) else route.lineTo(p.x.toFloat(), p.y.toFloat())
            }
            Triple(line.lineId, route, lineColor(line.colorRgb, c.isDark, c.accentTeal))
        }
    }
    val alone = routes.firstOrNull { it.first == focused }
    val rest = if (alone == null) 1f else UNFOCUSED_ALPHA
    val places = remember(drawn) { drawn.network.stations.associateBy { it.stationIndex } }
    // A layer of its own, so the trains over it do not draw it again.
    Canvas(modifier = Modifier.fillMaxSize().graphicsLayer()) {
        val view = shown()
        val closeUp = view.zoom >= DETAIL_FROM_ZOOM
        inScene(view) { pxPerMetre ->
            fun stroke(width: Float) = Stroke(width * density / pxPerMetre, cap = StrokeCap.Round, join = StrokeJoin.Round)
            if (closeUp) {
                val seen = view.visible
                for ((piece, box) in drawn.track) {
                    if (box.right < seen.minX || box.left > seen.maxX || box.bottom < seen.minY || box.top > seen.maxY) continue
                    drawPath(piece, c.textTertiary, style = stroke(1.4f))
                }
            } else {
                drawPath(drawn.coarseTrack, c.textTertiary, style = stroke(1.4f))
            }
            if (loads == null) {
                for ((_, route, _) in routes) drawPath(route, c.surfaceHud, alpha = 0.85f * rest, style = stroke(4f))
                for ((_, route, colour) in routes) drawPath(route, colour, alpha = rest, style = stroke(2.4f))
            } else {
                for ((_, route, _) in routes) drawPath(route, c.textTertiary, style = stroke(1.4f))
            }
            alone?.let { (_, route, colour) ->
                drawPath(route, c.surfaceHud, style = stroke(5.4f))
                drawPath(route, colour, style = stroke(3.4f))
            }
        }
        if (loads != null) drawLoads(loads, places, view, casing = c.textSecondary)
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

/** Each stretch between two stops, beside the one the other way: pale to dark as its trains fill, wider and red past full. */
private fun DrawScope.drawLoads(
    loads: List<SectionLoad>,
    places: Map<Int, NetworkOverviewStation>,
    view: NetworkOverviewViewport,
    casing: Color,
) {
    val strokes = loads.mapNotNull { load ->
        val from = places[load.fromStation] ?: return@mapNotNull null
        val to = places[load.toStation] ?: return@mapNotNull null
        val a = view.screenPoint(from.x, from.y)
        val b = view.screenPoint(to.x, to.y)
        val margin = LOAD_OFFSET_DP + LOAD_OVER_WIDTH_DP
        if (maxOf(a.x, b.x) < -margin || minOf(a.x, b.x) > view.size.width + margin) return@mapNotNull null
        if (maxOf(a.y, b.y) < -margin || minOf(a.y, b.y) > view.size.height + margin) return@mapNotNull null
        load to loadStroke(a.x, a.y, b.x, b.y, LOAD_OFFSET_DP)
    }
    fun draw(colour: (SectionLoad) -> Color, more: Double) {
        for ((load, line) in strokes) {
            val width = (if (load.isOver) LOAD_OVER_WIDTH_DP else LOAD_WIDTH_DP) + more
            drawLine(
                colour(load),
                Offset((line.startX * density).toFloat(), (line.startY * density).toFloat()),
                Offset((line.endX * density).toFloat(), (line.endY * density).toFloat()),
                strokeWidth = (width * density).toFloat(),
                cap = StrokeCap.Round,
            )
        }
    }
    draw({ casing }, more = 1.6)
    draw({ rgbColor(PassengerLoadColors.rgb(it.permille)) }, more = 0.0)
}

/** Decision 1950: who lives where, or whom the stations reach, in tiles over the land and under the track. */
@Composable
private fun NetworkTileLayer(
    population: PlacedPopulation,
    layer: NetworkOverviewLayer,
    reached: List<MiniMapPoint>,
    shown: () -> NetworkOverviewViewport,
) {
    val bands = remember { List(PopulationColors.BANDS) { rgbColor(PopulationColors.bandRgb(it)) } }
    val coverage = layer == NetworkOverviewLayer.COVERAGE
    val opacity = if (coverage) CoverageColors.OPACITY else PopulationColors.OPACITY
    // Drawn whole on its own, then laid over the land: the blending below is among the layer's own colours.
    val whole = Modifier.fillMaxSize().graphicsLayer {
        alpha = opacity
        compositingStrategy = CompositingStrategy.Offscreen
    }
    Canvas(modifier = whole) {
        val view = shown()
        val seen = view.visible
        val level = population.level(view.scale)
        fun x(at: Double) = ((size.width / 2 + (at - view.centerX) * view.scale * density)).roundToInt().toFloat()
        fun y(at: Double) = ((size.height / 2 + (at - view.centerY) * view.scale * density)).roundToInt().toFloat()
        population.forEachTile(level, seen) { index, minX, minY, maxX, maxY ->
            val people = level.people[index]
            val colour = when {
                coverage -> rgbColor(CoverageColors.UNCOVERED_RGB)
                people > 0 -> bands[population.grid.band(people, level.size)]
                else -> return@forEachTile
            }
            // Whole pixels, so neighbours neither overlap nor leave a line between them.
            drawRect(colour, Offset(x(minX), y(minY)), Size(x(maxX) - x(minX), y(maxY) - y(minY)))
        }
        if (coverage) {
            val radius = CATCHMENT_RADIUS_METRES
            val near = reached.filter {
                it.x + radius > seen.minX && it.x - radius < seen.maxX && it.y + radius > seen.minY && it.y - radius < seen.maxY
            }.map { view.screenPoint(it.x, it.y) }.map { Offset((it.x * density).toFloat(), (it.y * density).toFloat()) }
            val reach = (radius * view.scale * density).toFloat()
            // First on the tiles alone, then under them, where no one is.
            for (at in near) drawCircle(rgbColor(CoverageColors.COVERED_RGB), reach, at, blendMode = BlendMode.SrcAtop)
            for (at in near) drawCircle(rgbColor(CoverageColors.COVERED_EMPTY_RGB), reach, at, blendMode = BlendMode.DstOver)
        }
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
    rgb?.let { rgbColor(miniMapLineDisplayRgb(it, dark)) } ?: fallback

private fun rgbColor(rgb: Int): Color = Color(0xFF000000L or rgb.toLong())

/** The map's people as far as they are known: [placed] is `null` for a map without a grid. */
private class PopulationState(val drawn: DrawnNetwork, val placed: PlacedPopulation?)

/** One map's population grid, read once, the first time it is asked for; not on the main thread. */
private class PopulationSource(assets: AssetManager, regionId: String?, val geo: SceneGeoFrame?) {
    val placed: PlacedPopulation? by lazy {
        val id = regionId ?: return@lazy null
        val frame = geo ?: return@lazy null
        runCatching { assets.open(PopulationGrid.assetPath(id)).use { PlacedPopulation(PopulationGrid.read(it), frame) } }.getOrNull()
    }
}

/** The map's population grid, for a layer drawn from it; `null` until it is read. */
@Composable
private fun rememberPopulation(drawn: DrawnNetwork?, people: PopulationSource, wanted: Boolean): PopulationState? {
    val state = remember { mutableStateOf<PopulationState?>(null) }
    LaunchedEffect(drawn, people, wanted) {
        if (drawn == null || !wanted || state.value?.drawn === drawn) return@LaunchedEffect
        state.value = PopulationState(drawn, withContext(Dispatchers.IO) { people.placed })
    }
    return state.value.takeIf { it?.drawn === drawn }
}

private fun layerName(layer: NetworkOverviewLayer): Int = when (layer) {
    NetworkOverviewLayer.POPULATION -> R.string.network_overview_layer_population
    NetworkOverviewLayer.PASSENGER_LOAD -> R.string.network_overview_layer_load
    NetworkOverviewLayer.COVERAGE -> R.string.network_overview_layer_coverage
}

private fun layerDescription(layer: NetworkOverviewLayer): Int = when (layer) {
    NetworkOverviewLayer.POPULATION -> R.string.network_overview_layer_population_a11y
    NetworkOverviewLayer.PASSENGER_LOAD -> R.string.network_overview_layer_load_a11y
    NetworkOverviewLayer.COVERAGE -> R.string.network_overview_layer_coverage_a11y
}

private fun layerGlyph(layer: NetworkOverviewLayer): AlongGlyph = when (layer) {
    NetworkOverviewLayer.POPULATION -> AlongGlyph.People
    NetworkOverviewLayer.PASSENGER_LOAD -> AlongGlyph.Train
    NetworkOverviewLayer.COVERAGE -> AlongGlyph.Target
}

/** [this] with its text at [scale]; as it is at its own, where large text may not grow evenly. */
private fun Density.atFontScale(scale: Float): Density = if (scale == fontScale) this else Density(density, scale)

/** Decision 1970: the largest names that fit whole in the panel's row, measured as they are drawn; else the pictures. */
@Composable
private fun rememberLayerLabels(room: Dp): NetworkLayerLabels {
    val names = NetworkOverviewLayer.entries.map { stringResource(layerName(it)) }
    val density = LocalDensity.current
    val style = AlongTheme.typography.chipLabel
    val measurer = rememberTextMeasurer()
    return remember(names, density, style, measurer, room) {
        NetworkLayerLabels.fitting(room, density.fontScale) { scale ->
            val at = density.atFontScale(scale)
            names.map { name ->
                with(at) { measurer.measure(name, style, softWrap = false, maxLines = 1, density = at).size.width.toDp() }
            }
        }
    }
}

/**
 * The three layers, one shown at a time; its button again puts it away. In one
 * row: the names whole, a little smaller where the panel is narrow, or the
 * pictures alone (decision 1970); TalkBack says each layer in full either way.
 */
@Composable
private fun NetworkLayerButtons(shown: NetworkOverviewLayer?, onLayerChange: (NetworkOverviewLayer?) -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
        val labels = rememberLayerLabels(maxWidth)
        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(NETWORK_OVERVIEW_GAP),
        ) {
            for (layer in NetworkOverviewLayer.entries) {
                val on = layer == shown
                val description = stringResource(layerDescription(layer))
                AlongTouchTargetBox(
                    onClick = { onLayerChange(NetworkOverviewLayer.pressing(layer, shown)) },
                    modifier = Modifier.semantics {
                        selected = on
                        contentDescription = description
                    },
                ) {
                    val ink = if (on) c.onAccentTeal else c.textPrimary
                    val face = Modifier
                        .clip(shape)
                        .background(if (on) c.accentTeal else c.surfaceChip, shape)
                        .border(1.dp, if (on) c.accentTeal else c.borderStrong, shape)
                        .padding(horizontal = 11.dp, vertical = 8.dp)
                    when (labels) {
                        is NetworkLayerLabels.Names -> CompositionLocalProvider(
                            LocalDensity provides LocalDensity.current.atFontScale(labels.fontScale),
                        ) {
                            Text(
                                text = stringResource(layerName(layer)),
                                color = ink,
                                style = AlongTheme.typography.chipLabel,
                                softWrap = false,
                                modifier = face,
                            )
                        }
                        NetworkLayerLabels.Icons -> Box(face) { AlongGlyphIcon(glyph = layerGlyph(layer), tint = ink, size = 20.dp) }
                    }
                }
            }
        }
    }
}

/** What the layer's colours mean, under the map; read out as one. */
@Composable
private fun NetworkLayerKey(
    layer: NetworkOverviewLayer,
    population: PopulationState?,
    reached: List<MiniMapPoint>?,
    loads: List<SectionLoad>,
) {
    Column(
        modifier = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (layer.needsPopulation && population != null && population.placed == null) {
            KeyText(stringResource(R.string.network_overview_no_population))
            return@Column
        }
        when (layer) {
            NetworkOverviewLayer.POPULATION -> {
                KeyText(stringResource(R.string.network_overview_population_key))
                KeyScale(from = "0", to = "10,000+", colours = PopulationColors.STOPS.map { it.first.toFloat() to rgbColor(it.second) })
            }
            NetworkOverviewLayer.PASSENGER_LOAD -> {
                KeyText(stringResource(if (loads.isEmpty()) R.string.network_overview_load_none else R.string.network_overview_load_key))
                KeyScale(
                    from = stringResource(R.string.network_overview_load_empty),
                    to = stringResource(R.string.network_overview_load_full),
                    colours = (0..10).map { it / 10f to rgbColor(PassengerLoadColors.rgb(it * 100L)) },
                ) {
                    KeyEntry(PassengerLoadColors.OVER_RGB, stringResource(R.string.network_overview_load_over))
                }
            }
            NetworkOverviewLayer.COVERAGE -> {
                val share by produceState<CoverageShare?>(initialValue = null, population, reached) {
                    val placed = population?.placed
                    value = if (placed == null || reached == null) null else withContext(Dispatchers.Default) { placed.coverageShare(reached) }
                }
                val percent = share?.let { known ->
                    when {
                        known.isUnderOnePercent -> stringResource(R.string.network_overview_under_one_percent)
                        else -> known.percent?.let { "$it%" }
                    }
                } ?: "—"
                KeyText(stringResource(R.string.network_overview_coverage_share_fmt, percent))
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    KeyEntry(CoverageColors.COVERED_RGB, stringResource(R.string.network_overview_covered))
                    KeyEntry(CoverageColors.COVERED_EMPTY_RGB, stringResource(R.string.network_overview_covered_empty))
                    KeyEntry(CoverageColors.UNCOVERED_RGB, stringResource(R.string.network_overview_uncovered))
                }
            }
        }
    }
}

@Composable
private fun KeyText(text: String) {
    Text(text = text, color = AlongTheme.colors.textSecondary, style = AlongTheme.typography.chipLabel)
}

/** A bar from pale to dark between its two ends' names, and [more] after it. */
@Composable
private fun KeyScale(from: String, to: String, colours: List<Pair<Float, Color>>, more: @Composable () -> Unit = {}) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(3.dp)
    val bar = remember(colours) { Brush.horizontalGradient(*colours.toTypedArray()) }
    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        KeyText(from)
        Box(Modifier.width(96.dp).height(10.dp).background(bar, shape).border(1.dp, c.borderStrong, shape))
        KeyText(to)
        more()
    }
}

@Composable
private fun KeyEntry(rgb: Int, text: String) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(3.dp)
    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(12.dp).background(rgbColor(rgb), shape).border(1.dp, c.borderStrong, shape))
        KeyText(text)
    }
}

@Composable
private fun NetworkLineList(
    linesFlow: StateFlow<List<LineSummary>>,
    linePaths: List<MiniMapLinePath>,
    focusedLineId: Long?,
    onFocusLine: (Long) -> Unit,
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
    val drawnLines = remember(linePaths) { linePaths.mapTo(HashSet()) { it.lineId } }
    LazyColumn(modifier = modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        items(lines, key = { it.index }) { line ->
            // Decision 1970: a line is shown alone on the map, and its page is one tap from there; one the map has not, its page.
            val onMap = line.id in drawnLines
            NetworkRow(
                selected = onMap && line.id == focusedLineId,
                clickLabel = stringResource(if (onMap) R.string.network_overview_show_line else R.string.network_overview_open_line),
                onClick = { if (onMap) onFocusLine(line.id) else onOpenLine(line.index) },
            ) {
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
