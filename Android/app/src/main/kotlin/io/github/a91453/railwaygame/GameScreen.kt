// Decision 1986: this lint check comes with MapLibre's own Timber, and asks an app
// that logs with Timber not to mix in Log. The app plants no Timber tree, so a
// line sent there would be lost.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.content.res.AssetManager
import android.util.Log
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.movableContentOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isAltPressed
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.isTraversalGroup
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.traversalIndex
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongFloatingCard
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongHudIconTile
import io.github.a91453.railwaygame.ui.components.AlongHudPill
import io.github.a91453.railwaygame.ui.components.AlongSafeHudBox
import io.github.a91453.railwaygame.ui.components.AlongSegmentedTabs
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.AlongSwitchMark
import io.github.a91453.railwaygame.ui.components.AlongTouchTargetBox
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.InsolvencyBanner
import io.github.a91453.railwaygame.ui.components.LiveSignalAlertsHost
import io.github.a91453.railwaygame.ui.components.LocalLiveSignalAlerts
import io.github.a91453.railwaygame.ui.components.LocalPanelContentWidth
import io.github.a91453.railwaygame.ui.components.LeaderPins3DOverlay
import io.github.a91453.railwaygame.ui.components.MINI_MAP_FLY_MILLIS
import io.github.a91453.railwaygame.ui.components.ManualDriveChallengeSheets
import io.github.a91453.railwaygame.ui.components.ManualDriveOverlay
import io.github.a91453.railwaygame.ui.components.ManualDriveStartButton
import io.github.a91453.railwaygame.ui.components.Map3DCompassOverlay
import io.github.a91453.railwaygame.ui.components.MiniMap2DBinding
import io.github.a91453.railwaygame.ui.components.MiniMap3DOverlay
import io.github.a91453.railwaygame.ui.components.SignalAlertHudCapsule
import io.github.a91453.railwaygame.ui.components.SpeedLinesOverlay
import io.github.a91453.railwaygame.ui.components.SpeedLinesState
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.alongPointerHover
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.components.resolveInsolvencyBannerTopPadding
import io.github.a91453.railwaygame.data.CreditLanguage
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import io.github.a91453.railwaygame.ui.panels.AlongTrainBadge
import io.github.a91453.railwaygame.ui.panels.BuildPanelLeaf
import io.github.a91453.railwaygame.ui.panels.FinancePanelLeaf
import io.github.a91453.railwaygame.ui.panels.FinanceWriteBindings
import io.github.a91453.railwaygame.ui.panels.FleetOverviewContent
import io.github.a91453.railwaygame.ui.panels.FleetStatusEmpty
import io.github.a91453.railwaygame.ui.panels.FleetStatusFilterRow
import io.github.a91453.railwaygame.ui.panels.ContractsFreightEditing
import io.github.a91453.railwaygame.ui.panels.FinanceStatusPillLeaf
import io.github.a91453.railwaygame.ui.panels.GoalsPanelLeaf
import io.github.a91453.railwaygame.ui.panels.GoalsPanelProps
import io.github.a91453.railwaygame.ui.panels.LineHeadwayEditing
import io.github.a91453.railwaygame.ui.panels.LinesPanelLeaf
import io.github.a91453.railwaygame.ui.panels.LocalContractsFreight
import io.github.a91453.railwaygame.ui.panels.LocalLineHeadwayEditing
import io.github.a91453.railwaygame.ui.panels.LocalLiveAdvisorTelemetry
import io.github.a91453.railwaygame.ui.panels.LocalMapUnlock
import io.github.a91453.railwaygame.ui.panels.LocalNewGameOptions
import io.github.a91453.railwaygame.ui.panels.LocalOpenStationCutaway
import io.github.a91453.railwaygame.ui.panels.LocalRealLineSales
import io.github.a91453.railwaygame.ui.panels.LocalTrainAppearanceEditing
import io.github.a91453.railwaygame.ui.panels.LocalTrainCarsEditing
import io.github.a91453.railwaygame.ui.panels.MapUnlockDialogs
import io.github.a91453.railwaygame.ui.panels.PassportPanelLeaf
import io.github.a91453.railwaygame.ui.panels.PassportPanelProps
import io.github.a91453.railwaygame.ui.panels.SeasonalSpecialsProps
import io.github.a91453.railwaygame.ui.panels.PassportTab
import io.github.a91453.railwaygame.ui.panels.RealLineSales
import io.github.a91453.railwaygame.ui.panels.SightsHudTile
import io.github.a91453.railwaygame.ui.panels.TrainAppearanceEditing
import io.github.a91453.railwaygame.ui.panels.TrainCarsEditing
import io.github.a91453.railwaygame.ui.panels.NetworkExtremesPresentation
import io.github.a91453.railwaygame.ui.panels.NetworkOverviewPanelLeaf
import io.github.a91453.railwaygame.ui.panels.NetworkOverviewProps
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardPanelLeaf
import io.github.a91453.railwaygame.ui.panels.NetworkRecordsPanelLeaf
import io.github.a91453.railwaygame.ui.panels.NetworkRecordsProps
import io.github.a91453.railwaygame.ui.panels.OpeningNoticeCard
import io.github.a91453.railwaygame.ui.panels.SETTINGS_TAB_SOURCES
import io.github.a91453.railwaygame.ui.panels.SettingsSavesPanelContent
import io.github.a91453.railwaygame.ui.panels.StationCutawayDialog
import io.github.a91453.railwaygame.ui.panels.StationPanelLeaf
import io.github.a91453.railwaygame.ui.panels.rememberCreditLanguage
import io.github.a91453.railwaygame.ui.panels.rememberPassportLanguage
import io.github.a91453.railwaygame.ui.panels.TrainListLineFilter
import io.github.a91453.railwaygame.ui.panels.mapUnlockControls
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.Locale
import kotlin.math.roundToInt

enum class ViewMode { MAP_2D, MAP_3D }

enum class ThemePreference { SYSTEM, LIGHT, DARK }

/**
 * Decision 1421: another world the player asked for (a save to load, a new
 * game), held while they are asked what to do with unsaved changes.
 */
private sealed interface PendingWorldSwitch {
    class LoadSave(val slot: SaveSlotSummary) : PendingWorldSwitch
    class FreshDemo(val label: String) : PendingWorldSwitch
    /** Decision 2534: [options] are those chosen as it was pressed. */
    class TaiwanNewGame(val label: String, val managementMode: Boolean, val options: NewGameOptions) : PendingWorldSwitch
    /** Decision 1741: one of the five launch maps; [claimedFreeMap] is recorded once its world opens. */
    class RegionNewGame(
        val label: String,
        val regionId: String,
        val managementMode: Boolean,
        val claimedFreeMap: IapRegion?,
        val options: NewGameOptions,
    ) : PendingWorldSwitch
}

/**
 * Decision 1421: how long the game runs, from its first frame, before the
 * cold start's mark is taken away ([GameSession.markLaunchStable]).
 */
private const val LAUNCH_STABLE_MILLIS = 5_000L

/** Decision 2405: and those that would do as little good while a train is driven by hand, beside [PANEL_KEYS]. */
private val DRIVING_BLOCKED_KEYS = setOf(
    Key.H, Key.A, Key.D, Key.One, Key.Two, Key.Three, Key.Four, Key.NumPad1, Key.NumPad2, Key.NumPad3, Key.NumPad4,
)

/** Decision 2325: the shortcuts that would open something over the photo mode, or take its camera away. */
private val PANEL_KEYS = setOf(Key.C, Key.E, Key.L, Key.P, Key.T, Key.B, Key.G, Key.F, Key.M, Key.Comma)

private object EmptyOperationalFlows {
    val economy: StateFlow<WorldEconomySummary?> = MutableStateFlow(null)
    val lines: StateFlow<List<LineSummary>> = MutableStateFlow(emptyList())
    val lineDetail: StateFlow<LineDetail?> = MutableStateFlow(null)
    val lineDispatch: StateFlow<LineDispatchState?> = MutableStateFlow(null)
    val stationDetail: StateFlow<StationDetail?> = MutableStateFlow(null)
    val buyableLines: StateFlow<List<BuyableLineSummary>> = MutableStateFlow(emptyList())
    val saveSlots: StateFlow<List<SaveSlotSummary>> = MutableStateFlow(emptyList())
    val actionFeedback: StateFlow<InteractiveActionFeedback?> = MutableStateFlow(null)
    val followedTrain: StateFlow<TrainFollowState?> = MutableStateFlow(null)
    val trainLines: StateFlow<Map<Long, Int>> = MutableStateFlow(emptyMap())
    val trainServices: StateFlow<Map<Long, Int>> = MutableStateFlow(emptyMap())
    val insolvencyBanner: StateFlow<InsolvencyBannerState?> = MutableStateFlow(null)
    val isFreePlayLocked: StateFlow<Boolean> = MutableStateFlow(false)
}

private class OperationalHudProps(
    val stations: List<StationPlace>,
    val economyFlow: StateFlow<WorldEconomySummary?>,
    val linesFlow: StateFlow<List<LineSummary>>,
    val lineDetailFlow: StateFlow<LineDetail?>,
    val lineDispatchFlow: StateFlow<LineDispatchState?>,
    val stationDetailFlow: StateFlow<StationDetail?>,
    val buyableLinesFlow: StateFlow<List<BuyableLineSummary>>,
    val saveSlotsFlow: StateFlow<List<SaveSlotSummary>>,
    val actionFeedbackFlow: StateFlow<InteractiveActionFeedback?>,
    val followedTrainFlow: StateFlow<TrainFollowState?>,
    val trainLinesFlow: StateFlow<Map<Long, Int>>,
    val trainServicesFlow: StateFlow<Map<Long, Int>>,
    val selectedLineIndex: Int?,
    val selectedStationIndex: Int?,
    val settingsInitialTab: Int,
    val onSelectLine: (Int?) -> Unit,
    val onSelectStation: (Int?) -> Unit,
    val onOpenLineFromStation: (Int) -> Unit,
    val onOpenStationFromLine: (Int) -> Unit,
    val onFocusStation3D: (StationPlace) -> Unit,
    val onBuyCatalogLine: (BuyableLineSummary, String) -> Unit,
    val onSetLineOperating: (LineSummary, Boolean) -> Unit,
    val onAddTrainToLine: (LineSummary) -> Unit,
    val onRemoveTrainFromLine: (LineSummary) -> Unit,
    val onSetLineHeadway: (LineSummary, Int) -> Unit,
    val onStationCommerce: (StationCommerceRequest) -> Unit,
    val onExpandStation: (StationExpansionRequest) -> Unit,
    val onSaveCurrentGame: (String, Boolean) -> Unit,
    val onLoadSaveSlot: (SaveSlotSummary) -> Unit,
    val onDeleteSaveSlot: (SaveSlotSummary) -> Unit,
    val onStartFreshDemo: (String) -> Unit,
    val onStartTaiwanNewGame: (String, Boolean) -> Unit,
    val onDismissFeedback: () -> Unit,
    /** Decision 1712 (YEO-4): the 3D map's clay overview and its switch (Camera and Settings panels). */
    val clayOverview: Boolean = CLAY_OVERVIEW_DEFAULT,
    val onClayOverviewChange: (Boolean) -> Unit = {},
    /** Decision 2017: the festive decorations' switch (Settings panel). */
    val festiveDecorations: Boolean = FESTIVE_DECORATIONS_DEFAULT,
    val onFestiveDecorationsChange: (Boolean) -> Unit = {},
    /** Decision 2330: the 3D map's street traffic (Settings panel). */
    val trafficDensity: Map3DTrafficDensity = Map3DTrafficDensity.NORMAL,
    val onTrafficDensityChange: (Map3DTrafficDensity) -> Unit = {},
    /** Decision 1734: the train look picker (decision 1732's choices), on each line's page since decision 1842. */
    val trainLiveryChoices: Map<String, TrainLiveryChoice> = emptyMap(),
    val onChooseTrainLivery: (String, TrainLiveryChoice) -> Unit = { _, _ -> },
    val onResetTrainLiveries: () -> Unit = {},
    /** Decision 1741: the new-game map picker of the settings panel. */
    val regionPicker: RegionPickerState? = null,
    val onStartRegionNewGame: (String, String, Boolean) -> Unit = { _, _, _ -> },
    /** Decision 1762: the open map's region, whose sources the sources tab lists first. */
    val activeRegionId: String? = null,
    /** Decision 1769: runtime memory/thermal/4 GB guard shared with Settings diagnostics. */
    val runtimeGuard: RuntimeMemoryThermalController? = null,
    /** Decision 1814 (A2): 3D Compatibility Mode (OpenGL ES 3.0) toggle in Settings. */
    val preferOpenGL3D: Boolean = false,
    val onPreferOpenGL3DChange: (Boolean) -> Unit = {},
    /** Decision 1842: the network overview, drawn by the drawer, the side card or the whole-screen card. */
    val networkPanel: @Composable (NetworkOverviewLayout) -> Unit = {},
    /** Decision 1862: the lines panel's air routes page. */
    val airRoutesOpen: Boolean = false,
    val onAirRoutesOpenChange: (Boolean) -> Unit = {},
    /** Decision 1970: the followed train seen from low over its rails, and its switch on the follow card. */
    val railLevelView: Boolean = false,
    val onRailLevelViewChange: (Boolean) -> Unit = {},
    /** Decision 1970: a line's page shows the line alone on the network overview. */
    val onShowLineOnOverview: ((LineSummary) -> Unit)? = null,
    /** Decision 2007: the map downloads of the settings panel's storage tab. */
    val packDownloadHub: MapPackDownloadHub? = null,
    /** Decision 2034: the network's records and its postcard; `null` where there is no game to read. */
    val networkRecords: NetworkRecordsProps? = null,
    /** Decision 2223: the goals and the opening festival; `null` where there is no game to read. */
    val goals: GoalsPanelProps? = null,
    val passport: PassportPanelProps? = null,
    /** Decision 2479: interactive finance books, fares, day pass, and loans. */
    val financeWrite: FinanceWriteBindings? = null,
    /** Decision 2485: insolvency countdown, direct Loans tab request, and challenge free-play lock. */
    val insolvencyBannerFlow: StateFlow<InsolvencyBannerState?> = EmptyOperationalFlows.insolvencyBanner,
    val financeTabRequest: FinanceTabRequest? = null,
    val isFreePlayLockedFlow: StateFlow<Boolean> = EmptyOperationalFlows.isFreePlayLocked,
)

/** Decision 1842: [resolveNetworkOverviewLayout] for the HUD's window. */
private val LocalNetworkOverviewLayout = compositionLocalOf {
    NetworkOverviewLayout(NetworkOverviewStage.CORNER, canResize = false, bodyHeight = NETWORK_OVERVIEW_MIN_BODY_DP)
}

/**
 * Decision 1191 & 1193 (ANDROID-UI-PHASE2-3D-FIRST & ANDROID-UI-PHASE3-TABLET-FOLDABLE):
 * - Opens directly into Filament 3D by default (with legacy 2D tucked inside
 *   Settings as a transitional fallback and still honoring `--ez map3d false`).
 * - Enforces `ipad-layout-1120` on tablets, unfolded foldables & DeX (`>= 680.dp`
 *   width, `>= 480.dp` height): no permanent sidebar, no side-by-side rail + panel;
 *   uses a compact bottom floating tool dock and a single trailing floating card
 *   capped at `min(380.dp, maxWidth * 0.45f)` with smooth 3D camera framing shift.
 * - Auto-degrades to snug `wrapContentHeight()` bottom drawers when narrowed below
 *   `680.dp` (split-screen / cover screen / Z Flip 8 portrait), and retains
 *   compact-height trailing rail on `< 480.dp` phone landscape.
 * - Isolates high-frequency `WorldFrame` (10 Hz) and `Stats3D` (2 Hz) reads to
 *   leaf composables (`FOLLOW-FPS-SWIFTUI`) and supports hardware keyboard shortcuts.
 */
