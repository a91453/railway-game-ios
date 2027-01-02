import Foundation
import GameCore
import GamePresentation
import MetalKit
import SwiftUI
import UIKit

/// Decision 645 (B5, the Mac playtest of 2026-11-08: "3D 看不到時間"):
/// the game's date and time in the 3D map's corner, the status bar's
/// shorter clock (``GameClock/shortCalendarText(in:)``) read from the
/// session's world as the 2D map's is; nothing kept of its own. Only
/// shown, not a button: the forecast stays on the 2D map.
struct Map3DClock: View {
    let session: GameSession

    var body: some View {
        let text = session.map3DWorld.clock.shortCalendarText(in: session.language)
        Label {
            Text(verbatim: text)
                .monospacedDigit()
        } icon: {
            Image(systemName: "clock.fill")
                .foregroundStyle(Theme.primary)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassBackground(in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: session.language.text("Game time \(text)", "遊戲時間 \(text)")))
        .accessibilityIdentifier("map3D.clock")
    }
}

/// The Metal view in SwiftUI, with its gestures.
struct Map3DView: UIViewRepresentable {
    /// Decision 358: the scene, and what it was built from.
    let built: Map3DBuiltScene?
    var scene: Map3DScene? { built?.scene }
    let sceneVersion: Int
    let lighting: Map3DLighting
    /// Decision 277: the day's weather on the map.
    let weather: Map3DWeather
    /// Decision 320: the day's rain, its streaks drawn by the map itself
    /// (PERF_3D_RAIN, 2026-10-30).
    let rain: Map3DRain
    let feed: Map3DTrainFeed
    /// Decision 314: where the trains' labels go.
    let trainLabels: Map3DTrainLabelState
    /// Decision 269: the 2D map's view a pinch handed over.
    let start: Map3DHandoff.Plan?
    /// Decision 313, later: the 2D map's view the 3D button opened this
    /// over.
    let openedAt: Map3DHandoff.Plan?
    /// Decision 517: the view Build left, to open at again.
    let resumes: Map3DBuildReturn.Viewpoint?
    /// Decision 1866: what to do when a pinch out is let go at the end of
    /// the camera's reach (``Map3DHandoff/pointsAtOverview(from:asked:)``),
    /// and when the device cannot draw the map; `nil` says so in its place.
    let pinchedOut: () -> Void
    let unavailable: (() -> Void)?
    /// Decision 269, later: the way the map faces, for the compass.
    let compass: Map3DCompassState
    /// Decision 1074 (CURRENT-PLACE-NAME): nearest place under the camera focus.
    let currentPlace: Map3DCurrentPlaceState
    /// Decision 1077 (SMALLSF-COMPASS-EDGE-LABELS): distant edge destination labels.
    let edgeLabels: Map3DCompassEdgeLabelsState
    /// Decision 1648 (`YEO-2`): live 3D camera pose for the corner minimap's FOV cone.
    let miniMapCamera: Map3DMiniMapState
    /// Decision 313: where the screen reads the camera, for the 2D button.
    let cameraLink: Map3DCameraLink
    let quality: Map3DQuality
    /// Decision 333: the train the camera follows, and from where.
    let follow: Map3DFollow?
    /// Decision 2583: the landmark the view from the train is turned to.
    var sight: String? = nil
    /// Decision 334: the train on a station's board the map opened for,
    /// flown to at its platform, in `world`.
    let departure: Map3DNextDeparture?
    let world: GameWorld
    let railways: RealRailways?
    let placeNames: PlaceNames?
    let language: DisplayLanguage
    /// Whether ``Map3DTrainModels`` has made them (decision 546: the scene
    /// is shown before).
    let modelsReady: Bool
    /// Decision 517 續: placed under its station each frame.
    let stationTag: Map3DStationTagState
    /// Decision 699: placed over their airports each frame.
    let airportMarks: Map3DAirportMarkState
    /// Playable 3D (Steps 1 & 2): world-anchored alert bubbles and unified transit stop pins projected each frame.
    let alertBubbles: Map3DAlertBubblesState
    let transitMarks: Map3DTransitMarkState
    /// Decision 672: the tunnels and their trains seen through the ground.
    let showsUnderground: Bool
    /// Decision 1651 (`YEO-4`): optional Architectural Clay / Transit Overview mode (`false` by default).
    var showsClayOverview = Map3DClayOverviewConfig.defaultEnabled
    /// Decision 1186 (`TRAIN-SIM-3D-CAB`): whether to show the 3D cab interior when in `.cab` follow mode.
    var showsCabInterior = Map3DCabViewMode.defaultShowsCabInterior
    /// Playable 3D (Step 1): whether a management sheet currently covers the
    /// 3D map, and whether the simulation clock is paused, for frame pacing.
    var isCoveredBySheet = false
    /// Decision 1893: a full screen covers all of the map: nothing is drawn.
    var isHidden = false
    var isGamePaused = false
    /// Decision 1263: how far the picture moves aside for the panel open
    /// over the map (``CameraFramingShift``).
    var framingShift: CameraFramingShift = .none
    /// Decision 1080 (SMALLSF-BUILDING-WIREFRAME): 3D wireframe highlight for
    /// a tapped building, landmark, station or track-laying demolition preview.
    let buildingWireframe: Map3DBuildingWireframe.Mesh?
    var buildingWireframeRevision: UInt64 = 0
    /// Playable 3D (Step 2): 3D track-laying ghost and station catchment ring.
    var buildPreview: Map3DBuildPreview.Mesh? = nil
    var buildPreviewRevision: UInt64 = 0
    /// Decision 517 續: a tap on the map, with the camera then and where,
    /// in points; `nil` takes none.
    let onTap: (@MainActor (Map3DCamera, CGPoint) -> Void)?
    /// Decision 1859: what one finger draws rather than moving the map.
    var drawing: Map3DDrawing? = nil
    /// Decision 987: whether a tap is taken while a train is followed too
    /// (the photo mode's, which hides and shows its buttons).
    var tapsWhileFollowing = false
    /// The live speed (km/h) while the player drives a train, not observed;
    /// `nil` from it while nobody does (decision 1893's frame pacing).
    var manualDriveSpeedKMH: (@MainActor () -> Double?)? = nil
    /// Decision 1782: fired when the player starts a 3D camera gesture
    /// (drag, pinch, two-finger tilt, or two-finger rotate).
    var onCameraGesture: (@MainActor () -> Void)? = nil
    let onStats: @MainActor (Map3DMetalView.Stats) -> Void
    /// Decision 2500: an iPad's keyboard, trackpad and pencil, and what they
    /// do here now.
    let input: IPadProInput
    let inputHost: IPadProInput.Host

    func makeCoordinator() -> Coordinator {
        Coordinator(
            compass: compass,
            currentPlace: currentPlace,
            edgeLabels: edgeLabels,
            miniMapCamera: miniMapCamera,
            cameraLink: cameraLink
        )
    }

    /// Decision 230 / 1084: the 3D map's model pack, built in code once
    /// (every vehicle and scenery prop is now a palette-indexed Swift mesh
    /// in ``Map3DModelPack/standard``; no `.m3dmodel` files are read here).
    // K1-1, K2-4: made off the main thread (the screen's `modelsReady`),
    // never first read in `makeUIView`.
    // Decision 608: made once, by ``Map3DTrainModels``, which keeps
    // them on the GPU (``Map3DUploadedModels``), not held here.
    nonisolated static func makeModels() -> Map3DModelPack? {
        .standard
    }

