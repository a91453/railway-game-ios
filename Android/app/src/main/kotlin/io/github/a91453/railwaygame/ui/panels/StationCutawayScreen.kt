package io.github.a91453.railwaygame.ui.panels

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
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
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import io.github.a91453.railwaygame.CameraOrbitalState
import io.github.a91453.railwaygame.CutawayCamera
import io.github.a91453.railwaygame.CutawayColours
import io.github.a91453.railwaygame.CutawayMeshPiece
import io.github.a91453.railwaygame.CutawayMeshes
import io.github.a91453.railwaygame.GraphicsBackend3D
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.StationCutaway
import io.github.a91453.railwaygame.StationCutawayRenderer
import io.github.a91453.railwaygame.placeCutawayLabels
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.AlongTouchTargetBox
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.exp
import kotlin.math.roundToInt

/** Opens the station cutaway from the panels that offer it; `null` (previews, tests) offers it nowhere. */
val LocalOpenStationCutaway = staticCompositionLocalOf<(() -> Unit)?> { null }

/** The model as it was read: still reading, ready, or not readable. */
private sealed interface CutawayModel {
    data object Loading : CutawayModel
    data object Failed : CutawayModel
    class Ready(val meshes: List<CutawayMeshPiece>) : CutawayModel
}

/**
 * Decision 1853: the station cutaway over the whole window, in a dialog of its
 * own: the game's shortcuts, its Back and TalkBack stay out of it. The 3D map
 * under it must stand still while it is open (`FilamentMap3D(suspended = true)`).
 */
@Composable
fun StationCutawayDialog(
    preferOpenGL: Boolean,
    lowPower: Boolean,
    onGraphicsProbeChange: (GraphicsBackend3D?) -> Unit,
    onClose: () -> Unit,
) {
    Dialog(
        onDismissRequest = onClose,
        properties = DialogProperties(
            dismissOnClickOutside = false,
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false,
        ),
    ) {
        StationCutawayScreen(preferOpenGL, lowPower, onGraphicsProbeChange, onClose)
    }
}