@Composable
fun GameScreen(
    session: GameSession,
    themePreference: ThemePreference = ThemePreference.SYSTEM,
    onThemePreferenceChange: (ThemePreference) -> Unit = {},
    initialMode: ViewMode = ViewMode.MAP_3D,
    initialPreset: CameraPreset3D = CameraPreset3D.TAIPEI,
    initialPanel: HudPanel = HudPanel.NONE,
    initialLowPower3D: Boolean = false,
    initialRenderTier3D: RenderTier3D = if (initialLowPower3D) RenderTier3D.LOW_POWER else RenderTier3D.AUTO,
    onRenderTier3DChange: (RenderTier3D) -> Unit = {},
    initialShowDevTelemetry: Boolean = false,
    onShowDevTelemetryChange: (Boolean) -> Unit = {},
    preferOpenGL3D: Boolean = false,
    onPreferOpenGL3DChange: (Boolean) -> Unit = {},
    initialGraphicsNotice: GraphicsFallbackNotice? = null,
    /** Decisions 1814 & 1829: the 3D backend being tried, `null` once it runs stably or is closed. */
    onGraphicsProbeChange: (GraphicsBackend3D?) -> Unit = {},
    /** Decision 1829: the player went to 3D in a game that opened on the 2D map. */
    onReturnTo3D: () -> Unit = {},
    initialFocusX: Float? = null,
    initialFocusZ: Float? = null,
    initialFocusDistance: Float? = null,
    // Supply only while editing an uncommitted draft. Catalog purchases are immediate.
    onCancelMapDraft: (() -> Unit)? = null,
    // Decision 1419: the way out of the page shown when the game cannot be opened.
    onCloseGame: (() -> Unit)? = null,
    // Decision 1769: shared memory/thermal/4 GB device guard owned by MainActivity.
    runtimeGuard: RuntimeMemoryThermalController? = null,
    // Decision 1811: Play Store paywall master switch (default fail-open for closed beta).
    storeConfiguration: PlayStoreConfiguration = PlayStoreConfiguration.current,
    // Decision 2556: Google Play's side of it, owned by MainActivity; `null` in a preview.
    billing: PlayBillingCoordinator? = null,
) {
    // Only low-frequency structural state is collected at the outer scaffold.
    val state by session.state.collectAsStateWithLifecycle()
    val speed by session.speed.collectAsStateWithLifecycle()
    val scene3d by session.scene3d.collectAsStateWithLifecycle()
    // Decision 1744: the live world's map, for the 2D base map's tiles.
    val liveRegion by session.region.collectAsStateWithLifecycle()
    val notice by session.notice.collectAsStateWithLifecycle()

    var mode by remember { mutableStateOf(initialMode) }
    var preset by remember { mutableStateOf(initialPreset) }
    var activePanel by remember { mutableStateOf(initialPanel) }
    var renderTier by remember { mutableStateOf(initialRenderTier3D) }
    val lowPower3D = renderTier == RenderTier3D.LOW_POWER
    var showDevTelemetry by remember { mutableStateOf(initialShowDevTelemetry) }
    var activePreferOpenGL3D by remember { mutableStateOf(preferOpenGL3D) }
    var graphicsNotice by remember { mutableStateOf(initialGraphicsNotice) }
    var engineRecreateNonce by remember { mutableIntStateOf(0) }
    var recreating3DEngine by remember { mutableStateOf(false) }
    var hudHidden by remember { mutableStateOf(false) }
    // Decision 1419: the followed train by its own number, which stays when trains are
    // bought, sold or reordered; `null` while the 3D map still picks one to follow.
    var followedTrainId by remember { mutableStateOf<Long?>(null) }
    var selectedLineIndex by remember { mutableStateOf<Int?>(null) }
    // Decision 1862: the lines panel shows its air routes page.
    var airRoutesOpen by remember { mutableStateOf(false) }
    var selectedStationIndex by remember { mutableStateOf<Int?>(null) }
    // Decision 2485: one-shot request opening Finance directly on the Loans tab.
    var financeTabRequest by remember { mutableStateOf<FinanceTabRequest?>(null) }
    var financeTabNonce by remember { mutableLongStateOf(0L) }
    LaunchedEffect(activePanel) {
        if (activePanel != HudPanel.FINANCE) financeTabRequest = null
    }
    // Decision 1970: the line the network overview shows alone, by its own id; every line for `null`.
    var overviewLineId by remember { mutableStateOf<Long?>(null) }
    // Decision 1970: a followed train seen from low over its rails; off at the start of every ride.
    var railLevelView by remember { mutableStateOf(false) }
    // Decision 2314: the passport's page last chosen.
    var passportTab by rememberSaveable { mutableStateOf(PassportTab.STAMPS) }
    var focusTarget by remember { mutableStateOf<SceneFocusTarget?>(null) }
    var focusNonce by remember { mutableLongStateOf(0L) }
    var lastActiveSpeed by remember {
        mutableStateOf(if (speed == Speed.PAUSED) Speed.X10 else speed)
    }
    var cameraFramingShift by remember { mutableStateOf(CameraFramingShift()) }
    // Decision 1853: the station cutaway covers the game; the 3D map stands still under it.
    var stationCutawayOpen by remember { mutableStateOf(false) }
    val openStationCutaway = remember { { stationCutawayOpen = true } }

    // Kept in a StateFlow so 2 Hz render telemetry never recomposes GameScreen or FilamentMap3D.
    val stats3dFlow = remember { MutableStateFlow<Stats3D?>(null) }
    val cameraBridge = remember { Camera3DControlBridge() }
    // Decision 2325: the 3D map's photo mode. The HUD is put away while it is open.
    val photoMode = remember { PhotoMode() }
    // Decision 2405: the followed train driven by hand. The 3D map is shown the game through it, driving or not.
    val manualDriveScope = rememberCoroutineScope()
    val drivingContext = LocalContext.current
    val drivingPreview = LocalInspectionMode.current
    val manualDrive = remember(session) {
        // Decision 2440: a trip challenge may go over to another train of the line.
        val port = SessionManualDrivePort(session) { trainId ->
            followedTrainId = trainId
            session.followTrain(trainId)
        }
        ManualDriveController(port, manualDriveScope, if (drivingPreview) null else AppPreferencesStore(drivingContext).manualDriveChallenge)
    }
    val isDriving by remember(manualDrive) { manualDrive.state.map { it != null }.distinctUntilChanged() }
        .collectAsStateWithLifecycle(initialValue = false)
    LaunchedEffect(manualDrive) { manualDrive.relayFrames() }
    LaunchedEffect(manualDrive) { manualDrive.relayFollowed() }
    LaunchedEffect(manualDrive, isDriving) {
        while (isDriving) withFrameNanos { manualDrive.step(it) }
    }
    // Another game has another controller: the one before lets go of its train.
    DisposableEffect(manualDrive) { onDispose { manualDrive.end() } }
    val rootFocusRequester = remember { FocusRequester() }
    val dark = AlongTheme.colors.isDark

    val setSpeedTrackingLast: (Speed) -> Unit = { chosen ->
        if (chosen != Speed.PAUSED) lastActiveSpeed = chosen
        session.setSpeed(chosen)
    }
    val updateRenderTier: (RenderTier3D) -> Unit = { nextTier ->
        renderTier = nextTier
        onRenderTier3DChange(nextTier)
    }
    LaunchedEffect(engineRecreateNonce) {
        if (engineRecreateNonce > 0) {
            withFrameNanos { }
            recreating3DEngine = false
        }
    }
    val updatePreferOpenGL3D: (Boolean) -> Unit = { enabled ->
        if (enabled != activePreferOpenGL3D) {
            activePreferOpenGL3D = enabled
            onPreferOpenGL3DChange(enabled)
            if (mode == ViewMode.MAP_3D) {
                stats3dFlow.value = null
                recreating3DEngine = true
                engineRecreateNonce += 1
            }
        }
    }
    val handle3DUnavailable: () -> Unit = {
        stats3dFlow.value = null
        mode = ViewMode.MAP_2D
        graphicsNotice = GraphicsFallbackNotice.FALLBACK_TO_2D
    }
    val audio = LocalAudioEngine.current
    val setFollowedTrain: (Long?) -> Unit = { id ->
        if (id != followedTrainId) {
            audio?.onCabFollowTargetChanged(id)
        }
        followedTrainId = id
        session.followTrain(id)
    }
    // Decision 1708: every line's stops the small map has seen (from the open line
    // card), to draw each line in its own colour; emptied when the world changes.
    val miniMapLineStopsFlow = remember { MutableStateFlow<Map<Long, MiniMapLineStops>>(emptyMap()) }
    LaunchedEffect(session) {
        session.selectedLineDetail.collect { detail ->
            if (detail != null) miniMapLineStopsFlow.value = withMiniMapLineStops(miniMapLineStopsFlow.value, detail)
        }
    }
    // Decision 1842: and every line's at once, when the network overview opens.
    LaunchedEffect(session) {
        session.networkLineStops.collect { known ->
            if (known.isNotEmpty()) miniMapLineStopsFlow.value = miniMapLineStopsFlow.value + known
        }
    }
    val resetSelectionForWorldSwap: () -> Unit = {
        miniMapLineStopsFlow.value = emptyMap()
        selectedLineIndex = null
        overviewLineId = null
        airRoutesOpen = false
        selectedStationIndex = null
        // Decision 2440: another world's train is not the one driven, and no trip's card comes up over it.
        manualDrive.end()
        setFollowedTrain(null)
        if (preset == CameraPreset3D.LIVE_TRAIN) {
            preset = CameraPreset3D.TAIPEI
        }
        photoMode.worldChanged()
    }
    // Decision 1421: a new game or another save takes the screen at once when
    // nothing of the player's would be lost, and after they answered otherwise.
    var pendingWorldSwitch by remember { mutableStateOf<PendingWorldSwitch?>(null) }
    val context = LocalContext.current
    val resources = LocalResources.current
    // Decision 1672: the 3D corner small map's open state, kept across launches.
    val inspectionMode = LocalInspectionMode.current
    // Decision 1721: where the other regions' 3D packs are downloaded (decision 1717).
    val regionalPackRoot = remember(context, inspectionMode) {
        if (inspectionMode) null else RegionalM3daPackLocator.packRoot(context.applicationContext.filesDir)
    }
    // Decision 1744: where the other maps' 2D base maps are downloaded.
    val basemapPackRoot = remember(context, inspectionMode) {
        if (inspectionMode) null else RegionalBasemapPackLocator.packRoot(context.applicationContext.filesDir)
    }
    // Decision 2232: Google Play Asset Delivery source for the four on-demand overseas
    // regional packs (zero public HTTP CDN URLs; safely degrades in preview or non-Play installs).
    val playAssetDelivery = remember(context, inspectionMode) {
        if (inspectionMode) UnavailablePlayAssetPackDeliverySource else PlayAssetDeliveryFactory.create(context)
    }
    DisposableEffect(playAssetDelivery) {
        playAssetDelivery.refresh()
        onDispose { playAssetDelivery.close() }
    }
    // Decision 2007 & 2232: on-demand map downloads via Google Play Asset Delivery
    // (no public CDN URLs; HTTP manifest parameters remain null).
    val packDownloadScope = rememberCoroutineScope()
    val packDownloadHub = remember(regionalPackRoot, basemapPackRoot, packDownloadScope, playAssetDelivery, session) {
        if (regionalPackRoot == null || basemapPackRoot == null) {
            null
        } else {
            MapPackDownloadHub(
                sceneRoot = regionalPackRoot,
                basemapRoot = basemapPackRoot,
                scope = packDownloadScope,
                sceneManifestUrl = null,
                basemapManifestUrl = null,
                playAssetDelivery = playAssetDelivery,
                // Decision 2250: the store's dialog may end in the game being updated and started again.
                beforeConfirmation = { session.autosaveIfChanged() },
            )
        }
    }
    PlayConfirmationDialogHost(playAssetDelivery) { accepted -> packDownloadHub?.confirmationAnswered(accepted) }
    val regionalPackReloadToken = packDownloadHub?.scene3DReloadToken?.collectAsStateWithLifecycle()?.value ?: 0
    // Decision 2012: the open 2D map and the network overview follow the 2D base maps on the disk.
    val basemapReloadToken = packDownloadHub?.basemapReloadToken?.collectAsStateWithLifecycle()?.value ?: 0
    val packStorageRefreshToken = packDownloadHub?.storageRefreshToken?.collectAsStateWithLifecycle()?.value ?: 0
    val basemapExternalRoots by produceState<Map<String, File>>(
        initialValue = emptyMap(),
        playAssetDelivery,
        basemapReloadToken,
        packStorageRefreshToken,
    ) {
        value = withContext(Dispatchers.IO) { playAssetDelivery.externalBasemapRoots() }
    }
    val miniMapPrefs = remember(context, inspectionMode) {
        if (inspectionMode) null else AppPreferencesStore(context)
    }
    var miniMap3DExpanded by remember { mutableStateOf(miniMapPrefs?.loadMiniMap3DExpanded() ?: true) }
    val setMiniMap3DExpanded: (Boolean) -> Unit = { expanded ->
        miniMap3DExpanded = expanded
        miniMapPrefs?.saveMiniMap3DExpanded(expanded)
    }
    // Decision 1838: closed at the start of every ride, and apart from the kept choice.
    var miniMapOpenedWhileFollowing by remember { mutableStateOf(false) }
    // Decision 1842: the network overview opens over half the screen; the player makes it the whole of a
    // narrow window. The HUD, which knows the window, reports the size it is drawn at.
    var networkOverviewFullRequested by remember { mutableStateOf(false) }
    var networkOverviewStage by remember { mutableStateOf(NetworkOverviewStage.CORNER) }
    val networkOverviewFull = networkOverviewStage == NetworkOverviewStage.FULL
    // Decision 1950: its layer, kept across launches, none at first.
    var networkOverviewLayer by remember { mutableStateOf(miniMapPrefs?.loadNetworkOverviewLayer()) }
    val creditLanguage = rememberCreditLanguage()
    // Decision 1712 (YEO-4): the 3D map's clay overview, kept across launches, off at first.
    var clayOverview by remember { mutableStateOf(miniMapPrefs?.loadClayOverview() ?: CLAY_OVERVIEW_DEFAULT) }
    val setClayOverview: (Boolean) -> Unit = { enabled ->
        clayOverview = enabled
        miniMapPrefs?.saveClayOverview(enabled)
    }
    // Decision 2017: the festive decorations, kept across launches, on at first.
    var festiveDecorations by remember { mutableStateOf(miniMapPrefs?.loadFestiveDecorations() ?: FESTIVE_DECORATIONS_DEFAULT) }
    val setFestiveDecorations: (Boolean) -> Unit = { enabled ->
        festiveDecorations = enabled
        miniMapPrefs?.saveFestiveDecorations(enabled)
    }
    // Decision 2330: kept for when the 3D map draws street traffic; nothing here draws it yet.
    var trafficDensity by remember { mutableStateOf(miniMapPrefs?.loadTrafficDensity() ?: Map3DTrafficDensity.NORMAL) }
    val setTrafficDensity: (Map3DTrafficDensity) -> Unit = { density ->
        trafficDensity = density
        miniMapPrefs?.saveTrafficDensity(density)
    }
    // Decision 2534: a new game's money rules and deeper economy, kept across launches.
    val newGameOptions = remember(miniMapPrefs) {
        NewGameOptionsEditing(miniMapPrefs?.loadNewGameOptions() ?: NewGameOptions()) { miniMapPrefs?.saveNewGameOptions(it) }
    }
    // Decision 2223: the opening festival, its badges kept on the device and never in a save.
    val openingFestival = remember(context, inspectionMode) {
        OpeningFestival(miniMapPrefs?.openingEvent ?: InMemoryOpeningEventStore())
    }
    // Decision 1734: the player's train look per line (decision 1732), kept on the device and
    // never in a save; a choice is written at once and the 3D map draws it on its next frame.
    val trainLiveryStore = remember(context, inspectionMode) {
        if (inspectionMode) InMemoryTrainLiveryPreferenceStore() else SharedPreferencesTrainLiveryPreferenceStore(context)
    }
    var trainLiveryOverrides by remember(trainLiveryStore) { mutableStateOf(trainLiveryStore.load()) }
    val trainLiveryChoices = remember(trainLiveryOverrides) { TrainLiveryPicker.choicesOf(trainLiveryOverrides) }
    val chooseTrainLivery: (String, TrainLiveryChoice) -> Unit = { lineKey, choice ->
        trainLiveryOverrides = TrainLiveryPicker.choose(trainLiveryStore, lineKey, choice)
    }
    val resetTrainLiveries: () -> Unit = {
        trainLiveryOverrides = TrainLiveryPicker.reset(trainLiveryStore)
    }
    // Decision 2034: the network's records and its postcard. The name is kept on the device, the look only while the
    // screen is there; both pages tell of the one moment the first of them was opened at.
    var recordsOverPostcard by remember { mutableStateOf(false) }
    var postcardCompanyName by remember { mutableStateOf(miniMapPrefs?.loadPostcardCompanyName().orEmpty()) }
    var postcardDark by remember { mutableStateOf<Boolean?>(null) }
    var postcardMapStyle by remember { mutableStateOf(miniMapPrefs?.loadPostcardMapStyle() ?: PostcardMapStyle.STANDARD) }
    var writingText by remember { mutableStateOf(false) }
    val networkRecordsOpen = activePanel.showsNetworkRecords
    LaunchedEffect(session, networkRecordsOpen) { if (networkRecordsOpen) session.requestNetworkSnapshot() }
    val networkSnapshot by session.networkSnapshot.collectAsStateWithLifecycle()
    val networkRecords by produceState<NetworkRecords?>(initialValue = null, networkSnapshot) {
        value = networkSnapshot?.let { withContext(Dispatchers.Default) { NetworkRecords.of(it) } }
    }
    val showRecordsPage: (NetworkRecordsPages) -> Unit = { next ->
        recordsOverPostcard = next.recordsOverPostcard
        activePanel = next.panel
    }
    val networkRecordsPages = { NetworkRecordsPages(activePanel, recordsOverPostcard) }
    // The orbit camera at 10 Hz at most, read only by the small map's fan and the station pins.
    val cameraOrbitFlow = remember { MutableStateFlow<CameraOrbitalState?>(null) }
    val noCameraOrbitFlow = remember { MutableStateFlow<CameraOrbitalState?>(null) }
    // Decision 1708: the 2D camera's visible area, read only by the small map's box,
    // and where the small map sends the 2D camera (not replayed when the 2D map opens again).
    val map2DViewportFlow = remember { MutableStateFlow<MiniMap2DViewport?>(null) }
    val map2DCameraRequests = remember {
        MutableSharedFlow<MiniMap2DCameraRequest>(extraBufferCapacity = 1, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    }
    LaunchedEffect(mode) {
        if (mode != ViewMode.MAP_2D) map2DViewportFlow.value = null
        // Decision 1829: nothing but the player's own choice leaves 2D for 3D.
        if (mode == ViewMode.MAP_3D && initialMode == ViewMode.MAP_2D) onReturnTo3D()
    }
    // Decision 1703: which settings tab opens; the 3D map's OpenStreetMap credit opens the sources tab.
    var settingsInitialTab by remember { mutableIntStateOf(0) }
    // Decision 1741: the five launch maps (GameCore's list, else decision 1738's own) and the
    // free first map kept on the device (decision 1672's first layer).
    val launchRegions = remember(inspectionMode) {
        if (inspectionMode) LaunchRegions.FALLBACK else LaunchRegions.load { GameCoreNative.supportedRegionsJson() }
    }
    var starterFreeMap by remember { mutableStateOf(miniMapPrefs?.loadStarterFreeMap()) }
    // Decision 1748: the first five minutes' coach steps done or dismissed, kept on the device.
    var coachDone by remember { mutableStateOf(miniMapPrefs?.loadCoachStepsDone() ?: emptySet()) }
    val updateCoachDone: (Set<CoachStep>) -> Unit = { next ->
        if (next != coachDone) {
            coachDone = next
            miniMapPrefs?.saveCoachStepsDone(next)
        }
    }
    // Decision 1811 (A3): keep New Game filtered to regions whose 2D base map
    // and 3D scene pack are bundled in the APK or validly installed on disk.
    val availableRegionIds by produceState(
        initialValue = LaunchRegions.BUNDLED_IDS,
        basemapPackRoot,
        regionalPackRoot,
        playAssetDelivery,
        inspectionMode,
        // Decision 2007 & 2232: a map just downloaded (locally or via PAD) can be begun at once.
        packStorageRefreshToken,
    ) {
        value = if (inspectionMode) {
            LaunchRegions.BUNDLED_IDS
        } else {
            withContext(Dispatchers.IO) {
                LaunchRegions.availableIds(
                    basemapPackRoot = basemapPackRoot,
                    m3daPackRoot = regionalPackRoot,
                    externalBasemapRoots = playAssetDelivery.externalBasemapRoots(),
                    externalM3daRoots = playAssetDelivery.externalM3daRoots(),
                )
            }
        }
    }
    // Decision 2556: what the player owns, from Google Play; nothing is asked while the paywall is off.
    val mapStore = billing?.snapshot?.collectAsStateWithLifecycle()?.value
    var mapUnlockOpen by rememberSaveable { mutableStateOf(false) }
    val regionEntitlement = RegionEntitlement(
        chosenFreeMap = mapStore?.starterRegion ?: starterFreeMap,
        unlockedAll = mapStore?.unlockedAll == true,
        paywallActive = storeConfiguration.isPaywallActive,
        storeLedger = mapStore?.ledger,
    )
    val regionPicker = remember(launchRegions, regionEntitlement, availableRegionIds) {
        NewRegionPicker.state(launchRegions, regionEntitlement, availableRegionIds)
    }
    val recordFreeMap: (IapRegion) -> Unit = { region ->
        if (starterFreeMap == null) {
            starterFreeMap = region
            miniMapPrefs?.saveStarterFreeMap(region)
        }
        billing?.claimStarter(region)
    }
    val performWorldSwitch: (PendingWorldSwitch, String?) -> Unit = { request, saveFirstAs ->
        resetSelectionForWorldSwap()
        when (request) {
            is PendingWorldSwitch.LoadSave ->
                session.loadSaveSlot(request.slot, saveFirstAs = saveFirstAs)
            is PendingWorldSwitch.FreshDemo ->
                session.startFreshDemo(request.label, saveFirstAs = saveFirstAs)
            is PendingWorldSwitch.TaiwanNewGame ->
                session.startTaiwanNewGame(
                    request.label,
                    managementMode = request.managementMode,
                    options = request.options,
                    saveFirstAs = saveFirstAs,
                )
            is PendingWorldSwitch.RegionNewGame ->
                session.startRegionNewGame(
                    request.label,
                    request.regionId,
                    managementMode = request.managementMode,
                    options = request.options,
                    saveFirstAs = saveFirstAs,
                ) { request.claimedFreeMap?.let(recordFreeMap) }
        }
    }
    val requestWorldSwitch: (PendingWorldSwitch) -> Unit = { request ->
        if (session.needsConfirmBeforeSwitch()) {
            pendingWorldSwitch = request
        } else {
            performWorldSwitch(request, null)
        }
    }
    // Decision 1741 & 1811: a locked or unbundled map starts nothing; an unknown one neither.
    val startRegionNewGame: (String, String, Boolean) -> Unit = { label, regionId, managementMode ->
        val decision = NewRegionPicker.decide(regionId, regionEntitlement, availableRegionIds)
        if (decision is RegionLaunchDecision.Launch) {
            requestWorldSwitch(
                PendingWorldSwitch.RegionNewGame(label, decision.regionId, managementMode, decision.claimedFreeMap, newGameOptions.options),
            )
        } else if (decision == RegionLaunchDecision.Locked) {
            mapUnlockOpen = billing != null
        }
    }
    // Decision 1741: the advisor cards read GameCore's live snapshots through LocalLiveAdvisorTelemetry.
    val advisorTelemetryState = session.advisorTelemetry.collectAsStateWithLifecycle()
    // Decision 2214: the real lines for sale read and buy through this.
    val realLineSales = remember(session) {
        RealLineSales(
            session.realLines, session::offerRealLines, session::closeRealLineOffer, session::acquireRealLines, session::dismissRealLineAcquired,
        )
    }
    // Decision 1870: the line card's headway for each period reads and changes the game through this.
    val lineHeadwayEditing = remember(session) { LineHeadwayEditing(session.lineHeadways, session::setLinePeriodHeadway) }
    // Decision 2314: the sights and the local food; the ★ and the goals open it, each at its own page.
    val passportProps = PassportPanelProps(
        state = session.passport,
        regionId = liveRegion?.regionId,
        tab = passportTab,
        onTab = { passportTab = it },
        onLook = session::openPassport,
        onOpen = { tab ->
            val isShown = activePanel == HudPanel.PASSPORT && passportTab == tab
            passportTab = tab
            activePanel = if (isShown) HudPanel.NONE else HudPanel.PASSPORT
        },
    )
    // Decision 2314: the line page's train length control does the same.
    val trainCarsEditing = remember(session) {
        TrainCarsEditing(
            session.trainCars, session::openTrainCars, session::lookAgainAtTrainCars, session::closeTrainCars, session::pressTrainCars,
        )
    }

    // Decision 2527: the money rules, contracts and freight on the settings, finance, station and line pages.
    val contractsFreightEditing = remember(session) {
        ContractsFreightEditing(
            session.contractsFreight, session.actionFeedback, session::refreshContractsFreight, session::changeContractsFreight, session::clearActionFeedback,
        )
    }

    // Decision 2464: the line page's train appearance, and what the player's maps let it wear.
    val appearanceAccess = remember(regionEntitlement) { TrainAppearanceAccess.of(regionEntitlement) }
    LaunchedEffect(session, appearanceAccess) { session.setTrainAppearanceAccess(appearanceAccess) }
    val trainAppearance by session.trainAppearance.collectAsStateWithLifecycle()
    val trainAppearanceEditing = remember(session, miniMapPrefs, regionalPackRoot, playAssetDelivery, regionalPackReloadToken) {
        TrainAppearanceEditing(
            state = session.trainAppearance,
            watch = session::watchTrainAppearance,
            choose = session::chooseTrainAppearance,
            drawableSets = {
                withContext(Dispatchers.IO) {
                    WornTrainModels.drawable(
                        RegionalM3daRuntimeResolver.wornTrainSources(
                            session.region.value, regionalPackRoot, AndroidInstalledSceneAssets(context.applicationContext.assets),
                            playAssetDelivery::externalRootFor,
                        ),
                    )
                }
            },
            tipSeen = { miniMapPrefs?.loadTrainAppearanceTipSeen() ?: true },
            rememberTipSeen = { miniMapPrefs?.saveTrainAppearanceTipSeen() },
        )
    }

    // Decision 1421: the game drew a frame and ran on for a while, so the save
    // it opened did not end the app; the cold start's mark goes.
    val isRunning = state is SessionState.Running
    LaunchedEffect(isRunning) {
        if (isRunning) {
            session.frame.first { it != null }
            delay(LAUNCH_STABLE_MILLIS)
            session.markLaunchStable()
        }
    }
    // Decision 1938: time stands still while the player looks at what the real lines cost.
    val realLineCardOpen = isRunning && !hudHidden && activePanel == HudPanel.BUILD
    LaunchedEffect(session, realLineCardOpen) { session.setRealLineCardOpen(realLineCardOpen) }
    val togglePanel: (HudPanel) -> Unit = { target ->
        if (hudHidden) hudHidden = false
        if (target == HudPanel.SETTINGS) settingsInitialTab = 0
        if (target == HudPanel.FINANCE) financeTabRequest = null
        val next = if (activePanel == target) HudPanel.NONE else target
        if (next != HudPanel.NONE && next != activePanel) {
            audio?.playSfx(GameSfxCue.WHOOSH)
        }
        activePanel = next
        if (next == HudPanel.LINES || next == HudPanel.STATIONS || next == HudPanel.FINANCE || next == HudPanel.BUILD) {
            session.requestOperationalRefresh()
        }
    }
    // Decision 2485: direct jump from insolvency countdown / slowdown banner to Finance -> Loans tab.
    val openFinanceLoans: () -> Unit = {
        hudHidden = false
        financeTabNonce += 1L
        financeTabRequest = FinanceTabRequest(FinancePanelTab.LOANS, financeTabNonce)
        if (activePanel != HudPanel.FINANCE) {
            audio?.playSfx(GameSfxCue.WHOOSH)
        }
        activePanel = HudPanel.FINANCE
        session.dismissInsolvencySlowdownNotice()
        session.requestOperationalRefresh()
        session.refreshEconomyDetail()
    }
    val openPhotoMode: () -> Unit = {
        cameraBridge.photo?.let { map ->
            if (photoMode.open(map)) {
                activePanel = HudPanel.NONE
                hudHidden = true
                cameraFramingShift = CameraFramingShift()
                networkOverviewStage = NetworkOverviewStage.CORNER
                // What is collected already, for the postcard near the camera.
                session.openPassport()
            }
        }
    }
    var stopAssist by remember { mutableStateOf(miniMapPrefs?.loadManualDriveStopAssist() ?: true) }
    val setStopAssist: (Boolean) -> Unit = { on ->
        stopAssist = on
        miniMapPrefs?.saveManualDriveStopAssist(on)
        manualDrive.setAssist(on)
    }
    // The one for as long as the game is, so that the HUD is not composed anew for it.
    val manualDriveEntry = remember(manualDrive, audio) {
        ManualDriveEntry(
            canDrive = manualDrive::canDrive,
            start = {
                activePanel = HudPanel.NONE
                cameraFramingShift = CameraFramingShift()
                networkOverviewStage = NetworkOverviewStage.CORNER
                // Driven at 1×; the space bar afterwards goes on at that too.
                lastActiveSpeed = Speed.X1
                audio?.playSfx(GameSfxCue.WHOOSH)
                manualDrive.start(stopAssist)
            },
        )
    }
    val closePhotoMode: () -> Unit = {
        photoMode.close()
        hudHidden = false
    }
    // It also ends by itself, when the map under it goes: the HUD comes back all the same.
    var photoModeWasOpen by remember { mutableStateOf(false) }
    LaunchedEffect(photoMode.isOpen) {
        if (photoModeWasOpen && !photoMode.isOpen) hudHidden = false
        photoModeWasOpen = photoMode.isOpen
    }
    // Decision 2325: another map's camera, light and postcards are not this one's.
    var photoWorld by remember { mutableStateOf(liveRegion) }
    LaunchedEffect(liveRegion, state is SessionState.Running) {
        if (photoMode.isOpen && (photoWorld != liveRegion || state !is SessionState.Running)) photoMode.worldChanged()
        photoWorld = liveRegion
    }
    val selectLine: (Int?) -> Unit = { idx ->
        selectedLineIndex = idx
        session.selectLine(idx)
    }
    val selectStation: (Int?) -> Unit = { idx ->
        selectedStationIndex = idx
        session.selectStation(idx)
    }
    val openLineFromStation: (Int) -> Unit = { lineIdx ->
        hudHidden = false
        selectedLineIndex = lineIdx
        airRoutesOpen = false
        session.selectLine(lineIdx)
        activePanel = HudPanel.LINES
    }
    val openStationFromMapOrLine: (Int) -> Unit = { stationIdx ->
        hudHidden = false
        selectedStationIndex = stationIdx
        session.selectStation(stationIdx)
        activePanel = HudPanel.STATIONS
    }
    val openSourcesAndLicences: () -> Unit = {
        if (photoMode.isOpen) photoMode.close()
        manualDrive.end()
        hudHidden = false
        settingsInitialTab = SETTINGS_TAB_SOURCES
        activePanel = HudPanel.SETTINGS
    }
    val focusStationIn3D: (StationPlace) -> Unit = { station ->
        mode = ViewMode.MAP_3D
        if (preset == CameraPreset3D.LIVE_TRAIN) {
            preset = CameraPreset3D.TAIPEI
            manualDrive.end()
            setFollowedTrain(null)
        }
        focusNonce += 1L
        focusTarget = SceneFocusTarget(
            x = station.sceneX,
            y = station.sceneY + 12f,
            z = station.sceneZ,
            distance = 360f,
            nonce = focusNonce,
        )
    }
    val selectPreset: (CameraPreset3D) -> Unit = { chosen ->
        mode = ViewMode.MAP_3D
        // Decision 1970: a camera chosen, the follow camera again too, is that camera as it always was.
        railLevelView = false
        preset = chosen
        if (chosen != CameraPreset3D.LIVE_TRAIN) {
            manualDrive.end()
            setFollowedTrain(null)
        }
    }
    val followTrainById: (Long?) -> Unit = { trainId ->
        mode = ViewMode.MAP_3D
        manualDrive.goingOver(trainId)
        setFollowedTrain(trainId)
        preset = CameraPreset3D.LIVE_TRAIN
    }
    val isFollowingTrain = mode == ViewMode.MAP_3D && preset == CameraPreset3D.LIVE_TRAIN
    // Decision 2584: the welcome of the sightseeing train followed.
    val tourTrainGreeting = rememberTourTrainGreeting(
        session, isFollowingTrain, speed, isDriving, (state as? SessionState.Running)?.map?.stations.orEmpty(), trainAppearance.setKeysByLineIndex,
    )
    // Decision 2314: a ride taken at rail level unlocks the local food of the station it ends at.
    LaunchedEffect(session, railLevelView, isFollowingTrain) { session.isRidingAtRailLevel = railLevelView && isFollowingTrain }
    LaunchedEffect(isFollowingTrain) {
        if (!isFollowingTrain) miniMapOpenedWhileFollowing = false
        if (!isFollowingTrain) railLevelView = false
        if (!isFollowingTrain) audio?.onCabFollowTargetChanged(null)
    }
    // Decision 2491: when in LIVE_TRAIN follow mode without a selected player train, allow
    // IdleFollowTargetSelector to smoothly track the nearest unbought ambient real train.
    LaunchedEffect(session, isFollowingTrain, followedTrainId) {
        val wantIdle = isFollowingTrain && followedTrainId == null
        val orbit = cameraOrbitFlow.value
        session.setIdleFollowUnbought(
            active = wantIdle,
            focusSceneX = orbit?.targetX ?: 0.0,
            focusSceneZ = orbit?.targetZ ?: 0.0,
        )
    }
    // Decision 2405: no train on the 3D map to drive.
    val canGoOnDriving = isFollowingTrain && state is SessionState.Running
    LaunchedEffect(manualDrive, canGoOnDriving) { if (!canGoOnDriving) manualDrive.end() }
    val stopFollow: () -> Unit = {
        preset = CameraPreset3D.TAIPEI
        manualDrive.end()
        setFollowedTrain(null)
    }
    // Decision 1970: the overview, a line alone on it, and that line's page ([NetworkLineBridge]).
    val networkLineBridge = { NetworkLineBridge(activePanel, overviewLineId, selectedLineIndex) }
    val goAlongBridge: (NetworkLineBridge) -> Unit = { next ->
        hudHidden = false
        if (next.panel == HudPanel.NETWORK && activePanel != HudPanel.NETWORK) networkOverviewFullRequested = false
        if (next.panel == HudPanel.LINES) {
            airRoutesOpen = false
            selectLine(next.selectedLineIndex)
        }
        overviewLineId = next.focusedLineId
        activePanel = next.panel
    }
    val openNetworkOverview: () -> Unit = { goAlongBridge(networkLineBridge().overviewOpened()) }
    val showLineOnOverview: (LineSummary) -> Unit = { line -> goAlongBridge(networkLineBridge().overviewOpenedAt(line)) }
    // Decision 1842: what a tap on the network overview does ([networkOverviewStep]); the flight is the small map's.
    val networkFlightScope = rememberCoroutineScope()
    val networkFlight = remember { arrayOfNulls<Job>(1) }
    val performNetworkStep: (List<StationPlace>, NetworkOverviewStep) -> Unit = { stations, step ->
        networkFlight[0]?.cancel()
        step.followTrainId?.let { followTrainById(it) }
        if (step.stage == NetworkOverviewStage.CORNER) activePanel = HudPanel.NONE
        step.selectStationIndex?.let { selectStation(it) }
        step.flyTo?.let { to ->
            val station = stations.firstOrNull { it.index == step.selectStationIndex }
            val from = cameraOrbitFlow.value
            val height = station?.let { it.sceneY + 12f } ?: from?.targetY?.toFloat() ?: 12f
            val distance = if (station != null) 360f else from?.distance?.toFloat() ?: 1200f
            // Decision 1894: the 3D map draws nothing under the whole-screen overview, so it does not say where
            // its camera went; the overview's mark and the next flight need to know.
            if (networkOverviewFull && mode == ViewMode.MAP_3D && from != null) {
                cameraOrbitFlow.value =
                    from.copy(targetX = to.x, targetY = height.toDouble(), targetZ = to.y, distance = distance.toDouble())
            }
            when {
                mode == ViewMode.MAP_2D -> SceneGeoFrame.of(liveRegion, stations)?.let { geo ->
                    map2DCameraRequests.tryEmit(
                        MiniMap2DCameraRequest(MiniMapLatLon(geo.latitude(to.y), geo.longitude(to.x)), animated = true),
                    )
                }
                isFollowingTrain || from == null || !from.targetX.isFinite() || !from.targetZ.isFinite() -> {
                    // The camera leaves the train, so there is no orbit of its own to fly from.
                    if (isFollowingTrain) stopFollow()
                    focusNonce += 1L
                    focusTarget = SceneFocusTarget(to.x.toFloat(), height, to.y.toFloat(), distance, focusNonce)
                }
                else -> networkFlight[0] = networkFlightScope.launch {
                    animate(0f, 1f, animationSpec = AndroidMotionPolicy.spec(AndroidMotionPolicy.isReduced, tween(MINI_MAP_FLY_MILLIS, easing = FastOutSlowInEasing))) { t, _ ->
                        cameraBridge.focusView(
                            x = (from.targetX + (to.x - from.targetX) * t).toFloat(),
                            y = (from.targetY + (height - from.targetY) * t).toFloat(),
                            z = (from.targetZ + (to.y - from.targetZ) * t).toFloat(),
                            distance = (from.distance + (distance - from.distance) * t).toFloat(),
                        )
                    }
                }
            }
        }
    }
    // Decision 2034: a record's station is flown to and its page opened; a record's line is shown alone on the network overview.
    val locateNetworkRecord: (List<StationPlace>, NetworkExtremesPresentation.Target) -> Unit = { stations, target ->
        when (val place = networkRecordPlace(target, stations, session.lines.value)) {
            is NetworkRecordPlace.Station -> {
                val hit = NetworkOverviewHit.Station(place.station.index, place.station.sceneX.toDouble(), place.station.sceneZ.toDouble())
                performNetworkStep(stations, networkOverviewStep(NetworkOverviewStage.HALF, hit))
                activePanel = HudPanel.STATIONS
            }
            is NetworkRecordPlace.Line -> showLineOnOverview(place.line)
            null -> Unit
        }
    }
    val toggleFollow: () -> Unit = {
        if (isFollowingTrain) {
            stopFollow()
        } else {
            mode = ViewMode.MAP_3D
            preset = CameraPreset3D.LIVE_TRAIN
        }
    }

    val backAction = if (state is SessionState.Running) {
        resolveBackAction(
            BackNavigationState(
                windowFocused = LocalWindowInfo.current.isWindowFocused,
                imeVisible = WindowInsets.isImeVisible,
                hasMapDraft = onCancelMapDraft != null,
                hudHidden = hudHidden,
                followingTrain = isFollowingTrain,
                activePanel = activePanel,
                networkOverviewFull = networkOverviewFull,
                selectedLineIndex = selectedLineIndex,
                selectedStationIndex = selectedStationIndex,
                airRoutesOpen = airRoutesOpen,
                recordsOverPostcard = recordsOverPostcard,
                photoModeOpen = photoMode.isOpen,
                photoControlsHidden = !photoMode.showsControls,
                drivingByHand = isDriving,
            ),
        )
    } else null
    val performBack: (BackAction) -> Unit = { action ->
        when (action) {
            BackAction.CANCEL_MAP_DRAFT -> onCancelMapDraft?.invoke()
            BackAction.SHOW_PHOTO_CONTROLS -> photoMode.showControls()
            BackAction.CLOSE_PHOTO_MODE -> closePhotoMode()
            BackAction.STOP_DRIVING -> manualDrive.leave()
            BackAction.SHOW_HUD -> hudHidden = false
            BackAction.SHRINK_NETWORK_OVERVIEW -> networkOverviewFullRequested = false
            BackAction.STOP_FOLLOW -> stopFollow()
            BackAction.CLOSE_LINE_DETAIL -> selectLine(null)
            BackAction.CLOSE_AIR_ROUTES -> airRoutesOpen = false
            BackAction.CLOSE_STATION_DETAIL -> selectStation(null)
            BackAction.BACK_TO_POSTCARD -> showRecordsPage(networkRecordsPages().closed())
            BackAction.CLOSE_PANEL -> activePanel = HudPanel.NONE
        }
    }
    // BackHandler fires on completion only, so a cancelled predictive gesture changes nothing.
    BackHandler(enabled = backAction != null) { backAction?.let(performBack) }

    // Decision 2034: and again once the postcard's name is written.
    LaunchedEffect(state, writingText) {
        if (state is SessionState.Running && !writingText) {
            try {
                rootFocusRequester.requestFocus()
            } catch (_: IllegalStateException) {
                // Focus node may not yet be attached on initial composition frame.
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(AlongTheme.colors.canvasBackdrop)
            .focusRequester(rootFocusRequester)
            .onPreviewKeyEvent { event ->
                if (event.type != KeyEventType.KeyDown || state !is SessionState.Running) {
                    return@onPreviewKeyEvent false
                }
                // Decision 2034: a letter written in the postcard's name is not a shortcut.
                if (writingText && event.key != Key.Escape) return@onPreviewKeyEvent false
                val repeatCount = event.nativeKeyEvent.repeatCount
                val isInitialPress = repeatCount == 0
                // Decision 2325: over the photo mode no key opens a panel; H is its own buttons'.
                if (photoMode.isOpen) {
                    if (event.key == Key.H) {
                        if (isInitialPress) photoMode.toggleControls()
                        return@onPreviewKeyEvent true
                    }
                    val opensSettings = event.key == Key.S && (event.isShiftPressed || event.isCtrlPressed || event.isAltPressed)
                    if (event.key in PANEL_KEYS || opensSettings) return@onPreviewKeyEvent true
                }
                // Decision 2405: nor over a train driven by hand, whose handle the up and down keys move.
                manualDrive.state.value?.let { driving ->
                    val isOver = driving.reading.result != null
                    val opensSettings = event.key == Key.S && (event.isShiftPressed || event.isCtrlPressed || event.isAltPressed)
                    val step: (Boolean) -> Boolean = { up ->
                        manualDrive.moveNotch(towardsPower = up == ManualDriveHandle.upGivesPower(ManualDriveHandle.direction(liveRegion)))
                        true
                    }
                    when (event.key) {
                        Key.Escape, Key.Equals, Key.Plus, Key.NumPadAdd, Key.Minus, Key.NumPadSubtract -> Unit
                        // At a stop these keys are the card's buttons'.
                        Key.Spacebar, Key.W, Key.S, Key.DirectionUp, Key.DirectionDown -> return@onPreviewKeyEvent when {
                            isOver -> false
                            opensSettings -> true
                            event.key == Key.Spacebar -> {
                                if (isInitialPress) manualDrive.setPaused(!driving.isPaused)
                                true
                            }
                            else -> step(event.key == Key.W || event.key == Key.DirectionUp)
                        }
                        in PANEL_KEYS, in DRIVING_BLOCKED_KEYS -> return@onPreviewKeyEvent true
                        else -> return@onPreviewKeyEvent false
                    }
                }
                val panStepDp = if (event.isShiftPressed) 64f else 32f
                when (event.key) {
                    Key.Spacebar -> if (isInitialPress) {
                        val next = if (speed == Speed.PAUSED) lastActiveSpeed else Speed.PAUSED
                        setSpeedTrackingLast(next)
                        true
                    } else false
                    Key.One, Key.NumPad1 -> if (isInitialPress) { setSpeedTrackingLast(Speed.X1); true } else false
                    Key.Two, Key.NumPad2 -> if (isInitialPress) { setSpeedTrackingLast(Speed.X10); true } else false
                    Key.Three, Key.NumPad3 -> if (isInitialPress) { setSpeedTrackingLast(Speed.X60); true } else false
                    Key.Four, Key.NumPad4 -> if (isInitialPress) { setSpeedTrackingLast(Speed.X600); true } else false
                    Key.C -> if (isInitialPress) { togglePanel(HudPanel.CAMERA); true } else false
                    Key.E -> if (isInitialPress) { togglePanel(HudPanel.BUILD); true } else false
                    Key.L -> if (isInitialPress) { togglePanel(HudPanel.LINES); true } else false
                    Key.P -> if (isInitialPress) { togglePanel(HudPanel.STATIONS); true } else false
                    Key.T -> if (isInitialPress) { togglePanel(HudPanel.TRAINS); true } else false
                    Key.B -> if (isInitialPress) { togglePanel(HudPanel.FINANCE); true } else false
                    Key.G -> if (isInitialPress) { togglePanel(HudPanel.GOALS); true } else false
                    Key.F -> if (isInitialPress) { toggleFollow(); true } else false
                    Key.M, Key.Comma -> if (isInitialPress) { togglePanel(HudPanel.SETTINGS); true } else false
                    Key.S -> if (event.isShiftPressed || event.isCtrlPressed || event.isAltPressed) {
                        if (isInitialPress) { togglePanel(HudPanel.SETTINGS); true } else false
                    } else {
                        cameraBridge.panScreenDp(0f, panStepDp)
                        true
                    }
                    Key.H -> if (isInitialPress) {
                        if (hudHidden) {
                            hudHidden = false
                        } else {
                            activePanel = HudPanel.NONE
                            hudHidden = true
                        }
                        true
                    } else false
                    Key.Escape -> handleEscapeDown(backAction, repeatCount, performBack)
                    Key.W, Key.DirectionUp -> { cameraBridge.panScreenDp(0f, -panStepDp); true }
                    Key.DirectionDown -> { cameraBridge.panScreenDp(0f, panStepDp); true }
                    Key.A, Key.DirectionLeft -> { cameraBridge.panScreenDp(panStepDp, 0f); true }
                    Key.D, Key.DirectionRight -> { cameraBridge.panScreenDp(-panStepDp, 0f); true }
                    Key.Equals, Key.Plus, Key.NumPadAdd -> { cameraBridge.zoomByFactor(0.84); true }
                    Key.Minus, Key.NumPadSubtract -> { cameraBridge.zoomByFactor(1.18); true }
                    else -> false
                }
            }
            .focusable(),
    ) {
        when (val current = state) {
            // Decision 2559: what is loading, and a way out of it.
            SessionState.Loading -> OpeningGameCard(
                progressFlow = session.openingProgress,
                onCancel = { session.cancelOpening() },
                modifier = Modifier.align(Alignment.Center),
            )
            SessionState.Stopped -> LoadStoppedCard(
                onRetry = { session.retry() },
                onCloseGame = onCloseGame,
                modifier = Modifier.align(Alignment.Center),
            )
            is SessionState.Failed -> LoadFailedCard(
                failure = current.failure,
                detail = current.detail,
                onRetry = { session.retry() },
                onCloseGame = onCloseGame,
                modifier = Modifier.align(Alignment.Center),
            )
            is SessionState.Running -> {
                // Decision 2504: focus camera on a deadlocked/waiting/held alert and open its station or line panel.
                val focusSignalAlert: (SignalAlertFocusTarget) -> Unit = { target ->
                    hudHidden = false
                    val hasPanelTarget = target.stationIndex != null || target.lineIndex != null
                    if (mode == ViewMode.MAP_2D) {
                        if (target.latitude != null && target.longitude != null) {
                            map2DCameraRequests.tryEmit(
                                MiniMap2DCameraRequest(MiniMapLatLon(target.latitude, target.longitude), animated = true),
                            )
                        }
                    } else if (!hasPanelTarget || target.sceneXMetres == null || target.sceneZMetres == null) {
                        followTrainById(target.trainId)
                    } else {
                        if (preset == CameraPreset3D.LIVE_TRAIN) {
                            preset = CameraPreset3D.TAIPEI
                            manualDrive.end()
                            setFollowedTrain(null)
                        }
                        val stationY = target.stationIndex?.let { current.map.stations.getOrNull(it)?.sceneY } ?: 6f
                        focusNonce += 1L
                        focusTarget = SceneFocusTarget(
                            x = target.sceneXMetres.toFloat(),
                            y = stationY + 12f,
                            z = target.sceneZMetres.toFloat(),
                            distance = 360f,
                            nonce = focusNonce,
                        )
                    }
                    when {
                        target.stationIndex != null -> openStationFromMapOrLine(target.stationIndex)
                        target.lineIndex != null -> openLineFromStation(target.lineIndex)
                    }
                }
                val latestFocusSignalAlert by rememberUpdatedState(focusSignalAlert)
                val liveSignalAlertsHost = remember(session) {
                    LiveSignalAlertsHost(
                        snapshotFlow = session.signalAlerts,
                        onFocusAlert = { target -> latestFocusSignalAlert(target) },
                    )
                }
                // Decision 1907: the station or township the camera looks at, over the 3D and the 2D map alike.
                // Decision 2564: a narrow phone-landscape HUD's second row, which the place's name and the credit stand beside.
                var hudSecondRowWidth by remember { mutableStateOf(0.dp) }
                val currentPlace = rememberCurrentPlaceName(
                    map = current.map,
                    region = liveRegion,
                    language = creditLanguage,
                    orbitFlow = cameraOrbitFlow,
                    viewport2DFlow = if (mode == ViewMode.MAP_2D) map2DViewportFlow else null,
                )
                // Strictly mutually exclusive: never mount/update hidden 2D MapLibre when 3D is active.
                if (mode == ViewMode.MAP_2D) {
                    TrainMap(
                        map = current.map,
                        frameFlow = session.frame,
                        dark = dark,
                        onStationTap = openStationFromMapOrLine,
                        modifier = Modifier.fillMaxSize(),
                        onViewportChanged = { viewport -> map2DViewportFlow.value = viewport },
                        cameraRequests = map2DCameraRequests,
                        regionId = liveRegion?.regionId,
                        basemapPackRoot = basemapPackRoot,
                        basemapExternalRoots = basemapExternalRoots,
                        basemapReloadToken = basemapReloadToken,
                        runtimeGuard = runtimeGuard,
                        unboughtMarkersFlow = session.unboughtTrainMarkers2D,
                        signalAlertMarkersFlow = session.signalAlertMarkers2D,
                        onSignalAlertTap = focusSignalAlert,
                    )
                    if (!networkOverviewFull && !hudHidden) {
                        CurrentPlace2DHudSlot(currentPlace, hudSecondRowWidth, activePanel, session.insolvencyBanner, session.signalAlertState)
                    }
                } else if (!recreating3DEngine) {
                    val speedLines = remember { SpeedLinesState() }
                    FilamentMap3D(
                        regionFlow = session.region,
                        frameFlow = manualDrive.frames,
                        sceneMesh = scene3d,
                        preset = preset,
                        lowPowerMode = lowPower3D,
                        renderTier = renderTier,
                        trackedTrainId = followedTrainId,
                        followedTrainFlow = manualDrive.followed,
                        railLevelView = railLevelView && isFollowingTrain,
                        dark = dark,
                        preferOpenGL = activePreferOpenGL3D,
                        initialFocusX = initialFocusX,
                        initialFocusZ = initialFocusZ,
                        initialFocusDistance = initialFocusDistance,
                        framingShiftX = cameraFramingShift.shiftX,
                        framingShiftY = cameraFramingShift.shiftY,
                        cameraBridge = cameraBridge,
                        stations = current.map.stations,
                        focusTarget = focusTarget,
                        onStationTap = { index -> if (manualDrive.state.value == null) openStationFromMapOrLine(index) },
                        onRequestCorridor = { cx, cz -> session.requestScene3D(cx, cz) },
                        onLandmarksDrawn = { landmarks -> session.setDrawnLandmarks(landmarks) },
                        onScreenDoors = { sites -> manualDrive.setPlatforms(ManualDriveDoorSides.guides(sites)) },
                        onStats = { stats3dFlow.value = it },
                        onResolvedTrackedTrain = { trainId -> setFollowedTrain(trainId) },
                        onCameraOrbit = { orbit -> cameraOrbitFlow.value = orbit },
                        modifier = Modifier.fillMaxSize(),
                        clayOverview = clayOverview,
                        onCarPoseTrainsChange = { ids -> session.requestCarPoses(ids) },
                        // Decision 1721: each train by its line's kind (decision 1719), and
                        // the live region's downloaded 3D pack (decision 1717).
                        linesFlow = session.lines,
                        trainLinesFlow = session.trainLines,
                        // Decision 2376: where each drawn train goes, for its lit signs.
                        trainBoardsFlow = session.trainBoards,
                        regionalPackRoot = regionalPackRoot,
                        regionalExternalRootFor = playAssetDelivery::externalRootFor,
                        externalRegionalReloadToken = regionalPackReloadToken,
                        runtimeGuard = runtimeGuard,
                        onGraphicsProbeChange = onGraphicsProbeChange,
                        on3DUnavailable = handle3DUnavailable,
                        speedLines = speedLines,
                        onRideSound = { sound -> audio?.ride(sound) },
                        // Decision 2027: the settings' switch of decision 2017, at work on the map.
                        festiveDecorationsEnabled = festiveDecorations,
                        onFireworkBoom = { boom -> audio?.playFireworkBoom(boom) },
                        // Decision 2223: the opening's fireworks, a badge's or the goals' button's.
                        takeOpeningShow = openingFestival.show::take,
                        // Decision 1894: nor is there a map to see under the whole-screen network overview.
                        suspended = stationCutawayOpen || networkOverviewFull,
                        onPhotoTap = if (photoMode.isOpen) photoMode::toggleControls else null,
                        // Decision 2335: the setting of decision 2330, at work on the map.
                        trafficDensity = trafficDensity,
                        // Decision 2491: ambient unbought real trains and sticky idle-follow target.
                        unboughtConsistsFlow = session.unboughtTrainConsists3D,
                        idleFollowConsistFlow = session.idleFollowConsist,
                        trainAppearances = trainAppearance.setKeysByLineIndex,
                        trainLiveryChoices = trainLiveryChoices,
                    )
                    // Decision 2325: this map gone, its photo mode is too.
                    DisposableEffect(photoMode) { onDispose { photoMode.mapGone() } }
                    // Decision 1972: over the map, under everything on it; not over a picture, which is the map's alone.
                    if (!photoMode.isOpen) SpeedLinesOverlay(speedLines, Modifier.fillMaxSize())
                    LeaderPins3DHudSlot(
                        map = current.map,
                        orbitFlow = cameraOrbitFlow,
                        framingShift = cameraFramingShift,
                        activePanel = activePanel,
                        // Under the whole-screen network overview there is nothing to see or tap.
                        hudHidden = hudHidden || networkOverviewFull || isDriving,
                        isFollowingTrain = isFollowingTrain,
                        selectedStationIndex = selectedStationIndex,
                        onSelectStation = openStationFromMapOrLine,
                    )
                    // The whole-screen overview says the same credit on its own map.
                    if (!networkOverviewFull) OsmAttribution3DHudSlot(
                        hudHidden = hudHidden || isDriving,
                        secondRowWidth = hudSecondRowWidth,
                        activePanel = activePanel,
                        currentPlace = currentPlace,
                        regionId = liveRegion?.regionId,
                        onOpenSources = openSourcesAndLicences,
                    )
                    Map3DCompassHudSlot(
                        orbitFlow = cameraOrbitFlow,
                        activePanel = activePanel,
                        hudHidden = hudHidden,
                        isFollowingTrain = isFollowingTrain,
                        covered = networkOverviewFull || stationCutawayOpen || isDriving,
                        onResetNorth = { cameraBridge.resetNorth() },
                    )
                    PhotoModeEntryHudSlot(
                        activePanel = activePanel,
                        hudHidden = hudHidden,
                        isFollowingTrain = isFollowingTrain,
                        covered = networkOverviewFull || stationCutawayOpen || isDriving,
                        onOpen = openPhotoMode,
                    )
                }
                // Decision 1672 / 1708: the corner small map over the 3D and the 2D
                // map alike, opened or closed once for both.
                MiniMap3DHudSlot(
                    map = current.map,
                    orbitFlow = cameraOrbitFlow,
                    expanded = miniMap3DExpanded(isFollowingTrain, miniMap3DExpanded, miniMapOpenedWhileFollowing),
                    onExpandedChange = { expanded ->
                        if (isFollowingTrain) miniMapOpenedWhileFollowing = expanded else setMiniMap3DExpanded(expanded)
                    },
                    activePanel = activePanel,
                    hudHidden = hudHidden || isDriving,
                    isFollowingTrain = isFollowingTrain,
                    onFocusWorld = { x, z -> cameraBridge.focusWorld(x, z) },
                    linesFlow = session.lines,
                    lineStopsFlow = miniMapLineStopsFlow,
                    viewport2DFlow = if (mode == ViewMode.MAP_2D) map2DViewportFlow else null,
                    camera2DRequests = map2DCameraRequests,
                    onOpenOverview = openNetworkOverview,
                )

                // Decision 1894: a camera riding a train stands still under the whole-screen overview; no mark
                // rather than one left behind (the train itself is marked).
                val overviewOrbitFlow = if (networkOverviewFull && isFollowingTrain) noCameraOrbitFlow else cameraOrbitFlow
                val networkOverview = remember(
                    current.map, session, networkOverviewFullRequested, mode, overviewOrbitFlow, networkOverviewLayer,
                    overviewLineId, basemapPackRoot, basemapExternalRoots, basemapReloadToken,
                ) {
                    NetworkOverviewProps(
                        map = current.map,
                        regionFlow = session.region,
                        lineStopsFlow = miniMapLineStopsFlow,
                        orbitFlow = overviewOrbitFlow,
                        viewport2DFlow = if (mode == ViewMode.MAP_2D) map2DViewportFlow else null,
                        fullRequested = networkOverviewFullRequested,
                        onFullChange = { full -> networkOverviewFullRequested = full },
                        onRequestLineStops = { session.requestNetworkLineStops() },
                        layer = networkOverviewLayer,
                        onLayerChange = { layer ->
                            networkOverviewLayer = layer
                            miniMapPrefs?.saveNetworkOverviewLayer(layer)
                        },
                        analysisFlow = session.networkAnalysis,
                        onReadLayer = { layer -> session.setNetworkAnalysisLayer(layer) },
                        focusedLineId = overviewLineId,
                        onFocusLine = { id -> overviewLineId = networkLineBridge().focused(id).focusedLineId },
                        onOpenFocusedLine = { goAlongBridge(networkLineBridge().detailsOpened(session.lines.value)) },
                        basemapPackRoot = basemapPackRoot,
                        basemapExternalRoots = basemapExternalRoots,
                        basemapReloadToken = basemapReloadToken,
                    )
                }
                if (!photoMode.isOpen && !isDriving) CompositionLocalProvider(
                    LocalLiveAdvisorTelemetry provides advisorTelemetryState,
                    LocalLiveSignalAlerts provides liveSignalAlertsHost,
                    LocalLineHeadwayEditing provides lineHeadwayEditing,
                    LocalRealLineSales provides realLineSales,
                    LocalTrainCarsEditing provides trainCarsEditing,
                    LocalContractsFreight provides contractsFreightEditing,
                    LocalNewGameOptions provides newGameOptions,
                    LocalMapUnlock provides mapUnlockControls(billing, mapStore, isPageOpen = mapUnlockOpen) { mapUnlockOpen = true },
                    LocalTrainAppearanceEditing provides trainAppearanceEditing,
                    LocalOpenStationCutaway provides openStationCutaway,
                    LocalOpenPhotoMode provides openPhotoMode.takeIf { mode == ViewMode.MAP_3D },
                    LocalManualDriveEntry provides manualDriveEntry,
                    LocalTourTrainGreeting provides tourTrainGreeting,
                ) {
                    GameHudOverlay(
                        onSecondRowWidth = { hudSecondRowWidth = it },
                        frameFlow = session.frame,
                        stats3dFlow = stats3dFlow,
                        speed = speed,
                        mode = mode,
                        preset = preset,
                        activePanel = activePanel,
                        themePreference = themePreference,
                        lowPower3D = lowPower3D,
                        renderTier = renderTier,
                        showDevTelemetry = showDevTelemetry,
                        clayOverview = clayOverview,
                        onClayOverviewChange = setClayOverview,
                        festiveDecorations = festiveDecorations,
                        onFestiveDecorationsChange = setFestiveDecorations,
                        trafficDensity = trafficDensity,
                        onTrafficDensityChange = setTrafficDensity,
                        trainLiveryChoices = trainLiveryChoices,
                        onChooseTrainLivery = chooseTrainLivery,
                        onResetTrainLiveries = resetTrainLiveries,
                        regionPicker = regionPicker,
                        onStartRegionNewGame = startRegionNewGame,
                        activeRegionId = liveRegion?.regionId,
                        runtimeGuard = runtimeGuard,
                        preferOpenGL3D = activePreferOpenGL3D,
                        onPreferOpenGL3DChange = updatePreferOpenGL3D,
                        hudHidden = hudHidden,
                        isFollowingTrain = isFollowingTrain,
                        followedTrainId = followedTrainId,
                        stations = current.map.stations,
                        economyFlow = session.economy,
                        linesFlow = session.lines,
                        lineDetailFlow = session.selectedLineDetail,
                        lineDispatchFlow = session.selectedLineDispatch,
                        stationDetailFlow = session.selectedStationDetail,
                        buyableLinesFlow = session.buyableLines,
                        saveSlotsFlow = session.saveSlots,
                        actionFeedbackFlow = session.actionFeedback,
                        followedTrainFlow = session.followedTrain,
                        trainLinesFlow = session.trainLines,
                        trainServicesFlow = session.trainServices,
                        selectedLineIndex = selectedLineIndex,
                        selectedStationIndex = selectedStationIndex,
                        settingsInitialTab = settingsInitialTab,
                        onSelectLine = selectLine,
                        airRoutesOpen = airRoutesOpen,
                        onAirRoutesOpenChange = { airRoutesOpen = it },
                        onSelectStation = selectStation,
                        onOpenLineFromStation = openLineFromStation,
                        onOpenStationFromLine = openStationFromMapOrLine,
                        onFocusStation3D = focusStationIn3D,
                        onBuyCatalogLine = { line, name -> session.buyCatalogLine(line, name) },
                        onSetLineOperating = { line, operating -> session.setLineOperating(line, operating) },
                        onAddTrainToLine = { line -> session.addTrainToLine(line) },
                        onRemoveTrainFromLine = { line -> session.removeTrainFromLine(line) },
                        onSetLineHeadway = { line, minutes -> session.setLineHeadway(line, minutes) },
                        onStationCommerce = { request -> session.changeStationCommerce(request) },
                        onExpandStation = { request -> session.expandStation(request) },
                        onSaveCurrentGame = { slotName, isAutosave -> session.saveCurrentGame(slotName, isAutosave) },
                        onLoadSaveSlot = { slot -> requestWorldSwitch(PendingWorldSwitch.LoadSave(slot)) },
                        onDeleteSaveSlot = { slot -> session.deleteSaveSlot(slot) },
                        onStartFreshDemo = { label -> requestWorldSwitch(PendingWorldSwitch.FreshDemo(label)) },
                        onStartTaiwanNewGame = { label, managementMode ->
                            requestWorldSwitch(PendingWorldSwitch.TaiwanNewGame(label, managementMode, newGameOptions.options))
                        },
                        onDismissFeedback = { session.clearActionFeedback() },
                        onSpeed = setSpeedTrackingLast,
                        onPreset = selectPreset,
                        onTogglePanel = togglePanel,
                        onClosePanel = { activePanel = HudPanel.NONE },
                        onToggleFollow = toggleFollow,
                        onFollowTrain = followTrainById,
                        onStopFollow = stopFollow,
                        onThemePreferenceChange = onThemePreferenceChange,
                        onLowPower3DChange = { eco ->
                            updateRenderTier(if (eco) RenderTier3D.LOW_POWER else RenderTier3D.AUTO)
                        },
                        onRenderTierChange = updateRenderTier,
                        onShowDevTelemetryChange = { enabled ->
                            showDevTelemetry = enabled
                            onShowDevTelemetryChange(enabled)
                        },
                        onLegacy2DChange = { use2d ->
                            mode = if (use2d) ViewMode.MAP_2D else ViewMode.MAP_3D
                        },
                        onHideHud = {
                            activePanel = HudPanel.NONE
                            hudHidden = true
                        },
                        onShowHud = { hudHidden = false },
                        onCameraFramingShiftChange = { cameraFramingShift = it },
                        networkOverview = networkOverview,
                        onNetworkStep = { step -> performNetworkStep(current.map.stations, step) },
                        onNetworkOverviewStageChange = { networkOverviewStage = it },
                        railLevelView = railLevelView,
                        onRailLevelViewChange = { railLevelView = it },
                        onShowLineOnOverview = showLineOnOverview,
                        packDownloadHub = packDownloadHub,
                        networkRecords = NetworkRecordsProps(
                            records = networkRecords,
                            companyName = postcardCompanyName,
                            onCompanyNameChange = { name ->
                                postcardCompanyName = name
                                miniMapPrefs?.savePostcardCompanyName(name)
                            },
                            cardDark = postcardDark,
                            onCardDarkChange = { postcardDark = it },
                            mapStyle = postcardMapStyle,
                            onMapStyleChange = { style ->
                                postcardMapStyle = style
                                miniMapPrefs?.savePostcardMapStyle(style)
                            },
                            onWritingChange = { writingText = it },
                            onOpenRecords = { showRecordsPage(networkRecordsPages().recordsOpened()) },
                            onOpenPostcard = { showRecordsPage(networkRecordsPages().postcardOpened()) },
                            onLocate = { target -> locateNetworkRecord(current.map.stations, target) },
                            onClose = { showRecordsPage(networkRecordsPages().closed()) },
                        ),
                        goals = GoalsPanelProps(
                            festival = openingFestival,
                            economyFlow = session.economy,
                            linesFlow = session.lines,
                            lineStopsFlow = session.networkLineStops,
                            festiveDecorations = festiveDecorations,
                            lowPower3D = lowPower3D,
                            clayOverview = clayOverview,
                            onRequestLineStops = { session.requestNetworkLineStops() },
                            onLaunchFireworks = {
                                activePanel = HudPanel.NONE
                                mode = ViewMode.MAP_3D
                                openingFestival.show.ask()
                            },
                            onOpen = { activePanel = HudPanel.GOALS },
                            passport = passportProps,
                            insolvencyBannerFlow = session.insolvencyBanner,
                            onOpenFinanceLoans = openFinanceLoans,
                            seasonal = SeasonalSpecialsProps(
                                frameFlow = session.frame,
                                linesFlow = session.lines,
                                lineStopsFlow = session.networkLineStops,
                                trainLinesFlow = session.trainLines,
                                stations = current.map.stations,
                                region = liveRegion,
                                wornSetKeys = trainAppearance.setKeysByLineIndex,
                                onFollow = { trainId ->
                                    activePanel = HudPanel.NONE
                                    followTrainById(trainId)
                                },
                                onShowStation = { station ->
                                    activePanel = HudPanel.NONE
                                    focusStationIn3D(station)
                                },
                            ),
                        ),
                        passport = passportProps,
                        financeWrite = remember(session) {
                            FinanceWriteBindings(
                                economyDetailFlow = session.economyDetail,
                                termLoanOffersFlow = session.termLoanOffers,
                                feedbackFlow = session.actionFeedback,
                                onRefreshDetail = { session.refreshEconomyDetail() },
                                onRequestTermLoanOffers = { principal, epoch -> session.requestTermLoanOffers(principal, epoch) },
                                onSetFares = { rules, epoch -> session.setFares(rules, epoch) },
                                onSetDayPass = { price, epoch -> session.setDayPass(price, epoch) },
                                onBorrowRevolving = { shown, epoch -> session.borrowRevolvingLoan(shown, epoch) },
                                onRepayRevolving = { amount, shownOwed, epoch -> session.repayRevolvingLoan(amount, shownOwed, epoch) },
                                onTakeTermLoan = { shown, contractId, epoch -> session.takeTermLoan(shown, contractId, epoch) },
                                onRepayTermLoan = { shown, epoch -> session.repayTermLoan(shown, epoch) },
                                onDismissFeedback = { session.clearActionFeedback() },
                            )
                        },
                        insolvencyBannerFlow = session.insolvencyBanner,
                        financeTabRequest = financeTabRequest,
                        isFreePlayLockedFlow = session.isFreePlayLockedFlow,
                    )
                }

                if (isDriving) ManualDriveOverlay(
                    controller = manualDrive,
                    linesFlow = session.lines,
                    direction = remember(liveRegion) { ManualDriveHandle.direction(liveRegion) },
                    language = rememberPassportLanguage(),
                    railLevelView = railLevelView,
                    onRailLevelViewChange = { railLevelView = it },
                    onAssistChange = setStopAssist,
                )
                // Decision 2440: not in the driving screen, so that a trip's card stays when the train is taken back.
                ManualDriveChallengeSheets(
                    controller = manualDrive,
                    linesFlow = session.lines,
                    language = rememberPassportLanguage(),
                    assists = stopAssist,
                    onAssistChange = setStopAssist,
                    onStart = { lastActiveSpeed = Speed.X1 },
                )

                if (mode == ViewMode.MAP_3D) PhotoModeHost(
                    mode = photoMode,
                    bridge = cameraBridge,
                    session = session,
                    region = liveRegion,
                    stations = current.map.stations,
                    sceneMesh = scene3d,
                    language = rememberPassportLanguage(),
                    creditLanguage = creditLanguage,
                    isFollowing = isFollowingTrain,
                    onLeaveTrain = stopFollow,
                    onClose = closePhotoMode,
                )

                // Decision 2223: the opening festival's missions, and its word over the bare map, before the coach's.
                OpeningFestivalEffects(
                    festival = openingFestival,
                    session = session,
                    goalsOpen = activePanel == HudPanel.GOALS,
                    isRidingTrain = isFollowingTrain && followedTrainId != null,
                    isDrivingTrain = isDriving,
                    isTakingPhoto = hudHidden && mode == ViewMode.MAP_3D && !recreating3DEngine,
                    region = liveRegion,
                    stations = current.map.stations,
                    regionalPackRoot = regionalPackRoot,
                    orbitFlow = cameraOrbitFlow,
                )
                // Decision 2478: edge-triggered SFX for actions, acquisitions, milestones, warnings and followed trains.
                GameSfxEffects(
                    audio = audio,
                    session = session,
                    speed = speed,
                    notice = notice,
                    openingNotice = openingFestival.notice,
                    isFollowingTrain = isFollowingTrain,
                    isDriving = isDriving,
                )
                // Decision 2491: edge-triggered cabin PA announcements & follow-target interruption with BGM ducking.
                GameCabAnnouncerEffects(
                    audio = audio,
                    session = session,
                    stations = current.map.stations,
                    regionId = liveRegion?.regionId,
                    speed = speed,
                    isFollowingTrain = isFollowingTrain,
                    followedTrainId = followedTrainId,
                    railLevelView = railLevelView,
                    isDriving = isDriving,
                    displayLanguage = rememberPassportLanguage(),
                )
                val isMapBare = !hudHidden && !isDriving && activePanel == HudPanel.NONE && notice == null && graphicsNotice == null && pendingWorldSwitch == null
                val insolvencySlotVisible = !hudHidden && !photoMode.isOpen && !isDriving && !networkOverviewFull &&
                    !stationCutawayOpen && activePanel != HudPanel.FINANCE &&
                    notice == null && graphicsNotice == null && pendingWorldSwitch == null
                // Decision 2485: non-blocking top insolvency countdown & high-speed slowdown banner.
                InsolvencyBannerHudSlot(
                    bannerFlow = session.insolvencyBanner,
                    visible = insolvencySlotVisible,
                    activePanel = activePanel,
                    belowMapCredit = mode == ViewMode.MAP_3D,
                    onOpenFinanceLoans = openFinanceLoans,
                    onResumeSpeed = {
                        session.resumeSpeedAfterInsolvencySlowdown()
                        val restored = session.speed.value
                        if (restored != Speed.PAUSED) lastActiveSpeed = restored
                    },
                    onDismissSlowdown = { session.dismissInsolvencySlowdownNotice() },
                )
                // Decision 2504: non-intrusive top signal-alert capsule (deadlock / long wait / held departure).
                SignalAlertHudSlot(
                    signalStateFlow = session.signalAlertState,
                    insolvencyBannerFlow = session.insolvencyBanner,
                    insolvencySlotVisible = insolvencySlotVisible,
                    belowMapCredit = mode == ViewMode.MAP_3D,
                    activePanel = activePanel,
                    visible = !hudHidden && !photoMode.isOpen && !isDriving && !networkOverviewFull &&
                        !stationCutawayOpen && notice == null && graphicsNotice == null && pendingWorldSwitch == null,
                    onFocusAlert = focusSignalAlert,
                    onGoToTrain = { trainId -> followTrainById(trainId) },
                )
                val openingNotice = openingFestival.notice
                if (openingNotice != null && isMapBare) {
                    CoachCardSlot(isFollowingTrain = isFollowingTrain, map2D = mode == ViewMode.MAP_2D) { _, cardModifier ->
                        OpeningNoticeCard(
                            notice = openingNotice,
                            onOpenGoals = {
                                openingFestival.dismissNotice()
                                activePanel = HudPanel.GOALS
                            },
                            onDismiss = { openingFestival.dismissNotice() },
                            modifier = cardModifier,
                        )
                    }
                }

                // Decision 1748: one coach card at a time, only over the bare map.
                FirstFiveMinCoachHudSlot(
                    done = coachDone,
                    onDoneChange = updateCoachDone,
                    frameFlow = session.frame,
                    linesFlow = session.lines,
                    economyFlow = session.economy,
                    buyableLinesFlow = session.buyableLines,
                    isRealMap = liveRegion?.let { it.regionId != null && it.isOpenForGameplay } == true,
                    is3DActive = mode == ViewMode.MAP_3D,
                    lineOpened = selectedLineIndex != null,
                    followingTrain = isFollowingTrain,
                    financeOpen = activePanel == HudPanel.FINANCE,
                    visible = isMapBare && openingNotice == null,
                )

                if (stationCutawayOpen) {
                    StationCutawayDialog(
                        preferOpenGL = activePreferOpenGL3D,
                        lowPower = lowPower3D,
                        onGraphicsProbeChange = onGraphicsProbeChange,
                        onClose = { stationCutawayOpen = false },
                    )
                }

                notice?.let { shown ->
                    SessionNoticeCard(
                        notice = shown,
                        onDismiss = { session.dismissNotice() },
                        modifier = Modifier.align(Alignment.Center),
                    )
                }

                if (notice == null) {
                    graphicsNotice?.let { shown ->
                        GraphicsNoticeCard(
                            notice = shown,
                            onDismiss = { graphicsNotice = null },
                            modifier = Modifier.align(Alignment.Center),
                        )
                    }
                }

                if (billing != null && mapStore != null) {
                    MapUnlockDialogs(billing, mapStore, isOpen = mapUnlockOpen, onClose = { mapUnlockOpen = false })
                }
                pendingWorldSwitch?.let { request ->
                    UnsavedChangesDialog(
                        onSaveAndContinue = {
                            pendingWorldSwitch = null
                            val day = ((session.frame.value?.seconds ?: 0L) / 86_400L + 1L).toInt().coerceAtLeast(1)
                            performWorldSwitch(request, resources.getString(R.string.saves_default_slot_name_fmt, day))
                        },
                        onSwitchWithoutSaving = {
                            pendingWorldSwitch = null
                            performWorldSwitch(request, null)
                        },
                        onCancel = { pendingWorldSwitch = null },
                    )
                }
                // Decision 2559: cancelled, the game stays as it was and the page the player chose from is still open.
                WorldLoadDialog(session.worldLoadProgress, onCancel = { session.cancelWorldLoad() })
            }
        }
    }
}

/**
 * Decision 2485: top-center non-blocking insolvency countdown and cash-crisis
 * slowdown banner positioned below the active HUD top bar.
 */
@Composable
private fun InsolvencyBannerHudSlot(
    bannerFlow: StateFlow<InsolvencyBannerState?>,
    visible: Boolean,
    activePanel: HudPanel,
    belowMapCredit: Boolean,
    onOpenFinanceLoans: () -> Unit,
    onResumeSpeed: () -> Unit,
    onDismissSlowdown: () -> Unit,
) {
    if (!visible) return
    val banner by bannerFlow.collectAsStateWithLifecycle()
    val shown = banner ?: return
    val foldPosture = rememberFoldPostureInfo()
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    AlongSafeHudBox {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val fontScale = LocalDensity.current.fontScale
            val layoutMode = resolveHudLayoutMode(maxWidth, maxHeight, fontScale)
            val column = mapTopStartColumn(layoutMode, maxWidth, maxHeight, fontScale, foldPosture, isRtl)
            val topPadding = resolveInsolvencyBannerTopPadding(
                layoutMode = layoutMode,
                narrowTopLayout = resolveNarrowTopHudLayout(maxWidth, fontScale),
                maxWidth = maxWidth,
                fontScale = fontScale,
                belowMapCredit = belowMapCredit,
            )
            val start = if (belowMapCredit) column else 16.dp
            // Decision 2575: beside an open panel with no room for it, the banner waits until it is closed.
            val end = insolvencyBannerEndPadding(
                layoutMode, maxWidth, start, activePanel != HudPanel.NONE,
                when (layoutMode) {
                    HudLayoutMode.TABLET_FOLDABLE_DOCK -> computeSidePanelWidth(maxWidth, foldPosture, isRtl, fontScale)
                    HudLayoutMode.PHONE_LANDSCAPE_RAIL -> computePhoneLandscapePanelWidth(maxWidth, fontScale)
                    HudLayoutMode.NARROW_BOTTOM_SHEET -> 0.dp
                },
            ) ?: return@BoxWithConstraints
            InsolvencyBanner(
                state = shown,
                onOpenFinanceLoans = onOpenFinanceLoans,
                onResumeSpeed = onResumeSpeed,
                onDismissSlowdown = onDismissSlowdown,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = topPadding, start = start, end = end),
            )
        }
    }
}

/**
 * Decision 2504: non-intrusive top signal-alert capsule positioned inside the
 * safe HUD zone, respecting responsive tablet/foldable side panels, phone
 * landscape rails, large font scales, and any active [InsolvencyBanner].
 */
@Composable
private fun SignalAlertHudSlot(
    signalStateFlow: StateFlow<SignalAlertPresentationState>,
    insolvencyBannerFlow: StateFlow<InsolvencyBannerState?>,
    insolvencySlotVisible: Boolean,
    belowMapCredit: Boolean,
    activePanel: HudPanel,
    visible: Boolean,
    onFocusAlert: (SignalAlertFocusTarget) -> Unit,
    onGoToTrain: (Long) -> Unit,
) {
    if (!visible) return
    val presentation by signalStateFlow.collectAsStateWithLifecycle()
    val hud = presentation.hud ?: return
    val insolvencyBanner by insolvencyBannerFlow.collectAsStateWithLifecycle()
    val foldPosture = rememberFoldPostureInfo()
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    AlongSafeHudBox {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val fontScale = LocalDensity.current.fontScale
            val layoutMode = resolveHudLayoutMode(maxWidth, maxHeight, fontScale)
            val narrowTopLayout = resolveNarrowTopHudLayout(maxWidth, fontScale)
            val sidePanelWidth = when (layoutMode) {
                HudLayoutMode.TABLET_FOLDABLE_DOCK -> computeSidePanelWidth(maxWidth, foldPosture, isRtl, fontScale)
                HudLayoutMode.PHONE_LANDSCAPE_RAIL -> computePhoneLandscapePanelWidth(maxWidth, fontScale)
                HudLayoutMode.NARROW_BOTTOM_SHEET -> 0.dp
            }
            val placement = SignalAlertPresenter.resolveCapsulePlacement(
                layoutMode = layoutMode,
                narrowTopLayout = narrowTopLayout,
                maxWidthDp = maxWidth.value,
                fontScale = fontScale,
                insolvencyBannerVisible = insolvencySlotVisible && insolvencyBanner != null,
                hasOpenSidePanel = activePanel != HudPanel.NONE && activePanel != HudPanel.NETWORK,
                sidePanelWidthDp = sidePanelWidth.value,
                belowMapCredit = belowMapCredit,
                startColumnDp = mapTopStartColumn(layoutMode, maxWidth, maxHeight, fontScale, foldPosture, isRtl).value,
            )
            SignalAlertHudCapsule(
                state = hud,
                onFocusAlert = onFocusAlert,
                onGoToTrain = onGoToTrain,
                maxWidth = placement.maxWidthDp.dp,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(
                        top = placement.topPaddingDp.dp,
                        start = placement.startPaddingDp.dp,
                        end = placement.endPaddingDp.dp,
                    ),
            )
        }
    }
}

