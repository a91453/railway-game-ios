import Foundation
import GameCore
import GamePresentation
import SwiftUI
import UIKit

/// ARCHITECTURE decision 229, step 1: the player's own railway and town in
/// native 3D, full screen, from the settings' preview. It reads the
/// session's world and never changes it; the camera is the view's own.
/// Pinch closer and the map tilts (``Map3DCamera``); drag to move, two
/// fingers to turn. The corner shows how smoothly it runs, which is what
/// this step is for: measuring the 3D map on devices before it replaces
/// the 2D one.
///
/// Decision 269: a pinch on the 2D map hands it over here (`handedOver`,
/// the 2D map's middle and zoom), as the fingers lift (decision 313).
/// Decision 1866: this is the map games are played on (``MapStage``). It is
/// not handed back: pinched all the way out it stays, and lights the way to
/// the network overview (``Map3DHandoff/pointsAtOverview(from:asked:)``),
/// which the button at the top opens. Only while the stage is the 2D map
/// does that button go back to it, where this one looks (`toMap2D`), as it
/// does by itself when the settings turn 3D off.
/// Decision 269, later: turned from north, a compass in the top leading
/// corner shows where north is; a tap turns the map back. Decision 1997:
/// with the dock too (``MapStageHUD/CompassPlace``).
/// Decision 313, later: it opens over the place the 2D map showed, where a
/// pinch handed it over or the 3D button opened it (`openedAt`), its scene
/// built round that place; from the settings, round what is built.
struct Map3DPreviewScreen: View {
    let session: GameSession
    var handedOver: Map3DHandoff.Plan? = nil
    var openedAt: Map3DHandoff.Plan? = nil
    /// Decision 334: the train on a station's board it opened for, shown
    /// at its platform, ringed.
    var departure: Map3DNextDeparture? = nil
    let close: () -> Void
    /// Decision 1866: what stands in for this map where 3D cannot be drawn.
    /// `nil` from the settings, which say so in its place.
    var unavailable: (() -> Void)? = nil
    /// Decision 313: back to the 2D map at this view's middle and scale,
    /// in its place of the close button; and the same with the building
    /// tools out. `nil` from the settings, which have no 2D map below.
    var toMap2D: ((Map3DHandoff.Plan) -> Void)? = nil
    /// Decision 517: Build hands over this view too, to come back to as
    /// building ends.
    var build: ((Map3DHandoff.Plan, Map3DBuildReturn.Viewpoint) -> Void)? = nil
    /// Decision 517: the view Build left, opened again as building ended.
    var resumes: Map3DBuildReturn.Viewpoint? = nil
    /// Decision 1866: the company is run from here: taps, panels, building.
    /// Not from the settings, whose map is only looked at.
    var canManage = false
    /// Decision 699: an airport's mark tapped: the sights' panel, whose
    /// first section is the airports', opened on the 2D map where this
    /// one looks. `nil` shows the marks and takes no taps.
    var openAirports: ((Map3DHandoff.Plan) -> Void)? = nil
    /// Decision 414: the game screen while the idle mode runs, whose
    /// director picks the view the train is followed from; the controls
    /// are put away and a tap ends the mode (`endAmbient`).
    var ambientScreen: GameScreenState? = nil
    var endAmbient: (() -> Void)? = nil
    /// Decision 1833 (UI-A): shared launcher and `SheetHost` coordinator from
    /// `ContentView` so session cards and banners present over 3D (or over an
    /// open in-3D panel) without disturbing the 3D view. `nil` for Settings'
    /// read-only 3D preview.
    var launcher: GameLauncher? = nil
    /// Decision 1840: the game's sound, for the settings opened over 3D.
    var panelAudio: GameAudio? = nil
    var sheetHost: GameSessionSheetCoordinator? = nil
    @State private var built: Map3DBuiltScene?
    private var scene: Map3DScene? { built?.scene }
    @State private var sceneVersion = 0
    /// Decision 2074: counts the news of Taiwan's extra layers
    /// (``TaiwanOverlayPackStore/changed``).
    @State private var taiwanOverlayNews = 0
    /// ``TaiwanOverlayPackStore/changes``, read afresh at each of the news.
    private var taiwanOverlayChanges: Int {
        _ = taiwanOverlayNews
        return TaiwanOverlayPackStore.changes
    }
    /// K1-1, K2-4: whether ``Map3DTrainModels`` has made them, off the main
    /// thread; decision 546: the scene is shown before they are.
    @State private var modelsReady = false
    /// Decision 1238 (`MAP3D-DRIVE-MENU-FPS-REBUILD`): isolated frame-rate
    /// state read only inside ``Map3DStatsButton`` so 1 Hz FPS ticks never
    /// re-evaluate ``Map3DPreviewScreen`` or ``Map3DTopBarStack``.
    @State private var statsState = Map3DStatsState()
    /// Decision 625 續: the Debug app's `-screenshot-3d-clean` leaves out
    /// the frame rate and the gesture hint, for screenshots of the map alone.
    #if DEBUG
    private static let screenshotClean = ProcessInfo.processInfo.arguments.contains("-screenshot-3d-clean")
    #else
    private static let screenshotClean = false
    #endif
    @State private var feed = Map3DTrainFeed()
    @State private var compass = Map3DCompassState()
    /// Decision 1074 (CURRENT-PLACE-NAME): nearest station, street or place
    /// under the 3D camera's focus.
    @State private var currentPlace = Map3DCurrentPlaceState()
    /// Decision 1077 (SMALLSF-COMPASS-EDGE-LABELS): subtle edge-of-screen
    /// directional destination labels matching the camera heading.
    @State private var edgeLabels = Map3DCompassEdgeLabelsState()
    /// Decision 1648 (`YEO-2`): 2D corner minimap snapshot and live 3D camera
    /// pose for its field-of-view cone.
    @State private var miniMap: MiniMap?
    @State private var miniMapCamera = Map3DMiniMapState()
    /// Decision 1847: the network overview, opened from the corner map.
    @State private var overview = NetworkOverviewState()
    @State private var cameraLink = Map3DCameraLink()
    /// Decision 2500: an iPad's keyboard, trackpad and pencil on this map,
    /// and the tools its double tap goes between.
    @State private var padInput = IPadProInput()
    @State private var pencilTools = PencilToolMemory()
    @State private var trainLabels = Map3DTrainLabelState()
    /// Decision 517 續: the station tapped and where its tag stands.
    @State private var stationTag = Map3DStationTagState()
    /// Decision 1080 (SMALLSF-BUILDING-WIREFRAME): the tapped building, landmark
    /// or station highlighted with a 3D wireframe and compact info card.
    @State private var buildingCard: Map3DBuildingCard?
    @State private var airportMarks = Map3DAirportMarkState()
    /// Playable 3D (Steps 1 & 2): world-anchored 3D alert bubbles, unified
    /// performance-capped transit stop pins, an isolated screen state, and
    /// tick-memoized 3D build preview geometry.
    @State private var alertBubbles = Map3DAlertBubblesState()
    @State private var transitMarks = Map3DTransitMarkState()
    @State private var map3DScreen = GameScreenState()
    @State private var buildPreviewCache = Map3DBuildPreviewCache()
    /// Playable 3D (Step 2): active in-3D quick construction tool (track laying
    /// or station placement) running directly over the 3D scene without leaving it.
    @State private var quickBuildTool: Map3DQuickBuildTool? = nil
    /// Decision 403 (續二): the photo of the 3D map just taken, to share.
    @State private var photo = Map3DPhotoState()
    /// Decision 987 (PHOTO-MODE): the photo mode while it is open.
    @State private var photoMode = Map3DPhotoModeState()
    /// Decision 1081 (FUSE-CAMERA-SPOTS): saved camera spots for this map.
    @State private var cameraSpots: [CameraSpot] = []
    @State private var showsCameraSpots = false
    /// Decision 1089 (REF-RAIL-DISCOVERY): active guided scenic tour, if any.
    @State private var discoveryTour: RailDiscoveryTour?
    /// AIRPORT-TV-SPOTTER: flight card shown when tapping an aircraft on the 3D map.
    @State private var tappedAircraftCard: AircraftFlightCard?
    /// AIRPORT-TV-SPOTTER: Airport TV Spotter auto-rotation state and corner card.
    @State private var spotterTV = AirSpotterTV()
    @State private var spotterTVCard: AircraftFlightCard?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Decision 437: plays the evening garbage truck's tune.
    @Environment(GameAudio.self) private var audio: GameAudio?
    /// Decision 403: an iPhone on its side, where the driving strip sits in
    /// the top row so the middle of the screen stays clear.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage(LinePalette.key) private var linePalette: LinePalette = .standard
    /// Decision 1706: the system's Differentiate Without Colour draws the
    /// lines' bands in the colour-blind-safe palette, no two lines in one
    /// colour (``LinePalette/effective(differentiateWithoutColor:)``).
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    private var scenePalette: LinePalette {
        linePalette.effective(differentiateWithoutColor: differentiateWithoutColor)
    }
    /// Decision 238's later note: the 3D look chosen in Settings; decision
    /// 365: Off (opened from Settings anyway) draws as Battery Saver.
    @AppStorage(Map3DQuality.key) private var quality: Map3DQuality = .forThisDevice
    /// Decision 339: the real timetables' trains, as on the 2D map.
    @AppStorage(MapAmbienceSettings.realTrainsKey) private var showsRealTrains = true
    /// Decision 847 續: the screen doors chosen on a station page, which the
    /// scene's key reads (``Map3DSceneKey/playerDoors``); held here so a
    /// change shows while the map is open and the game paused.
    @AppStorage(Map3DScreenDoors.PlayerDoors.key) private var playerScreenDoors = ""
    /// Decision 672: whether the map shows the tunnels and their trains
    /// through the ground (off by default).
    @AppStorage(MapAmbienceSettings.undergroundKey) private var showsUnderground = false
    /// Decision 1651 (`YEO-4`): optional Architectural Clay / Transit Overview mode (`false` by default).
    @AppStorage(Map3DClayOverviewConfig.storageKey) private var showsClayOverview = Map3DClayOverviewConfig.defaultEnabled
    /// Decision 333: from where the camera follows a train, kept.
    @AppStorage("map3DFollowView") private var followView: Map3DFollow.View = .back
    /// Decision 1890: where the follow bar's Cab button, tapped in the cab,
    /// goes back to.
    @State private var outsideCab: Map3DFollow.View = .back
    /// Decision 1142: the side of a train the window view looks out of.
    @AppStorage(Map3DFollow.WindowSide.storageKey) private var windowSide: Map3DFollow.WindowSide = .left
    /// Decision 2258: the window seat the player picked in a train.
    @State private var windowSeats = Map3DWindowSeats()
    /// Decision 2583: the landmarks coming by the window.
    @State private var windowSights = Map3DWindowSightsState()
    /// Decision 1966: whether the cab view of a train is the low one.
    @AppStorage(Map3DFollow.lowCabKey) private var lowCab = false
    /// Decision 1186 (`TRAIN-SIM-3D-CAB`): whether to show the 3D cab interior in `.cab` follow view.
    @AppStorage(Map3DCabViewMode.storageKey) private var showsCabInterior = Map3DCabViewMode.defaultShowsCabInterior
    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): whether native TTS cabin announcements speak while following a train.
    @AppStorage(CabAnnouncerMode.storageKey) private var cabAnnouncerEnabled = CabAnnouncerMode.defaultEnabled
    /// Decision 1782: UI-only flag (not stored in saves) tracking whether the
    /// player has already seen the first-visit 3D gesture hint while managing in 3D.
    @AppStorage(Map3DPlayableSettings.hasSeenGestureHintKey) private var hasSeenGestureHint = false
    /// Decision 710: whether a run driven by hand that has just stopped is
    /// being looked at from beside the train (``ManualDrive/StopLook``).
    @State private var looksAtStop = false
    /// Additional safe-area insets from iOS 27 `ReservedRegion` (decision 1194).
    @State private var reservedInsets = EdgeInsets()
    /// Decision 1263: the screen's width, for how far the picture moves
    /// aside while a panel is open over the map.
    @State private var screenWidth: CGFloat = 0
    /// Decision 1833 (UI-A): tracks whether 3D's own sheets are currently
    /// presented (including during dismissal) so `GameSessionSheets` on
    /// `.scene3D` waits until `onDismiss` completes before taking over.
    @State private var isIn3DPanelPresented = false
    @State private var isCameraSpotsPresented = false
    @State private var isSnapshotPresented = false
    /// Decision 1840 (UI-B): the train gallery or the 3D city, opened from
    /// the game menu here, until it has gone.
    @State private var isMenuCoverPresented = false
    /// What the game menu asks here (``GameMenuPrompts``).
    @State private var menuPrompts = GameMenuPrompts()
    /// The dock's tool whose row is unfolded: Build or the camera.
    @State private var unfoldedTool: MapStageHUD.Tool?
    /// The whole window, under the safe area and the keyboard too, which the
    /// layout goes by (``MapStageHUD``).
    @State private var stageSize: CGSize = .zero
    /// How far down the clock and what stands with it reach: a panel beside
    /// the map starts under them.
    @State private var clockDepth: CGFloat = 0
    /// Decision 1840: the corner small map's current width (expanded or
    /// collapsed), so the bottom-leading overflow alert pill clears it on a
    /// phone held sideways.
    @State private var miniMapWidth: CGFloat = 0
    #if DEBUG
    /// Decision 1833 (UI-A): ensures `-ui-test-3d-month-end` triggers once per
    /// 3D session after the scene builds.
    @State private var triggeredMonthEndForUITest = false
    #endif
    @Environment(\.layoutDirection) private var layoutDirection
    /// Decision 1866: the setting that has games open in 3D, and the map the
    /// game was played on as this opened.
    @AppStorage(Map3DPlayableSettings.startIn3DKey) private var startIn3D = Map3DPlayableSettings.defaultStartIn3D
    @State private var stageAsOpened: MapStage?

    /// Decision 2271: every layer and every group of watches is a type of
    /// its own (``Stage``, ``SceneFeed`` and the rest, at the end of this
    /// part), so this screen's type stays shallow and its stack frames
    /// small: as one expression, the runtime ran out of the main thread's
    /// 1 MB while it worked the type out (TestFlight 182).
    var body: some View {
        let now = moment
        Color.clear
            // Decision 1857: measure container geometry on a child-free probe
            // quantized to whole points so the HUD's padding and sub-pixel
            // floating-point drift (466.0 vs 466.0000000000001) cannot bounce
            // `reservedInsets` or `stageSize` back and forth.
            .onGeometryChange(for: EdgeInsets.self) { Self.quantized($0.reservedRegionInsets) } action: { reservedInsets = $0 }
            .onGeometryChange(for: CGFloat.self) { Self.quantized($0.size.width) } action: { screenWidth = $0 }
            // Decision 1840: apart from the safe area and the keyboard, so that
            // typing in a panel beside the map does not turn an iPad's layout
            // into a phone's.
            .background {
                Color.clear
                    .onGeometryChange(for: CGSize.self) { Self.quantized($0.size) } action: { stageSize = $0 }
                    .ignoresSafeArea()
            }
            .overlay { Stage(host: self, now: now) }
            .modifier(SceneFeed(host: self))
            .modifier(MarkWatches(host: self))
            .modifier(FollowWatches(host: self))
            .modifier(VisitWatches(host: self, showsIn3DGestureHint: now.showsIn3DGestureHint, ambient: now.ambient))
            .modifier(OwnSheets(host: self, language: now.language))
            .modifier(Management(host: self, stage: now.stage))
    }

    /// What the layers read, worked out once each time ``body`` runs.
    /// Decision 2361: nothing here changes with the clock alone. What does
    /// (the train followed's display, the building preview) is read by the
    /// layer that shows it, so a tick runs neither ``body`` nor the others.
    private struct Moment {
        let language: DisplayLanguage
        let stage: MapStage
        let driving: ManualDrive.Reading.Phase?
        /// Set by ``barsLayer(_:)`` for the two bars; `nil` elsewhere.
        var driver: Map3DDriverHUD?
        let ambient: AmbientScreen?
        let activeBuilding: (card: Map3DBuildingCard?, revision: UInt64)
        let effectiveShowsUnderground: Bool
        let showsMiniMap: Bool
        let own: MapStageHUD.OwnControls
        let opensOverview: Bool
        let showsIn3DGestureHint: Bool
    }

    private var moment: Moment {
        let language = DisplayLanguage.app
        let stage = self.stage
        let driving = session.manualDrivePhase
        let ambient = ambientScreen?.ambient
        // Decision 2361: with a tool out, told of every change as before:
        // what the tools show is worked out from ``GameSession/world``,
        // which tells nobody under this map.
        if quickBuildTool != nil || showsLineDraft { _ = session.map3DWorld.clock }
        let activeBuilding = activeBuildingState(language: language, ambient: ambient)
        let effectiveShowsUnderground = showsUnderground
            || (quickBuildTool == .track && (session.networkHeight < 0 || session.networkStructure == .tunnel))
        // Decision 1847, amended by 1903: while a vehicle is followed, the
        // corner is clear: the button at the top opens the network overview.
        let hasMiniMap = !Self.screenshotClean
            && !photoMode.isOpen
            && ambient == nil
            && built != nil
            && driving == nil
            && session.tutorial == nil
            && quickBuildTool == nil
            && map3DScreen.panel != .networkOverview
            && discoveryTour == nil
            && activeBuilding.card == nil
            && !showsAircraftCard
            && (miniMap?.hasContent == true)
        let showsMiniMap = hasMiniMap && !session.isFollowingVehicle
        let own = hud.ownControls(isFollowing: session.isFollowingVehicle, isDriving: driving != nil)
        let opensOverview = hasMiniMap && canOpenOverview && own.showsTools
        let showsIn3DGestureHint = Map3DPlayableSettings.shouldShowIn3DGestureHint(
            canManageIn3D: canManage,
            hasSeenGestureHint: hasSeenGestureHint,
            screenshotClean: Self.screenshotClean,
            hasTutorial: session.tutorial != nil,
            isQuickBuilding: quickBuildTool != nil,
            isDrivingOrFollowing: driving != nil || session.isFollowingVehicle,
            hasDiscoveryTour: discoveryTour != nil
        )
        return Moment(
            language: language, stage: stage, driving: driving, ambient: ambient, activeBuilding: activeBuilding,
            effectiveShowsUnderground: effectiveShowsUnderground, showsMiniMap: showsMiniMap, own: own,
            opensOverview: opensOverview, showsIn3DGestureHint: showsIn3DGestureHint
        )
    }

    /// What drives the bars' layout changes, compared as one: each value
    /// had an `.animation` of its own, all with the same animation
    /// (decision 2271).
    private struct LayoutAnimationKey: Equatable {
        let quickBuildTool: Map3DQuickBuildTool?
        let showsLineDraft: Bool
        let showsIn3DGestureHint: Bool
        let followedTrain: TrainID?
        let followsBus: Bool
        let followsCabin: Bool
        let followsFerry: Bool
        let followsAircraft: Bool
        let hasNoDriverPrompt: Bool
        let driving: ManualDrive.Reading.Phase?
        let isTouring: Bool
        let isSpotting: Bool
        let hasSpotterCard: Bool
        let hasAircraftCard: Bool
    }

    // MARK: - The layers (decision 2271)

    /// Everything over the probe that measures the window: one view a
    /// layer, in their order.
    private struct Stage: View {
        let host: Map3DPreviewScreen
        let now: Moment
        var body: some View { host.stageLayers(now) }
    }

    private struct SceneLayer: View {
        let host: Map3DPreviewScreen
        let now: Moment
        var body: some View { host.sceneLayer(now) }
    }

    private struct MarksLayer: View {
        let host: Map3DPreviewScreen
        let now: Moment
        var body: some View { host.marksLayer(now) }
    }

    private struct BarsLayer: View {
        let host: Map3DPreviewScreen
        let now: Moment
        var body: some View { host.barsLayer(now) }
    }

    private struct TopBar: View {
        let host: Map3DPreviewScreen
        let now: Moment
        var body: some View { host.topBar(now) }
    }

    private struct BottomBar: View {
        let host: Map3DPreviewScreen
        let now: Moment
        var body: some View { host.bottomBar(now) }
    }

    private struct TrailingLayer: View {
        let host: Map3DPreviewScreen
        let now: Moment
        var body: some View { host.trailingLayer(now) }
    }

    private struct PhotoLayer: View {
        let host: Map3DPreviewScreen
        let now: Moment
        var body: some View { host.photoLayer(now) }
    }

    private struct CurtainLayer: View {
        let host: Map3DPreviewScreen
        let now: Moment
        var body: some View { host.curtainLayer(now) }
    }

    private func stageLayers(_ now: Moment) -> some View {
        ZStack {
            SceneLayer(host: self, now: now)
            MarksLayer(host: self, now: now)
            BarsLayer(host: self, now: now)
            TrailingLayer(host: self, now: now)
            IPadProInputLayer(session: session, input: padInput, language: now.language)
            if IPadProInput.isOffered { IPadNotchFlash(input: padInput) }
            PhotoLayer(host: self, now: now)
            CurtainLayer(host: self, now: now)
        }
        .animation((session.airFlightWindow == nil ? MotionRule.loadingOut : .loadingIn).running(reduceMotion: reduceMotion)?.animation,
                   value: session.airFlightWindow != nil)
        // Decision 987: the map's own controls go as the photo mode's come.
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: photoMode.isOpen)
        // Decision 1615: and a cutaway spot's card comes and goes.
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: photoMode.cutawayCard)
    }

    private func sceneLayer(_ now: Moment) -> some View {
        SceneView(host: self, now: now)
            .ignoresSafeArea()
            .modifier(Map3DViewVoiceOver(currentPlace: currentPlace, language: now.language))
            .accessibilityIdentifier("map3D.view")
    }

    /// The 3D view apart from its modifiers: it holds the world, some
    /// 17 KB, which each of them would copy in one stack frame.
    private struct SceneView: View {
        let host: Map3DPreviewScreen
        let now: Moment
        var body: some View { host.sceneView(now) }
    }

    private func sceneView(_ now: Moment) -> some View {
        let language = now.language
        let ambient = now.ambient
        let activeBuilding = now.activeBuilding
        let activePreview = activeBuildPreview(ambient: ambient)
        let effectiveShowsUnderground = now.effectiveShowsUnderground
        // Once: each read is some 17 KB more of this function's stack frame.
        let world = session.map3DWorld
        return Map3DView(built: built, sceneVersion: sceneVersion, lighting: Map3DLighting(at: world.clock.now, place: Map3DSunPlace(world: world)),
                  weather: Map3DWeather(world: world), rain: Map3DRain(world: world),
                  feed: feed, trainLabels: trainLabels,
                  start: handedOver, openedAt: openedAt, resumes: resumes, pinchedOut: pointAtOverview, unavailable: unavailable, compass: compass, currentPlace: currentPlace, edgeLabels: edgeLabels, miniMapCamera: miniMapCamera, cameraLink: cameraLink, quality: quality.drawn,
                  follow: followed(ambient: ambient), sight: lookedAtSight(ambient: ambient)?.id,
                  departure: departure, world: world, railways: session.railways, placeNames: session.placeNames, language: language, modelsReady: modelsReady,
                  stationTag: stationTag, airportMarks: airportMarks, alertBubbles: alertBubbles, transitMarks: transitMarks, showsUnderground: effectiveShowsUnderground,
                  showsClayOverview: showsClayOverview,
                  showsCabInterior: showsCabInterior,
                  isCoveredBySheet: isCoveredBySheet, isHidden: isHiddenByFullScreenCover, isGamePaused: world.clock.isPaused,
                  framingShift: framingShift,
                  buildingWireframe: activeBuilding.card?.wireframe,
                  buildingWireframeRevision: activeBuilding.revision,
                  buildPreview: activePreview.mesh,
                  buildPreviewRevision: activePreview.revision,
                  onTap: mapTap(ambient: ambient), drawing: mapDrawing, tapsWhileFollowing: photoMode.isOpen,
                  manualDriveSpeedKMH: { [weak session = self.session] in session?.manualDriveLiveSpeedKMH },
                  onCameraGesture: {
                      if !hasSeenGestureHint, canManage, session.tutorial == nil, built != nil {
                          hasSeenGestureHint = true
                      }
                  },
                  onStats: { statsState.update($0) },
                  input: padInput, inputHost: inputHost(ambient: ambient, isDriving: now.driving != nil))
    }

    private func marksLayer(_ now: Moment) -> some View {
        let language = now.language
        let driving = now.driving
        let ambient = now.ambient
        let activeBuilding = now.activeBuilding
        let showsMiniMap = now.showsMiniMap
        let opensOverview = now.opensOverview
        let showsIn3DGestureHint = now.showsIn3DGestureHint
        return Map3DOverlaysStack(
            session: session,
            language: language,
            photoModeOpen: photoMode.isOpen,
            ambientActive: ambient != nil,
            screenshotClean: Self.screenshotClean,
            driving: driving != nil,
            canManageIn3D: canManage,
            isQuickBuilding: quickBuildTool != nil,
            picksStations: showsLineDraft || quickBuildTool == .train,
            dockDepth: bottomBarDepth,
            foldedAlertLeading: hud.miniMapLeads && (showsMiniMap || opensOverview) && !showsIn3DGestureHint ? (miniMapWidth > 0 ? miniMapWidth : 96) + 8 : 0,
            foldedAlertBottom: (hud.mode == .portraitPhone && showsDock ? (unfoldedTool == nil ? 64 : 116) : 0)
                + (showsStationMaster && hud.mode != .wide ? StationMasterCorner.standingHeight + 8 : 0),
            coverTrailing: coverTrailing,
            canOpenAirports: openAirports != nil,
            builtReady: built != nil,
            modelsReady: modelsReady,
            trainLabels: trainLabels,
            airportMarks: airportMarks,
            alertBubbles: alertBubbles,
            transitMarks: transitMarks,
            stationTag: stationTag,
            edgeLabels: edgeLabels,
            showsAheadAtEdge: MapStageHUD.aheadLabelPlace(
                hasCompanyBar: showsCompanyBar,
                middleIsTaken: verticalSizeClass == .compact && showsAircraftCard,
                showsMessage: false
            ) == .topEdge,
            // Decision 1848: the building the remove tool picked has its
            // wireframe on the map and its words in the building bar.
            activeBuilding: quickBuildTool == .remove || quickBuildTool == .sell ? nil : activeBuilding.card,
            onTapTrain: followTappedTrain,
            onTapTrainCab: { train in
                followView = .cab
                followTappedTrain(train)
            },
            onOpenAirports: { openTourismIn3D(focus: nil) },
            onSelectAlert: respondToAlertIn3D,
            onSelectTransitMark: selectTransitMark,
            onOpenStation: openStationIn3D,
            onEditBusRoute: { routeID in
                buildingCard = nil
                session.editBusRoute(routeID)
            },
            onOpenLinkedStation: { stationID in
                buildingCard = nil
                session.selectStation(stationID)
                openStationIn3D(rename: false)
            },
            onDismissBuilding: { buildingCard = nil }
        )
    }

    private func barsLayer(_ now: Moment) -> some View {
        // Decision 1903: two layers, each held to its own edge. As one
        // column they pushed each other: on a phone on its side what
        // stood at the bottom was higher than the room left, so the top
        // row was cut off by the screen's edge and moved with every card
        // that came or went. `minHeight: 0` keeps a layer the screen's
        // height even when what is in it is higher; the padding and the
        // rest below are each layer's own.
        // Decision 2361: the train followed's display is worked out here,
        // once for both.
        var now = now
        now.driver = now.driving == nil ? driver : nil
        return Group {
            TopBar(host: self, now: now)
            BottomBar(host: self, now: now)
        }
        // Decision 388: on the 2D map's lines (``HUDMargins``), not the
        // 16 points of a plain padding, so nothing jumps between them.
        .padding(CGFloat(HUDMargins.edge))
        .padding(reservedInsets)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: LayoutAnimationKey(
            quickBuildTool: quickBuildTool,
            showsLineDraft: showsLineDraft,
            showsIn3DGestureHint: now.showsIn3DGestureHint,
            followedTrain: session.followedTrain?.id,
            followsBus: session.busFollowBar != nil,
            followsCabin: session.cabinFollowBar != nil,
            followsFerry: session.ferryFollowBar != nil,
            followsAircraft: session.aircraftFollowBar != nil,
            hasNoDriverPrompt: now.driver?.prompt == nil,
            driving: now.driving,
            isTouring: discoveryTour != nil,
            isSpotting: spotterTV.isActive,
            hasSpotterCard: spotterTVCard != nil,
            hasAircraftCard: tappedAircraftCard != nil
        ))
        .ambientHidden(now.ambient != nil)
        // Decision 987: not there at all while the photo mode is open.
        .putAway(photoMode.isOpen)
    }

    private func topBar(_ now: Moment) -> some View {
        let language = now.language
        let stage = now.stage
        let driving = now.driving
        let driver = now.driver
        let own = now.own
        let opensOverview = now.opensOverview
        return Map3DTopBarStack(
            session: session,
            language: language,
            verticalSizeClass: verticalSizeClass,
            driving: driving != nil,
            driver: driver,
            hud: hud,
            mapWidth: screenWidth,
            // Decision 1840: in the dock's camera row while it shows.
            // Decision 2303: nor while building, where they pushed what
            // stands under this row into the building bar.
            showsLookButtons: MapStageHUD.cornerHasLookButtons(
                offersThem: showsLookButtons, showsDock: showsDock, isBuilding: quickBuildTool != nil
            ),
            showsMessages: quickBuildTool == nil,
            joinsClockToSpeed: own.joinsClockToSpeed,
            foldsClock: hud.mode == .landscapePhone && besidePanel != nil,
            coverTrailing: coverTrailing,
            showsAircraftCard: showsAircraftCard,
            screenshotClean: Self.screenshotClean,
            compass: compass,
            currentPlace: currentPlace,
            edgeLabels: edgeLabels,
            stats: statsState,
            followView: $followView,
            reduceMotion: reduceMotion,
            placeButtons: { placeButtons(language: language, stage: stage, isDriving: driving != nil, showsTools: own.showsTools, lightsOverview: !opensOverview) },
            lookButtons: { lookButtons(language: language) },
            aircraftCard: { aircraftCard(language: language) },
            companyBar: { companyBar },
            takePhoto: takePhoto,
            onClockDepth: { clockDepth = $0 }
        )
        // Decision 2303: the finances its message leads to open here.
        .environment(map3DScreen)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
    }

    private func bottomBar(_ now: Moment) -> some View {
        let language = now.language
        let driving = now.driving
        let driver = now.driver
        let showsMiniMap = now.showsMiniMap
        let opensOverview = now.opensOverview
        let showsIn3DGestureHint = now.showsIn3DGestureHint
        return Map3DBottomBarStack(
            session: session,
            language: language,
            hud: hud,
            verticalSizeClass: verticalSizeClass,
            driving: driving != nil,
            driver: driver,
            looksAtStop: looksAtStop,
            showsAircraftCard: showsAircraftCard,
            screenshotClean: Self.screenshotClean,
            canManageIn3D: canManage,
            showsIn3DGestureHint: showsIn3DGestureHint,
            stationMaster: stationMaster(isShown: showsStationMaster),
            quickBuildTool: quickBuildTool,
            buildsInTwoRows: buildsInTwoRows,
            mapWidth: screenWidth,
            showsLineDraft: showsLineDraft,
            discoveryTour: discoveryTour,
            cameraSpots: cameraSpots,
            miniMap: showsMiniMap ? miniMap : nil,
            miniMapCamera: miniMapCamera,
            openOverview: opensOverview ? { openOverview() } : nil,
            overview: overview,
            followView: $followView,
            trainView: $followView[leavingCabTo: outsideCab],
            windowSeats: windowSeats,
            windowSights: windowSights,
            reduceMotion: reduceMotion,
            santaDrone: feed.santaDrone,
            takeSantaReins: takeSantaReins,
            aircraftCard: { aircraftCard(language: language) },
            dock: { dock(language: language) },
            takePhoto: takePhoto,
            openPhotoMode: openPhotoMode,
            stopSpotterTV: { stopSpotterTV(stopFollow: false) },
            stepDiscoveryTour: { stepDiscoveryTour(forward: $0, language: language) },
            bookmarkCurrentSpot: { frame in
                if let spot = discoveryTour?.currentSpot {
                    saveCameraSpot(spot.cameraSpot(in: frame, language: language))
                }
            },
            closeTour: { discoveryTour = nil },
            dismissGestureHint: { hasSeenGestureHint = true },
            startQuickBuild: enterQuickBuild,
            closeQuickBuild: exitQuickBuild,
            openLandMap: openLandMap,
            makeBuiltLine: makeBuiltLine,
            openLines: { map3DScreen.panel = .lines },
            confirmLineDraft: {
                // Its card comes over the map (``GameSessionSheets``);
                // a line made at once opens in the lines panel.
                if session.confirmLineDraftOnMap3D() { map3DScreen.panel = .lines }
            },
            onMiniMapTap: { jumpMiniMap(to: $0, animated: true) },
            onMiniMapDrag: { jumpMiniMap(to: $0, animated: false) },
            onMiniMapWidth: { miniMapWidth = $0 }
        )
        // Decision 1859: what a tool's options open opens here.
        .environment(map3DScreen)
        .padding(.trailing, coverTrailing)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .bottom)
    }

    private func trailingLayer(_ now: Moment) -> some View {
        let language = now.language
        let ambient = now.ambient
        // Decision 1840 (UI-B): what stands down the trailing edge: a
        // panel beside the map, and a phone's column of tools.
        return Map3DTrailingStack(
            panel: besidePanel,
            panelWidth: sidePanelWidth,
            topDepth: clockDepth,
            showsColumn: showsDock && hud.toolsInColumn,
            reduceMotion: reduceMotion,
            panelContent: { panelContent($0) },
            column: { dock(language: language) }
        )
        .padding(CGFloat(HUDMargins.edge))
        .padding(reservedInsets)
        .ambientHidden(ambient != nil)
        .putAway(photoMode.isOpen)
    }

    @ViewBuilder
    private func photoLayer(_ now: Moment) -> some View {
        let language = now.language
        let ambient = now.ambient
        if photoMode.isOpen, ambient == nil {
            Map3DPhotoBar(state: photoMode, session: session, isReady: scene != nil,
                          savedSpotCount: cameraSpots.count,
                          canTrackside: session.followedTrain != nil && session.manualDrivePhase == nil,
                          go: goToPhotoSpot,
                          openSpots: openCameraSpots, shoot: shootPhoto, close: closePhotoMode,
                          trackside: tracksideCamera, chooseLens: choosePhotoLens,
                          chooseStyle: choosePhotoStyle, rotateIsometric: rotatePhotoIsometric,
                          toggleCutaway: togglePhotoCutaway,
                          showsClayOverview: showsClayOverview,
                          toggleClayOverview: { showsClayOverview.toggle() },
                          findPostcard: postcardFinder)
        }
        // Decision 1615: the card of a spot tapped inside an open
        // cutaway building, over the photo mode's buttons or alone.
        if photoMode.isOpen, ambient == nil, let card = photoMode.cutawayCard {
            Map3DCutawayCardOverlay(card: card, language: language, close: closeCutawayCard)
                .padding(CGFloat(HUDMargins.edge))
                .padding(reservedInsets)
                .transition(.card(from: .top, reduceMotion: reduceMotion))
        }
    }

    @ViewBuilder
    private func curtainLayer(_ now: Moment) -> some View {
        let language = now.language
        let ambient = now.ambient
        // Decision 414: the idle mode's veil and caption, and its tap.
        if ambient != nil, let ambientScreen, let endAmbient {
            AmbientCurtain(screen: ambientScreen, language: language, end: endAmbient)
        }
        // Decision 771 (AIR-A4): a company route's aircraft followed to
        // its cruise's start goes on here, over the 3D map.
        if let window = session.airFlightWindow, ambient == nil {
            Map3DFlightWindow(window: window, session: session) {
                // The camera back over the airport the flight left.
                // Decision 1348: exit trackside steering so the flight back
                // to the airport is not overwritten.
                session.closeAirFlightWindow()
                photoMode.stopTrackside()
                guard let scene, let view = cameraLink.view else { return }
                let world = session.map3DWorld, leg = window.leg
                view.fly(reduceMotion: reduceMotion) { camera in
                    AirFlightWindow.cameraBack(over: leg, in: world, scene: scene, from: camera)
                }
            }
            .transition(.opacity)
        }
    }

    // MARK: - The watches and sheets (decision 2271)

    // Applied in this order, each with at most eight modifiers.

    private struct SceneFeed: ViewModifier {
        let host: Map3DPreviewScreen
        func body(content: Content) -> some View { host.sceneFeed(content) }
    }

    private struct MarkWatches: ViewModifier {
        let host: Map3DPreviewScreen
        func body(content: Content) -> some View { host.markWatches(content) }
    }

    private struct FollowWatches: ViewModifier {
        let host: Map3DPreviewScreen
        func body(content: Content) -> some View { host.followWatches(content) }
    }

    private struct VisitWatches: ViewModifier {
        let host: Map3DPreviewScreen
        let showsIn3DGestureHint: Bool
        let ambient: AmbientScreen?
        func body(content: Content) -> some View { host.visitWatches(content, showsIn3DGestureHint: showsIn3DGestureHint, ambient: ambient) }
    }

    private struct OwnSheets: ViewModifier {
        let host: Map3DPreviewScreen
        let language: DisplayLanguage
        func body(content: Content) -> some View { host.ownSheets(content, language: language) }
    }

    private struct Management: ViewModifier {
        let host: Map3DPreviewScreen
        let stage: MapStage
        func body(content: Content) -> some View { host.management(content, stage: stage) }
    }

    /// The scene, its models and what moves in it, kept up with the game.
    private func sceneFeed(_ content: some View) -> some View {
        content
            // Decision 2074: heard here, so a paused game's map is built again too.
            .onReceive(NotificationCenter.default.publisher(for: TaiwanOverlayPackStore.changed).receive(on: DispatchQueue.main)) { _ in
                taiwanOverlayNews &+= 1
            }
            .task(id: MiniMapWorldKey(world: session.map3DWorld, commandRevision: session.commandRevision)) {
                let world = session.map3DWorld
                guard let builtMiniMap = await MiniMap.build(world: world), !Task.isCancelled else { return }
                miniMap = builtMiniMap
                overview.map = builtMiniMap
            }
            .task(id: Map3DSceneKey(world: session.map3DWorld, hasHeights: session.heights != nil, hasRailways: session.railways != nil, focus: focus, palette: scenePalette, facades: Map3DQuality.scenesKeepFacades, vintageLines: session.vintageLineIDs, mapPackChanges: MapPackDownloads.changes, taiwanOverlayChanges: taiwanOverlayChanges).pinningWeek(to: quickBuildTool != nil ? built?.key : nil)) {
                let made = await Map3DSceneCache.shared.scene(for: session, focus: focus, palette: scenePalette, base: built, pinWeek: quickBuildTool != nil)
                // A newer world or the heights file started another build: a
                // cancelled one may finish after it and must not replace it.
                // Decision 1451: a first build cancelled unbuilt brings none.
                guard !Task.isCancelled, let built = made else { return }
                if self.built == nil || built.buildNumber == nil || self.built?.buildNumber != built.buildNumber {
                    self.built = built
                    sceneVersion &+= 1
                }
            }
            .task(id: FrameTimeRecorder.memoryTier.keepsSceneBuilt || built != nil) {
                // Decision 1678: on a device of little memory, not until the
                // first scene is built: made beside it (on every core, some
                // 290 MB on a build's first launch) they came at the scene's
                // own peak. Until they are ready the trains are drawn as boxes
                // (decision 546). Elsewhere at once, as before.
                guard FrameTimeRecorder.memoryTier.keepsSceneBuilt || built != nil else { return }
                // K1-1, K2-4: the train models (and their baked shade), made
                // once on another thread, as the train showcase makes them;
                // decision 546: often made already, after the game opened.
                // Decision 608: how long the 3D map waits for them (made ahead,
                // then put on the GPU here), in a UI test's trace.
                let asked = ContinuousClock.now
                await Map3DTrainModels.shared.make()
                let waited = asked.duration(to: .now)
                UITestTrace.action("map3D.models ready after \(waited.components.seconds * 1000 + waited.components.attoseconds / 1_000_000_000_000_000) ms")
                modelsReady = true
            }
            // Decision 379 續四: once a step's glide stops going on, with the
            // heights and labels of the world it glides to.
            .onChange(of: session.glideKey, initial: true) { _, key in
                guard !key.goesOn else { return }
                feed.update(session: session, palette: scenePalette)
            }
            // Decision 795: a line put in the Christmas livery, or out of it,
            // at once, paused too. Decision 2173: and the opening livery.
            .onChange(of: [session.christmasLiveryLines, session.openingLiveryLines]) { _, _ in
                feed.update(session: session, palette: scenePalette)
            }
            // Decision 983: and a line's trains repainted.
            .onChange(of: session.trainPaintChosen) { _, _ in
                feed.update(session: session, palette: scenePalette)
            }
            .onChange(of: session.realClockKey, initial: true) { _, key in
                // CABVIEW-2 (decision 379 續三): over the game loop's whole
                // step, as the trains do. Decision 661: and taken when a step
                // ends early with the clock where its last tick left it.
                guard !key.goesOn else { return }
                // Decision 339: the real trains glide with the game clock.
                feed.updateRealClock(world: session.map3DWorld, shown: showsRealTrains,
                                     glides: !session.map3DWorld.clock.isPaused && !reduceMotion)
                // Decision 400, 10i-6: and the player's buses with it.
                feed.updateBuses(world: session.map3DWorld, palette: scenePalette, roads: session.busRoads, glides: !session.map3DWorld.clock.isPaused && !reduceMotion)
            }
    }

    /// The marks on the map, and what another screen asks this one to show.
    private func markWatches(_ content: some View) -> some View {
        content
            // Decision 517 續: a station picked on the 2D map keeps its tag here,
            // once the scene is up to stand it on.
            .onChange(of: sceneVersion) { _, _ in
                refreshAlertAnchors()
                refreshTransitAnchors()
                syncPhotoModeTrackside()
                guard canManage, stationTag.station == nil, let id = session.selectedStationID,
                      let scene, let camera = cameraLink.camera else { return }
                let space = Map3DPick.Space(scene: scene)
                stationTag.show(id, at: Map3DTap.anchor(of: id, in: session.map3DWorld, space: space, ground: Map3DPick.ground(of: scene, world: session.map3DWorld)),
                                seenBy: camera)
            }
            // Playable 3D (Steps 1 & 2): keep 3D alert anchors & unified transit stop pins synced.
            .onChange(of: session.mapBubbles, initial: true) { _, _ in
                refreshAlertAnchors()
            }
            .onChange(of: transitAnchorsKey, initial: true) { _, _ in
                refreshTransitAnchors()
            }
            // A tool a panel over this map chose (the station's bus route, the
            // lines panel's Go to Build) opens in the building bar here.
            .modifier(Map3DToolWatch(session: session, quickToolChanged: quickToolChanged) {
                // Decision 1859: a cabin, a bus or a boat followed from a tool's
                // options is watched, not built round: building ends.
                if quickBuildTool != nil { exitQuickBuild() }
            })
            // Decision 1848: a new line started anywhere over this map (the
            // station's own page too) is picked on it.
            .onChange(of: session.isPickingLineStops) { _, picking in
                guard picking, session.tutorial == nil, canManage else { return }
                clearForBuilding()
            }
            // Playable 3D (Step 1): "Show in 3D" / "Follow a Bus" triggered from a
            // sheet opened over 3D stays right here and flies the live 3D camera.
            .onChange(of: map3DScreen.map3DDeparture) { _, nextDeparture in
                guard let nextDeparture else { return }
                map3DScreen.map3DDeparture = nil
                map3DScreen.showsMap3D = false
                map3DScreen.panel = nil
                photoMode.stopTrackside()
                guard let scene, let view = cameraLink.view else { return }
                view.ringed = nextDeparture.train
                let world = session.map3DWorld
                view.fly(reduceMotion: reduceMotion) { camera in
                    nextDeparture.camera(in: world, scene: scene, from: camera)
                }
            }
            .onChange(of: departure) { _, nextDeparture in
                if nextDeparture != nil { photoMode.stopTrackside() }
            }
            .onChange(of: map3DScreen.showsMap3D) { _, wants3D in
                guard wants3D else { return }
                map3DScreen.showsMap3D = false
                map3DScreen.panel = nil
            }
    }

    /// What the camera follows.
    private func followWatches(_ content: some View) -> some View {
        content
            // Decision 606 (IDLEREAL): a real train the idle mode follows that
            // this map cannot find (in a tunnel, past the scene) for a while
            // is passed over.
            .task(id: ambientScreen?.ambient?.realTrain) { await watchRealTrain() }
            // AIRPORT-TV-SPOTTER: auto-rotate through active landing, taking-off
            // and taxiing flights while Spotter TV mode is active.
            .task(id: spotterTV.isActive) {
                guard spotterTV.isActive else { return }
                while !Task.isCancelled, spotterTV.isActive {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, spotterTV.isActive else { break }
                    stepSpotterTV(by: 1, language: DisplayLanguage.app)
                }
            }
            // AIRPORT-TV-SPOTTER: record any followed aircraft livery sighting and
            // keep the Spotter TV corner card synced with live phase changes.
            .onChange(of: session.aircraftFollowBar) { _, facts in
                guard let state = facts?.state else { return }
                let result = AirSpotterStore.record(state)
                if spotterTV.isActive, spotterTV.currentFlight == state.flight {
                    let keepNew = result.isNew || (spotterTVCard?.state.flight == state.flight && spotterTVCard?.isNewSighting == true)
                    spotterTVCard = AircraftFlightCard.make(
                        from: state,
                        in: session.map3DWorld,
                        language: DisplayLanguage.app,
                        isNewSighting: keepNew,
                        spottedCount: result.collection.count
                    )
                }
            }
            .modifier(Map3DSkyFollowWatch(session: session, santaDrone: feed.santaDrone, photoModeOpen: photoMode.isOpen, letGo: comeDownToTheMap))
#if DEBUG
            .task { await followAircraftForScreenshot() }
            .task(id: built != nil) {
                guard built != nil,
                      !triggeredMonthEndForUITest,
                      sheetHost != nil,
                      ProcessInfo.processInfo.arguments.contains("-ui-test-3d-month-end")
                else { return }
                triggeredMonthEndForUITest = true
                session.triggerMonthEndReportForUITest()
            }
#endif
            .onChange(of: showsRealTrains) { _, shown in
                feed.updateRealClock(world: session.map3DWorld, shown: shown, glides: !session.map3DWorld.clock.isPaused && !reduceMotion)
            }
            // Decision 1340: the trackside camera's spot is in the scene's metres.
            .onChange(of: scene.map { [$0.originX, $0.originY] }) { _, _ in relockTrackside() }
    }

    /// The map opening and closing, and what lasts for a visit.
    private func visitWatches(_ content: some View, showsIn3DGestureHint: Bool, ambient: AmbientScreen?) -> some View {
        content
            // Decision 710: a run that stops is looked at from beside for a
            // while, then the camera goes back by itself.
            // Decision 2500: a stop left opens its next doors as ever, and a
            // train given back has its own lights again.
            .task(id: session.manualDrivePhase) {
                switch session.manualDrivePhase {
                case .driving?: feed.cab.leaveStop()
                case nil: feed.cab = CabSwitches()
                case .waiting?, .over?: break
                }
                looksAtStop = session.manualDrivePhase == .over
                guard looksAtStop else { return }
                try? await Task.sleep(for: .seconds(ManualDrive.StopLook.seconds))
                if !Task.isCancelled { looksAtStop = false }
            }
            // Decision 1782: auto-dismiss the first-visit in-3D gesture hint after
            // 8 seconds once the 3D map is on screen if the player hasn't gestured yet.
            .task(id: showsIn3DGestureHint && ambient == nil && !photoMode.isOpen && built != nil) {
                guard showsIn3DGestureHint, ambient == nil, !photoMode.isOpen, built != nil else { return }
                try? await Task.sleep(for: .seconds(Map3DPlayableSettings.gestureHintAutoDismissSeconds))
                if !Task.isCancelled, !hasSeenGestureHint {
                    hasSeenGestureHint = true
                }
            }
            // Decision 360: following a train here runs at 10× at most, and
            // closing gives the 2D map its speed back.
            .onAppear {
                sheetHost?.note3DOpenChanged(true)
                session.setMap3DOpen(true)
                // Decision 1848: a line begun before goes on being picked here,
                // unless this opened to follow a train.
                if canManage, session.tutorial == nil, !session.lineDraft.isEmpty,
                   departure == nil, !session.isFollowingVehicle {
                    session.startPickingLineStops(announces: false)
                }
                FrameTimeRecorder.shared.show3D(true)
                let audio = audio
                feed.garbageTruckSound = { [weak audio] sound in audio?.setGarbageTruck(sound) }
                feed.sleighBells = { [weak audio] sound in audio?.setSleighBells(sound) }
                let session = session
                let photoMode = photoMode
                cameraLink.onViewChanged = { [weak session] newView in
                    guard let session else { return }
                    photoMode.sync(with: newView, in: session.map3DWorld)
                }
                feed.manualDrive = { [weak session] now in session?.stepManualDrive(at: now) }
                feed.onPassingTrain = { [weak session] in session?.playSound?(.passingTrain) }
                feed.nearbyStationAmbience = { [weak session] ambience in session?.nearbyStationAmbience = ambience }
                // Decision 1615: the cutaway buildings open as the photo mode says.
                feed.cutawayProgress = { [weak photoMode] time in
                    photoMode?.cutawayProgress(at: time, reduceMotion: UIAccessibility.isReduceMotionEnabled) ?? 0
                }
                session.isCabView = isInCabView
                session.cabAnnouncerEnabled = cabAnnouncerEnabled
                session.cabFollowView = activeTrainFollowView
                // Decision 702: what the aircraft followed is doing, and when
                // it can no longer be followed.
                feed.aircraftChanged = { [weak session] state, flight in session?.noteFollowedAircraft(state, of: flight) }
                currentPlace.onFocusChange = { [weak session] worldX, worldY, place, time in
                    session?.updateMusicMoodFocus(worldX: worldX, worldY: worldY, place: place, at: time)
                }
                refreshCameraSpots()
            }
            .onChange(of: isInCabView, initial: true) { _, inCab in
                session.isCabView = inCab
            }
            .onChange(of: activeTrainFollowView, initial: true) { _, follow in
                session.cabFollowView = follow
            }
            .onChange(of: followView) { old, new in
                outsideCab = Map3DFollow.View.wayOutOfCab(kept: outsideCab, from: old, to: new)
            }
            .onChange(of: cabAnnouncerEnabled, initial: true) { _, enabled in
                session.cabAnnouncerEnabled = enabled
            }
            .onDisappear {
                if quickBuildTool != nil {
                    quickBuildTool = nil
                    session.leaveMap3DTool()
                }
                // Decision 1848: the 2D map's taps are its tools' again; the
                // draft stays, on that map and for the next time here.
                if session.tutorial == nil { session.stopPickingLineStops() }
                stopSpotterTV(stopFollow: false)
                tappedAircraftCard = nil
                // Decision 987: a train the photo mode followed is let go.
                // Decision 1598: the camera goes back as the mode found it.
                cameraLink.onViewChanged = nil
                if photoMode.close(giving: .whole) { session.stopFollowingTrain() }
                session.endManualDrive()
                session.setMap3DOpen(false)
                FrameTimeRecorder.shared.show3D(false)
                // Decision 460: a device of little memory does not keep the
                // scene once the 3D map closes.
                if !FrameTimeRecorder.memoryTier.keepsSceneBuilt { Map3DSceneCache.shared.clear() }
                feed.garbageTruckSound = nil
                audio?.setGarbageTruck(nil)
                feed.sleighBells = nil
                audio?.setSleighBells(nil)
                feed.onPassingTrain = nil
                feed.nearbyStationAmbience = nil
                feed.cutawayProgress = nil
                session.nearbyStationAmbience = nil
                session.isCabView = false
                session.cabFollowView = nil
            }
    }

    /// The sheets over the map, and the banners.
    private func ownSheets(_ content: some View, language: DisplayLanguage) -> some View {
        content
            .sheet(item: $photo.snapshot, onDismiss: {
                isSnapshotPresented = photo.snapshot != nil
            }) { snapshot in
                Map3DSnapshotSheet(snapshot: snapshot, language: language)
                    .onAppear { isSnapshotPresented = true }
            }
            .sheet(isPresented: $showsCameraSpots, onDismiss: {
                isCameraSpotsPresented = showsCameraSpots
            }) {
                CameraSpotsSheet(
                    spots: cameraSpots,
                    suggestedName: suggestedCameraSpotName(language: language),
                    canSaveCurrent: scene != nil && cameraLink.camera != nil,
                    world: session.map3DWorld,
                    railways: session.railways,
                    language: language,
                    onSaveCurrent: { saveCurrentCameraSpot(language: language) },
                    onSaveSpot: saveCameraSpot,
                    onJump: jumpToCameraSpot,
                    onRename: renameCameraSpot,
                    onDelete: deleteCameraSpot,
                    onStartTour: { tour in
                        discoveryTour = tour
                    }
                )
                .onAppear { isCameraSpotsPresented = true }
            }
            .modifier(SeatPickerSheets(session: session, seats: windowSeats))
            .modifier(ManualDriveChallengeSheets(session: session))
            // Playable 3D (Step 1): present management sheets directly over 3D so
            // dismissing drops the player right back at their exact 3D viewpoint.
            // Decision 1833 (UI-A): when an in-3D panel is open it becomes the sole
            // `SheetHost.in3DPanel` for session cards (offers, confirmations,
            // reports), handing back to `.scene3D` only after `onDismiss`.
            // Decision 1840: the panels used with the map stand beside it where
            // there is room (``MapStageHUD/standsBeside(_:)``), not in the sheet.
            .sheet(item: sheetPanel, onDismiss: {
                let stillHasPanel = sheetPanel.wrappedValue != nil
                isIn3DPanelPresented = stillHasPanel
                sheetHost?.hostContainerDidDismiss(.in3DPanel, is3DOpen: true, hasIn3DPanel: stillHasPanel)
            }) { panel in
                in3DPanelSheet(panel)
                    .onAppear {
                        isIn3DPanelPresented = true
                        sheetHost?.noteIn3DPanelOpened()
                    }
                    .modifier(GameSessionSheets(
                        session: session,
                        launcher: launcher,
                        coordinator: sheetHost,
                        host: .in3DPanel,
                        blocksAutoReports: sheetPanel.wrappedValue == nil,
                        blocksAllSheets: sheetPanel.wrappedValue == nil,
                        allowsRouteHint: map3DScreen.panel == .lines,
                        openLines: { map3DScreen.panel = .lines },
                        endAmbient: { endAmbient?() }
                    ))
            }
            // Decision 1833 (UI-A): non-blocking train arrival card and top banners
            // over 3D while 3D is open.
            .modifier(GameSessionBanners(
                session: session,
                coordinator: sheetHost,
                host: .scene3D,
                guardrailTopPadding: CGFloat(HUDMargins.edge) + 52,
                openLines: { map3DScreen.panel = .lines },
                openEconomyLoans: {
                    map3DScreen.economyFocus = .loans
                    map3DScreen.panel = .economy
                }
            ))
    }

    /// Running the company from here.
    private func management(_ content: some View, stage: MapStage) -> some View {
        content
            // Decision 1833 (UI-A): single-owner session modal cards over 3D when
            // no in-3D panel or utility sheet is open.
            .modifier(GameSessionSheets(
                session: session,
                launcher: launcher,
                coordinator: sheetHost,
                host: .scene3D,
                // A panel beside the map holds the reports back, as on the 2D
                // map; what the player asked for there still comes up.
                blocksAutoReports: hasLocal3DSheet || map3DScreen.panel != nil,
                blocksAllSheets: hasLocal3DSheet,
                allowsRouteHint: !hasLocal3DSheet && (map3DScreen.panel == nil || map3DScreen.panel == .lines),
                openLines: { map3DScreen.panel = .lines },
                endAmbient: { endAmbient?() }
            ))
            // Decision 1840 (UI-B): what running the company from here needs
            // besides the controls.
            .modifier(Map3DManagement(
                session: session,
                launcher: launcher,
                screen: map3DScreen,
                prompts: menuPrompts,
                // Decision 1866: not for the network overview, which reads this
                // map's own world: the 2D map under it was laid out again each
                // second for nothing.
                showsWorldFigures: (map3DScreen.panel != nil && map3DScreen.panel != .networkOverview) || sheetHost?.coversScene3D == true
                    || quickBuildTool == .train,
                isCoverPresented: $isMenuCoverPresented,
                fly: fly(to:),
                leaveForTutorial: { if let toMap2D { leave(to: toMap2D) } }
            ))
            // Decision 2261: a ride in the train followed fills the passport.
            .modifier(Map3DPassportRideWatch(session: session, stamps: launcher?.stationStamps, view: passportRideView))
            .modifier(Map3DStageWatch(
                stage: stage,
                asOpened: $stageAsOpened,
                isPanelOpen: map3DScreen.panel != nil || hasLocal3DSheet,
                leave: { if let toMap2D { leave(to: toMap2D) } }
            ))
            // Decision 1847: what is picked on the network overview happens here.
            .onChange(of: overview.pick) { _, pick in
                if let pick { show(pick.hit) }
            }
            // Its half sheet leaves the controls above it in reach; what one of
            // them puts up takes the overview's place.
            .onChange(of: showsMenuCover || menuPrompts.isAsking || showsCameraSpots || windowSeats.isChoosing || photo.snapshot != nil) { _, isInterrupted in
                if isInterrupted, sheetPanel.wrappedValue == .networkOverview { map3DScreen.panel = nil }
            }
    }

    // MARK: - The map's buttons

    /// Decision 987: the photo mode and what goes with it, not while the
    /// player drives, follows a vehicle (decision 1903; a train's follow bar
    /// has the photo mode) or a lesson points at the map.
    private var showsLookButtons: Bool {
        session.manualDrivePhase == nil && session.tutorial == nil && !session.isFollowingVehicle
    }

    /// Decision 1866: the map this game is played on, as the settings are now.
    private var stage: MapStage {
        session.mapStage(prefers3D: startIn3D, quality: quality, isAutomatedTest: AutomatedRun.isOn)
    }

    /// The network overview (decision 1866), or on a game played on the 2D
    /// map the way back to it (or Close); and, where there are no five tools,
    /// Build.
    @ViewBuilder
    private func placeButtons(language: DisplayLanguage, stage: MapStage, isDriving: Bool, showsTools: Bool, lightsOverview: Bool) -> some View {
        if stage == .scene3D, canOpenOverview {
            // Not over the driver's view, which has its own way out.
            if !isDriving {
                NetworkOverviewStageButton(
                    language: language,
                    isShort: hud.mode == .portraitPhone || !showsTools,
                    isLow: !showsTools,
                    isOpen: map3DScreen.panel == .networkOverview,
                    lit: lightsOverview ? overview : nil
                ) {
                    if map3DScreen.panel == .networkOverview { map3DScreen.panel = nil } else { openOverview() }
                }
            }
        } else if let toMap2D {
            // Decision 313: the way back to the 2D map, said
            // plainly, where the close button was.
            Button {
                leave(to: toMap2D)
            } label: {
                Label {
                    Text(verbatim: "2D")
                } icon: {
                    Image(systemName: "map")
                }
                .font(.headline)
                .modifier(StageButtonCapsule(isLow: !showsTools))
            }
            .accessibilityLabel(Text(verbatim: language.text("2D Map", "平面地圖")))
            .accessibilityHint(Text(verbatim: language.text("Goes back to the flat map, here.", "回到這裡的平面地圖。")))
            .accessibilityIdentifier("map3D.close")
        } else {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .glassBackground(in: Circle(), interactive: true)
            }
            .accessibilityLabel(Text(verbatim: language.text("Close", "關閉")))
            .accessibilityIdentifier("map3D.close")
    }
    if build != nil, showsTools, MapStageHUD.cornerHasBuild(canManage: canManage, isTutorial: session.tutorial != nil) {
        // The tutorial builds on the 2D map (decision 313). Decision 2303:
        // elsewhere building starts from the five tools' own Build, not a
        // second one here.
        Button(action: leaveToBuild) {
            Label {
                Text(verbatim: language.text("Build", "建設"))
            } icon: {
                Image(systemName: "hammer.fill")
            }
            .font(.headline)
            .padding(.horizontal, 14)
            .frame(minWidth: 44, minHeight: 44)
            .glassBackground(in: Capsule(), interactive: true)
        }
        .accessibilityIdentifier("map3D.build")
    }
    }

    /// The photo mode, the camera spots and the Spotter TV.
    @ViewBuilder
    private func lookButtons(language: DisplayLanguage, sleigh: Bool = true) -> some View {
        Map3DPhotoModeButton(language: language, open: openPhotoMode)
        // Decision 1081 (FUSE-CAMERA-SPOTS): saved camera
        // spots for this map; hidden in clean screenshots.
        if !Self.screenshotClean {
            // Decision 1954: in the winter event, Santa's sleigh to fly.
            if sleigh { Map3DSantaDroneButton(language: language, launch: launchSantaDrone) }
            CameraSpotsButton(
                count: cameraSpots.count,
                language: language,
                accessibilityID: "map3D.cameraSpots",
                open: openCameraSpots
            )
            // Decision 1651 (`YEO-4`): optional Architectural Clay / Transit
            // Overview toggle; hidden in clean screenshots and manual driving.
            Map3DClayOverviewButton(
                isActive: showsClayOverview,
                language: language,
                toggle: { showsClayOverview.toggle() }
            )
            // AIRPORT-TV-SPOTTER: auto-rotating airport spotter TV
            // mode, shown on real-world maps that have airports.
            if !session.map3DWorld.airports.isEmpty {
                Map3DSpotterTVButton(
                    isActive: spotterTV.isActive,
                    language: language,
                    toggle: { toggleSpotterTV(language: language) }
                )
            }
    }
    }

    /// AIRPORT-TV-SPOTTER: whether a flight's card shows, the Spotter TV's
    /// or one tapped on the map.
    private var showsAircraftCard: Bool {
        guard session.manualDrivePhase == nil, !Self.screenshotClean else { return false }
        return spotterTV.isActive || (tappedAircraftCard != nil && !session.isFollowingVehicle)
    }

    /// AIRPORT-TV-SPOTTER: the Spotter TV's card (or its wait), or the card
    /// of a flight tapped on the map.
    @ViewBuilder
    private func aircraftCard(language: DisplayLanguage) -> some View {
        if spotterTV.isActive {
            if let card = spotterTVCard {
                Map3DAircraftFlightCardView(
                    card: card,
                    isSpotterTV: true,
                    language: language,
                    onNextFlight: { advanceSpotterTV(language: language) },
                    onDismiss: { stopSpotterTV(stopFollow: true) }
                )
            } else {
                Map3DSpotterTVWaitingPill(language: language) {
                    stopSpotterTV(stopFollow: true)
                }
            }
        } else if let card = tappedAircraftCard, !session.isFollowingVehicle {
            Map3DAircraftFlightCardView(
                card: card,
                isSpotterTV: false,
                language: language,
                onFollow: { followFromAircraftCard(card) },
                onDismiss: { tappedAircraftCard = nil }
            )
        }
    }

    // MARK: - Camera Spots (Decision 1081, FUSE-CAMERA-SPOTS)

    private var cameraSpotMapKey: String {
        CameraSpotStore.mapKey(for: session.map3DWorld)
    }

    private func refreshCameraSpots() {
        cameraSpots = CameraSpotStore.load(for: cameraSpotMapKey)
    }

    private func openCameraSpots() {
        refreshCameraSpots()
        showsCameraSpots = true
    }

    private func suggestedCameraSpotName(language: DisplayLanguage) -> String {
        let resolvedPlace: CurrentPlaceName?
        if let existing = currentPlace.place {
            resolvedPlace = existing
        } else if let scene, let camera = cameraLink.camera {
            let worldPos = scene.worldPosition(of: camera.target)
            resolvedPlace = CurrentPlaceName.resolve(
                worldX: worldPos.x,
                worldY: worldPos.y,
                world: session.map3DWorld,
                railways: session.railways,
                placeNames: session.placeNames,
                language: language
            )
        } else {
            resolvedPlace = nil
        }
        return CameraSpotStore.defaultName(
            place: resolvedPlace,
            existingCount: cameraSpots.count,
            language: language
        )
    }

    private func saveCurrentCameraSpot(language: DisplayLanguage) {
        guard let scene, let camera = cameraLink.camera else { return }
        let name = suggestedCameraSpotName(language: language)
        let spot = CameraSpot.capture(from: camera, in: scene, name: name)
        saveCameraSpot(spot)
    }

    private func saveCameraSpot(_ spot: CameraSpot) {
        if let updated = CameraSpotStore.addAndSave(spot, for: cameraSpotMapKey) {
            cameraSpots = updated
        }
    }

    private func stepDiscoveryTour(forward: Bool, language: DisplayLanguage) {
        guard var tour = discoveryTour, let frame = RealWorldFrame(world: session.map3DWorld) else { return }
        let target = forward ? tour.next() : tour.previous()
        discoveryTour = tour
        if let target {
            jumpToCameraSpot(target.cameraSpot(in: frame, language: language))
        }
    }

    private func jumpToCameraSpot(_ spot: CameraSpot) {
        guard let scene, let view = cameraLink.view else { return }
        let world = session.map3DWorld
        leavePhotoFollow()
        view.fly(reduceMotion: reduceMotion) { camera in
            spot.camera3D(from: camera, in: scene, world: world)
        }
    }

    /// Decision 1648 (`YEO-2`): moves the 3D camera to `point` tapped or dragged
    /// on the corner minimap, flying smoothly on tap and tracking live on drag.
    private func jumpMiniMap(to point: MiniMap.WorldPoint, animated: Bool) {
        guard let scene, let view = cameraLink.view else { return }
        let ground = view.ground
        let target = cameraTarget(worldX: point.x, worldY: point.y, in: scene)
        view.noteCameraInteraction()
        if animated {
            view.fly(reduceMotion: reduceMotion) { current in
                var goal = current
                goal.target = target
                goal.pitch = nil
                return ground.map { goal.held(over: $0) } ?? goal
            }
        } else {
            view.stopFlyingBack()
            var next = view.camera
            next.target = target
            next.pitch = nil
            if let ground {
                next = next.held(over: ground)
            }
            view.camera = next
            miniMapCamera.update(camera: view.camera, in: scene, at: CACurrentMediaTime(), force: true)
        }
    }

    private func renameCameraSpot(_ spot: CameraSpot, to newName: String) {
        cameraSpots = CameraSpotStore.renameAndSave(id: spot.id, to: newName, for: cameraSpotMapKey)
    }

    private func deleteCameraSpot(_ spot: CameraSpot) {
        cameraSpots = CameraSpotStore.removeAndSave(id: spot.id, for: cameraSpotMapKey)
    }

    /// Decision 403 (續二): the 3D map as drawn next, without the cards
    /// over it, to share as the postcard is shared (decision 215).
    private func takePhoto() {
        guard let view = cameraLink.view else { return }
        let title = session.followedTrain.map(\.name) ?? session.busFollowBar?.routeName ?? session.cabinFollowBar?.name
            ?? session.ferryFollowBar?.name ?? session.aircraftFollowBar?.name
            ?? DisplayLanguage.app.text("3D Map", "3D 地圖")
        let photo = photo
        // A real-world map's data, written on the photo as the postcard
        // writes its credit (decision 215).
        let credit = DataSourceCredits.map3DPhoto(at: session.map3DWorld.geoAnchor, in: DisplayLanguage.app)
        let camera = cameraLink.camera
        view.capture { image in
            guard let image else { return }
            noteOpeningPhoto(from: camera)
            photo.snapshot = Map3DSnapshot(image: Self.credited(image, credit), title: title)
        }
    }

    // MARK: - The photo mode (decision 987)

    /// What a tap on the map does: in the photo mode it puts the mode's
    /// buttons away or brings them back; else decision 517 續's tap, where
    /// stations can be opened. Decision 1615: with the cutaway buildings
    /// open, a tap on a spot inside one opens its card (the same spot again
    /// puts it away), and a tap elsewhere puts a card away first.
    private func mapTap(ambient: AmbientScreen?) -> (@MainActor (Map3DCamera, CGPoint) -> Void)? {
        if ambient != nil { return nil }
        if photoMode.isOpen {
            let photoMode = photoMode
            guard photoMode.showsCutaway, let scene, !scene.cutawayFacilities.isEmpty else {
                return { @MainActor _, _ in photoMode.toggleControls() }
            }
            let session = session, placements = scene.cutawayFacilities
            return { @MainActor camera, point in
                let language = DisplayLanguage.app, eye = camera.eye
                let ray = camera.ray(throughX: Float(point.x), y: Float(point.y))
                if let pick = Map3DCutawayPlacement.pickHotspot(ray: ray, placements: placements.filter { $0.isNear(eye) },
                                                                world: session.map3DWorld, language: language) {
                    photoMode.showCutawayCard(pick, language: language)
                } else if photoMode.cutawayCard != nil {
                    photoMode.closeCutawayCard()
                } else {
                    photoMode.toggleControls()
                }
            }
        }
        if !canManage { return nil }
        return { @MainActor camera, point in tapped(camera, at: point) }
    }

    /// Decision 1954 (SANTA-DRONE): Santa's sleigh called up over the place
    /// looked at, for the player to fly.
    private func launchSantaDrone() {
        guard let scene, let camera = cameraLink.camera, feed.launchSantaDrone(from: camera, in: scene) else { return }
        flySantaDrone()
    }

    /// Decision 1954: the player takes over the sleigh the camera follows.
    private func takeSantaReins() {
        guard let scene, let flight = session.followedAircraftID, feed.takeSantaReins(of: flight, in: scene) else { return }
        flySantaDrone()
    }

    private func flySantaDrone() {
        stopSpotterTV(stopFollow: false)
        tappedAircraftCard = nil
        unfoldedTool = nil
        session.followAircraft(SantaSleighDrone.state)
    }

    /// Decision 1954: let go of high in the air, the camera comes down over
    /// the same place to the map's own view.
    private func comeDownToTheMap() {
        guard let scene, let view = cameraLink.view else { return }
        let ground = Self.ground(of: scene, in: session.map3DWorld)
        view.fly(reduceMotion: reduceMotion) { camera in
            if let down = Map3DAircraft.cameraLettingGo(from: camera, ground: ground(camera.target.x, camera.target.z)) { return down }
            var free = camera
            free.pitch = nil
            free.lens = nil
            return free
        }
    }

    private func openPhotoMode() {
        stopSpotterTV(stopFollow: false)
        tappedAircraftCard = nil
        photoMode.open(language: DisplayLanguage.app, mapView: cameraLink.view)
    }

    /// Goes to the next of `spot`: a train followed, a station or the
    /// skyline flown to (``PhotoSpots``).
    private func goToPhotoSpot(_ spot: PhotoSpot) {
        guard let scene, let view = cameraLink.view else { return }
        let language = DisplayLanguage.app, world = session.map3DWorld
        let near = scene.worldPosition(of: view.camera.target)
        switch spot {
        case .train:
            guard let next = photoMode.tour.nextTrain(among: PhotoSpots.trains(in: world), nearX: near.x, y: near.y) else {
                if let none = spot.none(in: language) { photoMode.say(none, symbol: "exclamationmark.circle.fill") }
                return
            }
            photoMode.stopTrackside()
            photoMode.follows(from: next.view)
            session.followTrain(next.train)
        case .station:
            // Where the camera builds ahead it can go anywhere on the map;
            // elsewhere only as far as the scene reaches.
            let region = Map3DStreaming.streams(world) ? nil : scene.region
            guard let station = photoMode.tour.nextStation(among: PhotoSpots.stations(in: world, within: region), nearX: near.x, y: near.y) else {
                if let none = spot.none(in: language) { photoMode.say(none, symbol: "exclamationmark.circle.fill") }
                return
            }
            leavePhotoFollow()
            // Decision 1598: with the lens chosen, framed the same size.
            let lens = photoMode.look?.lens
            view.fly(reduceMotion: reduceMotion) { camera in
                PhotoSpots.camera(station: station, in: world, scene: scene, from: camera)
                    .map { Self.framed($0, with: lens, ground: Self.ground(of: scene, in: world)) }
            }
        case .skyline:
            let turn = photoMode.tour.nextSkylineTurn()
            leavePhotoFollow()
            let lens = photoMode.look?.lens
            view.fly(reduceMotion: reduceMotion) { camera in
                Self.framed(PhotoSpots.skylineCamera(from: camera, turn: turn, in: world, scene: scene),
                            with: lens, ground: Self.ground(of: scene, in: world))
            }
        case .scenic:
            // Decision 2581: as the stations', the whole map where the
            // camera builds ahead.
            let region = Map3DStreaming.streams(world) ? nil : scene.region
            guard let preset = photoMode.tour.nextScenic(among: PhotoSpots.scenicPresets(in: world, within: region)) else {
                if let none = spot.none(in: language) { photoMode.say(none, symbol: "exclamationmark.circle.fill") }
                return
            }
            leavePhotoFollow()
            let lens = photoMode.look?.lens
            view.fly(reduceMotion: reduceMotion) { camera in
                PhotoSpots.camera(scenic: preset, in: world, scene: scene, from: camera)
                    .map { Self.framed($0, with: lens, ground: Self.ground(of: scene, in: world)) }
            }
            // The light it looks best in lights the picture alone, never the
            // game's clock; left as it is where this day's sun has none.
            let light = preset.suggestedTimeOfDay.photoLookLight
            if let sun = photoMode.sun, light.isAvailable(on: sun) {
                photoMode.choose(light, at: world.clock.now)
            }
            photoMode.say(preset.title(in: language), detail: preset.description(in: language), symbol: Map3DPhotoBar.symbol(of: spot))
        }
    }

    /// Decision 1598: the height of `scene`'s drawn ground at a scene x
    /// and z, what a lens preset keeps the eye over.
    private static func ground(of scene: Map3DScene, in world: GameWorld) -> (_ x: Float, _ z: Float) -> Float {
        { x, z in scene.drawnGround.height(x: x, z: z, world: world) }
    }

    /// Decision 1598: a spot's camera with the lens chosen, framed as the
    /// spot frames it with the map's own (``PhotoLensPreset/camera(framing:ground:)``).
    private static func framed(_ camera: Map3DCamera, with lens: PhotoLensPreset?,
                               ground: (_ x: Float, _ z: Float) -> Float) -> Map3DCamera {
        lens?.camera(framing: camera, ground: ground) ?? camera
    }

    /// Decision 1598: decision 1414's lens chosen in the photo mode.
    private func choosePhotoLens(_ lens: PhotoLensPreset?) {
        guard let scene else { return }
        photoMode.choose(lens, ground: Self.ground(of: scene, in: session.map3DWorld), reduceMotion: reduceMotion)
    }

    /// Decision 1605: switches render style (standard / isometric ink).
    private func choosePhotoStyle(_ style: Map3DPhotoRenderStyle) {
        guard let scene else { return }
        photoMode.choose(style, ground: Self.ground(of: scene, in: session.map3DWorld), reduceMotion: reduceMotion)
    }

    /// Decision 1615: opens or closes the depots' cutaway buildings, and
    /// says so: where none stands near the camera, that there is none.
    private func togglePhotoCutaway() {
        photoMode.toggleCutaway(reduceMotion: reduceMotion)
        guard photoMode.showsCutaway else { return }
        let language = DisplayLanguage.app
        let eye = cameraLink.view?.camera.eye
        if let scene, let eye, scene.cutawayFacilities.contains(where: { $0.isNear(eye) }) {
            photoMode.say(language.text("Tap inside a depot building for its live figures.", "點機廠建築內部，看即時營運數字。"),
                          symbol: "hand.tap.fill")
        } else {
            photoMode.say(language.text("Move near a depot to look inside.", "移近機廠即可查看內部。"),
                          symbol: "exclamationmark.circle.fill")
        }
    }

    private func closeCutawayCard() {
        photoMode.closeCutawayCard()
    }

    /// Decision 1605: rotates the isometric ink view by 45°.
    private func rotatePhotoIsometric() {
        guard let scene else { return }
        photoMode.rotateIsometric(by: 1, ground: Self.ground(of: scene, in: session.map3DWorld), reduceMotion: reduceMotion)
    }

    /// A spot the camera flies to follows nothing: a follow still held
    /// would take the camera back.
    private func leavePhotoFollow() {
        // Decision 1340: nor a trackside camera, which would turn it back.
        photoMode.stopTrackside()
        photoMode.follows(from: nil)
        if session.isFollowingVehicle { session.stopFollowingTrain() }
    }

    /// The map as drawn next, without anything over it, saved to Photos;
    /// where the player has not allowed that, the share sheet instead
    /// (``takePhoto()``).
    private func shootPhoto() {
        guard let view = cameraLink.view else { return }
        let language = DisplayLanguage.app
        let title = session.followedTrain.map(\.name) ?? language.text("3D Map", "3D 地圖")
        let credit = DataSourceCredits.map3DPhoto(at: session.map3DWorld.geoAnchor, in: language)
        let photo = photo, photoMode = photoMode
        let camera = cameraLink.camera
        let postcards = postcards(in: camera.map(photoMode.drawn))
        view.capture { image in
            guard let image else { return }
            noteOpeningPhoto(from: camera)
            let picture = Self.credited(image, credit)
            Map3DPhotoSaver.shared.save(picture) { saved in
                if saved {
                    photoMode.savedPicture(language: language)
                } else {
                    photo.snapshot = Map3DSnapshot(image: picture, title: title)
                }
                keepPostcards(postcards, language: language)
            }
        }
    }

    /// Decision 2322: what tells the photo mode of a postcard near the
    /// camera; `nil` in a game that fills no railway passport.
    private var postcardFinder: Map3DPostcardGuide.Finder? {
        guard let launcher, launcher.fillsRailPassport(session) else { return nil }
        return { camera in await findPostcard(near: camera, launcher: launcher) }
    }

    private func findPostcard(near camera: Map3DCamera, launcher: GameLauncher) async -> RailPassportPhotoEvaluator.Guidance? {
        guard let scene else { return nil }
        launcher.openRailPassport(for: session)
        return await RailPassportPhotoEvaluator.guidance(camera: camera, following: session.followedTrain?.id, in: session.map3DWorld, scene: scene,
                                                         progress: launcher.railPassport)
    }

    /// Decision 2322: which postcards the picture being taken from `camera`
    /// is, worked out while it is drawn and saved.
    private func postcards(in camera: Map3DCamera?) -> Task<RailPassportPhotoEvaluator.Capture, Never>? {
        guard let launcher, launcher.fillsRailPassport(session), let camera, let scene else { return nil }
        launcher.openRailPassport(for: session)
        let world = session.map3DWorld, train = session.followedTrain?.id, progress = launcher.railPassport
        return Task { await RailPassportPhotoEvaluator.capture(camera: camera, following: train, in: world, scene: scene, progress: progress) }
    }

    /// Decision 2322: keeps them once there is a picture, and says what is
    /// new in place of the line that it was saved.
    private func keepPostcards(_ postcards: Task<RailPassportPhotoEvaluator.Capture, Never>?, language: DisplayLanguage) {
        guard let launcher, let postcards else { return }
        let session = session, photoMode = photoMode
        Task {
            guard let saved = launcher.keepPostcards(await postcards.value, of: session),
                  let text = RailPassportPresenter.text(of: saved, in: language) else { return }
            photoMode.keptPostcard(text, isKept: saved.status == .written)
        }
    }

    /// Decision 2173: a photo just taken from `camera` that shows one of the
    /// map's landmarks is an opening mission's.
    private func noteOpeningPhoto(from camera: Map3DCamera?) {
        guard OpeningEvent.isOn(at: EventClock.now), let camera, let scene else { return }
        let world = session.map3DWorld
        if OpeningLandmarkPhoto.showsLandmark(in: world, camera: camera, origin: (scene.originX, scene.originY), ground: { x, z in
            scene.drawnGround.height(x: x, z: z, world: world)
        }) { session.noteOpeningDeed(.photographedLandmark) }
    }

    /// Leaves the photo mode: a train it followed is let go, and the
    /// camera flies back as the mode found it (decision 1598).
    private func closePhotoMode() {
        // Decision 1340: a train the player followed before the trackside
        // camera stood by the track is followed again as the mode closes.
        let back = photoMode.stopTrackside()
        // Decision 1598: the camera the mode was entered with, its lens,
        // tilt and place, read before the mode lets it go.
        let look = photoMode.look
        if photoMode.close() { session.stopFollowingTrain() }
        if let back, back.photoView == nil { session.followTrain(back.train) }
        guard !session.isFollowingVehicle, let view = cameraLink.view else { return }
        view.fly(reduceMotion: reduceMotion) { camera in
            guard var look else { return PhotoSpots.cameraLeaving(camera) }
            return look.leaving(camera)
        }
    }

    /// Decision 1340 (the app's side of decision 1319): stands the camera
    /// by the track ahead of the train followed, again further on, or puts
    /// it away and follows the train again from where it was followed.
    private func tracksideCamera(_ action: Map3DPhotoBar.Trackside) {
        let language = DisplayLanguage.app
        switch action {
        case .start, .move:
            guard let scene, photoMode.mapView != nil,
                  let train = photoMode.tracksideTrain ?? session.followedTrain?.id else { return }
            let spotter = TracksideSpotterCamera(train: train, in: session.map3DWorld, scene: scene)
            guard spotter.spot != nil else {
                photoMode.say(language.text("No clear spot by the track ahead of this train.", "這班車前方找不到視野清楚的路旁位置。"),
                              symbol: "exclamationmark.circle.fill")
                return
            }
            let back = Map3DPhotoModeState.TracksideReturn(train: train, photoView: photoMode.followView)
            photoMode.follows(from: nil)
            if session.isFollowingVehicle { session.stopFollowingTrain() }
            guard photoMode.startTrackside(spotter, returning: back) else { return }
            photoMode.say(language.text("The camera waits by the track for the train.", "相機已架在路旁，等列車通過。"), symbol: "scope")
        case .stop:
            guard let back = photoMode.stopTrackside() else { return }
            photoMode.follows(from: back.photoView)
            session.followTrain(back.train)
            // A train no longer out leaves the camera where it stands.
            if session.followedTrain == nil { photoMode.follows(from: nil) }
        }
    }

    /// Decision 1348: keeps the photo mode bound to the live Metal view and
    /// clears its trackside UI flag whenever steering has stopped (for example
    /// after a 3D view rebuild or explicit camera flight).
    private func syncPhotoModeTrackside() {
        photoMode.sync(with: cameraLink.view, in: session.map3DWorld)
    }

    /// Decision 1319: a scene built about another origin moves the spot
    /// found in the old one, so it is found again (or put away).
    private func relockTrackside() {
        syncPhotoModeTrackside()
        guard let train = photoMode.tracksideTrain else { return }
        guard let scene else { return tracksideCamera(.stop) }
        let spotter = TracksideSpotterCamera(train: train, in: session.map3DWorld, scene: scene)
        if !photoMode.startTrackside(spotter, returning: .init(train: train, photoView: nil)) { tracksideCamera(.stop) }
    }

    /// `image` with `credit` in small type in its lower right corner, on a
    /// dark band so it reads on any sky or ground; as it is when there is
    /// none. Decision 434: the train showcase's photos too.
    /// Decision 2601 (`IOS-M6`): render into an 8-bit standard-range canvas
    /// (`preferredRange = .standard`) inside an `autoreleasepool` so P3
    /// wide-colour displays do not allocate a 64-bit RGBA16F backing store
    /// (2× memory) for an 8-bit sRGB Metal capture.
    static func credited(_ image: UIImage, _ credit: String) -> UIImage {
        guard !credit.isEmpty else { return image }
        return autoreleasepool {
            let format = UIGraphicsImageRendererFormat()
            format.scale = image.scale
            format.opaque = true
            format.preferredRange = .standard
            return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
                image.draw(at: .zero)
                let size = max(9, image.size.width / 48)
                let text = NSAttributedString(string: credit, attributes: [
                    .font: UIFont.systemFont(ofSize: size, weight: .medium),
                    .foregroundColor: UIColor.white,
                ])
                let bounds = text.boundingRect(with: CGSize(width: image.size.width - size * 2, height: .greatestFiniteMagnitude),
                                               options: [.usesLineFragmentOrigin], context: nil)
                let pad = size * 0.5
                let band = CGRect(x: image.size.width - bounds.width - pad * 3, y: image.size.height - bounds.height - pad * 3,
                                  width: bounds.width + pad * 2, height: bounds.height + pad * 2)
                UIColor.black.withAlphaComponent(0.55).setFill()
                UIBezierPath(roundedRect: band, cornerRadius: pad).fill()
                text.draw(with: band.insetBy(dx: pad, dy: pad), options: [.usesLineFragmentOrigin], context: nil)
            }
        }
    }

    /// Decision 333: what the camera follows, a train or (decision 400,
    /// FOLLOWBUS) a bus; a bus has no platform, so its station view is from
    /// behind.
    private var isInCabView: Bool {
        guard let follow = followed(ambient: ambientScreen?.ambient) else { return false }
        switch follow.subject {
        case .train, .realTrain:
            return follow.view == .cab || follow.view == .window
        case .bus, .cabin, .ferry, .aircraft:
            return false
        }
    }

    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): active 3D follow view while
    /// following a player train outside ambient idle mode, or `nil`.
    private var activeTrainFollowView: Map3DFollow.View? {
        guard ambientScreen?.ambient == nil,
              let follow = followed(ambient: nil),
              case .train = follow.subject
        else { return nil }
        return follow.view
    }

    /// Decision 2261: the view the player chose to ride in, `nil` in the
    /// idle mode. Not the look at a run that has just stopped (decision
    /// 710), which leaves the cab by itself.
    private var passportRideView: Map3DFollow.View? {
        ambientScreen?.ambient == nil ? photoMode.followView ?? followView : nil
    }

    /// Decision 2583: the landmark the view is turned to, in the player's
    /// own ride only.
    private func lookedAtSight(ambient: AmbientScreen?) -> Map3DWindowSightsState.Look? {
        guard ambient == nil, !photoMode.isOpen, session.manualDrivePhase == nil, Map3DWindowSights.allows(view: followView) else { return nil }
        return windowSights.look
    }

    private func followed(ambient: AmbientScreen?) -> Map3DFollow? {
        // Decision 987: a train the photo mode follows, from its own view.
        var view = ambient?.view3D ?? photoMode.followView ?? followView
        // Decision 710: a run that has just stopped, from beside the train
        // and nearer than the view from beside stands.
        var lookScale: Float?
        if ambient == nil, looksAtStop, session.manualDrivePhase == .over {
            let result = session.manualDriveReading?.result
            view = ManualDrive.StopLook.view(chosen: view, result: result, looking: true, reduceMotion: reduceMotion)
            lookScale = ManualDrive.StopLook.scale(result: result, looking: true, reduceMotion: reduceMotion)
        }
        // Decision 606 (IDLEREAL): the idle mode's real train.
        if let real = ambient?.realTrain { return Map3DFollow(realTrain: real, view: view) }
        if let train = session.followedTrain {
            var follow = Map3DFollow(train: train.id, view: view)
            follow.lookScale = lookScale
            follow.windowSide = windowSide
            // Decision 2258: the player's own ride, not the driver's or the
            // idle mode's.
            if ambient == nil, session.manualDrivePhase == nil { follow.windowSeat = windowSeats.seat(in: train.id) }
            // Decision 1966: from the driver's seat while driving by hand,
            // where the follow bar and its button are away.
            follow.lowCab = lowCab && ambient == nil && session.manualDrivePhase == nil
            // Decision 2583: out of the landmark's side while looked at.
            if let look = lookedAtSight(ambient: ambient) {
                return Map3DWindowSights.facing(look.side, follow, of: train, in: session.map3DWorld)
            }
            return follow
        }
        if let bus = session.followedBusID, session.busFollowBar != nil { return Map3DFollow(bus: bus, view: view == .station ? .back : view) }
        // Decision 583 (CABLEFOLLOW): a cabin, from its window, above or beside.
        if let cabin = session.followedCabinID, session.cabinFollowBar != nil { return Map3DFollow(cabin: cabin, view: view) }
        // Decision 585 PR-4 (FERRYFOLLOW): a boat, from its bridge, its window, above or beside.
        if let boat = session.followedFerryBoatID, session.ferryFollowBar != nil { return Map3DFollow(ferry: boat, view: view) }
        // Decision 702 (FOLLOW-AIR): an aircraft, from behind, beside or its cabin's window.
        if let flight = session.followedAircraftID, let bar = session.aircraftFollowBar {
            // Decision 1954: the one the player flies, from its own places.
            if flight == SantaSleighDrone.flight {
                var follow = Map3DFollow(aircraft: flight, view: feed.santaDrone.view.follow, length: SantaFlight.Model.length)
                follow.scale = 1
                return follow
            }
            // Decision 831: Santa's sleigh, from behind or beside.
            if flight.santa != nil { return Map3DFollow(aircraft: flight, view: SantaFlight.view(view), length: SantaFlight.Model.length) }
            return Map3DFollow(aircraft: flight, view: view, length: Map3DAircraftStudies.dimensions(bar.state.kind).length)
        }
        return nil
    }

    /// Decision 1080 (SMALLSF-BUILDING-WIREFRAME): active building highlight —
    /// track-laying demolition preview takes priority over a tapped building,
    /// and hides during vehicle follow, manual drive, ambient or photo mode.
    /// Cached across 600× clock ticks with a monotonic revision so Metal never
    /// deep-compares wireframe vertex arrays per tick.
    private func activeBuildingState(language: DisplayLanguage, ambient: AmbientScreen?) -> (card: Map3DBuildingCard?, revision: UInt64) {
        guard ambient == nil, !Self.screenshotClean, !photoMode.isOpen,
              !session.isFollowingVehicle, session.manualDrivePhase == nil else {
            return (nil, 0)
        }
        // Decision 1848: the building the remove tool would demolish.
        // Decision 1859: or the sell tool would sell.
        let going: PlacedBuildingID? = switch quickBuildTool {
        case .remove: if case .building(let id) = session.map3DRemoval { id } else { nil }
        case .sell: session.saleCandidate
        default: nil
        }
        if let scene, let going, let building = session.map3DWorld.placedBuilding(id: going) {
            let cost = quickBuildTool == .sell ? nil : session.map3DWorld.demolitionCost(of: building)
            let key = Map3DBuildPreviewCache.DemolitionKey(sceneVersion: sceneVersion, clearedIDs: [going], costAmount: cost?.amount, language: language)
            if let cached = buildPreviewCache.demolitionCard(for: key) {
                return cached
            }
            let card = Map3DBuildingInspector.demolitionPreview(
                cleared: [building],
                cost: cost,
                in: session.map3DWorld,
                scene: scene,
                language: language
            )
            return buildPreviewCache.storeDemolitionCard(card, for: key)
        }
        if let scene, let preview = session.networkPreview, !preview.cleared.isEmpty {
            let key = Map3DBuildPreviewCache.DemolitionKey(
                sceneVersion: sceneVersion,
                clearedIDs: preview.cleared.map(\.id),
                costAmount: preview.costParts?.demolition.amount,
                language: language
            )
            if let cached = buildPreviewCache.demolitionCard(for: key) {
                return cached
            }
            let card = Map3DBuildingInspector.demolitionPreview(
                cleared: preview.cleared,
                cost: preview.costParts?.demolition,
                in: session.map3DWorld,
                scene: scene,
                language: language
            )
            return buildPreviewCache.storeDemolitionCard(card, for: key)
        }
        return buildPreviewCache.tappedBuildingCard(buildingCard)
    }

    /// Playable 3D (Step 2): memoized 3D construction preview mesh keyed by
    /// O(1) non-tick scalar fields with a monotonic revision so 600× clock
    /// ticks never re-sample terrain or compare vertex arrays on the main thread.
    private func activeBuildPreview(ambient: AmbientScreen?) -> (mesh: Map3DBuildPreview.Mesh?, revision: UInt64) {
        guard ambient == nil, !Self.screenshotClean, !photoMode.isOpen,
              !session.isFollowingVehicle, session.manualDrivePhase == nil,
              let built else {
            return (nil, 0)
        }
        let world = session.map3DWorld
        let networkStart = quickBuildTool == .track ? session.networkStart : nil
        let networkEnd = quickBuildTool == .track ? session.networkEnd : nil
        let networkPreview = quickBuildTool == .track ? session.networkPreview : nil
        let platformStretch = quickBuildTool == .station ? session.networkPlatformStretch : nil
        let platformSite = quickBuildTool == .station ? session.platformSitePlanPoint : nil
        let stationLayout = quickBuildTool == .station ? session.networkStationLayout : nil
        let canBuildStation = quickBuildTool == .station ? (session.networkStationLayoutPreview?.problem == nil) : true
        let buildingPreview = quickBuildTool == .city ? session.buildingPreview : nil
        let selectedStation = quickBuildTool == nil && stationTag.station == session.selectedStationID ? stationTag.station : nil
        // Decision 1848: the track to take down, the station a train goes
        // to, and the stations picked for a new line.
        let removedTrack: TrackEdgeID? = if quickBuildTool == .remove, case .track(let edge) = session.map3DRemoval { edge } else { nil }
        let trainStation = quickBuildTool == .train ? session.selectedStationID : nil
        let draftStations = showsLineDraft ? session.lineDraft : []
        // Decision 1859: what the More menu's tools would build, and what
        // the remove tool would take down.
        let toolPreview = quickBuildTool == nil ? nil : session.map3DToolPreview
        let toolBackdrop: Map3DToolBackdrop? = if quickBuildTool?.showsBackdrop == true, let square = miniMapCamera.square {
            session.map3DToolBackdropKey(round: square)
        } else { nil }

        // While adjusting track height or double-track on an existing (start, end)
        // pair, keep the last ghost ribbon during the 1-frame async draft gap so
        // rapid +/− height taps never churn pendingGuide GPU buffers twice per tap.
        if quickBuildTool == .track,
           networkPreview == nil,
           let networkStart,
           let networkEnd,
           let held = buildPreviewCache.heldPreview(
               sceneVersion: sceneVersion,
               worldEdgeCount: world.network.edges.count,
               worldPlatformCount: world.network.platforms.count,
               start: networkStart,
               end: networkEnd
           ) {
            return held
        }

        // Decision 2454: what was just built is drawn in full round what the
        // camera looks at; asked for only while something waits to be drawn.
        let shownNetwork = built.source.world.network
        let isBehind = shownNetwork.edges.count != world.network.edges.count || shownNetwork.edges.last?.id != world.network.edges.last?.id
            || shownNetwork.platforms.count != world.network.platforms.count
        let pendingSquare = isBehind ? buildPreviewCache.pendingSquare(near: miniMapCamera.square) : nil

        let previewFingerprint = networkPreview.map {
            Map3DBuildPreviewCache.PreviewFingerprint(
                length: $0.length,
                startHeight: $0.startHeight,
                endHeight: $0.endHeight,
                costAmount: $0.cost?.amount,
                hasProblem: $0.problem != nil,
                pointCount: $0.points.count,
                firstPoint: $0.points.first,
                lastPoint: $0.points.last,
                crossoverCount: $0.crossovers.count,
                unbuiltCount: $0.unbuilt.count,
                tracedDouble: $0.tracedDouble
            )
        }

        let key = Map3DBuildPreviewCache.Key(
            sceneVersion: sceneVersion,
            renderedEdgeCount: built.source.world.network.edges.count,
            renderedLastEdgeID: built.source.world.network.edges.last?.id,
            renderedPlatformCount: built.source.world.network.platforms.count,
            renderedLastPlatform: built.source.world.network.platforms.last,
            renderedBuildingCount: built.source.world.placedBuildings.count,
            renderedLastBuildingID: built.source.world.placedBuildings.last?.id,
            worldEdgeCount: world.network.edges.count,
            worldLastEdgeID: world.network.edges.last?.id,
            worldPlatformCount: world.network.platforms.count,
            worldLastPlatform: world.network.platforms.last,
            worldBuildingCount: world.placedBuildings.count,
            worldLastBuildingID: world.placedBuildings.last?.id,
            quickBuildTool: quickBuildTool,
            networkStart: networkStart,
            networkEnd: networkEnd,
            previewFingerprint: previewFingerprint,
            networkBuildsDouble: session.networkBuildsDouble,
            networkSystem: session.networkSystem,
            networkGauge: session.networkGauge,
            networkStructure: session.networkStructure,
            networkHeight: session.networkHeight,
            platformEdge: platformStretch?.edge,
            platformStart: platformStretch?.start,
            platformEnd: platformStretch?.end,
            platformSite: platformSite,
            stationLayout: stationLayout,
            platformCars: quickBuildTool == .station ? session.platformCars : 0,
            canBuildStation: canBuildStation,
            buildingSite: buildingPreview?.centre,
            buildingKind: buildingPreview?.kind,
            buildingLook: buildingPreview != nil ? session.buildingLook : 0,
            buildingCanBuild: buildingPreview.map { $0.problem == nil } ?? true,
            buildingClearedCount: buildingPreview?.quote.cleared.count ?? 0,
            selectedStation: selectedStation,
            removedTrack: removedTrack,
            trainStation: trainStation,
            draftStations: draftStations,
            toolPreview: toolPreview,
            toolBackdrop: toolBackdrop,
            pendingSquare: pendingSquare
        )
        if let cached = buildPreviewCache.mesh(for: key) {
            return cached
        }

        let scene = built.scene
        let space = Map3DPick.Space(scene: scene)
        let ground = Map3DPick.ground(of: scene, world: world)

        var layers: [Map3DBuildPreview.Mesh] = []

        // 0 ms bridge for newly built tracks, platforms & buildings not yet baked into `built.scene`.
        // Decision 2454: timed, so a long one is named in the frame record.
        let pendingCentre = pendingSquare.map(Map3DToolBackdrop.middle(of:)) ?? PlanPoint(x: Int64(scene.originX), y: Int64(scene.originY))
        let pending = FrameCostMeter.shared.measure(.buildingPreview) {
            Map3DBuildPreview.pendingBuilt(
                in: world,
                comparedTo: built.source.world,
                around: pendingCentre,
                space: space,
                ground: ground
            )
        }
        if !pending.isEmpty {
            layers.append(pending)
        }

        func anchorCoordinate(_ anchor: NetworkAnchor) -> WorldCoordinate? {
            switch anchor {
            case .node(let nodeID):
                return world.network.node(nodeID)?.position
            case .track(let edgePoint):
                return world.trackGeometry(of: edgePoint.edge)?.location(at: edgePoint.distance).position
            case .point(let plan):
                let flat = space.point(WorldCoordinate(x: plan.x, y: plan.y))
                let groundUnits = Int64((ground(flat.x, flat.z) * Float(WorldCoordinate.unitsPerMetre)).rounded())
                return WorldCoordinate(x: plan.x, y: plan.y, z: groundUnits + session.networkHeight)
            }
        }

        if let quickBuildTool {
            switch quickBuildTool {
            case .track:
                if let networkPreview {
                    layers.append(Map3DBuildPreview.trackPreview(
                        networkPreview,
                        space: space,
                        ground: ground,
                        isDouble: session.networkBuildsDouble
                    ))
                } else if let startAnchor = networkStart, let startCoord = anchorCoordinate(startAnchor) {
                    if let endAnchor = networkEnd, let endCoord = anchorCoordinate(endAnchor) {
                        layers.append(Map3DBuildPreview.pendingGuide(from: startCoord, to: endCoord, space: space, ground: ground))
                    } else {
                        layers.append(Map3DBuildPreview.trackBeacon(at: startCoord, space: space, ground: ground))
                    }
                }
            case .station:
                if let platformStretch, let platformSite {
                    layers.append(Map3DBuildPreview.stationPlacement(
                        stretch: platformStretch,
                        site: platformSite,
                        in: world,
                        space: space,
                        ground: ground,
                        canBuild: canBuildStation,
                        layout: stationLayout ?? .singleSide
                    ))
                }
            case .city:
                if let buildingPreview {
                    layers.append(Map3DBuildPreview.buildingPlacement(
                        buildingPreview,
                        in: world,
                        space: space,
                        ground: ground
                    ))
                }
            case .remove:
                if let removedTrack {
                    for mark in Map3DTap.removalMarks(along: removedTrack, in: world) {
                        layers.append(Map3DBuildPreview.trackBeacon(at: mark, space: space, ground: ground, isValid: false))
                    }
                }
            case .train:
                if let place = trainStation.flatMap({ world.station(id: $0) })?.location {
                    layers.append(Map3DBuildPreview.trackBeacon(at: WorldCoordinate(x: place.x, y: place.y), space: space, ground: ground))
                }
            case .bus, .zoning, .passingLoop, .depot, .cableway, .sell, .expandMap:
                break
            }
            if let toolBackdrop {
                layers.append(buildPreviewCache.backdrop(toolBackdrop, sceneVersion: sceneVersion) {
                    Map3DBuildPreview.toolPreview(session.map3DToolBackdrop(toolBackdrop), space: space, ground: ground)
                })
            }
            if let toolPreview { layers.append(Map3DBuildPreview.toolPreview(toolPreview, space: space, ground: ground)) }
        } else if !draftStations.isEmpty {
            for place in draftStations.compactMap({ world.station(id: $0)?.location }) {
                layers.append(Map3DBuildPreview.trackBeacon(at: WorldCoordinate(x: place.x, y: place.y), space: space, ground: ground))
            }
        } else if let selectedStation, let station = world.station(id: selectedStation) {
            layers.append(Map3DBuildPreview.catchmentRing(
                around: station.location,
                space: space,
                ground: ground,
                style: .selectedStation
            ))
        }

        let merged = Map3DBuildPreview.Mesh.merging(layers)
        let result = merged.isEmpty ? nil : merged
        return buildPreviewCache.store(result, for: key, hasResolvedTrackPreview: networkPreview != nil)
    }

    /// Decision 1859: whatever chose a tool, here or in a panel over this
    /// map, the bar goes to it, and goes when the tools are put away. Every
    /// tool is one of the bar's, so none leaves for the 2D map.
    private func quickToolChanged(_ tool: Map3DQuickBuildTool?) {
        pencilTools.note(tool)
        guard canManage, quickBuildTool != tool else { return }
        guard let tool else {
            quickBuildTool = nil
            return
        }
        // Decision 1866: the tutorial's own tools are the 2D map's; this map
        // shows none of them.
        guard session.tutorial == nil else { return leaveToBuild() }
        clearForBuilding()
        quickBuildTool = tool
        if tool == .expandMap { openLandMap() }
    }

    private func enterQuickBuild(_ tool: Map3DQuickBuildTool) {
        clearForBuilding()
        quickBuildTool = tool
        session.chooseMap3DTool(tool)
        if tool == .expandMap { openLandMap() }
    }

    private func exitQuickBuild() {
        quickBuildTool = nil
        session.leaveMap3DTool()
    }

    /// The whole map to build or pick stations on (decision 1840), and the
    /// bottom of the screen for the bar that goes with it: what stood there
    /// (a panel, a card, a tour, a vehicle followed) is put away.
    private func clearForBuilding() {
        buildingCard = nil
        tappedAircraftCard = nil
        unfoldedTool = nil
        map3DScreen.panel = nil
        discoveryTour = nil
        stopSpotterTV(stopFollow: true)
        if session.manualDrivePhase != nil { session.endManualDrive() }
        if session.isFollowingVehicle { session.stopFollowingTrain() }
        stationTag.show(nil, at: nil, seenBy: cameraLink.camera ?? Map3DCamera(target: .zero, distance: 500, viewport: (1, 1)))
    }

    /// To the 2D map's tools, for the tutorial, which builds there; building
    /// done there comes back to this view (``Map3DBuildReturn``).
    private func leaveToBuild() {
        guard let build else { return }
        map3DScreen.panel = nil
        guard let scene, let camera = cameraLink.camera else { return }
        build(Map3DHandoff.plan(from: camera, in: scene), Map3DBuildReturn.Viewpoint(camera: camera, in: scene))
    }

    /// Decision 1859: land is bought on the network overview, which reaches
    /// past what this map draws; this map shows the tile chosen on it.
    private func openLandMap() {
        guard canOpenOverview else { return }
        openOverview()
    }

    /// Decision 1848: the line between the two stations just built, its
    /// draft ready to confirm in the bar.
    private func makeBuiltLine() {
        // Build first: leaving it clears the status line, which then says
        // the line is ready.
        exitQuickBuild()
        session.startLineFromBuiltTrack()
    }

    /// Decision 517 續 & Decision 1080: a tap at `point` seen by `camera` does
    /// to the station under it what a tap on the 2D map does (with 3D wireframe
    /// highlight); tapping a building or landmark highlights it with a 3D
    /// wireframe and compact info card; tapping empty space dismisses both.
    private func tapped(_ camera: Map3DCamera, at point: CGPoint) {
        guard let scene, !session.isFollowingVehicle else { return }
        // Playable 3D (Steps 2 & 3), decision 1859: with a tool out a tap is
        // the tool's.
        if let quickBuildTool, session.tutorial == nil {
            build(with: quickBuildTool, camera, at: point, in: scene)
            return
        }
        // Decision 1848: while a new line is picked a tap only adds
        // stations; a train or bus passing under the finger is not followed.
        if session.isPickingLineStops, session.tutorial == nil {
            guard let hit = Map3DPick.pick(atX: Float(point.x), y: Float(point.y), camera: camera, scene: scene, world: session.map3DWorld) else {
                return
            }
            session.tapMap3D(at: hit, reach: Map3DTap.reach(at: hit.point, camera: camera))
            return
        }
        if followVehicle(camera, at: point, in: scene) { return }
        let hit = Map3DPick.pick(atX: Float(point.x), y: Float(point.y), camera: camera, scene: scene, world: session.map3DWorld)
        if showAircraft(camera, at: point, hit: hit, in: scene) { return }
        showPlace(camera, hit: hit, in: scene)
    }

    /// Follows the train, bus, cabin or boat under the finger. Returns
    /// whether there was one.
    ///
    /// Decision 2427: this and the two below are the steps of
    /// ``tapped(_:at:)``, each with a stack frame of its own (decision 590).
    @inline(never)
    private func followVehicle(_ camera: Map3DCamera, at point: CGPoint, in scene: Map3DScene) -> Bool {
        // Playable 3D (Step 1): a player train under the finger is followed
        // directly in 3D, matching buses, cable cars and ferries.
        if session.tool == .select, session.tutorial == nil,
           let train = feed.train(atX: Float(point.x), y: Float(point.y), camera: camera, showsUnderground: showsUnderground) {
            followTappedTrain(train)
            return true
        }
        // Decision 400 (FOLLOWBUS): a bus under the finger is followed.
        if session.tool == .select, session.tutorial == nil,
           let bus = feed.bus(atX: Float(point.x), y: Float(point.y), camera: camera, in: scene) {
            buildingCard = nil
            tappedAircraftCard = nil
            session.followBus(bus)
            return true
        }
        // Decision 583 (CABLEFOLLOW): and a cable car cabin.
        if session.tool == .select, session.tutorial == nil,
           let cabin = feed.cabin(atX: Float(point.x), y: Float(point.y), camera: camera, in: scene) {
            buildingCard = nil
            tappedAircraftCard = nil
            session.followCabin(cabin)
            return true
        }
        // Decision 585 PR-4 (FERRYFOLLOW): and a ferry boat.
        if session.tool == .select, session.tutorial == nil,
           let boat = feed.ferryBoat(atX: Float(point.x), y: Float(point.y), camera: camera, in: scene) {
            buildingCard = nil
            tappedAircraftCard = nil
            session.followFerryBoat(boat)
            return true
        }
        return false
    }

    /// Shows the card of the aircraft under the finger. Returns whether
    /// there was one.
    @inline(never)
    private func showAircraft(_ camera: Map3DCamera, at point: CGPoint, hit: Map3DPick.Hit?, in scene: Map3DScene) -> Bool {
        // Decision 702 (FOLLOW-AIR) & AIRPORT-TV-SPOTTER: tapping an aircraft
        // records its original livery sighting and pops up the compact flight
        // card with a one-tap Follow button. Review L19, P3-16: with a station
        // under the finger only an aircraft whose middle is, not one whose
        // long body reaches it.
        let overStation = hit.flatMap { session.stationUnderMap3D(at: $0, reach: Map3DTap.reach(at: $0.point, camera: camera)) } != nil
        if session.tool == .select, session.tutorial == nil,
           let aircraft = feed.aircraft(atX: Float(point.x), y: Float(point.y), camera: camera, in: scene, tight: overStation) {
            buildingCard = nil
            let result = AirSpotterStore.record(aircraft.state)
            tappedAircraftCard = AircraftFlightCard.make(
                from: aircraft.state,
                in: session.map3DWorld,
                language: DisplayLanguage.app,
                isNewSighting: result.isNew,
                spottedCount: result.collection.count
            )
            return true
        }
        return false
    }

    /// Opens the station or the building at `hit`, or closes what was open.
    @inline(never)
    private func showPlace(_ camera: Map3DCamera, hit: Map3DPick.Hit?, in scene: Map3DScene) {
        tappedAircraftCard = nil
        guard let hit else {
            buildingCard = nil
            return
        }
        let language = DisplayLanguage.app
        let id = session.tapMap3D(at: hit, reach: Map3DTap.reach(at: hit.point, camera: camera))
        let space = Map3DPick.Space(scene: scene)
        let anchor = id.flatMap { Map3DTap.anchor(of: $0, in: session.map3DWorld, space: space, ground: Map3DPick.ground(of: scene, world: session.map3DWorld)) }
        stationTag.show(id, at: anchor, seenBy: camera)
        if let id {
            buildingCard = Map3DBuildingInspector.inspectStation(id, in: session.map3DWorld, scene: scene, language: language)
        } else if session.tool == .select, session.tutorial == nil {
            buildingCard = Map3DBuildingInspector.inspect(
                at: hit,
                in: session.map3DWorld,
                scene: scene,
                placeNames: session.placeNames,
                busRoads: session.busRoads,
                realBuses: session.realBuses,
                language: language
            )
        } else {
            buildingCard = nil
        }
    }

    /// Decision 1859: what one finger draws on the map, or `nil` where it
    /// moves it.
    private var mapDrawing: Map3DDrawing? {
        guard quickBuildTool != nil, let scene else { return nil }
        if IPadProInput.isOffered, session.pencilDrawsTrack { return pencilTrackDrawing(in: scene) }
        guard session.map3DOffersDrawing else { return nil }
        return Map3DDrawing(
            fingerDraws: session.map3DFingerDraws,
            place: { [weak session = self.session] camera, point in
                guard let world = session?.map3DWorld else { return nil }
                return Map3DPick.pickGround(atX: Float(point.x), y: Float(point.y), camera: camera, scene: scene, world: world)?.plan
            },
            draw: { [weak session = self.session] in session?.drawOnMap3D(from: $0, to: $1, $2) }
        )
    }

    /// Decision 2506: on an iPad the pencil draws the next stretch of track;
    /// a finger moves the map as before.
    private func pencilTrackDrawing(in scene: Map3DScene) -> Map3DDrawing {
        let stroke = padInput.stroke
        return Map3DDrawing(
            fingerDraws: false,
            place: { [weak session = self.session] camera, point in
                // Where a tap would be: on a viaduct's track where it is seen.
                guard let world = session?.map3DWorld,
                      let hit = Map3DPick.pick(atX: Float(point.x), y: Float(point.y), camera: camera, scene: scene, world: world)
                else { return nil }
                stroke.tip = point
                stroke.reach = Map3DTap.reach(at: hit.point, camera: camera)
                return hit.plan
            },
            draw: { [weak session = self.session, weak padInput = self.padInput] in
                padInput?.feel(session?.drawTrackWithPencil(from: $0, to: $1, reach: stroke.reach, $2), at: stroke.tip)
            }
        )
    }

    /// A tap at `point` with the building bar's `tool`. Removing and trains
    /// have a tap of their own on this map; the rest go where a tap on the
    /// 2D map goes (``MapToolTap``), at the place under the finger here.
    private func build(with tool: Map3DQuickBuildTool, _ camera: Map3DCamera, at point: CGPoint, in scene: Map3DScene) {
        let x = Float(point.x), y = Float(point.y), world = session.map3DWorld
        let aim: Map3DToolAim = tool == .remove || tool == .train ? .track : session.map3DToolAim
        let hit = switch aim {
        case .track: Map3DPick.pick(atX: x, y: y, camera: camera, scene: scene, world: world)
        case .ground: Map3DPick.pickGround(atX: x, y: y, camera: camera, scene: scene, world: world)
        }
        guard let hit else { return }
        let reach = Map3DTap.reach(at: hit.point, camera: camera)
        // Decision 2506: the pencil's taps are felt.
        if session.pencilDrawsTrack, padInput.isPencilTouch {
            padInput.feel(session.tapTrackWithPencil(at: session.map3DToolPlace(at: hit.plan, reach: reach), reach: reach), at: point)
            return
        }
        switch tool {
        case .remove:
            session.tapMap3DRemoval(at: hit.plan, reach: reach)
        case .train:
            session.tapMap3DTrain(at: hit.plan, reach: reach, train: feed.train(atX: x, y: y, camera: camera, showsUnderground: showsUnderground))
        case .track, .station, .city, .bus, .zoning, .passingLoop, .depot, .cableway, .sell, .expandMap:
            session.tapChosenTool(at: session.map3DToolPlace(at: hit.plan, reach: reach), reach: reach)
        }
    }

    // MARK: - Decision 2500: an iPad's keyboard, trackpad and pencil

    private func inputHost(ambient: AmbientScreen?, isDriving: Bool) -> IPadProInput.Host {
        guard IPadProInput.isOffered else { return .init() }
        return IPadProInput.Host(
            mode: IPadProInputMode(
                isCovered: ambient != nil || hasLocal3DSheet || isCoveredBySheet || session.airFlightWindow != nil,
                canManage: canManage && session.tutorial == nil,
                isPhotographing: photoMode.isOpen,
                isFollowing: session.isFollowingVehicle,
                isDriving: isDriving
            ),
            isPhotographing: photoMode.isOpen,
            language: DisplayLanguage.app,
            perform: perform,
            pencil: { pencilTools.result(of: $0) },
            roll: { [weak session = self.session] clicks in
                guard let session else { return nil }
                if session.manualDrivePhase != nil { return session.workHandle(by: clicks) }
                return session.turnBuildingLook(by: clicks) ? IPadProFeedback(.throttleNotch) : nil
            },
            hornSeconds: { [weak session = self.session] in session?.hornBlastSeconds ?? 1 },
            trackHeight: { [weak session = self.session] in session?.networkHeight ?? 0 },
            readout: readout(at:)
        )
    }

    /// The figures of the place under the pencil's tip or the pointer.
    private func readout(at point: CGPoint) -> HoverReadout? {
        guard let scene, let camera = cameraLink.camera else { return nil }
        // Decision 2506: laying track, the place a tap there would pick.
        let x = Float(point.x), y = Float(point.y), world = session.map3DWorld
        let hit = session.pencilDrawsTrack
            ? Map3DPick.pick(atX: x, y: y, camera: camera, scene: scene, world: world)
            : Map3DPick.pickGround(atX: x, y: y, camera: camera, scene: scene, world: world)
        guard let hit else { return nil }
        return session.hoverReadout(at: hit.plan, reach: Map3DTap.reach(at: hit.point, camera: camera))
    }

    /// What a key or the pencil asks for: what the buttons here do. Returns
    /// what the hand feels of it.
    private func perform(_ action: IPadProAction) -> IPadProFeedback? {
        switch action {
        case .moveForward, .moveBack, .moveLeft, .moveRight, .turnLeft, .turnRight, .raiseView, .lowerView:
            // The camera's, which moves it itself.
            break
        case .togglePause: session.togglePause()
        case .speed(let speed): session.setSpeed(speed)
        case .tool(let tool):
            // Chosen again, it would let go of what is picked.
            if quickBuildTool == nil || session.takesOut(tool) { enterQuickBuild(tool) }
        case .layer(let layer): return session.chooseTrackLayer(layer).map { IPadProFeedback($0) }
        case .undo: session.undo()
        case .redo: session.redo()
        case .cancel: stepBack()
        case .nextTrain:
            guard let train = session.nextTrainToFollow else { return nil }
            if quickBuildTool != nil { exitQuickBuild() }
            followTappedTrain(train)
        case .power: return session.workHandle(by: 1)
        case .brake: return session.workHandle(by: -1)
        case .emergencyBrake: return session.pullEmergencyBrake()
        case .horn: session.soundHorn()
        case .doors:
            if session.canWorkDrivenDoors {
                feed.cab.toggleDoors(at: Date().timeIntervalSinceReferenceDate)
            } else {
                session.playSound?(.uiCancel)
            }
        case .headlights: feed.cab.toggleHeadlights()
        case .changeView: followView = followView.nextFromConsole
        }
        return nil
    }

    /// Escape, or the pointer's second button: one thing put away at a
    /// time, what is picked first.
    private func stepBack() {
        if session.letGoOfMap3DDraft() { return }
        if quickBuildTool != nil {
            exitQuickBuild()
        } else if unfoldedTool != nil {
            unfoldedTool = nil
        } else if map3DScreen.panel != nil {
            map3DScreen.panel = nil
        } else if buildingCard != nil || tappedAircraftCard != nil {
            buildingCard = nil
            tappedAircraftCard = nil
        } else if session.isFollowingVehicle {
            session.stopFollowingTrain()
        }
    }

    // MARK: - Playable 3D (Step 1): in-3D management, train tap & alerts

    /// Decision 1263: the picture moved aside while a panel is open over
    /// the map, so the train or place looked at stays in sight beside it.
    private var framingShift: CameraFramingShift {
        CameraFramingShift.forSidePanel(open: map3DScreen.panel != nil, screenWidth: Double(screenWidth),
                                        compactHeight: verticalSizeClass == .compact, rightToLeft: layoutDirection == .rightToLeft)
    }

    private var hasLocal3DSheet: Bool {
        sheetPanel.wrappedValue != nil || isIn3DPanelPresented
            || showsMenuCover || isMenuCoverPresented || menuPrompts.isAsking
            || showsCameraSpots || isCameraSpotsPresented
            || windowSeats.isChoosing || windowSeats.isPresented
            || photo.snapshot != nil || isSnapshotPresented
            || session.manualDriveChallenge?.sheet != nil || session.manualDriveChallenge?.asksToGiveUp == true
    }

    private var showsMenuCover: Bool {
        map3DScreen.showsTrainGarage || map3DScreen.cityPreview != nil
    }

    /// Decision 2601 (`IOS-M4`): any full-screen cover over the 3D map
    /// (station cutaway, train garage, 3D city preview) pauses the underlying
    /// `Map3DMetalView` so a second 3D engine or WebGL view never runs beside it.
    private var isHiddenByFullScreenCover: Bool {
        map3DScreen.showsStationCutaway || showsMenuCover || isMenuCoverPresented
    }

    private var isCoveredBySheet: Bool {
        // Decision 1847: half of the map shows, and flies, over the overview.
        let isPanelOver = sheetPanel.wrappedValue.map { $0 != .networkOverview || overview.isWhole } ?? false
        return isPanelOver || showsMenuCover || showsCameraSpots || photo.snapshot != nil || (sheetHost?.coversScene3D == true)
    }

    private func followTappedTrain(_ id: TrainID) {
        buildingCard = nil
        tappedAircraftCard = nil
        stationTag.show(nil, at: nil, seenBy: cameraLink.camera ?? Map3DCamera(target: .zero, distance: 500, viewport: (1, 1)))
        session.followTrain(id)
    }

    private func openStationIn3D(rename: Bool) {
        map3DScreen.stationFocus = nil
        map3DScreen.renamesStationOnOpen = rename
        map3DScreen.panel = .station
    }

    // MARK: - Decision 1847 (UI-C): the network overview

    /// Not from the settings' own preview, which has no panels.
    private var canOpenOverview: Bool { canManage && launcher != nil }

    /// Decision 1866: pinched all the way out, the map points at the button
    /// of the whole network, once.
    private func pointAtOverview() {
        guard canOpenOverview, session.tutorial == nil, !photoMode.isOpen, ambientScreen?.ambient == nil,
              map3DScreen.panel != .networkOverview else { return }
        overview.pointAtButton()
    }

    /// Decision 1866: the station master, as on the 2D map: not while
    /// something else has the bottom of the screen, but in the building bar's
    /// company while the first line's steps are named (decision 508).
    private var showsStationMaster: Bool {
        guard canManage, let launcher, !Self.screenshotClean, built != nil, session.tutorial == nil,
              ambientScreen?.ambient == nil, !photoMode.isOpen,
              session.manualDrivePhase == nil, !session.isFollowingVehicle,
              discoveryTour == nil, !showsLineDraft, !showsAircraftCard, buildingCard == nil else { return false }
        return session.buildModeChrome(
            guidesFirstLine: FirstLineGuide.hint(in: session, choice: launcher.preferences.firstLineGuide) != nil
        ).showsStationMaster
    }

    /// `nil` where there is nobody to advise: the settings' own map.
    private func stationMaster(isShown: Bool) -> Map3DStationMaster? {
        guard canManage, let launcher, !Self.screenshotClean, session.tutorial == nil else { return nil }
        // The small map and its button stand at the other end of the row.
        let corner = miniMapWidth > 0 ? miniMapWidth + 8 : 0
        return Map3DStationMaster(
            session: session,
            launcher: launcher,
            maxBubbleWidth: screenWidth - 2 * CGFloat(HUDMargins.edge) - coverTrailing - corner - StationMasterCorner.avatarSize - 8,
            isCovered: !isShown
        )
    }

    private func openOverview(page: NetworkOverviewPage = .map) {
        unfoldedTool = nil
        overview.open(on: map3DScreen, page: page)
    }

    /// What was tapped on the overview, shown on this map: the ground flown
    /// to; a station flown to, selected and tagged; a train followed, the
    /// overview put away.
    private func show(_ hit: NetworkOverviewHit) {
        stopSpotterTV(stopFollow: true)
        switch hit {
        case .ground(let point):
            session.lookAt(point)
        case .station(let id):
            guard let station = session.map3DWorld.station(id: id) else { return }
            buildingCard = nil
            tappedAircraftCard = nil
            session.selectStation(id)
            session.lookAt(station.point)
            // Decision 1848: no tag while a new line's stations are picked.
            guard !session.isPickingLineStops, let scene, let camera = cameraLink.camera else { return }
            let world = session.map3DWorld
            stationTag.show(id, at: Map3DTap.anchor(of: id, in: world, space: Map3DPick.Space(scene: scene), ground: Map3DPick.ground(of: scene, world: world)),
                            seenBy: camera)
        case .train(let id):
            map3DScreen.panel = nil
            followTappedTrain(id)
        }
    }

    private func openTourismIn3D(focus: AttractionID?) {
        map3DScreen.sightFocus = focus
        map3DScreen.panel = .tourism
    }

    private func refreshAlertAnchors() {
        guard let scene, canManage else {
            alertBubbles.set([])
            return
        }
        let space = Map3DPick.Space(scene: scene)
        let ground = Map3DPick.ground(of: scene, world: session.map3DWorld)
        let anchors = Map3DAlertProjection.anchors(for: session.mapBubbles, space: space, ground: ground)
        alertBubbles.set(anchors)
        if let camera = cameraLink.camera {
            alertBubbles.place(seenBy: camera)
        }
    }

    private struct TransitAnchorsKey: Equatable {
        let stationCount: Int
        let busRoutes: [BusRoute]
        let ferryRoutes: [FerryRoute]
        let cableways: [Cableway]
    }

    private var transitAnchorsKey: TransitAnchorsKey {
        let w = session.map3DWorld
        return TransitAnchorsKey(
            stationCount: w.stations.count,
            busRoutes: w.busRoutes,
            ferryRoutes: w.ferryRoutes,
            cableways: w.cableways
        )
    }

    private func refreshTransitAnchors() {
        guard let scene, canManage else {
            transitMarks.set([])
            return
        }
        let space = Map3DPick.Space(scene: scene)
        let ground = Map3DPick.ground(of: scene, world: session.map3DWorld)
        let anchors = Map3DTransitMarks.anchors(
            in: session.map3DWorld,
            space: space,
            ground: ground,
            busRoads: session.busRoads,
            realBuses: session.realBuses,
            language: DisplayLanguage.app
        )
        transitMarks.set(anchors)
        if let camera = cameraLink.camera {
            transitMarks.place(seenBy: camera)
        }
    }

    private func selectTransitMark(_ anchor: Map3DTransitMarks.Anchor) {
        guard let scene else { return }
        let world = session.map3DWorld
        let space = Map3DPick.Space(scene: scene)
        let ground = Map3DPick.ground(of: scene, world: world)
        let camera = cameraLink.camera ?? Map3DCamera(target: .zero, distance: 500, viewport: (1, 1))
        let language = DisplayLanguage.app
        tappedAircraftCard = nil

        switch anchor.target {
        case .railStation(let stationID):
            // Decision 1848: into the new line's draft too, or where the
            // train goes.
            session.pickStationOnMap3D(stationID)
            guard quickBuildTool == nil, !session.isPickingLineStops else { return }
            let tagAnchor = Map3DTap.anchor(of: stationID, in: world, space: space, ground: ground)
            stationTag.show(stationID, at: tagAnchor, seenBy: camera)
            buildingCard = Map3DBuildingInspector.inspectStation(stationID, in: world, scene: scene, language: language)
        case .busStop(let routeID, let stopPoint):
            guard let route = world.busRoute(id: routeID) else { return }
            session.clearSelection()
            stationTag.show(nil, at: nil, seenBy: camera)
            buildingCard = Map3DBuildingInspector.inspectPlayerBusStop(
                route: route,
                at: stopPoint,
                in: world,
                space: space,
                ground: ground,
                realBuses: session.realBuses,
                language: language
            )
        case .ferryPier(let routeID, let pierPoint):
            guard let route = world.ferryRoutes.first(where: { $0.id == routeID }) else { return }
            session.clearSelection()
            stationTag.show(nil, at: nil, seenBy: camera)
            buildingCard = Map3DBuildPreview.inspectFerryPier(
                route: route,
                at: pierPoint,
                in: world,
                space: space,
                ground: ground,
                language: language
            )
        case .cablewayStop(let cablewayID, let stopPoint):
            guard let cableway = world.cableways.first(where: { $0.id == cablewayID }) else { return }
            session.clearSelection()
            stationTag.show(nil, at: nil, seenBy: camera)
            buildingCard = Map3DBuildPreview.inspectCablewayStop(
                cableway: cableway,
                at: stopPoint,
                in: world,
                space: space,
                ground: ground,
                language: language
            )
        }
    }

    private func respondToAlertIn3D(_ alert: MapAlert) {
        buildingCard = nil
        tappedAircraftCard = nil
        let opensLines = session.respond(to: alert)
        if opensLines {
            map3DScreen.panel = .lines
            return
        }
        switch alert.kind {
        case .crowded, .full:
            if alert.station != nil {
                map3DScreen.stationFocus = nil
                map3DScreen.panel = .station
            }
        case .materialsShort:
            if alert.station != nil {
                map3DScreen.stationFocus = StationPanelGroup.answering(alert.kind)
                map3DScreen.panel = .station
            }
        case .trainStuck(let train):
            if session.map3DWorld.train(id: train) != nil {
                session.followTrain(train)
            }
        case .sightWithoutStation(let sight):
            openTourismIn3D(focus: sight)
        case .insolvency:
            map3DScreen.economyFocus = .loans
            map3DScreen.panel = .economy
        case .lineWithoutTrains, .lineLosingMoney:
            map3DScreen.panel = .lines
        }
    }

    /// Any of the game's panels as a sheet over the 3D map. The ones that
    /// are not a sheet on the 2D map have no height of their own there.
    @ViewBuilder
    private func in3DPanelSheet(_ panel: GameScreenState.Panel) -> some View {
        if panel.isSheet, panel != .networkFlow {
            panelContent(panel)
        } else {
            panelContent(panel)
                .gameSheetDetents()
        }
    }

    /// What `panel` shows (``GamePanelContent``), over this map. The
    /// settings' own 3D preview, with no launcher, opens none.
    @ViewBuilder
    private func panelContent(_ panel: GameScreenState.Panel) -> some View {
        if let launcher, let audio = panelAudio ?? audio {
            GamePanelContent(panel: panel, session: session, launcher: launcher, audio: audio, screen: map3DScreen)
                .environment(\.onMap3D, true)
                .environment(overview)
                .environment(miniMapCamera)
        }
    }

    // MARK: - Decision 1840 (UI-B): the layout and the dock

    /// Decision 1857: whole-point quantization for stage geometry probes.
    private nonisolated static func quantized(_ value: CGFloat) -> CGFloat {
        CGFloat(MapStageHUD.quantizedLength(Double(value)))
    }

    private nonisolated static func quantized(_ size: CGSize) -> CGSize {
        let q = MapStageHUD.quantizedSize(width: Double(size.width), height: Double(size.height))
        return CGSize(width: q.width, height: q.height)
    }

    private nonisolated static func quantized(_ insets: EdgeInsets) -> EdgeInsets {
        let q = MapStageHUD.quantizedInsets(
            top: Double(insets.top),
            leading: Double(insets.leading),
            bottom: Double(insets.bottom),
            trailing: Double(insets.trailing)
        )
        return EdgeInsets(top: q.top, leading: q.leading, bottom: q.bottom, trailing: q.trailing)
    }

    private var hud: MapStageHUD {
        stageSize == .zero
            ? MapStageHUD(mode: verticalSizeClass == .compact ? .landscapePhone : .portraitPhone)
            : MapStageHUD(width: Double(stageSize.width), height: Double(stageSize.height))
    }

    private func standsBeside(_ panel: GameScreenState.Panel) -> Bool {
        hud.standsBeside(panel.stageKind(in: session))
    }

    /// The open panel when it stands beside the map.
    private var besidePanel: GameScreenState.Panel? {
        map3DScreen.panel.flatMap { standsBeside($0) ? $0 : nil }
    }

    /// The open panel when it is a sheet. A line's page put away over a
    /// screen with room beside the map leaves the list there.
    private var sheetPanel: Binding<GameScreenState.Panel?> {
        Binding {
            map3DScreen.panel.flatMap { standsBeside($0) ? nil : $0 }
        } set: { panel in
            if let panel {
                map3DScreen.panel = panel
            } else if let open = map3DScreen.panel, !standsBeside(open) {
                if open == .lines, hud.standsBeside(.linesList) {
                    session.closeLineDetails()
                } else {
                    map3DScreen.panel = nil
                }
            }
        }
    }

    private var sidePanelWidth: CGFloat {
        CGFloat(hud.sidePanelWidth(safeWidth: Double(screenWidth)))
    }

    /// The room a phone's column of tools takes at the trailing edge.
    private static let columnRoom: CGFloat = 70

    /// What covers the map's trailing side, besides the margin.
    private var coverTrailing: CGFloat {
        (showsDock && hud.toolsInColumn ? Self.columnRoom : 0)
            + (besidePanel == nil ? 0 : sidePanelWidth + CGFloat(HUDMargins.edge))
    }

    /// Whether the five tools show: not while something else has the bottom
    /// of the screen (a vehicle followed, a tour, a build), nor where there
    /// is nothing to manage (the settings' preview).
    private var showsDock: Bool {
        !Self.screenshotClean && canManage && session.tutorial == nil
            && session.manualDrivePhase == nil && !session.isFollowingVehicle
            && discoveryTour == nil && quickBuildTool == nil && !showsLineDraft
    }

    /// Decision 1848 (UI-D): whether the new line's draft has the bottom of
    /// the screen: while its stations are picked, its panel put away.
    private var showsLineDraft: Bool {
        !Self.screenshotClean && canManage && session.tutorial == nil
            && session.manualDrivePhase == nil && !session.isFollowingVehicle
            && discoveryTour == nil && quickBuildTool == nil
            && session.isPickingLineStops && map3DScreen.panel != .lines
    }

    /// The room the bar at the bottom takes, which a building's card stands
    /// over.
    private var bottomBarDepth: CGFloat {
        if quickBuildTool != nil { return buildsInTwoRows ? 166 : 116 }
        if showsLineDraft { return 126 }
        if hud.toolsInColumn { return 16 }
        return unfoldedTool == nil ? 74 : 126
    }

    /// Decision 1848: the building bar's tools and their controls do not fit
    /// one row on a phone.
    private var buildsInTwoRows: Bool { screenWidth < CGFloat(Map3DBuildBarFit.oneRowWidth) }

    private var showsCompanyBar: Bool {
        launcher != nil && canManage && !Self.screenshotClean && session.tutorial == nil
    }

    @ViewBuilder private var companyBar: some View {
        if let launcher, showsCompanyBar {
            Map3DCompanyBar(session: session, launcher: launcher, screen: map3DScreen, prompts: menuPrompts) {
                // The idle mode is the game screen's, which directs it.
                guard let ambientScreen else { return }
                map3DScreen.panel = nil
                AmbientMode.start(session: session, screen: ambientScreen)
            }
        }
    }

    private func dock(language: DisplayLanguage) -> some View {
        Map3DDock(
            language: language,
            hud: hud,
            openTool: openTool,
            unfolded: unfoldedTool,
            select: selectTool,
            startBuild: enterQuickBuild,
            cameraControls: {
                if hud.toolsInColumn {
                    // Decision 1954: beside the column, not in it: one more
                    // button would reach up to the clock on a phone on its
                    // side.
                    HStack(alignment: .bottom, spacing: 8) {
                        if !Self.screenshotClean {
                            Map3DSantaDroneButton(language: language, launch: launchSantaDrone)
                        }
                        VStack(spacing: 6) { lookButtons(language: language, sleigh: false) }
                    }
                } else {
                    lookButtons(language: language)
                }
            }
        )
    }

    private var openTool: MapStageHUD.Tool? {
        switch map3DScreen.panel {
        case .lines: .lines
        case .station: .stations
        case .fleet: .trains
        case .networkOverview: overview.page == .stations ? .stations : nil
        default: nil
        }
    }

    private func selectTool(_ tool: MapStageHUD.Tool) {
        if tool.unfolds {
            unfoldedTool = unfoldedTool == tool ? nil : tool
            // On a phone the row unfolds where the panel stands.
            if unfoldedTool != nil, hud.toolsInColumn { map3DScreen.panel = nil }
            return
        }
        unfoldedTool = nil
        // The lit tool puts its panel away.
        guard openTool != tool else {
            map3DScreen.panel = nil
            return
        }
        switch tool {
        case .lines:
            map3DScreen.panel = .lines
        case .stations:
            switch MapStageHUD.stationsAction(stationCount: session.map3DWorld.stations.count) {
            // Decision 1847: with none picked, the overview's list of them.
            case .panel:
                if session.selectedStationID == nil { openOverview(page: .stations) } else { openStationIn3D(rename: false) }
            case .build: unfoldedTool = .build
            }
        case .trains:
            map3DScreen.panel = .fleet
        case .build, .camera:
            break
        }
    }

    /// Decision 1840 (H4): a place the game asks to be shown ("show me", the
    /// next town, a crowded section) is flown to here, as a tap on the small
    /// map is. The idle mode's shots of the 2D map are not this one's.
    private func fly(to request: CameraRequest) {
        guard ambientScreen?.ambient == nil, let scene, let view = cameraLink.view else { return }
        leavePhotoFollow()
        let ground = view.ground
        let target = cameraTarget(worldX: Double(request.location.x), worldY: Double(request.location.y), in: scene)
        let isOverHalfSheet = sheetPanel.wrappedValue == .networkOverview
        view.noteCameraInteraction()
        view.fly(reduceMotion: reduceMotion) { current in
            var goal = current
            goal.target = target
            goal.pitch = nil
            if let distance = request.distance3D(viewport: current.viewport) { goal.distance = distance }
            // Decision 1847: not behind the overview's half sheet.
            if isOverHalfSheet { goal = goal.clearOfOverviewSheet() }
            return ground.map { goal.held(over: $0) } ?? goal
        }
    }

    /// The scene's point on the drawn ground at a place of the world.
    private func cameraTarget(worldX: Double, worldY: Double, in scene: Map3DScene) -> Map3DPoint {
        var target = scene.point(worldX: worldX, worldY: worldY, height: 0)
        target.y = scene.drawnGround.height(x: target.x, z: target.z, world: session.map3DWorld)
        return target
    }

    // MARK: - Airport TV Spotter (AIRPORT-TV-SPOTTER)

    private func toggleSpotterTV(language: DisplayLanguage) {
        if spotterTV.isActive {
            stopSpotterTV(stopFollow: true)
        } else {
            startSpotterTV(language: language)
        }
    }

    private func startSpotterTV(language: DisplayLanguage) {
        buildingCard = nil
        tappedAircraftCard = nil
        let candidates = scene.map { feed.followableAircraft(in: $0).map(\.state) } ?? []
        if let picked = spotterTV.start(candidates: candidates) {
            lockSpotterTV(onto: picked, language: language)
        } else {
            spotterTVCard = nil
        }
    }

    private func stopSpotterTV(stopFollow: Bool) {
        let wasActive = spotterTV.isActive
        spotterTV.stop()
        spotterTVCard = nil
        if stopFollow, wasActive, session.isFollowingAircraft {
            session.stopFollowingTrain()
        }
    }

    private func stepSpotterTV(by deltaSeconds: Double, language: DisplayLanguage) {
        guard spotterTV.isActive, let scene else { return }
        let candidates = feed.followableAircraft(in: scene).map(\.state)
        switch spotterTV.step(by: deltaSeconds, candidates: candidates) {
        case .inactive:
            spotterTVCard = nil
        case .waiting:
            spotterTVCard = nil
        case .stay(let live):
            let collection = AirSpotterStore.load()
            let keepNew = spotterTVCard?.state.flight == live.flight && spotterTVCard?.isNewSighting == true
            spotterTVCard = AircraftFlightCard.make(
                from: live,
                in: session.map3DWorld,
                language: language,
                isNewSighting: keepNew,
                spottedCount: collection.count
            )
            if session.followedAircraftID != live.flight {
                session.followAircraft(live)
            }
        case .switchTo(let next):
            lockSpotterTV(onto: next, language: language)
        }
    }

    private func advanceSpotterTV(language: DisplayLanguage) {
        guard spotterTV.isActive, let scene else { return }
        let candidates = feed.followableAircraft(in: scene).map(\.state)
        if let next = spotterTV.nextFlight(candidates: candidates) {
            lockSpotterTV(onto: next, language: language)
        } else {
            spotterTVCard = nil
        }
    }

    private func lockSpotterTV(onto state: Map3DAircraft.State, language: DisplayLanguage) {
        let result = AirSpotterStore.record(state)
        session.followAircraft(state)
        spotterTVCard = AircraftFlightCard.make(
            from: state,
            in: session.map3DWorld,
            language: language,
            isNewSighting: result.isNew,
            spottedCount: result.collection.count
        )
    }

    private func followFromAircraftCard(_ card: AircraftFlightCard) {
        tappedAircraftCard = nil
        buildingCard = nil
        session.followAircraft(card.state)
    }

    #if DEBUG
    /// Decision 702: the Debug app's `-screenshot-3d-follow-aircraft`
    /// follows the aircraft landing, leaving or taxiing nearest the
    /// middle of the view, once there is one (a finger cannot be put on
    /// a moving aircraft by a test).
    /// Decision 771: `-screenshot-3d-follow-air-route`, a company route's.
    private func followAircraftForScreenshot() async {
        let route = ProcessInfo.processInfo.arguments.contains("-screenshot-3d-follow-air-route")
        guard route || ProcessInfo.processInfo.arguments.contains("-screenshot-3d-follow-aircraft") else { return }
        while !Task.isCancelled, !session.isFollowingAircraft {
            if let scene, let target = cameraLink.camera?.target, let found = feed.aircraft(nearest: target, in: scene, route: route) {
                session.followAircraft(found.state)
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
    #endif

    /// Decision 606: tells the idle mode when the built map first shows
    /// its real train on built ground, and passes it on when it has not
    /// been found for ``AmbientDirector/realTrainLostChecks`` checks in a
    /// row, a second apart, or found where the ground round it is not
    /// built for ``AmbientDirector/realTrainBareChecks`` (``AmbientDirector/RealTrainWatch``).
    private func watchRealTrain() async {
        guard let id = ambientScreen?.ambient?.realTrain else { return }
        var watch = AmbientDirector.RealTrainWatch()
        while !Task.isCancelled, ambientScreen?.ambient?.realTrain == id {
            try? await Task.sleep(for: .seconds(1))
            guard let scene else { continue }
            let pose = feed.realTrainPose(id, in: scene)
            let built = pose.map { cameraLink.view?.trainGroundBuilt?($0.rail) ?? true } ?? false
            switch watch.check(found: pose != nil, built: built) {
            case .waiting:
                break
            case .seen:
                if ambientScreen?.ambient?.realTrainSeen == false {
                    // The corner line naming it fades in as it shows.
                    withAnimation(reduceMotion ? nil : MotionRule.ambientCut.animation) { ambientScreen?.ambient?.realTrainSeen = true }
                }
            case .lost:
                ambientScreen?.ambient?.lostRealTrain = id
                return
            }
        }
    }

    /// Decision 403: the driving display of the train followed.
    private var driver: Map3DDriverHUD? {
        session.followedTrain.flatMap { session.map3DWorld.map3DDriverHUD(of: $0.id, in: DisplayLanguage.app) }
    }

    /// Decision 313, later: the world point the scene is built round.
    private var focus: (x: Double, y: Double)? {
        (handedOver ?? openedAt).map { (x: $0.x, y: $0.y) }
    }

    /// Decision 313: the 2D map's view where this one looks, for `go`; or,
    /// before the scene is up, just closes.
    private func leave(to go: (Map3DHandoff.Plan) -> Void) {
        guard let scene, let camera = cameraLink.camera else { return close() }
        go(Map3DHandoff.plan(from: camera, in: scene))
    }
}

/// Decision 1944: the 3D map's name for VoiceOver, with the place under the
/// camera. A modifier of its own: a new place redraws this, not the screen
/// (``Map3DCurrentPlaceState``).
private struct Map3DViewVoiceOver: ViewModifier {
    let currentPlace: Map3DCurrentPlaceState
    let language: DisplayLanguage

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(Text(verbatim: Map3DFollow.mapLabel(place: currentPlace.place, in: language)))
    }
}

/// Extracted sub-view of ``Map3DPreviewScreen`` to keep SwiftUI's Debug-build
/// stack frame small (prevents main-thread stack overflow when entering 3D).
private struct Map3DOverlaysStack: View {
    let session: GameSession
    let language: DisplayLanguage
    let photoModeOpen: Bool
    let ambientActive: Bool
    let screenshotClean: Bool
    let driving: Bool
    let canManageIn3D: Bool
    let isQuickBuilding: Bool
    /// Decision 1848: whether a tap picks a station now, for a new line's
    /// draft or a train: the stations' pins stay, and nothing else a finger
    /// would meet on the way to them.
    let picksStations: Bool
    /// The room the dock takes at the bottom, and what stands down the
    /// trailing edge: a building's card keeps clear of both.
    let dockDepth: CGFloat
    /// Extra room for the bottom-leading overflow alert pill past a leading
    /// small map or above an upright phone's bottom dock.
    let foldedAlertLeading: CGFloat
    let foldedAlertBottom: CGFloat
    let coverTrailing: CGFloat
    let canOpenAirports: Bool
    let builtReady: Bool
    let modelsReady: Bool
    let trainLabels: Map3DTrainLabelState
    let airportMarks: Map3DAirportMarkState
    let alertBubbles: Map3DAlertBubblesState
    let transitMarks: Map3DTransitMarkState
    let stationTag: Map3DStationTagState
    let edgeLabels: Map3DCompassEdgeLabelsState
    let showsAheadAtEdge: Bool
    let activeBuilding: Map3DBuildingCard?
    let onTapTrain: (TrainID) -> Void
    let onTapTrainCab: (TrainID) -> Void
    let onOpenAirports: () -> Void
    let onSelectAlert: (MapAlert) -> Void
    let onSelectTransitMark: (Map3DTransitMarks.Anchor) -> Void
    let onOpenStation: (_ rename: Bool) -> Void
    let onEditBusRoute: (BusRouteID) -> Void
    let onOpenLinkedStation: (StationID) -> Void
    let onDismissBuilding: () -> Void

    var body: some View {
        ZStack {
            if !photoModeOpen {
                Map3DTrainLabelsView(
                    state: trainLabels,
                    session: session,
                    onTap: (!ambientActive && canManageIn3D && !isQuickBuilding && !picksStations && !session.isFollowingVehicle && !driving)
                        ? onTapTrain
                        : nil,
                    onTapCab: onTapTrainCab
                )
                .ignoresSafeArea()
            }
            if !ambientActive, !screenshotClean, !photoModeOpen {
                Map3DAirportMarksView(
                    state: airportMarks,
                    open: canOpenAirports ? onOpenAirports : nil
                )
                .ignoresSafeArea()
            }
            if !ambientActive, !screenshotClean, !photoModeOpen,
               canManageIn3D, !isQuickBuilding || picksStations, !session.isFollowingVehicle, !driving, session.tutorial == nil {
                Map3DTransitMarksView(
                    state: transitMarks,
                    session: session,
                    language: language,
                    onSelect: onSelectTransitMark
                )
            }
            if !ambientActive, !screenshotClean, !photoModeOpen, !session.isFollowingVehicle, !driving {
                Map3DCompassEdgeLabelsOverlay(state: edgeLabels, language: language, showsAhead: showsAheadAtEdge)
            }
            if !ambientActive, !screenshotClean, !photoModeOpen,
               canManageIn3D, !isQuickBuilding, !picksStations, !session.isFollowingVehicle, !driving, session.tutorial == nil {
                Map3DAlertBubblesView(
                    state: alertBubbles,
                    language: language,
                    foldedLeadingClearance: foldedAlertLeading,
                    foldedBottomClearance: foldedAlertBottom,
                    onSelect: onSelectAlert
                )
            }
            if canManageIn3D, !isQuickBuilding, !picksStations, !ambientActive, !photoModeOpen {
                Map3DStationTagView(state: stationTag, session: session, open: onOpenStation)
                    .ignoresSafeArea()
            }
            if let activeBuilding,
               activeBuilding.category != .station || !canManageIn3D || stationTag.station == nil {
                let showsBottomDock = !screenshotClean && canManageIn3D && session.tutorial == nil && !session.isFollowingVehicle && !driving
                Map3DBuildingCardOverlay(
                    card: activeBuilding,
                    language: language,
                    bottomClearance: showsBottomDock ? dockDepth : 16,
                    onEditBusRoute: canManageIn3D ? onEditBusRoute : nil,
                    onOpenStation: canManageIn3D ? onOpenLinkedStation : nil,
                    dismiss: onDismissBuilding
                )
                .padding(.trailing, coverTrailing)
            }
            if !builtReady {
                ProgressView()
                    .controlSize(.large)
                    .accessibilityIdentifier("map3D.loading")
            } else if !modelsReady {
                Color.clear
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: language.text("Loading trains", "列車載入中")))
                    .accessibilityIdentifier("map3D.trainsLoading")
            }
        }
    }
}