@Composable
private fun StationCutawayScreen(
    preferOpenGL: Boolean,
    lowPower: Boolean,
    onGraphicsProbeChange: (GraphicsBackend3D?) -> Unit,
    onClose: () -> Unit,
) {
    val plan = StationCutaway.Plan.MINQUAN_WEST
    val assets = LocalContext.current.applicationContext.assets
    val model by produceState<CutawayModel>(CutawayModel.Loading) {
        value = withContext(Dispatchers.Default) {
            runCatching {
                CutawayMeshes.pieces(CutawayMeshes.decode(assets.open(CutawayMeshes.ASSET).use { it.readBytes() }), plan)
            }.fold({ CutawayModel.Ready(it) }, { CutawayModel.Failed })
        }
    }
    var state by remember { mutableStateOf(StationCutaway.State()) }
    // Whether the storeys go to where [state] has them, or a finger on the slider has them there already.
    var moved by remember { mutableStateOf(true) }
    val change: (StationCutaway.State, Boolean) -> Unit = { next, moves ->
        moved = moves
        state = next
    }

    val parts = remember(model) {
        shownPartToggles((model as? CutawayModel.Ready)?.meshes?.mapNotNullTo(HashSet()) { it.piece.part.toggle })
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(AlongTheme.colors.canvasBackdrop)
            .windowInsetsPadding(WindowInsets.safeDrawing),
    ) {
        val sideBySide = maxWidth > maxHeight && maxWidth >= 560.dp
        val controlsHeight = maxHeight * 0.46f
        val view: @Composable (Modifier) -> Unit = { modifier ->
            Box(modifier) {
                when (val shown = model) {
                    CutawayModel.Loading -> CircularProgressIndicator(
                        modifier = Modifier.align(Alignment.Center),
                        color = AlongTheme.colors.accentTeal,
                    )
                    CutawayModel.Failed -> CutawayUnavailable(Modifier.align(Alignment.Center))
                    is CutawayModel.Ready -> CutawayView(
                        plan, shown.meshes, state, moved, preferOpenGL, lowPower, onGraphicsProbeChange, Modifier.fillMaxSize(),
                    )
                }
            }
        }
        val controls: @Composable (Modifier) -> Unit = { modifier ->
            Column(
                modifier = modifier.verticalScroll(rememberScrollState()).padding(horizontal = 14.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) { CutawayControls(plan, state, parts, change) }
        }
        Column(Modifier.fillMaxSize()) {
            CutawayHeader(onClose)
            if (sideBySide) {
                Row(Modifier.weight(1f).fillMaxWidth()) {
                    view(Modifier.weight(1f).fillMaxHeight())
                    controls(Modifier.width(300.dp).fillMaxHeight().background(AlongTheme.colors.surfaceCard))
                }
            } else {
                view(Modifier.weight(1f).fillMaxWidth())
                controls(Modifier.heightIn(max = controlsHeight).fillMaxWidth().background(AlongTheme.colors.surfaceCard))
            }
        }
    }
}

@Composable
private fun CutawayHeader(onClose: () -> Unit) {
    val c = AlongTheme.colors
    Row(
        modifier = Modifier.fillMaxWidth().padding(start = 14.dp, end = 6.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(
                text = stringResource(R.string.station_cutaway_title),
                color = c.textPrimary,
                style = AlongTheme.typography.panelTitle,
                modifier = Modifier.semantics { heading() },
            )
            Text(
                text = stringResource(R.string.station_cutaway_station),
                color = c.textSecondary,
                style = AlongTheme.typography.bodyCompact,
            )
        }
        AlongHudIconTile(
            glyph = AlongGlyph.Close,
            contentDescription = stringResource(R.string.action_close),
            circular = true,
            elevated = false,
            onClick = onClose,
        )
    }
}

@Composable
private fun CutawayUnavailable(modifier: Modifier) {
    Text(
        text = stringResource(R.string.station_cutaway_unavailable),
        color = AlongTheme.colors.textSecondary,
        style = AlongTheme.typography.bodyCompact,
        modifier = modifier.padding(24.dp),
    )
}

// region The view

@Composable
private fun CutawayView(
    plan: StationCutaway.Plan,
    meshes: List<CutawayMeshPiece>,
    state: StationCutaway.State,
    moved: Boolean,
    preferOpenGL: Boolean,
    lowPower: Boolean,
    onGraphicsProbeChange: (GraphicsBackend3D?) -> Unit,
    modifier: Modifier,
) {
    val c = AlongTheme.colors
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val latestProbe by rememberUpdatedState(onGraphicsProbeChange)
    var camera by remember { mutableStateOf(CutawayCamera()) }
    // The camera and the station as last drawn: the labels stand on that picture, not on the next one.
    var drawn by remember { mutableStateOf<Pair<CameraOrbitalState, StationCutaway.State>?>(null) }
    val renderer = remember(meshes, preferOpenGL, lowPower, c.isDark) {
        StationCutawayRenderer.create(
            context = context,
            preferOpenGL = preferOpenGL,
            plan = plan,
            meshes = meshes,
            colours = CutawayColours(
                background = c.canvasBackdrop.toArgb() and 0xFFFFFF,
                route = c.accentTeal.toArgb() and 0xFFFFFF,
                light = c.accentAmber.toArgb() and 0xFFFFFF,
            ),
            lowPower = lowPower,
            onDrawn = { orbit, shown -> drawn = orbit to shown },
            onGraphicsProbeChange = { latestProbe(it) },
        )
    }
    if (renderer == null) {
        Box(modifier) { CutawayUnavailable(Modifier.align(Alignment.Center)) }
        return
    }
    LaunchedEffect(renderer, state, moved) { renderer.show(state, moved) }
    LaunchedEffect(renderer, camera) { renderer.look(camera) }
    DisposableEffect(renderer, lifecycle) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_START -> renderer.resume()
                Lifecycle.Event.ON_STOP -> renderer.pause()
                else -> {}
            }
        }
        lifecycle.addObserver(observer)
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) renderer.resume()
        onDispose {
            lifecycle.removeObserver(observer)
            renderer.destroy()
        }
    }

    val description = stringResource(R.string.station_cutaway_view_a11y)
    Box(modifier) {
        key(renderer) {
            AndroidView(factory = { renderer.surfaceView }, modifier = Modifier.fillMaxSize())
        }
        // One finger turns the station, two move and zoom it, a wheel zooms it.
        Box(
            Modifier
                .fillMaxSize()
                .semantics { contentDescription = description }
                .pointerInput(Unit) {
                    awaitEachGesture {
                        awaitFirstDown(requireUnconsumed = false)
                        do {
                            val event = awaitPointerEvent()
                            val fingers = event.changes.count { it.pressed }
                            val pan = event.calculatePan()
                            if (fingers == 1) {
                                camera = camera.turned(pan.x.toDp().value * TURN_DEGREES, pan.y.toDp().value * TURN_DEGREES)
                            } else if (fingers > 1) {
                                val zoom = event.calculateZoom()
                                if (zoom > 0f) camera = camera.zoomed(1.0 / zoom)
                                val height = size.height.coerceAtLeast(1)
                                camera = camera.panned(pan.x / height, pan.y / height)
                            }
                            event.changes.forEach { it.consume() }
                        } while (event.changes.any { it.pressed })
                    }
                }
                .pointerInput(Unit) {
                    awaitPointerEventScope {
                        while (true) {
                            val event = awaitPointerEvent()
                            if (event.type != PointerEventType.Scroll) continue
                            val wheel = event.changes.firstOrNull()?.scrollDelta?.y ?: 0f
                            camera = camera.zoomed(exp(wheel * 0.14))
                            event.changes.forEach { it.consume() }
                        }
                    }
                },
        )
        CutawayLabels(plan, drawn)
        // The same moves without a gesture.
        Row(Modifier.align(Alignment.BottomCenter).padding(bottom = 6.dp)) {
            AlongHudIconTile(
                glyph = AlongGlyph.ChevronRight,
                contentDescription = stringResource(R.string.station_cutaway_turn_left),
                modifier = Modifier.rotate(180f),
                onClick = { camera = camera.turned(-TURN_STEP, 0.0) },
            )
            AlongHudIconTile(
                glyph = AlongGlyph.ChevronRight,
                contentDescription = stringResource(R.string.station_cutaway_turn_right),
                onClick = { camera = camera.turned(TURN_STEP, 0.0) },
            )
            AlongHudIconTile(
                glyph = AlongGlyph.Plus,
                contentDescription = stringResource(R.string.network_overview_zoom_in),
                onClick = { camera = camera.zoomed(1 / ZOOM_STEP) },
            )
            AlongHudIconTile(
                glyph = AlongGlyph.Minus,
                contentDescription = stringResource(R.string.network_overview_zoom_out),
                onClick = { camera = camera.zoomed(ZOOM_STEP) },
            )
            AlongHudIconTile(
                glyph = AlongGlyph.WholeView,
                contentDescription = stringResource(R.string.station_cutaway_whole_station),
                onClick = { camera = CutawayCamera() },
            )
        }
    }
}