/**
 * Decision 1419: the page shown when the game cannot be opened. It says what
 * happened in the player's language (GameCore's own words go to the log) and
 * offers to try again and, where the host gives a way out, to close the game.
 */
@Composable
private fun LoadFailedCard(
    failure: LoadFailure,
    detail: String,
    onRetry: () -> Unit,
    onCloseGame: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    LaunchedEffect(failure, detail) {
        Log.e("GameScreen", "The game could not be opened ($failure): $detail")
    }
    AlongFloatingCard(
        modifier = modifier
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(24.dp)
            .widthIn(max = 420.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(
                text = stringResource(R.string.load_failed_title),
                color = c.statusRed,
                style = AlongTheme.typography.cardTitle,
            )
            Text(
                text = stringResource(
                    when (failure) {
                        LoadFailure.GAME_UNREADABLE -> R.string.load_failed_message
                        LoadFailure.ENGINE_UNAVAILABLE -> R.string.load_failed_engine_message
                    },
                ),
                color = c.textSecondary,
                style = AlongTheme.typography.bodyCompact,
            )
            AlongActionButton(
                text = stringResource(R.string.action_retry),
                style = CtaStyle.GOLD,
                modifier = Modifier.fillMaxWidth(),
                onClick = onRetry,
            )
            if (onCloseGame != null) {
                AlongActionButton(
                    text = stringResource(R.string.action_close_game),
                    style = CtaStyle.SECONDARY,
                    modifier = Modifier.fillMaxWidth(),
                    onClick = onCloseGame,
                )
            }
        }
    }
}