/// Extracted top HUD strip of ``Map3DPreviewScreen`` (keeps stack frame tiny).
private struct Map3DTopBarStack<PlaceButtons: View, LookButtons: View, AircraftCard: View, CompanyBar: View>: View {
    let session: GameSession
    let language: DisplayLanguage
    let verticalSizeClass: UserInterfaceSizeClass?
    let driving: Bool
    let driver: Map3DDriverHUD?
    let hud: MapStageHUD
    /// How wide the map is, for ``barHasOwnRow``.
    let mapWidth: CGFloat
    let showsLookButtons: Bool
    /// Decision 2303: while building, what a command did stands over the
    /// building bar instead.
    let showsMessages: Bool
    /// Decision 1903 (``MapStageHUD/OwnControls/joinsClockToSpeed``).
    let joinsClockToSpeed: Bool
    /// The speed alone, not the clock and the place under it: beside a panel
    /// on a phone, which needs their height.
    let foldsClock: Bool
    let coverTrailing: CGFloat
    let showsAircraftCard: Bool
    let screenshotClean: Bool
    let compass: Map3DCompassState
    let currentPlace: Map3DCurrentPlaceState
    let edgeLabels: Map3DCompassEdgeLabelsState
    let stats: Map3DStatsState
    @Binding var followView: Map3DFollow.View
    let reduceMotion: Bool
    @ViewBuilder let placeButtons: () -> PlaceButtons
    @ViewBuilder let lookButtons: () -> LookButtons
    @ViewBuilder let aircraftCard: () -> AircraftCard
    @ViewBuilder let companyBar: () -> CompanyBar
    let takePhoto: () -> Void
    let onClockDepth: (CGFloat) -> Void
    /// Decision 2452: the settings' Show Frame Rate, as the 2D map's readout
    /// (``MapView``) follows it.
    @AppStorage(MapAmbienceSettings.frameRateKey) private var showsFrameRate = false

