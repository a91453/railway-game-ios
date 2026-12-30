import GameCore
import GamePresentation
import os
import SwiftUI
import UIKit
#if DEBUG
import UIKit.UIGestureRecognizerSubclass
#endif

@main
struct RailwayGameApp: App {
    /// Starts, continues and saves games for the app's lifetime (Stage C4).
    ///
    /// The game being played is its `GameSession`, the single authority over
    /// that game's world. Views get the session and change the world only
    /// through its methods, which apply `GameWorld` commands; nothing else
    /// keeps a copy of the world.
    @State private var launcher: GameLauncher
    /// The music and sounds, for the app's lifetime: the launcher hands
    /// its player to every game.
    @State private var audio: GameAudio
    /// Game Center (decision 396): signed in in the background, never in
    /// the way of the start.
    @State private var gameCenter: GameCenterLink
    /// Decision 1791: StoreKit 2 coordinator bridge for the 0.8.0 paywall.
    @State private var iapStore: IAPStoreModel
    /// The combined phase of all the app's scenes.
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        // Each UI test starts from the same settings, as from the same empty
        // save folder: the map's layers and style (`@AppStorage`) and the
        // sound switches stay on the device across launches, so a test that
        // leaves the land value layer on, or stops between turning a switch
        // off and on, changed how every later test began. Before anything
        // reads them.
        if DebugLaunch.isSet("-ui-testing") {
            TrapTrace.install()
        }
        if DebugLaunch.isSet("-ui-testing"), let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: domain)
            // The one-time card about track numbers and routes (decision
            // 201, later) starts seen, as the start screen's first-time
            // card starts closed: on settings emptied at every launch it came
            // up in every test whose line has double track or whose lines
            // panel shows the route menus, an alert over the switch or map
            // the test went on to touch (main's full lane, run 38404565525).
            // A test of the card itself asks for it with -show-route-hint.
            if !DebugLaunch.isSet("-show-route-hint") {
                UserDefaults.standard.set(true, forKey: RouteHint.seenKey)
            }
            // Likewise the one-time card about passing loops (decision 204,
            // later), which comes up when a line's train first waits on
            // single track.
            UserDefaults.standard.set(true, forKey: PassingLoopHint.seenKey)
            // And the card of real island stations (decision 770), which
            // opened by itself over the real-world demo and covered the
            // toolbar a test went on to tap (REVIEW-L22: main's full lane,
            // run 43687762390). A test of the card asks with
            // -show-island-rebuild-list.
            if !DebugLaunch.isSet("-show-island-rebuild-list") {
                UserDefaults.standard.set(true, forKey: GameSession.islandRebuildListSeenKey)
            }
            // And the one-time line under the construction HUD about its
            // height cell (``HeightSlideHint``): it makes the top column
            // deeper under every stretch a test previews. A test of the
            // line itself asks for it with -show-height-hint.
            if !DebugLaunch.isSet("-show-height-hint") {
                UserDefaults.standard.set(true, forKey: HeightSlideHint.seenKey)
            }
            // Decision 311: the building layer starts put away, as a player
            // who hid it would have it: shown as soon as building began,
            // its legend took the corner where tests tap the map and the
            // mini map. A test of it asks for it with -show-building-layer.
            if !DebugLaunch.isSet("-show-building-layer") {
                UserDefaults.standard.set(false, forKey: BuildingLayerShortcut.autoShowsKey)
            }
        }
        // The 3D map's train models made at launch, for a UI test that
        // opens the 3D map (``Map3DModelsWarmUp``).
        if DebugLaunch.isSet("-ui-test-3d-models-first") {
            Map3DModelsWarmUp.shared.start()
        }
        // And silently: the music and sounds only take the runner's CPU
        // (``GameAudio/init(defaults:plays:)``); no test listens to them.
        let uiTestingSilent = DebugLaunch.isSet("-ui-testing")
        #else
        let uiTestingSilent = false
        #endif
        #if DEBUG || QA_HARNESS
        let qaSilent = QACommandRunner.isRequested
        #else
        let qaSilent = false
        #endif
        let plays = !uiTestingSilent && !qaSilent
        // Decision 418: what the system records of freezes and exits, kept
        // on the device for a problem report.
        DeviceDiagnosticsRecorder.shared.start()
        let audio = GameAudio(plays: plays)
        let launcher = RailwayGameApp.makeLauncher()
        launcher.playSound = { audio.play($0) }
        launcher.previewSound = { audio.preview($0) }
        launcher.duckMusic = { audio.duckMusic($0) }
        launcher.runningSound = { audio.setRunning($0) }
        launcher.weatherSound = { audio.setWeather($0) }
        launcher.platformAmbienceSound = { audio.setPlatformAmbience($0) }
        launcher.biomeAmbienceSound = { audio.setBiomeAmbience($0) }
        launcher.cabAnnouncement = { audio.handleCabAnnouncement($0) }
        launcher.musicMoodTarget = { audio.updateMoodTarget($0, at: $1) }
        // Decision 2171: on a device of little memory, the worlds built for
        // the purchase card's offer go when the system warns.
        _ = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak launcher] _ in
            // Delivered on the main queue.
            MainActor.assumeIsolated { launcher?.session?.memoryRunsShort(on: FrameTimeRecorder.memoryTier) }
        }
        // Decision 1791: wire the StoreKit 2 coordinator at launch so
        // `Transaction.updates` starts immediately. When the paywall is off
        // (0.7.x default), `start` performs zero store or Keychain calls.
        let iapConfiguration = RailwayGameApp.makeIAPConfiguration()
        let iapCoordinator = AppStoreIAPCoordinator(
            configuration: iapConfiguration,
            client: LiveStoreKit2Client(),
            keychain: IAPKeychainStore(synchronizableKeys: [AppStoreIAPCoordinator.freeMapKeychainKey])
        )
        launcher.mapUnlock = iapCoordinator
        let iapStore = IAPStoreModel(coordinator: iapCoordinator) { [weak launcher] _ in
            launcher?.syncSessionAirRoutes()
        }
        let initialStarterEvidence = launcher.starterEvidence()
        Task { @MainActor in
            await iapCoordinator.start(localEvidence: initialStarterEvidence)
        }
        _audio = State(initialValue: audio)
        _launcher = State(initialValue: launcher)
        _iapStore = State(initialValue: iapStore)
        let gameCenter = GameCenterLink()
        #if DEBUG
        // UI tests play signed out: no sign-in to come up over a test.
        let uiTestingSignedOut = DebugLaunch.isSet("-ui-testing")
        #else
        let uiTestingSignedOut = false
        #endif
        #if DEBUG || QA_HARNESS
        let qaSignedOut = QACommandRunner.isRequested
        #else
        let qaSignedOut = false
        #endif
        let signsIn = !uiTestingSignedOut && !qaSignedOut
        if signsIn {
            gameCenter.start(launcher: launcher)
        }
        _gameCenter = State(initialValue: gameCenter)
        // Decision 776: the map packs downloaded apart from the app, taken
        // when whole; nothing runs in an app built without asset packs.
        // Decision 2074: and Taiwan's extra layers, off unless turned on.
        MapPackDownloader.start(isTaiwanPlusEnabled: { [weak launcher] in
            launcher?.preferences.isTaiwanPlusEnabled ?? false
        })
    }

    var body: some Scene {
        // The window's content reads nothing that changes (CRASHSWEEP): a
        // closure here is main-actor code, which SwiftUI may run again on
        // its asynchronous render thread when what it reads changes, and
        // that stops the app (CRASH101's kind). So the haptic it follows is
        // read in ``AppRoot``'s body.
        WindowGroup {
            AppRoot(launcher: launcher, audio: audio, gameCenter: gameCenter, iapStore: iapStore)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // One game loop for the whole app, however many windows are
            // open. It runs only while the app is active; leaving the
            // foreground autosaves, and time spent in the background is not
            // replayed when the app returns. The music plays only then too.
            launcher.setActive(phase == .active)
            audio.setActive(phase == .active)
            // The autosave is written off the main thread (decision 45,
            // later); the app asks iOS for the time to finish it.
            if phase != .active {
                BackgroundSave.finish(launcher)
            }
            // MAP-PACK-UPDATE: a map read from an earlier version of its
            // pack asks for the new one again.
            if phase == .active {
                // Decision 1331: a download under way starts its wait again.
                MapPackDownloader.appBecameActive()
                MapPackDownloader.lookForNewVersions()
                // Decision 1791: quietly refresh stale StoreKit entitlements
                // (TTL 86,400 s; never revokes offline cache).
                Task { await iapStore.coordinator.refreshIfStale() }
            }
        }
    }

    /// Decision 1791: derives the StoreKit paywall configuration for this launch.
    /// In Debug builds the paywall stays off unless `-iap-paywall` is passed (and
    /// QA save isolation is not active), keeping existing UI tests and screenshot
    /// runs unchanged. Release builds follow `IAPStoreConfiguration.current`.
    private static func makeIAPConfiguration() -> IAPStoreConfiguration {
        #if DEBUG
        let base = IAPStoreConfiguration.current
        let paywallEnabled = DebugLaunch.isSet("-iap-paywall") && !QACommandRunner.shouldIsolateSaves()
        return IAPStoreConfiguration(
            allRegionsProductID: base.allRegionsProductID,
            familySharingEnabled: base.familySharingEnabled,
            firstLockedBuild: base.firstLockedBuild,
            entitlementCacheTTLSeconds: base.entitlementCacheTTLSeconds,
            purchaseTimeoutSeconds: base.purchaseTimeoutSeconds,
            isPaywallEnabled: paywallEnabled
        )
        #elseif QA_HARNESS
        let base = IAPStoreConfiguration.current
        return IAPStoreConfiguration(
            allRegionsProductID: base.allRegionsProductID,
            familySharingEnabled: base.familySharingEnabled,
            firstLockedBuild: base.firstLockedBuild,
            entitlementCacheTTLSeconds: base.entitlementCacheTTLSeconds,
            purchaseTimeoutSeconds: base.purchaseTimeoutSeconds,
            isPaywallEnabled: false
        )
        #else
        return IAPStoreConfiguration.current
        #endif
    }

    private static func makeLauncher() -> GameLauncher {
        let launcher = GameLauncher(library: makeSaveLibrary(), language: .app)
        // Decision 590: previews that try a command on copies of the world
        // are worked out after the view update that asks for them, off its
        // deep stack.
        launcher.worksOutPreviewsOnTheNextTurn = true
        // Decision 397: the saves kept in the player's iCloud too, when
        // there is one; asked off the main thread before every round.
        launcher.cloudSaveFolder = { ICloudSaveFolder.current() }
        // About 2.4 MB of JSON: decoded off the main thread, so the
        // start screen shows at once; its real-world maps wait for it.
        launcher.loadRealWorldData { RailwayGameApp.bundledRealWorldData() }
        RailwayGameApp.readMapPacksThatArrive(into: launcher)
        #if DEBUG || QA_HARNESS
        if QACommandRunner.isRequested {
            if QACommandRunner.shouldIsolateSaves() {
                launcher.cloudSaveFolder = nil
            }
            launcher.dismissFirstGameCard()
            launcher.showsFirstLineOffer = false
            GameSession.showsSpeedLagHint = false
        }
        #endif
        #if DEBUG
        // UI tests keep their cleared save folder on the Simulator alone.
        if DebugLaunch.isSet("-ui-testing") {
            launcher.cloudSaveFolder = nil
        }
        // Decision 177: UI tests start from an empty save folder, where the
        // start screen's first-time card would push the buttons they tap
        // below the fold; they start with it closed unless a test asks for
        // it with -show-first-game-card.
        if DebugLaunch.isSet("-ui-testing"), !DebugLaunch.isSet("-show-first-game-card") {
            launcher.dismissFirstGameCard()
        }
        // Decision 508: likewise the station master's offer of the tutorial
        // in a game with no line, which stays until answered, unless a test
        // asks for it with -show-first-line-offer.
        if DebugLaunch.isSet("-ui-testing"), !DebugLaunch.isSet("-show-first-line-offer") {
            launcher.showsFirstLineOffer = false
        }
        // Decision 464: a slow Simulator would open the speed hint's popover
        // by itself in the middle of a test and the next tap would close it;
        // UI tests start with it off unless a test asks with
        // -show-speed-lag-hint. Tapping the dot still opens its popover.
        if DebugLaunch.isSet("-ui-testing") {
            GameSession.showsSpeedLagHint = DebugLaunch.isSet("-show-speed-lag-hint")
        }
        // A new game's seed, so a test that needs what the towns and
        // sights of a blank map put on screen gets the same map each run.
        if DebugLaunch.isSet("-ui-testing"), let seed = DebugLaunch.value(of: "-ui-test-seed").flatMap(UInt32.init) {
            launcher.newGameOptions.seed = seed
        }
        if DebugLaunch.isSet("-ui-testing"), let name = DebugLaunch.value(of: "-ui-test-world") {
            // Read at once (decision 419): the game is set up below,
            // before the first frame.
            launcher.readsSavesAtOnce = true
            launcher.continueGame()
            launcher.readsSavesAtOnce = false
            guard let session = launcher.session else { fatalError("Could not load UI test world") }
            if name == "separate-tracks" || name == "missing-platform" {
                for station in session.world.stations {
                    session.selectStation(station.id)
                    session.addSelectedStationToLineDraft()
                }
            } else if !name.hasPrefix("big-grid"), name != "story", let line = session.world.lines.first {
                session.selectLine(line.id)
            }
        }
        // A Debug build launched with -demo-layout opens the demo map at
        // once (Release builds open it from the start screen).
        if DebugLaunch.isSet("-demo-layout") {
            if let time = DebugLaunch.value(of: "-demo-at") {
                // Run on to that time ("HH:MM") off the main actor, and
                // paused there with -ui-testing-paused: a UI test that
                // needs the morning's trains opens on them instead of
                // waiting for the clock.
                launcher.openDemo(at: time, paused: DebugLaunch.isSet("-ui-testing-paused"))
            } else if DebugLaunch.isSet("-city-requests") {
                // Decision 246: with the city's requests, for their UI test.
                launcher.openDemo(cityRequestSeed: 1)
            } else {
                launcher.openDemo()
            }
        }
        // A data layer left on, as a player's last game can leave it
        // (TutorialUITests: the tutorial starts without it).
        if let layer = DebugLaunch.value(of: "-map-layer") {
            UserDefaults.standard.set(layer, forKey: "mapPopTravelMode")
        }
        // The tutorial at a later step, over what the steps before it
        // build (TutorialUITests: the line step's screen on a phone).
        if let step = DebugLaunch.value(of: "-tutorial-step") {
            launcher.startTutorial(atStep: step)
        }
        // Freeze the demo before its first frame so camera UI tests select
        // known train positions without racing the simulation's first tick.
        // After the tutorial's step: a lesson built from it starts at
        // midnight too, however slow the runner (LessonUITests).
        if DebugLaunch.isSet("-ui-testing-paused") {
            launcher.session?.setSpeed(.paused)
        }
        // Decision 409: the demo's network as if a friend had sent it, for
        // the UI test of the sheet that offers it.
        if DebugLaunch.isSet("-ui-test-shared-network"), let data = try? SaveLibrary.encode(DemoWorld.make(in: launcher.language), at: Date()) {
            launcher.receiveNetwork(data)
        }
        // Decision 165: the website screenshot test opens a scene set up
        // for it, paused at the moment it shows.
        // Decision 704 (later): once a game with trains out is open (the
        // high-speed demo, opened from the start screen), a train on a
        // viaduct or in a tunnel followed, to be driven there.
        if let structure = DebugLaunch.value(of: "-screenshot-follow-on") {
            Task {
                for _ in 0..<2_400 {
                    if let session = launcher.session, session.world.trains.contains(where: { $0.position != nil }) {
                        _ = await session.followOnStructureForScreenshot(structure)
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
        }
        // Decision 712 (continued): the maps open to the player, for the
        // screenshots of the map picker's open and closed rows.
        if let asked = DebugLaunch.value(of: "-screenshot-air-maps") { launcher.setAirMapsForScreenshot(asked) }
        // Decision 712 (continued): Hong Kong's map with a real line
        // bought ("hkmtr:AEL,22.3049,114.1615": the line, and the place
        // whose nearest stop a train is followed at), run on to the
        // morning, for its screenshots by day. In the demo mode, which
        // has the map open and the money to buy the line.
        // Decision 1420: any open map outside Taiwan the same way,
        // `-screenshot-overseas <region>[;<line>,...][;<lat>,<lon>]`
        // (`kansai;jrwest:A,osakametro:M`), read by
        // OverseasScreenshotLaunch; without a place, the first line's
        // train nearest its middle is followed.
        if let asked = OverseasScreenshotLaunch.resolve(overseas: DebugLaunch.value(of: OverseasScreenshotLaunch.argument),
                                                        hongKong: DebugLaunch.value(of: OverseasScreenshotLaunch.hongKongArgument)) {
            Task {
                for _ in 0..<480 where !launcher.overseasGrounds.contains(where: { $0.city == asked.map }) {
                    try? await Task.sleep(for: .milliseconds(500))
                }
                launcher.isDemoMode = true
                guard launcher.startOverseasMap(asked.map), let session = launcher.session, let first = asked.lines.first else { return }
                for line in asked.lines {
                    for _ in 0..<240 {
                        if session.buyForScreenshot(line) { break }
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                }
                await session.runForScreenshot(until: OverseasScreenshotLaunch.morning)
                if let place = asked.place {
                    _ = await session.followAtStopForScreenshot(on: first, near: (place.latitude, place.longitude))
                } else if let train = session.screenshotTrainMidway(on: first) {
                    session.selectTrain(train)
                    session.toggleFollowTrain(train)
                }
            }
        }
        // MOUNTAIN-FOLLOW-FPS (2026-12-05): the Hohi Line bought from a
        // game begun round Kumamoto (Fukuoka's map, its third start), a
        // train 6 km before Aso followed from the cab on the 3D map at 10×,
        // for a Time Profiler run on the Simulator. In the demo mode, which
        // has the map open and the money to buy the line.
        if DebugLaunch.isSet("-profile-follow-aso") {
            Task {
                for _ in 0..<480 where !launcher.overseasGrounds.contains(where: { $0.city == .fukuoka }) {
                    try? await Task.sleep(for: .milliseconds(500))
                }
                launcher.isDemoMode = true
                guard launcher.startOverseasMap(.fukuoka, start: 2), let session = launcher.session else { return }
                for _ in 0..<240 {
                    if session.buyForScreenshot("jrkyushu:HH") { break }
                    try? await Task.sleep(for: .milliseconds(500))
                }
                guard await session.followNearingForScreenshot(on: "jrkyushu:HH", station: "阿蘇", metres: 6_000) else { return }
                UserDefaults.standard.set(Map3DFollow.View.cab.rawValue, forKey: "map3DFollowView")
                FrameTimeBenchRunner.shared.open3D?()
                session.setSpeed(.x10)
            }
        }
        if let name = DebugLaunch.value(of: "-screenshot-scene"), let scene = ScreenshotScene(rawValue: name) {
            let opening = launcher.openScreenshotScene(scene)
            // Decision 522: the zoning drag held down, its far cells grey.
            if scene == .zoning, DebugLaunch.isSet("-screenshot-zone-drag") {
                Task {
                    await opening.value
                    launcher.session?.holdScreenshotZoningDrag()
                }
            }
            // Decision 712: the scene's airports told that Hong Kong is
            // offered ("offered") or that its flights have just opened
            // ("opened"), once the app's real data is read (which tells
            // the game what the device remembers), for their screenshots.
            if let routes = DebugLaunch.value(of: "-screenshot-air-routes") {
                Task {
                    await opening.value
                    for _ in 0..<240 where launcher.isLoadingRealWorldData {
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                    guard let session = launcher.session else { return }
                    session.airRoutes = AirRoutes(cities: [.hongKong], opened: routes == "opened" ? ["taiwan", "hongKong"] : ["taiwan"])
                    if routes == "opened" { session.noteAirRoutesOpened([AirMap(.hongKong)]) }
                }
            }
            // Decision 535 (continued, KLRT): a real line's purchase card
            // opened, once the app's real data is read, for its screenshot.
            if let real = DebugLaunch.value(of: "-screenshot-offer-real") {
                Task {
                    await opening.value
                    guard let session = launcher.session else { return }
                    for _ in 0..<240 {
                        if let line = session.buyableRealLines.first(where: { $0.id == real }) {
                            session.offerRealLine(line)
                            break
                        }
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                }
            }
            // Decision 536: a train of a bought real line picked and
            // followed, for its card and the 3D map.
            if let real = DebugLaunch.value(of: "-screenshot-follow-bought") {
                Task {
                    await opening.value
                    // Decision 564: the real line bought first, once the
                    // app's real data is read, and run on to 07:40; its
                    // train nearest the middle followed.
                    if DebugLaunch.value(of: "-screenshot-buy-real") == real, let session = launcher.session {
                        for _ in 0..<240 {
                            if session.buyForScreenshot(real) { break }
                            try? await Task.sleep(for: .milliseconds(500))
                        }
                        // Decision 1159: `-screenshot-follow-zigzag
                        // <stop>,in` or `<stop>,out`: a train followed
                        // into or out of that zigzag instead.
                        if let asked = DebugLaunch.value(of: "-screenshot-follow-zigzag")?.split(separator: ","), asked.count == 2 {
                            _ = await session.followAtZigzagForScreenshot(on: real, stop: String(asked[0]), leaving: asked[1] == "out")
                            return
                        }
                        await session.runForScreenshot(until: 7 * 3_600 + 40 * 60)
                        if let train = session.screenshotTrainMidway(on: real) {
                            session.selectTrain(train)
                            session.toggleFollowTrain(train)
                        }
                        return
                    }
                    if let session = launcher.session, let line = session.world.acquisition(of: real)?.line,
                       let train = session.world.line(id: line)?.assignedTrains.first(where: { session.world.train(id: $0)?.position != nil }) {
                        session.selectTrain(train)
                        session.toggleFollowTrain(train)
                    }
                }
            }
            // Decision 625: the demo's real lines laid round the scene's
            // station once the app's real data is read, and run on half an
            // hour, for the 3D map over the real stations' exteriors.
            if let view = DebugLaunch.value(of: "-screenshot-lay-demo") {
                Task {
                    await opening.value
                    guard let session = launcher.session else { return }
                    for _ in 0..<240 {
                        if await session.layDemoForScreenshot(view) { break }
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                }
            }
            // Decision 602: the real line bought and left at the scene's
            // hour, its trains in their depots, for the 3D map over them.
            if let real = DebugLaunch.value(of: "-screenshot-buy-real"), DebugLaunch.value(of: "-screenshot-follow-bought") == nil {
                Task {
                    await opening.value
                    guard let session = launcher.session else { return }
                    for _ in 0..<240 {
                        if session.buyForScreenshot(real) { break }
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                }
            }
            // Decision 605 (continued): the real line bought as it was
            // before its expresses came, its panel's line picked, and the
            // map over the station it rebuilds.
            if let real = DebugLaunch.value(of: "-screenshot-buy-real-before") {
                Task {
                    await opening.value
                    guard let session = launcher.session else { return }
                    for _ in 0..<240 {
                        if session.buyAsBeforeForScreenshot(real) { break }
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                    for _ in 0..<30 {
                        session.lookOverForScreenshot(.tymcRebuild, metres: 500)
                        try? await Task.sleep(for: .seconds(1))
                    }
                }
            }
            // Decision 565: the first train on the track picked and
            // followed, standing at its platform.
            if DebugLaunch.isSet("-screenshot-follow-train") {
                Task {
                    await opening.value
                    if let session = launcher.session, let train = session.world.trains.first(where: { $0.position != nil })?.id {
                        session.selectTrain(train)
                        session.toggleFollowTrain(train)
                    }
                }
            }
            // Decision 580: the scene's feeder bus route's newest bus
            // followed, for the 3D map's follow views.
            if DebugLaunch.isSet("-screenshot-follow-bus") {
                Task {
                    await opening.value
                    if let session = launcher.session, let route = session.world.busRoutes.last {
                        session.followBus(onRoute: route.id)
                    }
                }
            }
            // Decision 583 (CABLEFOLLOW): a cabin of the scene's cable car
            // followed, for the 3D map's cabin views: one out over the
            // longest span, so the window looks down on the city.
            if DebugLaunch.isSet("-screenshot-follow-cabin") {
                Task {
                    await opening.value
                    if let session = launcher.session, let cableway = session.world.cableways.first,
                       let cabin = session.world.cabinOverLongestSpan(on: cableway.id) ?? session.world.cabinToFollow(on: cableway.id) {
                        session.followCabin(cabin)
                    }
                }
            }
            // Decision 585 PR-4 (FERRYFOLLOW): a boat of the scene's first
            // ferry followed, for the 3D map's boat views: one out on the
            // crossing, so the water is round it.
            if DebugLaunch.isSet("-screenshot-follow-ferry") {
                Task {
                    await opening.value
                    if let session = launcher.session, let route = session.world.ferryRoutes.first,
                       let boat = session.world.ferryBoatMidCrossing(on: route.id) {
                        session.followFerryBoat(boat)
                    }
                }
            }
            // Decision 539: the first freight train on the track picked and
            // followed, for the 3D map's R200 and container wagons.
            if DebugLaunch.isSet("-screenshot-follow-freight") {
                Task {
                    await opening.value
                    if let session = launcher.session,
                       let train = session.world.trains.first(where: { $0.position != nil && session.world.isFreightTrain($0.id) })?.id {
                        session.selectTrain(train)
                        session.toggleFollowTrain(train)
                    }
                }
            }
            // Decision 568: a new line being picked on the map, five
            // stations of the longest line, its ✓ pill beside the last.
            if DebugLaunch.isSet("-screenshot-line-draft") {
                Task {
                    await opening.value
                    if let session = launcher.session,
                       let stops = session.world.lines.max(by: { $0.stops.count < $1.stops.count })?.stops.prefix(5),
                       let first = stops.first {
                        session.selectStation(first)
                        session.startLineFromSelectedStation()
                        for station in stops.dropFirst() {
                            session.selectStation(station)
                            session.addSelectedStationToLineDraft()
                        }
                    }
                }
            }
            // Decision 566: new-train cards, for their screenshot review.
            if let keys = DebugLaunch.value(of: "-screenshot-new-train") {
                Task {
                    await opening.value
                    launcher.session?.showTrainArrivals(keys.split(separator: ",").map(String.init))
                }
            }
            // Decision 517 續: a station picked, for the 3D map's tag.
            if DebugLaunch.isSet("-screenshot-select-station") {
                Task {
                    await opening.value
                    if let session = launcher.session, let station = session.world.stations.first {
                        session.selectStation(station.id)
                    }
                }
            }
        }
        #endif
        return launcher
    }

    /// The app's real-world data (`Resources/RealWorld/` and
    /// `Resources/RealRailways/`, the timetables only when one is asked
    /// for). Each file that cannot be read is left out, printed once in
    /// debug builds and listed on the data sources screen: without the
    /// population grid new stations get the city's ridership everywhere,
    /// without the places grid they all serve homes, and without the map
    /// files there are no real railways.
    /// Decision 858: when a city's map pack is taken after the real-world
    /// data was read (downloaded while the app is open), the data is read
    /// again, so its map is there without the app being opened again.
    @MainActor
    private static func readMapPacksThatArrive(into launcher: GameLauncher) {
        _ = NotificationCenter.default.addObserver(forName: MapPackDownloads.statusChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in
                // MAP-PACK-99: the start screen's message of a download
                // follows it.
                launcher.refreshMapPackMessage()
                await readMapPacksNotRead(into: launcher)
            }
        }
        _ = NotificationCenter.default.addObserver(forName: MapPackDownloads.progressChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in launcher.refreshMapPackMessage() }
        }
        Task { @MainActor in await readMapPacksNotRead(into: launcher) }
    }

    @MainActor private static var isReadingMapPacks = false
    @MainActor private static var readsMapPacksAgain = false

    /// One at a time: waits for the first read, then reads again when a
    /// pack was taken or forgotten since the last read began.
    @MainActor
    private static func readMapPacksNotRead(into launcher: GameLauncher) async {
        guard !isReadingMapPacks else {
            readsMapPacksAgain = true
            return
        }
        isReadingMapPacks = true
        defer { isReadingMapPacks = false }
        repeat {
            readsMapPacksAgain = false
            await launcher.loadRealWorldData { RailwayGameApp.bundledRealWorldData(waitForDownloads: true) }.value
            if MapPackDownloads.hasUnread {
                // Decision 1229: drop cached 3D scenes before installing
                // reloaded packs so newly arrived/removed prefecture parts
                // rebuild cleanly with updated tiles, footprints, and road levels.
                Map3DSceneCache.shared.clear()
                // Decision 1812 (H9): skip the 5-second `waitForAnswers` stall
                // on reload passes so one finished pack refreshes immediately
                // even while another city is still downloading.
                await launcher.reloadRealWorldData { RailwayGameApp.bundledRealWorldData(waitForDownloads: false) }.value
            }
        } while readsMapPacksAgain
    }

    private nonisolated static func bundledRealWorldData(waitForDownloads: Bool = true) -> RealWorldData {
        // Decision 712: a Debug build launched with -open-overseas reads the
        // cities outside Taiwan whatever ``OverseasMaps/open`` holds, for
        // the screenshots of their maps before they are opened.
        var overseas = OverseasMaps.open
        #if DEBUG
        if DebugLaunch.isSet("-open-overseas") { overseas = OverseasMaps.openForDebug }
        #endif
        // Decision 858 & 1812 (H9): a city whose map pack the app does not
        // carry is read only from its download. On initial launch, wait briefly
        // for already-local packs to answer; on reload passes, skip waiting so
        // ready packs appear without a 5-second stall.
        if waitForDownloads, MapPackDownloader.isAvailable {
            MapPackDownloads.waitForAnswers(overseas.filter { !$0.isCarried }, timeout: 5)
        }
        // What is taken from here on is read by the next read.
        MapPackDownloads.noteRead()
        var data = RealWorldData.load(overseas: overseas) { name, ext in
            guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
                throw RealRailways.ResourceError.missing("\(name).\(ext)")
            }
            // Decision 1690: the grids (`.dat`, the street levels some
            // 80 MB) are mapped, not read: ``HeightGrid`` keeps the bytes
            // as they are, so their pages stay clean and the system may
            // drop them under memory pressure.
            return try Data(contentsOf: url, options: ext == "dat" ? .alwaysMapped : [])
        }
        // Decision 400's sequel: the base map, whose roads real-world
        // maps' land is read in with, mapped rather than read (the file
        // `BaseMapFiles.tiles` names, found here off the main actor).
        // Decision 712: with the base maps of the cities outside Taiwan.
        // Decision 991: and of the parts of their maps downloaded apart.
        let cities = data.overseas.flatMap(\.baseMaps)
        data.baseMap = Bundle.main.url(forResource: "taiwan", withExtension: "pmtiles", subdirectory: "BaseMap").flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) }.flatMap { try? BaseMapTiles(data: $0, cities: cities) }
        #if DEBUG
        for issue in data.issues {
            print("RealWorldData: could not read \(issue)")
        }
        #endif
        return data
    }

    private static func makeSaveLibrary() -> SaveLibrary {
        #if DEBUG
        // UI tests use only this temporary folder. Clear it on every launch,
        // including relaunches on a Simulator that already has player saves.
        if DebugLaunch.isSet("-ui-testing") {
            let manager = FileManager.default
            let directory = manager.temporaryDirectory.appendingPathComponent("UITestingSaves", isDirectory: true)
            do {
                if manager.fileExists(atPath: directory.path) {
                    try manager.removeItem(at: directory)
                }
                try manager.createDirectory(at: directory, withIntermediateDirectories: true)
                if let name = DebugLaunch.value(of: "-ui-test-world") {
                    let world = try FeatureUITestWorld.make(name)
                    _ = try SaveLibrary(directory: directory).save(world, as: .autosave, at: Date())
                }
                // Lesson UI tests can open later lessons without playing
                // all the earlier ones. Only this cleared testing library,
                // under -ui-testing in Debug, ever receives these stars.
                if let value = DebugLaunch.value(of: "-lesson-stars") {
                    let counts = value.split(separator: ",", omittingEmptySubsequences: false)
                    guard counts.count <= Lesson.all.count else {
                        fatalError("-lesson-stars has more entries than lessons")
                    }
                    var preferences = LauncherPreferences()
                    var stars: [String: Int] = [:]
                    for (index, text) in counts.enumerated() {
                        guard let count = Int(text), (0...3).contains(count) else {
                            fatalError("-lesson-stars expects comma-separated counts from 0 to 3")
                        }
                        stars[Lesson.all[index].id] = count
                    }
                    preferences.lessonStars = stars
                    // Not a first launch: the news would cover the lessons.
                    preferences.whatsNewSeen = WhatsNew.edition
                    try JSONEncoder().encode(preferences).write(
                        to: directory.appendingPathComponent(GameLauncher.preferencesFileName), options: .atomic
                    )
                }
                // Decision 415: an app updated from one before the "What's
                // New" card, which shows the card once.
                if DebugLaunch.isSet("-ui-test-updated") {
                    var preferences = LauncherPreferences()
                    preferences.hasLaunched = true
                    try JSONEncoder().encode(preferences).write(
                        to: directory.appendingPathComponent(GameLauncher.preferencesFileName), options: .atomic
                    )
                }
                // A save that cannot be read, which the list must still let
                // the player delete.
                if DebugLaunch.isSet("-broken-save") {
                    try Data("not a save".utf8).write(to: directory.appendingPathComponent("save-broken.json"))
                }
                // Decision 502: three games of the player's, one saved three
                // times (two earlier versions), and the last game's
                // autosave, for the saves list's screenshots.
                if DebugLaunch.isSet("-sample-saves") {
                    let library = SaveLibrary(directory: directory)
                    let now = Date()
                    var world = DemoWorld.make(in: .traditionalChinese)
                    let row = try library.save(world, as: .manual, at: now.addingTimeInterval(-7_200), named: "台北環線")
                    for minutes in [90.0, 20] {
                        try world.advance(ticks: 3_600)
                        try library.save(world, as: .manual, at: now.addingTimeInterval(-minutes * 60), row: row.id)
                    }
                    try library.save(GameWorld.newGame(), as: .manual, at: now.addingTimeInterval(-86_400), named: "空白地圖練習")
                    try library.save(DemoWorld.make(in: .traditionalChinese), as: .manual, at: now.addingTimeInterval(-3 * 86_400))
                    try library.save(world, as: .autosave, at: now.addingTimeInterval(-300), row: row.id)
                }
                // Decision 2261: a passport with stations at every stage a
                // player can reach, for the district pages' screenshots:
                // three only served, four ridden to as well (民權西路
                // waits for its stamp desk; 奮起湖 is its line's one
                // page, so the line has its badge).
                if DebugLaunch.isSet("-sample-passport") {
                    let earned = Date(timeIntervalSince1970: 1_798_300_800)
                    var stamps = StationStampRecords(file: directory.appendingPathComponent(StationStampRecords.fileName))
                    _ = stamps.collect([
                        .init(key: "基隆", chinese: "基隆", english: "Keelung", system: "tra_sched"),
                        .init(key: "台北", chinese: "台北", english: "Taipei", system: "tra_sched"),
                        .init(key: "板橋", chinese: "板橋", english: "Banqiao", system: "tra_sched"),
                        .init(key: "瑞芳", chinese: "瑞芳", english: "Ruifang", system: "tra_sched"),
                        .init(key: "淡水", chinese: "淡水", english: "Tamsui", system: "mrt"),
                        .init(key: "民權西路", chinese: "民權西路", english: "Minquan W. Rd.", system: "mrt"),
                        .init(key: "奮起湖", chinese: "奮起湖", english: "Fenqihu", system: "afr_sched"),
                    ], at: earned)
                    let store = StationPassportJournalStore(beside: stamps)
                    let ride = RideLegQualification(isWindowOrCabView: true, boardedAtPreviousStop: true, isContinuous: true,
                                                    doorsOpenedOnArrival: true, distanceM: 5_000, elapsedSec: 300)
                    let ridden = ["tw:station:keelung", "tw:station:taipei", "tw:station:minquan-west-road", "tw:station:fenqihu"]
                    let journal = ridden.reduce(store.load().payload) {
                        DistrictStationPassportJournalEngine.recordRide($0, entryID: $1, leg: ride, atEpochSec: Int64(earned.timeIntervalSince1970))
                    }
                    guard store.save(journal).status == .written else { fatalError("Could not write the sample passport") }
                    // Decision 2322: and two postcards; with the stations
                    // above, the first city's stamp.
                    let postcards = RailPassportProgress(postcards: ["taipei-101", "tw-guandu-bridge"])
                    guard RailPassportStore(beside: stamps).save(postcards).status == .written else {
                        fatalError("Could not write the sample railway passport")
                    }
                }
                // Decision 497 (P2-6): a folder no save can be written
                // to, as on a full phone, for the screenshot of Back to
                // Start's question to leave without saving.
                if DebugLaunch.isSet("-unwritable-saves") {
                    let blocked = directory.appendingPathComponent("unwritable")
                    try Data("x".utf8).write(to: blocked)
                    return SaveLibrary(directory: blocked)
                }
                return SaveLibrary(directory: directory)
            } catch {
                // Never fall back to the player's library if isolation fails.
                fatalError("Could not prepare UI test saves: \(error)")
            }
        }
        #endif
        #if DEBUG || QA_HARNESS
        if QACommandRunner.isRequested, QACommandRunner.shouldIsolateSaves() {
            return QACommandRunner.makeIsolatedSaveLibrary()
        }
        #endif
        return (try? SaveLibrary.standard())
            ?? SaveLibrary(directory: FileManager.default.temporaryDirectory.appendingPathComponent("Saves", isDirectory: true))
    }
}

#if DEBUG
/// The launch arguments that exist only in Debug builds. Their names (11 and
/// 12 bytes) cannot be searched for in a Release binary: Swift keeps a string
/// of 15 bytes or fewer in the code, not as bytes in the binary. So
/// ``marker``, which is longer and exists only here, is what
/// `release-archive.yml` looks for in the Release binary (it must not be
/// found) and `ios-build.yml` in the Debug app (it must be). Keep the text in
/// the two workflows the same.
private enum DebugLaunch {
    static let marker = "RailwayGame Debug-only launch argument"

    static func isSet(_ argument: String) -> Bool {
        guard ProcessInfo.processInfo.arguments.contains(argument) else { return false }
        print("\(marker): \(argument)")
        return true
    }

    /// The argument after `argument`, or `nil` without both.
    static func value(of argument: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: argument), arguments.indices.contains(index + 1) else { return nil }
        print("\(marker): \(argument) \(arguments[index + 1])")
        return arguments[index + 1]
    }
}
#endif

/// K4 (#366): a tap a UI test saw pressed whose action never ran. Under
/// `-ui-testing`, in a Debug build, the app writes each touch its window
/// receives (where, on which view of which window) and the actions of the
/// buttons those failures named, to the unified log: the app's subsystem,
/// category `ui-test`. `ios-build.yml` saves that log when a UI test fails,
/// so the next failure says whether the touch arrived, where it landed and
/// whether the action ran. A Release build writes nothing.
enum UITestTrace {
    #if DEBUG
    static let isOn = ProcessInfo.processInfo.arguments.contains("-ui-testing")
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "RailwayGame", category: "ui-test")
    #endif

    /// Writes that button `name`'s action ran.
    static func action(_ name: String) {
        #if DEBUG
        guard isOn else { return }
        log.notice("action \(name, privacy: .public)")
        #endif
    }

    #if DEBUG
    /// Writes one line of ``StallSampler``'s report.
    static func stall(_ text: String) {
        guard isOn else { return }
        log.notice("stall \(text, privacy: .public)")
    }

    /// Writes a touch's phase, its point in the window, the view it was
    /// delivered to (with the nearest accessibility identifier above it)
    /// and its window.
    @MainActor
    static func touch(_ touch: UITouch, _ phase: String) {
        let point = touch.location(in: nil)
        var identified = touch.view
        while let view = identified, (view.accessibilityIdentifier ?? "").isEmpty { identified = view.superview }
        let view = touch.view.map { String(describing: type(of: $0)) } ?? "none"
        let window = touch.window.map { "\(type(of: $0)) level \($0.windowLevel.rawValue)\($0.isKeyWindow ? " key" : "")" } ?? "none"
        log.notice(
            "touch \(phase, privacy: .public) at (\(Int(point.x)), \(Int(point.y))) view \(view, privacy: .public) id \(identified?.accessibilityIdentifier ?? "-", privacy: .public) window \(window, privacy: .public)"
        )
    }
    #endif
}

#if DEBUG
/// Watches every touch of its window for ``UITestTrace`` without taking
/// part: it never recognizes, and never delays or cancels a touch.
private final class TouchTraceRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    static func make() -> TouchTraceRecognizer {
        let recognizer = TouchTraceRecognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = recognizer
        return recognizer
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { UITestTrace.touch(touch, "began") }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { UITestTrace.touch(touch, "ended") }
        failOnceAllTouchesEnd(event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { UITestTrace.touch(touch, "cancelled") }
        failOnceAllTouchesEnd(event)
    }

    private func failOnceAllTouchesEnd(_ event: UIEvent) {
        if event.allTouches?.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) ?? true {
            state = .failed
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

/// #791's review: under `-ui-testing`, how busy the main thread is, for
/// the UI test trace. Every 2 s it writes how many frames it drew and the
/// longest time between two of them: a display link fires only when the
/// main thread is free, so a long gap is the main thread busy (drawing,
/// or answering a UI test's query) for that long.
@MainActor
final class FrameMeter: NSObject {
    static let shared = FrameMeter()
    private var link: CADisplayLink?
    private var frames = 0
    private var longest: CFTimeInterval = 0
    private var last: CFTimeInterval = 0
    private var windowStart: CFTimeInterval = 0

    func start() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func frame(_ link: CADisplayLink) {
        let now = link.timestamp
        if last > 0 { longest = max(longest, now - last) } else { windowStart = now }
        last = now
        frames += 1
        StallSampler.shared.beat(at: now)
        guard now - windowStart >= 2 else { return }
        UITestTrace.action("frames \(frames) in \(Int((now - windowStart) * 1_000)) ms, longest gap \(Int(longest * 1_000)) ms")
        frames = 0
        longest = 0
        windowStart = now
    }
}

/// START-CRASH: under `-ui-testing`, where the app was when a signal ended
/// it. #2298's iOS run (43819747972) lost the app to SIGTRAP during
/// `TutorialUITests`, and neither the result bundle nor the Mac had a crash
/// report to say where. Before the signal's usual end (and its usual crash
/// report, when one is written), the handler writes the signal's number,
/// the address it happened at and the thread's return addresses, each with
/// its image and symbol, to `tmp/ui-test-trap-<pid>.txt` in the app's
/// container; `ios-build.yml` keeps the file when a UI test fails. It
/// handles each signal once and returns, so the signal comes again and ends
/// the app as it would have. Debug only; nothing else runs it.
enum TrapTrace {
    /// The file's path as C text and the frames' room, made at launch: the
    /// handler allocates nothing.
    nonisolated(unsafe) private static var path: UnsafeMutablePointer<CChar>?
    nonisolated(unsafe) private static var frames: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    private static let room: Int32 = 128

    static func install() {
        guard path == nil else { return }
        path = strdup(NSTemporaryDirectory() + "ui-test-trap-\(getpid()).txt")
        frames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: Int(room) + 1)
        // Loads what backtrace needs now, not inside the handler.
        _ = backtrace(frames, 1)
        for number in [SIGTRAP, SIGILL, SIGABRT, SIGSEGV, SIGBUS, SIGFPE] {
            var action = sigaction()
            action.__sigaction_u.__sa_sigaction = { number, _, context in
                TrapTrace.record(number, context)
            }
            // Once: the signal's usual end is back before the handler runs.
            action.sa_flags = SA_SIGINFO | SA_RESETHAND
            sigemptyset(&action.sa_mask)
            sigaction(number, &action, nil)
        }
    }

    private static func record(_ number: Int32, _ context: UnsafeMutableRawPointer?) {
        guard let path, let frames else { return }
        let file = open(path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        guard file >= 0 else { return }
        var line: (UInt8, UInt8, UInt8) = (48 + UInt8(truncatingIfNeeded: number / 10), 48 + UInt8(truncatingIfNeeded: number % 10), 10)
        withUnsafeBytes(of: &line) { _ = write(file, $0.baseAddress, 3) }
        var first: Int32 = 0
        #if arch(arm64)
        // Where it happened: the handler's own stack starts at its caller.
        if let machine = context?.assumingMemoryBound(to: ucontext_t.self).pointee.uc_mcontext {
            frames[0] = UnsafeMutableRawPointer(bitPattern: UInt(machine.pointee.__ss.__pc))
            first = 1
        }
        #endif
        let count = backtrace(frames + Int(first), room)
        backtrace_symbols_fd(frames, first + count, file)
        fsync(file)
        close(file)
    }
}

/// MENUSTALL: with `-ui-test-stall-stacks` under `-ui-testing`, what the
/// main thread is doing while ``FrameMeter`` sees it draw nothing. A
/// thread of its own looks five times a second; once the main thread has
/// drawn no frame for over a second, each look stops it for an instant,
/// copies its return addresses (frame pointers, always kept on arm64) and
/// lets it go. When frames come again, the trace gets the stall's length,
/// the functions the looks most often found running, and the call stack
/// most of the looks shared, each frame with how many looks it was in.
/// START-CRASH: a stall that has lasted some four seconds is written once
/// while it lasts ("so far"), from its newest looks: #2298's run stalled
/// 13 s on the start screen and the app was gone before the report of its
/// 240 looks was done (a look takes some 30 ms to name), so nothing said
/// what it was doing.
/// Debug and the Simulator's arm64 only; nothing else runs it.
final class StallSampler: @unchecked Sendable {
    static let shared = StallSampler()
    private let lock = NSLock()
    private var lastBeat: CFTimeInterval = 0
    private var started = false
    /// Symbol names by address; used by the sampler's thread alone.
    private var names: [UInt: String] = [:]

    /// The main thread drew a frame at `time` (``CACurrentMediaTime()``).
    func beat(at time: CFTimeInterval) {
        lock.withLock { lastBeat = time }
    }

    @MainActor
    func start() {
        #if arch(arm64)
        guard !started else { return }
        started = true
        let main = pthread_self()
        let target = Target(
            thread: pthread_mach_thread_np(main),
            stackTop: UInt(bitPattern: pthread_get_stackaddr_np(main)),
            stackSize: UInt(pthread_get_stacksize_np(main))
        )
        beat(at: CACurrentMediaTime())
        let thread = Thread { [self] in run(target) }
        thread.name = "StallSampler"
        thread.qualityOfService = .userInteractive
        thread.start()
        #endif
    }

    #if arch(arm64)
    private struct Target: Sendable {
        let thread: thread_act_t
        let stackTop: UInt
        let stackSize: UInt
    }

    private func run(_ target: Target) {
        // Allocated once: nothing may allocate while the main thread is
        // stopped (it can hold the allocator's lock).
        let state = UnsafeMutablePointer<UInt64>.allocate(capacity: 34)
        let frames = UnsafeMutablePointer<UInt>.allocate(capacity: 128)
        var samples: [[UInt]] = []
        var stallStart: CFTimeInterval = 0
        var toldSoFar = false
        while true {
            // Twenty looks a second once it stalls, so a stall of one or
            // two seconds still gets a few dozen (IPAD-LAUNCH-STALL).
            Thread.sleep(forTimeInterval: stallStart > 0 ? 0.05 : 0.2)
            let now = CACurrentMediaTime()
            let last = lock.withLock { lastBeat }
            if now - last > 1 {
                if stallStart == 0 { stallStart = last }
                if samples.count < 300 {
                    let count = Self.sample(target, state: state, frames: frames)
                    if count > 0 { samples.append(Array(UnsafeBufferPointer(start: frames, count: count))) }
                }
                if !toldSoFar, samples.count >= 60 {
                    toldSoFar = true
                    UITestTrace.stall("so far, and still stalled:")
                    report(Array(samples.suffix(20)), milliseconds: Int((now - stallStart) * 1_000))
                }
            } else if stallStart > 0 {
                report(samples, milliseconds: Int((last - stallStart) * 1_000))
                samples = []
                stallStart = 0
                toldSoFar = false
            }
        }
    }

    /// Stops the main thread, copies its program counter, link register
    /// and the return addresses of its frame records into `frames`, and
    /// lets it go; returns how many it copied.
    private static func sample(_ target: Target, state: UnsafeMutablePointer<UInt64>, frames: UnsafeMutablePointer<UInt>) -> Int {
        let mask: UInt = 0x0000_FFFF_FFFF_FFFF
        let bottom = target.stackTop - target.stackSize
        let top = target.stackTop
        guard thread_suspend(target.thread) == KERN_SUCCESS else { return 0 }
        // ARM_THREAD_STATE64 (6): x0–x28, fp, lr, sp, pc, cpsr and a pad,
        // 68 words of 32 bits.
        var stateCount = mach_msg_type_number_t(68)
        let got = state.withMemoryRebound(to: natural_t.self, capacity: 68) {
            thread_get_state(target.thread, thread_state_flavor_t(6), $0, &stateCount)
        }
        var count = 0
        if got == KERN_SUCCESS {
            frames[0] = UInt(state[32]) & mask
            frames[1] = UInt(state[30]) & mask
            count = 2
            var fp = UInt(state[29])
            // What a look reads is whatever the stopped thread held: no
            // arithmetic on it may trap (START-CRASH).
            while count < 128, fp >= bottom, fp <= top - 16, fp & 7 == 0 {
                let record = UnsafePointer<UInt>(bitPattern: fp)!
                let next = record[0]
                let returnAddress = record[1] & mask
                guard returnAddress != 0 else { break }
                frames[count] = returnAddress
                count += 1
                guard next > fp else { break }
                fp = next
            }
        }
        thread_resume(target.thread)
        return count
    }

    /// The function at `address`: its image and symbol.
    private func name(_ address: UInt) -> String {
        if let known = names[address] { return known }
        var info = Dl_info()
        var text = "0x" + String(address, radix: 16)
        if dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 {
            let image = info.dli_fname.map { String(cString: $0) }.flatMap { $0.split(separator: "/").last.map(String.init) } ?? "?"
            if let symbol = info.dli_sname {
                text = "\(image) \(String(cString: symbol))"
            } else {
                text = "\(image) +0x\(String(address - UInt(bitPattern: info.dli_fbase), radix: 16))"
            }
        }
        names[address] = text
        return text
    }

    private func report(_ samples: [[UInt]], milliseconds: Int) {
        guard !samples.isEmpty else { return }
        let total = samples.count
        // A return address is just after its call: look up the byte
        // before it, so a call at a function's end names that function.
        let named = samples.map { stack in stack.enumerated().map { index, address in name(index == 0 || address == 0 ? address : address - 1) } }
        var inclusive: [String: Int] = [:]
        var leaves: [String: Int] = [:]
        for stack in named {
            for function in Set(stack) { inclusive[function, default: 0] += 1 }
            if let leaf = stack.first { leaves[leaf, default: 0] += 1 }
        }
        UITestTrace.stall("\(milliseconds) ms, \(total) looks")
        for (leaf, count) in leaves.sorted(by: { $0.value > $1.value }).prefix(milliseconds >= 2_000 ? 8 : 3) {
            UITestTrace.stall("running \(count)/\(total) \(leaf)")
        }
        // The app's own functions the looks found, however deep: what of
        // the game's code the stall is in (IPAD-LAUNCH-STALL).
        let own = inclusive.filter { $0.key.hasPrefix("RailwayGame") && $0.value * 10 >= total }
        for (function, count) in own.sorted(by: { $0.value > $1.value }).prefix(25) {
            UITestTrace.stall("app \(count)/\(total) \(function)")
        }
        guard milliseconds >= 2_000 else { return }
        // A look at the commonest place it was running, not the longest
        // stack (that had named a 1-in-8 look).
        let commonest = leaves.max { $0.value < $1.value }?.key
        let typical = named.first { $0.first == commonest } ?? []
        for (index, function) in typical.prefix(90).enumerated() {
            UITestTrace.stall("#\(index) \(inclusive[function, default: 0])/\(total) \(function)")
        }
        let shown = Set(typical)
        let others = inclusive.filter { !shown.contains($0.key) && $0.value * 4 >= total }
        for (function, count) in others.sorted(by: { $0.value > $1.value }).prefix(30) {
            UITestTrace.stall("also \(count)/\(total) \(function)")
        }
    }
    #endif
}

/// Puts a ``TouchTraceRecognizer`` on the window it is shown in, once.
private struct TouchTraceInstaller: UIViewRepresentable {
    final class Anchor: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, !(window.gestureRecognizers ?? []).contains(where: { $0 is TouchTraceRecognizer }) else { return }
            window.addGestureRecognizer(TouchTraceRecognizer.make())
            FrameMeter.shared.start()
            if DebugLaunch.isSet("-ui-test-stall-stacks") {
                StallSampler.shared.start()
            }
        }
    }

    func makeUIView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.isUserInteractionEnabled = false
        return anchor
    }

    func updateUIView(_ uiView: Anchor, context: Context) {}
}
#endif