/**
 * Decision 1419: something about the save the player should know whatever
 * panel is open (an earlier save was opened, paused lines were not restored,
 * the autosave failed), until they dismiss it.
 */
@Composable
private fun SessionNoticeCard(
    notice: SessionNotice,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    AlongFloatingCard(
        modifier = modifier
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(24.dp)
            .widthIn(max = 420.dp),
        borderColor = c.statusOrange,
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(
                text = stringResource(
                    when (notice) {
                        SessionNotice.EARLIER_SAVE_OPENED -> R.string.notice_earlier_save_opened
                        SessionNotice.SAVES_UNREADABLE -> R.string.notice_saves_unreadable
                        SessionNotice.PAUSED_LINES_NOT_RESTORED -> R.string.notice_paused_lines_not_restored
                        SessionNotice.AUTOSAVE_FAILED -> R.string.notice_autosave_failed
                        SessionNotice.CRASHED_SAVE_SKIPPED -> R.string.notice_crashed_save_skipped
                        SessionNotice.CRASHED_SAVES_SKIPPED_BUNDLED_OPENED -> R.string.notice_crashed_saves_skipped_demo
                    },
                ),
                color = c.textPrimary,
                style = AlongTheme.typography.bodyCompact,
            )
            AlongActionButton(
                text = stringResource(R.string.action_dismiss),
                style = CtaStyle.SECONDARY,
                modifier = Modifier.fillMaxWidth(),
                onClick = onDismiss,
            )
        }
    }
}

/**
 * Decision 1814 (A2): gentle notice shown when a prior Vulkan native crash
 * triggered automatic OpenGL ES 3.0 compatibility mode, or when both 3D
 * backends failed to initialize and the view safely degraded to 2D.
 */
@Composable
private fun GraphicsNoticeCard(
    notice: GraphicsFallbackNotice,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    AlongFloatingCard(
        modifier = modifier
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(24.dp)
            .widthIn(max = 420.dp),
        borderColor = c.statusOrange,
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(
                text = stringResource(
                    when (notice) {
                        GraphicsFallbackNotice.AUTO_SWITCHED_TO_OPENGL -> R.string.notice_3d_switched_to_opengl
                        GraphicsFallbackNotice.FALLBACK_TO_2D -> R.string.notice_3d_unavailable_fallback_2d
                    },
                ),
                color = c.textPrimary,
                style = AlongTheme.typography.bodyCompact,
            )
            AlongActionButton(
                text = stringResource(R.string.action_dismiss),
                style = CtaStyle.SECONDARY,
                modifier = Modifier.fillMaxWidth(),
                onClick = onDismiss,
            )
        }
    }
}

/**
 * Decision 1748: the first five minutes' coach. Marks steps the player has already
 * done, then shows the next one whose moment has come; it never leaves on a timer.
 * The frame is read here, not in [GameScreen], so the 10 Hz frames recompose only this slot.
 */
@Composable
private fun FirstFiveMinCoachHudSlot(
    done: Set<CoachStep>,
    onDoneChange: (Set<CoachStep>) -> Unit,
    frameFlow: StateFlow<WorldFrame?>,
    linesFlow: StateFlow<List<LineSummary>>,
    economyFlow: StateFlow<WorldEconomySummary?>,
    buyableLinesFlow: StateFlow<List<BuyableLineSummary>>,
    isRealMap: Boolean,
    is3DActive: Boolean,
    lineOpened: Boolean,
    followingTrain: Boolean,
    financeOpen: Boolean,
    visible: Boolean,
) {
    if (FirstFiveMinCoach.isFinished(done)) return
    val lines by linesFlow.collectAsStateWithLifecycle()
    val trainCountFlow = remember(frameFlow) { frameFlow.map { it?.trainCount ?: 0 }.distinctUntilChanged() }
    val activeTrains by trainCountFlow.collectAsStateWithLifecycle(initialValue = 0)
    val gameDayFlow = remember(frameFlow) {
        frameFlow.map { ((it?.seconds ?: 0L) / 86_400L + 1L).toInt().coerceAtLeast(1) }.distinctUntilChanged()
    }
    val gameDay by gameDayFlow.collectAsStateWithLifecycle(initialValue = 1)
    val buyableLines by buyableLinesFlow.collectAsStateWithLifecycle()
    val canBuyFlow = remember(economyFlow, buyableLines) {
        economyFlow.map { FirstFiveMinCoach.canBuyALine(it, buyableLines, CompanyAccounts.MAXIMUM_LOAN.amount) }.distinctUntilChanged()
    }
    val canBuyALine by canBuyFlow.collectAsStateWithLifecycle(initialValue = true)
    val context = CoachContext(
        isRealMap = isRealMap,
        ownedLines = lines.size,
        activeTrains = activeTrains,
        is3DActive = is3DActive,
        gameDay = gameDay,
        lineOpened = lineOpened,
        followingTrain = followingTrain,
        financeOpen = financeOpen,
        canBuyALine = canBuyALine,
    )
    LaunchedEffect(done, context) {
        val next = FirstFiveMinCoach.complete(done, context)
        if (next != done) onDoneChange(next)
    }
    val step = FirstFiveMinCoach.current(done, context) ?: return
    if (!visible) return
    CoachCardSlot(isFollowingTrain = followingTrain, map2D = !is3DActive) { placement, cardModifier ->
        FirstFiveMinCoachCard(
            step = step,
            stacksButton = placement.stacksButton,
            onDismiss = { onDoneChange(FirstFiveMinCoach.dismiss(done, step)) },
            modifier = cardModifier.widthIn(max = placement.maxWidth).heightIn(max = placement.maxHeight),
        )
    }
}

/** Decision 2559: the place of a card over the bare map's bottom ([resolveCoachCardPlacement]), for the coach's and the opening's word. */
@Composable
private fun CoachCardSlot(
    isFollowingTrain: Boolean,
    map2D: Boolean,
    card: @Composable (CoachCardPlacement, Modifier) -> Unit,
) {
    AlongSafeHudBox {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val fontScale = LocalDensity.current.fontScale
            val placement = resolveCoachCardPlacement(
                layoutMode = resolveHudLayoutMode(maxWidth, maxHeight, fontScale),
                isFollowingTrain = isFollowingTrain,
                map2D = map2D,
                maxWidth = maxWidth,
                maxHeight = maxHeight,
                fontScale = fontScale,
            )
            if (placement.visible) card(
                placement,
                Modifier
                    .align(Alignment.BottomCenter)
                    .padding(start = placement.start, end = placement.end, bottom = placement.bottom),
            )
        }
    }
}

private fun coachStepText(step: CoachStep): Int = when (step) {
    CoachStep.BUY_FIRST_LINE -> R.string.coach_buy_first_line
    CoachStep.SET_HEADWAY -> R.string.coach_set_headway
    CoachStep.FOLLOW_IN_3D -> R.string.coach_follow_in_3d
    CoachStep.CAMERA_3D_GESTURES -> R.string.coach_camera_3d_gestures
    CoachStep.CHECK_FINANCE -> R.string.coach_check_finance
}

@Composable
private fun FirstFiveMinCoachCard(
    step: CoachStep,
    stacksButton: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val stepLabel = stringResource(R.string.coach_step_a11y_fmt, step.number, CoachStep.COUNT)
    val dismissLabel = stringResource(R.string.coach_dismiss_a11y)
    val soft = c.accentTeal.copy(alpha = 0.14f)
    val words: @Composable (Modifier) -> Unit = { wordsModifier ->
        Column(modifier = wordsModifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                text = stringResource(R.string.coach_step_indicator_fmt, step.number, CoachStep.COUNT),
                color = c.accentTealOnTint,
                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
                modifier = Modifier
                    .semantics { contentDescription = stepLabel }
                    .background(soft, CircleShape)
                    .padding(horizontal = 7.dp, vertical = 1.dp),
            )
            Text(
                text = stringResource(coachStepText(step)),
                color = c.textPrimary,
                style = AlongTheme.typography.bodyCompact,
            )
        }
    }
    val button: @Composable (Modifier) -> Unit = { buttonModifier ->
        Box(
            contentAlignment = Alignment.Center,
            modifier = buttonModifier
                .heightIn(min = 48.dp)
                .widthIn(min = 48.dp)
                .clip(CircleShape)
                .clickable(role = Role.Button, onClickLabel = dismissLabel, onClick = onDismiss),
        ) {
            Text(
                text = stringResource(R.string.coach_got_it),
                color = c.accentTealOnTint,
                style = AlongTheme.typography.bodyCompact,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier
                    .background(soft, CircleShape)
                    .padding(horizontal = 14.dp, vertical = 7.dp),
            )
        }
    }
    // A new node per step, so TalkBack reads each newly shown step once.
    key(step) {
        AlongFloatingCard(
            modifier = modifier.semantics { liveRegion = LiveRegionMode.Polite },
            // Decision 2564: low, so the map keeps its middle: the button's 48 dp are most of its height.
            contentPadding = PaddingValues(start = 14.dp, end = 10.dp, top = 6.dp, bottom = 6.dp),
        ) {
            // Decision 2559: a tip too long for a low window scrolls; nothing of it is cut off.
            if (stacksButton) {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    words(Modifier.fillMaxWidth())
                    button(Modifier.align(Alignment.End))
                }
            } else {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    words(Modifier.weight(1f).verticalScroll(rememberScrollState()))
                    button(Modifier)
                }
            }
        }
    }
}

/**
 * Decision 1421: asked before a new game or another save takes the place of
 * a game with unsaved changes. Three ways on: save it and go on, go on
 * without saving, or stay (also the back button and a tap outside).
 */
@Composable
private fun UnsavedChangesDialog(
    onSaveAndContinue: () -> Unit,
    onSwitchWithoutSaving: () -> Unit,
    onCancel: () -> Unit,
) {
    val c = AlongTheme.colors
    Dialog(onDismissRequest = onCancel) {
        AlongFloatingCard(
            modifier = Modifier
                .widthIn(max = 420.dp)
                .testTag("unsaved-changes-dialog"),
            borderColor = c.statusOrange,
        ) {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    text = stringResource(R.string.unsaved_switch_title),
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle,
                )
                Text(
                    text = stringResource(R.string.unsaved_switch_message),
                    color = c.textSecondary,
                    style = AlongTheme.typography.bodyCompact,
                )
                AlongActionButton(
                    text = stringResource(R.string.unsaved_switch_save_action),
                    style = CtaStyle.GOLD,
                    leadingGlyph = AlongGlyph.Check,
                    modifier = Modifier.fillMaxWidth(),
                    onClick = onSaveAndContinue,
                )
                AlongActionButton(
                    text = stringResource(R.string.unsaved_switch_discard_action),
                    style = CtaStyle.SECONDARY,
                    modifier = Modifier.fillMaxWidth(),
                    onClick = onSwitchWithoutSaving,
                )
                AlongActionButton(
                    text = stringResource(R.string.action_cancel),
                    style = CtaStyle.SECONDARY,
                    modifier = Modifier.fillMaxWidth(),
                    onClick = onCancel,
                )
            }
        }
    }
}

/**
 * Decision 1672: the 3D map's corner small map ([MiniMap3DOverlay]) in the
 * corner [resolveMiniMap3DPlacement] leaves free of the HUD of the same window
 * size, font scale and fold posture. What it draws is read from [map] off the
 * main thread whenever the map changes.
 *
 * Decision 1708: each line whose stops are in [lineStopsFlow] is drawn in its
 * colour from [linesFlow] (the routes recomputed only when they change, not
 * with every second's line figures). With [viewport2DFlow] the small map is
 * over the 2D map: it shows the 2D camera's box and sends the 2D camera to
 * [camera2DRequests]; it is not shown when the stations give no
 * longitude/latitude fit to place it with.
 */
@Composable
private fun MiniMap3DHudSlot(
    map: WorldMap,
    orbitFlow: StateFlow<CameraOrbitalState?>,
    expanded: Boolean,
    onExpandedChange: (Boolean) -> Unit,
    activePanel: HudPanel,
    hudHidden: Boolean,
    isFollowingTrain: Boolean,
    onFocusWorld: (Float, Float) -> Unit,
    linesFlow: StateFlow<List<LineSummary>>,
    lineStopsFlow: StateFlow<Map<Long, MiniMapLineStops>>,
    viewport2DFlow: StateFlow<MiniMap2DViewport?>?,
    camera2DRequests: MutableSharedFlow<MiniMap2DCameraRequest>,
    onOpenOverview: () -> Unit,
) {
    val content by produceState<MiniMap3DContent?>(initialValue = null, map) {
        value = withContext(Dispatchers.Default) { MiniMap3DContent.from(map.tracks, map.stations) }
    }
    val linesState = linesFlow.collectAsStateWithLifecycle()
    val stopsState = lineStopsFlow.collectAsStateWithLifecycle()
    val linePaths by remember(map) {
        derivedStateOf { buildMiniMapLinePaths(linesState.value, stopsState.value, map.stations) }
    }
    val shown = content ?: return
    val toScene = shown.lonLat
    if (viewport2DFlow != null && toScene == null) return
    val map2D = remember(viewport2DFlow, toScene, camera2DRequests) {
        if (viewport2DFlow == null || toScene == null) {
            null
        } else {
            MiniMap2DBinding(viewport2DFlow, toScene) { target, animated ->
                camera2DRequests.tryEmit(MiniMap2DCameraRequest(target, animated))
            }
        }
    }
    val foldPosture = rememberFoldPostureInfo()
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    AlongSafeHudBox {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val fontScale = LocalDensity.current.fontScale
            val placement = resolveMiniMap3DPlacement(
                layoutMode = resolveHudLayoutMode(maxWidth, maxHeight, fontScale),
                activePanel = activePanel,
                hudHidden = hudHidden,
                isFollowingTrain = isFollowingTrain,
                maxWidth = maxWidth,
                maxHeight = maxHeight,
                fontScale = fontScale,
                foldPosture = foldPosture,
                isRtl = isRtl,
                map2D = map2D != null,
            )
            if (placement.visible) {
                val alignment = when (placement.corner) {
                    MiniMap3DCorner.BOTTOM_START -> Alignment.BottomStart
                    MiniMap3DCorner.BOTTOM_END -> Alignment.BottomEnd
                    MiniMap3DCorner.TOP_END -> Alignment.TopEnd
                }
                val padding = if (placement.corner == MiniMap3DCorner.TOP_END) {
                    Modifier.padding(top = placement.verticalMargin, end = placement.horizontalMargin)
                } else if (placement.corner == MiniMap3DCorner.BOTTOM_START) {
                    Modifier.padding(bottom = placement.verticalMargin, start = placement.horizontalMargin)
                } else {
                    Modifier.padding(bottom = placement.verticalMargin, end = placement.horizontalMargin)
                }
                MiniMap3DOverlay(
                    content = shown,
                    orbitFlow = orbitFlow,
                    expanded = expanded,
                    onExpandedChange = onExpandedChange,
                    longestSide = placement.longestSide,
                    onFocusWorld = onFocusWorld,
                    modifier = Modifier.align(alignment).then(padding),
                    linePaths = linePaths,
                    map2D = map2D,
                    lookOnly = isFollowingTrain,
                    onOpenOverview = onOpenOverview,
                )
            }
        }
    }
}

/**
 * Decision 1703 (Android port of iOS decision 1657, `YEO-3`): the 3D map's
 * station names on leader lines ([LeaderPins3DOverlay]), kept clear of the
 * HUD of the same window size, font scale, fold posture and open panel
 * ([resolveLeaderPinSafeInsets]) and of the system bars and cutouts. Drawn in
 * the 3D view's own coordinates (the whole screen), under the small map and
 * the HUD; which stations are interchanges is read from [map] off the main
 * thread whenever the map changes. Hidden with the HUD.
 */
@Composable
private fun LeaderPins3DHudSlot(
    map: WorldMap,
    orbitFlow: StateFlow<CameraOrbitalState?>,
    framingShift: CameraFramingShift,
    activePanel: HudPanel,
    hudHidden: Boolean,
    isFollowingTrain: Boolean,
    selectedStationIndex: Int?,
    onSelectStation: (Int) -> Unit,
) {
    val classes by produceState<List<StationPinClass?>?>(initialValue = null, map) {
        value = withContext(Dispatchers.Default) {
            val pieces = MiniMap3DContent.from(map.tracks, map.stations)?.tracks.orEmpty()
            classifyStationPins(map.stations, pieces)
        }
    }
    val shown = classes ?: return
    if (hudHidden) return
    val foldPosture = rememberFoldPostureInfo()
    val layoutDirection = LocalLayoutDirection.current
    val isRtl = layoutDirection == LayoutDirection.Rtl
    val density = LocalDensity.current
    val system = WindowInsets.safeDrawing
    val sysTop = with(density) { system.getTop(this).toDp() }
    val sysBottom = with(density) { system.getBottom(this).toDp() }
    val sysLeft = with(density) { system.getLeft(this, layoutDirection).toDp() }
    val sysRight = with(density) { system.getRight(this, layoutDirection).toDp() }
    // Decision 1771: keep station pins after top HUD and tool dock in TalkBack traversal.
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .semantics {
                isTraversalGroup = true
                traversalIndex = 1f
            },
    ) {
        // The HUD lays itself out inside the safe area, so its rules read that size.
        val hudWidth = (maxWidth - sysLeft - sysRight).coerceAtLeast(0.dp)
        val hudHeight = (maxHeight - sysTop - sysBottom).coerceAtLeast(0.dp)
        val fontScale = density.fontScale
        val layoutMode = resolveHudLayoutMode(hudWidth, hudHeight, fontScale)
        val sidePanelWidth = when (layoutMode) {
            HudLayoutMode.TABLET_FOLDABLE_DOCK -> computeSidePanelWidth(hudWidth, foldPosture, isRtl, fontScale)
            HudLayoutMode.PHONE_LANDSCAPE_RAIL -> computePhoneLandscapePanelWidth(hudWidth, fontScale)
            HudLayoutMode.NARROW_BOTTOM_SHEET -> hudWidth
        }
        val hud = resolveLeaderPinSafeInsets(
            layoutMode = layoutMode,
            narrowTopLayout = resolveNarrowTopHudLayout(hudWidth, fontScale),
            activePanel = activePanel,
            hudHidden = false,
            isFollowingTrain = isFollowingTrain,
            maxWidthDp = hudWidth.value,
            fontScale = fontScale,
            sidePanelWidthDp = sidePanelWidth.value,
            narrowDrawerMaxHeightDp = computeNarrowDrawerMaxHeight(hudWidth, hudHeight, fontScale, foldPosture).value,
            isRtl = isRtl,
        )
        val insets = LeaderPinInsets(
            top = hud.top + sysTop.value,
            left = hud.left + sysLeft.value,
            bottom = hud.bottom + sysBottom.value,
            right = hud.right + sysRight.value,
        )
        LeaderPins3DOverlay(
            stations = map.stations,
            stationClasses = shown,
            orbitFlow = orbitFlow,
            framingShift = framingShift,
            safeInsets = insets,
            selectedStationIndex = selectedStationIndex,
            onSelectStation = onSelectStation,
        )
    }
}

/**
 * Decision 1703 (Google Play 1.0, P0-6): the 3D map's OpenStreetMap credit,
 * a small capsule in the top start corner under the top HUD
 * ([resolveOsmAttributionPlacement]), away from the small map's corners. A
 * tap opens the settings at the sources tab, with the full ODbL credit and
 * the privacy policy. Decision 1762: it names the open map's own sources, as
 * iOS's `DataSourceCredits.map3DPhoto` does ([DataSourceCreditsCatalog.map3DCorner]).
 * Decision 1907: [currentPlace] stands before it on the same row, gone with the HUD.
 */
@Composable
private fun OsmAttribution3DHudSlot(
    hudHidden: Boolean,
    secondRowWidth: Dp,
    activePanel: HudPanel,
    currentPlace: CurrentPlaceName?,
    regionId: String?,
    onOpenSources: () -> Unit,
) {
    val c = AlongTheme.colors
    val label = DataSourceCreditsCatalog.map3DCorner(regionId, rememberCreditLanguage())
    val description = label + ". " + stringResource(R.string.osm_attribution_description)
    val foldPosture = rememberFoldPostureInfo()
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    AlongSafeHudBox {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val fontScale = LocalDensity.current.fontScale
            val layoutMode = resolveHudLayoutMode(maxWidth, maxHeight, fontScale)
            val placement = resolveOsmAttributionPlacement(
                layoutMode = layoutMode,
                narrowTopLayout = resolveNarrowTopHudLayout(maxWidth, fontScale),
                hudHidden = hudHidden,
                maxWidthDp = maxWidth.value,
                fontScale = fontScale,
            )
            val caption = resolveMapCaptionRow(
                maxWidth = maxWidth,
                fontScale = fontScale,
                startMargin = placement.startMarginDp.dp,
                secondRowWidth = if (hudHidden) 0.dp else secondRowWidth,
                trailingReserve = if (hudHidden) 12.dp else captionTrailingReserve(layoutMode, activePanel, maxWidth, fontScale, foldPosture, isRtl),
                hasCredit = true,
            )
            Row(
                horizontalArrangement = Arrangement.spacedBy(MAP_CAPTION_GAP_DP),
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(start = caption.start, top = placement.topMarginDp.dp)
                    .widthIn(max = caption.maxWidth)
                    .height(OSM_ATTRIBUTION_HEIGHT_DP.dp),
            ) {
                if (!hudHidden && currentPlace != null) caption.placeMaxWidth?.let { CurrentPlacePill(currentPlace, it) }
                Box(
                    contentAlignment = Alignment.CenterStart,
                    modifier = Modifier
                        .weight(1f, fill = false)
                        .height(OSM_ATTRIBUTION_HEIGHT_DP.dp)
                        .widthIn(min = MIN_TOUCH_TARGET_DP)
                        .clickable(role = Role.Button, onClick = onOpenSources)
                        .semantics { contentDescription = description },
                ) {
                    Text(
                        text = label,
                        color = c.textSecondary,
                        style = AlongTheme.typography.microLabel.copy(fontSize = 10.sp),
                        maxLines = 1,
                        softWrap = false,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier
                            .background(c.mapCaption, RoundedCornerShape(MAP_CAPTION_CORNER_DP))
                            .padding(horizontal = 6.dp, vertical = 2.dp),
                    )
                }
            }
        }
    }
}

/**
 * Decision 2006 (iOS decision 1997): the 3D map's compass ([Map3DCompassOverlay])
 * where [resolveMap3DCompassPlacement] finds room for it in the HUD of the same
 * window size, font scale and fold posture. [covered]: something covers the
 * whole map.
 */