    /// The company bar's width, its own wherever it stands.
    @State private var barWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .footnote) private var clockCorner = CGFloat(MapStageHUD.clockCornerWidth)
    @ScaledMetric(relativeTo: .footnote) private var joinedClockCorner = CGFloat(MapStageHUD.joinedClockCornerWidth)

    /// Decision 2572: under the clock where it does not fit beside it.
    private var barHasOwnRow: Bool {
        hud.companyBarHasOwnRow(
            safeWidth: Double(mapWidth), bar: Double(barWidth), corner: Double(joinsClockToSpeed ? joinedClockCorner : clockCorner)
        )
    }

    /// The row's middle on a phone on its side is the driving strip's, or a
    /// flight's card's, while there is one.
    private var middleIsTaken: Bool {
        verticalSizeClass == .compact && (driving || driver != nil || showsAircraftCard)
    }

    /// The bar, with the place ahead under it when the map is only looked
    /// over (``Map3DCompassEdgeLabelsOverlay`` shows none on a ride either).
    private var companyBarOverAheadLabel: some View {
        companyBar().overlay(alignment: .bottom) {
            if !driving, !session.isFollowingVehicle {
                Map3DAheadLabelUnderBar(session: session, state: edgeLabels, language: language, showsMessages: showsMessages)
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            CGFloat(MapStageHUD.quantizedLength(Double($0.size.width)))
        } action: { barWidth = $0 }
    }

    var body: some View {
        // Decision 1997: only whether it faces north is read here, not the
        // turn, which changes every frame.
        let compassPlace = hud.compassPlace(
            facesNorth: compass.facesNorth, isFollowing: session.isFollowingVehicle, isDriving: driving,
            hasLookButtons: showsLookButtons, isScreenshotClean: screenshotClean
        )
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                if verticalSizeClass == .compact {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 8) {
                            placeButtons()
                            if compassPlace == .underButtons {
                                Map3DCompassButton(state: compass, language: language)
                            }
                        }
                        if showsLookButtons {
                            VStack(spacing: 8) { lookButtons() }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        placeButtons()
                        if showsLookButtons {
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 8) { lookButtons() }
                                if compassPlace == .besideLookButtons {
                                    Map3DCompassButton(state: compass, language: language)
                                }
                            }
                        }
                        if compassPlace == .underButtons {
                            Map3DCompassButton(state: compass, language: language)
                        }
                    }
                }
                Spacer(minLength: 8)
                if verticalSizeClass == .compact, !driving, let driver {
                    Map3DDriverStrip(hud: driver, world: session.map3DWorld)
                        .transition(.card(from: .top, reduceMotion: reduceMotion))
                    Spacer(minLength: 8)
                } else if verticalSizeClass == .compact, driving {
                    Map3DDriveHeading(session: session, view: $followView, takePhoto: takePhoto)
                        .transition(.card(from: .top, reduceMotion: reduceMotion))
                    Spacer(minLength: 8)
                } else if verticalSizeClass == .compact, showsAircraftCard {
                    aircraftCard()
                        .transition(.card(from: .top, reduceMotion: reduceMotion))
                    Spacer(minLength: 8)
                }
                if !barHasOwnRow, !middleIsTaken {
                    companyBarOverAheadLabel
                    Spacer(minLength: 8)
                }
                let corner = joinsClockToSpeed
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 6))
                    : AnyLayout(VStackLayout(alignment: .trailing, spacing: 6))
                corner {
                    SpeedControl(session: session, tutorialTarget: nil)
                        .environment(\.onMap3D, true)
                        .padding(4)
                        .background {
                            Color.clear.glassBackground(in: Capsule())
                        }
                        .accessibilityIdentifier("map3D.speed")
                        // Decision 1903: the strip beside it, which takes
                        // all it is offered, broke "10×" into two lines.
                        .fixedSize(horizontal: joinsClockToSpeed, vertical: false)
                    if !foldsClock, joinsClockToSpeed {
                        Map3DClockPlaceCard(session: session, currentPlace: currentPlace, showsPlace: !screenshotClean)
                    } else if !foldsClock {
                        Map3DClock(session: session)
                        if !screenshotClean {
                            Map3DCurrentPlaceBadge(state: currentPlace, language: language)
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) {
                    CGFloat(MapStageHUD.quantizedLength(Double($0.size.height)))
                } action: { onClockDepth($0) }
                // Under the corner, not in the row's height or its width.
                .overlay(alignment: .bottomTrailing) {
                    if !screenshotClean, showsFrameRate, joinsClockToSpeed, !foldsClock {
                        Map3DHangsBelow(gap: 4) {
                            Map3DStatsButton(state: stats, isSmall: true)
                        }
                    }
                }
                if !screenshotClean, showsFrameRate, !joinsClockToSpeed {
                    Map3DStatsButton(state: stats)
                }
            }
            if barHasOwnRow, !middleIsTaken {
                companyBarOverAheadLabel
                    .padding(.top, 8)
                    .onAppear { edgeLabels.isUnderBarRow = verticalSizeClass == .compact }
                    .onChange(of: verticalSizeClass) { edgeLabels.isUnderBarRow = verticalSizeClass == .compact }
                    .onDisappear { edgeLabels.isUnderBarRow = false }
            }
            if compassPlace == .ownRow {
                // Before the banner, so a message does not move it.
                Map3DCompassButton(state: compass, language: language)
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !screenshotClean, showsMessages {
                // Decision 1840: what a command here did, or why not. The 2D
                // map's banner under it tells VoiceOver.
                StatusBanner(session: session, announces: false)
                    .padding(.top, 8)
                    .padding(.trailing, coverTrailing)
            }
            if verticalSizeClass != .compact, !driving, let driver {
                Map3DDriverStrip(hud: driver, world: session.map3DWorld)
                    .padding(.top, 8)
                    .padding(.trailing, coverTrailing)
                    .transition(.card(from: .top, reduceMotion: reduceMotion))
            }
            if verticalSizeClass != .compact, driving {
                Map3DDriveHeading(session: session, view: $followView, takePhoto: takePhoto)
                    .padding(.top, 8)
                    .padding(.trailing, coverTrailing)
                    .transition(.card(from: .top, reduceMotion: reduceMotion))
            }
            if !driving, let prompt = driver?.promptText(in: language) {
                Map3DDriverPrompt(text: prompt)
                    .padding(.top, 8)
                    .transition(.card(from: .top, reduceMotion: reduceMotion))
            }
        }
    }
}