/// Keeps the app running in the background until the launcher's saves are
/// written: an autosave queued on leaving the foreground is not cut off
/// half way by iOS suspending the app. The file is replaced whole or not
/// at all either way; this keeps the latest game.
@MainActor
private final class BackgroundSave {
    private var task = UIBackgroundTaskIdentifier.invalid

    static func finish(_ launcher: GameLauncher) {
        let save = BackgroundSave()
        save.task = UIApplication.shared.beginBackgroundTask(withName: "Save the game") {
            // Out of time: iOS ends the app if the task is not ended.
            MainActor.assumeIsolated { save.end() }
        }
        Task {
            await launcher.savesWritten()
            save.end()
        }
    }

    private func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}

/// The window's content: the root view with the app's audio and Game
/// Center, and the taps the sounds' cues ask for (decision 184).
private struct AppRoot: View {
    let launcher: GameLauncher
    let audio: GameAudio
    let gameCenter: GameCenterLink
    let iapStore: IAPStoreModel

    /// The window's width and height classes, which the layout follows
    /// (decisions 656 and 1194): read here, at the window's root, since a
    /// sheet's own size class is its card's, not the window's.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// Decision 2452: told to every view that draws a line's colour
    /// (``LinePalette/current``).
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        RootView(launcher: launcher)
            .onChange(of: differentiateWithoutColor, initial: true) { _, isOn in
                LineColourVision.shared.differentiatesWithoutColor = isOn
            }
            .environment(
                \.windowLayout,
                WindowLayout(
                    compactWidth: horizontalSizeClass == .compact,
                    compactHeight: verticalSizeClass == .compact
                )
            )
            .environment(audio)
            .environment(gameCenter)
            .environment(iapStore)
            // Decision 1261: the look chosen in the settings, at once.
            .alongAppearanceFromSettings()
            // Sendable: SwiftUI keeps it and calls it when a tap comes.
            .sensoryFeedback(trigger: audio.haptic) { @Sendable _, pulse in pulse?.feedback }
    }
}