@Composable
private fun Map3DCompassHudSlot(
    orbitFlow: StateFlow<CameraOrbitalState?>,
    activePanel: HudPanel,
    hudHidden: Boolean,
    isFollowingTrain: Boolean,
    covered: Boolean,
    onResetNorth: () -> Unit,
) {
    val foldPosture = rememberFoldPostureInfo()
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    AlongSafeHudBox {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val fontScale = LocalDensity.current.fontScale
            val placement = resolveMap3DCompassPlacement(
                layoutMode = resolveHudLayoutMode(maxWidth, maxHeight, fontScale),
                activePanel = activePanel,
                maxWidth = maxWidth,
                maxHeight = maxHeight,
                fontScale = fontScale,
                foldPosture = foldPosture,
                isRtl = isRtl,
            )
            Map3DCompassOverlay(
                orbitFlow = orbitFlow,
                mode3D = true, // This slot stands in the 3D map's own branch.
                isFollowingTrain = isFollowingTrain,
                inspectionMode = hudHidden,
                hasBlockingSheet = covered || !placement.visible,
                onResetNorth = onResetNorth,
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(start = placement.startMargin, top = placement.topMargin),
            )
        }
    }
}

/** Decision 2564: the corner of the place's name and the credit: words on the map, not buttons of the HUD. */
private val MAP_CAPTION_CORNER_DP: Dp = 5.dp

/** Decision 2575: [topTrailingReserve] for the side panel of this window; the network overview is a panel too. */
private fun captionTrailingReserve(
    layoutMode: HudLayoutMode, activePanel: HudPanel, maxWidth: Dp, fontScale: Float, foldPosture: FoldPostureInfo, isRtl: Boolean,
): Dp = topTrailingReserve(
    layoutMode, activePanel != HudPanel.NONE,
    when (layoutMode) {
        HudLayoutMode.TABLET_FOLDABLE_DOCK -> computeSidePanelWidth(maxWidth, foldPosture, isRtl, fontScale)
        HudLayoutMode.PHONE_LANDSCAPE_RAIL -> computePhoneLandscapePanelWidth(maxWidth, fontScale)
        HudLayoutMode.NARROW_BOTTOM_SHEET -> 0.dp
    },
)

/**
 * Decision 1907: the 2D map's place pill, where the 3D map has it; MapLibre shows that map's credit itself.
 * Decision 2575: an alert starts on this very line here, so the name waits until it is gone.
 */
@Composable
private fun CurrentPlace2DHudSlot(
    currentPlace: CurrentPlaceName?,
    secondRowWidth: Dp,
    activePanel: HudPanel,
    insolvencyBannerFlow: StateFlow<InsolvencyBannerState?>,
    signalStateFlow: StateFlow<SignalAlertPresentationState>,
) {
    if (currentPlace == null) return
    val insolvency by insolvencyBannerFlow.collectAsStateWithLifecycle()
    val signals by signalStateFlow.collectAsStateWithLifecycle()
    val foldPosture = rememberFoldPostureInfo()
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    AlongSafeHudBox {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            val fontScale = LocalDensity.current.fontScale
            val layoutMode = resolveHudLayoutMode(maxWidth, maxHeight, fontScale)
            val placement = resolveOsmAttributionPlacement(
                layoutMode = layoutMode,
                narrowTopLayout = resolveNarrowTopHudLayout(maxWidth, fontScale),
                hudHidden = false,
                maxWidthDp = maxWidth.value,
                fontScale = fontScale,
            )
            val caption = resolveMapCaptionRow(
                maxWidth = maxWidth,
                fontScale = fontScale,
                startMargin = placement.startMarginDp.dp,
                secondRowWidth = secondRowWidth,
                trailingReserve = captionTrailingReserve(layoutMode, activePanel, maxWidth, fontScale, foldPosture, isRtl),
                hasCredit = false,
                alertOnThisLine = signals.hud != null || (insolvency != null && activePanel != HudPanel.FINANCE),
            )
            val placeMaxWidth = caption.placeMaxWidth ?: return@BoxWithConstraints
            Box(
                contentAlignment = Alignment.CenterStart,
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(start = caption.start, top = placement.topMarginDp.dp)
                    .height(OSM_ATTRIBUTION_HEIGHT_DP.dp),
            ) {
                CurrentPlacePill(currentPlace, placeMaxWidth)
            }
        }
    }
}

/** Decision 1907: the name of the place the camera looks at. Not a control: a finger goes through it to the map. */
@Composable
private fun CurrentPlacePill(place: CurrentPlaceName, maxWidth: Dp) {
    val c = AlongTheme.colors
    val description = stringResource(R.string.current_place_a11y_fmt, place.name)
    Text(
        text = place.name,
        color = c.textPrimary,
        style = AlongTheme.typography.microLabel,
        maxLines = 1,
        softWrap = false,
        overflow = TextOverflow.Ellipsis,
        modifier = Modifier
            .widthIn(max = maxWidth)
            .semantics { contentDescription = description }
            .background(c.mapCaption, RoundedCornerShape(MAP_CAPTION_CORNER_DP))
            .padding(horizontal = 6.dp, vertical = 2.dp),
    )
}

/**
 * Decision 1907: the place the 3D camera ([orbitFlow]) or, when given, the 2D
 * one ([viewport2DFlow]) looks at, whatever it follows. Looked up off the
 * main thread, at most once a second; the wait keeps only the camera's newest
 * place, so where it comes to rest is always looked at too.
 */
@Composable
private fun rememberCurrentPlaceName(
    map: WorldMap,
    region: WorldRegionInfo?,
    language: CreditLanguage,
    orbitFlow: StateFlow<CameraOrbitalState?>,
    viewport2DFlow: StateFlow<MiniMap2DViewport?>?,
): CurrentPlaceName? {
    val assets = LocalContext.current.applicationContext.assets
    val inTaiwan = CameraMapRegion.of(region?.regionId) == CameraMapRegion.TAIWAN
    // Only Taiwan's townships are in the app; elsewhere the stations alone are named.
    val townships by produceState<List<Township>?>(initialValue = null, inTaiwan) {
        value = if (!inTaiwan) {
            emptyList()
        } else {
            withContext(Dispatchers.IO) {
                runCatching { assets.open(TAIWAN_TOWNSHIPS_ASSET).bufferedReader().useLines(Townships::parse) }
                    .onFailure { Log.w("GameScreen", "No township names", it) }
                    .getOrDefault(emptyList())
            }
        }
    }
    val place by produceState<CurrentPlaceName?>(null, map, region, townships, language, viewport2DFlow) {
        val outlines = townships ?: return@produceState
        val geo = SceneGeoFrame.of(region, map.stations)
        if (viewport2DFlow != null && geo == null) {
            // A blank map has no longitude and latitude to look the 2D camera up by.
            value = null
            return@produceState
        }
        val tracker = CurrentPlaceTracker(CurrentPlaceFinder(map.stations, geo, outlines, language)::at)
        val points: Flow<MiniMapPoint?> = if (viewport2DFlow == null) {
            orbitFlow.map { orbit -> orbit?.let { MiniMapPoint(it.targetX, it.targetZ) } }
        } else {
            viewport2DFlow.map { seen ->
                if (seen == null || geo == null) null else MiniMapPoint(geo.sceneX(seen.centerLongitude), geo.sceneZ(seen.centerLatitude))
            }
        }
        points.conflate().collect { point ->
            if (point != null) {
                value = withContext(Dispatchers.Default) { tracker.update(point) }
                delay(CurrentPlaceName.MINIMUM_INTERVAL_MILLIS)
            }
        }
    }
    return place
}

/**
 * Reusable adaptive HUD scaffold shared between live [GameScreen] and Phase 3
 * tablet/foldable/split-screen Compose `@Preview` verifications.
 */
@Composable
fun GameHudOverlay(
    frameFlow: StateFlow<WorldFrame?>,
    stats3dFlow: StateFlow<Stats3D?>,
    speed: Speed,
    mode: ViewMode,
    preset: CameraPreset3D,
    activePanel: HudPanel,
    themePreference: ThemePreference,
    lowPower3D: Boolean,
    showDevTelemetry: Boolean,
    hudHidden: Boolean,
    isFollowingTrain: Boolean,
    followedTrainId: Long?,
    stations: List<StationPlace> = emptyList(),
    economyFlow: StateFlow<WorldEconomySummary?> = EmptyOperationalFlows.economy,
    linesFlow: StateFlow<List<LineSummary>> = EmptyOperationalFlows.lines,
    lineDetailFlow: StateFlow<LineDetail?> = EmptyOperationalFlows.lineDetail,
    lineDispatchFlow: StateFlow<LineDispatchState?> = EmptyOperationalFlows.lineDispatch,
    stationDetailFlow: StateFlow<StationDetail?> = EmptyOperationalFlows.stationDetail,
    buyableLinesFlow: StateFlow<List<BuyableLineSummary>> = EmptyOperationalFlows.buyableLines,
    saveSlotsFlow: StateFlow<List<SaveSlotSummary>> = EmptyOperationalFlows.saveSlots,
    actionFeedbackFlow: StateFlow<InteractiveActionFeedback?> = EmptyOperationalFlows.actionFeedback,
    followedTrainFlow: StateFlow<TrainFollowState?> = EmptyOperationalFlows.followedTrain,
    // Decision 1421: each train's line index by the train's number ([GameSession.trainLines]).
    trainLinesFlow: StateFlow<Map<Long, Int>> = EmptyOperationalFlows.trainLines,
    // Decision 1962: each train's service by the train's number ([GameSession.trainServices]).
    trainServicesFlow: StateFlow<Map<Long, Int>> = EmptyOperationalFlows.trainServices,
    selectedLineIndex: Int? = null,
    selectedStationIndex: Int? = null,
    settingsInitialTab: Int = 0,
    renderTier: RenderTier3D = if (lowPower3D) RenderTier3D.LOW_POWER else RenderTier3D.AUTO,
    clayOverview: Boolean = CLAY_OVERVIEW_DEFAULT,
    onClayOverviewChange: (Boolean) -> Unit = {},
    festiveDecorations: Boolean = FESTIVE_DECORATIONS_DEFAULT,
    onFestiveDecorationsChange: (Boolean) -> Unit = {},
    trafficDensity: Map3DTrafficDensity = Map3DTrafficDensity.NORMAL,
    onTrafficDensityChange: (Map3DTrafficDensity) -> Unit = {},
    // Decision 1734: the train look picker, on each line's page since decision 1842.
    trainLiveryChoices: Map<String, TrainLiveryChoice> = emptyMap(),
    onChooseTrainLivery: (String, TrainLiveryChoice) -> Unit = { _, _ -> },
    onResetTrainLiveries: () -> Unit = {},
    regionPicker: RegionPickerState? = null,
    onStartRegionNewGame: (String, String, Boolean) -> Unit = { _, _, _ -> },
    activeRegionId: String? = null,
    runtimeGuard: RuntimeMemoryThermalController? = null,
    preferOpenGL3D: Boolean = false,
    onPreferOpenGL3DChange: (Boolean) -> Unit = {},
    onSelectLine: (Int?) -> Unit = {},
    airRoutesOpen: Boolean = false,
    onAirRoutesOpenChange: (Boolean) -> Unit = {},
    onSelectStation: (Int?) -> Unit = {},
    onOpenLineFromStation: (Int) -> Unit = { idx -> onSelectLine(idx) },
    onOpenStationFromLine: (Int) -> Unit = { idx -> onSelectStation(idx) },
    onFocusStation3D: (StationPlace) -> Unit = {},
    onBuyCatalogLine: (BuyableLineSummary, String) -> Unit = { _, _ -> },
    onSetLineOperating: (LineSummary, Boolean) -> Unit = { _, _ -> },
    onAddTrainToLine: (LineSummary) -> Unit = {},
    onRemoveTrainFromLine: (LineSummary) -> Unit = {},
    onSetLineHeadway: (LineSummary, Int) -> Unit = { _, _ -> },
    onStationCommerce: (StationCommerceRequest) -> Unit = {},
    onExpandStation: (StationExpansionRequest) -> Unit = {},
    onSaveCurrentGame: (String, Boolean) -> Unit = { _, _ -> },
    onLoadSaveSlot: (SaveSlotSummary) -> Unit = {},
    onDeleteSaveSlot: (SaveSlotSummary) -> Unit = {},
    onStartFreshDemo: (String) -> Unit = {},
    onStartTaiwanNewGame: (String, Boolean) -> Unit = { _, _ -> },
    onDismissFeedback: () -> Unit = {},
    onSpeed: (Speed) -> Unit = {},
    onPreset: (CameraPreset3D) -> Unit = {},
    onTogglePanel: (HudPanel) -> Unit = {},
    onClosePanel: () -> Unit = {},
    onToggleFollow: () -> Unit = {},
    onFollowTrain: (Long?) -> Unit = {},
    onStopFollow: () -> Unit = {},
    onThemePreferenceChange: (ThemePreference) -> Unit = {},
    onLowPower3DChange: (Boolean) -> Unit = {},
    onRenderTierChange: (RenderTier3D) -> Unit = { tier -> onLowPower3DChange(tier == RenderTier3D.LOW_POWER) },
    onShowDevTelemetryChange: (Boolean) -> Unit = {},
    onLegacy2DChange: (Boolean) -> Unit = {},
    onHideHud: () -> Unit = {},
    onSecondRowWidth: (Dp) -> Unit = {},
    onShowHud: () -> Unit = {},
    foldPostureOverride: FoldPostureInfo? = null,
    simulatedSafePadding: PaddingValues = PaddingValues(0.dp),
    onCameraFramingShiftChange: (CameraFramingShift) -> Unit = {},
    // Decision 1842: the network overview; without it its panel is empty.
    networkOverview: NetworkOverviewProps? = null,
    onNetworkStep: (NetworkOverviewStep) -> Unit = {},
    onNetworkOverviewStageChange: (NetworkOverviewStage) -> Unit = {},
    railLevelView: Boolean = false,
    onRailLevelViewChange: (Boolean) -> Unit = {},
    onShowLineOnOverview: ((LineSummary) -> Unit)? = null,
    packDownloadHub: MapPackDownloadHub? = null,
    networkRecords: NetworkRecordsProps? = null,
    goals: GoalsPanelProps? = null,
    passport: PassportPanelProps? = null,
    financeWrite: FinanceWriteBindings? = null,
    insolvencyBannerFlow: StateFlow<InsolvencyBannerState?> = EmptyOperationalFlows.insolvencyBanner,
    financeTabRequest: FinanceTabRequest? = null,
    isFreePlayLockedFlow: StateFlow<Boolean> = EmptyOperationalFlows.isFreePlayLocked,
) {
    val liveFoldPosture = if (foldPostureOverride == null) rememberFoldPostureInfo() else foldPostureOverride
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val latestNetworkPanel by rememberUpdatedState<@Composable (NetworkOverviewLayout) -> Unit> { layout ->
        if (networkOverview != null) {
            NetworkOverviewPanelLeaf(
                props = networkOverview,
                onStep = onNetworkStep,
                layout = layout,
                frameFlow = frameFlow,
                linesFlow = linesFlow,
                trainLinesFlow = trainLinesFlow,
                followedTrainId = if (isFollowingTrain) followedTrainId else null,
                selectedStationIndex = selectedStationIndex,
                onOpenLine = onOpenLineFromStation,
                onOpenStation = onOpenStationFromLine,
                onClose = onClosePanel,
            )
        }
    }
    // One overview, moved between the drawer and the whole screen with its tab, its zoom and its place.
    val networkPanel = remember { movableContentOf<NetworkOverviewLayout> { layout -> latestNetworkPanel(layout) } }
    val opsProps = OperationalHudProps(
        stations = stations,
        economyFlow = economyFlow,
        linesFlow = linesFlow,
        lineDetailFlow = lineDetailFlow,
        lineDispatchFlow = lineDispatchFlow,
        stationDetailFlow = stationDetailFlow,
        buyableLinesFlow = buyableLinesFlow,
        saveSlotsFlow = saveSlotsFlow,
        actionFeedbackFlow = actionFeedbackFlow,
        followedTrainFlow = followedTrainFlow,
        trainLinesFlow = trainLinesFlow,
        trainServicesFlow = trainServicesFlow,
        selectedLineIndex = selectedLineIndex,
        selectedStationIndex = selectedStationIndex,
        settingsInitialTab = settingsInitialTab,
        onSelectLine = onSelectLine,
        airRoutesOpen = airRoutesOpen,
        onAirRoutesOpenChange = onAirRoutesOpenChange,
        onSelectStation = onSelectStation,
        onOpenLineFromStation = onOpenLineFromStation,
        onOpenStationFromLine = onOpenStationFromLine,
        onFocusStation3D = onFocusStation3D,
        onBuyCatalogLine = onBuyCatalogLine,
        onSetLineOperating = onSetLineOperating,
        onAddTrainToLine = onAddTrainToLine,
        onRemoveTrainFromLine = onRemoveTrainFromLine,
        onSetLineHeadway = onSetLineHeadway,
        onStationCommerce = onStationCommerce,
        onExpandStation = onExpandStation,
        onSaveCurrentGame = onSaveCurrentGame,
        onLoadSaveSlot = onLoadSaveSlot,
        onDeleteSaveSlot = onDeleteSaveSlot,
        onStartFreshDemo = onStartFreshDemo,
        onStartTaiwanNewGame = onStartTaiwanNewGame,
        onDismissFeedback = onDismissFeedback,
        clayOverview = clayOverview,
        onClayOverviewChange = onClayOverviewChange,
        festiveDecorations = festiveDecorations,
        onFestiveDecorationsChange = onFestiveDecorationsChange,
        trafficDensity = trafficDensity,
        onTrafficDensityChange = onTrafficDensityChange,
        trainLiveryChoices = trainLiveryChoices,
        onChooseTrainLivery = onChooseTrainLivery,
        onResetTrainLiveries = onResetTrainLiveries,
        regionPicker = regionPicker,
        onStartRegionNewGame = onStartRegionNewGame,
        activeRegionId = activeRegionId,
        runtimeGuard = runtimeGuard,
        preferOpenGL3D = preferOpenGL3D,
        onPreferOpenGL3DChange = onPreferOpenGL3DChange,
        networkPanel = networkPanel,
        railLevelView = railLevelView,
        onRailLevelViewChange = onRailLevelViewChange,
        onShowLineOnOverview = onShowLineOnOverview,
        packDownloadHub = packDownloadHub,
        networkRecords = networkRecords,
        goals = goals,
        passport = passport,
        financeWrite = financeWrite,
        insolvencyBannerFlow = insolvencyBannerFlow,
        financeTabRequest = financeTabRequest,
        isFreePlayLockedFlow = isFreePlayLockedFlow,
    )

    AlongSafeHudBox(
        modifier = Modifier.semantics { isTraversalGroup = true },
        simulatedSafePadding = simulatedSafePadding,
    ) {
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            // Decision 1406: the user's font scale joins the window size in every layout choice.
            val fontScale = LocalDensity.current.fontScale
            val layoutMode = resolveHudLayoutMode(maxWidth, maxHeight, fontScale)
            val sidePanelWidth = when (layoutMode) {
                HudLayoutMode.TABLET_FOLDABLE_DOCK -> computeSidePanelWidth(maxWidth, liveFoldPosture, isRtl, fontScale)
                HudLayoutMode.PHONE_LANDSCAPE_RAIL -> computePhoneLandscapePanelWidth(maxWidth, fontScale)
                HudLayoutMode.NARROW_BOTTOM_SHEET -> maxWidth
            }
            val panelContentWidth = computePanelContentWidth(layoutMode, maxWidth, sidePanelWidth)
            val framingShift = if (hudHidden || mode != ViewMode.MAP_3D) {
                CameraFramingShift()
            } else {
                computeCameraFramingShift(
                    layoutMode = layoutMode,
                    activePanel = activePanel,
                    maxWidth = maxWidth,
                    sidePanelWidth = sidePanelWidth,
                    isRtl = isRtl,
                )
            }
            LaunchedEffect(framingShift) {
                onCameraFramingShiftChange(framingShift)
            }
            val networkLayout = resolveNetworkOverviewLayout(
                layoutMode = layoutMode,
                activePanel = if (hudHidden) HudPanel.NONE else activePanel,
                fullRequested = networkOverview?.fullRequested == true,
                maxWidth = maxWidth,
                maxHeight = maxHeight,
                fontScale = fontScale,
                foldPosture = liveFoldPosture,
            )
            LaunchedEffect(networkLayout.stage) {
                onNetworkOverviewStageChange(networkLayout.stage)
            }

            if (hudHidden) {
                AlongHudIconTile(
                    glyph = AlongGlyph.Eye,
                    contentDescription = stringResource(R.string.tool_show_hud),
                    circular = true,
                    isActive = true,
                    // Lit so that it is found; it is no choice to be read as chosen.
                    saysSelection = false,
                    tileSize = 38.dp,
                    onClick = onShowHud,
                    modifier = Modifier
                        .align(
                            if (layoutMode == HudLayoutMode.PHONE_LANDSCAPE_RAIL) Alignment.CenterEnd
                            else Alignment.BottomEnd,
                        )
                        .padding(12.dp),
                )
            } else CompositionLocalProvider(
                LocalPanelContentWidth provides panelContentWidth,
                LocalNetworkOverviewLayout provides networkLayout,
            ) {
                when (layoutMode) {
                    HudLayoutMode.NARROW_BOTTOM_SHEET -> NarrowBottomSheetHudLayout(
                        maxWidth = maxWidth,
                        maxHeight = maxHeight,
                        fontScale = fontScale,
                        foldPosture = liveFoldPosture,
                        frameFlow = frameFlow,
                        stats3dFlow = stats3dFlow,
                        ops = opsProps,
                        speed = speed,
                        mode = mode,
                        preset = preset,
                        activePanel = activePanel,
                        themePreference = themePreference,
                        lowPower3D = lowPower3D,
                        renderTier = renderTier,
                        showDevTelemetry = showDevTelemetry,
                        isFollowingTrain = isFollowingTrain,
                        followedTrainId = followedTrainId,
                        onSpeed = onSpeed,
                        onPreset = onPreset,
                        onTogglePanel = onTogglePanel,
                        onClosePanel = onClosePanel,
                        onFollowTrain = onFollowTrain,
                        onStopFollow = onStopFollow,
                        onThemePreferenceChange = onThemePreferenceChange,
                        onLowPower3DChange = onLowPower3DChange,
                        onRenderTierChange = onRenderTierChange,
                        onShowDevTelemetryChange = onShowDevTelemetryChange,
                        onLegacy2DChange = onLegacy2DChange,
                        onHideHud = onHideHud,
                    )
                    HudLayoutMode.PHONE_LANDSCAPE_RAIL -> PhoneLandscapeRailHudLayout(
                        maxWidth = maxWidth,
                        sidePanelWidth = sidePanelWidth,
                        maxHeight = maxHeight,
                        fontScale = fontScale,
                        frameFlow = frameFlow,
                        stats3dFlow = stats3dFlow,
                        ops = opsProps,
                        speed = speed,
                        mode = mode,
                        preset = preset,
                        activePanel = activePanel,
                        themePreference = themePreference,
                        lowPower3D = lowPower3D,
                        renderTier = renderTier,
                        showDevTelemetry = showDevTelemetry,
                        isFollowingTrain = isFollowingTrain,
                        followedTrainId = followedTrainId,
                        onSpeed = onSpeed,
                        onPreset = onPreset,
                        onTogglePanel = onTogglePanel,
                        onClosePanel = onClosePanel,
                        onToggleFollow = onToggleFollow,
                        onFollowTrain = onFollowTrain,
                        onStopFollow = onStopFollow,
                        onThemePreferenceChange = onThemePreferenceChange,
                        onLowPower3DChange = onLowPower3DChange,
                        onRenderTierChange = onRenderTierChange,
                        onShowDevTelemetryChange = onShowDevTelemetryChange,
                        onLegacy2DChange = onLegacy2DChange,
                        onHideHud = onHideHud,
                        onSecondRowWidth = onSecondRowWidth,
                    )
                    HudLayoutMode.TABLET_FOLDABLE_DOCK -> TabletFoldableHudLayout(
                        maxWidth = maxWidth,
                        maxHeight = maxHeight,
                        sidePanelWidth = sidePanelWidth,
                        foldPosture = liveFoldPosture,
                        frameFlow = frameFlow,
                        stats3dFlow = stats3dFlow,
                        ops = opsProps,
                        speed = speed,
                        mode = mode,
                        preset = preset,
                        activePanel = activePanel,
                        themePreference = themePreference,
                        lowPower3D = lowPower3D,
                        renderTier = renderTier,
                        showDevTelemetry = showDevTelemetry,
                        isFollowingTrain = isFollowingTrain,
                        followedTrainId = followedTrainId,
                        onSpeed = onSpeed,
                        onPreset = onPreset,
                        onTogglePanel = onTogglePanel,
                        onClosePanel = onClosePanel,
                        onToggleFollow = onToggleFollow,
                        onFollowTrain = onFollowTrain,
                        onStopFollow = onStopFollow,
                        onThemePreferenceChange = onThemePreferenceChange,
                        onLowPower3DChange = onLowPower3DChange,
                        onRenderTierChange = onRenderTierChange,
                        onShowDevTelemetryChange = onShowDevTelemetryChange,
                        onLegacy2DChange = onLegacy2DChange,
                        onHideHud = onHideHud,
                    )
                }
            }
        }
    }
}

/**
 * Tablet / Unfolded Foldable / DeX layout (`>= 680.dp` width, `>= 480.dp` height,
 * adhering strictly to `ipad-layout-1120`):
 * - No permanent sidebar and never places a vertical tool rail beside an open panel.
 * - Uses a compact floating bottom tool dock (centered when idle, trailing-aligned
 *   when following a train or avoiding a vertical book-mode hinge).
 * - Open panel floats cleanly on the trailing edge with width strictly capped at
 *   `min(380.dp, maxWidth * 0.45f)` so the 3D map keeps full breadth.
 */
@Composable
private fun TabletFoldableHudLayout(
    maxWidth: Dp,
    maxHeight: Dp,
    sidePanelWidth: Dp,
    foldPosture: FoldPostureInfo,
    frameFlow: StateFlow<WorldFrame?>,
    stats3dFlow: StateFlow<Stats3D?>,
    ops: OperationalHudProps,
    speed: Speed,
    mode: ViewMode,
    preset: CameraPreset3D,
    activePanel: HudPanel,
    themePreference: ThemePreference,
    lowPower3D: Boolean,
    renderTier: RenderTier3D,
    showDevTelemetry: Boolean,
    isFollowingTrain: Boolean,
    followedTrainId: Long?,
    onSpeed: (Speed) -> Unit,
    onPreset: (CameraPreset3D) -> Unit,
    onTogglePanel: (HudPanel) -> Unit,
    onClosePanel: () -> Unit,
    onToggleFollow: () -> Unit,
    onFollowTrain: (Long?) -> Unit,
    onStopFollow: () -> Unit,
    onThemePreferenceChange: (ThemePreference) -> Unit,
    onLowPower3DChange: (Boolean) -> Unit,
    onRenderTierChange: (RenderTier3D) -> Unit,
    onShowDevTelemetryChange: (Boolean) -> Unit,
    onLegacy2DChange: (Boolean) -> Unit,
    onHideHud: () -> Unit,
) {
    val singleRowTop = maxWidth >= 900.dp
    val bottomReserve = 82.dp
    val panelTopPadding = computeTabletPanelTopPadding(maxWidth, foldPosture)
    val panelMaxHeight = computeTabletPanelMaxHeight(maxWidth, maxHeight, foldPosture)

    Box(Modifier.fillMaxSize()) {
        // Top Perimeter
        if (singleRowTop) {
            Row(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 10.dp)
                    .semantics { isTraversalGroup = true },
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.Top,
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        AlongHudIconTile(
                            glyph = AlongGlyph.Menu,
                            contentDescription = stringResource(R.string.tool_menu),
                            isActive = activePanel == HudPanel.SETTINGS,
                            tileSize = 40.dp,
                            onClick = { onTogglePanel(HudPanel.SETTINGS) },
                        )
                        ClockSpeedStatusPillLeaf(
                            frameFlow = frameFlow,
                            speed = speed,
                            lowPower3D = lowPower3D && mode == ViewMode.MAP_3D,
                            onSpeed = onSpeed,
                            modifier = Modifier.testTag("status"),
                        )
                        FinanceStatusPillLeaf(
                            economyFlow = ops.economyFlow,
                            active = activePanel == HudPanel.FINANCE,
                            compact = maxWidth < 980.dp,
                            onClick = { onTogglePanel(HudPanel.FINANCE) },
                            insolvencyBannerFlow = ops.insolvencyBannerFlow,
                        )
                        if (mode == ViewMode.MAP_3D) SightsHudTile(ops.passport, active = activePanel == HudPanel.PASSPORT)
                    }
                    if (showDevTelemetry) {
                        DevTelemetryLeaf(
                            frameFlow = frameFlow,
                            stats3dFlow = stats3dFlow,
                            show3d = mode == ViewMode.MAP_3D,
                            lowPower3D = lowPower3D,
                        )
                    }
                }

                if (mode == ViewMode.MAP_3D) {
                    CameraViewModesPill(regionId = ops.activeRegionId, selected = preset, onSelect = onPreset)
                } else {
                    Legacy2DFallbackPill(onReturnTo3D = { onLegacy2DChange(false) })
                }
            }
        } else {
            Column(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 10.dp)
                    .semantics { isTraversalGroup = true },
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        AlongHudIconTile(
                            glyph = AlongGlyph.Menu,
                            contentDescription = stringResource(R.string.tool_menu),
                            isActive = activePanel == HudPanel.SETTINGS,
                            tileSize = 40.dp,
                            onClick = { onTogglePanel(HudPanel.SETTINGS) },
                        )
                        ClockSpeedStatusPillLeaf(
                            frameFlow = frameFlow,
                            speed = speed,
                            lowPower3D = lowPower3D && mode == ViewMode.MAP_3D,
                            onSpeed = onSpeed,
                            modifier = Modifier.testTag("status"),
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        FinanceStatusPillLeaf(
                            economyFlow = ops.economyFlow,
                            active = activePanel == HudPanel.FINANCE,
                            compact = maxWidth < 740.dp,
                            onClick = { onTogglePanel(HudPanel.FINANCE) },
                            insolvencyBannerFlow = ops.insolvencyBannerFlow,
                        )
                        if (mode == ViewMode.MAP_3D) SightsHudTile(ops.passport, active = activePanel == HudPanel.PASSPORT)
                    }
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (showDevTelemetry) {
                        DevTelemetryLeaf(
                            frameFlow = frameFlow,
                            stats3dFlow = stats3dFlow,
                            show3d = mode == ViewMode.MAP_3D,
                            lowPower3D = lowPower3D,
                        )
                    } else {
                        Spacer(Modifier.width(1.dp))
                    }
                    if (mode == ViewMode.MAP_3D) {
                        CameraViewModesPill(regionId = ops.activeRegionId, selected = preset, onSelect = onPreset)
                    } else {
                        Legacy2DFallbackPill(onReturnTo3D = { onLegacy2DChange(false) })
                    }
                }
            }
        }

        // Single-side floating card on trailing edge ONLY (never beside a tool rail)
        if (activePanel != HudPanel.NONE) {
            AlongFloatingCard(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(top = panelTopPadding, bottom = bottomReserve, end = 14.dp)
                    .width(sidePanelWidth)
                    .wrapContentHeight()
                    .heightIn(max = panelMaxHeight),
                contentPadding = PaddingValues(13.dp),
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState()),
                ) {
                    PanelBody(
                        activePanel = activePanel,
                        frameFlow = frameFlow,
                        ops = ops,
                        mode = mode,
                        preset = preset,
                        themePreference = themePreference,
                        lowPower3D = lowPower3D,
                        renderTier = renderTier,
                        showDevTelemetry = showDevTelemetry,
                        followedTrainId = followedTrainId,
                        showKeyboardHints = true,
                        onPreset = onPreset,
                        onFollowTrain = onFollowTrain,
                        onThemePreferenceChange = onThemePreferenceChange,
                        onLowPower3DChange = onLowPower3DChange,
                        onRenderTierChange = onRenderTierChange,
                        onShowDevTelemetryChange = onShowDevTelemetryChange,
                        onLegacy2DChange = onLegacy2DChange,
                        onTogglePanel = onTogglePanel,
                        onClose = onClosePanel,
                    )
                }
            }
        }

        // Bottom Perimeter: Compact floating bottom tool dock (+ start-aligned train mini-card when following)
        if (isFollowingTrain) {
            Row(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.Bottom,
            ) {
                TrainFollowMiniCardLeaf(
                    frameFlow = frameFlow,
                    followedTrainId = followedTrainId,
                    followedTrainFlow = ops.followedTrainFlow,
                    linesFlow = ops.linesFlow,
                    trainLinesFlow = ops.trainLinesFlow,
                    onSelectTrain = { nextId -> onFollowTrain(nextId) },
                    onStopFollow = onStopFollow,
                    railLevelView = ops.railLevelView,
                    onRailLevelViewChange = ops.onRailLevelViewChange,
                    modifier = Modifier.widthIn(min = 230.dp, max = 280.dp),
                )
                TabletBottomDock(
                    compactButtons = maxWidth < 840.dp,
                    activePanel = activePanel,
                    isFollowingTrain = true,
                    onTogglePanel = onTogglePanel,
                    onToggleFollow = onToggleFollow,
                    onHideHud = onHideHud,
                )
            }
        } else {
            Box(
                modifier = Modifier
                    .align(if (foldPosture.isBookMode) Alignment.BottomEnd else Alignment.BottomCenter)
                    .padding(horizontal = 14.dp, vertical = 12.dp),
            ) {
                TabletBottomDock(
                    compactButtons = maxWidth < 780.dp,
                    activePanel = activePanel,
                    isFollowingTrain = false,
                    onTogglePanel = onTogglePanel,
                    onToggleFollow = onToggleFollow,
                    onHideHud = onHideHud,
                )
            }
        }
    }
}