/// Decision 2558: the place the map looks towards, under the company bar
/// (``MapStageHUD/aheadLabelPlace(hasCompanyBar:middleIsTaken:showsMessage:)``).
/// It reads the message and the label in its own body, so neither draws the
/// whole top row again.
private struct Map3DAheadLabelUnderBar: View {
    let session: GameSession
    let state: Map3DCompassEdgeLabelsState
    let language: DisplayLanguage
    /// Whether a message would stand under the top row, where the label hangs.
    let showsMessages: Bool

    var body: some View {
        let place = MapStageHUD.aheadLabelPlace(
            hasCompanyBar: true, middleIsTaken: false, showsMessage: showsMessages && session.message != nil
        )
        if place == .underCompanyBar, let ahead = state.labels.ahead {
            Map3DHangsBelow(gap: 8) {
                Map3DEdgePill(label: ahead, language: language, accessibilityID: "map3D.edgeLabel.ahead")
            }
            .allowsHitTesting(false)
        }
    }
}

/// Decision 1903: hangs its view under the line it is placed on, taking no
/// height there. A `Layout` and not an alignment guide, whose closure SwiftUI
/// may call off the main thread (CRASHSWEEP-3).
private struct Map3DHangsBelow: Layout {
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: subviews.first?.sizeThatFits(.unspecified).width ?? 0, height: 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.minY + gap), anchor: .topLeading, proposal: .unspecified)
    }
}