    /// Decision 1866: whether this device has failed to draw the 3D map since
    /// the app opened: the next game then opens on the 2D map.
    @MainActor private(set) static var hasFailed = false

    /// `nil` where the device cannot draw it, or a UI test says so
    /// (`-ui-test-no-3d`, Debug builds only).
    @MainActor private static func makeMetalView(quality: Map3DQuality) -> Map3DMetalView? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-test-no-3d") { return nil }
        #endif
        return Map3DMetalView.make(samples: quality.samplesPerPixel(device: Map3DQuality.systemDeviceTier))
    }

    func makeUIView(context: Context) -> UIView {
        guard let view = Self.makeMetalView(quality: quality) else {
            Self.hasFailed = true
            if let unavailable {
                // Not while SwiftUI is making its views.
                Task { @MainActor in unavailable() }
            }
            let label = UILabel()
            label.text = DisplayLanguage.app.text("3D isn't available on this device.", "這台裝置無法顯示 3D。")
            label.textAlignment = .center
            label.numberOfLines = 0
            return label
        }
        context.coordinator.view = view
        cameraLink.attach(view)
        // Decision 421 (V2): the fixed test circles its camera.
        FrameTimeBenchRunner.shared.view3D = view
        #if DEBUG || QA_HARNESS
        QACommandRunner.shared.view3D = view
        #endif
        // Decision 358: the chunks ahead of the camera, built as it moves.
        context.coordinator.streamer.view = view
        view.onCamera = { [weak coordinator = context.coordinator] camera, time in
            // Decision 1923: first, so the frame and all below see it held.
            let camera = coordinator?.heldOverGround(camera, at: time) ?? camera
            coordinator?.streamer.step(camera, at: time)
            coordinator?.updateCurrentPlace(camera: camera, at: time)
            coordinator?.updateCompassEdgeLabels(camera: camera, at: time)
            coordinator?.updateMiniMapCamera(camera: camera, at: time)
        }
        view.onMemoryShort = { [weak coordinator = context.coordinator] in coordinator?.streamer.shed() }
        view.lookoutBuilt = { [weak coordinator = context.coordinator] eye in coordinator?.streamer.isBuilt(round: eye) ?? true }
        view.trainGroundBuilt = { [weak coordinator = context.coordinator] rail in coordinator?.streamer.isBuiltInFull(round: rail) ?? true }
        view.landed = { [weak coordinator = context.coordinator] in coordinator?.showHeading() }
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 1
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        let rotation = UIRotationGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.rotate(_:)))
        // Decision 555: two fingers dragged up or down lean the map over.
        let tilt = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tilt(_:)))
        tilt.minimumNumberOfTouches = 2
        tilt.maximumNumberOfTouches = 2
        // Decision 517 續: a tap, which a drag, a pinch or a turn is not.
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        for recognizer in [pan, pinch, rotation, tilt, tap] as [UIGestureRecognizer] {
            recognizer.delegate = context.coordinator
            view.addGestureRecognizer(recognizer)
        }
        context.coordinator.input = input
        input.install(on: view, camera: IPadProInput.Camera(
            step: { [weak coordinator = context.coordinator] in coordinator?.step($0) },
            zoom: { [weak coordinator = context.coordinator] in coordinator?.zoom(by: $0) }
        ))
        return view
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.teardown()
        if let view = uiView as? Map3DMetalView, coordinator.cameraLink?.view === view {
            coordinator.cameraLink?.attach(nil)
        }
    }

    /// Decision 2427: a function takes its whole stack frame as it is
    /// entered (decision 590), and here it lies on SwiftUI's own deep stack
    /// on the main thread. In one function, with the part after the scene
    /// in a `defer` on top of it, the two took some 370 KB in a Debug build:
    /// each step is a function of its own, whose frame is gone when the
    /// next one runs, kept apart in a Release build too.
    func updateUIView(_ uiView: UIView, context: Context) {
        guard let view = uiView as? Map3DMetalView else { return }
        setUp(view, context: context)
        takeModels(on: view, context: context)
        let isFirstScene = context.coordinator.shownVersion == nil
        let sceneChanged = showNewScene(on: view, context: context)
        // After the scene, so that a first scene has its camera.
        let follow = showFollowed(on: view, context: context)
        flyToDeparture(on: view, context: context)
        updatePlace(on: view, context: context, follow: follow, isFirstScene: isFirstScene && sceneChanged, sceneChanged: sceneChanged)
    }

    /// What the screen asks of the view whatever scene it shows.
    @inline(never)
    private func setUp(_ view: Map3DMetalView, context: Context) {
        view.lighting = lighting
        view.weather = weather
        view.rain = rain
        view.showsClayOverview = showsClayOverview
        // Decision 2583: the cab is drawn for the way ahead alone.
        view.showsCabInterior = showsCabInterior && sight == nil
        view.onStats = onStats
        view.quality = quality
        // Decision 2016: the sleigh the player flies is steered as a train
        // driven by hand is, and not slowed down while it moves.
        view.setFramePacing(coveredBySheet: isCoveredBySheet, hidden: isHidden, isPaused: isGamePaused,
                            isDriving: manualDriveSpeedKMH?() != nil || feed.santaDrone.isFlying && !isGamePaused)
        view.reduceMotion = context.environment.accessibilityReduceMotion
        view.framingShiftGoal = framingShift
        // Decision 429: the junctions' signals change with the game clock.
        // Decision 732: Hong Kong's signals on its map.
        view.signalClock = Map3DSignalTiming.Clock(world.clock, region: Map3DStreetRegion(world: world))
        // Decision 1208: halve decorative street crowds at 60×+ speed and
        // restore immediately when paused or at 1×/10×.
        view.simulationSpeed = world.clock.speed
        context.coordinator.pinchedOut = pinchedOut
        context.coordinator.onTap = onTap
        context.coordinator.drawing = drawing
        context.coordinator.tapsWhileFollowing = tapsWhileFollowing
        context.coordinator.onCameraGesture = onCameraGesture
        input.update(inputHost)
    }

    /// Points the camera and the trains' feed at what is followed, which it
    /// returns with its lookout (``Map3DFollow/lookout``).
    @inline(never)
    private func showFollowed(on view: Map3DMetalView, context: Context) -> Map3DFollow? {
        // Decision 333: once the first scene has its camera, so the
        // flight starts from it.
        // Decision 403 (續): from the station, where it stands now.
        var follow = follow
        // One switch over a local copy of the subject rather than
        // `follow?.bus`, `.cabin`, ...: those crashed Xcode 26.6's
        // Release optimizer (CopyPropagation). Do not change it back.
        var followedTrain: TrainID?, followedBus: BusID?, followedCabin: CabinID?, followedFerry: FerryBoatID?
        var followedAircraft: Map3DAircraft.FlightID?
        switch follow?.subject {
        case .train(let id)?: followedTrain = id
        case .bus(let id)?: followedBus = id
        case .cabin(let id)?: followedCabin = id
        case .ferry(let id)?: followedFerry = id
        case .aircraft(let id)?: followedAircraft = id
        case .realTrain?, nil: break
        }
        feed.followedAircraft = followedAircraft
        feed.followedBus = followedBus
        feed.followedCabin = followedCabin
        // Decision 672: the lamps of the train followed light its
        // tunnel; over the map, with the switch on, the cars in the
        // tunnels are kept to be seen through the ground, and the
        // tunnels laid for it once a scene (nothing of it when off).
        feed.followedTrain = followedTrain
        feed.buried = showsUnderground && follow == nil
        let xrayFor = showsUnderground ? context.coordinator.shownVersion : nil
        if context.coordinator.xrayVersion != xrayFor {
            context.coordinator.xrayVersion = xrayFor
            view.xray = xrayFor == nil ? nil : built.map { Map3DXRay(scene: $0.scene, snapshot: $0.source.snapshot) }
        }
        view.setBuildingWireframe(follow == nil ? buildingWireframe : nil, revision: follow == nil ? buildingWireframeRevision : 0)
        view.setBuildPreview(follow == nil ? buildPreview : nil, revision: follow == nil ? buildPreviewRevision : 0)
        feed.followedFerry = followedFerry
        if let id = followedTrain, follow?.view == .station, let scene {
            follow?.lookout = Map3DFollow.lookout(of: id, in: world, scene: scene)
        }
        // Decision 578: from the moment it leaves a stop, the next
        // stop's surroundings are built, unless it is too far to be
        // offered.
        context.coordinator.streamer.stops = context.coordinator.stopsAhead(of: followedTrain, in: world, scene: scene)
            + feed.cabinStopsAhead(in: scene) + feed.ferryStopsAhead(in: scene)
        if context.coordinator.shownVersion != nil,
           view.following?.subject != follow?.subject || view.following?.view != follow?.view || view.following?.lookout != follow?.lookout
            || view.following?.windowSide != follow?.windowSide || view.following?.lowCab != follow?.lowCab
            || view.following?.windowSeat != follow?.windowSeat {
            view.follow(follow, reduceMotion: context.environment.accessibilityReduceMotion)
            if follow == nil { context.coordinator.scheduleDeferredOverlaySync(.heading) }
        }
        lookAtSight(on: view, context: context)
        // Decision 2001: whether the train followed stands at a station.
        view.setRideMotion(Map3DFollow.rideMotion(view.following, in: world))
        return follow
    }

    /// Decision 2583: turns the view from the train to ``sight``, worked out
    /// again for a new scene, whose middle may be elsewhere.
    @inline(never)
    private func lookAtSight(on view: Map3DMetalView, context: Context) {
        let coordinator = context.coordinator
        let wanted = sight.flatMap { id in coordinator.shownVersion.map { Coordinator.SightKey(id: id, scene: $0) } }
        guard coordinator.sightShown != wanted else { return }
        let turns = coordinator.sightShown?.id != wanted?.id
        coordinator.sightShown = wanted
        view.look(at: wanted.flatMap { wanted in scene.flatMap { Map3DWindowSights.point(of: wanted.id, in: world, scene: $0) } },
                  turns: turns, reduceMotion: context.environment.accessibilityReduceMotion)
    }

    @inline(never)
    private func flyToDeparture(on view: Map3DMetalView, context: Context) {
        // Decision 334: once there is a scene to fly over.
        if let scene, context.coordinator.shownVersion != nil, let departure, context.coordinator.flownTo != departure {
            context.coordinator.flownTo = departure
            view.ringed = departure.train
            // Decision 2595: `view.fly` clears trackside steering and invokes
            // `onSteerCameraCleared` synchronously (mutating `@Observable`
            // photo-mode state); defer that callback to the next main-actor
            // turn while letting `view.fly` stop steering right away.
            let steeringCleared = view.onSteerCameraCleared
            if steeringCleared != nil {
                view.onSteerCameraCleared = nil
            }
            let world = world
            view.fly(reduceMotion: context.environment.accessibilityReduceMotion) { camera in
                departure.camera(in: world, scene: scene, from: camera)
            }
            if let steeringCleared {
                context.coordinator.scheduleDeferredSteeringCleared(steeringCleared)
            }
        }
    }

    /// Keeps the place named under the camera, the compass's labels and the
    /// corner map in step with the scene and what is `follow`ed.
    @inline(never)
    private func updatePlace(on view: Map3DMetalView, context: Context, follow: Map3DFollow?, isFirstScene: Bool, sceneChanged: Bool) {
        // Decision 1238 (`MAP3D-HSR-COARSE-PLACE-NAME`): always keep
        // `placeContext` synced even when `shownVersion == sceneVersion`
        // so asynchronously loaded `placeNames` / `railways`, language
        // switches, station edits, and follow changes take
        // effect immediately rather than waiting for a scene rebuild.
        if let scene, context.coordinator.shownVersion != nil {
            let previous = context.coordinator.placeContext
            let placeNamesArrived = (previous?.placeNames == nil) && (placeNames != nil)
            let landmarksArrived = (previous?.placeNames?.landmarks == nil) && (placeNames?.landmarks != nil)
            let railwaysArrived = (previous?.railways == nil) && (railways != nil)
            let languageChanged = previous?.language != language
            let followChanged = previous?.follow?.subject != follow?.subject
            let stationCountChanged = previous?.world.stations.count != world.stations.count
            context.coordinator.placeContext = PlaceContext(
                scene: scene,
                world: world,
                railways: railways,
                placeNames: placeNames,
                language: language,
                follow: follow
            )
            let needsForcePlace = isFirstScene || previous == nil || placeNamesArrived || landmarksArrived || railwaysArrived || languageChanged
            let needsForceEdge = isFirstScene || previous == nil || placeNamesArrived || railwaysArrived || languageChanged
            if sceneChanged || needsForcePlace || followChanged || stationCountChanged {
                var targets: Map3DDeferredOverlaySync.Targets = [.currentPlace, .miniMapCamera]
                if sceneChanged || needsForceEdge || stationCountChanged {
                    targets.insert(.edgeLabels)
                }
                // Decision 2595: defer `@Observable` HUD, audio-focus and
                // minimap mutations out of `updateUIView`, coalescing repeated
                // requests within the same turn without losing flags or `force`.
                context.coordinator.scheduleDeferredOverlaySync(
                    targets,
                    forceCurrentPlace: needsForcePlace,
                    forceEdgeLabels: needsForceEdge,
                    forceMiniMapCamera: sceneChanged || isFirstScene
                )
            }
        }
    }

    @inline(never)
    private func takeModels(on view: Map3DMetalView, context: Context) {
        // Decision 546: the scene shown as soon as it is built, its trains
        // as boxes and its street furniture left out until the models are
        // made (``Map3DTrainModels``), then drawn with them.
        if modelsReady, !context.coordinator.hasModels, let models = Map3DTrainModels.shared.uploaded {
            context.coordinator.hasModels = true
            view.useModels(models)
            if let scene, context.coordinator.shownVersion != nil { showTrains(in: scene, on: view, context: context) }
        }
    }

    /// Shows the scene when it is not the one shown. Returns whether it was
    /// not.
    @inline(never)
    private func showNewScene(on view: Map3DMetalView, context: Context) -> Bool {
        guard let scene, context.coordinator.shownVersion != sceneVersion else { return false }
        let first = context.coordinator.shownVersion == nil
        context.coordinator.shownVersion = sceneVersion
        swapScene(to: scene, first: first, on: view, context: context)
        // Decision 714: the camera's target stays over the map.
        view.ground = Map3DStreaming(scene: scene, map: WorldRegion(bounds: world.bounds)).ground
        showTrains(in: scene, on: view, context: context)
        askFeed(in: scene, on: view, context: context)
        if first { openCamera(on: scene, view) }
        context.coordinator.scheduleDeferredOverlaySync(.heading)
        return true
    }

    /// Hands `scene` to the view, whole or the chunks built again, and the
    /// chunks round it to the streamer.
    @inline(never)
    private func swapScene(to scene: Map3DScene, first: Bool, on view: Map3DMetalView, context: Context) {
        // Decision 358: the chunks built ahead that the scene built anew
        // round the same place does not hold, kept until built again.
        let kept = context.coordinator.streamer.kept(for: scene)
        let showing = ContinuousClock.now
        var inPart = false
        var dirtyPoints: [(x: Double, y: Double)] = []
        // Decision 2454: worked out with the scene, off the main thread: a
        // line bought has some 790,000 of them.
        var dirtyKeys: Set<Map3DStreaming.Key>?
        if !first,
           let shown = context.coordinator.shownBuild,
           let neededKeys = built?.rebuiltFrom[shown] ?? (built?.rebuilt?.from == shown ? built?.rebuilt?.keys : nil) {
            dirtyPoints = built?.rebuiltPointsFrom[shown] ?? built?.rebuiltPoints ?? []
            // Decision 517 續 (PR 3b) & Playable 3D (Step 2): swap only the
            // chunks touched since the last shown build, using Metal buffers
            // pre-uploaded off the main thread whenever ready.
            if let ready = built?.upload?.take(for: neededKeys) {
                view.replace(neededKeys, ready: ready, openings: scene.trackCover.openings)
            } else if built?.stagedUpload == true {
                // Decision 1678: many chunks built again with memory short.
                view.replaceStaged(neededKeys, from: scene)
            } else {
                view.replace(neededKeys, from: scene)
            }
            inPart = true
        } else {
            if !first, let edited = built?.edited, edited.from == context.coordinator.shownBuild {
                dirtyKeys = edited.keys
            } else if !first, let prevWorld = context.coordinator.shownWorld, let built {
                dirtyPoints = Map3DSceneRebuild.edits(from: prevWorld, to: built.source.world, snapshot: built.source.snapshot)
            }
            let ready = built?.upload?.take()
            if !first, ready == nil, built?.stagedUpload == true {
                // Decision 1678: built with memory short, its buffers not
                // made ahead: a few chunks a frame in place of the old.
                view.showStaged(scene, keeping: kept)
            } else {
                view.show(scene, ready: ready, keeping: kept)
            }
        }
        // Decision 2357: the tallest landmarks past what is built; the same
        // ones stand after a part of the scene was built again.
        if !inPart { view.showSkyline(of: world, scene: scene) }
        // Decision 2365: and the real mountains past them, from the heights
        // the scene was built on; the same land's stay as they are.
        view.showMountains(of: built.flatMap {
            Map3DHorizonLand(world: $0.source.world, heights: $0.source.heights, originX: scene.originX, originY: scene.originY)
        })
        context.coordinator.shownBuild = built?.buildNumber
        context.coordinator.shownWorld = built?.source.world
        Map3DSceneCache.shared.lastShownBuild = built?.buildNumber
        // Decision 517 續 (PR 3b's measurement): how long handing it over took.
        if let number = built?.buildNumber {
            let took = ContinuousClock.now - showing
            Map3DSceneBuildLog.shared.shown(number, seconds: Double(took.components.seconds) + Double(took.components.attoseconds) * 1e-18)
        }
        context.coordinator.streamer.start(built, kept: kept, inPart: inPart, rebuiltPoints: dirtyPoints, dirtyKeys: dirtyKeys)
    }

    /// What the view asks as it draws `scene`: the labels' places, the
    /// streets' life and where each vehicle is.
    @inline(never)
    private func askFeed(in scene: Map3DScene, on view: Map3DMetalView, context: Context) {
        let feed = feed, labels = trainLabels, tag = stationTag, marks = airportMarks, alerts = alertBubbles, transit = transitMarks
        let airportAnchors: [(id: Int, name: String, at: Map3DPoint)] = world.airports.map { airport in
            let flat = scene.point(worldX: Double(airport.point.x), worldY: Double(airport.point.y), height: 0)
            return (id: airport.id, name: airport.title(in: DisplayLanguage.app),
                    at: Map3DPoint(flat.x, scene.drawnGround.height(x: flat.x, z: flat.z, world: world) + Map3DAirportMarkState.height, flat.z))
        }
        context.coordinator.scheduleDeferredAirportAnchors(airportAnchors, for: marks)
        view.trainHeads = { heads, camera in
            labels.show(feed.labels(heads: heads, camera: camera))
            tag.place(seenBy: camera)
            marks.place(seenBy: camera)
            alerts.place(seenBy: camera)
            transit.place(seenBy: camera)
        }
        view.streetLife = { camera, lights, budget in feed.streetLife(in: scene, camera: camera, lights: lights, budget: budget) }
        // Decision 2421: each frame's pose noted for ``Coordinator/heldOverGround(_:at:)``.
        let coordinator = context.coordinator
        view.busPose = { [weak coordinator] id in Self.noted(feed.busPose(id, in: scene), by: coordinator) }
        view.cabinPose = { [weak coordinator] id in Self.noted(feed.cabinPose(id, in: scene), by: coordinator) }
        view.ferryPose = { [weak coordinator] id in Self.noted(feed.ferryPose(id, in: scene), by: coordinator) }
        view.aircraftPose = { [weak coordinator] id in Self.noted(feed.aircraftPose(id, in: scene), by: coordinator) }
        view.realTrainPose = { [weak coordinator] id in Self.noted(feed.realTrainPose(id, in: scene), by: coordinator) }
        coordinator.upperDecks = scene.upperDecks(in: world)
        // Decision 583: the strip built ahead lies the way the followed
        // cabin runs; decision 585 PR-4: or boat.
        context.coordinator.streamer.ahead = { [weak view] in
            // One switch over a local copy of the subject: the chained
            // `following?.cabin ?? .ferry ?? .realTrain` crashed Xcode
            // 26.6's Release optimizer (CopyPropagation). Do not change it back.
            let subject = view?.following?.subject
            let found: Map3DFollow.Pose?
            switch subject {
            case .cabin(let id)?: found = feed.cabinPose(id, in: scene)
            case .ferry(let id)?: found = feed.ferryPose(id, in: scene)
            // Decision 606: or real train.
            case .realTrain(let id)?: found = feed.realTrainPose(id, in: scene)
            // Decision 702: or aircraft.
            case .aircraft(let id)?: found = feed.aircraftPose(id, in: scene)
            case .train?, .bus?:
                return view?.followedForward
            case nil:
                found = nil
            }
            guard let pose = found else { return view?.followedForward }
            return SIMD2(pose.forward.x, pose.forward.z)
        }
    }

    /// The camera the first scene opens with.
    @inline(never)
    private func openCamera(on scene: Map3DScene, _ view: Map3DMetalView) {
        if let start {
            // Decision 269: where the 2D map was, as close, straight down.
            view.camera = Map3DHandoff.camera(from: start, in: scene, viewport: view.camera.viewport)
        } else if let resumes {
            // Decision 517: back where Build left, turned and leaning as it was.
            view.camera = resumes.camera(in: scene, viewport: view.camera.viewport)
        } else {
            // Open over the place the 2D map showed (decision 313, later),
            // as close as it was but never further than the whole scene
            // (decision 645, D5), or from the settings the middle of what
            // is built, the whole scene in view.
            let width = Float((scene.region.maxX - scene.region.minX) / Double(WorldCoordinate.unitsPerMetre))
            let height = Float((scene.region.maxY - scene.region.minY) / Double(WorldCoordinate.unitsPerMetre))
            let target = openedAt.map { scene.point(worldX: $0.x, worldY: $0.y, height: 0) } ?? .zero
            let distance = Map3DHandoff.openingDistance(of: openedAt, sceneSpan: max(width, height),
                                                        viewportHeight: Double(view.camera.viewport.height))
            view.camera = Map3DCamera(target: target, distance: distance, viewport: view.camera.viewport)
        }
        #if DEBUG
        // Decision 555: a screenshot's camera, over its scene's place.
        if let camera = Self.screenshotCamera(in: scene, of: world, viewport: view.camera.viewport) { view.camera = camera }
        #endif
    }

    #if DEBUG
    /// Decision 555: the camera `-screenshot-3d-view` asks for over the
    /// place of the `-screenshot-scene` (Debug builds only).
    private static func screenshotCamera(in scene: Map3DScene, of world: GameWorld, viewport: (width: Float, height: Float)) -> Map3DCamera? {
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        guard let asked = value("-screenshot-3d-view").flatMap(Map3DScreenshotView.init) else { return nil }
        // Decision 575 續 (CABLEMAP): over a span of the cable car.
        if let span = value("-screenshot-3d-cableway") { return asked.camera(cableway: span, in: scene, of: world, viewport: viewport) }
        // Decision 585 PR-3 (FERRY3): over the first ferry's first boat.
        if arguments.contains("-screenshot-3d-ferry") { return asked.camera(ferryIn: scene, of: world, viewport: viewport) }
        // Decision 696: over the company's railway museum.
        if arguments.contains("-screenshot-3d-museum") { return asked.camera(museumIn: scene, of: world, viewport: viewport) }
        // Decision 732: over the signalled junction nearest a place.
        if let at = value("-screenshot-3d-signal")?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 {
            return asked.camera(signalNear: (latitude: at[0], longitude: at[1]), alongTheRoad: arguments.contains("-screenshot-3d-along"),
                                in: scene, of: world, viewport: viewport)
        }
        // Decision 602: over a place of the scene's map ("latitude,longitude").
        if let at = value("-screenshot-3d-at")?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 {
            return asked.camera(at: (latitude: at[0], longitude: at[1]), in: scene, of: world, viewport: viewport)
        }
        guard let place = value("-screenshot-scene").flatMap(ScreenshotScene.init(rawValue:))?.place else { return nil }
        return asked.camera(at: place, in: scene, of: world, viewport: viewport)
    }
    #endif

    /// `pose`, noted as the followed vehicle's in the frame being drawn.
    @MainActor private static func noted(_ pose: Map3DFollow.Pose?, by coordinator: Coordinator?) -> Map3DFollow.Pose? {
        coordinator?.followedPose = pose
        return pose
    }

    /// Draws `scene`'s trains on `view`: with the models once they are
    /// made (decision 546), boxes before.
    private func showTrains(in scene: Map3DScene, on view: Map3DMetalView, context: Context) {
        // Decision 338: the train pack's sets, unlocked for every player
        // since its later note.
        let unlocked = TrainPack.isUnlocked
        let pushPullE1000 = UserDefaults.standard.bool(forKey: TrainPack.pushPullE1000Key)
        // Never read before they are made: the main thread would wait for them.
        let feed = feed, models = context.coordinator.hasModels ? Map3DTrainModels.shared.uploaded.map { uploaded in
            var pack = uploaded.pack
            pack.locked = TrainPack.locked(unlocked: unlocked, pushPullE1000: pushPullE1000)
            return pack
        } : nil
        view.trains = { [weak view, weak coordinator = context.coordinator] eye, reach in
            let frame = feed.frame(in: scene, models: models, eye: eye, target: view?.camera.target, ringed: view?.ringed,
                                   reach: reach, lit: view?.lampsLit ?? true,
                                   microAnim: view?.microAnimBudget ?? .off,
                                   streamedPlatforms: view?.streamedPlatforms ?? .init(),
                                   markerPosts: view?.wantsMarkerPosts ?? false)
            coordinator?.noteTrain(in: frame.heads)
            return frame
        }
        view.trainBoards = { [railways] frame in feed.trainBoards(of: frame, in: scene, models: models, railways: railways) }
        view.fireworks = { camera, lighting, light in feed.fireworks(in: scene, camera: camera, night: lighting.night, light: light) }
    }

    /// What the place names, the compass's labels and the corner map are
    /// worked out from. A reference (decision 2427): the scene and the world
    /// are large values, and as a tuple each field asked for copied all of
    /// it onto the main thread's stack.
    final class PlaceContext {
        let scene: Map3DScene
        let world: GameWorld
        let railways: RealRailways?
        let placeNames: PlaceNames?
        let language: DisplayLanguage
        let follow: Map3DFollow?

        init(scene: Map3DScene, world: GameWorld, railways: RealRailways?, placeNames: PlaceNames?, language: DisplayLanguage, follow: Map3DFollow?) {
            self.scene = scene
            self.world = world
            self.railways = railways
            self.placeNames = placeNames
            self.language = language
            self.follow = follow
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var view: Map3DMetalView?
        var shownVersion: Int?
        /// Decision 517 續 (PR 3b): the number of the build shown
        /// (``Map3DSceneBuildLog``), whose chunks a scene built again from
        /// it replaces only where it built them again.
        var shownBuild: Int?
        /// Decision 1183: the world of the last shown build, so even a fallback
        /// whole-scene rebuild still invalidates streamed chunks around edits.
        var shownWorld: GameWorld?
        /// Decision 672: the scene the see-through tunnels were laid for;
        /// `nil` while the switch is off.
        var xrayVersion: Int?
        /// Decision 2583: the landmark the view was last turned to, and the
        /// scene it was looked for in.
        struct SightKey: Hashable {
            let id: String
            let scene: Int
        }
        var sightShown: SightKey?
        /// Decision 546: whether the view has the train models.
        var hasModels = false
        /// Decision 358.
        let streamer = Map3DChunkStreamer()
        /// Decision 578: the stop ahead's platform eye, worked out again
        /// only when the train, its stop or the scene changes.
        private var stopAhead: (train: TrainID, station: StationID, originX: Double, originY: Double, eye: Map3DPoint?)?

        func stopsAhead(of train: TrainID?, in world: GameWorld, scene: Map3DScene?) -> [Map3DPoint] {
            guard let train, let scene, let station = world.map3DStopAhead(of: train),
                  Map3DFollow.stationViewIsOffered(remainingMetres: world.map3DMetresToStopAhead(of: train)) else {
                stopAhead = nil
                return []
            }
            if let known = stopAhead, known.train == train, known.station == station,
               known.originX == scene.originX, known.originY == scene.originY {
                return known.eye.map { [$0] } ?? []
            }
            let eye = Map3DFollow.lookout(of: train, at: station, in: world, scene: scene)?.eye
            stopAhead = (train, station, scene.originX, scene.originY, eye)
            return eye.map { [$0] } ?? []
        }
        /// Decision 334: the departure last flown to.
        var flownTo: Map3DNextDeparture?
        var pinchedOut: (() -> Void)?
        var onTap: (@MainActor (Map3DCamera, CGPoint) -> Void)?
        var onCameraGesture: (@MainActor () -> Void)?
        /// Decision 987: the photo mode's tap, while following too.
        var tapsWhileFollowing = false
        /// Decision 313: the distance as the pinch under way began; decision
        /// 1866: and the one the fingers ask for, which goes on past the end
        /// of the camera's reach.
        private var pinchFrom: Float?
        private var pinchAsked: Float = 0
        /// Decision 555: the two fingers under way, whether they lean the
        /// map, the camera as they touched down and how far down the
        /// screen the lean has taken them so far.
        private var tiltDrag: Map3DTiltDrag?
        private var tiltStart: Map3DCamera?
        private var tiltDropped: Float = 0
        /// Decision 1923: the lean held back over the hills.
        private var leanHold = Map3DLeanHold()
        /// Decision 2421: the following camera held over the ground, the
        /// followed vehicle's pose in the frame being drawn (noted as the
        /// view asks for it, before it moves the camera) and the bridges
        /// whose road the camera goes under.
        private var followHold = Map3DFollowGroundHold()
        var followedPose: Map3DFollow.Pose?
        var upperDecks: [Map3DUpperDeck] = []
        /// Whether two fingers are leaning the map: the pinch and the turn wait.
        private var leaning: Bool { tiltDrag?.verdict == .leans }
        /// Decision 1859: what one finger draws; the last one kept, for a
        /// drag the tool's going cuts short.
        var drawing: Map3DDrawing? {
            didSet { if let drawing { lastDrawing = drawing } }
        }
        private var lastDrawing: Map3DDrawing?
        private var stroke = Map3DDrawStroke()
        /// Whether the drag under way draws rather than moves the map.
        private var panDraws = false
        /// Decision 2500: whether the last touch on the map was the pencil's.
        private var touchIsPencil = false
        weak var input: IPadProInput?
        private let compass: Map3DCompassState
        private let currentPlace: Map3DCurrentPlaceState
        private let edgeLabels: Map3DCompassEdgeLabelsState
        private let miniMapCamera: Map3DMiniMapState
        weak var cameraLink: Map3DCameraLink?
        private var placeTracker = CurrentPlaceNameTracker()
        private var edgeLabelsTracker = Map3DCompassEdgeLabelsTracker()
        var placeContext: PlaceContext?
        /// The turn back to north running, a frame at a time.
        private var northLink: CADisplayLink?
        private var northTurn: (start: Float, began: CFTimeInterval, seconds: Double)?
        /// Decision 2595: coalesces overlay-state updates requested inside
        /// `Map3DView.updateUIView(_:context:)` onto the next main-actor turn.
        private var deferredOverlaySync = Map3DDeferredOverlaySync()
        private let deferredOverlaySyncTask = Map3DDeferredTaskSlot()
        private var pendingAirportAnchors: (marks: Map3DAirportMarkState, anchors: [(id: Int, name: String, at: Map3DPoint)])?
        private var pendingSteeringCleared: (@MainActor () -> Void)?

        init(compass: Map3DCompassState, currentPlace: Map3DCurrentPlaceState, edgeLabels: Map3DCompassEdgeLabelsState,
             miniMapCamera: Map3DMiniMapState, cameraLink: Map3DCameraLink? = nil) {
            self.compass = compass
            self.currentPlace = currentPlace
            self.edgeLabels = edgeLabels
            self.miniMapCamera = miniMapCamera
            self.cameraLink = cameraLink
            super.init()
            compass.turnNorth = { [weak self] reduceMotion in
                guard self?.view?.following == nil else { return }
                self?.turnNorth(reduceMotion: reduceMotion)
            }
        }

        /// Decision 2595: merges `targets` into the pending deferred overlay
        /// batch and schedules a single `@MainActor` flush task when none is
        /// already queued.
        func scheduleDeferredOverlaySync(
            _ targets: Map3DDeferredOverlaySync.Targets,
            forceCurrentPlace: Bool = false,
            forceEdgeLabels: Bool = false,
            forceMiniMapCamera: Bool = false
        ) {
            guard let token = deferredOverlaySync.enqueue(
                targets,
                forceCurrentPlace: forceCurrentPlace,
                forceEdgeLabels: forceEdgeLabels,
                forceMiniMapCamera: forceMiniMapCamera
            ) else { return }
            scheduleDeferredFlush(for: token)
        }

        func scheduleDeferredAirportAnchors(
            _ anchors: [(id: Int, name: String, at: Map3DPoint)],
            for marks: Map3DAirportMarkState
        ) {
            pendingAirportAnchors = (marks, anchors)
            scheduleDeferredOverlaySync(.airportAnchors)
        }

        func scheduleDeferredSteeringCleared(_ cleared: @escaping @MainActor () -> Void) {
            pendingSteeringCleared = cleared
            scheduleDeferredOverlaySync(.steeringCleared)
        }

        private func scheduleDeferredFlush(for token: Map3DDeferredOverlaySync.Token) {
            deferredOverlaySyncTask.replace { slotTag in
                Task { @MainActor [weak self] in
                    guard let self, !Task.isCancelled else { return }
                    self.deferredOverlaySyncTask.clear(ifTagMatches: slotTag)
                    self.flushDeferredOverlaySync(token)
                }
            }
        }

        private func flushDeferredOverlaySync(_ token: Map3DDeferredOverlaySync.Token) {
            guard let batch = deferredOverlaySync.takeBatch(for: token) else { return }
            let airportAnchors = batch.targets.contains(.airportAnchors) ? pendingAirportAnchors : nil
            if batch.targets.contains(.airportAnchors) {
                pendingAirportAnchors = nil
            }
            let steeringCleared = batch.targets.contains(.steeringCleared) ? pendingSteeringCleared : nil
            if batch.targets.contains(.steeringCleared) {
                pendingSteeringCleared = nil
            }
            if let steeringCleared {
                guard !Task.isCancelled, deferredOverlaySync.isAlive(for: token) else { return }
                if view?.steerCamera == nil {
                    steeringCleared()
                }
            }
            guard let view else { return }
            if let airportAnchors {
                guard !Task.isCancelled, deferredOverlaySync.isAlive(for: token) else { return }
                airportAnchors.marks.set(airportAnchors.anchors)
                airportAnchors.marks.place(seenBy: view.camera)
            }
            if batch.targets.contains(.heading) {
                guard !Task.isCancelled, deferredOverlaySync.isAlive(for: token) else { return }
                showHeading()
            }
            let camera = view.camera
            let now = CACurrentMediaTime()
            if batch.targets.contains(.currentPlace) {
                guard !Task.isCancelled, deferredOverlaySync.isAlive(for: token) else { return }
                updateCurrentPlace(camera: camera, at: now, force: batch.forceCurrentPlace)
            }
            if batch.targets.contains(.edgeLabels) {
                guard !Task.isCancelled, deferredOverlaySync.isAlive(for: token) else { return }
                updateCompassEdgeLabels(camera: camera, at: now, force: batch.forceEdgeLabels)
            }
            if batch.targets.contains(.miniMapCamera) {
                guard !Task.isCancelled, deferredOverlaySync.isAlive(for: token) else { return }
                updateMiniMapCamera(camera: camera, at: now, force: batch.forceMiniMapCamera)
            }
        }

        /// Decision 2595: cancels pending deferred overlay work and any active
        /// north-turn display link when the representable is dismantled.
        func teardown() {
            deferredOverlaySync.cancelAll()
            deferredOverlaySyncTask.cancel()
            pendingAirportAnchors = nil
            pendingSteeringCleared = nil
            stopTurningNorth()
        }

        /// Decision 1074 (CURRENT-PLACE-NAME): updates the current place pill
        /// when the camera focus moves far enough after the throttle interval.
        func updateCurrentPlace(camera: Map3DCamera, at time: Double, force: Bool = false) {
            guard let placeContext else { return }
            let position = placeContext.scene.worldPosition(of: camera.target)
            if placeTracker.update(
                worldX: position.x,
                worldY: position.y,
                at: time,
                world: placeContext.world,
                railways: placeContext.railways,
                placeNames: placeContext.placeNames,
                language: placeContext.language,
                force: force
            ) {
                currentPlace.place = placeTracker.current
            }
            currentPlace.onFocusChange?(position.x, position.y, placeTracker.current, time)
        }

        /// Decision 1077 (SMALLSF-COMPASS-EDGE-LABELS): updates the edge-of-screen
        /// directional destination labels when the camera moves or rotates.
        func updateCompassEdgeLabels(camera: Map3DCamera, at time: Double, force: Bool = false) {
            guard let placeContext else { return }
            let position = placeContext.scene.worldPosition(of: camera.target)
            if edgeLabelsTracker.update(
                worldX: position.x,
                worldY: position.y,
                heading: camera.heading,
                at: time,
                world: placeContext.world,
                railways: placeContext.railways,
                placeNames: placeContext.placeNames,
                language: placeContext.language,
                force: force
            ) {
                edgeLabels.labels = edgeLabelsTracker.current
            }
        }

        /// Decision 1648 (`YEO-2`) & Decision 1662: mirrors the 3D camera's
        /// world-space pose for the corner minimap's live FOV cone with time
        /// throttling.
        func updateMiniMapCamera(camera: Map3DCamera, at time: Double, force: Bool = false) {
            guard let scene = placeContext?.scene else { return }
            miniMapCamera.update(camera: camera, in: scene, at: time, force: force)
        }

        /// Decision 1923: this frame's free camera, leaned no lower than the
        /// ground under its eye allows (``Map3DLeanHold``), set on the view
        /// before the frame is drawn. Decision 2421: a camera that follows
        /// is held over it by its eye's height instead
        /// (``Map3DFollowGroundHold``). As it is before there is a scene.
        func heldOverGround(_ camera: Map3DCamera, at time: Double) -> Map3DCamera {
            let pose = followedPose
            followedPose = nil
            guard let view, let placeContext else { return camera }
            let scene = placeContext.scene, world = placeContext.world, following = view.following
            let held: Map3DCamera
            if following == nil {
                followHold = Map3DFollowGroundHold()
                let grid = scene.drawnGround
                held = leanHold.held(camera, over: { x, z in grid.height(x: x, z: z, world: world) })
            } else {
                held = followHold.held(camera, following: following, pose: pose, at: time, in: scene, of: world, decks: upperDecks,
                                       reduceMotion: view.reduceMotion || UIAccessibility.isReduceMotionEnabled)
            }
            if held != camera { view.camera = held }
            return held
        }

        /// Notes the followed train's pose among this frame's `heads`.
        func noteTrain(in heads: [Map3DTrains.Head]) {
            // A local copy of the subject: see ``Map3DMetalView``'s note on
            // Xcode 26.6's Release optimizer.
            let subject = view?.following?.subject
            guard case .train(let id)? = subject else { return }
            followedPose = heads.first { $0.train == id }?.pose
        }

        /// Tells the compass the way the camera faces now.
        func showHeading() {
            guard let view else { return }
            let turn = view.camera.turnFromNorth, facesNorth = view.camera.facesNorth
            if compass.turn != turn { compass.turn = turn }
            if compass.facesNorth != facesNorth { compass.facesNorth = facesNorth }
        }

        /// Turns the map back to north: at once with Reduce Motion, or
        /// else over ``MotionRule/turnNorth``. A finger on the map stops it
        /// where it is, as the reference's map does.
        func turnNorth(reduceMotion: Bool) {
            guard let view else { return }
            stopTurningNorth()
            guard let rule = MotionRule.turnNorth.running(reduceMotion: reduceMotion) else {
                view.camera = view.camera.turnedNorth(from: view.camera.heading, progress: 1)
                showHeading()
                updateCompassEdgeLabels(camera: view.camera, at: CACurrentMediaTime(), force: true)
                return
            }
            northTurn = (view.camera.heading, CACurrentMediaTime(), rule.seconds)
            let link = CADisplayLink(target: self, selector: #selector(northStep(_:)))
            link.add(to: .main, forMode: .common)
            northLink = link
        }

        @objc private func northStep(_ link: CADisplayLink) {
            guard let view, let turn = northTurn else { return stopTurningNorth() }
            let progress = Float((link.timestamp - turn.began) / turn.seconds)
            view.camera = view.camera.turnedNorth(from: turn.start, progress: progress)
            showHeading()
            if progress >= 1 {
                stopTurningNorth()
                updateCompassEdgeLabels(camera: view.camera, at: link.timestamp, force: true)
            }
        }

        private func stopTurningNorth() {
            northLink?.invalidate()
            northLink = nil
            northTurn = nil
        }

        @objc func pan(_ recognizer: UIPanGestureRecognizer) {
            if recognizer.state == .began {
                stopTurningNorth()
                onCameraGesture?()
            }
            guard let view else { return }
            view.noteCameraInteraction()
            // Decision 333: following, the camera stays on the train, as
            // Mini Tokyo 3D holds its map still while it tracks one.
            guard view.following == nil else {
                recognizer.setTranslation(.zero, in: view)
                return
            }
            if recognizer.state == .began {
                panDraws = drawing.map { PencilTouchRule.draws(isPencil: touchIsPencil, fingerDraws: $0.fingerDraws) } ?? false
            }
            if panDraws {
                draw(recognizer, on: view)
                return
            }
            view.stopFlyingBack()
            let moved = recognizer.translation(in: view)
            view.camera = view.camera.panned(dx: Float(moved.x), dy: Float(moved.y))
            recognizer.setTranslation(.zero, in: view)
        }

        /// Decision 1859: one finger draws with the tool. What a drag began
        /// as it stays until the finger lifts, so a drag never turns from
        /// drawing into moving the map under the finger.
        private func draw(_ recognizer: UIPanGestureRecognizer, on view: Map3DMetalView) {
            guard let drawing else {
                cancelDrawing()
                return
            }
            let at = recognizer.location(in: view)
            func place(_ point: CGPoint) -> PlanPoint? { drawing.place(view.camera, point) }
            switch recognizer.state {
            case .began:
                // A drag is known as one some points on: it began where the
                // finger went down.
                let moved = recognizer.translation(in: view)
                stroke.begin(at: place(CGPoint(x: at.x - moved.x, y: at.y - moved.y)))
                if let span = stroke.move(to: place(at)) { drawing.draw(span.from, span.to, .moved) }
            case .changed:
                if let span = stroke.move(to: place(at)) { drawing.draw(span.from, span.to, .moved) }
            case .ended:
                if let span = stroke.end(at: place(at)) { drawing.draw(span.from, span.to, .ended) }
            default:
                cancelDrawing()
            }
        }

        /// What is being drawn is let go of: a second finger came down, or
        /// the tool was put away.
        private func cancelDrawing() {
            if let span = stroke.cancel() { lastDrawing?.draw(span.from, span.to, .cancelled) }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // Decision 2500: a hand resting beside the pencil is no second
            // finger, and does not end what the pencil draws.
            guard input?.takes(touch) ?? true else { return false }
            touchIsPencil = touch.type == .pencil
            if stroke.isDrawing { cancelDrawing() }
            // Decision 1893: the full rate from the touch, before it moves.
            view?.noteCameraInteraction()
            return true
        }

        /// Decision 2500: the keys held, a trackpad's scroll or the pencil's
        /// roll move the view as fingers do: not while it follows something.
        func step(_ step: KeyboardCameraStep) {
            guard let view, view.following == nil, !step.isStill else { return }
            stopTurningNorth()
            onCameraGesture?()
            view.noteCameraInteraction()
            view.stopFlyingBack()
            var camera = view.camera.panned(dx: Float(step.dragX), dy: Float(step.dragY))
            if step.turn != 0 { camera = camera.turned(by: Float(step.turn)) }
            if step.leanY != 0 { camera = camera.leaned(dy: Float(step.leanY)) }
            view.camera = camera
            if step.turn != 0 { showHeading() }
        }

        /// Decision 2500: a wheel, or a scroll with ⌘ held, brings the view
        /// closer or farther, what it follows too.
        func zoom(by factor: Float) {
            guard let view else { return }
            view.noteCameraInteraction()
            guard view.following == nil else { return view.zoomFollow(by: factor) }
            stopTurningNorth()
            onCameraGesture?()
            view.stopFlyingBack()
            view.camera = view.camera.zoomed(by: factor)
        }

        @objc func pinch(_ recognizer: UIPinchGestureRecognizer) {
            if recognizer.state == .began {
                stopTurningNorth()
                onCameraGesture?()
            }
            guard let view else { return }
            view.noteCameraInteraction()
            // Decision 333: following, a pinch moves the camera in or out.
            if view.following != nil {
                view.zoomFollow(by: Float(recognizer.scale))
                recognizer.scale = 1
                return
            }
            // Decision 555: two fingers leaning the map do not zoom it.
            guard !leaning else {
                recognizer.scale = 1
                pinchFrom = nil
                return
            }
            view.stopFlyingBack()
            if recognizer.state == .began {
                pinchFrom = view.camera.distance
                pinchAsked = view.camera.distance
            }
            let scale = Float(recognizer.scale)
            view.camera = view.camera.zoomed(by: scale)
            // Closer again, it asks for no more than it has.
            pinchAsked = scale > 0 && scale < 1 ? pinchAsked / scale : view.camera.distance
            recognizer.scale = 1
            // Decision 313: decided as the fingers lift. Decision 1866: the
            // map stays, however far out.
            guard recognizer.state == .ended else {
                if recognizer.state == .cancelled || recognizer.state == .failed { pinchFrom = nil }
                return
            }
            if let before = pinchFrom, Map3DHandoff.pointsAtOverview(from: before, asked: pinchAsked) { pinchedOut?() }
            pinchFrom = nil
        }

        /// Decision 555: two fingers dragged up the screen lean the map
        /// over, down stand it up again, as far as the distance's own
        /// tilt (``Map3DCamera/leaned(dy:)``); following a train they do
        /// nothing. Until ``Map3DTiltDrag`` tells a lean from a pinch or a
        /// turn, those act; once it leans, the camera's distance and
        /// heading go back to where the fingers touched down. The tilt
        /// follows the fingers, with no animation of its own, so Reduce
        /// Motion leaves it as it is. How low it may lean over a hill is
        /// decided as the frame is drawn (``heldOverGround(_:)``).
        @objc func tilt(_ recognizer: UIPanGestureRecognizer) {
            guard let view else { return }
            view.noteCameraInteraction()
            func fingers() -> (Map3DTiltDrag.Point, Map3DTiltDrag.Point)? {
                guard recognizer.numberOfTouches == 2 else { return nil }
                let a = recognizer.location(ofTouch: 0, in: view), b = recognizer.location(ofTouch: 1, in: view)
                return ((Float(a.x), Float(a.y)), (Float(b.x), Float(b.y)))
            }
            switch recognizer.state {
            case .began:
                stopTurningNorth()
                onCameraGesture?()
                tiltDrag = nil
                tiltStart = nil
                tiltDropped = 0
                guard view.following == nil, let (a, b) = fingers() else { return }
                tiltDrag = Map3DTiltDrag(a, b)
                tiltStart = view.camera
            case .changed:
                guard var drag = tiltDrag, view.following == nil, let (a, b) = fingers() else { return }
                let was = drag.verdict
                guard drag.move(a, b) == .leans else {
                    tiltDrag = drag
                    return
                }
                tiltDrag = drag
                if was != .leans, let start = tiltStart {
                    view.stopFlyingBack()
                    var camera = view.camera
                    camera.distance = start.distance
                    camera.heading = start.heading
                    view.camera = camera
                    showHeading()
                }
                let drop = drag.drop(a, b)
                view.camera = view.camera.leaned(dy: drop - tiltDropped)
                tiltDropped = drop
            default:
                tiltDrag = nil
                tiltStart = nil
                tiltDropped = 0
            }
        }

        /// Decision 517 續: following a train, a tap does nothing here
        /// (but the photo mode's, decision 987).
        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view, view.following == nil || tapsWhileFollowing, let onTap else { return }
            view.noteCameraInteraction()
            onTap(view.camera, recognizer.location(in: view))
        }

        @objc func rotate(_ recognizer: UIRotationGestureRecognizer) {
            if recognizer.state == .began {
                stopTurningNorth()
                onCameraGesture?()
            }
            guard let view else { return }
            view.noteCameraInteraction()
            guard view.following == nil, !leaning else {
                recognizer.rotation = 0
                return
            }
            view.stopFlyingBack()
            view.camera = view.camera.turned(by: -Float(recognizer.rotation))
            recognizer.rotation = 0
            showHeading()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

/// Decision 1859: one finger drawing on the map: the place on the ground
/// under it, and what to do from where it began to there.
struct Map3DDrawing {
    /// Decision 2500: whether a finger draws, or only the pencil.
    let fingerDraws: Bool
    let place: @MainActor (Map3DCamera, CGPoint) -> PlanPoint?
    let draw: @MainActor (PlanPoint, PlanPoint, Map3DDrawPhase) -> Void
}

/// Decision 313: the Metal view, for the screen to read its camera as the
/// player leaves for the 2D map. The camera stays the view's own.
/// Decision 1348: notifies listeners when the Metal view is rebuilt or torn
/// down so the photo mode never keeps a stale trackside active flag.
@MainActor
final class Map3DCameraLink {
    weak var view: Map3DMetalView?
    var onViewChanged: (@MainActor (Map3DMetalView?) -> Void)?
    var camera: Map3DCamera? { view?.camera }
    /// Decision 2595: `attach(_:)` runs inside SwiftUI's `makeUIView` and
    /// `dismantleUIView`, so `onViewChanged` (which syncs `@Observable`
    /// photo-mode state) is deferred to the next main-actor turn.
    private let viewChangeTask = Map3DDeferredTaskSlot()

    func attach(_ newView: Map3DMetalView?) {
        let changed = view !== newView
        view = newView
        guard changed else { return }
        viewChangeTask.replace { tag in
            Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.viewChangeTask.clear(ifTagMatches: tag)
                self.onViewChanged?(self.view)
            }
        }
    }
}