/// The game being played, or the start screen when there is none.
private struct RootView: View {
    let launcher: GameLauncher
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Decision 351: the demo mode's switch in the settings, read only in
    /// a test build.
    @AppStorage(DemoMode.switchKey) private var demoModeOn = false

    var body: some View {
        Group {
            if let session = launcher.session {
                ContentView(session: session, launcher: launcher)
            } else {
                StartView(launcher: launcher)
                    // Decision 269, later: the last game's 3D scene is not
                    // kept on the start screen. Decision 1759: nor its
                    // models' buffers; the next map makes what it draws.
                    .onAppear {
                        Map3DSceneCache.shared.clear()
                        Map3DTrainModels.shared.uploaded?.buffers.releaseAllBuffers()
                    }
            }
        }
        // Decision 419: no taps while a save is read, before its loading
        // screen comes up.
        .allowsHitTesting(!launcher.isLoadingSave)
        // Decision 307: the loading screen of a real-world map, over the
        // start screen while the map is built, fading away over the game;
        // since decision 419 also of a save slow to read.
        .overlay {
            if let loading = launcher.realWorldLoading {
                RealWorldLoadingView(loading: loading, language: launcher.language) { launcher.cancelLoading() }
                    .transition(.opacity)
            }
        }
        .animation(
            (launcher.realWorldLoading == nil ? MotionRule.loadingOut : .loadingIn).running(reduceMotion: reduceMotion)?.animation,
            value: launcher.realWorldLoading == nil
        )
        // Decision 409: a save a friend sent, tapped in another app.
        .modifier(ReceivesSharedNetworks(launcher: launcher))
        .onChange(of: demoModeOn, initial: true) { _, on in
            launcher.isDemoMode = DemoMode.isOn(testBuild: TestBuild.isTest, switchOn: on)
        }
        #if DEBUG
        .background {
            if UITestTrace.isOn {
                TouchTraceInstaller()
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topLeading) { Map3DModelsWarmUpMarker() }
        #endif
        #if DEBUG || QA_HARNESS
        .onAppear {
            QACommandRunner.shared.startIfRequested(launcher: launcher)
        }
        #endif
    }
}

extension DisplayLanguage {
    /// The language of the localization iOS chose for the app at launch:
    /// the one its String Catalog shows, so the text GamePresentation
    /// writes matches the rest of the screen.
    static var app: DisplayLanguage {
        DisplayLanguage(localization: Bundle.main.preferredLocalizations.first ?? "en")
    }
}

extension DeviceFamily {
    /// The device the game runs on, for text that names it (decision 643).
    /// A Mac running the iPad app is a Mac (decision 656). Main-actor, as
    /// `UIDevice` is; every caller is a view.
    @MainActor static var current: DeviceFamily {
        if ProcessInfo.processInfo.isiOSAppOnMac { return .mac }
        return UIDevice.current.userInterfaceIdiom == .phone ? .iPhone : .iPad
    }
}

extension EnvironmentValues {
    /// How much room the game's window has (``WindowLayout``, decision
    /// 656), set at the window's root and handed down into its sheets.
    @Entry var windowLayout = WindowLayout.narrow
}

extension LanguageChoice {
    /// The start screen's language choice, from the app's own
    /// `AppleLanguages` (decision 257). Read from the app's domain alone:
    /// the device's languages and a launch argument's are not the player's
    /// choice in the game.
    static var saved: LanguageChoice {
        let domain = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        return LanguageChoice(appleLanguages: domain?["AppleLanguages"] as? [String])
    }

    /// Keeps the choice in the app's `AppleLanguages`, which iOS reads at
    /// the next launch (``DisplayLanguage/app`` then follows it).
    func save() {
        if let appleLanguages {
            UserDefaults.standard.set(appleLanguages, forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
    }
}