/// Extracted bottom HUD strip of ``Map3DPreviewScreen`` (keeps stack frame tiny).
private struct Map3DBottomBarStack<AircraftCard: View, Dock: View>: View {
    let session: GameSession
    let language: DisplayLanguage
    let hud: MapStageHUD
    let verticalSizeClass: UserInterfaceSizeClass?
    let driving: Bool
    let driver: Map3DDriverHUD?
    let looksAtStop: Bool
    let showsAircraftCard: Bool
    let screenshotClean: Bool
    let canManageIn3D: Bool
    let showsIn3DGestureHint: Bool
    /// Decision 1866: `nil` on a map only looked at.
    let stationMaster: Map3DStationMaster?
    let quickBuildTool: Map3DQuickBuildTool?
    let buildsInTwoRows: Bool
    /// How wide the map is, for the building bar (``Map3DBuildBarFit``).
    let mapWidth: CGFloat
    /// Decision 1848: a new line is being picked, its bar in the dock's place.
    let showsLineDraft: Bool
    let discoveryTour: RailDiscoveryTour?
    let cameraSpots: [CameraSpot]
    let miniMap: MiniMap?
    let miniMapCamera: Map3DMiniMapState
    /// Decision 1847: opens the network overview; `nil` where it has none.
    let openOverview: (() -> Void)?
    let overview: NetworkOverviewState
    @Binding var followView: Map3DFollow.View
    /// Decision 1890: ``followView`` for a train's bar, whose Cab button
    /// tapped again goes back out of the cab.
    @Binding var trainView: Map3DFollow.View
    /// Decision 2258: the window seat picked in a train.
    let windowSeats: Map3DWindowSeats
    /// Decision 2583: the landmarks coming by the window.
    let windowSights: Map3DWindowSightsState
    let reduceMotion: Bool
    /// Decision 1954: Santa's sleigh flown by the player, and its taking
    /// over from the pass followed.
    let santaDrone: Map3DSantaDroneControl
    let takeSantaReins: () -> Void
    @ViewBuilder let aircraftCard: () -> AircraftCard
    @ViewBuilder let dock: () -> Dock
    let takePhoto: () -> Void
    let openPhotoMode: () -> Void
    let stopSpotterTV: () -> Void
    let stepDiscoveryTour: (_ forward: Bool) -> Void
    let bookmarkCurrentSpot: (RealWorldFrame) -> Void
    let closeTour: () -> Void
    let dismissGestureHint: () -> Void
    let startQuickBuild: (Map3DQuickBuildTool) -> Void
    let closeQuickBuild: () -> Void
    let openLandMap: () -> Void
    let makeBuiltLine: () -> Void
    let openLines: () -> Void
    let confirmLineDraft: () -> Void
    let onMiniMapTap: (MiniMap.WorldPoint) -> Void
    let onMiniMapDrag: (MiniMap.WorldPoint) -> Void
    let onMiniMapWidth: (CGFloat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if driving {
                Map3DDrivePanel(session: session, view: followView, looksAtStop: looksAtStop)
                    .padding(.bottom, 8)
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            } else if let driver, !hud.joinsSpeedToBar {
                HStack {
                    Map3DSpeedCard(hud: driver)
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 8)
                .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            }
            if verticalSizeClass != .compact, showsAircraftCard {
                HStack {
                    aircraftCard()
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 8)
                .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            }
            // Decision 1866: the station master stands in this row too, kept
            // there while out of sight, so it remembers what it has said.
            if miniMap != nil || openOverview != nil || stationMaster != nil {
                HStack(alignment: .bottom, spacing: 8) {
                    if !hud.miniMapLeads, let stationMaster { stationMaster }
                    // Decision 1840: on a phone on its side the tools have
                    // the trailing edge.
                    if !hud.miniMapLeads { Spacer(minLength: 0) }
                    // Decision 1847: the overview's button stands off the
                    // small map's top trailing corner, over none of it: above
                    // it, or beside it where the height is short.
                    let corner = hud.miniMapLeads
                        ? AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                        : AnyLayout(VStackLayout(alignment: .trailing, spacing: 8))
                    corner {
                        if !hud.miniMapLeads, let openOverview {
                            NetworkOverviewOpenButton(language: language, isAlone: miniMap == nil, lit: overview, open: openOverview)
                        }
                        if let miniMap {
                            Map3DMiniMapOverlay(
                                map: miniMap,
                                state: miniMapCamera,
                                language: language,
                                longestSide: verticalSizeClass == .compact ? 96 : MiniMapView.longestSide,
                                leads: hud.miniMapLeads,
                                onTap: onMiniMapTap,
                                onDrag: onMiniMapDrag
                            )
                        }
                        if hud.miniMapLeads, let openOverview {
                            NetworkOverviewOpenButton(language: language, isAlone: miniMap == nil, lit: overview, open: openOverview)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) {
                        CGFloat(MapStageHUD.quantizedLength(Double($0.size.width)))
                    } action: { onMiniMapWidth($0) }
                    if hud.miniMapLeads {
                        if let stationMaster { stationMaster }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.bottom, miniMap != nil || openOverview != nil || stationMaster?.isCovered == false ? 8 : 0)
            }
            if !driving, let greeting = session.tourTrainGreeting {
                Map3DTourGreeting(greeting: greeting, session: session)
                    .padding(.bottom, 8)
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            }
            if driving {
                EmptyView()
            } else if let train = session.followedTrainID.flatMap({ session.map3DWorld.train(id: $0) }), train.position != nil {
                // Decision 2361: ``GameSession/followedTrain`` as the 3D map
                // is told of it, so that a new name shows at once.
                if Map3DWindowSights.allows(view: followView) {
                    Map3DWindowSightStrip(train: train, session: session, state: windowSights, reduceMotion: reduceMotion)
                        .id(train.id)
                }
                Map3DFollowBar(train: train, session: session, view: $trainView, seats: windowSeats, takePhoto: takePhoto,
                               openPhotoMode: openPhotoMode, gauge: hud.joinsSpeedToBar ? driver : nil)
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            } else if let bus = session.busFollowBar {
                Map3DBusFollowBar(facts: bus, session: session, view: $followView, takePhoto: takePhoto)
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            } else if let cabin = session.cabinFollowBar {
                Map3DCabinFollowBar(facts: cabin, session: session, view: $followView, takePhoto: takePhoto)
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            } else if let ferry = session.ferryFollowBar {
                Map3DFerryFollowBar(facts: ferry, session: session, view: $followView, takePhoto: takePhoto)
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            } else if session.followedAircraftID == SantaSleighDrone.flight {
                Map3DSantaDroneOverlay(control: santaDrone, language: language, openPhotoMode: openPhotoMode) {
                    session.stopFollowingTrain()
                }
                .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            } else if let aircraft = session.aircraftFollowBar {
                Map3DAircraftFollowBar(facts: aircraft, session: session, view: $followView, takePhoto: takePhoto, takeReins: takeSantaReins) {
                    stopSpotterTV()
                }
                .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            } else if let tour = discoveryTour, let spot = tour.currentSpot, !screenshotClean {
                let frame = RealWorldFrame(world: session.map3DWorld)
                let bookmarked = frame.map { RailDiscovery.isBookmarked(spot, in: cameraSpots, frame: $0) } ?? false
                RailDiscoveryTourCapsule(
                    tour: tour,
                    isBookmarked: bookmarked,
                    canBookmark: frame != nil && cameraSpots.count < CameraSpotStore.maximumSpots,
                    language: language,
                    onPrevious: { stepDiscoveryTour(false) },
                    onNext: { stepDiscoveryTour(true) },
                    onBookmark: {
                        if let frame { bookmarkCurrentSpot(frame) }
                    },
                    onClose: closeTour
                )
                .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            } else if !screenshotClean, canManageIn3D, session.tutorial == nil {
                if let quickBuildTool {
                    // Decision 2303: in one column with the bar and its
                    // words, so neither ever lies over the other.
                    StatusBanner(session: session, announces: false)
                    Map3DBuildBar(
                        session: session,
                        language: language,
                        activeTool: quickBuildTool,
                        isNarrow: buildsInTwoRows,
                        width: mapWidth,
                        switchTool: startQuickBuild,
                        openOverview: openLandMap,
                        makeBuiltLine: makeBuiltLine,
                        close: closeQuickBuild
                    )
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else if showsLineDraft {
                    Map3DLineDraftBar(session: session, language: language, openLines: openLines, confirm: confirmLineDraft)
                        .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else {
                    if showsIn3DGestureHint {
                        Button(action: dismissGestureHint) {
                            HStack(spacing: 6) {
                                Text(verbatim: gestureHintText())
                                    .font(.footnote)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Image(systemName: "xmark.circle.fill")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .glassBackground(in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.bottom, 8)
                        .accessibilityIdentifier("map3D.gestureHint")
                        .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                    }
                    // On a phone on its side it stands down the trailing
                    // edge instead (``Map3DTrailingStack``).
                    if !hud.toolsInColumn {
                        dock()
                            .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                    }
                }
            } else if !screenshotClean {
                Text(verbatim: gestureHintText())
                    .font(.footnote)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassBackground(in: Capsule())
            }
        }
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: session.tourTrainGreeting)
    }

    private func gestureHintText() -> String {
        language.text("Pinch closer to tilt the map, and push two fingers up to tilt it more. Drag to move, two fingers to turn.",
                      "兩指拉近，地圖就會傾斜；兩指往上推，斜得更多。拖曳移動，兩指旋轉。")
    }
}

/// Decision 1840 (UI-B): what stands down the 3D map's trailing edge: a panel
/// beside the map, under the clock, and a phone's column of tools, at the
/// bottom.
private struct Map3DTrailingStack<PanelContent: View, Column: View>: View {
    let panel: GameScreenState.Panel?
    let panelWidth: CGFloat
    let topDepth: CGFloat
    let showsColumn: Bool
    let reduceMotion: Bool
    @ViewBuilder let panelContent: (GameScreenState.Panel) -> PanelContent
    @ViewBuilder let column: () -> Column

    var body: some View {
        HStack(alignment: .bottom, spacing: CGFloat(HUDMargins.edge)) {
            Spacer(minLength: 0)
            if let panel {
                panelContent(panel)
                    .frame(width: panelWidth)
                    .frame(maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay {
                        HUDHairline(shape: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .padding(.top, topDepth + CGFloat(HUDMargins.edge))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("map3D.panel")
                    .transition(.card(from: .trailing, fades: false, reduceMotion: reduceMotion))
            }
            if showsColumn {
                column()
                    .transition(.card(from: .trailing, reduceMotion: reduceMotion))
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: panel)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: showsColumn)
    }
}

/// Decision 1840 (UI-B): what running the company from the 3D map needs
/// besides its controls: what the game menu opens and asks, a place to be
/// shown flown to, and the figures of an open panel kept up to date.
private struct Map3DManagement: ViewModifier {
    let session: GameSession
    let launcher: GameLauncher?
    @Bindable var screen: GameScreenState
    let prompts: GameMenuPrompts
    /// Whether a panel or a card with the world's figures is open.
    let showsWorldFigures: Bool
    @Binding var isCoverPresented: Bool
    let fly: (CameraRequest) -> Void
    let leaveForTutorial: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: screen.panel) { old, _ in
                screen.panelDidClose(old, in: session)
            }
            // Decision 1866: the first line's steps name what comes after the
            // lines panel is open, this map's as the 2D map's.
            .onChange(of: screen.panel == .lines, initial: true) { _, shown in
                session.linesPanelDidChange(isShown: shown)
            }
            .onChange(of: session.cameraRequest) { _, request in
                if let request { fly(request) }
            }
            // The tutorial points at the 2D map's controls.
            .onChange(of: session.tutorial == nil) { _, none in
                if !none { leaveForTutorial() }
            }
            .background {
                if showsWorldFigures { Map3DPanelFreshness(session: session) }
            }
            .fullScreenCover(isPresented: $screen.showsTrainGarage, onDismiss: {
                isCoverPresented = screen.showsTrainGarage || screen.cityPreview != nil
            }) {
                TrainShowcaseScreen(close: { screen.showsTrainGarage = false })
                    .onAppear { isCoverPresented = true }
            }
            .fullScreenCover(item: $screen.cityPreview, onDismiss: {
                isCoverPresented = screen.showsTrainGarage || screen.cityPreview != nil
            }) { area in
                CityView3D(area: area, close: { screen.cityPreview = nil })
                    .onAppear { isCoverPresented = true }
            }
            .modifier(Map3DMenuPrompts(session: session, launcher: launcher, prompts: prompts))
    }
}

/// Decision 1866: the 3D map gives way to the 2D one once the player, in the
/// settings open over it, has turned 3D off and put them away
/// (``MapStage/closes3D(openedAs:)``).
private struct Map3DStageWatch: ViewModifier {
    let stage: MapStage
    @Binding var asOpened: MapStage?
    let isPanelOpen: Bool
    let leave: () -> Void

    func body(content: Content) -> some View {
        let leaves = !isPanelOpen && (asOpened.map { stage.closes3D(openedAs: $0) } ?? false)
        content
            .onAppear { asOpened = stage }
            .onChange(of: leaves) { _, leaves in
                if leaves { leave() }
            }
    }
}

/// Decision 1859: the tool chosen, watched for the building bar to follow;
/// apart from the screen's own list of changes, too long for the compiler
/// with them.
private struct Map3DToolWatch: ViewModifier {
    let session: GameSession
    let quickToolChanged: (Map3DQuickBuildTool?) -> Void
    let startedFollowing: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: session.map3DQuickBuildTool) { _, tool in quickToolChanged(tool) }
            // Decision 2173: riding along with a train is an opening mission.
            .onChange(of: session.followedTrain?.id, initial: true) { _, train in
                if train != nil { session.noteOpeningDeed(.rode) }
            }
            .onChange(of: session.isFollowingVehicle) { _, follows in
                if follows { startedFollowing() }
            }
    }
}

/// Decision 2261: a ride in the train followed unlocks the food of the
/// station it ends at (``PassportRideRecorder``). A view of its own, so a
/// tick works out nothing else; the settings' own 3D preview, which has no
/// passport, watches nothing.
private struct Map3DPassportRideWatch: ViewModifier {
    let session: GameSession
    let stamps: StationStampRecords?
    let view: Map3DFollow.View?

    func body(content: Content) -> some View {
        content.background {
            if let stamps { Map3DPassportRides(session: session, stamps: stamps, view: view) }
        }
    }
}

private struct Map3DPassportRides: View {
    let session: GameSession
    let stamps: StationStampRecords
    let view: Map3DFollow.View?
    @State private var rides = PassportRideRecorder()

    private struct Moment: Equatable {
        let now: GameTime
        let train: TrainID?
        let view: Map3DFollow.View?
    }

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: Moment(now: session.map3DWorld.clock.now, train: session.followedTrainID, view: view), initial: true) { _, _ in
                rides.observe(session, view: view, beside: stamps)
            }
    }
}

/// ``GameMenuPromptsHost`` where there is a launcher, which the settings'
/// own 3D preview has not.
private struct Map3DMenuPrompts: ViewModifier {
    let session: GameSession
    let launcher: GameLauncher?
    let prompts: GameMenuPrompts