private const val TURN_DEGREES = 0.6
private const val TURN_STEP = 30.0
private const val ZOOM_STEP = 1.3

/** The storeys' codes and the exits' numbers. The controls say the storeys to TalkBack, so these are drawn only. */
@Composable
private fun CutawayLabels(plan: StationCutaway.Plan, drawn: Pair<CameraOrbitalState, StationCutaway.State>?) {
    val (camera, shown) = drawn ?: return
    val c = AlongTheme.colors
    val density = LocalDensity.current
    val scale = density.fontScale.coerceIn(1f, 1.6f)
    val width = 32.dp * scale
    val height = 22.dp * scale
    val (widthPx, heightPx) = with(density) { width.toPx() to height.toPx() }
    val placed = remember(plan, camera, shown, widthPx, heightPx) {
        placeCutawayLabels(plan.labels(shown), camera, widthPx, heightPx)
    }
    Box(Modifier.fillMaxSize().clearAndSetSemantics {}) {
        for (item in placed) key(item.label.text) {
            val exit = item.label.kind as? StationCutaway.Label.Kind.Exit
            val shape = RoundedCornerShape(if (exit != null) 5.dp else 11.dp)
            Box(
                modifier = Modifier
                    .layout { measurable, constraints ->
                        val box = measurable.measure(constraints)
                        layout(box.width, box.height) {
                            box.place((item.x - box.width / 2f).roundToInt(), (item.y - box.height / 2f).roundToInt())
                        }
                    }
                    .size(width, height)
                    .background(if (exit != null) c.badgeStationGold else c.surfaceHud, shape)
                    // An exit with no steps has the frame of the step-free walk's button.
                    .border(
                        if (exit?.isStepFree == true) 2.dp else 1.dp,
                        if (exit?.isStepFree == true) c.accentTeal else c.borderStrong,
                        shape,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = item.label.text,
                    color = if (exit != null) c.badgeStationInk else c.textPrimary,
                    style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                    maxLines = 1,
                    softWrap = false,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

// endregion

// region The controls

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun CutawayControls(
    plan: StationCutaway.Plan,
    state: StationCutaway.State,
    parts: List<StationCutaway.PartToggle>,
    change: (StationCutaway.State, Boolean) -> Unit,
) {
    val c = AlongTheme.colors

    CutawaySection(R.string.station_cutaway_solo) {
        ChipRow(oneOf = true) {
            CutawayChip(stringResource(R.string.station_cutaway_all_storeys), state.solo == null, Role.RadioButton) {
                change(state.showingAllStoreys(), true)
            }
            for (storey in plan.storeys) {
                CutawayChip(storey.id.code, state.solo == storey.id, Role.RadioButton) {
                    change(state.togglingSolo(storey.id), true)
                }
            }
        }
    }
    CutawaySection(R.string.station_cutaway_storeys) {
        ChipRow {
            for (storey in plan.storeys) {
                // One alone goes before these switches, and leaves them as they were.
                CutawayChip(storey.id.code, state.shows(storey.id), Role.Checkbox, enabled = state.solo == null) {
                    change(state.toggling(storey.id), true)
                }
            }
        }
    }
    CutawaySection(R.string.station_cutaway_explode) {
        CutawaySlider(
            label = stringResource(R.string.station_cutaway_explode),
            value = state.explode,
            range = 0f..1f,
            said = percent(state.explode),
        ) { change(state.exploded(it), false) }
        AlongActionButton(
            text = stringResource(if (state.explode > 0f) R.string.station_cutaway_together else R.string.station_cutaway_apart),
            style = CtaStyle.SECONDARY,
            modifier = Modifier.fillMaxWidth(),
            onClick = { change(state.exploded(if (state.explode > 0f) 0f else 1f), true) },
        )
    }
    CutawaySection(R.string.station_cutaway_parts) {
        ChipRow {
            for (part in parts) {
                CutawayChip(stringResource(partName(part)), part !in state.hiddenParts, Role.Checkbox) {
                    change(state.toggling(part), true)
                }
            }
        }
    }
    CutawaySection(R.string.station_cutaway_cut) {
        // One cut at a time: moving one slider puts the other back.
        val section = (state.clip?.axis as? StationCutaway.ClipAxis.Section)?.index
        var along by remember { mutableIntStateOf(0) }
        val names = listOf(R.string.station_cutaway_red_line, R.string.station_cutaway_orange_line)
        val upright = if (section != null) state.clip.position else -1f
        val level = if (state.clip?.axis == StationCutaway.ClipAxis.Height) state.clip.position else -1f
        fun cut(axis: StationCutaway.ClipAxis, position: Float) {
            change(state.clipped(if (position <= -1f) null else StationCutaway.Clip(axis, position)), true)
        }
        CutawayCaption(stringResource(R.string.station_cutaway_cut_upright))
        ChipRow(oneOf = true) {
            for (index in plan.sections.indices) {
                CutawayChip(stringResource(names[index % names.size]), along == index, Role.RadioButton) {
                    along = index
                    if (section != null) cut(StationCutaway.ClipAxis.Section(index), upright)
                }
            }
        }
        CutawaySlider(
            label = stringResource(R.string.station_cutaway_cut_upright),
            value = upright,
            range = -1f..1f,
            said = percent((upright + 1f) / 2f),
        ) { cut(StationCutaway.ClipAxis.Section(along), it) }
        CutawayCaption(stringResource(R.string.station_cutaway_cut_level))
        CutawaySlider(
            label = stringResource(R.string.station_cutaway_cut_level),
            value = level,
            range = -1f..1f,
            said = percent((level + 1f) / 2f),
        ) { cut(StationCutaway.ClipAxis.Height, it) }
    }
    CutawaySection(R.string.station_cutaway_walks) {
        ChipRow {
            plan.routes.forEachIndexed { index, _ ->
                CutawayChip(stringResource(walkName(index)), state.route == index, Role.Checkbox) {
                    change(state.togglingRoute(index), true)
                }
            }
        }
        state.route?.let(plan.routes::getOrNull)?.let { route ->
            Text(
                text = stringResource(
                    if (route.isStepFree) R.string.station_cutaway_walk_step_free_fmt else R.string.station_cutaway_walk_fmt,
                    route.levelMetres.roundToInt(),
                    route.climbMetres.roundToInt(),
                ),
                color = c.textSecondary,
                style = AlongTheme.typography.bodyCompact,
            )
        }
    }
}

/**
 * Decision 1867: the switches over a station whose model holds the [present]
 * parts: none for a part it does not have. While the model is still being read
 * (`null`), all but the shops', which not every station has.
 */
internal fun shownPartToggles(present: Set<StationCutaway.PartToggle>?): List<StationCutaway.PartToggle> =
    StationCutaway.PartToggle.entries.filter { part ->
        if (present == null) part != StationCutaway.PartToggle.SHOPS else part in present
    }

private fun percent(share: Float): String = "${(share * 100).roundToInt()}%"

@StringRes
private fun partName(part: StationCutaway.PartToggle): Int = when (part) {
    StationCutaway.PartToggle.COVERS -> R.string.station_cutaway_part_covers
    StationCutaway.PartToggle.WALLS -> R.string.station_cutaway_part_walls
    StationCutaway.PartToggle.COLUMNS -> R.string.station_cutaway_part_columns
    StationCutaway.PartToggle.VERTICAL -> R.string.station_cutaway_part_vertical
    StationCutaway.PartToggle.SHOPS -> R.string.station_cutaway_part_shops
}

/** The demonstration station's three walks ([StationCutaway.Plan.MINQUAN_WEST]). */
@StringRes
private fun walkName(index: Int): Int = when (index) {
    0 -> R.string.station_cutaway_walk_red_to_orange
    1 -> R.string.station_cutaway_walk_exit1_to_orange
    else -> R.string.station_cutaway_walk_exit10_to_red
}

@Composable
private fun CutawaySection(@StringRes title: Int, content: @Composable ColumnScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(
            text = stringResource(title),
            color = AlongTheme.colors.textPrimary,
            style = AlongTheme.typography.cardTitle,
            modifier = Modifier.semantics { heading() },
        )
        content()
    }
}

@Composable
private fun CutawayCaption(text: String) {
    Text(text = text, color = AlongTheme.colors.textSecondary, style = AlongTheme.typography.bodyCompact)
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ChipRow(oneOf: Boolean = false, content: @Composable () -> Unit) {
    FlowRow(
        modifier = Modifier.fillMaxWidth().then(if (oneOf) Modifier.selectableGroup() else Modifier),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) { content() }
}

/** A chip in a 48 dp touch target: one of a group, or a switch of its own. */
@Composable
private fun CutawayChip(text: String, on: Boolean, role: Role, enabled: Boolean = true, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    val filled = on && enabled
    AlongTouchTargetBox(
        onClick = onClick,
        enabled = enabled,
        role = role,
        modifier = Modifier.semantics {
            if (role == Role.RadioButton) selected = on else toggleableState = ToggleableState(on)
        },
    ) {
        Box(
            modifier = Modifier
                .clip(shape)
                .background(if (filled) c.accentTeal else c.surfaceInset, shape)
                .border(1.dp, if (filled) c.accentTeal else c.divider, shape)
                .padding(horizontal = 12.dp, vertical = 7.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = text,
                color = if (filled) c.onAccentTeal else if (enabled) c.textSecondary else c.textTertiary,
                style = AlongTheme.typography.chipLabel,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

// The value stays the state's own (one slider moves the other back), which the overload with a SliderState does not say.
@Suppress("DEPRECATION")
@Composable
private fun CutawaySlider(
    label: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    said: String,
    onChange: (Float) -> Unit,
) {
    val c = AlongTheme.colors
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Slider(
            value = value,
            onValueChange = onChange,
            valueRange = range,
            colors = SliderDefaults.colors(
                thumbColor = c.accentTeal,
                activeTrackColor = c.accentTeal,
                inactiveTrackColor = c.surfaceChip,
                activeTickColor = Color.Transparent,
                inactiveTickColor = Color.Transparent,
            ),
            modifier = Modifier
                .weight(1f)
                .heightIn(min = 48.dp)
                .semantics {
                    contentDescription = label
                    stateDescription = said
                },
        )
        Text(
            text = said,
            color = c.textSecondary,
            style = AlongTheme.typography.metricValue,
            modifier = Modifier.width(48.dp).clearAndSetSemantics {},
        )
    }
}

// endregion