/**
 * Compact-height phone landscape layout (wider than tall, `< 480.dp` height,
 * e.g., phones and Z Flip 8 landscape): preserves vertical headroom via Decision 892
 * trailing vertical tool rail with side card strictly capped so map stays dominant.
 * What its top row shows is [resolveRailTopHud]'s (decision 2575).
 */
@Composable
private fun PhoneLandscapeRailHudLayout(
    maxWidth: Dp,
    sidePanelWidth: Dp,
    maxHeight: Dp,
    fontScale: Float,
    frameFlow: StateFlow<WorldFrame?>,
    stats3dFlow: StateFlow<Stats3D?>,
    ops: OperationalHudProps,
    speed: Speed,
    mode: ViewMode,
    preset: CameraPreset3D,
    activePanel: HudPanel,
    themePreference: ThemePreference,
    lowPower3D: Boolean,
    renderTier: RenderTier3D,
    showDevTelemetry: Boolean,
    isFollowingTrain: Boolean,
    followedTrainId: Long?,
    onSpeed: (Speed) -> Unit,
    onPreset: (CameraPreset3D) -> Unit,
    onTogglePanel: (HudPanel) -> Unit,
    onClosePanel: () -> Unit,
    onToggleFollow: () -> Unit,
    onFollowTrain: (Long?) -> Unit,
    onStopFollow: () -> Unit,
    onThemePreferenceChange: (ThemePreference) -> Unit,
    onLowPower3DChange: (Boolean) -> Unit,
    onRenderTierChange: (RenderTier3D) -> Unit,
    onShowDevTelemetryChange: (Boolean) -> Unit,
    onLegacy2DChange: (Boolean) -> Unit,
    onHideHud: () -> Unit,
    onSecondRowWidth: (Dp) -> Unit,
) {
    val top = resolveRailTopHud(maxWidth, fontScale, panelOpen = activePanel != HudPanel.NONE)
    val financeAndSights: @Composable () -> Unit = {
        FinanceStatusPillLeaf(
            economyFlow = ops.economyFlow,
            active = activePanel == HudPanel.FINANCE,
            compact = true,
            onClick = { onTogglePanel(HudPanel.FINANCE) },
            insolvencyBannerFlow = ops.insolvencyBannerFlow,
        )
        if (mode == ViewMode.MAP_3D) SightsHudTile(ops.passport, active = activePanel == HudPanel.PASSPORT)
    }
    Box(Modifier.fillMaxSize()) {
        // Top HUD Strip
        Row(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp)
                .semantics { isTraversalGroup = true },
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.Top,
        ) {
            Column(
                // Without the camera's places the first row reaches the other edge, the money at its end.
                modifier = if (top.showsCameraPlaces) Modifier else Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        modifier = if (top.showsCameraPlaces) Modifier else Modifier.weight(1f),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        AlongHudIconTile(
                            glyph = AlongGlyph.Menu,
                            contentDescription = stringResource(R.string.tool_menu),
                            isActive = activePanel == HudPanel.SETTINGS,
                            tileSize = 40.dp,
                            onClick = { onTogglePanel(HudPanel.SETTINGS) },
                        )
                        // It takes what is left, and its speeds scroll there (decision 2575).
                        val clock = Modifier.weight(1f, fill = false).testTag("status")
                        if (top.showsSpeeds) {
                            ClockSpeedStatusPillLeaf(
                                frameFlow = frameFlow,
                                speed = speed,
                                lowPower3D = lowPower3D && mode == ViewMode.MAP_3D,
                                onSpeed = onSpeed,
                                modifier = clock,
                            )
                        } else {
                            CompactClockPillLeaf(
                                frameFlow = frameFlow,
                                lowPower3D = lowPower3D && mode == ViewMode.MAP_3D,
                                modifier = clock,
                            )
                        }
                    }
                    if (top.financeOnFirstRow) financeAndSights()
                    if (!top.showsCameraPlaces && mode == ViewMode.MAP_2D) {
                        Legacy2DFallbackPill(onReturnTo3D = { onLegacy2DChange(false) }, compact = true)
                    }
                }
                if (!top.financeOnFirstRow || showDevTelemetry) {
                    val density = LocalDensity.current
                    DisposableEffect(Unit) { onDispose { onSecondRowWidth(0.dp) } }
                    Row(
                        modifier = Modifier.onSizeChanged { onSecondRowWidth(with(density) { it.width.toDp() }) },
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        if (!top.financeOnFirstRow) financeAndSights()
                        if (showDevTelemetry) {
                            DevTelemetryLeaf(
                                frameFlow = frameFlow,
                                stats3dFlow = stats3dFlow,
                                show3d = mode == ViewMode.MAP_3D,
                                lowPower3D = lowPower3D,
                            )
                        }
                    }
                }
            }

            if (top.showsCameraPlaces) {
                if (mode == ViewMode.MAP_3D) {
                    CameraViewModesPill(
                        regionId = ops.activeRegionId,
                        selected = preset,
                        onSelect = onPreset,
                    )
                } else {
                    Legacy2DFallbackPill(onReturnTo3D = { onLegacy2DChange(false) })
                }
            }
        }

        // Decision 892: Primary vertical tool rail on TRAILING edge, with expanding panel
        // opening directly beside it on the SAME trailing side (leaving center/start open).
        Row(
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .padding(end = 12.dp, top = 56.dp, bottom = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (activePanel != HudPanel.NONE) {
                AlongFloatingCard(
                    modifier = Modifier
                        .width(sidePanelWidth)
                        .wrapContentHeight()
                        .heightIn(max = computePhoneLandscapePanelMaxHeight(maxHeight)),
                    contentPadding = PaddingValues(12.dp),
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState()),
                    ) {
                        PanelBody(
                            activePanel = activePanel,
                            frameFlow = frameFlow,
                            ops = ops,
                            mode = mode,
                            preset = preset,
                            themePreference = themePreference,
                            lowPower3D = lowPower3D,
                            renderTier = renderTier,
                            showDevTelemetry = showDevTelemetry,
                            followedTrainId = followedTrainId,
                            showKeyboardHints = false,
                            onPreset = onPreset,
                            onFollowTrain = onFollowTrain,
                            onThemePreferenceChange = onThemePreferenceChange,
                            onLowPower3DChange = onLowPower3DChange,
                            onRenderTierChange = onRenderTierChange,
                            onShowDevTelemetryChange = onShowDevTelemetryChange,
                            onLegacy2DChange = onLegacy2DChange,
                            onTogglePanel = onTogglePanel,
                            onClose = onClosePanel,
                        )
                    }
                }
            }

            TrailingToolRail(
                // The Row above has 56 dp top and 10 dp bottom padding.
                availableHeight = maxHeight - 66.dp,
                activePanel = activePanel,
                isFollowingTrain = isFollowingTrain,
                onTogglePanel = onTogglePanel,
                onToggleFollow = onToggleFollow,
                onHideHud = onHideHud,
            )
        }

        // Bottom-Start: Selected-train mini-card ONLY when following/selecting a train,
        // and where an open panel leaves it room (decision 2575).
        if (isFollowingTrain && railShowsFollowCard(maxWidth, fontScale, activePanel != HudPanel.NONE)) {
            TrainFollowMiniCardLeaf(
                frameFlow = frameFlow,
                followedTrainId = followedTrainId,
                followedTrainFlow = ops.followedTrainFlow,
                linesFlow = ops.linesFlow,
                trainLinesFlow = ops.trainLinesFlow,
                onSelectTrain = { nextId -> onFollowTrain(nextId) },
                onStopFollow = onStopFollow,
                railLevelView = ops.railLevelView,
                onRailLevelViewChange = ops.onRailLevelViewChange,
                modifier = Modifier
                    .align(Alignment.BottomStart)
                    .padding(start = 12.dp, bottom = 12.dp)
                    .widthIn(min = 256.dp, max = FOLLOW_CARD_MAX_WIDTH_DP),
            )
        }
    }
}

/**
 * Narrow / Portrait / Split-Screen layout (`maxWidth < 680.dp`):
 * Auto-degrades any open side panel into a snug `wrapContentHeight()` bottom drawer
 * stacked cleanly above the bottom dock (avoiding broken narrow columns and
 * respecting tabletop horizontal hinges when active).
 */
@Composable
private fun NarrowBottomSheetHudLayout(
    maxWidth: Dp,
    maxHeight: Dp,
    fontScale: Float,
    foldPosture: FoldPostureInfo,
    frameFlow: StateFlow<WorldFrame?>,
    stats3dFlow: StateFlow<Stats3D?>,
    ops: OperationalHudProps,
    speed: Speed,
    mode: ViewMode,
    preset: CameraPreset3D,
    activePanel: HudPanel,
    themePreference: ThemePreference,
    lowPower3D: Boolean,
    renderTier: RenderTier3D,
    showDevTelemetry: Boolean,
    isFollowingTrain: Boolean,
    followedTrainId: Long?,
    onSpeed: (Speed) -> Unit,
    onPreset: (CameraPreset3D) -> Unit,
    onTogglePanel: (HudPanel) -> Unit,
    onClosePanel: () -> Unit,
    onFollowTrain: (Long?) -> Unit,
    onStopFollow: () -> Unit,
    onThemePreferenceChange: (ThemePreference) -> Unit,
    onLowPower3DChange: (Boolean) -> Unit,
    onRenderTierChange: (RenderTier3D) -> Unit,
    onShowDevTelemetryChange: (Boolean) -> Unit,
    onLegacy2DChange: (Boolean) -> Unit,
    onHideHud: () -> Unit,
) {
    val c = AlongTheme.colors
    val networkLayout = LocalNetworkOverviewLayout.current
    if (networkLayout.stage == NetworkOverviewStage.FULL) {
        // Decision 1842: the network overview made the whole screen covers the rest of the HUD.
        AlongFloatingCard(
            modifier = Modifier.fillMaxSize().padding(10.dp),
            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
        ) {
            Column(modifier = Modifier.fillMaxWidth().verticalScroll(rememberScrollState())) {
                ops.networkPanel(networkLayout)
            }
        }
        return
    }
    // Decision 1406: same rule as before on ordinary phones; taller for large text,
    // and never under the top HUD or the dock on short windows (it scrolls instead).
    val drawerMaxHeight = computeNarrowDrawerMaxHeight(maxWidth, maxHeight, fontScale, foldPosture)
    val topHud = resolveNarrowTopHudLayout(maxWidth, fontScale)

    Box(Modifier.fillMaxSize()) {
        // Compact Top HUD
        Column(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp)
                .semantics { isTraversalGroup = true },
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (topHud == NarrowTopHudLayout.SINGLE_ROW) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.weight(1f),
                    ) {
                        AlongHudIconTile(
                            glyph = AlongGlyph.Menu,
                            contentDescription = stringResource(R.string.tool_menu),
                            isActive = activePanel == HudPanel.SETTINGS,
                            tileSize = 38.dp,
                            onClick = { onTogglePanel(HudPanel.SETTINGS) },
                        )
                        ClockSpeedStatusPillLeaf(
                            frameFlow = frameFlow,
                            speed = speed,
                            lowPower3D = lowPower3D && mode == ViewMode.MAP_3D,
                            onSpeed = onSpeed,
                            modifier = Modifier.testTag("status"),
                        )
                    }
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        FinanceStatusPillLeaf(
                            economyFlow = ops.economyFlow,
                            active = activePanel == HudPanel.FINANCE,
                            compact = maxWidth < 600.dp,
                            onClick = { onTogglePanel(HudPanel.FINANCE) },
                            insolvencyBannerFlow = ops.insolvencyBannerFlow,
                        )
                        if (mode == ViewMode.MAP_3D) SightsHudTile(ops.passport, active = activePanel == HudPanel.PASSPORT)
                        if (mode == ViewMode.MAP_2D) {
                            Legacy2DFallbackPill(onReturnTo3D = { onLegacy2DChange(false) })
                        }
                        AlongHudIconTile(
                            glyph = AlongGlyph.Eye,
                            contentDescription = stringResource(R.string.tool_hide_hud),
                            circular = true,
                            tileSize = 36.dp,
                            onClick = onHideHud,
                        )
                    }
                }
            } else {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.weight(1f),
                    ) {
                        AlongHudIconTile(
                            glyph = AlongGlyph.Menu,
                            contentDescription = stringResource(R.string.tool_menu),
                            isActive = activePanel == HudPanel.SETTINGS,
                            tileSize = 38.dp,
                            onClick = { onTogglePanel(HudPanel.SETTINGS) },
                        )
                        CompactClockPillLeaf(
                            frameFlow = frameFlow,
                            lowPower3D = lowPower3D && mode == ViewMode.MAP_3D,
                            modifier = Modifier.testTag("status"),
                        )
                    }
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        if (topHud == NarrowTopHudLayout.TWO_ROW) {
                            FinanceStatusPillLeaf(
                                economyFlow = ops.economyFlow,
                                active = activePanel == HudPanel.FINANCE,
                                compact = true,
                                onClick = { onTogglePanel(HudPanel.FINANCE) },
                            )
                        }
                        AlongHudIconTile(
                            glyph = AlongGlyph.Eye,
                            contentDescription = stringResource(R.string.tool_hide_hud),
                            circular = true,
                            tileSize = 36.dp,
                            onClick = onHideHud,
                        )
                    }
                }

                if (topHud == NarrowTopHudLayout.TWO_ROW) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        AlongHudPill(contentPadding = PaddingValues(horizontal = 6.dp)) {
                            SpeedChipsRow(speed = speed, onSpeed = onSpeed)
                        }
                        if (mode == ViewMode.MAP_2D) {
                            Legacy2DFallbackPill(onReturnTo3D = { onLegacy2DChange(false) })
                        } else {
                            SightsHudTile(ops.passport, active = activePanel == HudPanel.PASSPORT)
                        }
                    }
                } else {
                    // Decision 1406 (STACKED: < 360 dp split windows or fontScale >= 1.3):
                    // the finance pill leaves the first row and everything below wraps.
                    NarrowStackedHudSecondRow(
                        speed = speed,
                        mode = mode,
                        ops = ops,
                        activePanel = activePanel,
                        onSpeed = onSpeed,
                        onTogglePanel = onTogglePanel,
                        onLegacy2DChange = onLegacy2DChange,
                    )
                }
            }

            if (showDevTelemetry) {
                DevTelemetryLeaf(
                    frameFlow = frameFlow,
                    stats3dFlow = stats3dFlow,
                    show3d = mode == ViewMode.MAP_3D,
                    lowPower3D = lowPower3D,
                )
            }
        }

        // Bottom One-Handed / Narrow Split Stack: Snug Bottom Drawer OR Follow Mini-Card + Bottom Dock
        Column(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (activePanel != HudPanel.NONE) {
                AlongFloatingCard(
                    modifier = Modifier
                        .fillMaxWidth()
                        .wrapContentHeight()
                        .heightIn(max = drawerMaxHeight),
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState()),
                    ) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.CenterHorizontally)
                                .padding(bottom = 8.dp)
                                .width(36.dp)
                                .height(4.dp)
                                .background(c.borderStrong, RoundedCornerShape(2.dp)),
                        )
                        PanelBody(
                            activePanel = activePanel,
                            frameFlow = frameFlow,
                            ops = ops,
                            mode = mode,
                            preset = preset,
                            themePreference = themePreference,
                            lowPower3D = lowPower3D,
                            renderTier = renderTier,
                            showDevTelemetry = showDevTelemetry,
                            followedTrainId = followedTrainId,
                            showKeyboardHints = false,
                            onPreset = onPreset,
                            onFollowTrain = onFollowTrain,
                            onThemePreferenceChange = onThemePreferenceChange,
                            onLowPower3DChange = onLowPower3DChange,
                            onRenderTierChange = onRenderTierChange,
                            onShowDevTelemetryChange = onShowDevTelemetryChange,
                            onLegacy2DChange = onLegacy2DChange,
                            onTogglePanel = onTogglePanel,
                            onClose = onClosePanel,
                        )
                    }
                }
            } else if (isFollowingTrain) {
                TrainFollowMiniCardLeaf(
                    frameFlow = frameFlow,
                    followedTrainId = followedTrainId,
                    followedTrainFlow = ops.followedTrainFlow,
                    linesFlow = ops.linesFlow,
                    trainLinesFlow = ops.trainLinesFlow,
                    onSelectTrain = { nextId -> onFollowTrain(nextId) },
                    onStopFollow = onStopFollow,
                    railLevelView = ops.railLevelView,
                    onRailLevelViewChange = ops.onRailLevelViewChange,
                    modifier = Modifier.fillMaxWidth(),
                )
            }

            PortraitBottomDock(
                activePanel = activePanel,
                showLabels = portraitDockShowsLabels(maxWidth, fontScale),
                onTogglePanel = onTogglePanel,
            )
        }
    }
}

/**
 * Decision 1406: second top-HUD row of [NarrowTopHudLayout.STACKED]: the speed
 * chips, the finance pill and (in 2D) the return-to-3D pill wrap onto further
 * lines instead of overflowing a 320 dp window or large text.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun NarrowStackedHudSecondRow(
    speed: Speed,
    mode: ViewMode,
    ops: OperationalHudProps,
    activePanel: HudPanel,
    onSpeed: (Speed) -> Unit,
    onTogglePanel: (HudPanel) -> Unit,
    onLegacy2DChange: (Boolean) -> Unit,
) {
    FlowRow(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        AlongHudPill(contentPadding = PaddingValues(horizontal = 6.dp)) {
            SpeedChipsRow(speed = speed, onSpeed = onSpeed)
        }
        FinanceStatusPillLeaf(
            economyFlow = ops.economyFlow,
            active = activePanel == HudPanel.FINANCE,
            compact = true,
            onClick = { onTogglePanel(HudPanel.FINANCE) },
        )
        if (mode == ViewMode.MAP_3D) SightsHudTile(ops.passport, active = activePanel == HudPanel.PASSPORT)
        if (mode == ViewMode.MAP_2D) {
            Legacy2DFallbackPill(onReturnTo3D = { onLegacy2DChange(false) })
        }
    }
}

private const val TRAILING_TOOL_RAIL_ITEMS = 6

/**
 * Decision 1406: six 48 dp targets with 4 dp gaps need 308 dp; short landscape
 * windows (< 420 dp tall) drop the gaps, and if even that does not fit the rail
 * scrolls rather than clipping its last buttons.
 */
@Composable
private fun TrailingToolRail(
    availableHeight: Dp,
    activePanel: HudPanel,
    isFollowingTrain: Boolean,
    onTogglePanel: (HudPanel) -> Unit,
    onToggleFollow: () -> Unit,
    onHideHud: () -> Unit,
) {
    val spacing = computeToolRailItemSpacing(availableHeight, TRAILING_TOOL_RAIL_ITEMS)
    val scrolls = toolRailNeedsScroll(availableHeight, TRAILING_TOOL_RAIL_ITEMS)
    Column(
        modifier = (if (scrolls) Modifier.verticalScroll(rememberScrollState()) else Modifier)
            .semantics { isTraversalGroup = true },
        verticalArrangement = Arrangement.spacedBy(spacing),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        AlongHudIconTile(
            glyph = AlongGlyph.Build,
            contentDescription = stringResource(R.string.tool_build),
            circular = true,
            isActive = activePanel == HudPanel.BUILD,
            tileSize = 36.dp,
            onClick = { onTogglePanel(HudPanel.BUILD) },
        )
        AlongHudIconTile(
            glyph = AlongGlyph.Lines,
            contentDescription = stringResource(R.string.tool_lines),
            circular = true,
            isActive = activePanel == HudPanel.LINES,
            tileSize = 36.dp,
            onClick = { onTogglePanel(HudPanel.LINES) },
        )
        AlongHudIconTile(
            glyph = AlongGlyph.Station,
            contentDescription = stringResource(R.string.tool_stations),
            circular = true,
            isActive = activePanel == HudPanel.STATIONS,
            tileSize = 36.dp,
            onClick = { onTogglePanel(HudPanel.STATIONS) },
        )
        AlongHudIconTile(
            glyph = AlongGlyph.Train,
            contentDescription = stringResource(R.string.tool_trains),
            circular = true,
            isActive = activePanel == HudPanel.TRAINS,
            tileSize = 36.dp,
            onClick = { onTogglePanel(HudPanel.TRAINS) },
        )
        AlongHudIconTile(
            glyph = AlongGlyph.Target,
            contentDescription = stringResource(R.string.tool_follow),
            circular = true,
            isActive = isFollowingTrain,
            tileSize = 36.dp,
            onClick = onToggleFollow,
        )
        AlongHudIconTile(
            glyph = AlongGlyph.Eye,
            contentDescription = stringResource(R.string.tool_hide_hud),
            circular = true,
            tileSize = 36.dp,
            onClick = onHideHud,
        )
    }
}

/**
 * Compact floating bottom tool dock for tablets, unfolded foldables, and wide DeX
 * windows (`ipad-layout-1120`): sits cleanly along the bottom edge so side panels
 * never stack alongside a vertical tool rail and never narrow the 3D viewport.
 */
@Composable
private fun TabletBottomDock(
    compactButtons: Boolean = false,
    activePanel: HudPanel,
    isFollowingTrain: Boolean,
    onTogglePanel: (HudPanel) -> Unit,
    onToggleFollow: () -> Unit,
    onHideHud: () -> Unit,
) {
    val minBtnW = if (compactButtons) 42.dp else 50.dp
    AlongFloatingCard(
        modifier = Modifier
            .wrapContentWidth()
            .semantics { isTraversalGroup = true },
        contentPadding = PaddingValues(horizontal = 6.dp, vertical = 5.dp),
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(if (compactButtons) 3.dp else 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            DockButton(
                glyph = AlongGlyph.Lines,
                label = stringResource(R.string.tool_lines),
                active = activePanel == HudPanel.LINES,
                onClick = { onTogglePanel(HudPanel.LINES) },
                modifier = Modifier.widthIn(min = minBtnW),
            )
            DockButton(
                glyph = AlongGlyph.Station,
                label = stringResource(R.string.tool_stations),
                active = activePanel == HudPanel.STATIONS,
                onClick = { onTogglePanel(HudPanel.STATIONS) },
                modifier = Modifier.widthIn(min = minBtnW),
            )
            DockButton(
                glyph = AlongGlyph.Build,
                label = stringResource(R.string.tool_build),
                active = activePanel == HudPanel.BUILD,
                onClick = { onTogglePanel(HudPanel.BUILD) },
                modifier = Modifier.widthIn(min = minBtnW),
            )
            DockButton(
                glyph = AlongGlyph.Train,
                label = stringResource(R.string.tool_trains),
                active = activePanel == HudPanel.TRAINS,
                onClick = { onTogglePanel(HudPanel.TRAINS) },
                modifier = Modifier.widthIn(min = minBtnW),
            )
            DockButton(
                glyph = AlongGlyph.Camera3D,
                label = stringResource(R.string.tool_camera),
                active = activePanel == HudPanel.CAMERA,
                onClick = { onTogglePanel(HudPanel.CAMERA) },
                modifier = Modifier.widthIn(min = minBtnW),
            )
            DockButton(
                glyph = AlongGlyph.Target,
                label = stringResource(R.string.tool_follow),
                active = isFollowingTrain,
                onClick = onToggleFollow,
                modifier = Modifier.widthIn(min = minBtnW),
            )
            DockButton(
                glyph = AlongGlyph.Settings,
                label = stringResource(R.string.tool_settings),
                active = activePanel == HudPanel.SETTINGS,
                onClick = { onTogglePanel(HudPanel.SETTINGS) },
                modifier = Modifier.widthIn(min = minBtnW),
            )
            DockButton(
                glyph = AlongGlyph.Eye,
                label = stringResource(R.string.tool_hide_hud),
                active = false,
                onClick = onHideHud,
                modifier = Modifier.widthIn(min = minBtnW),
            )
        }
    }
}

@Composable
private fun PortraitBottomDock(
    activePanel: HudPanel,
    showLabels: Boolean,
    onTogglePanel: (HudPanel) -> Unit,
) {
    AlongFloatingCard(
        modifier = Modifier
            .fillMaxWidth()
            .semantics { isTraversalGroup = true },
        contentPadding = PaddingValues(horizontal = 6.dp, vertical = 6.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            DockButton(
                glyph = AlongGlyph.Lines,
                label = stringResource(R.string.tool_lines),
                active = activePanel == HudPanel.LINES,
                onClick = { onTogglePanel(HudPanel.LINES) },
                showLabel = showLabels,
                modifier = Modifier.weight(1f),
            )
            DockButton(
                glyph = AlongGlyph.Station,
                label = stringResource(R.string.tool_stations),
                active = activePanel == HudPanel.STATIONS,
                onClick = { onTogglePanel(HudPanel.STATIONS) },
                showLabel = showLabels,
                modifier = Modifier.weight(1f),
            )
            DockButton(
                glyph = AlongGlyph.Build,
                label = stringResource(R.string.tool_build),
                active = activePanel == HudPanel.BUILD,
                onClick = { onTogglePanel(HudPanel.BUILD) },
                showLabel = showLabels,
                modifier = Modifier.weight(1f),
            )
            DockButton(
                glyph = AlongGlyph.Train,
                label = stringResource(R.string.tool_trains),
                active = activePanel == HudPanel.TRAINS,
                onClick = { onTogglePanel(HudPanel.TRAINS) },
                showLabel = showLabels,
                modifier = Modifier.weight(1f),
            )
            DockButton(
                glyph = AlongGlyph.Camera3D,
                label = stringResource(R.string.tool_camera),
                active = activePanel == HudPanel.CAMERA,
                onClick = { onTogglePanel(HudPanel.CAMERA) },
                showLabel = showLabels,
                modifier = Modifier.weight(1f),
            )
        }
    }
}