    func body(content: Content) -> some View {
        if let launcher {
            content.modifier(GameMenuPromptsHost(session: session, launcher: launcher, prompts: prompts, isActive: true))
        } else {
            content
        }
    }
}

/// While a panel is open over the 3D map: tells it of the world's changes
/// (``GameSession/refreshPanelsOverMap3D()``), at once after a command and
/// once a second as the game runs. A view of its own, so a tick works out
/// nothing else.
private struct Map3DPanelFreshness: View {
    let session: GameSession

    var body: some View {
        let _ = session.map3DWorld.clock
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: session.commandRevision) { _, _ in
                session.refreshPanelsOverMap3D()
            }
            .task {
                while !Task.isCancelled {
                    session.refreshPanelsOverMap3D()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }
}

/// Playable 3D (Step 2): non-observable main-actor memo cache for the active
/// 3D build preview mesh and demolition wireframe, issuing monotonic revisions
/// so 600× clock ticks never re-sample terrain or compare vertex arrays.
@MainActor
private final class Map3DBuildPreviewCache {
    struct PreviewFingerprint: Equatable {
        let length: Int64
        let startHeight: Int64
        let endHeight: Int64
        let costAmount: Int64?
        let hasProblem: Bool
        let pointCount: Int
        let firstPoint: WorldCoordinate?
        let lastPoint: WorldCoordinate?
        let crossoverCount: Int
        let unbuiltCount: Int
        let tracedDouble: Bool?
    }

