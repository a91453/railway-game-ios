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
/// the 2D map's middle and zoom), and pinched back out it hands the 2D map
/// back (`handBack`). Decision 313: both only as the fingers lift
/// (``Map3DHandoff/handsBack(handedOverAt:from:to:)``); over the game's
/// map the "2D" button goes back to the 2D map where this one looks
/// (`toMap2D`), and Build to its building tools there (`build`).
/// Decision 269, later: turned from north, a compass under the close
/// button shows where north is; a tap turns the map back.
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
    var handBack: ((Map3DHandoff.Plan) -> Void)? = nil
    /// Decision 313: back to the 2D map at this view's middle and scale,
    /// in its place of the close button; and the same with the building
    /// tools out. `nil` from the settings, which have no 2D map below.
    var toMap2D: ((Map3DHandoff.Plan) -> Void)? = nil
    /// Decision 517: Build hands over this view too, to come back to as
    /// building ends.
    var build: ((Map3DHandoff.Plan, Map3DBuildReturn.Viewpoint) -> Void)? = nil
    /// Decision 517: the view Build left, opened again as building ended.
    var resumes: Map3DBuildReturn.Viewpoint? = nil
    /// Decision 517 續: a station tapped here, its tag's details (`false`)
    /// or its pencil (`true`) opened on the 2D map where this one looks.
    /// `nil` from the settings, which have no 2D map below: no taps there.
    var openStation: ((Map3DHandoff.Plan, _ rename: Bool) -> Void)? = nil
    /// Decision 699: an airport's mark tapped: the sights' panel, whose
    /// first section is the airports', opened on the 2D map where this
    /// one looks. `nil` shows the marks and takes no taps.
    var openAirports: ((Map3DHandoff.Plan) -> Void)? = nil
    /// Decision 414: the game screen while the idle mode runs, whose
    /// director picks the view the train is followed from; the controls
    /// are put away and a tap ends the mode (`endAmbient`).
    var ambientScreen: GameScreenState? = nil
    var endAmbient: (() -> Void)? = nil
    @State private var built: Map3DBuiltScene?
    private var scene: Map3DScene? { built?.scene }
    @State private var sceneVersion = 0
    /// K1-1, K2-4: whether ``Map3DTrainModels`` has made them, off the main
    /// thread; decision 546: the scene is shown before they are.
    @State private var modelsReady = false
    @State private var stats: Map3DMetalView.Stats?
    @State private var showsDetails = false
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
    @State private var cameraLink = Map3DCameraLink()
    @State private var trainLabels = Map3DTrainLabelState()
    /// Decision 517 續: the station tapped and where its tag stands.
    @State private var stationTag = Map3DStationTagState()
    /// Decision 1080 (SMALLSF-BUILDING-WIREFRAME): the tapped building, landmark
    /// or station highlighted with a 3D wireframe and compact info card.
    @State private var buildingCard: Map3DBuildingCard?
    @State private var airportMarks = Map3DAirportMarkState()
    /// Playable 3D (Step 1): world-anchored 3D alert bubbles and an isolated
    /// screen state so management sheets open right over 3D without kicking
    /// the player back to the 2D map.
    @State private var alertBubbles = Map3DAlertBubblesState()
    @State private var map3DScreen = GameScreenState()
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
    /// Decision 333: from where the camera follows a train, kept.
    @AppStorage("map3DFollowView") private var followView: Map3DFollow.View = .back
    /// Decision 710: whether a run driven by hand that has just stopped is
    /// being looked at from beside the train (``ManualDrive/StopLook``).
    @State private var looksAtStop = false

    var body: some View {
        let language = DisplayLanguage.app
        let driver = self.driver
        let driving = session.manualDrivePhase
        let ambient = ambientScreen?.ambient
        let activeBuilding = activeBuildingCard(language: language, ambient: ambient)
        ZStack {
            Map3DView(built: built, sceneVersion: sceneVersion, lighting: Map3DLighting(at: session.map3DWorld.clock.now, place: Map3DSunPlace(world: session.map3DWorld)),
                      weather: Map3DWeather(world: session.map3DWorld), rain: Map3DRain(world: session.map3DWorld),
                      feed: feed, trainLabels: trainLabels,
                      start: handedOver, openedAt: openedAt, resumes: resumes, farOut: farOut, compass: compass, currentPlace: currentPlace, edgeLabels: edgeLabels, cameraLink: cameraLink, quality: quality.drawn,
                      follow: followed(ambient: ambient),
                      departure: departure, world: session.map3DWorld, railways: session.railways, placeNames: session.placeNames, language: language, modelsReady: modelsReady,
                      stationTag: stationTag, airportMarks: airportMarks, alertBubbles: alertBubbles, showsUnderground: showsUnderground,
                      isCoveredBySheet: isCoveredBySheet, isGamePaused: session.map3DWorld.clock.isPaused,
                      buildingWireframe: activeBuilding?.wireframe,
                      onTap: mapTap(ambient: ambient), tapsWhileFollowing: photoMode.isOpen,
                      onStats: { stats = $0 })
                .ignoresSafeArea()
                .accessibilityIdentifier("map3D.view")
            // Decision 987: the photo mode's picture is of the map alone.
            // Playable 3D (Step 1): tapping a train's floating badge follows it right in 3D.
            if !photoMode.isOpen {
                Map3DTrainLabelsView(
                    state: trainLabels,
                    world: session.map3DWorld,
                    onTap: (ambient == nil && openStation != nil && !session.isFollowingVehicle && driving == nil)
                        ? { trainID in followTappedTrain(trainID) }
                        : nil
                )
                .ignoresSafeArea()
            }
            if ambient == nil, !Self.screenshotClean, !photoMode.isOpen {
                Map3DAirportMarksView(
                    state: airportMarks,
                    open: openAirports == nil ? nil : { openTourismIn3D(focus: nil) }
                )
                .ignoresSafeArea()
            }
            // Playable 3D (Step 1): projected station/line/train alert bubbles right in 3D.
            if ambient == nil, !Self.screenshotClean, !photoMode.isOpen,
               openStation != nil, !session.isFollowingVehicle, driving == nil, session.tutorial == nil {
                Map3DAlertBubblesView(state: alertBubbles, language: language) { alert in
                    respondToAlertIn3D(alert)
                }
                .ignoresSafeArea()
            }
            if openStation != nil, ambient == nil, !photoMode.isOpen {
                Map3DStationTagView(state: stationTag, session: session) { rename in
                    openStationIn3D(rename: rename)
                }
                .ignoresSafeArea()
            }
            // Decision 1080 (SMALLSF-BUILDING-WIREFRAME): compact building info
            // card for tapped buildings, landmarks, demolition previews (and
            // stations when the station tag sheet is unavailable).
            if let activeBuilding,
               activeBuilding.category != .station || openStation == nil || stationTag.station == nil {
                Map3DBuildingCardOverlay(card: activeBuilding, language: language) {
                    buildingCard = nil
                }
            }
            // Decision 1077 (SMALLSF-COMPASS-EDGE-LABELS): subtle edge-of-screen
            // directional destination labels while exploring freely.
            if ambient == nil, !Self.screenshotClean, !photoMode.isOpen, !session.isFollowingVehicle, driving == nil {
                Map3DCompassEdgeLabelsOverlay(state: edgeLabels, language: language)
            }
            if built == nil {
                ProgressView()
                    .controlSize(.large)
                    .accessibilityIdentifier("map3D.loading")
            } else if !modelsReady {
                // Decision 546: the scene up, its trains' models still being
                // made (boxes meanwhile); nothing drawn, for VoiceOver and a
                // screenshot test to wait on.
                Color.clear
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: language.text("Loading trains", "列車載入中")))
                    .accessibilityIdentifier("map3D.trainsLoading")
            }
            VStack {
                HStack(alignment: .top) {
                    // TestFlight 0.6.0 (157): on a phone on its side the
                    // column reached six buttons with the Spotter TV's, and
                    // with the follow bar under it the stack grew taller
                    // than the screen, which cut off its top and its foot.
                    // On its side the map's buttons stand in two columns.
                    if verticalSizeClass == .compact {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 8) {
                                placeButtons(language: language)
                                compassButton(language: language)
                            }
                            if showsLookButtons {
                                VStack(spacing: 8) {
                                    lookButtons(language: language)
                                }
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            placeButtons(language: language)
                            if showsLookButtons {
                                lookButtons(language: language)
                            }
                            compassButton(language: language)
                        }
                    }
                    Spacer(minLength: 8)
                    // Decision 690: not while the player drives.
                    if verticalSizeClass == .compact, driving == nil, let driver {
                        Map3DDriverStrip(hud: driver, world: session.map3DWorld)
                            .transition(.card(from: .top, reduceMotion: reduceMotion))
                        Spacer(minLength: 8)
                    } else if verticalSizeClass == .compact, driving != nil {
                        // Decision 704: the run's way and stop in its place.
                        Map3DDriveHeading(session: session, view: $followView, takePhoto: takePhoto)
                            .transition(.card(from: .top, reduceMotion: reduceMotion))
                        Spacer(minLength: 8)
                    } else if verticalSizeClass == .compact, showsAircraftCard {
                        // TestFlight 0.6.0 (157): on its side the flight's
                        // card stands in the top row, where a followed
                        // train's strip goes, not over the follow bar,
                        // where it pushed the screen's top and foot off.
                        aircraftCard(language: language)
                            .transition(.card(from: .top, reduceMotion: reduceMotion))
                        Spacer(minLength: 8)
                    }
                    // The 3D map covers the status pill: the same pause
                    // and speeds, so a train followed here does not stand
                    // still in a paused game (the owner, 2026-10-22).
                    VStack(alignment: .trailing, spacing: 6) {
                        SpeedControl(session: session, tutorialTarget: nil)
                            .environment(\.onMap3D, true)
                            .padding(4)
                            // Decision 677 (and 643, A5): the glass a layer behind, not
                            // round the speeds, whose menu would grow out of the capsule.
                            .background {
                                Color.clear.glassBackground(in: Capsule())
                            }
                            .accessibilityIdentifier("map3D.speed")
                        // Decision 645 (B5): the 3D map covers the 2D
                        // map's clock, so it shows the same one here.
                        Map3DClock(session: session)
                        // Decision 1074 (CURRENT-PLACE-NAME): nearest station,
                        // street or place under the camera focus; hidden with
                        // the rest of this VStack in photo and ambient modes.
                        if !Self.screenshotClean {
                            Map3DCurrentPlaceBadge(state: currentPlace, language: language)
                        }
                    }
                    if let stats, !Self.screenshotClean {
                        Button {
                            showsDetails.toggle()
                        } label: {
                            statsLabel(stats)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("map3D.stats")
                    }
                }
                if verticalSizeClass != .compact, driving == nil, let driver {
                    Map3DDriverStrip(hud: driver, world: session.map3DWorld)
                        .padding(.top, 8)
                        .transition(.card(from: .top, reduceMotion: reduceMotion))
                }
                if verticalSizeClass != .compact, driving != nil {
                    Map3DDriveHeading(session: session, view: $followView, takePhoto: takePhoto)
                        .padding(.top, 8)
                        .transition(.card(from: .top, reduceMotion: reduceMotion))
                }
                if driving == nil, let prompt = driver?.promptText(in: language) {
                    Map3DDriverPrompt(text: prompt)
                        .padding(.top, 8)
                        .transition(.card(from: .top, reduceMotion: reduceMotion))
                }
                Spacer()
                if driving != nil {
                    // Decision 686: the handle; decision 704: a lever
                    // with the speed, at the trailing thumb.
                    Map3DDrivePanel(session: session, view: followView, looksAtStop: looksAtStop)
                        .padding(.bottom, 8)
                        .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else if let driver {
                    HStack {
                        Map3DSpeedCard(hud: driver)
                        Spacer(minLength: 0)
                    }
                    .padding(.bottom, 8)
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                }
                if verticalSizeClass != .compact, showsAircraftCard {
                    HStack {
                        aircraftCard(language: language)
                        Spacer(minLength: 0)
                    }
                    .padding(.bottom, 8)
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                }
                if driving != nil {
                    // Decision 704 (later): nothing between the train's
                    // nose and the vanishing point while the player
                    // drives; the bar's views, horn and photo are a menu
                    // on ``Map3DDriveHeading``.
                    EmptyView()
                } else if let train = session.followedTrain {
                    Map3DFollowBar(train: train, session: session, view: $followView, takePhoto: takePhoto)
                        .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else if let bus = session.busFollowBar {
                    Map3DBusFollowBar(facts: bus, session: session, view: $followView, takePhoto: takePhoto)
                        .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else if let cabin = session.cabinFollowBar {
                    // Decision 583 (CABLEFOLLOW).
                    Map3DCabinFollowBar(facts: cabin, session: session, view: $followView, takePhoto: takePhoto)
                        .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else if let ferry = session.ferryFollowBar {
                    // Decision 585 PR-4 (FERRYFOLLOW).
                    Map3DFerryFollowBar(facts: ferry, session: session, view: $followView, takePhoto: takePhoto)
                        .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else if let aircraft = session.aircraftFollowBar {
                    // Decision 702 (FOLLOW-AIR).
                    Map3DAircraftFollowBar(facts: aircraft, session: session, view: $followView, takePhoto: takePhoto) {
                        stopSpotterTV(stopFollow: false)
                    }
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else if let tour = discoveryTour, let spot = tour.currentSpot, !Self.screenshotClean {
                    // Decision 1089 (REF-RAIL-DISCOVERY): compact guided tour
                    // capsule with prev/next stepping and one-tap bookmarking.
                    let frame = RealWorldFrame(world: session.map3DWorld)
                    let bookmarked = frame.map { RailDiscovery.isBookmarked(spot, in: cameraSpots, frame: $0) } ?? false
                    RailDiscoveryTourCapsule(
                        tour: tour,
                        isBookmarked: bookmarked,
                        canBookmark: frame != nil && cameraSpots.count < CameraSpotStore.maximumSpots,
                        language: language,
                        onPrevious: { stepDiscoveryTour(forward: false, language: language) },
                        onNext: { stepDiscoveryTour(forward: true, language: language) },
                        onBookmark: {
                            if let frame {
                                saveCameraSpot(spot.cameraSpot(in: frame, language: language))
                            }
                        },
                        onClose: { discoveryTour = nil }
                    )
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else if !Self.screenshotClean, openStation != nil, session.tutorial == nil {
                    // Playable 3D (Step 1): compact Lines & Finance pills right
                    // over 3D so players can manage without leaving the 3D view.
                    Map3DManageDock(
                        language: language,
                        openLines: { map3DScreen.panel = .lines },
                        openEconomy: {
                            map3DScreen.economyFocus = nil
                            map3DScreen.panel = .economy
                        }
                    )
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else if !Self.screenshotClean {
                    Text(verbatim: handedOver == nil
                         ? language.text("Pinch closer to tilt the map, and push two fingers up to tilt it more. Drag to move, two fingers to turn.",
                                         "兩指拉近，地圖就會傾斜；兩指往上推，斜得更多。拖曳移動，兩指旋轉。")
                         : language.text("Pinch closer to tilt the map and push two fingers up to tilt it more, or pinch out and let go to go back. Drag to move, two fingers to turn.",
                                         "兩指拉近地圖就傾斜，兩指往上推斜得更多，拉遠放手就回到平面地圖。拖曳移動，兩指旋轉。"))
                        .font(.footnote)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .glassBackground(in: Capsule())
                }
            }
            // Decision 388: on the 2D map's lines (``HUDMargins``), not the
            // 16 points of a plain padding, so nothing jumps between them.
            .padding(CGFloat(HUDMargins.edge))
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: session.followedTrain?.id)
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: session.busFollowBar != nil)
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: session.cabinFollowBar != nil)
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: session.ferryFollowBar != nil)
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: session.aircraftFollowBar != nil)
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: driver?.prompt == nil)
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: driving)
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: discoveryTour != nil)
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: spotterTV.isActive)
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: spotterTVCard != nil)
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: tappedAircraftCard != nil)
            .ambientHidden(ambient != nil)
            // Decision 987: not there at all while the photo mode is open.
            .putAway(photoMode.isOpen)
            if photoMode.isOpen, ambient == nil {
                Map3DPhotoBar(state: photoMode, session: session, isReady: scene != nil,
                              savedSpotCount: cameraSpots.count, go: goToPhotoSpot,
                              openSpots: openCameraSpots, shoot: shootPhoto, close: closePhotoMode)
            }
            // Decision 414: the idle mode's veil and caption, and its tap.
            if ambient != nil, let ambientScreen, let endAmbient {
                AmbientCurtain(screen: ambientScreen, language: language, end: endAmbient)
            }
            // Decision 771 (AIR-A4): a company route's aircraft followed to
            // its cruise's start goes on here, over the 3D map.
            if let window = session.airFlightWindow, ambient == nil {
                Map3DFlightWindow(window: window, session: session) {
                    // The camera back over the airport the flight left.
                    session.closeAirFlightWindow()
                    guard let scene, let view = cameraLink.view else { return }
                    let world = session.map3DWorld, leg = window.leg
                    view.fly(reduceMotion: reduceMotion) { camera in
                        AirFlightWindow.cameraBack(over: leg, in: world, scene: scene, from: camera)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation((session.airFlightWindow == nil ? MotionRule.loadingOut : .loadingIn).running(reduceMotion: reduceMotion)?.animation,
                   value: session.airFlightWindow != nil)
        // Decision 987: the map's own controls go as the photo mode's come.
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: photoMode.isOpen)
        .task(id: Map3DSceneKey(world: session.map3DWorld, hasHeights: session.heights != nil, hasRailways: session.railways != nil, focus: focus, palette: linePalette, vintageLines: session.vintageLineIDs)) {
            let built = await Map3DSceneCache.shared.scene(for: session, focus: focus, palette: linePalette)
            // A newer world or the heights file started another build: a
            // cancelled one may finish after it and must not replace it.
            guard !Task.isCancelled else { return }
            self.built = built
            sceneVersion &+= 1
        }
        .task {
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
            feed.update(session: session, palette: linePalette)
        }
        // Decision 795: a line put in the Christmas livery, or out of it,
        // at once, paused too.
        .onChange(of: session.christmasLiveryLines) { _, _ in
            feed.update(session: session, palette: linePalette)
        }
        // Decision 983: and a line's trains repainted.
        .onChange(of: session.trainPaintChosen) { _, _ in
            feed.update(session: session, palette: linePalette)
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
            feed.updateBuses(world: session.map3DWorld, palette: linePalette, roads: session.busRoads, glides: !session.map3DWorld.clock.isPaused && !reduceMotion)
        }
        // Decision 517 續: a station picked on the 2D map keeps its tag here,
        // once the scene is up to stand it on.
        .onChange(of: sceneVersion) { _, _ in
            refreshAlertAnchors()
            guard openStation != nil, stationTag.station == nil, let id = session.selectedStationID,
                  let scene, let camera = cameraLink.camera else { return }
            let space = Map3DPick.Space(scene: scene)
            stationTag.show(id, at: Map3DTap.anchor(of: id, in: session.map3DWorld, space: space, ground: Map3DPick.ground(of: scene, world: session.map3DWorld)),
                            seenBy: camera)
        }
        // Playable 3D (Step 1): keep 3D alert anchors synced with session alerts.
        .onChange(of: session.mapBubbles, initial: true) { _, _ in
            refreshAlertAnchors()
        }
        // Playable 3D (Step 1): if a management sheet invoked a 2D build tool
        // (e.g. build track or move bus stops), hand off to Build so
        // Map3DBuildReturn brings the player straight back to this 3D viewpoint.
        .onChange(of: session.tool) { _, newTool in
            guard newTool != .select, let build else { return }
            map3DScreen.panel = nil
            guard let scene, let camera = cameraLink.camera else { return }
            build(Map3DHandoff.plan(from: camera, in: scene), Map3DBuildReturn.Viewpoint(camera: camera, in: scene))
        }
        // Playable 3D (Step 1): "Show in 3D" / "Follow a Bus" triggered from a
        // sheet opened over 3D stays right here and flies the live 3D camera.
        .onChange(of: map3DScreen.map3DDeparture) { _, nextDeparture in
            guard let nextDeparture else { return }
            map3DScreen.map3DDeparture = nil
            map3DScreen.showsMap3D = false
            map3DScreen.panel = nil
            guard let scene, let view = cameraLink.view else { return }
            view.ringed = nextDeparture.train
            let world = session.map3DWorld
            view.fly(reduceMotion: reduceMotion) { camera in
                nextDeparture.camera(in: world, scene: scene, from: camera)
            }
        }
        .onChange(of: map3DScreen.showsMap3D) { _, wants3D in
            guard wants3D else { return }
            map3DScreen.showsMap3D = false
            map3DScreen.panel = nil
        }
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
        #if DEBUG
        .task { await followAircraftForScreenshot() }
        #endif
        .onChange(of: showsRealTrains) { _, shown in
            feed.updateRealClock(world: session.map3DWorld, shown: shown, glides: !session.map3DWorld.clock.isPaused && !reduceMotion)
        }
        // Decision 710: a run that stops is looked at from beside for a
        // while, then the camera goes back by itself.
        .task(id: session.manualDrivePhase) {
            looksAtStop = session.manualDrivePhase == .over
            guard looksAtStop else { return }
            try? await Task.sleep(for: .seconds(ManualDrive.StopLook.seconds))
            if !Task.isCancelled { looksAtStop = false }
        }
        // Decision 360: following a train here runs at 10× at most, and
        // closing gives the 2D map its speed back.
        .onAppear {
            session.setMap3DOpen(true)
            FrameTimeRecorder.shared.show3D(true)
            let audio = audio
            feed.garbageTruckSound = { [weak audio] sound in audio?.setGarbageTruck(sound) }
            feed.sleighBells = { [weak audio] sound in audio?.setSleighBells(sound) }
            let session = session
            feed.manualDrive = { [weak session] now in session?.stepManualDrive(at: now) }
            // Decision 702: what the aircraft followed is doing, and when
            // it can no longer be followed.
            feed.aircraftChanged = { [weak session] state, flight in session?.noteFollowedAircraft(state, of: flight) }
            currentPlace.onFocusChange = { [weak session] worldX, worldY, place, time in
                session?.updateMusicMoodFocus(worldX: worldX, worldY: worldY, place: place, at: time)
            }
            refreshCameraSpots()
        }
        .onDisappear {
            stopSpotterTV(stopFollow: false)
            tappedAircraftCard = nil
            // Decision 987: a train the photo mode followed is let go.
            if photoMode.close() { session.stopFollowingTrain() }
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
        }
        .sheet(item: $photo.snapshot) { snapshot in
            Map3DSnapshotSheet(snapshot: snapshot, language: language)
        }
        .sheet(isPresented: $showsCameraSpots) {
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
        }
        // Playable 3D (Step 1): present management sheets directly over 3D so
        // dismissing drops the player right back at their exact 3D viewpoint.
        .sheet(item: $map3DScreen.panel) { panel in
            in3DPanelSheet(panel)
                .environment(map3DScreen)
        }
    }

    // MARK: - The map's buttons

    /// Decision 987: the photo mode and what goes with it, not while the
    /// player drives or a lesson points at the map.
    private var showsLookButtons: Bool {
        session.manualDrivePhase == nil && session.tutorial == nil
    }

    /// The way back to the 2D map (or Close) and Build.
    @ViewBuilder
    private func placeButtons(language: DisplayLanguage) -> some View {
        if let toMap2D {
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
                .padding(.horizontal, 14)
                .frame(minWidth: 44, minHeight: 44)
                .glassBackground(in: Capsule(), interactive: true)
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
    if let build {
        // Decision 313: building is on the 2D map; this
        // takes the player there with the tools out.
        Button {
            guard let scene, let camera = cameraLink.camera else { return close() }
            build(Map3DHandoff.plan(from: camera, in: scene), Map3DBuildReturn.Viewpoint(camera: camera, in: scene))
        } label: {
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
        .accessibilityHint(Text(verbatim: language.text("Goes back to the flat map, here, with the track, train and building tools.",
                                                        "回到這裡的平面地圖，打開軌道、列車與建物的工具。")))
        .accessibilityIdentifier("map3D.build")
    }
    }

    /// The photo mode, the camera spots and the Spotter TV.
    @ViewBuilder
    private func lookButtons(language: DisplayLanguage) -> some View {
        Map3DPhotoModeButton(language: language, open: openPhotoMode)
        // Decision 1081 (FUSE-CAMERA-SPOTS): saved camera
        // spots for this map; hidden in clean screenshots.
        if !Self.screenshotClean {
            CameraSpotsButton(
                count: cameraSpots.count,
                language: language,
                accessibilityID: "map3D.cameraSpots",
                open: openCameraSpots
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

    @ViewBuilder
    private func compassButton(language: DisplayLanguage) -> some View {
        if !session.isFollowingVehicle {
            Map3DCompassButton(state: compass, language: language)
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
        let credit = DataSourceCredits.map3DPhoto(realWorld: session.map3DWorld.geoAnchor != nil, in: DisplayLanguage.app)
        view.capture { image in
            guard let image else { return }
            photo.snapshot = Map3DSnapshot(image: Self.credited(image, credit), title: title)
        }
    }

    // MARK: - The photo mode (decision 987)

    /// What a tap on the map does: in the photo mode it puts the mode's
    /// buttons away or brings them back; else decision 517 續's tap, where
    /// stations can be opened.
    private func mapTap(ambient: AmbientScreen?) -> (@MainActor (Map3DCamera, CGPoint) -> Void)? {
        if ambient != nil { return nil }
        if photoMode.isOpen {
            let photoMode = photoMode
            return { @MainActor _, _ in photoMode.toggleControls() }
        }
        if openStation == nil { return nil }
        return { @MainActor camera, point in tapped(camera, at: point) }
    }

    private func openPhotoMode() {
        stopSpotterTV(stopFollow: false)
        tappedAircraftCard = nil
        photoMode.open(language: DisplayLanguage.app)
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
            view.fly(reduceMotion: reduceMotion) { camera in
                PhotoSpots.camera(station: station, in: world, scene: scene, from: camera)
            }
        case .skyline:
            let turn = photoMode.tour.nextSkylineTurn()
            leavePhotoFollow()
            view.fly(reduceMotion: reduceMotion) { camera in
                PhotoSpots.skylineCamera(from: camera, turn: turn, in: world, scene: scene)
            }
        }
    }

    /// A spot the camera flies to follows nothing: a follow still held
    /// would take the camera back.
    private func leavePhotoFollow() {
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
        let credit = DataSourceCredits.map3DPhoto(realWorld: session.map3DWorld.geoAnchor != nil, in: language)
        let photo = photo, photoMode = photoMode
        view.capture { image in
            guard let image else { return }
            let picture = Self.credited(image, credit)
            Map3DPhotoSaver.shared.save(picture) { saved in
                if saved {
                    photoMode.savedPicture(language: language)
                } else {
                    photo.snapshot = Map3DSnapshot(image: picture, title: title)
                }
            }
        }
    }

    /// Leaves the photo mode: a train it followed is let go, and the
    /// camera tilts as the map's own again.
    private func closePhotoMode() {
        if photoMode.close() { session.stopFollowingTrain() }
        guard !session.isFollowingVehicle, let view = cameraLink.view else { return }
        view.fly(reduceMotion: reduceMotion) { PhotoSpots.cameraLeaving($0) }
    }

    /// `image` with `credit` in small type in its lower right corner, on a
    /// dark band so it reads on any sky or ground; as it is when there is
    /// none. Decision 434: the train showcase's photos too.
    static func credited(_ image: UIImage, _ credit: String) -> UIImage {
        guard !credit.isEmpty else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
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

    /// Decision 333: what the camera follows, a train or (decision 400,
    /// FOLLOWBUS) a bus; a bus has no platform, so its station view is from
    /// behind.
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
            return follow
        }
        if let bus = session.followedBusID, session.busFollowBar != nil { return Map3DFollow(bus: bus, view: view == .station ? .back : view) }
        // Decision 583 (CABLEFOLLOW): a cabin, from its window, above or beside.
        if let cabin = session.followedCabinID, session.cabinFollowBar != nil { return Map3DFollow(cabin: cabin, view: view) }
        // Decision 585 PR-4 (FERRYFOLLOW): a boat, from its bridge, its window, above or beside.
        if let boat = session.followedFerryBoatID, session.ferryFollowBar != nil { return Map3DFollow(ferry: boat, view: view) }
        // Decision 702 (FOLLOW-AIR): an aircraft, from behind, beside or its cabin's window.
        if let flight = session.followedAircraftID, let bar = session.aircraftFollowBar {
            // Decision 831: Santa's sleigh, from behind or beside.
            if flight.santa != nil { return Map3DFollow(aircraft: flight, view: SantaFlight.view(view), length: SantaFlight.Model.length) }
            return Map3DFollow(aircraft: flight, view: view, length: Map3DAircraftStudies.dimensions(bar.state.kind).length)
        }
        return nil
    }

    /// Decision 1080 (SMALLSF-BUILDING-WIREFRAME): active building highlight —
    /// track-laying demolition preview takes priority over a tapped building,
    /// and hides during vehicle follow, manual drive, ambient or photo mode.
    private func activeBuildingCard(language: DisplayLanguage, ambient: AmbientScreen?) -> Map3DBuildingCard? {
        guard ambient == nil, !Self.screenshotClean, !photoMode.isOpen,
              !session.isFollowingVehicle, session.manualDrivePhase == nil else {
            return nil
        }
        if let scene, let preview = session.networkPreview, !preview.cleared.isEmpty {
            return Map3DBuildingInspector.demolitionPreview(
                cleared: preview.cleared,
                cost: preview.costParts?.demolition,
                in: session.map3DWorld,
                scene: scene,
                language: language
            )
        }
        return buildingCard
    }

    /// Decision 517 續 & Decision 1080: a tap at `point` seen by `camera` does
    /// to the station under it what a tap on the 2D map does (with 3D wireframe
    /// highlight); tapping a building or landmark highlights it with a 3D
    /// wireframe and compact info card; tapping empty space dismisses both.
    private func tapped(_ camera: Map3DCamera, at point: CGPoint) {
        guard let scene, !session.isFollowingVehicle else { return }
        // Playable 3D (Step 1): a player train under the finger is followed
        // directly in 3D, matching buses, cable cars and ferries.
        if session.tool == .select, session.tutorial == nil,
           let train = feed.train(atX: Float(point.x), y: Float(point.y), camera: camera, showsUnderground: showsUnderground) {
            followTappedTrain(train)
            return
        }
        // Decision 400 (FOLLOWBUS): a bus under the finger is followed.
        if session.tool == .select, session.tutorial == nil,
           let bus = feed.bus(atX: Float(point.x), y: Float(point.y), camera: camera, in: scene) {
            buildingCard = nil
            tappedAircraftCard = nil
            session.followBus(bus)
            return
        }
        // Decision 583 (CABLEFOLLOW): and a cable car cabin.
        if session.tool == .select, session.tutorial == nil,
           let cabin = feed.cabin(atX: Float(point.x), y: Float(point.y), camera: camera, in: scene) {
            buildingCard = nil
            tappedAircraftCard = nil
            session.followCabin(cabin)
            return
        }
        // Decision 585 PR-4 (FERRYFOLLOW): and a ferry boat.
        if session.tool == .select, session.tutorial == nil,
           let boat = feed.ferryBoat(atX: Float(point.x), y: Float(point.y), camera: camera, in: scene) {
            buildingCard = nil
            tappedAircraftCard = nil
            session.followFerryBoat(boat)
            return
        }
        let hit = Map3DPick.pick(atX: Float(point.x), y: Float(point.y), camera: camera, scene: scene, world: session.map3DWorld)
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
            return
        }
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
            buildingCard = Map3DBuildingInspector.inspect(at: hit, in: session.map3DWorld, scene: scene, placeNames: session.placeNames, language: language)
        } else {
            buildingCard = nil
        }
    }

    // MARK: - Playable 3D (Step 1): in-3D management, train tap & alerts

    private var isCoveredBySheet: Bool {
        map3DScreen.panel != nil || showsCameraSpots || photo.snapshot != nil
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

    private func openTourismIn3D(focus: AttractionID?) {
        map3DScreen.sightFocus = focus
        map3DScreen.panel = .tourism
    }

    private func refreshAlertAnchors() {
        guard let scene, openStation != nil else {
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

    @ViewBuilder
    private func in3DPanelSheet(_ panel: GameScreenState.Panel) -> some View {
        switch panel {
        case .station:
            StationPanel(session: session)
                .gameSheetDetents()
        case .lines:
            LinesPanel(session: session)
                .gameSheetDetents()
        case .economy:
            EconomyPanel(session: session, opening: EconomyLayout(world: session.world).opening(at: map3DScreen.economyFocus))
                .gameSheetDetents()
        case .tourism:
            TourismPanel(session: session, focus: map3DScreen.sightFocus)
                .gameSheetDetents()
        case .networkFlow:
            NetworkFlowSheet(session: session)
                .gameSheetDetents()
        default:
            EmptyView()
        }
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

    /// Decision 269: pinched out past the line, the 2D map's view to hand
    /// back; nothing when the 3D button opened this.
    private var farOut: ((Map3DCamera) -> Void)? {
        guard let handBack else { return nil }
        return { camera in
            guard let scene else { return }
            handBack(Map3DHandoff.plan(from: camera, in: scene))
        }
    }

    /// Decision 313: the 2D map's view where this one looks, for `go`; or,
    /// before the scene is up, just closes.
    private func leave(to go: (Map3DHandoff.Plan) -> Void) {
        guard let scene, let camera = cameraLink.camera else { return close() }
        go(Map3DHandoff.plan(from: camera, in: scene))
    }

    private func statsLabel(_ stats: Map3DMetalView.Stats) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(verbatim: "\(Int(stats.framesPerSecond.rounded())) fps")
                .font(.headline.monospacedDigit())
            if showsDetails {
                Group {
                    Text(verbatim: String(format: "CPU %.1f ms · GPU %.1f ms", stats.cpuMilliseconds, stats.gpuMilliseconds))
                    // Decision 485: the main thread's busy time a frame
                    // and its longest stretch, the game loop's ticks with it.
                    Text(verbatim: String(format: "main %.1f ms · longest %.0f ms", stats.mainMilliseconds, stats.mainLongestMilliseconds))
                    // The CPU waiting for the screen, apart from its work
                    // (the far view's 16.6 ms, 2026-10-21), and the pixels a
                    // point drawn (Map3DDrawScale).
                    Text(verbatim: String(format: "wait %.1f ms · %.0f×", stats.waitMilliseconds, stats.drawScale))
                    Text(verbatim: "\(stats.drawCalls) draws · \(stats.triangles.formatted()) triangles")
                    Text(verbatim: "\(stats.people) people · \(stats.vehicles) vehicles · \(stats.streetDetail)")
                    // Decision 417: the rung climbed to; decision 1062: its
                    // two budgets, and Low Power Mode.
                    if let level = stats.level { Text(verbatim: level.debugLine(lowPower: stats.lowPower)) }
                    // Decision 394: the cab deep in a tunnel draws only
                    // what is under the ground.
                    if stats.underground { Text(verbatim: "underground") }
                    // Decision 645 (D6): the light the last frame drew.
                    // Decision 750: the models on the GPU so far.
                    Text(verbatim: String(format: "models %d/%d · %.0f MB", stats.modelsMade, stats.models, stats.modelMegabytes))
                    // WURI-FPS (decision 1027): the still scene held, and the
                    // longest handing over of its chunks on the main thread.
                    Text(verbatim: String(format: "scene %d chunks · %.0f MB · placing %.0f ms", stats.sceneChunks, stats.sceneMegabytes,
                                          stats.placingLongestMilliseconds))
                    Text(verbatim: String(format: "light %02d:%02d · night %.2f · lights %.2f", Int(stats.drawnHour) % 24,
                                          Int(stats.drawnHour * 60) % 60, stats.drawnNight, stats.drawnLights))
                }
                .font(.caption.monospacedDigit())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        // Decision 677: stays a material, so the frame rate read here
        // compares with the readings before it.
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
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