@Composable
private fun DockButton(
    glyph: AlongGlyph,
    label: String,
    active: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    showLabel: Boolean = true,
) {
    val c = AlongTheme.colors
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val shape = RoundedCornerShape(AlongTheme.dimens.cornerControl)
    val bg = when {
        active -> c.accentTeal.copy(alpha = 0.18f)
        hovered -> c.accentTeal.copy(alpha = 0.10f).compositeOver(c.surfaceInset)
        else -> c.surfaceInset
    }
    val border = when {
        active -> c.accentTeal
        hovered -> c.accentTeal.copy(alpha = 0.70f)
        else -> c.divider
    }
    Box(
        modifier = modifier
            // Decision 1406: was 44 dp. Icon-only buttons keep their name for TalkBack.
            .defaultMinSize(minWidth = MIN_TOUCH_TARGET_DP, minHeight = MIN_TOUCH_TARGET_DP)
            .semantics {
                if (!showLabel) contentDescription = label
                selected = active
            }
            .clip(shape)
            .background(bg, shape)
            .border(if (active || hovered) 1.5.dp else 1.dp, border, shape)
            .alongPointerHover(interactionSource)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                role = Role.Button,
                onClick = onClick,
            )
            .padding(horizontal = 6.dp, vertical = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            AlongGlyphIcon(
                glyph = glyph,
                tint = if (active || hovered) c.accentTealOnTint else c.textPrimary,
                size = 17.dp,
            )
            if (showLabel) {
                Text(
                    text = label,
                    color = if (active || hovered) c.accentTealOnTint else c.textSecondary,
                    style = AlongTheme.typography.microLabel.copy(
                        fontWeight = if (active) FontWeight.Bold else FontWeight.SemiBold,
                    ),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** Leaf composable isolating 10 Hz `WorldFrame` clock & train-count updates (landscape). */
@Composable
private fun ClockSpeedStatusPillLeaf(
    frameFlow: StateFlow<WorldFrame?>,
    speed: Speed,
    lowPower3D: Boolean,
    onSpeed: (Speed) -> Unit,
    modifier: Modifier = Modifier,
) {
    val frame by frameFlow.collectAsStateWithLifecycle()
    val c = AlongTheme.colors
    AlongHudPill(
        modifier = modifier,
        // Decision 2564: the speed chips' 48 dp targets are its height, clear of what stands under the top HUD.
        contentPadding = PaddingValues(start = 16.dp, end = 6.dp),
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                val clockText = formatClock(frame)
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = clockText,
                        color = c.textPrimary,
                        style = AlongTheme.typography.hudClock,
                        maxLines = 1,
                    )
                    if (lowPower3D) {
                        Box(
                            modifier = Modifier
                                .background(c.statusGreenBg, RoundedCornerShape(6.dp))
                                .border(1.dp, c.statusGreen.copy(alpha = 0.5f), RoundedCornerShape(6.dp))
                                .padding(horizontal = 5.dp, vertical = 1.dp),
                        ) {
                            Text(
                                text = stringResource(R.string.low_power_badge),
                                color = c.statusGreen,
                                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
                                maxLines = 1,
                            )
                        }
                    }
                }
                Text(
                    text = formatTrainsCompact(frame),
                    color = c.accentTeal,
                    style = AlongTheme.typography.microLabel,
                    maxLines = 1,
                )
            }
            Box(Modifier.size(1.dp, 24.dp).background(c.divider))
            SpeedChipsRow(speed = speed, onSpeed = onSpeed)
        }
    }
}

/** Leaf composable isolating 10 Hz `WorldFrame` clock & train-count updates (portrait). */
@Composable
private fun CompactClockPillLeaf(
    frameFlow: StateFlow<WorldFrame?>,
    lowPower3D: Boolean,
    modifier: Modifier = Modifier,
) {
    val frame by frameFlow.collectAsStateWithLifecycle()
    val c = AlongTheme.colors
    AlongHudPill(
        modifier = modifier,
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = formatClock(frame),
                    color = c.textPrimary,
                    style = AlongTheme.typography.hudClock,
                    maxLines = 1,
                )
                if (lowPower3D) {
                    Text(
                        text = stringResource(R.string.low_power_badge),
                        color = c.statusGreen,
                        style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
                        maxLines = 1,
                    )
                }
            }
            Text(
                text = formatTrainsCompact(frame),
                color = c.accentTeal,
                style = AlongTheme.typography.microLabel,
                maxLines = 1,
            )
        }
    }
}