    struct Key: Equatable {
        let sceneVersion: Int
        let renderedEdgeCount: Int
        let renderedLastEdgeID: TrackEdgeID?
        let renderedPlatformCount: Int
        let renderedLastPlatform: TrackPlatform?
        let renderedBuildingCount: Int
        let renderedLastBuildingID: PlacedBuildingID?
        let worldEdgeCount: Int
        let worldLastEdgeID: TrackEdgeID?
        let worldPlatformCount: Int
        let worldLastPlatform: TrackPlatform?
        let worldBuildingCount: Int
        let worldLastBuildingID: PlacedBuildingID?
        let quickBuildTool: Map3DQuickBuildTool?
        let networkStart: NetworkAnchor?
        let networkEnd: NetworkAnchor?
        let previewFingerprint: PreviewFingerprint?
        let networkBuildsDouble: Bool
        let networkSystem: TrackSystem
        let networkGauge: TrackGauge?
        let networkStructure: TrackStructure
        let networkHeight: Int64
        let platformEdge: TrackEdgeID?
        let platformStart: Int64?
        let platformEnd: Int64?
        let platformSite: PlanPoint?
        let stationLayout: StationLayout?
        let platformCars: Int
        let canBuildStation: Bool
        let buildingSite: PlanPoint?
        let buildingKind: PlacedBuildingKind?
        let buildingLook: Int
        let buildingCanBuild: Bool
        let buildingClearedCount: Int
        let selectedStation: StationID?
        let removedTrack: TrackEdgeID?
        let trainStation: StationID?
        let draftStations: [StationID]
        let toolPreview: Map3DToolPreview?
        let toolBackdrop: Map3DToolBackdrop?
        let pendingSquare: CellPosition?
    }

    struct DemolitionKey: Equatable {
        let sceneVersion: Int
        let clearedIDs: [PlacedBuildingID]
        let costAmount: Int64?
        let language: DisplayLanguage
    }

    private var lastKey: Key?
    private var lastMesh: Map3DBuildPreview.Mesh?
    private var lastRevision: UInt64 = 0
    private var nextRevision: UInt64 = 1
    private var lastResolvedTrackKey: (sceneVersion: Int, worldEdgeCount: Int, worldPlatformCount: Int, start: NetworkAnchor, end: NetworkAnchor)?

    private var lastDemolitionKey: DemolitionKey?
    private var lastDemolitionCard: Map3DBuildingCard?
    private var lastDemolitionRevision: UInt64 = 0
    private var lastTappedCardID: String?
    private var lastTappedCardRevision: UInt64 = 0
    private var nextWireframeRevision: UInt64 = 1

    func heldPreview(
        sceneVersion: Int,
        worldEdgeCount: Int,
        worldPlatformCount: Int,
        start: NetworkAnchor,
        end: NetworkAnchor
    ) -> (mesh: Map3DBuildPreview.Mesh?, revision: UInt64)? {
        guard let held = lastResolvedTrackKey,
              held.sceneVersion == sceneVersion,
              held.worldEdgeCount == worldEdgeCount,
              held.worldPlatformCount == worldPlatformCount,
              held.start == start,
              held.end == end,
              lastMesh != nil else {
            return nil
        }
        return (lastMesh, lastRevision)
    }

    private var lastPendingSquare: CellPosition?

    /// Decision 2454: the square what was just built is drawn in full round:
    /// the last one while `looked` is within two of it (2 km, less than
    /// ``Map3DBuildPreview/pendingNear``), so panning does not make it anew.
    func pendingSquare(near looked: CellPosition?) -> CellPosition? {
        guard let looked else { return lastPendingSquare }
        if let last = lastPendingSquare, abs(last.row - looked.row) <= 2, abs(last.column - looked.column) <= 2 { return last }
        lastPendingSquare = looked
        return looked
    }

    private var lastBackdrop: (key: Map3DToolBackdrop, sceneVersion: Int, mesh: Map3DBuildPreview.Mesh)?

    /// Decision 1859: the ground a tool marks, made again only when what is
    /// marked changed, not as a finger draws over it.
    func backdrop(_ key: Map3DToolBackdrop, sceneVersion: Int, make: () -> Map3DBuildPreview.Mesh) -> Map3DBuildPreview.Mesh {
        if let last = lastBackdrop, last.key == key, last.sceneVersion == sceneVersion { return last.mesh }
        let mesh = make()
        lastBackdrop = (key, sceneVersion, mesh)
        return mesh
    }

    func mesh(for key: Key) -> (mesh: Map3DBuildPreview.Mesh?, revision: UInt64)? {
        guard key == lastKey else { return nil }
        return (lastMesh, lastRevision)
    }

    func store(_ mesh: Map3DBuildPreview.Mesh?, for key: Key, hasResolvedTrackPreview: Bool) -> (mesh: Map3DBuildPreview.Mesh?, revision: UInt64) {
        lastKey = key
        lastMesh = mesh
        if mesh == nil {
            lastRevision = 0
        } else {
            lastRevision = nextRevision
            nextRevision &+= 1
            if nextRevision == 0 { nextRevision = 1 }
        }
        if hasResolvedTrackPreview, let start = key.networkStart, let end = key.networkEnd {
            lastResolvedTrackKey = (key.sceneVersion, key.worldEdgeCount, key.worldPlatformCount, start, end)
        } else {
            lastResolvedTrackKey = nil
        }
        return (lastMesh, lastRevision)
    }

    func demolitionCard(for key: DemolitionKey) -> (card: Map3DBuildingCard?, revision: UInt64)? {
        guard key == lastDemolitionKey else { return nil }
        return (lastDemolitionCard, lastDemolitionRevision)
    }

    func storeDemolitionCard(_ card: Map3DBuildingCard?, for key: DemolitionKey) -> (card: Map3DBuildingCard?, revision: UInt64) {
        lastDemolitionKey = key
        lastDemolitionCard = card
        if card?.wireframe == nil {
            lastDemolitionRevision = 0
        } else {
            lastDemolitionRevision = nextWireframeRevision
            nextWireframeRevision &+= 1
            if nextWireframeRevision == 0 { nextWireframeRevision = 1 }
        }
        return (lastDemolitionCard, lastDemolitionRevision)
    }

    func tappedBuildingCard(_ card: Map3DBuildingCard?) -> (card: Map3DBuildingCard?, revision: UInt64) {
        guard let card else {
            lastTappedCardID = nil
            lastTappedCardRevision = 0
            return (nil, 0)
        }
        if lastTappedCardID != card.id {
            lastTappedCardID = card.id
            lastTappedCardRevision = nextWireframeRevision
            nextWireframeRevision &+= 1
            if nextWireframeRevision == 0 { nextWireframeRevision = 1 }
        }
        return (card, lastTappedCardRevision)
    }
}

/// Decision 403 (續二): the photo of the 3D map just taken, shown in its
/// sheet until it is closed; a class on the main actor, so the frame's
/// copy can hand it over when the GPU is done.
@MainActor
@Observable
final class Map3DPhotoState {
    var snapshot: Map3DSnapshot?
}

/// Decision 403 (續二): a photo of the 3D map, and what to call it.
struct Map3DSnapshot: Identifiable {
    let id = UUID()
    let image: UIImage
    let title: String
}

/// Decision 403 (續二): the photo just taken of the 3D map, and the share
/// button, which hands it to the system's share sheet as the postcard's
/// does (decision 215): to the photos, LINE, or anywhere else. Decision
/// 434: the train showcase's photos too.
struct Map3DSnapshotSheet: View {
    let snapshot: Map3DSnapshot
    let language: DisplayLanguage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let image = Image(uiImage: snapshot.image)
        NavigationStack {
            VStack(spacing: 16) {
                image
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel(Text(verbatim: snapshot.title))
                    .accessibilityIdentifier("map3D.snapshot.image")
                ShareLink(item: image, preview: SharePreview(Text(verbatim: snapshot.title), image: image)) {
                    Label {
                        Text(verbatim: language.text("Share Photo", "分享照片"))
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(ThemeProminentButtonStyle())
                .accessibilityIdentifier("map3D.snapshot.share")
            }
            .padding()
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
            .navigationTitle(language.text("3D Photo", "3D 照片"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Done", "完成")) { dismiss() }
                        .accessibilityIdentifier("map3D.snapshot.done")
                }
            }
        }
    }
}

#if DEBUG
/// A UI test's train models made before it opens the 3D map
/// (`-ui-test-3d-models-first`, Debug builds only). Made where the 3D map
/// makes them (``Map3DTrainModels``), at launch: on the Simulator they take
/// some 30 s of CPU, and while they were made over an open 3D map the app
/// answered no UI query for 50 to 90 s, past XCTest's 100 s (main
/// 6ebf8c7's full lane, run 41354792858). Their marker,
/// `debug.map3DModelsReady`, is on the 2D map, where a query answers at
/// once. Made at the game's low priority (`.utility`): their shade is baked on every core
/// at once (`Map3DTrainOcclusion.baked`), and made at the 3D map's
/// priority before it the Simulator's main thread stood still for 61 s
/// and a query failed (FLANE5's run 41371388190).
@MainActor
@Observable
final class Map3DModelsWarmUp {
    static let shared = Map3DModelsWarmUp()
    private(set) var isReady = false
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        Task {
            // Decision 546: the same making as the game's, at its priority.
            // At `.background` a busy Simulator did not finish them in 240 s
            // (main a48121b's full lane, run 41406244046, and its rerun
            // 41416405737); `.utility` is still below the 3D map's priority,
            // which stood the main thread still for 61 s (#1693).
            // Made, not yet on the GPU: the 3D map that opens puts them
            // there (decision 608), as it does for a player.
            await Map3DTrainModels.shared.makePack(priority: .utility)
            isReady = true
        }
    }
}

/// ``Map3DModelsWarmUp``'s marker for a UI test: an element of no size
/// that takes no touch.
struct Map3DModelsWarmUpMarker: View {
    var body: some View {
        if Map3DModelsWarmUp.shared.isReady {
            Color.clear
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: "3D models ready"))
                .accessibilityIdentifier("debug.map3DModelsReady")
        }
    }
}
#endif