@Composable
private fun SpeedChipsRow(
    speed: Speed,
    onSpeed: (Speed) -> Unit,
) {
    val c = AlongTheme.colors
    Row(
        modifier = Modifier
            .horizontalScroll(rememberScrollState())
            .selectableGroup(),
        // The 48 dp targets already space the chips apart.
        horizontalArrangement = Arrangement.spacedBy(0.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        for (choice in Speed.entries) {
            val active = speed == choice
            val interactionSource = remember { MutableInteractionSource() }
            val hovered by interactionSource.collectIsHoveredAsState()
            val shape = CircleShape
            val bg = when {
                active -> c.accentTeal
                hovered -> c.accentTeal.copy(alpha = 0.14f).compositeOver(c.surfaceInset)
                else -> c.surfaceInset
            }
            val border = when {
                active -> c.accentTeal
                hovered -> c.accentTeal.copy(alpha = 0.7f)
                else -> c.divider
            }
            // Decision 1406: each speed chip is drawn inside a 48 dp touch target.
            AlongTouchTargetBox(
                onClick = { onSpeed(choice) },
                role = Role.RadioButton,
                interactionSource = interactionSource,
                modifier = Modifier.semantics { selected = active },
            ) {
                Box(
                    modifier = Modifier
                        .clip(shape)
                        .background(bg, shape)
                        .border(1.dp, border, shape)
                        .padding(horizontal = 9.dp, vertical = 5.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = if (choice == Speed.PAUSED) stringResource(R.string.pause) else "${choice.tenthsPerTick}×",
                        color = when {
                            active -> c.onAccentTeal
                            hovered -> c.accentTealOnTint
                            else -> c.textSecondary
                        },
                        style = AlongTheme.typography.chipLabel,
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

/** Top-end 3D Camera View Modes pill replacing the legacy prominent 2D/3D switch. */
@Composable
private fun CameraViewModesPill(
    regionId: String?,
    selected: CameraPreset3D,
    onSelect: (CameraPreset3D) -> Unit,
) {
    val c = AlongTheme.colors
    // Decision 1838: named after places on the live world's own map.
    val presets = remember(regionId) { CameraPresets3D.labels(regionId) }
    AlongHudPill(contentPadding = PaddingValues(start = 14.dp, end = 6.dp)) {
        Row(
            modifier = Modifier
                .horizontalScroll(rememberScrollState())
                .selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            AlongGlyphIcon(glyph = AlongGlyph.Camera3D, tint = c.accentTeal, size = 14.dp)
            Spacer(Modifier.width(2.dp))
            for ((presetOption, title) in presets) {
                val label = stringResource(title)
                val active = selected == presetOption
                val interactionSource = remember { MutableInteractionSource() }
                val hovered by interactionSource.collectIsHoveredAsState()
                val shape = CircleShape
                val bg = when {
                    active -> c.accentTeal.copy(alpha = 0.20f)
                    hovered -> c.accentTeal.copy(alpha = 0.10f)
                    else -> Color.Transparent
                }
                val border = when {
                    active -> c.accentTeal
                    hovered -> c.accentTeal.copy(alpha = 0.65f)
                    else -> Color.Transparent
                }
                // Decision 1406: each preset chip is drawn inside a 48 dp touch target.
                AlongTouchTargetBox(
                    onClick = { onSelect(presetOption) },
                    role = Role.RadioButton,
                    interactionSource = interactionSource,
                    modifier = Modifier.semantics { this.selected = active },
                ) {
                    Box(
                        modifier = Modifier
                            .clip(shape)
                            .background(bg, shape)
                            .border(1.dp, border, shape)
                            .padding(horizontal = 9.dp, vertical = 5.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = label,
                            color = if (active || hovered) c.accentTealOnTint else c.textSecondary,
                            style = AlongTheme.typography.chipLabel.copy(
                                fontWeight = if (active) FontWeight.Bold else FontWeight.SemiBold,
                            ),
                            maxLines = 1,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun Legacy2DFallbackPill(onReturnTo3D: () -> Unit, compact: Boolean = false) {
    val c = AlongTheme.colors
    val interactionSource = remember { MutableInteractionSource() }
    AlongHudPill(contentPadding = PaddingValues(start = if (compact) 8.dp else 16.dp, end = 8.dp)) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            // Decision 2575: [compact], in a narrow window held sideways, is the button alone.
            if (!compact) Text(
                text = stringResource(R.string.legacy_2d_banner),
                color = c.textSecondary,
                style = AlongTheme.typography.chipLabel,
                maxLines = 1,
            )
            // Decision 1406: compact button drawn inside a 48 dp touch target.
            AlongTouchTargetBox(onClick = onReturnTo3D, interactionSource = interactionSource) {
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(c.accentTeal, CircleShape)
                        .padding(horizontal = 10.dp, vertical = 5.dp),
                ) {
                    Text(
                        text = stringResource(R.string.action_back_to_3d),
                        color = c.onAccentTeal,
                        style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

/** Leaf composable isolating developer FPS & JNI telemetry (hidden by default). */
@Composable
private fun DevTelemetryLeaf(
    frameFlow: StateFlow<WorldFrame?>,
    stats3dFlow: StateFlow<Stats3D?>,
    show3d: Boolean,
    lowPower3D: Boolean,
) {
    val frame by frameFlow.collectAsStateWithLifecycle()
    val stats3d by stats3dFlow.collectAsStateWithLifecycle()
    val c = AlongTheme.colors
    AlongHudPill(
        shape = RoundedCornerShape(AlongTheme.dimens.cornerControl),
        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 5.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            if (show3d && stats3d != null) {
                val s = stats3d!!
                val effectiveEco = lowPower3D || s.effectiveTier == RenderTier3D.LOW_POWER
                val suffix = if (effectiveEco) " · ${stringResource(R.string.low_power_badge)}" else ""
                Text(
                    text = stringResource(R.string.stats_3d, s.backend, s.fps, s.frameMs, s.triangles / 1000) + suffix,
                    color = c.accentTeal,
                    style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.SemiBold),
                    maxLines = 1,
                )
                if (s.pssMb >= 0 || s.nativeHeapMb >= 0 || s.availMb >= 0 || s.lowMemory ||
                    s.thermalStatus > RuntimeMemoryThermalGuard.THERMAL_STATUS_NONE || s.trimCount > 0 ||
                    s.effectiveTier != RenderTier3D.AUTO
                ) {
                    Text(
                        text = RuntimeMemoryThermalGuard.formatDevMemoryThermalLine(
                            pssMb = s.pssMb,
                            nativeHeapMb = s.nativeHeapMb,
                            availMb = s.availMb,
                            lowMemory = s.lowMemory,
                            thermalStatus = s.thermalStatus,
                            trimCount = s.trimCount,
                            effectiveTier = s.effectiveTier,
                        ),
                        color = if (s.lowMemory || s.thermalStatus >= RuntimeMemoryThermalGuard.THERMAL_STATUS_SEVERE) {
                            c.statusOrange
                        } else {
                            c.textSecondary
                        },
                        style = AlongTheme.typography.microLabel,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            frame?.let { f ->
                Text(
                    text = stringResource(R.string.bridge_time, f.advanceNanos / 1000, f.readNanos / 1000),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = 1,
                )
            }
        }
    }
}

/**
 * Leaf composable for the floating Selected-Train Mini-Card.
 * Mounted ONLY when a train is selected/followed (zero empty card when unselected).
 *
 * Decision 1419: it shows the train of [followedTrainId] as GameCore answers
 * for that number ([followedTrainFlow]), or its row of the frame; a train
 * that left the track shows as not running, never as another train.
 *
 * Decision 1421: its badge is the line GameCore names for that train
 * ([TrainLineBadgeResolver]), the line's own code and colour; a train on no
 * line, or one whose line is not known, shows its own number.
 */
@Composable
private fun TrainFollowMiniCardLeaf(
    frameFlow: StateFlow<WorldFrame?>,
    followedTrainId: Long?,
    followedTrainFlow: StateFlow<TrainFollowState?>,
    linesFlow: StateFlow<List<LineSummary>>,
    trainLinesFlow: StateFlow<Map<Long, Int>>,
    onSelectTrain: (Long) -> Unit,
    onStopFollow: () -> Unit,
    railLevelView: Boolean,
    onRailLevelViewChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val frame by frameFlow.collectAsStateWithLifecycle()
    val followed by followedTrainFlow.collectAsStateWithLifecycle()
    val lines by linesFlow.collectAsStateWithLifecycle()
    val trainLines by trainLinesFlow.collectAsStateWithLifecycle()
    val c = AlongTheme.colors
    val trainCount = frame?.train3dCount ?: 0
    val liveFrame = frame
    val followState = followed?.takeIf { it.trainId == followedTrainId }
    val frameIndex = if (liveFrame != null && followedTrainId != null) {
        trainIndexOf(liveFrame.trains3d, trainCount, followedTrainId)
    } else {
        -1
    }
    val trainInfo = when {
        followState != null -> Train3DSnapshot(
            id = followState.trainId,
            elevationMeters = followState.sceneY.roundToInt(),
            state = followState.state,
            cars = followState.cars.coerceAtLeast(1),
        )
        liveFrame != null && frameIndex >= 0 -> readTrain3DInfo(liveFrame, frameIndex)
        else -> null
    }
    val nextId = liveFrame?.let { nextTrainId(it.trains3d, trainCount, followedTrainId) }
    val driveEntry = LocalManualDriveEntry.current
    val driveLanguage = rememberPassportLanguage()
    val driveOnItsOwnRow = isLargeFontScale(LocalDensity.current.fontScale)
    val driveButton: (@Composable (Modifier) -> Unit)? = driveEntry?.takeIf { it.canDrive(followState) }?.let { entry ->
        { modifier -> ManualDriveStartButton(driveLanguage, entry.start, modifier) }
    }

    AlongFloatingCard(
        modifier = modifier,
        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            TourTrainGreetingText(followedTrainId)
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.weight(1f),
                ) {
                    val badgeId = trainInfo?.id ?: followedTrainId
                    if (badgeId != null) {
                        AlongTrainBadge(
                            badge = TrainLineBadgeResolver.resolve(
                                trainId = badgeId,
                                lineIndex = TrainLineBadgeResolver.lineIndexOf(badgeId, followState, trainLines),
                                lines = lines,
                            ),
                        )
                    }
                    Column {
                        Text(
                            text = when {
                                trainInfo != null -> stringResource(R.string.train_item_label, trainInfo.id)
                                followedTrainId != null -> stringResource(R.string.train_item_label, followedTrainId)
                                else -> stringResource(R.string.follow_card_header)
                            },
                            color = c.textPrimary,
                            style = AlongTheme.typography.cardTitle,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (trainInfo != null) {
                            Text(
                                text = pluralStringResource(R.plurals.train_cars_elevation, trainInfo.cars, trainInfo.cars, trainInfo.elevationMeters),
                                color = c.textTertiary,
                                style = AlongTheme.typography.microLabel,
                                maxLines = 1,
                            )
                        } else if (followedTrainId != null && liveFrame != null) {
                            Text(
                                text = stringResource(R.string.train_follow_unavailable),
                                color = c.textTertiary,
                                style = AlongTheme.typography.microLabel,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
                if (trainInfo != null) {
                    TrainStateBadge(state = trainInfo.state)
                }
            }

            if (driveOnItsOwnRow) driveButton?.invoke(Modifier)

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                RailLevelToggle(on = railLevelView, onChange = onRailLevelViewChange, modifier = Modifier.weight(1f, fill = false))
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (!driveOnItsOwnRow) driveButton?.invoke(Modifier)
                    if (nextId != null && nextId != followedTrainId) {
                        val nextInteraction = remember { MutableInteractionSource() }
                        val nextHovered by nextInteraction.collectIsHoveredAsState()
                        // Decision 1406: compact pill inside a 48 dp touch target.
                        AlongTouchTargetBox(
                            onClick = { onSelectTrain(nextId) },
                            interactionSource = nextInteraction,
                        ) {
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(
                                        if (nextHovered) c.accentTeal.copy(alpha = 0.12f).compositeOver(c.surfaceInset) else c.surfaceInset,
                                        RoundedCornerShape(8.dp),
                                    )
                                    .border(1.dp, if (nextHovered) c.accentTeal else c.borderStrong, RoundedCornerShape(8.dp))
                                    .padding(horizontal = 9.dp, vertical = 5.dp),
                            ) {
                                Text(
                                    text = stringResource(R.string.train_next_action),
                                    color = if (nextHovered) c.accentTealOnTint else c.textPrimary,
                                    style = AlongTheme.typography.chipLabel,
                                    maxLines = 1,
                                )
                            }
                        }
                    }
                    val closeInteraction = remember { MutableInteractionSource() }
                    val closeHovered by closeInteraction.collectIsHoveredAsState()
                    val stopFollowLabel = stringResource(R.string.a11y_stop_follow)
                    // Decision 1406: was a 28 dp tap circle; 28 dp face in a 48 dp target.
                    AlongTouchTargetBox(
                        onClick = onStopFollow,
                        interactionSource = closeInteraction,
                        modifier = Modifier.semantics { contentDescription = stopFollowLabel },
                    ) {
                        Box(
                            modifier = Modifier
                                .size(28.dp)
                                .clip(CircleShape)
                                .background(
                                    if (closeHovered) c.accentTeal.copy(alpha = 0.14f).compositeOver(c.surfaceInset) else c.surfaceInset,
                                    CircleShape,
                                )
                                .border(1.dp, if (closeHovered) c.accentTeal else c.divider, CircleShape),
                            contentAlignment = Alignment.Center,
                        ) {
                            AlongGlyphIcon(glyph = AlongGlyph.Close, tint = if (closeHovered) c.accentTealOnTint else c.textSecondary, size = 12.dp)
                        }
                    }
                }
            }
        }
    }
}

/**
 * Decision 1970: the followed train from behind, or its way from low over the
 * rails. Where the card said once more that it follows; its height is the same.
 */
@Composable
private fun RailLevelToggle(on: Boolean, onChange: (Boolean) -> Unit, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val label = stringResource(R.string.follow_rail_level_a11y)
    val state = stringResource(if (on) R.string.toggle_on else R.string.toggle_off)
    AlongTouchTargetBox(
        onClick = { onChange(!on) },
        interactionSource = interaction,
        modifier = modifier.semantics(mergeDescendants = true) {
            contentDescription = label
            selected = on
            stateDescription = state
        },
    ) {
        Text(
            text = stringResource(R.string.follow_rail_level),
            color = if (on) c.onAccentTeal else c.textPrimary,
            style = AlongTheme.typography.chipLabel,
            maxLines = 2,
            modifier = Modifier
                .clip(shape)
                .background(if (on) c.accentTeal else c.surfaceInset, shape)
                .border(1.dp, if (on || hovered) c.accentTeal else c.borderStrong, shape)
                .padding(horizontal = 9.dp, vertical = 5.dp)
                .clearAndSetSemantics {},
        )
    }
}

@Composable
private fun PanelBody(
    activePanel: HudPanel,
    frameFlow: StateFlow<WorldFrame?>,
    ops: OperationalHudProps,
    mode: ViewMode,
    preset: CameraPreset3D,
    themePreference: ThemePreference,
    lowPower3D: Boolean,
    renderTier: RenderTier3D,
    showDevTelemetry: Boolean,
    followedTrainId: Long?,
    showKeyboardHints: Boolean,
    onPreset: (CameraPreset3D) -> Unit,
    onFollowTrain: (Long?) -> Unit,
    onThemePreferenceChange: (ThemePreference) -> Unit,
    onLowPower3DChange: (Boolean) -> Unit,
    onRenderTierChange: (RenderTier3D) -> Unit,
    onShowDevTelemetryChange: (Boolean) -> Unit,
    onLegacy2DChange: (Boolean) -> Unit,
    onTogglePanel: (HudPanel) -> Unit,
    onClose: () -> Unit,
) {
    when (activePanel) {
        HudPanel.CAMERA -> CameraPanelContent(
            regionId = ops.activeRegionId,
            selected = preset,
            lowPower3D = lowPower3D,
            showKeyboardHints = showKeyboardHints,
            onPreset = onPreset,
            onLowPower3DChange = onLowPower3DChange,
            onClose = onClose,
            clayOverview = ops.clayOverview,
            onClayOverviewChange = ops.onClayOverviewChange,
        )
        HudPanel.LINES -> LinesPanelLeaf(
            linesFlow = ops.linesFlow,
            lineDetailFlow = ops.lineDetailFlow,
            stations = ops.stations,
            selectedLineIndex = ops.selectedLineIndex,
            onSelectLine = ops.onSelectLine,
            onOpenStation = ops.onOpenStationFromLine,
            onClose = onClose,
            lineDispatchFlow = ops.lineDispatchFlow,
            feedbackFlow = ops.actionFeedbackFlow,
            onSetLineOperating = ops.onSetLineOperating,
            onAddTrain = ops.onAddTrainToLine,
            onRemoveTrain = ops.onRemoveTrainFromLine,
            onSetLineHeadway = ops.onSetLineHeadway,
            onDismissFeedback = ops.onDismissFeedback,
            liveryChoices = ops.trainLiveryChoices,
            onChooseTrainLivery = ops.onChooseTrainLivery,
            airRoutesOpen = ops.airRoutesOpen,
            onAirRoutesOpenChange = ops.onAirRoutesOpenChange,
            onShowLineOnOverview = ops.onShowLineOnOverview,
            frameFlow = frameFlow,
            trainLinesFlow = ops.trainLinesFlow,
            followedTrainFlow = ops.followedTrainFlow,
        )
        HudPanel.STATIONS -> StationPanelLeaf(
            stationDetailFlow = ops.stationDetailFlow,
            linesFlow = ops.linesFlow,
            stations = ops.stations,
            selectedStationIndex = ops.selectedStationIndex,
            onSelectStation = ops.onSelectStation,
            onOpenLine = ops.onOpenLineFromStation,
            onFocusStation3D = ops.onFocusStation3D,
            onClose = onClose,
            economyFlow = ops.economyFlow,
            feedbackFlow = ops.actionFeedbackFlow,
            onStationCommerce = ops.onStationCommerce,
            onExpandStation = ops.onExpandStation,
            onDismissFeedback = ops.onDismissFeedback,
        )
        HudPanel.BUILD -> BuildPanelLeaf(
            economyFlow = ops.economyFlow,
            buyableLinesFlow = ops.buyableLinesFlow,
            linesFlow = ops.linesFlow,
            feedbackFlow = ops.actionFeedbackFlow,
            onBuyLine = ops.onBuyCatalogLine,
            onOpenOwnedLine = ops.onOpenLineFromStation,
            onDismissFeedback = ops.onDismissFeedback,
            onClose = onClose,
        )
        HudPanel.TRAINS -> TrainListPanelLeaf(
            frameFlow = frameFlow,
            linesFlow = ops.linesFlow,
            trainLinesFlow = ops.trainLinesFlow,
            trainServicesFlow = ops.trainServicesFlow,
            economyFlow = ops.economyFlow,
            stations = ops.stations,
            followedTrainFlow = ops.followedTrainFlow,
            followedTrainId = if (mode == ViewMode.MAP_3D && preset == CameraPreset3D.LIVE_TRAIN) followedTrainId else null,
            onFollowTrain = onFollowTrain,
            onClose = onClose,
        )
        HudPanel.FINANCE -> FinancePanelLeaf(
            economyFlow = ops.economyFlow,
            onOpenLines = { onTogglePanel(HudPanel.LINES) },
            onOpenBuild = { onTogglePanel(HudPanel.BUILD) },
            onClose = onClose,
            onOpenRecords = ops.networkRecords?.onOpenRecords,
            onOpenPostcard = ops.networkRecords?.onOpenPostcard,
            onOpenGoals = ops.goals?.onOpen,
            financeWrite = ops.financeWrite,
            requestedTab = ops.financeTabRequest,
            insolvencyBannerFlow = ops.insolvencyBannerFlow,
            isFreePlayLockedFlow = ops.isFreePlayLockedFlow,
        )
        HudPanel.SETTINGS -> SettingsPanelLeaf(
            saveSlotsFlow = ops.saveSlotsFlow,
            runtimeGuard = ops.runtimeGuard,
            packDownloadHub = ops.packDownloadHub,
            activeRegionId = ops.activeRegionId,
        ) { storage ->
            SettingsSavesPanelContent(
                themePreference = themePreference,
                renderTier = renderTier,
                showDevTelemetry = showDevTelemetry,
                clayOverview = ops.clayOverview,
                onClayOverviewChange = ops.onClayOverviewChange,
                festiveDecorations = ops.festiveDecorations,
                onFestiveDecorationsChange = ops.onFestiveDecorationsChange,
                trafficDensity = ops.trafficDensity,
                onTrafficDensityChange = ops.onTrafficDensityChange,
                legacy2DEnabled = mode == ViewMode.MAP_2D,
                showKeyboardHints = showKeyboardHints,
                saveSlotsFlow = ops.saveSlotsFlow,
                feedbackFlow = ops.actionFeedbackFlow,
                initialTab = ops.settingsInitialTab,
                currentDayProvider = { ((frameFlow.value?.seconds ?: 0L) / 86_400L + 1L).toInt().coerceAtLeast(1) },
                onThemePreferenceChange = onThemePreferenceChange,
                onRenderTierChange = onRenderTierChange,
                onShowDevTelemetryChange = onShowDevTelemetryChange,
                onLegacy2DChange = onLegacy2DChange,
                onSaveCurrentGame = ops.onSaveCurrentGame,
                onLoadSaveSlot = ops.onLoadSaveSlot,
                onDeleteSaveSlot = ops.onDeleteSaveSlot,
                onStartFreshDemo = ops.onStartFreshDemo,
                onStartTaiwanNewGame = ops.onStartTaiwanNewGame,
                onDismissFeedback = ops.onDismissFeedback,
                onClose = onClose,
                saveHealth = storage.saveHealth,
                storageSnapshot = storage.snapshot,
                storageCombined = storage.combined,
                packDownloads = storage.packDownloads,
                lastCleanupFreedBytes = storage.lastCleanupFreedBytes,
                lastCleanupSummary = storage.lastCleanupSummary,
                onCleanupStorageRemnants = storage.onCleanup,
                liveryLines = ops.linesFlow.collectAsStateWithLifecycle().value,
                liveryChoices = ops.trainLiveryChoices,
                onOpenLines = { onTogglePanel(HudPanel.LINES) },
                onResetTrainLiveries = ops.onResetTrainLiveries,
                regionPicker = ops.regionPicker,
                onStartRegionNewGame = ops.onStartRegionNewGame,
                activeRegionId = ops.activeRegionId,
                runtimeDiagnostics = storage.runtimeDiagnostics,
                preferOpenGL3D = ops.preferOpenGL3D,
                onPreferOpenGL3DChange = ops.onPreferOpenGL3DChange,
            )
        }
        HudPanel.NETWORK -> ops.networkPanel(LocalNetworkOverviewLayout.current)
        HudPanel.RECORDS -> ops.networkRecords?.let { NetworkRecordsPanelLeaf(it) } ?: Unit
        HudPanel.POSTCARD -> ops.networkRecords?.let { NetworkPostcardPanelLeaf(it) } ?: Unit
        HudPanel.GOALS -> ops.goals?.let { GoalsPanelLeaf(it, onClose) } ?: Unit
        HudPanel.PASSPORT -> ops.passport?.let { PassportPanelLeaf(it, onClose) } ?: Unit
        HudPanel.NONE -> Unit
    }
}

/** Decision 1717: what the settings panel shows of the saves' health and the device's storage. */
private class SettingsStorageState(
    val saveHealth: SaveHealthReport?,
    val snapshot: MapPackStorageSnapshot?,
    val lastCleanupFreedBytes: Long?,
    val onCleanup: () -> Unit,
    /** Decision 1745: the five launch maps' 2D and 3D packs together. */
    val combined: CombinedMapPackStorageReport? = null,
    /** Decision 1769: device memory tier, active guard throttle, and previous LMK count. */
    val runtimeDiagnostics: GuardSnapshot? = null,
    /** Decision 2007: the maps' downloads; `null` where there are none to offer. */
    val packDownloads: MapPackDownloadControls? = null,
    /** Decision 2510: combined local + Play Asset Delivery summary of the last cleanup. */
    val lastCleanupSummary: GlobalCleanupSummary? = null,
)

/**
 * Decision 1717: reads the saves' health ([SaveHealthAdvisor]) whenever the
 * slots change and the storage figures ([MapPackStorageAdvisor]) when the
 * panel opens, after a cleanup and (decision 2007) after a map's download, both
 * on [Dispatchers.IO], keeping the last answer on screen while the next is
 * read; the panel never waits on a file.
 */
@Composable
private fun SettingsPanelLeaf(
    saveSlotsFlow: StateFlow<List<SaveSlotSummary>>,
    runtimeGuard: RuntimeMemoryThermalController? = null,
    packDownloadHub: MapPackDownloadHub? = null,
    activeRegionId: String? = null,
    content: @Composable (SettingsStorageState) -> Unit,
) {
    val context = LocalContext.current
    val appContext = remember(context) { context.applicationContext }
    val filesDir = remember(appContext) { appContext.filesDir }
    val saveSlots by saveSlotsFlow.collectAsStateWithLifecycle()
    val initialDiagnostics = remember(runtimeGuard) { runtimeGuard?.currentSnapshot() }
    val runtimeDiagnosticsFlow = remember(runtimeGuard) {
        runtimeGuard?.state?.distinctUntilChanged { a, b ->
            a.deviceMemoryTier == b.deviceMemoryTier &&
                a.totalMemoryBytes == b.totalMemoryBytes &&
                a.thermalThrottled == b.thermalThrottled &&
                a.memoryDegraded == b.memoryDegraded &&
                a.effectiveTier == b.effectiveTier &&
                a.exitSummary == b.exitSummary
        }
    }
    val runtimeDiagnostics = runtimeDiagnosticsFlow?.collectAsStateWithLifecycle(initialValue = initialDiagnostics)?.value
    val scope = rememberCoroutineScope()
    var saveHealth by remember { mutableStateOf<SaveHealthReport?>(null) }
    var snapshot by remember { mutableStateOf<MapPackStorageSnapshot?>(null) }
    var combined by remember { mutableStateOf<CombinedMapPackStorageReport?>(null) }
    var lastFreed by remember { mutableStateOf<Long?>(null) }
    var lastCleanupSummary by remember { mutableStateOf<GlobalCleanupSummary?>(null) }
    var isCleaning by remember { mutableStateOf(false) }
    var storageRevision by remember { mutableIntStateOf(0) }
    val latestActiveRegionId by rememberUpdatedState(activeRegionId)

    LaunchedEffect(saveSlots, storageRevision) {
        saveHealth = withContext(Dispatchers.IO) {
            runCatching {
                SaveHealthAdvisor.inspect(File(filesDir, SaveSlotRepository.SAVES_FOLDER), saveSlots)
            }.getOrNull()
        }
    }
    val downloadHub = packDownloadHub?.takeIf { it.isDownloadEnabled }
    val downloadedRevision = packDownloadHub?.storageRefreshToken?.collectAsStateWithLifecycle()?.value ?: 0
    var offeredDownloads by remember { mutableStateOf<Map<LaunchStorageRegion, Set<MapPackLayer>>>(emptyMap()) }
    var removableRegions by remember { mutableStateOf<Set<LaunchStorageRegion>>(emptySet()) }
    LaunchedEffect(storageRevision, downloadedRevision, downloadHub) {
        val externalM3daRoots = withContext(Dispatchers.IO) { packDownloadHub?.externalM3daRoots().orEmpty() }
        val externalBasemapRoots = withContext(Dispatchers.IO) { packDownloadHub?.externalBasemapRoots().orEmpty() }
        snapshot = withContext(Dispatchers.IO) {
            runCatching {
                MapPackStorageAdvisor.inspect(
                    packRoot = RegionalM3daPackLocator.packRoot(filesDir),
                    bundledEstimateBytes = RegionalM3daPackLocator.TAIPEI_BUNDLED_ESTIMATE_BYTES,
                    probe = StatFsStorageSpaceProbe(filesDir),
                    externalRoots = externalM3daRoots,
                    bundledAssetSize = { path -> bundledAssetSize(appContext.assets, path) },
                )
            }.getOrNull()
        }
        // Decision 1745 & 2232: the 2D base maps (decision 1744) beside the 3D packs, including PAD roots.
        combined = withContext(Dispatchers.IO) {
            runCatching {
                MapPackStorageAdvisor.inspectCombined(
                    sceneRoot = RegionalM3daPackLocator.packRoot(filesDir),
                    basemapRoot = RegionalBasemapPackLocator.packRoot(filesDir),
                    probe = StatFsStorageSpaceProbe(filesDir),
                    sceneExternalRoots = externalM3daRoots,
                    basemapExternalRoots = externalBasemapRoots,
                    bundledAssetSize = { path -> basemapOrSceneAssetSize(appContext.assets, path) },
                )
            }.getOrNull()
        }
        offeredDownloads = withContext(Dispatchers.IO) { downloadHub?.offeredLayers().orEmpty() }
        removableRegions = withContext(Dispatchers.IO) { downloadHub?.removableRegions().orEmpty() }
    }
    val packDownloads = remember(downloadHub, offeredDownloads, removableRegions) {
        downloadHub?.let { hub ->
            MapPackDownloadControls(
                states = hub.states,
                offered = offeredDownloads,
                onStart = { region, layer -> hub.start(region, layer) },
                onCancel = { region, layer -> hub.cancel(region, layer) },
                onConfirm = { region, layer -> hub.confirm(region, layer) },
                removable = removableRegions,
                removals = hub.removals,
                onRemove = { region -> hub.remove(region) },
            )
        }
    }
    val onCleanup: () -> Unit = remember(filesDir, downloadHub, packDownloadHub) {
        {
            if (!isCleaning) {
                scope.launch {
                    isCleaning = true
                    try {
                        // Decision 2007: what a download is writing looks unfinished, and is not to be taken away.
                        downloadHub?.awaitWritten()
                        val result = withContext(Dispatchers.IO) {
                            runCatching { MapPackStorageAdvisor.cleanupRemnants(RegionalM3daPackLocator.packRoot(filesDir)) }.getOrNull()
                        }
                        val basemapResult = withContext(Dispatchers.IO) {
                            runCatching { MapPackStorageAdvisor.cleanupBasemapRemnants(RegionalBasemapPackLocator.packRoot(filesDir)) }.getOrNull()
                        }
                        // Decision 2510: also ask Play to remove damaged/pending PAD packs (honoring active-region and download locks).
                        val padResult = withContext(Dispatchers.IO) {
                            runCatching {
                                packDownloadHub?.cleanupPadPacks(activeRegionId = latestActiveRegionId)
                            }.getOrNull()
                        }
                        // Decision 2012 & 2510: refresh 2D, 3D and New Game region list when local remnants were removed
                        // (cleanupPadPacks refreshes all three tokens whenever any PAD removal was attempted).
                        if (basemapResult != null && basemapResult.deletedCount > 0) packDownloadHub?.basemapFilesRemoved()
                        if (result != null && result.deletedCount > 0) packDownloadHub?.sceneFilesRemoved()
                        val totalFreed = if (result == null && basemapResult == null && padResult == null) {
                            null
                        } else {
                            (result?.freedBytes ?: 0L) + (basemapResult?.freedBytes ?: 0L) + (padResult?.freedBytes ?: 0L)
                        }
                        lastFreed = totalFreed
                        lastCleanupSummary = totalFreed?.let { freed ->
                            GlobalCleanupSummary(
                                freedBytes = freed,
                                cleanedLocalCount = (result?.deletedCount ?: 0) + (basemapResult?.deletedCount ?: 0),
                                failedLocalCount = (result?.failedCount ?: 0) + (basemapResult?.failedCount ?: 0),
                                removedPadCount = padResult?.removedCount ?: 0,
                                failedPadCount = padResult?.failedCount ?: 0,
                                skippedPadCount = padResult?.skippedCount ?: 0,
                            )
                        }
                        storageRevision += 1
                    } finally {
                        isCleaning = false
                    }
                }
            }
        }
    }
    content(SettingsStorageState(saveHealth, snapshot, lastFreed, onCleanup, combined, runtimeDiagnostics, packDownloads, lastCleanupSummary))
}

/**
 * Decision 1717: a bundled asset's size, `null` when the APK does not carry it.
 * A compressed asset has no file descriptor; its size is then decision 1716's measure.
 */
private fun bundledAssetSize(assets: AssetManager, path: String): Long? {
    val folder = path.substringBeforeLast('/', "")
    val name = path.substringAfterLast('/')
    val present = runCatching { assets.list(folder)?.contains(name) == true }.getOrDefault(false)
    if (!present) return null
    return runCatching { assets.openFd(path).use { it.length } }.getOrNull()
        ?: if (path == Scene3DAsset.TAIPEI_PACK_PATH) {
            RegionalM3daPackLocator.TAIPEI_BUNDLED_ESTIMATE_BYTES
        } else {
            // Decision 2287: another pack is no size of Taipei's.
            runCatching { assets.open(path).use { it.available().toLong() } }.getOrNull()
        }
}

/**
 * Decision 1745: a bundled 3D pack's size as [bundledAssetSize] reads it; a
 * bundled 2D base map's from its file descriptor, `null` when the APK does
 * not carry it or it is compressed (the storage tab then leaves it out).
 */
private fun basemapOrSceneAssetSize(assets: AssetManager, path: String): Long? {
    if (!path.startsWith("basemap/")) return bundledAssetSize(assets, path)
    return runCatching { assets.openFd(path).use { it.length } }.getOrNull()
}

@Composable
internal fun PanelHeader(
    glyph: AlongGlyph,
    title: String,
    subtitle: String,
    onClose: () -> Unit,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.weight(1f),
        ) {
            // Decision 1406: the decorative badge goes in narrow cards at large
            // font scales so the title keeps the width.
            if (!policy.stackTrailingContent) {
                Box(
                    modifier = Modifier
                        .size(32.dp)
                        .background(c.surfaceInset, CircleShape)
                        .border(1.dp, c.divider, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    AlongGlyphIcon(glyph = glyph, tint = c.accentTeal, size = 16.dp)
                }
            }
            Column {
                Text(
                    text = title,
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                    maxLines = policy.titleMaxLines,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = subtitle,
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = policy.bodyMaxLines,
                    overflow = TextOverflow.Ellipsis,
                )
            }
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
private fun CameraPanelContent(
    regionId: String?,
    selected: CameraPreset3D,
    lowPower3D: Boolean,
    showKeyboardHints: Boolean,
    onPreset: (CameraPreset3D) -> Unit,
    onLowPower3DChange: (Boolean) -> Unit,
    onClose: () -> Unit,
    clayOverview: Boolean = CLAY_OVERVIEW_DEFAULT,
    onClayOverviewChange: (Boolean) -> Unit = {},
) {
    val c = AlongTheme.colors
    val items = remember(regionId) { CameraPresets3D.labels(regionId) }
    val policy = rememberPanelLayoutPolicy()
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        PanelHeader(
            glyph = AlongGlyph.Camera3D,
            title = stringResource(R.string.panel_camera_title),
            subtitle = stringResource(CameraPresets3D.panelSubtitle(regionId)),
            onClose = onClose,
        )
        Column(
            modifier = Modifier.selectableGroup(),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            for ((option, titleId, descriptionId) in items) {
                val title = stringResource(titleId)
                val desc = stringResource(descriptionId)
                val active = option == selected
                val interactionSource = remember { MutableInteractionSource() }
                val hovered by interactionSource.collectIsHoveredAsState()
                val shape = RoundedCornerShape(10.dp)
                val bg = when {
                    active -> c.accentTeal.copy(alpha = 0.16f)
                    hovered -> c.accentTeal.copy(alpha = 0.08f).compositeOver(c.surfaceInset)
                    else -> c.surfaceInset
                }
                val border = when {
                    active -> c.accentTeal
                    hovered -> c.accentTeal.copy(alpha = 0.65f)
                    else -> c.divider
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = MIN_TOUCH_TARGET_DP)
                        .clip(shape)
                        .background(bg, shape)
                        .border(if (active || hovered) 1.5.dp else 1.dp, border, shape)
                        .alongPointerHover(interactionSource)
                        .selectable(
                            selected = active,
                            interactionSource = interactionSource,
                            indication = null,
                            role = Role.RadioButton,
                            onClick = { onPreset(option) },
                        )
                        .padding(horizontal = 10.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(
                            text = title,
                            color = if (active || hovered) c.accentTealOnTint else c.textPrimary,
                            style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                            maxLines = policy.titleMaxLines,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = desc,
                            color = if (active) c.textSecondary else c.textTertiary,
                            style = AlongTheme.typography.microLabel,
                            maxLines = policy.bodyMaxLines,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    if (active) {
                        AlongGlyphIcon(glyph = AlongGlyph.Check, tint = c.accentTealOnTint, size = 15.dp)
                    }
                }
            }
        }

        Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))

        SettingsSwitchRow(
            title = stringResource(R.string.setting_low_power_title),
            subtitle = stringResource(R.string.setting_low_power_sub),
            stateText = if (lowPower3D) stringResource(R.string.mode_eco_3d) else stringResource(R.string.mode_standard_3d),
            isOn = lowPower3D,
            onToggle = { onLowPower3DChange(!lowPower3D) },
        )
        // Decision 1712 (YEO-4): the clay overview, as the iOS 3D toolbar's switch.
        SettingsSwitchRow(
            title = stringResource(R.string.setting_clay_overview_title),
            subtitle = stringResource(R.string.setting_clay_overview_sub),
            stateText = if (clayOverview) stringResource(R.string.toggle_on) else stringResource(R.string.toggle_off),
            isOn = clayOverview,
            onToggle = { onClayOverviewChange(!clayOverview) },
        )
        LocalOpenPhotoMode.current?.let { open ->
            AlongActionButton(
                text = stringResource(R.string.photo_mode_title),
                style = CtaStyle.TEAL,
                leadingGlyph = AlongGlyph.PhotoCamera,
                modifier = Modifier.fillMaxWidth(),
                onClick = open,
            )
        }
        // Decision 1853: the demonstration station is one of Taiwan's.
        LocalOpenStationCutaway.current?.takeIf { regionId == "taiwan" }?.let { open ->
            AlongActionButton(
                text = stringResource(R.string.station_cutaway_open),
                style = CtaStyle.SECONDARY,
                leadingGlyph = AlongGlyph.Layers,
                modifier = Modifier.fillMaxWidth(),
                onClick = open,
            )
            Text(
                text = stringResource(R.string.station_cutaway_open_sub),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        }

        Text(
            text = stringResource(R.string.camera_gesture_hint),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
        if (showKeyboardHints) {
            Text(
                text = stringResource(R.string.input_shortcuts_hint),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        }
    }
}

/**
 * Leaf composable isolating 10 Hz `WorldFrame` reads when the Train List panel is open.
 *
 * Decision 1419: every train on the track is listed (it stopped at 16), in a
 * list that composes only the rows in view, each keyed and followed by the
 * train's own number.
 *
 * Decision 1421: each row's badge is the train's real line, asked of GameCore
 * by the train's number ([trainLinesFlow]); until a train's line is told, and
 * for a train on no line, the badge is the train's own number.
 *
 * Decision 1962: the status filters stand over both tabs with the whole
 * fleet's counts. In the list they narrow it, with the line filter; in the
 * Fleet Overview one opens the list it counts, as a line's card does.
 */
@Composable
private fun TrainListPanelLeaf(
    frameFlow: StateFlow<WorldFrame?>,
    linesFlow: StateFlow<List<LineSummary>>,
    trainLinesFlow: StateFlow<Map<Long, Int>>,
    trainServicesFlow: StateFlow<Map<Long, Int>>,
    economyFlow: StateFlow<WorldEconomySummary?>,
    stations: List<StationPlace>,
    followedTrainFlow: StateFlow<TrainFollowState?>,
    followedTrainId: Long?,
    onFollowTrain: (Long?) -> Unit,
    onClose: () -> Unit,
) {
    val frame by frameFlow.collectAsStateWithLifecycle()
    val lines by linesFlow.collectAsStateWithLifecycle()
    val trainLines by trainLinesFlow.collectAsStateWithLifecycle()
    val followed by followedTrainFlow.collectAsStateWithLifecycle()
    val c = AlongTheme.colors
    val liveFrame = frame
    val count = liveFrame?.train3dCount ?: 0
    // Decision 1715: the list (as before) or the Fleet Overview, and the line the list is narrowed to.
    var trainTab by rememberSaveable { mutableIntStateOf(TRAIN_TAB_LIST) }
    var lineFilter by rememberSaveable { mutableStateOf<Int?>(null) }
    var statusFilter by rememberSaveable { mutableStateOf(FleetStatusFilter.ALL) }
    val trainServices by trainServicesFlow.collectAsStateWithLifecycle()
    val economy by economyFlow.collectAsStateWithLifecycle()
    val lineOf: (Long) -> Int? = { id -> TrainLineBadgeResolver.lineIndexOf(id, followed, trainLines) }
    val overview = remember(liveFrame, lines, trainLines, followed) {
        if (liveFrame == null) {
            FleetOverviewMath.summarize(lines, emptyList())
        } else {
            FleetOverviewMath.summarize(lines, liveFrame.trains3d, liveFrame.train3dCount, lineOf)
        }
    }
    val statuses = remember(liveFrame, trainServices, stations) {
        if (liveFrame == null) emptyList() else FleetStatusMath.read(liveFrame.trains3d, count, trainServices, stations)
    }
    val offTrack = if (liveFrame == null) 0 else FleetStatusMath.offTrack(economy?.trainCount, statuses.size)
    val statusCounts = remember(statuses, offTrack) { FleetStatusMath.counts(statuses, offTrack) }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        PanelHeader(
            glyph = AlongGlyph.Train,
            title = stringResource(R.string.panel_trains_title),
            subtitle = stringResource(R.string.panel_trains_subtitle),
            onClose = onClose,
        )
        AlongSegmentedTabs(
            tabs = listOf(
                stringResource(R.string.trains_tab_list),
                stringResource(R.string.trains_tab_fleet),
            ),
            selectedIndex = trainTab,
            onSelect = { trainTab = it },
        )
        if (liveFrame != null) {
            FleetStatusFilterRow(
                counts = statusCounts,
                selected = statusFilter.takeIf { trainTab == TRAIN_TAB_LIST },
                onSelect = { filter ->
                    // From the overview, the very trains the pill counts: those of every line.
                    if (trainTab == TRAIN_TAB_FLEET) lineFilter = null
                    statusFilter = filter
                    trainTab = TRAIN_TAB_LIST
                },
            )
        }
        if (trainTab == TRAIN_TAB_FLEET) {
            FleetOverviewContent(
                overview = overview,
                lines = lines,
                statusCounts = statusCounts,
                onShowLineTrains = { lineIndex ->
                    lineFilter = lineIndex
                    statusFilter = FleetStatusFilter.ALL
                    trainTab = TRAIN_TAB_LIST
                },
                onFollowTrain = { id -> onFollowTrain(id) },
            )
        } else if (liveFrame == null) {
            Text(
                text = stringResource(R.string.train_empty_list),
                color = c.textTertiary,
                style = AlongTheme.typography.bodyCompact,
                modifier = Modifier.padding(vertical = 8.dp),
            )
        } else {
            TrainListLineFilter(
                overview = overview,
                selectedLine = lineFilter,
                onSelectLine = { lineFilter = it },
            )
            val knownLines = remember(lines) { lines.mapTo(HashSet()) { it.index } }
            val lineRows = remember(liveFrame, lineFilter, trainLines, followed, knownLines) {
                FleetOverviewMath.filterRows(liveFrame.trains3d, count, lineFilter, lineOf, knownLines)
            }
            val rows = remember(lineRows, statuses, statusFilter) {
                FleetStatusMath.filterRows(lineRows, statuses, statusFilter)
            }
            val offTrackShown = FleetStatusMath.offTrackShown(offTrack, statusFilter, lineFilter)
            if (rows.isEmpty() && offTrackShown == 0) {
                FleetStatusEmpty(
                    filter = statusFilter,
                    // The status has trains, only not on this line.
                    narrowedByLine = statusCounts[statusFilter] > 0,
                    onShowAll = {
                        statusFilter = FleetStatusFilter.ALL
                        lineFilter = null
                    }.takeIf { statusFilter != FleetStatusFilter.ALL || lineFilter != null },
                )
            }
            // Its own bounded height: the panel around it scrolls too.
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = TRAIN_LIST_MAX_HEIGHT),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                items(
                    count = rows.size,
                    key = { index -> trainIdAt(liveFrame.trains3d, rows[index]) },
                ) { index ->
                    val info = readTrain3DInfo(liveFrame, rows[index])
                    TrainListRow(
                        info = info,
                        badge = TrainLineBadgeResolver.resolve(
                            trainId = info.id,
                            lineIndex = TrainLineBadgeResolver.lineIndexOf(info.id, followed, trainLines),
                            lines = lines,
                        ),
                        status = statuses.getOrNull(rows[index]),
                        isFollowed = followedTrainId == info.id,
                        onFollow = { onFollowTrain(info.id) },
                    )
                }
            }
            if (offTrackShown > 0) {
                Text(
                    text = stringResource(R.string.fleet_off_track_fmt, offTrackShown),
                    color = c.textSecondary,
                    style = AlongTheme.typography.bodyCompact,
                )
            }
        }
    }
}

/** Decision 1715: the train panel's two tabs. */
private const val TRAIN_TAB_LIST = 0
private const val TRAIN_TAB_FLEET = 1

@Composable
private fun TrainListRow(
    info: Train3DSnapshot,
    badge: TrainBadge,
    status: FleetTrainStatus?,
    isFollowed: Boolean,
    onFollow: () -> Unit,
) {
    val c = AlongTheme.colors
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val shape = RoundedCornerShape(10.dp)
    val bg = when {
        isFollowed -> c.accentTeal.copy(alpha = 0.16f)
        hovered -> c.accentTeal.copy(alpha = 0.08f).compositeOver(c.surfaceInset)
        else -> c.surfaceInset
    }
    val border = when {
        isFollowed -> c.accentTeal
        hovered -> c.accentTeal.copy(alpha = 0.65f)
        else -> c.divider
    }
    val followLabel = stringResource(R.string.tool_follow)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .clip(shape)
            .background(bg, shape)
            .border(if (isFollowed || hovered) 1.5.dp else 1.dp, border, shape)
            .alongPointerHover(interactionSource)
            .semantics { selected = isFollowed }
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClickLabel = followLabel,
                role = Role.Button,
                onClick = onFollow,
            )
            .padding(horizontal = 10.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.weight(1f),
        ) {
            AlongTrainBadge(badge = badge)
            Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                Text(
                    text = stringResource(R.string.train_item_label, info.id),
                    color = if (hovered && !isFollowed) c.accentTealOnTint else c.textPrimary,
                    style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                    maxLines = 1,
                )
                Text(
                    text = pluralStringResource(R.plurals.train_cars_elevation, info.cars, info.cars, info.elevationMeters),
                    color = if (isFollowed) c.textSecondary else c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = 1,
                )
            }
        }
        Column(
            horizontalAlignment = Alignment.End,
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (isFollowed) {
                AlongStatusBadge(
                    text = stringResource(R.string.train_follow_active),
                    tone = StatusTone.ON_TIME,
                )
            } else if (status?.inDepot == true) {
                AlongStatusBadge(text = stringResource(R.string.fleet_status_depot), tone = StatusTone.WARNING)
            } else {
                TrainStateBadge(state = info.state)
            }
            if (status != null && status.lateMinutes > 0) {
                AlongStatusBadge(
                    text = stringResource(R.string.fleet_train_late_fmt, status.lateMinutes),
                    tone = StatusTone.DELAY,
                )
            }
        }
    }
}

/** The train list's own height before it scrolls inside the panel. */
private val TRAIN_LIST_MAX_HEIGHT = 420.dp

@Composable
private fun SettingsSwitchRow(
    title: String,
    subtitle: String,
    stateText: String,
    isOn: Boolean,
    onToggle: () -> Unit,
) {
    val c = AlongTheme.colors
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val shape = RoundedCornerShape(8.dp)
    val policy = rememberPanelLayoutPolicy()
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .clip(shape)
            .alongPointerHover(interactionSource)
            .semantics { stateDescription = stateText }
            .toggleable(
                value = isOn,
                interactionSource = interactionSource,
                indication = null,
                role = Role.Switch,
                onValueChange = { onToggle() },
            )
            .padding(vertical = 2.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(
            modifier = Modifier
                .weight(1f)
                .padding(end = 8.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = title,
                color = if (hovered) c.accentTeal else c.textPrimary,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
                maxLines = policy.titleMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
                maxLines = policy.bodyMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
        }
        AlongSwitchMark(isOn = isOn)
    }
}

private data class Train3DSnapshot(
    val id: Long,
    val elevationMeters: Int,
    val state: Int,
    val cars: Int,
)

private fun readTrain3DInfo(frame: WorldFrame, index: Int): Train3DSnapshot {
    val base = index * GameCoreNative.TRAIN_3D_STRIDE
    val id = trainIdAt(frame.trains3d, index)
    val y = frame.trains3d[base + 2].roundToInt()
    val state = frame.trains3d[base + 5].roundToInt()
    val cars = frame.trains3d[base + 6].roundToInt().coerceAtLeast(1)
    return Train3DSnapshot(id = id, elevationMeters = y, state = state, cars = cars)
}

@Composable
private fun TrainStateBadge(state: Int) {
    val (label, tone) = when {
        (state and 2) != 0 -> stringResource(R.string.train_status_empty) to StatusTone.WARNING
        (state and 1) != 0 -> stringResource(R.string.train_status_moving) to StatusTone.ON_TIME
        else -> stringResource(R.string.train_status_stopped) to StatusTone.WARNING
    }
    AlongStatusBadge(text = label, tone = tone)
}

@Composable
private fun formatClock(frame: WorldFrame?): String {
    if (frame == null) return stringResource(R.string.clock, 1, "00:00:00")
    val day = frame.seconds / 86_400 + 1
    val inDay = frame.seconds % 86_400
    val formatted = String.format(
        Locale.ROOT,
        "%02d:%02d:%02d",
        inDay / 3600,
        inDay / 60 % 60,
        inDay % 60,
    )
    return stringResource(R.string.clock, day, formatted)
}

@Composable
private fun formatTrainsCompact(frame: WorldFrame?): String {
    if (frame == null) return pluralStringResource(R.plurals.trains_compact, 0, 0, 0)
    val moving = (0 until frame.trainCount).count {
        frame.trains[it * GameCoreNative.TRAIN_STRIDE + 4].toInt() and 1 == 1
    }
    return pluralStringResource(R.plurals.trains_compact, frame.trainCount, frame.trainCount, moving)
}

/**
 * Decision 2478: edge-triggered short sound effects for player actions,
 * real-line acquisitions, milestones, warnings, and followed-train arrival
 * chimes, departure door locks and 1× conventional approach horns. Never polls
 * per frame and stays silent when no [AudioEngine] is provided.
 */
@Composable
private fun GameSfxEffects(
    audio: AudioEngine?,
    session: GameSession,
    speed: Speed,
    notice: SessionNotice?,
    openingNotice: OpeningNotice?,
    isFollowingTrain: Boolean,
    isDriving: Boolean,
) {
    if (audio == null) return
    val currentSpeed by rememberUpdatedState(speed)
    LaunchedEffect(session, audio) {
        var lastNonce = session.actionFeedback.value?.nonce ?: -1L
        session.actionFeedback.collect { feedback ->
            if (feedback == null || feedback.nonce == lastNonce) return@collect
            lastNonce = feedback.nonce
            audio.playSfx(SfxCueRouter.cueForFeedback(feedback))
        }
    }
    LaunchedEffect(session, audio) {
        var previous = session.realLines.value
        session.realLines.collect { current ->
            SfxCueRouter.cueForRealLineTransition(previous, current)?.let(audio::playSfx)
            previous = current
        }
    }
    // Decision 2507: a stamp just collected sounds as a ticket does; those the passport held already do not.
    LaunchedEffect(session, audio) {
        session.passport.map { it.news }.distinctUntilChanged().drop(1).collect { audio.playSfx(GameSfxCue.TICKET_ISSUED) }
    }
    var lastBadgeMission by remember(session) { mutableStateOf<OpeningMission?>(null) }
    LaunchedEffect(openingNotice, audio) {
        val earned = openingNotice as? OpeningNotice.BadgeEarned ?: return@LaunchedEffect
        if (earned.mission != lastBadgeMission) {
            lastBadgeMission = earned.mission
            audio.playSfx(GameSfxCue.GOAL_MET)
        }
    }
    var lastNotice by remember(session) { mutableStateOf<SessionNotice?>(null) }
    LaunchedEffect(notice, audio) {
        if (notice != null && notice != lastNotice) {
            audio.playSfx(GameSfxCue.WARNING)
        }
        lastNotice = notice
    }
    LaunchedEffect(session, audio) {
        var previous: InsolvencyBannerState? = session.insolvencyBanner.value
        session.insolvencyBanner.collect { current ->
            SfxCueRouter.cueForInsolvencyTransition(previous, current)?.let(audio::playSfx)
            previous = current
        }
    }
    LaunchedEffect(session, audio) {
        var previous: SignalAlertHudState? = session.signalAlertState.value.hud
        session.signalAlertState.collect { current ->
            SfxCueRouter.cueForSignalAlertTransition(previous, current.hud)?.let(audio::playSfx)
            previous = current.hud
        }
    }
    LaunchedEffect(session, audio, isFollowingTrain, isDriving) {
        if (!isFollowingTrain || isDriving) return@LaunchedEffect
        var previous: TrainFollowState? = null
        var previousSecond: Long? = null
        session.followedTrain.collect { current ->
            val nowSecond = session.frame.value?.seconds
            val line = current?.let { follow ->
                session.lines.value.firstOrNull { it.index == follow.lineIndex }
            }
            SfxCueRouter.cueForFollowedTrainTransition(
                previous = previous,
                current = current,
                previousGameSeconds = previousSecond,
                currentGameSeconds = nowSecond,
                speed = currentSpeed,
                line = line,
            )?.let(audio::playSfx)
            previous = current
            previousSecond = nowSecond
        }
    }
}

/**
 * Decision 2491: edge-triggered followed-train cabin PA announcements (departure,
 * approach, and door-closing safety prompts) routed to [AudioEngine] with smooth
 * BGM ducking and immediate target-switch interruption.
 */
@Composable
private fun GameCabAnnouncerEffects(
    audio: AudioEngine?,
    session: GameSession,
    stations: List<StationPlace>,
    regionId: String?,
    speed: Speed,
    isFollowingTrain: Boolean,
    followedTrainId: Long?,
    railLevelView: Boolean,
    isDriving: Boolean,
    displayLanguage: AdvisorLanguage,
) {
    if (audio == null) return
    val coordinator = remember(session) { CabAnnouncerFollowCoordinator() }
    val currentStations by rememberUpdatedState(stations)
    val currentRegionId by rememberUpdatedState(regionId)
    val currentSpeed by rememberUpdatedState(speed)
    val currentRailLevel by rememberUpdatedState(railLevelView)
    val currentDriving by rememberUpdatedState(isDriving)
    val currentLanguage by rememberUpdatedState(displayLanguage)

    DisposableEffect(audio, session) {
        onDispose {
            coordinator.onFollowTargetChanged(null)
            audio.onCabFollowTargetChanged(null)
        }
    }

    LaunchedEffect(audio, isFollowingTrain, followedTrainId) {
        val targetId = if (isFollowingTrain) followedTrainId else null
        if (coordinator.onFollowTargetChanged(targetId) != null) {
            audio.onCabFollowTargetChanged(targetId)
        }
    }

    LaunchedEffect(audio, isFollowingTrain, speed) {
        if (!isFollowingTrain || speed == Speed.PAUSED || speed.tenthsPerTick > Speed.X10.tenthsPerTick) {
            audio.stopCabAnnouncement()
        }
    }

    LaunchedEffect(session, audio, isFollowingTrain) {
        if (!isFollowingTrain) return@LaunchedEffect
        session.followedTrain.collect { current ->
            val nowSecond = session.frame.value?.seconds
            val line = current?.let { follow ->
                session.lines.value.firstOrNull { it.index == follow.lineIndex }
            }
            val actions = coordinator.observe(
                isFollowingTrain = true,
                isDriving = currentDriving,
                railLevelView = currentRailLevel,
                followed = current,
                nowGameSeconds = nowSecond,
                speed = currentSpeed,
                line = line,
                stations = currentStations,
                regionId = currentRegionId,
                displayLanguage = CabAnnouncerFollowCoordinator.languageOf(currentLanguage),
            )
            for (action in actions) {
                when (action) {
                    is CabAnnouncerRuntimeAction.InterruptFollowTarget ->
                        audio.onCabFollowTargetChanged(action.trainId)
                    is CabAnnouncerRuntimeAction.SpeakAnnouncement ->
                        audio.speakCabAnnouncement(action.announcement, action.priority)
                    is CabAnnouncerRuntimeAction.PlaySafetyAnnouncement ->
                        audio.playCabAnnouncementClips(
                            id = action.id,
                            clips = action.clips,
                            priority = action.priority,
                            followTrainId = action.followTrainId,
                        )
                }
            }
        }
    }
}
