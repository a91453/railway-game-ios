import GameCore
import GamePresentation
import SwiftUI

/// The game screen (ARCHITECTURE decision 106): the map fills it, and
/// the controls float over its edges, so it is never pushed aside. The
/// status pill (cash, time, speed, menu) at the top leading corner, the
/// dock (Build, the lines and the company's figures, Undo) at the bottom
/// leading corner, the tools down the leading edge while building
/// (decision 114), and the details card (the selection and the
/// tool's options) at the trailing side, only while there is something to
/// show; the lines, a station and the company's figures slide in at that
/// side too, rather than as sheets over the map. The same on every device:
/// a phone is held on its side (decision 106), an iPad either way.
/// Decision 892: on a phone the tools are a column down the trailing edge
/// instead (decision 226 had it at the leading edge), the card and the
/// panels beside it; Undo, Redo and Done keep the bottom leading corner.
struct ContentView: View {
    let session: GameSession
    /// Saves the game and goes back to the start screen (Stage C4).
    let launcher: GameLauncher
    @Environment(GameAudio.self) private var audio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Decision 175: the secretary room's settings, kept on the device.
    @AppStorage(SecretarySettings.pauseKey) private var pausesForImportantEvents = true
    /// Decision 365: Off plays on the flat map only.
    @AppStorage(Map3DQuality.key) private var map3DQuality: Map3DQuality = .forThisDevice
    /// Decision 1231: real-world maps start directly in 3D by default (tutorials
    /// and blank maps stay in 2D).
    @AppStorage(Map3DPlayableSettings.startIn3DKey) private var startIn3D = Map3DPlayableSettings.defaultStartIn3D
    @AppStorage(SecretarySettings.nightSkipKey) private var skipsQuietNights = false
    /// Decision 1206: automatic high-speed (60×+) slowdown guardrail on device.
    @AppStorage(SecretarySettings.highSpeedGuardrailKey) private var highSpeedGuardrailEnabled = true
    @AppStorage(SecretarySettings.highSpeedGuardrailTrainStuckKey) private var highSpeedGuardrailTrainStuck = true
    @AppStorage(SecretarySettings.highSpeedGuardrailStationFullKey) private var highSpeedGuardrailStationFull = true
    @AppStorage(SecretarySettings.highSpeedGuardrailCashCrisisKey) private var highSpeedGuardrailCashCrisis = true
    /// Decision 631: the layer strip put away by the player.
    @AppStorage("mapLayerStripCollapsed") private var layerStripCollapsed = false
    @AppStorage(SecretarySettings.monthlyKey) private var monthlyReportMode = MonthlyReportMode.openAndPause.rawValue
    /// Decision 1079 (LOCAL-CURRENCY): automatic local currency per map or
    /// always New Taiwan dollars, kept on the device.
    @AppStorage(CurrencyDisplayMode.key) private var currencyDisplayMode: CurrencyDisplayMode = .automatic
    /// Lives above the layout: rebuilding it must not discard the camera.
    @State private var mapCamera: PlanCamera?
    /// The open panel and the map's layer settings, above the layout for
    /// the same reason: turning the device rebuilds every view under it.
    @State private var screen = GameScreenState()
    /// How far down the status pill reaches, with its margin.
    @State private var pillDepth: CGFloat = 0
    /// The height of the row under the status pill (the layer strip, the
    /// follow bar), without its margin.
    @State private var stripHeight: CGFloat = 0
    /// The night skip's full width (decision 469), measured even while it
    /// shows only its icon.
    @State private var nightSkipWidth: CGFloat = 0
    /// How far Undo and Redo reach from the leading edge beside the tools
    /// column, with the column (decision 226).
    @State private var editsWidth: CGFloat = 0
    /// The dock's size, with its margin.
    @State private var dockSize = CGSize.zero
    /// How far down the details card reaches, with its margins.
    @State private var cardDepth = CGFloat.infinity
    /// The player's choice for the details card: open or folded, `nil` to
    /// follow what there is to show (``ControlDetails``).
    @State private var detailsChoice: Bool?
    /// Decision 1194: whether a degraded bottom drawer is expanded tall.
    @State private var drawerExpanded = false
    /// Decision 1833 (UI-A): tracks whether any 2D-owned modal sheet or cover
    /// is currently presented (including while dismissing) so `GameSessionSheets`
    /// never collides with a closing 2D modal.
    @State private var isPresentedPanelSheetOpen = false
    @State private var isCoveringPanelOpen = false
    @State private var isTrainGarageOpen = false
    @State private var isCityPreviewOpen = false

    /// Compact height: a phone, held on its side.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Decision 421 (V2): what the fixed test of the screen's pace asks of
    /// the game screen: the 2D map's camera, and the 3D map opened over it
    /// and closed.
    private func hookFrameTimeBench() {
        let runner = FrameTimeBenchRunner.shared
        let camera = $mapCamera
        let screen = screen
        var cut = Transaction()
        cut.disablesAnimations = true
        runner.camera2D = { camera.wrappedValue }
        runner.move2D = { camera.wrappedValue = $0 }
        runner.open3D = {
            screen.map3DHandoff = nil
            screen.map3DOpenedAt = camera.wrappedValue.map {
                Map3DHandoff.Plan(x: $0.centerX, y: $0.centerY, referenceSize: $0.referenceSize)
            }
            withTransaction(cut) { screen.showsMap3D = true }
        }
        runner.close3D = { withTransaction(cut) { screen.showsMap3D = false } }
        #if DEBUG || QA_HARNESS
        let qa = QACommandRunner.shared
        let session = session
        qa.camera2D = { camera.wrappedValue }
        qa.move2D = { camera.wrappedValue = $0 }
        qa.open3D = {
            screen.map3DHandoff = nil
            screen.map3DOpenedAt = camera.wrappedValue.map {
                Map3DHandoff.Plan(x: $0.centerX, y: $0.centerY, referenceSize: $0.referenceSize)
            }
            withTransaction(cut) { screen.showsMap3D = true }
        }
        qa.close3D = { withTransaction(cut) { screen.showsMap3D = false } }
        qa.isShowing3D = { screen.showsMap3D }
        qa.activePanelName = { screen.panel?.rawValue }
        qa.openPanel = { name in
            let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                .replacingOccurrences(of: "-", with: "")
                .replacingOccurrences(of: "_", with: "")
            let target: GameScreenState.Panel? = switch normalized {
            case "lines", "line": .lines
            case "economy", "finance": .economy
            case "station", "stations": .station
            case "timetable": .timetable
            case "fleet", "trains": .fleet
            case "maplayers", "layers": .mapLayers
            case "datasources": .dataSources
            case "settings", "diagnostics": .settings
            case "yearend": .yearEnd
            case "goals": .goals
            case "news": .news
            case "monthend": .monthEnd
            case "tourism", "sights": .tourism
            case "museum": .museum
            case "help": .help
            case "postcard": .postcard
            case "achievements": .achievements
            case "networkflow", "flow": .networkFlow
            default: GameScreenState.Panel(rawValue: name)
            }
            guard let target else { return false }
            screen.panel = target
            return true
        }
        qa.closePanel = {
            if session.linePageCoversScreen { session.closeLineDetails() }
            screen.panel = nil
            screen.showsTrainGarage = false
            screen.cityPreview = nil
        }
        #endif
    }

    /// Decision 313: the 3D map's Build, onto the 2D map at `plan` with
    /// the tools out; decision 517: back to `view` as building ends.
    private func build(from plan: Map3DHandoff.Plan, leaving view: Map3DBuildReturn.Viewpoint) {
        screen.map3DBuildReturn.leftForBuilding(from: view, in: ObjectIdentifier(session))
        back(to: plan)
        // Preserve a build tool already chosen by an in-3D sheet (e.g. Move Stops -> .bus).
        if session.tool == .select {
            session.selectTool(.network)
        }
    }

    /// Decision 269: the 3D map closes at once onto the 2D map at `plan`.
    private func back(to plan: Map3DHandoff.Plan) {
        screen.map2DReturn = plan
        var cut = Transaction()
        cut.disablesAnimations = true
        withTransaction(cut) { screen.showsMap3D = false }
    }

    /// Decision 1866: this device could not draw the 3D map: the 2D one
    /// comes up in its place, saying so.
    private func map3DUnavailable() {
        guard screen.showsMap3D else { return }
        var cut = Transaction()
        cut.disablesAnimations = true
        withTransaction(cut) { screen.showsMap3D = false }
        session.noteNo3DOnThisDevice()
    }

    // Decision 379: timed for the frame readout.
    var body: some View { timed(.screenBody) { timedBody } }

    /// Decision 2271: each group of modifiers is a type of its own, so the
    /// screen's type stays shallow: the runtime works a type out by
    /// recursion on the main thread's 1 MB of stack. In this order, as
    /// they stood in one chain.
    @ViewBuilder private var timedBody: some View {
        gameLayout
            .modifier(MapOverlays(host: self))
            .modifier(ScreenshotTraces(host: self))
            .modifier(Covers(host: self))
            .modifier(SettingWatches(host: self))
            .modifier(PanelWatches(host: self))
            .modifier(GameWatches(host: self))
    }

    private struct MapOverlays: ViewModifier {
        let host: ContentView
        func body(content: Content) -> some View { timed(.screenBody) { host.mapOverlays(content) } }
    }

    private struct ScreenshotTraces: ViewModifier {
        let host: ContentView
        func body(content: Content) -> some View { timed(.screenBody) { host.screenshotTraces(content) } }
    }

    private struct Covers: ViewModifier {
        let host: ContentView
        func body(content: Content) -> some View { timed(.screenBody) { host.covers(content) } }
    }

    private struct SettingWatches: ViewModifier {
        let host: ContentView
        func body(content: Content) -> some View { timed(.screenBody) { host.settingWatches(content) } }
    }

    private struct PanelWatches: ViewModifier {
        let host: ContentView
        func body(content: Content) -> some View { timed(.screenBody) { host.panelWatches(content) } }
    }

    private struct GameWatches: ViewModifier {
        let host: ContentView
        func body(content: Content) -> some View { timed(.screenBody) { host.gameWatches(content) } }
    }

    /// The tutorial, the banners and what covers the whole screen.
    private func mapOverlays(_ content: some View) -> some View {
        content
            // Inside the text size limit below: the tutorial's card shares the
            // screen with the controls it must not cover.
            .tutorialOverlay(session: session, panelTargets: screen.tutorialPanelTargets, mapSites: screen.tutorialMapSites,
                             firstLineGuide: launcher.preferences.firstLineGuide)
            // Decision 1833 (UI-A): new train arrival card, bought-line opening
            // banner and high-speed guardrail banner render on the active map
            // stage (2D when 3D is closed, 3D when 3D is open).
            .modifier(GameSessionBanners(
                session: session,
                coordinator: screen.sheetHost,
                host: .flat2D,
                guardrailTopPadding: max(8, pillDepth + 8),
                openLines: { screen.panel = .lines },
                openEconomyLoans: {
                    screen.economyFocus = .loans
                    screen.panel = .economy
                },
                openingIn3D: openingIn3D
            ))
            // L1-3 (#1549's review): while Back to Start writes the
            // autosave, nothing takes a touch, so nothing done then is left
            // out of it.
            .overlay {
                if launcher.isReturningToStart {
                    SavingCover(language: session.language)
                }
            }
            // Decision 414: the idle mode over everything, its tap ending it.
            .overlay {
                if screen.ambient != nil {
                    AmbientOverlay(session: session, screen: screen, shows3D: map3DQuality.shows3D && !Map3DView.hasFailed) { point in
                        screen.map3DHandoff = nil
                        screen.map3DOpenedAt = mapCamera.map {
                            Map3DHandoff.Plan(x: Double(point.x), y: Double(point.y), referenceSize: $0.referenceSize)
                        }
                        var cut = Transaction()
                        cut.disablesAnimations = true
                        withTransaction(cut) { screen.showsMap3D = true }
                    }
                }
            }
            // Decision 421 (V2): the fixed test of the screen's pace.
            .overlay(alignment: .top) {
                FrameTimeBenchOverlay(runner: FrameTimeBenchRunner.shared, language: session.language)
            }
            .onAppear(perform: hookFrameTimeBench)
            // A panel or the tutorial that opens (a month's report) ends it.
            .onChange(of: screen.panel) { _, panel in
                if panel != nil { AmbientMode.end(session: session, screen: screen) }
            }
            .onChange(of: session.tutorial == nil) { _, none in
                if !none { AmbientMode.end(session: session, screen: screen) }
            }
    }

    /// The screenshot tests' traces, and the text size limit.
    private func screenshotTraces(_ content: some View) -> some View {
        content
            #if DEBUG
            // Decision 468, later: the website screenshot test's trace
            // along a real line for sale, once the real railways are in.
            .task(id: session.canTraceRealRailway) {
                guard session.canTraceRealRailway, ProcessInfo.processInfo.arguments.contains("-ui-test-trace-for-sale") else { return }
                session.traceAlongALineForSale()
            }
            // Decision 513: the screenshot test's trace near Nan'ao that
            // no grade reaches, once the real railways are in (the card is
            // worked out again when the heights arrive).
            .task(id: session.canTraceRealRailway) {
                guard session.canTraceRealRailway, ProcessInfo.processInfo.arguments.contains("-ui-test-trace-refused") else { return }
                session.traceWhereNoGradeReaches()
            }
            // Decision 521's third sequel: the screenshot test's double
            // trace near Luodong, or the same trace joining track laid on its
            // middle third.
            .task(id: session.canTraceRealRailway) {
                guard session.canTraceRealRailway else { return }
                let arguments = ProcessInfo.processInfo.arguments
                let joining = arguments.contains("-ui-test-trace-joined")
                guard joining || arguments.contains("-ui-test-trace-double"),
                      let region = session.traceForPreviewScreenshot(from: "羅東", to: "冬山", joining: joining) else { return }
                // Asked again while the test zooms in: the first ask comes
                // before the map is there to take it, and a region only
                // ever zooms out, so the test zooms in with the button and
                // this keeps the place in the middle.
                for _ in 0..<15 {
                    try? await Task.sleep(for: .seconds(4))
                    session.lookOver(region)
                }
            }
            #endif
            // Decision 1775: content cards and side panels scale up to AX3
            // (200%+); the map and outer chrome clamp themselves to xxxLarge
            // in their own views so the map stays readable.
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }

    /// The panels presented over the map, and the 3D map.
    private func covers(_ content: some View) -> some View {
        content
            // Presented from here, above the layout, so rebuilding it
            // neither closes the panel nor loses what is typed in it. The
            // panels shown beside the map are not presented (decision 106).
            // Decision 656: each sheet and cover over the 2D map holds the
            // speed hint's popover back while it is there
            // (``View/coversTheMap(_:)``); the 3D map's does as it opens.
            .sheet(item: presentedPanel, onDismiss: {
                isPresentedPanelSheetOpen = screen.panel?.isSheet == true
            }) { panel in
                panelContent(panel)
                    .coversTheMap(session)
                    .onAppear { isPresentedPanelSheetOpen = true }
            }
            // Decision 717: the company's figures over the whole screen.
            .fullScreenCover(item: coveringPanel, onDismiss: {
                isCoveringPanelOpen = screen.panel?.coversWholeScreen == true
            }) { _ in
                panelContent(.economy)
                    .coversTheMap(session)
                    .onAppear { isCoveringPanelOpen = true }
            }
            // Decision 745: a line's own page over the whole screen, as
            // the company's figures; its list, picked beside the map,
            // stays there.
            .fullScreenCover(isPresented: linePageCovers) {
                panelContent(.lines)
                    .coversTheMap(session)
            }
            // Decision 746: the station panel too; the details card,
            // where a station is chosen on the map, stays beside it.
            .fullScreenCover(isPresented: stationPanelCovers) {
                panelContent(.station)
                    .coversTheMap(session)
            }
            .fullScreenCover(isPresented: $screen.showsTrainGarage, onDismiss: {
                isTrainGarageOpen = screen.showsTrainGarage
            }) {
                TrainShowcaseScreen(close: { screen.showsTrainGarage = false })
                    .coversTheMap(session)
                    .onAppear { isTrainGarageOpen = true }
            }
            .fullScreenCover(item: $screen.cityPreview, onDismiss: {
                isCityPreviewOpen = screen.cityPreview != nil
            }) { area in
                CityView3D(area: area, close: { screen.cityPreview = nil })
                    .coversTheMap(session)
                    .onAppear { isCityPreviewOpen = true }
            }
            // Decision 229, later: this game's 3D map, from the map's own
            // button (``Map3DShortcut``).
            .fullScreenCover(isPresented: $screen.showsMap3D, onDismiss: {
                screen.sheetHost.hostContainerDidDismiss(.scene3D, is3DOpen: screen.showsMap3D, hasIn3DPanel: false)
            }) {
                // Decision 1866: it is the game's main map, and gives way to
                // the 2D one (which takes up `plan`) only where the game is
                // played on that (``MapStage``).
                // Decision 313: the tutorial's Build goes there where it
                // looks, with the building tools out, as the dock's does.
                // Decision 517: and back to this view as building ends.
                Map3DPreviewScreen(session: session, handedOver: screen.map3DHandoff, openedAt: screen.map3DOpenedAt,
                                   departure: screen.map3DDeparture,
                                   close: { screen.showsMap3D = false },
                                   unavailable: map3DUnavailable,
                                   toMap2D: { plan in back(to: plan) },
                                   build: { plan, view in build(from: plan, leaving: view) }, resumes: screen.map3DResume,
                                   canManage: true,
                                   openAirports: session.world.tourism == nil ? nil : { plan in
                                       // Decision 699: an airport's mark tapped on the 3D map.
                                       screen.panel = .tourism
                                       back(to: plan)
                                   },
                                   ambientScreen: screen, endAmbient: { AmbientMode.end(session: session, screen: screen) },
                                   launcher: launcher, panelAudio: audio, sheetHost: screen.sheetHost)
                    // Decision 1866: another game opens its own, not this
                    // one's scene under its trains.
                    .id(ObjectIdentifier(session))
            }
            // Decision 334: a station board's train is shown once.
            // Decision 517: and building from the 3D map goes back there.
            .modifier(Map3DShownWatch(session: session, screen: screen, shows3D: map3DQuality.shows3D))
    }

    /// The settings handed to the session.
    private func settingWatches(_ content: some View) -> some View {
        content
            .environment(screen)
            .onAppear {
                syncSecretarySettings()
                syncCurrencySettings()
                open3DOnStartIfEnabled()
            }
            .onChange(of: pausesForImportantEvents) { _, _ in syncSecretarySettings() }
            .onChange(of: skipsQuietNights) { _, _ in syncSecretarySettings() }
            .onChange(of: highSpeedGuardrailEnabled) { _, _ in syncSecretarySettings() }
            .onChange(of: highSpeedGuardrailTrainStuck) { _, _ in syncSecretarySettings() }
            .onChange(of: highSpeedGuardrailStationFull) { _, _ in syncSecretarySettings() }
            .onChange(of: highSpeedGuardrailCashCrisis) { _, _ in syncSecretarySettings() }
    }

    /// The session's cards, and what follows the open panel.
    private func panelWatches(_ content: some View) -> some View {
        content
            .onChange(of: monthlyReportMode) { _, _ in syncSecretarySettings() }
            .onChange(of: currencyDisplayMode) { _, _ in syncCurrencySettings() }
            // Decision 1833 (UI-A): single-owner session modal cards (reports,
            // challenge/lesson results, real-line and station offers, new-line
            // confirmation, career celebration, island rebuild prompt, and
            // route hint) arbitrated by ``SheetHost``.
            .modifier(GameSessionSheets(
                session: session,
                launcher: launcher,
                coordinator: screen.sheetHost,
                host: .flat2D,
                blocksAutoReports: screen.panel != nil || hasBlocking2DModal,
                blocksAllSheets: hasBlocking2DModal,
                allowsRouteHint: screen.panel == nil || screen.panel == .lines,
                openLines: { screen.panel = .lines },
                endAmbient: { AmbientMode.end(session: session, screen: screen) }
            ))
            .onChange(of: screen.panel) { old, new in
                if old != new { drawerExpanded = false }
                screen.panelDidClose(old, in: session)
            }
            // Decision 188: the panel a tutorial step needs opens for it (the
            // reference's `openUI`), and one beside the map closes for a step
            // about the map's own controls.
            .onChange(of: session.tutorial?.index, initial: true) { _, _ in
                switch session.tutorial?.step.panel {
                case .lines:
                    if screen.panel != .lines { screen.panel = .lines }
                case .closed:
                    // Decision 717: and the one over the whole screen.
                    if screen.panel?.isBesideMap == true || screen.panel?.coversWholeScreen == true { screen.panel = nil }
                case nil:
                    break
                }
            }
            // The tutorial's step that asks for the lines panel reads it
            // from the session.
            .onChange(of: screen.panel == .lines, initial: true) { _, shown in
                session.linesPanelDidChange(isShown: shown)
            }
            .onChange(of: screen.panel == .station, initial: true) { _, shown in
                session.stationPanelDidChange(isShown: shown)
            }
    }

    /// The details card, another game, and leaving.
    private func gameWatches(_ content: some View) -> some View {
        content
            .onChange(of: ControlDetails.Subject(session, foldsWhileDrawing: verticalSizeClass == .compact)) { _, _ in
                detailsChoice = nil
            }
            .onChange(of: screen.detailsRequests) { _, _ in
                detailsChoice = true
            }
            .onChange(of: ObjectIdentifier(session)) { _, _ in
                syncSecretarySettings()
                syncCurrencySettings()
                mapCamera = nil
                detailsChoice = nil
                isPresentedPanelSheetOpen = false
                isCoveringPanelOpen = false
                isTrainGarageOpen = false
                isCityPreviewOpen = false
                screen.stopPopTravelPlay()
                screen = GameScreenState()
                open3DOnStartIfEnabled()
            }
            .onDisappear {
                screen.stopPopTravelPlay()
                DisplayCurrency.resetToDefault()
            }
            .modifier(PassingLoopCards(session: session, screen: screen))
    }

    /// Decision 1833 (UI-A): whether the 2D root already has a modal sheet or
    /// full-screen cover presented (or finishing dismissal).
    private var hasBlocking2DModal: Bool {
        (screen.panel?.isSheet == true) || (screen.panel?.coversWholeScreen == true)
            || isPresentedPanelSheetOpen || isCoveringPanelOpen
            || screen.showsTrainGarage || isTrainGarageOpen
            || screen.cityPreview != nil || isCityPreviewOpen
    }

    /// Hands the device's secretary settings to the session.
    /// Decision 226: un-fades the tools; written only when they are faded.
    private func endDrawingUnderTools() {
        if screen.isDrawingUnderTools { screen.isDrawingUnderTools = false }
    }

    private func syncSecretarySettings() {
        session.pausesForImportantEvents = pausesForImportantEvents
        session.skipsQuietNights = skipsQuietNights
        session.highSpeedGuardrailSettings = HighSpeedGuardrail.Settings(
            enabled: highSpeedGuardrailEnabled,
            trainStuck: highSpeedGuardrailTrainStuck,
            stationFull: highSpeedGuardrailStationFull,
            cashCrisis: highSpeedGuardrailCashCrisis
        )
        session.monthlyReportMode = MonthlyReportMode(rawValue: monthlyReportMode) ?? .openAndPause
    }

    /// Decision 1079 (LOCAL-CURRENCY): keeps the active display currency in
    /// sync with this session's map and the player's Settings choice.
    private func syncCurrencySettings() {
        session.applyCurrencyDisplayMode(currencyDisplayMode)
    }

    /// Decision 1231, decision 1866: opens the game in the 3D view, once a
    /// session, where it is played on that (``MapStage``).
    private func open3DOnStartIfEnabled() {
        guard !screen.didAutoOpen3D else { return }
        screen.didAutoOpen3D = true
        let stage = session.mapStage(prefers3D: startIn3D, quality: map3DQuality, canDraw3D: !Map3DView.hasFailed,
                                     isAutomatedTest: AutomatedRun.isOn)
        guard stage == .scene3D, !screen.showsMap3D else { return }
        screen.map3DOpenedAt = Map3DPlayableSettings.openingPlan(
            for: session.world,
            camera: mapCamera,
            station: session.selectedStationID,
            train: session.selectedTrainID ?? session.followedTrain?.id
        )
        screen.map3DHandoff = nil
        screen.showsMap3D = true
    }

    /// Decision 1890: what "Watch in 3D" on `opening`'s banner does; `nil`
    /// where the banner has no such button (``LineOpening/offers3DView(stage:isMap3DOpen:)``).
    private func openingIn3D(_ opening: LineOpening) -> (() -> Void)? {
        let stage = session.mapStage(prefers3D: startIn3D, quality: map3DQuality, canDraw3D: !Map3DView.hasFailed,
                                     isAutomatedTest: AutomatedRun.isOn)
        guard opening.offers3DView(stage: stage, isMap3DOpen: screen.showsMap3D) else { return nil }
        return {
            guard let train = session.watchLineOpeningIn3D() else { return }
            screen.panel = nil
            screen.map3DOpenedAt = Map3DPlayableSettings.openingPlan(for: session.world, train: train)
            screen.map3DHandoff = nil
            screen.showsMap3D = true
        }
    }

    /// The open panel when it is one presented as a sheet; the panels
    /// beside the map are not (``GameScreenState/Panel/isBesideMap``), nor
    /// the one over the whole screen (``coveringPanel``). Turning to one
    /// of those drops the sheet without closing the panel.
    private var presentedPanel: Binding<GameScreenState.Panel?> {
        Binding {
            screen.panel.flatMap { $0.isSheet ? $0 : nil }
        } set: { panel in
            if panel != nil || screen.panel?.isSheet == true {
                screen.panel = panel
            }
        }
    }

    /// The open panel when it covers the whole screen (decision 717,
    /// ``GameScreenState/Panel/coversWholeScreen``).
    private var coveringPanel: Binding<GameScreenState.Panel?> {
        Binding {
            screen.panel.flatMap { $0.coversWholeScreen ? $0 : nil }
        } set: { panel in
            if panel != nil || screen.panel?.coversWholeScreen == true {
                screen.panel = panel
            }
        }
    }

    /// Decision 745: whether the lines panel shows over the whole screen,
    /// a line's own page open in it (``GameSession/linePageCoversScreen``).
    /// Put away (Done), the panel closes; back to the list, the list is
    /// beside the map again.
    private var linePageCovers: Binding<Bool> {
        Binding {
            screen.panel == .lines && session.linePageCoversScreen
        } set: { shown in
            if !shown, session.linePageCoversScreen { session.closeLineDetails() }
        }
    }

    /// Decision 746: whether the station panel shows over the whole
    /// screen (``GameSession/stationPanelCoversScreen``).
    private var stationPanelCovers: Binding<Bool> {
        Binding {
            screen.panel == .station && session.stationPanelCoversScreen
        } set: { shown in
            if !shown, screen.panel == .station { screen.panel = nil }
        }
    }

    /// Decisions 745 and 746: whether `panel`, one beside the map, covers
    /// the screen instead just now.
    private func covers(_ panel: GameScreenState.Panel) -> Bool {
        switch panel {
        case .lines: session.linePageCoversScreen
        case .station: session.stationPanelCoversScreen
        default: false
        }
    }

    /// What `panel` shows (``GamePanelContent``). The panels beside the map
    /// (decision 106) are the lines and a station: a phone on its side shows
    /// every sheet over the whole screen, so these, which the map is used
    /// with (picking a line's stations, choosing another station), slide in
    /// at the trailing side instead, and the map stays in sight and in
    /// reach. Decision 717: the company's figures, which the map is not used
    /// with, cover it.
    private func panelContent(_ panel: GameScreenState.Panel) -> GamePanelContent {
        GamePanelContent(panel: panel, session: session, launcher: launcher, audio: audio, screen: screen)
    }

    /// The map with the controls floating over its edges (decision 106),
    /// the map to the screen's edges and the controls inside the safe area
    /// (decision 120). Nothing floats over a real-world map's bottom strip,
    /// whose Apple logo and legal link nothing may cover
    /// (``AppleMapBackground``), but a phone's tools column beside it, the
    /// strip starting past the column (98.1).
    private var gameLayout: some View {
        GeometryReader { proxy in
            // Decision 367: none of the frame reads the world itself, which
            // changes at every tick and rebuilt the whole screen with it.
            let reserved = proxy.reservedRegionInsets
            let hudSize = CGSize(
                width: max(1, proxy.size.width - reserved.leading - reserved.trailing),
                height: max(1, proxy.size.height - reserved.top - reserved.bottom)
            )
            let strip = session.screenFacts.realWorldFrame == nil ? 0 : AppleMapBackground.attributionHeight
            let margin = Self.margin
            // Decision 106, later: narrower on a phone on its side, so the
            // map keeps about two thirds of the screen.
            // Decision 1194: portrait windows narrower than 680 pt (700
            // before decision 1260; unfolded iPhone Duo 669×951, folded
            // cover 466×678, narrow iPad Split View) automatically degrade
            // trailing panels and the details card to a bottom drawer so
            // the map keeps full width.
            // Decision 1260: from 680 pt a panel beside the map is at most
            // 380 pt and 45 % of the width (``SidePanelWidth``), so the map
            // keeps more than half of an iPad's screen.
            let compactHeight = verticalSizeClass == .compact
            let panelPlacement = SidePanelWidth.placement(screenWidth: Double(hudSize.width), compactHeight: compactHeight)
            let isBottomDrawer = panelPlacement == .bottomDrawer
            let drawerWidth = CGFloat(SidePanelWidth.bottomDrawerWidth(screenWidth: Double(hudSize.width), margin: Double(margin)))
            let cardWidth: CGFloat = isBottomDrawer
                ? drawerWidth
                : CGFloat(SidePanelWidth.card(screenWidth: Double(hudSize.width), compactHeight: compactHeight))
            // Decision 745: a line's own page covers the screen instead.
            let sidePanel = screen.panel.flatMap { $0.isBesideMap && !covers($0) ? $0 : nil }
            let sideWidth: CGFloat = isBottomDrawer
                ? drawerWidth
                : CGFloat(SidePanelWidth.panel(screenWidth: Double(hudSize.width), compactHeight: compactHeight))
            // The details card gives way to a panel beside the map.
            let isOpen = sidePanel == nil && ControlDetails.isOpen(
                session, choice: detailsChoice, foldsWhileDrawing: compactHeight
            )
            // Decision 1904: at the accessibility text sizes a phone's card
            // needs its whole face: the station master, whose title is wider
            // than the room left beside it, and the next step's chip, which
            // lay over its corners, wait until it closes.
            let largeTextCardOpen = compactHeight && isOpen && session.tool == .select && dynamicTypeSize.isAccessibilitySize
            let trailingPanelOrCard: CGFloat = isBottomDrawer ? 0 : (sidePanel != nil ? sideWidth + margin : isOpen ? cardWidth + margin : 0)
            // Decisions 300 and 350: on a phone on its side the map's
            // coverage, 3D and zoom buttons stand under the panel or the
            // details card rather than beside it in the middle of the map;
            // the panel or card ends above them where the credits' band has
            // no room for them.
            let buttonsUnderPanel = !isBottomDrawer && MapCornerButtons.place(
                compactHeight: compactHeight,
                // Decision 892: beside the tools column too, so on a phone
                // they always stand in that row, panel or not.
                coverWidth: Double((compactHeight ? max(dockSize.width, 1) : 0) + trailingPanelOrCard),
                viewportWidth: Double(hudSize.width), besideCover: true, tutorialRuns: session.tutorial != nil
            ) == .underPanel
            let rowRaise = CGFloat(MapCornerRow.panelRaise(underPanel: buttonsUnderPanel, inBand: screen.mapRowInBand, lift: Double(screen.mapRowLift)))
            let panelBottom = strip + margin + rowRaise
            // Decision 226: on a phone held sideways the tools are a column,
            // not a dock along the bottom; the map keeps its height.
            // `dockSize` measures either. In the tutorial too (decision 226,
            // later: its steps point at the game's own controls, not a dock
            // it alone had).
            // Decision 892: the column stands down the trailing edge, under
            // the thumb of the hand that holds that side; the card and a
            // panel beside the map stand beside it (`columnTrailing`, the
            // column with its margin), and Undo, Redo and Done keep the
            // bottom leading corner.
            let toolsColumn = compactHeight
            let columnTrailing: CGFloat = toolsColumn ? dockSize.width : 0
            // What covers the map's trailing side: the column, and the
            // panel or the card beside it.
            let coverTrailing = columnTrailing + trailingPanelOrCard
            // With the column, the bottom row is the column's foot, the
            // map's own buttons (layers, map style, expansion) and the
            // station master with its title, side by side
            // (``EnvironmentValues/mapLeadingRowFoot``); what floats over
            // the map (the build's ✓, banners) keeps above that row.
            let dockBottom = toolsColumn ? StationMasterCorner.standingHeight + margin : dockSize.height
            // The card runs down to the screen's bottom edge, or stops above
            // the dock where both would not fit side by side.
            let besideDock = toolsColumn || dockSize.width + cardWidth + margin <= hudSize.width
            let cardBottom = strip + (besideDock ? 0 : dockSize.height) + rowRaise
            let cardHeight = max(120, hudSize.height - pillDepth - cardBottom - 2 * margin)
            // Decision 114: the tools down the leading edge while building,
            // between the pill and the dock.
            let showsRail = BuildToolRail.isShown(session)
            // 98.1: on a phone, while building, the card's toggle beside the
            // column's foot (``ToolsColumn``), not in it; there with Undo
            // and Redo, as one row.
            // Decision 509: Done stands beside Build while building.
            let doneBesideFoot = toolsColumn && showsRail
            let toggleBesideFoot = doneBesideFoot && session.tutorial?.step.usesDetailsCard != true
            let showsFootRow = doneBesideFoot || ControlPanel.showsEdits(session, linesPanelOpen: screen.panel == .lines)
            let railHeight = max(60, hudSize.height - pillDepth - strip - dockSize.height - 2 * margin)
            // Decision 224 (5B): the layer strip under the pill, while not
            // building and not in the tutorial; on a phone the building
            // tools need the height it takes (the column held Done below
            // its fold with it, PR #644's gate). The map's round layers
            // button, which opens the same list, shows only while the strip
            // does not (decision 226, 2026-10-15).
            // Decision 568: while a new line is picked on the map, the
            // layers, the next step and Undo put away; back after ✓ or ✕.
            let drawing = session.lineDrawingChrome(linesPanelOpen: screen.panel == .lines)
            let showsLayerStrip = !showsRail && session.tutorial == nil && drawing.showsLayers
            // Decision 226 (2026-10-15, the owner): the follow bar beside
            // the strip, in the row under the pill, rather than squeezed
            // between the tools and the card lower down.
            // Decision 471: what the session keeps of the followed train,
            // not the train itself, which is read from the world.
            let followed = session.followBar
            let showsTopRow = showsLayerStrip || followed != nil
            // The map's top column (its banner, the construction readout)
            // starts under that row, not behind it.
            let mapTop = pillDepth + (showsTopRow ? margin + stripHeight : 0)
            // Decision 1194: bottom drawer placement & heights when degraded
            // on portrait windows < 680 pt wide (decision 1260; 700 before).
            let drawerBaseBottom = strip + dockBottom
            let availableDrawerHeight = max(180, hudSize.height - mapTop - drawerBaseBottom - margin)
            let sideDrawerHeight = CGFloat(SidePanelWidth.bottomDrawerHeight(availableHeight: Double(availableDrawerHeight), expanded: drawerExpanded))
            let drawerCardMaxHeight = CGFloat(SidePanelWidth.bottomDrawerHeight(availableHeight: Double(availableDrawerHeight), expanded: false))
            let activeBottomDrawerHeight: CGFloat = isBottomDrawer
                ? (sidePanel != nil ? sideDrawerHeight : (isOpen ? min(cardDepth.isFinite ? cardDepth : 220, drawerCardMaxHeight) : 0))
                : 0
            let mapBottomInset = activeBottomDrawerHeight > 0 ? dockBottom + activeBottomDrawerHeight + margin : dockBottom
            let bottomOccupiedWidth: CGFloat = isBottomDrawer && (sidePanel != nil || isOpen)
                ? .infinity
                : (!toolsColumn ? dockSize.width : 0)
            // Decision 120: the map runs to the screen's edges, under the
            // camera housing and the home indicator, as Apple's Maps does;
            // the controls stay inside the safe area.
            Color.clear
                .overlay(alignment: .topLeading) {
                    StatusPill(session: session, launcher: launcher)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { screen.statusBarFrame = $0 }
                        .padding([.top, .leading, .trailing], margin)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pillDepth = $0 }
                }
                .overlay(alignment: isBottomDrawer ? .bottom : .topTrailing) {
                    if isOpen {
                        DetailsCard(session: session, maxHeight: isBottomDrawer ? drawerCardMaxHeight : cardHeight)
                            .frame(width: cardWidth)
                            // The tutorial's card keeps clear of it.
                            .tutorialTarget(.detailsCard)
                            .padding(.top, isBottomDrawer ? 0 : pillDepth + margin)
                            // Decision 892: beside a phone's tools column.
                            .padding(.trailing, isBottomDrawer ? 0 : margin + columnTrailing)
                            .padding(.bottom, isBottomDrawer ? drawerBaseBottom : 0)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardDepth = $0 }
                            // Decision 253: in from its edge, out faster.
                            .transition(.card(from: isBottomDrawer ? .bottom : .trailing, reduceMotion: reduceMotion))
                    }
                }
                // Decision 224 (5B): the layers used most, under the pill,
                // while not building (the tool rail has that edge then) and
                // not in the tutorial, whose card points at the map.
                .overlay(alignment: .topLeading) {
                    if showsTopRow {
                        // As far as the card or a panel beside the map, and
                        // beside the building tools while they are out: they
                        // reach up to the pill (the follow bar alone then).
                        // Decision 892: a phone's column, at the trailing
                        // side, keeps below the layer strip; without the
                        // strip it reaches up to the pill.
                        let trailing = showsLayerStrip ? coverTrailing - columnTrailing : coverTrailing
                        let leading = showsRail && !toolsColumn ? BuildToolRail.width + margin : 0
                        let rowWidth = max(0, hudSize.width - leading - trailing - 2 * margin)
                        // Decision 469: on a narrow screen the strip folds
                        // to one button, then the next step goes, then the
                        // night skip keeps its icon alone.
                        let nightSkips = session.nightSkipRun != nil || session.nightSkipOffer != nil
                        let nextSteps = session.screenFacts.nextSteps
                        let row = MapTopRow.arrange(
                            width: Double(rowWidth), showsLayers: showsLayerStrip,
                            nightSkipWidth: nightSkips ? Double(max(nightSkipWidth, CGFloat(MapTopRow.nightSkipIconWidth))) : 0,
                            nextStep: nextSteps?.current != nil && !largeTextCardOpen, follows: followed != nil,
                            layersCollapsed: layerStripCollapsed
                        )
                        HStack(alignment: .center, spacing: margin) {
                            if showsLayerStrip {
                                // Decision 305: under the speed, a night with
                                // no train to skip.
                                NightSkipChip(session: session, iconOnly: row.nightSkip == .icon) { nightSkipWidth = $0 }
                                MapQuickLayerStrip(language: session.language, layout: row.layers) {
                                    screen.panel = .mapLayers
                                } setCollapsed: { layerStripCollapsed = $0 }
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                // A free game's next step.
                                if row.showsNextStep, let steps = nextSteps {
                                    NextStepChip(steps: steps, language: session.language) {
                                        screen.panel = .goals
                                    }
                                    // Decision 1904: as the strip beside it.
                                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                }
                            }
                            if let followed {
                                // Decision 333: the same train from behind
                                // in 3D, over where the 2D map follows it
                                // (not in the tutorial or with 3D off, as the map's 3D button).
                                FollowBar(facts: followed, session: session, open3D: session.tutorial == nil && map3DQuality.shows3D ? {
                                    screen.map3DHandoff = nil
                                    screen.map3DOpenedAt = mapCamera.map {
                                        Map3DHandoff.Plan(x: $0.centerX, y: $0.centerY, referenceSize: $0.referenceSize)
                                    }
                                    screen.showsMap3D = true
                                } : nil) {
                                    session.stopFollowingTrain()
                                }
                                .transition(.card(from: .top, reduceMotion: reduceMotion))
                            }
                        }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { screen.topRowFrame = $0 }
                        .onDisappear { screen.topRowFrame = .zero }
                        .frame(maxWidth: rowWidth, alignment: .leading)
                        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: row)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { stripHeight = $0 }
                        .padding(.top, pillDepth)
                        .padding([.top, .leading], margin)
                        .padding(.leading, leading)
                        .transition(.opacity)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if showsRail, !toolsColumn {
                        BuildToolRail(session: session, maxHeight: railHeight)
                            .padding(.top, pillDepth)
                            .padding([.top, .leading], margin)
                            .transition(.card(from: .leading, reduceMotion: reduceMotion))
                    }
                }
                .overlay(alignment: toolsColumn ? .bottomTrailing : .bottomLeading) {
                    // The card gives way to a panel beside the map: while
                    // one is open the toggle could only set what shows after
                    // it closes, with nothing to see now.
                    Group {
                        if toolsColumn {
                            // Up to the screen's gap below the layer strip
                            // (TestFlight, 2026-10-16: on a short phone the
                            // column's top all but touched it), or below the
                            // board while the strip is not there; the follow
                            // bar alone stands beside the column.
                            ToolsColumn(
                                session: session, isOpen: isOpen, canToggle: sidePanel == nil,
                                maxHeight: CGFloat(ToolColumn.maxHeight(
                                    screenHeight: hudSize.height,
                                    top: showsLayerStrip ? pillDepth + margin + stripHeight : pillDepth,
                                    gap: margin, bottom: margin
                                ))
                            ) {
                                detailsChoice = !isOpen
                            }
                            .transition(.opacity)
                        } else {
                            ControlDock(session: session, isOpen: isOpen, canToggle: sidePanel == nil) {
                                detailsChoice = !isOpen
                            }
                        }
                    }
                    .hudFrameMark("hud.tools")
                    // Decision 226: faded while a finger draws under them.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { screen.toolsFrame = $0 }
                    .opacity(screen.isDrawingUnderTools ? 0.4 : 1)
                    .animation(MotionRule.change.running(reduceMotion: reduceMotion)?.animation, value: screen.isDrawingUnderTools)
                    // A drag whose end the map never sees (the tool or the
                    // panel changed under the finger) must not leave them faded.
                    .onChange(of: session.tool) { _, _ in endDrawingUnderTools() }
                    .onChange(of: screen.panel) { _, _ in endDrawingUnderTools() }
                    .padding(toolsColumn ? Edge.Set.trailing : Edge.Set.leading, margin)
                    .padding(.bottom, margin)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { dockSize = $0 }
                    // 98.1 (the planner's (a)): the column runs down beside
                    // a real-world map's credits, which end short of it
                    // (``EnvironmentValues/mapCreditsTrailing``); the dock
                    // stands on them.
                    .padding(.bottom, toolsColumn ? 0 : strip)
                }
                // Decision 226: Undo and Redo on a phone's bottom row, when
                // there is an edit to take back or make again. Decision 892:
                // in the bottom leading corner, under the other thumb, where
                // a panel beside the column does not cover them.
                .overlay(alignment: .bottomLeading) {
                    if toolsColumn {
                        HStack(alignment: .bottom, spacing: ControlPanel.tileGap) {
                            // While building, Done and the card's toggle
                            // stand here, beside Build, rather than over the
                            // tools (98.1, decision 509): in the column the
                            // tools did not fit with them.
                            if doneBesideFoot {
                                BuildDoneButton(session: session)
                                    .controlTile()
                                    .environment(\.toolColumnStyle, ToolColumnStyle(compact: true))
                            }
                            if toggleBesideFoot {
                                ControlDetailsToggle(isOpen: isOpen, language: session.language) { detailsChoice = !isOpen }
                                    .disabled(sidePanel != nil)
                                    .controlTile()
                            }
                            ControlPanel(session: session, arrangement: .editsRow)
                        }
                            // Mac playtest A2: the tutorial's pill keeps clear of it.
                            .tutorialTarget(.editsRow)
                            // The whole row, the toggle with Undo and Redo:
                            // the legend under a panel keeps clear of it.
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { screen.editsFrame = $0 }
                            .onDisappear { screen.editsFrame = .zero }
                            .padding(.leading, margin)
                            .padding(.bottom, strip + margin)
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { editsWidth = $0 }
                    }
                }
                // Decision 118: the station master beside the dock, not in
                // the tutorial, whose card has the station master. Only once
                // the dock is measured: before, it would stand on the Build
                // button and then slide across the dock to its place.
                .overlay(alignment: .bottomLeading) {
                    // Short of the map's bottom-trailing column too
                    // (#366): beside a phone's dock the bubble reached
                    // the zoom buttons, and a tap there only closed it.
                    // Decision 892: and of the buttons' row beside a
                    // phone's column, where it stands above the credits'
                    // band or on a map with none, on the bubble's row.
                    let row = screen.mapRowInBand || screen.mapCornerRowFrame.isEmpty
                        ? 0 : proxy.frame(in: .global).maxX - screen.mapCornerRowFrame.minX
                    let cornerOnBottomRow = !screen.mapCornerFrame.isEmpty
                        && screen.mapCornerFrame.maxY > proxy.frame(in: .global).maxY - strip - dockBottom - 4
                    let corner = cornerOnBottomRow
                        ? max(row, proxy.frame(in: .global).maxX - screen.mapCornerFrame.minX) : row
                    let trailing = max(columnTrailing + trailingPanelOrCard, corner)
                    let drawerCoversStationMaster = isBottomDrawer && (sidePanel != nil || isOpen)
                    // Nothing where a panel beside the map would cover it:
                    // on a landscape phone the panel's edge (x 365 of 750)
                    // lies over the station master beside the dock (x
                    // 350-394), leaving a sliver to tap. Kept, not removed,
                    // so it remembers what it has said.
                    // Beside the tools column, past Undo and Redo when they
                    // show (decision 226).
                    // On a phone past the map's buttons too, which share the
                    // bottom row (decision 226): its bubble opens over the
                    // map, not over them.
                    let rowEnd = toolsColumn && screen.mapLeadingRowFrame.width > 0
                        ? screen.mapLeadingRowFrame.maxX - proxy.frame(in: .global).minX : 0
                    // Decision 892: a phone's column is at the other side.
                    let beside = max(toolsColumn ? (showsFootRow ? editsWidth : 0) : dockSize.width, rowEnd)
                    let isCovered = drawerCoversStationMaster || largeTextCardOpen || beside + margin + StationMasterCorner.avatarSize + margin > hudSize.width - trailing
                    let showsStationMaster = drawing.showsMapExtras && session.buildModeChrome(
                        guidesFirstLine: FirstLineGuide.hint(in: session, choice: launcher.preferences.firstLineGuide) != nil
                    ).showsStationMaster
                    if session.tutorial == nil, dockSize != .zero {
                        StationMasterCorner(
                            session: session,
                            // Decision 1866: under the 3D map it says nothing:
                            // the one there does.
                            maxBubbleWidth: screen.showsMap3D ? 0 : hudSize.width - beside - trailing - 3 * margin - 52,
                            isCovered: isCovered || screen.showsMap3D,
                            // Decision 508: the tutorial offered before a
                            // first line, and the steps named after "I'll do
                            // it myself".
                            tutorialCompleted: launcher.preferences.tutorialCompleted || !launcher.showsFirstLineOffer,
                            firstLineGuide: launcher.preferences.firstLineGuide,
                            answerFirstLineGuide: { launcher.chooseFirstLineGuide($0) }
                        )
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .padding(.leading, beside + margin)
                        .padding(.bottom, strip + margin)
                        // Decision 568: out of sight while a new line is
                        // picked (its bubble stood over the pill), kept so
                        // it remembers what it has said.
                        // Decision 803: and while a building tool is out
                        // (on a phone held sideways it stood in the lower
                        // middle of the map, over the stretch drawn), but
                        // while it names the first line's steps.
                        .opacity(showsStationMaster ? 1 : 0)
                        .allowsHitTesting(showsStationMaster)
                    }
                }
                // Decision 224 (3B): the last two stations picked for a new
                // line, compared, above the dock and clear of a panel
                // beside the map; not in the tutorial, whose card leads.
                .overlay(alignment: .bottom) {
                    let draft = session.lineDraft
                    // Decision 384: clear of the details card and the map's
                    // bottom-trailing column too, not only of a panel: it
                    // stood over the small map and the zoom buttons
                    // (TestFlight 85.1).
                    let global = proxy.frame(in: .global)
                    let corner = screen.mapCornerFrame.isEmpty ? 0 : global.maxX - screen.mapCornerFrame.minX
                    // Decision 491: on an iPad held upright, beside a
                    // panel, above the map's corner buttons rather than
                    // squeezed beside them off the screen (TestFlight 95.1).
                    let drawerInsets = StationPairDrawerLayout.insets(
                        screenWidth: Double(hudSize.width), margin: Double(margin),
                        leading: 0,
                        rail: showsRail && !toolsColumn ? Double(BuildToolRail.width + margin) : 0,
                        panel: isBottomDrawer ? 0 : Double(columnTrailing) + (sidePanel != nil ? Double(sideWidth + margin) : 0),
                        card: isBottomDrawer ? 0 : (isOpen && besideDock ? Double(cardWidth + margin) : 0),
                        corner: Double(corner),
                        cornerHeight: screen.mapCornerFrame.isEmpty ? 0 : Double(global.maxY - screen.mapCornerFrame.minY),
                        // Beside the tools column, above the station
                        // master, who stands at its foot.
                        bottom: Double(strip + mapBottomInset + (activeBottomDrawerHeight > 0 ? margin : 2 * margin))
                    )
                    // On a phone on its side it rides in the map's ✓
                    // pill instead (decision 384).
                    let roomAboveDrawer = hudSize.height - mapTop - strip - mapBottomInset
                    if session.tutorial == nil, draft.count >= 2, !StationPairDrawerLayout.ridesInPill(compactHeight: compactHeight),
                       !(isBottomDrawer && activeBottomDrawerHeight > 0 && roomAboveDrawer < 170),
                       let drawerInsets {
                        StationPairDrawer(
                            session: session, from: draft[draft.count - 2], to: draft[draft.count - 1]
                        )
                            // The map's ✓ keeps off it (decision 384).
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { screen.stationPairFrame = $0 }
                            .onDisappear { screen.stationPairFrame = .zero }
                            .padding(.horizontal, margin)
                            .padding(.leading, CGFloat(drawerInsets.leading))
                            .padding(.trailing, CGFloat(drawerInsets.trailing))
                            .padding(.bottom, CGFloat(drawerInsets.bottom))
                            .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                    }
                }
                .overlay(alignment: isBottomDrawer ? .bottom : .trailing) {
                    if let sidePanel {
                        panelContent(sidePanel)
                            .safeAreaPadding(.top, isBottomDrawer ? 14 : 0)
                            .frame(width: sideWidth, height: isBottomDrawer ? sideDrawerHeight : nil)
                            .overlay(alignment: .top) {
                                if isBottomDrawer {
                                    DrawerGrabber(expanded: $drawerExpanded, language: session.language)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .overlay {
                                HUDHairline(shape: RoundedRectangle(cornerRadius: 24, style: .continuous))
                            }
                            .hudFrameMark("hud.panel")
                            // The tutorial's card keeps clear of it.
                            .tutorialTarget(.sidePanel)
                            // Under the status pill, which it would cover
                            // on a phone.
                            .padding(.top, isBottomDrawer ? 0 : pillDepth + margin)
                            // Decision 892: beside a phone's tools column,
                            // whose lit button closes it.
                            .padding(.trailing, isBottomDrawer ? 0 : margin + columnTrailing)
                            .padding(.bottom, isBottomDrawer ? drawerBaseBottom : panelBottom)
                            .transition(.card(from: isBottomDrawer ? .bottom : .trailing, fades: false, reduceMotion: reduceMotion))
                    }
                }
                .padding(reserved)
                // Decision 414: the controls put away while the idle mode
                // runs, the map under them left as it is.
                .ambientHidden(screen.ambient != nil)
                .background {
                    map
                        .environment(\.mapInsets, EdgeInsets(
                            top: mapTop,
                            // Past Undo and Redo when they show (a phone's
                            // column is at the trailing side, decision 892).
                            leading: toolsColumn ? (showsFootRow ? editsWidth : 0)
                                : showsRail ? BuildToolRail.width + margin : 0,
                            bottom: mapBottomInset,
                            trailing: coverTrailing
                        ))
                        .environment(\.mapTrailingColumn, columnTrailing)
                        // A panel beside the map runs down its whole side.
                        .environment(\.mapTrailingInsetDepth, isBottomDrawer ? 0 : (sidePanel != nil ? .infinity : isOpen ? cardDepth : 0))
                        .environment(\.mapButtonsUnderPanel, buttonsUnderPanel)
                        .environment(\.mapDetailsOpen, isOpen)
                        .environment(\.mapSafeArea, proxy.safeAreaInsets.adding(reserved))
                        .environment(\.mapCreditsTrailing, columnTrailing)
                        // Mac playtest A3: at the top, not Undo and Redo.
                        .environment(\.mapTopLeading, toolsColumn ? 0 : nil)
                        .environment(\.mapShowsLayerStrip, showsLayerStrip)
                        // Decision 226 (2026-10-15, the owner): on a phone
                        // the map's layers and expansion buttons stand on
                        // the bottom row, beside the column's foot, not
                        // above the station master.
                        .environment(\.mapLeadingRowFoot, toolsColumn ? margin : nil)
                        .environment(\.mapBottomOccupiedWidth, bottomOccupiedWidth)
                        .ignoresSafeArea(.container)
                }
                // Decision 253: the rest of the screen makes room as one
                // change; with Reduce Motion at once, the cards and panels
                // only fading.
                .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: LayoutAnimationKey(
                    isOpen: isOpen, showsRail: showsRail, toolsColumn: toolsColumn, sidePanel: sidePanel,
                    isBottomDrawer: isBottomDrawer, drawerExpanded: drawerExpanded,
                    comparesStations: session.lineDraft.count >= 2, drawing: drawing, followedTrain: session.followBar?.train
                ))
        }
    }

    /// What makes the screen make room, compared as one: each value had an
    /// `.animation` of its own, all with the same animation (decision 2271).
    private struct LayoutAnimationKey: Equatable {
        let isOpen: Bool
        let showsRail: Bool
        let toolsColumn: Bool
        let sidePanel: GameScreenState.Panel?
        let isBottomDrawer: Bool
        let drawerExpanded: Bool
        let comparesStations: Bool
        let drawing: LineDrawingChrome
        let followedTrain: TrainID?
    }

    /// Decision 382: one inset inside the safe area for everything floating
    /// over the map (``HUDMargins``), and the gap between them.
    private static let margin = CGFloat(HUDMargins.edge)

    private var map: some View {
        MapView(session: session, camera: $mapCamera)
            // A new game is a new map view: its cached track geometry
            // belongs to the world it was drawn from.
            .id(ObjectIdentifier(session))
            // The tutorial outlines, and keeps free, the part of the map that
            // shows: not what the pill, the dock or the card float over.
            .overlay {
                MapTutorialTarget(
                    attributionHeight: session.screenFacts.realWorldFrame == nil ? 0 : AppleMapBackground.attributionHeight
                )
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            // The status banner is at the top of the map view, above its
            // construction HUD and traffic key.
    }
}

/// The part of the map the screen's own controls do not float over
/// (``EnvironmentValues/mapInsets``), nor the screen's edges hide
/// (``EnvironmentValues/mapSafeArea``), nor a real-world map's credits
/// take (`attributionHeight`, the strip the dock stands on), marked as the
/// tutorial's map.
private struct MapTutorialTarget: View {
    /// The real-world map's strip along the bottom
    /// (``AppleMapBackground/attributionHeight``), 0 on a blank map: the map
    /// view leaves it clear too. Without it the outline reached into the
    /// dock's Lines and Data buttons (TestFlight 54.1).
    let attributionHeight: CGFloat
    @Environment(\.mapInsets) private var insets
    @Environment(\.mapSafeArea) private var safeArea

    var body: some View {
        // The target inside the padding: marked outside it, it would be the
        // whole map, controls and all, and the tutorial's card would count
        // the map under the details card as free (decision 106).
        Color.clear
            .tutorialTarget(.map)
            .padding(insets.adding(safeArea).adding(EdgeInsets(top: 0, leading: 0, bottom: attributionHeight, trailing: 0)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// When the details card (``ControlPanel``'s details: the selection, the
/// tool's options and the action button) shows: by itself when there is
/// something to show (a tool other than Select, a selection) and not
/// otherwise, so the map gets the screen; or as the player chose, until
/// what it would show changes. During the tutorial (decision 188), always
/// when its step points into it (the toggle is hidden then); otherwise as
/// the player chose, else for a selection, and else as for a tool, so a
/// phone's map steps keep the whole map. A
/// station selected while looking at the map shows its tag over it
/// instead (decision 119), which opens the card.
/// On a phone, track being drawn folds it (decision 136): the map's
/// construction HUD and the ✕ and ✓ beside the track say and do what it
/// would, and the map gets the room to draw in.
private enum ControlDetails {
    /// What the details would be about; a change drops the player's choice.
    struct Subject: Equatable {
        let tool: ConstructionTool
        let station: StationID?
        let train: TrainID?
        let hasSelection: Bool
        /// Starting to draw, and clearing what was drawn, drop it too,
        /// where drawing folds the card: on an iPad, which does not fold
        /// it, a card the player folded stays folded (decision 136).
        let drawsTrack: Bool

        @MainActor
        init(_ session: GameSession, foldsWhileDrawing: Bool) {
            tool = session.tool
            station = session.selectedStationID
            train = session.tappedTrainID
            hasSelection = session.screenFacts.hasSelection
            drawsTrack = foldsWhileDrawing && ControlDetails.drawsTrack(session)
        }
    }

    /// Whether track is being drawn: the network tool building, from a
    /// start already picked (and, once a stretch is built, its end, which
    /// starts the next).
    @MainActor
    static func drawsTrack(_ session: GameSession) -> Bool {
        session.tool == .network && session.networkMode == .build && session.networkStart != nil
    }

    /// `choice` is the player's: open or folded, `nil` to follow what
    /// there is to show. `foldsWhileDrawing` on a phone, which has no room
    /// beside the card to draw in (decision 136).
    @MainActor
    static func isOpen(_ session: GameSession, choice: Bool?, foldsWhileDrawing: Bool) -> Bool {
        if let step = session.tutorial?.step {
            if step.usesDetailsCard { return true }
            if let choice { return choice }
            // The station's tag is hidden in the tutorial.
            if session.tool == .select { return session.screenFacts.hasSelection }
            return !foldsWhileDrawing
        }
        if let choice { return choice }
        if session.tool != .select { return !(foldsWhileDrawing && drawsTrack(session)) }
        // Decision 119: a station's tag stands in for the card.
        return session.selectedStationID == nil && session.screenFacts.hasSelection
    }
}

/// Shows or hides the details card, from the dock. Hidden on the
/// tutorial's steps that point into the card, which keep it open.
private struct ControlDetailsToggle: View {
    let isOpen: Bool
    let language: DisplayLanguage
    let action: () -> Void
    @Environment(\.toolColumnStyle) private var column

    var body: some View {
        let label = isOpen
            ? language.text("Hide Controls", "收起控制項")
            : language.text("Show Controls", "展開控制項")
        Button(action: action) {
            // The card's own shape, open or not: the map's ⓘ is MapLibre's
            // attribution, a different thing (decision 123).
            let icon = Image(systemName: "sidebar.trailing")
                .font(.subheadline.weight(.bold))
            if column != nil {
                // In the phone's column, the size of the tools under it,
                // labelled or not (TestFlight, 2026-10-16: the toggle was
                // as wide as its icon and shorter than a named button): a
                // name's room kept, unseen, round the icon.
                TabLabel(systemImage: "sidebar.trailing", title: " ")
                    .hidden()
                    .overlay { icon }
            } else {
                // 40 in the dock, which offers it no more.
                icon.frame(minWidth: 40, minHeight: 40)
            }
        }
        // As wide as Undo and Redo beside it, touched over 44. In the
        // column it is already as wide as the tools under it, and touched
        // over what they are, 44 high (100.1, decision 509): a wider area
        // made it 52 points to VoiceOver and the UI tests beside their 48
        // (main d657300).
        .buttonStyle(column == nil
            ? ThemeSelectableTouchTargetButtonStyle(isActive: isOpen, size: EditButtonSize.drawn)
            : ToolColumnStyle.touchStyle(isActive: isOpen))
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityShowsLargeContentViewer {
            Label(label, systemImage: "sidebar.trailing")
        }
        .accessibilityIdentifier("controls.toggle")
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Cash, time, speed and the game menu (``HUDView``) in one glass pill at
/// the top of the screen (decision 106), as wide as what it shows.
/// Decision 226 made it a row of solid tiles for a day; on a device the
/// row was twice as tall and heavier than the pill (2026-10-15).
private struct StatusPill: View {
    let session: GameSession
    let launcher: GameLauncher

    var body: some View {
        HUDView(session: session, launcher: launcher)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            // Decision 643 (the iPad playtest's A5): the glass is a layer
            // behind the bar, not round it. Round it, the speed menu and
            // the game menu grew out of the whole pill, which went while
            // they were open, and on an iPad they opened at the pill's
            // top leading corner instead of at their buttons.
            .background {
                Color.clear.glassBackground(cornerRadius: 22)
                    // Decision 1260: the hairline the panel beside the map
                    // and the follow bar have, behind the bar with its glass.
                    .overlay {
                        HUDHairline(shape: ConcentricRectangle(corners: .concentric(minimum: .fixed(22)), isUniform: true))
                    }
            }
            .hudFrameMark("hud.bar")
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Decision 1260: the hairline round a control that floats over the map
/// (the status pill, the dock, a panel beside the map), in ``AlongTheme``'s
/// `borderSubtle`, so the three read as one set on any map under their
/// glass. Twice the hairline's width clipped to the shape, which draws it
/// inside any shape (``AlongFloatingCard`` draws its border the same way).
struct HUDHairline<S: Shape>: View {
    let shape: S
    @Environment(\.alongTheme) private var theme

    var body: some View {
        shape
            .stroke(theme.colors.borderSubtle, lineWidth: theme.dimens.hairlineWidth * 2)
            .clipShape(shape)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Build, the lines and the company's figures, and Undo
/// (``ControlPanel``'s tools), in a dock at the bottom of the screen
/// (decision 106; a regular height: an iPad, the tutorial too since
/// decision 226's later change), with the button that shows or hides the
/// details card.
private struct ControlDock: View {
    let session: GameSession
    let isOpen: Bool
    var canToggle = true
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ControlPanel(session: session, arrangement: .tools)
            // In the tutorial, only on the steps that do not point into the
            // card: on a phone on its side it covered a third of the map,
            // with no way to hide it (a player's report on 59.1).
            if session.tutorial?.step.usesDetailsCard != true {
                ControlDetailsToggle(isOpen: isOpen, language: session.language, action: toggle)
                    .disabled(!canToggle)
            }
        }
        .fixedSize()
        .padding(8)
        .glassBackground(cornerRadius: 22)
        // Decision 1260: the status pill's hairline.
        .overlay {
            HUDHairline(shape: ConcentricRectangle(corners: .concentric(minimum: .fixed(22)), isUniform: true))
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Decision 226: on a phone held sideways, the tools in a column down the
/// trailing edge (decision 892; the leading edge before), anchored at the
/// bottom where the thumb rests, so the map
/// keeps its height: the details card's toggle on top, then the tools
/// (``ControlPanel/Arrangement/toolsColumn``, Build at the bottom). While
/// building, the building tools (``BuildToolRail``, decision 114) take the
/// tools' place, with Done close over Build where they fit, else
/// scrolling from the column's top; the card's toggle then stands beside
/// Build, with Undo and Redo. Undo and Redo, when they show, stand beside the
/// column's foot (``ContentView``), not in it: a phone held sideways has
/// not the height for all of them.
private struct ToolsColumn: View {
    let session: GameSession
    let isOpen: Bool
    var canToggle = true
    /// The most height the column may take: from the screen's foot up to
    /// the layer strip, less the gap kept below it (``ToolColumn``).
    let maxHeight: CGFloat
    let toggle: () -> Void

    /// The groups with names under the icons where they fit, else the icons
    /// alone, else the icons scrolling, all of them alike (as the building
    /// tools beside the map, ``BuildToolRail``): each button one size,
    /// chosen or not, each group one width (TestFlight, 2026-10-16).
    var body: some View {
        Group {
            if BuildToolRail.isShown(session) {
                ViewThatFits(in: .vertical) {
                    building(compact: false)
                    building(compact: true)
                    building(compact: true, tight: true)
                    buildingScrolling
                }
            } else {
                ViewThatFits(in: .vertical) {
                    groups(compact: false)
                    groups(compact: true)
                    scrolling
                }
            }
        }
        .frame(width: ToolColumnStyle.width)
        // Offered no more than that, and as tall as what it shows: a frame
        // would stand as tall as the room, and the column faded for a
        // finger drawing over the map above it (``GameScreenState/toolsFrame``).
        .modifier(HeightCap(maxHeight: maxHeight))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func groups(compact: Bool) -> some View {
        VStack(alignment: .center, spacing: ControlPanel.tileGap) {
            if showsToggle {
                cardToggle
            }
            ControlPanel(session: session, arrangement: .toolsColumn)
        }
        .environment(\.toolColumnStyle, ToolColumnStyle(compact: compact))
    }

    private var cardToggle: some View {
        ControlDetailsToggle(isOpen: isOpen, language: session.language, action: toggle)
            .disabled(!canToggle)
            .controlTile()
    }

    /// The building tools the session offers, Done aside.
    private var buildingTools: Int {
        session.buildToolbarButtons.count
    }

    // Not on the tutorial's steps that point into the card, which keep it
    // open, as in the dock. While building it stands beside Build instead
    // (``building(compact:)``).
    private var showsToggle: Bool { session.tutorial?.step.usesDetailsCard != true }

    /// Icons alone, scrolling, where even they have not the height.
    private var scrolling: some View {
        ScrollView {
            groups(compact: true)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .tutorialClip()
    }

    /// While building, where it all fits: the building tools in one group
    /// close over Build, lit (a second tap closes the tools), at the
    /// column's foot, where the thumb that pressed Build is (decision 382;
    /// 98.1, the planner). The card's toggle stands beside Build instead
    /// (``ContentView``): the four tools did not fit with it on a phone on
    /// its side; and Done too since 100.1 (decision 509): the five tools
    /// did not fit with it. `tight`: the tools' glass 2 above and below
    /// them rather than 4, where only that is short (a 12 or 13 mini on its
    /// side, by 3 points; 100.1, decision 509: nothing scrolls there).
    private func building(compact: Bool, tight: Bool = false) -> some View {
        VStack(alignment: .center, spacing: ControlPanel.tileGap) {
            BuildToolButtons(session: session, includesDone: false)
                .controlTile(vertical: tight ? CGFloat(ToolColumn.tightTilePadding) : ToolColumnStyle.tilePadding)
            ControlPanel(session: session, arrangement: .buildEntry)
        }
        .environment(\.toolColumnStyle, ToolColumnStyle(compact: compact))
    }

    /// Icons alone where even they have not the height (a 12 or 13 mini
    /// on its side, by 3 points): the column
    /// runs up to the board (98.1, the owner: "不是要固定在工具欄最上面嗎":
    /// the part that scrolls stood low over Done, cut short, the room above
    /// it empty). Done and Build stand whole at the foot (decision 382,
    /// later: TestFlight 85.1 had Build cut in half, and Done scrolled out
    /// of reach); the tools over them scroll from the column's top, cut
    /// between two buttons or showing most of the next, fading there, so it
    /// shows more is below. It opens at its top, the first tool showing.
    private var buildingScrolling: some View {
        let shown = ToolColumn.buildingScrollHeight(maxHeight: Double(maxHeight), tools: buildingTools, toggle: false)
        return VStack(alignment: .center, spacing: 0) {
            ScrollView {
                BuildToolButtons(session: session, includesDone: false)
                    .controlTile()
            }
            .defaultScrollAnchor(.top)
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicatorsFlash(onAppear: true)
            .tutorialClip()
            .frame(height: CGFloat(shown))
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 10)
                }
            }
            Spacer(minLength: ControlPanel.tileGap)
            ControlPanel(session: session, arrangement: .buildEntry)
        }
        .environment(\.toolColumnStyle, ToolColumnStyle(compact: true))
    }
}

/// Offers a view at most `maxHeight` and takes the height it takes, at the
/// foot of the room.
private struct HeightCap: ViewModifier {
    let maxHeight: CGFloat

    func body(content: Content) -> some View {
        CapLayout(maxHeight: maxHeight) { content }
    }

    private struct CapLayout: Layout {
        let maxHeight: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let view = subviews.first else { return .zero }
            return view.sizeThatFits(ProposedViewSize(width: proposal.width, height: min(proposal.height ?? maxHeight, maxHeight)))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading,
                                  proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
        }
    }
}

/// The selection and the active tool's options (``ControlPanel``'s
/// details) in a glass card at the trailing side (decision 106): a
/// station's nameboard and its lines (decision 112) over them when one is
/// selected, and on an iPad, which has the room, the network's overview
/// under them. As tall as what it shows, up to `maxHeight`; then only the
/// options in its middle scroll, between the inspector at its head and the
/// action button at its foot, which stay put: with the whole card
/// scrolling, reaching the button took the status away (TestFlight 54.1).
/// Where those two leave the middle too little room, the foot alone stays
/// put and the head scrolls away with the options (decision 588: a phone
/// held on its side left the options some 70 pt); where even the foot
/// does, the whole card scrolls as before. It floats over the map, so its height changing as
/// the game runs moves nothing else.
private struct DetailsCard: View {
    let session: GameSession
    let maxHeight: CGFloat
    /// Regular height: an iPad, not a phone.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var headHeight: CGFloat = 0
    @State private var middleHeight: CGFloat = 0
    @State private var footHeight: CGFloat = 0
    @State private var topHeight: CGFloat = 0
    /// The layout the card keeps for what it shows (``layout``); `nil`
    /// until its heights have changed since it began to show it.
    @State private var kept: DetailsCardLayout?

    /// The card's inner margin, and the gap between its parts.
    private static let padding: CGFloat = 14
    private static let spacing: CGFloat = 12
    /// How far the middle fades into the head and foot when it scrolls.
    private static let fade: CGFloat = 8

    private var hasHead: Bool {
        selectedStation != nil || ControlPanel.showsInspector(session)
    }

    private var hasFoot: Bool {
        ControlPanel.showsAction(session) || hasTrackUpgradeFoot
    }

    /// Decision 1904: on a phone held sideways, at the accessibility text
    /// sizes the card takes since decision 1775, the picked track's words
    /// alone fill it, and Make double track stood below its edge with
    /// nothing to say it was there. There the upgrade takes the foot, which
    /// stays put, and the words scroll above it.
    private var hasTrackUpgradeFoot: Bool {
        dynamicTypeSize.isAccessibilitySize && verticalSizeClass == .compact && TrackUpgradeControls.shows(session)
    }

    /// The network tool's mode row, or the transit tool's (decision 2303),
    /// pinned above everything else in the card: under a tall inspector (a large text size on a phone held
    /// sideways) it scrolled out of the card, and the AI testers' player
    /// could not find Station (round 1, 2026-11-23).
    private var hasTop: Bool {
        session.tool == .network || showsFeederModes
    }

    private var showsFeederModes: Bool {
        session.feederMode != nil && !session.feederModes.isEmpty
    }

    private var shownTop: CGFloat { hasTop ? topHeight : 0 }

    private var selectedStation: Station? {
        session.tool == .select ? session.selectedStation : nil
    }

    /// The heights of the parts the card shows: a part it stopped showing
    /// keeps the last height it reported.
    private var shownHead: CGFloat { hasHead ? headHeight : 0 }
    private var shownFoot: CGFloat { hasFoot ? footHeight : 0 }
    private var ends: CGFloat { shownHead + shownFoot }

    /// Which of the parts stay put, the rest scrolling. Something new to
    /// show decides afresh; the same thing keeps its layout until another
    /// is needed (``DetailsCardLayout``), so a head a line longer or
    /// shorter, as a train's when it stops and starts, does not rebuild
    /// the middle, putting it back at its top and closing a menu open in
    /// it (TestFlight 56.1).
    private var layout: DetailsCardLayout {
        kept ?? choose(nil)
    }

    private func choose(_ current: DetailsCardLayout?) -> DetailsCardLayout {
        DetailsCardLayout.layout(top: Double(shownTop), head: Double(shownHead), foot: Double(shownFoot), maxHeight: Double(maxHeight), current: current)
    }

    /// The scrolled part fades into the pinned parts instead of being cut
    /// off at a hard edge.
    private func fades(top: Bool, bottom: Bool) -> some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: top ? Self.fade : 0)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: bottom ? Self.fade : 0)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if hasTop { top }
            parts
        }
        .frame(height: min(max(shownTop + ends + middleHeight, 1), maxHeight), alignment: .top)
        .onChange(of: [shownHead, shownFoot, maxHeight, shownTop]) {
            kept = choose(kept)
        }
        .onChange(of: ControlDetails.Subject(session, foldsWhileDrawing: verticalSizeClass == .compact)) {
            kept = nil
        }
        .glassBackground(cornerRadius: 24)
        // Decision 1260: the hairline of the panel that takes its place.
        .overlay {
            HUDHairline(shape: ConcentricRectangle(corners: .concentric(minimum: .fixed(24)), isUniform: true))
        }
        .hudFrameMark("hud.card")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("details.card")
    }

    /// The tool's mode row, which never scrolls.
    private var top: some View {
        Group {
            if showsFeederModes {
                FeederModeRow(session: session)
            } else {
                NetworkModeRow(session: session)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding([.top, .horizontal], Self.padding)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topHeight = $0 }
    }

    /// The head, middle and foot, in the layout the room allows.
    private var parts: some View {
        Group {
            switch layout {
            case .pinned:
                VStack(spacing: 0) {
                    if hasHead { head }
                    ScrollView {
                        middle
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicatorsFlash(onAppear: true)
                    .scrollIndicatorsFlash(trigger: session.tool)
                    .mask { fades(top: hasHead, bottom: hasFoot) }
                    .tutorialClip()
                    // Which of the layouts shows, for the UI tests.
                    .accessibilityIdentifier("details.scroll.middle")
                    if hasFoot { foot }
                }
            case .footPinned:
                // Decision 588: the head scrolls away with the options.
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(spacing: 0) {
                            if hasHead { head }
                            middle
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicatorsFlash(onAppear: true)
                    .scrollIndicatorsFlash(trigger: session.tool)
                    // Faded at the card's top too: what scrolled past it
                    // was cut at a hard edge (run 41921574255). At rest the
                    // fade lies over the head's margin.
                    .mask { fades(top: true, bottom: hasFoot) }
                    .tutorialClip()
                    .accessibilityIdentifier("details.scroll.foot")
                    if hasFoot { foot }
                }
            case .whole:
                ScrollView {
                    VStack(spacing: 0) {
                        if hasHead { head }
                        middle
                        if hasFoot { foot }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(onAppear: true)
                .tutorialClip()
                .accessibilityIdentifier("details.scroll.whole")
            }
        }
    }

    /// The selection, or what the network tool's taps picked.
    private var head: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            if let station = selectedStation {
                VStack(alignment: .leading, spacing: 8) {
                    StationNameboard(name: station.name, secondName: session.stationSecondName(of: station.id))
                    StationLineChips(session: session, station: station)
                }
            }
            ControlPanel(session: session, arrangement: .inspector)
                .environment(\.trackUpgradeInFoot, hasTrackUpgradeFoot)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding([.top, .horizontal], Self.padding)
        .padding(.bottom, Self.spacing - Self.fade)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
    }

    /// The tool's options, and on an iPad the network's overview.
    private var middle: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            ControlPanel(session: session, arrangement: .options, rowAbove: shownTop)
            if verticalSizeClass == .regular {
                Divider()
                NetworkOverview(session: session)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Self.padding)
        .padding(.top, hasHead ? Self.fade : Self.padding)
        .padding(.bottom, hasFoot ? Self.fade : Self.padding)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { middleHeight = $0 }
    }

    /// The action button. Under a scrolling middle it keeps a whole gap
    /// clear of the fade: the author saw a train's load bar half under it
    /// (report of 2026-10-14).
    private var foot: some View {
        footControls
            .padding([.bottom, .horizontal], Self.padding)
            .padding(.top, layout == .whole ? Self.spacing - Self.fade : Self.spacing)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footHeight = $0 }
    }

    /// The tool's action; with no tool, the picked track's upgrade.
    @ViewBuilder
    private var footControls: some View {
        if hasTrackUpgradeFoot {
            TrackUpgradeControls(session: session)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ControlPanel(session: session, arrangement: .action)
        }
    }
}

/// Decision 1866: a UI test, a screenshot run or a benchmark, whose games stay
/// on the 2D map until it opens the 3D one (``MapStage``).
@MainActor
enum AutomatedRun {
    static var isOn: Bool {
        #if DEBUG || QA_HARNESS
        FrameTimeBenchRunner.shared.running != nil || QACommandRunner.isRequested
            || MapStage.isAutomatedTest(arguments: ProcessInfo.processInfo.arguments)
        #else
        FrameTimeBenchRunner.shared.running != nil
        #endif
    }
}

/// Decision 334: a station board's train is shown once. Decision 517:
/// the 3D map opened some other way forgets a return from building; and
/// building the 3D map's Build started ends back on the 3D map, where it
/// was left, at once (as it left). Its own modifier, out of the game
/// screen's long chain, which Xcode could not type-check in time.
private struct Map3DShownWatch: ViewModifier {
    let session: GameSession
    let screen: GameScreenState
    let shows3D: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: screen.showsMap3D) { _, shown in
                if !shown {
                    screen.map3DDeparture = nil
                    screen.map3DResume = nil
                    // Decision 1866: the lines panel is this map's again.
                    session.linesPanelDidChange(isShown: screen.panel == .lines)
                } else {
                    screen.map3DBuildReturn.forget()
                }
            }
            .onChange(of: session.tool) { _, tool in
                guard let view = screen.map3DBuildReturn.toolChanged(to: tool, in: ObjectIdentifier(session), shows3D: shows3D,
                                                                     tutorialRuns: session.tutorial != nil,
                                                                     choosingMapTile: session.isChoosingMapTile) else { return }
                screen.map3DHandoff = nil
                screen.map3DOpenedAt = view.plan
                screen.map3DResume = view
                var cut = Transaction()
                cut.disablesAnimations = true
                withTransaction(cut) { screen.showsMap3D = true }
            }
    }
}

/// What the game screen shows besides the world: the panel that is open and
/// the population and travel layer's opacity, hour and playback. View state
/// only, never game state; it lives above the layout (``ContentView``), so
/// turning the device closes no panel and resets no layer setting.
@MainActor
@Observable
final class GameScreenState {
    /// The sheets the game screen presents, one at a time.
    enum Panel: String, Identifiable {
        // Settings is a panel too, presented above both layouts: a sheet of
        // the HUD's own would close when turning the device rebuilt the HUD
        // (from the code; not checked on a device). Opening it with Lines
        // open was thought to fail too, but the iOS 26.5 Simulator shows
        // either way (run 37730023961).
        case lines, economy, station, timetable, fleet, mapLayers, dataSources, settings
        /// A closed year's report (Phase 7a), opened by the year's closing.
        case yearEnd
        /// The scenario's goals (decision 86), opened also when it ends.
        case goals
        /// The news log (decision 175), opened by the HUD's bell or the
        /// station master.
        case news
        /// A closed month's report (decision 175).
        case monthEnd
        /// The sights and their souvenir shops (decision 174).
        case tourism
        /// The railway museum's exhibits (decision 696), from the museum
        /// tapped on the map.
        case museum
        /// The help guide (decision 177), from the game menu.
        case help
        /// The network postcard (decision 215), from the game menu.
        case postcard
        /// The achievements (decision 181), from the game menu's first
        /// level (decision 226, later).
        case achievements
        /// The network's flow report (decision 416), from the lines panel
        /// and the section flow layer's legend.
        case networkFlow
        /// The whole network (decision 1847), from the 3D map's corner map.
        case networkOverview

        var id: Self { self }

        /// Shown beside the map rather than presented over it (decision
        /// 106, ``ContentView``): the panels the map is used with.
        var isBesideMap: Bool {
            switch self {
            case .lines, .station: true
            case .economy, .timetable, .fleet, .mapLayers, .dataSources, .settings, .yearEnd, .goals, .tourism, .museum, .news, .monthEnd, .help, .postcard, .achievements, .networkFlow, .networkOverview: false
            }
        }

        /// Decision 717: shown over the whole screen, map and all: the
        /// company's figures, which the map is not used with.
        var coversWholeScreen: Bool { self == .economy }

        /// Presented as a sheet: every other panel.
        var isSheet: Bool { !isBesideMap && !coversWholeScreen }

        /// Decision 1840: how the 3D map's layout sees this panel in
        /// `session` (``MapStageHUD/standsBeside(_:)``).
        @MainActor
        func stageKind(in session: GameSession) -> MapStageHUD.PanelKind {
            switch self {
            case .lines: session.linePageCoversScreen ? .linePage : .linesList
            // Decision 1847: a list and a map, used with the map beside it.
            case .networkOverview: .linesList
            case .station: .station
            case .economy, .timetable, .fleet, .mapLayers, .dataSources, .settings, .yearEnd, .goals, .tourism, .museum, .news, .monthEnd, .help, .postcard, .achievements, .networkFlow: .other
            }
        }
    }

    var panel: Panel?

    /// Blueprint mode on the 2D map and its plan (decision 1917).
    var blueprint = BlueprintEditorState()

    /// What `old`, a panel just closed, showed has been seen: the report,
    /// the goals, the page the company's figures opened at.
    func panelDidClose(_ old: Panel?, in session: GameSession) {
        if old == .yearEnd { session.dismissYearEnd() }
        if old == .goals { session.dismissScenarioEnd() }
        if old == .monthEnd { session.dismissMonthEnd() }
        if old == .economy { economyFocus = nil }
    }
    /// Decision 717: the page the company's figures open at (the
    /// insolvency bubble's, decision 336); `nil` opens the overview.
    /// Cleared as they close.
    var economyFocus: EconomyPage?
    /// Decision 250 (a player's report): the sight whose mark or bubble on
    /// the map opened the sights panel, which scrolls to it; `nil` from the
    /// menu.
    var sightFocus: AttractionID?
    /// Decision 477: the station panel's group a map bubble opened it at
    /// (``StationPanelGroup/answering(_:)``), unfolded and scrolled to,
    /// then cleared; `nil` opens it at the top.
    var stationFocus: StationPanelGroup?
    /// Decision 229, later: whether this game's 3D map is open, from the
    /// map's 3D button.
    var showsMap3D = false {
        didSet {
            if showsMap3D != oldValue {
                sheetHost.note3DOpenChanged(showsMap3D)
            }
        }
    }
    /// Decision 1833 (UI-A): single-owner ``SheetHost`` coordinator shared
    /// across the 2D root, the 3D full-screen cover, and any in-3D panel sheet.
    let sheetHost = GameSessionSheetCoordinator()
    /// Decision 1231: ensures automatic 3D entry runs at most once per session
    /// so returning to 2D is never overridden by a later `onAppear`.
    var didAutoOpen3D = false
    /// Decision 648: the train gallery and the 3D city preview, opened
    /// from the game menu.
    var showsTrainGarage = false
    var cityPreview: CityViewArea?
    /// Decision 269: the 2D map's view when a pinch handed it over to the
    /// 3D map (`nil` when the 3D button opened it), and the 3D map's when
    /// it handed it back, for the 2D map to take up.
    var map3DHandoff: Map3DHandoff.Plan?
    var map2DReturn: Map3DHandoff.Plan?
    /// Decision 313, later: the 2D map's view when the 3D button opened the
    /// 3D map, which opens over the same place.
    var map3DOpenedAt: Map3DHandoff.Plan?
    /// Decision 517: whether building started from the 3D map's Build,
    /// and the view it left there; and that view while the 3D map opens
    /// at it again.
    var map3DBuildReturn = Map3DBuildReturn()
    var map3DResume: Map3DBuildReturn.Viewpoint?
    /// Decision 334: the train on a station's board the 3D map opened
    /// for, shown at its platform.
    var map3DDeparture: Map3DNextDeparture?
    /// Decision 414: the idle mode (放空模式) while it runs.
    var ambient: AmbientScreen?
    /// Decision 2516: whether the station cutaway covers the whole screen:
    /// the 3D map under it draws nothing.
    var showsStationCutaway = false
    /// Whether the station panel, as it opens, puts up its rename alert
    /// at once: the station tag's pencil (TestFlight 60.1, renaming took
    /// three taps before a letter could be typed).
    var renamesStationOnOpen = false
    /// Counts the requests to open the details card from the map (the
    /// station's tag, decision 119); the screen opens it on each.
    var detailsRequests = 0
    /// The layer's opacity once the player has moved its slider (the
    /// reference's `_popTravelOpacityUserSet`); until then each layer's own
    /// (``PopTravel/baseOpacity(for:compactWidth:)``).
    var popTravelOpacity: Double?
    /// The timeline's hour, and whether it plays (the reference's
    /// `G.popTravelHour` and `G.popTravelPlaying`).
    var popTravelHour = PopTravel.defaultHour
    private(set) var isPlayingPopTravel = false
    /// Where the map's bottom-trailing column (the small map, the zoom
    /// buttons, a layer's key) stands on the screen, as the map measured
    /// it: the station master's bubble stops short of it.
    var mapCornerFrame: CGRect = .zero
    /// Decision 384: where the new line's station pair drawer stands on the
    /// screen, `.zero` while it does not show: the map's ✓ keeps off it.
    var stationPairFrame: CGRect = .zero
    /// Decision 300: whether the map's buttons under a phone's panel found
    /// room in the credits' band, as the map measured it: where they did
    /// not, the panel ends above them.
    var mapRowInBand = false
    /// Decision 2575: how far above the credits' band a credit taller than
    /// it moved that row: the panel ends as much higher.
    var mapRowLift: CGFloat = 0
    /// Decision 2575: where the status bar and the row under it (the layer
    /// strip, the next step, the follow bar) stand on the screen, empty
    /// while they do not show: the map's corner keeps short of them.
    var statusBarFrame: CGRect = .zero
    var topRowFrame: CGRect = .zero
    /// Decision 892: where that row stands on the screen (global
    /// coordinates), empty while it does not show: the station master's
    /// bubble keeps short of it.
    var mapCornerRowFrame: CGRect = .zero
    /// Where the map's bottom-leading buttons stand on the screen, as the
    /// map measured them: on a phone's bottom row the station master
    /// stands past them (decision 226).
    var mapLeadingRowFrame: CGRect = .zero
    /// Where Undo and Redo beside a phone's tools column, and the station
    /// master's avatar with its title, stand on the screen (global
    /// coordinates), `.zero` while they do not show: a layer's legend
    /// under a phone's panel keeps above them
    /// (``HUDMargins/legendFootUnderPanel``).
    var editsFrame: CGRect = .zero
    /// Mac playtest A4 (2026-11-08): each station master shown, by its
    /// view, so that one going away (beginning to build shows it anew,
    /// the new one measured before the old one went) does not clear the
    /// frame of the one still showing.
    /// Review L14-8: the newest one's frame, so the legend keeps above the
    /// one staying while both are measured.
    var stationMasterFrames = NewestShownFrames<UUID, CGRect>()
    var stationMasterFrame: CGRect { stationMasterFrames.newest { !$0.isEmpty } ?? .zero }
    /// Decision 226: where the tools stand on the screen (global
    /// coordinates; the column down a phone's leading edge, or the dock),
    /// as the screen measured them; a finger drawing on the map compares
    /// against it (``isDrawingUnderTools``).
    var toolsFrame: CGRect = .zero
    /// Decision 226: whether a finger drawing on the map (track, a
    /// building, zones) is under the tools: they fade to 40% so the map
    /// shows through, and come back when it lifts. The map sets it, only
    /// when it changes.
    var isDrawingUnderTools = false
    /// Where the tutorial's targets inside a panel beside the map stand on
    /// the screen (global coordinates): the panel's NavigationStack keeps
    /// their marks (``TutorialTargetBounds``) from the overlay, so they
    /// report here (`tutorialPanelTarget(_:)`).
    var tutorialPanelTargets: [TutorialTarget: CGRect] = [:]
    /// Where the places the tutorial's step has the player tap on the map
    /// stand on the screen (global coordinates), as the map measured them
    /// (``GameSession/tutorialPlacesToTap``): the card keeps clear of
    /// them (decision 188, later fix).
    var tutorialMapSites: [CGRect] = []
    @ObservationIgnored private var popTravelPlay: Task<Void, Never>?

    /// Play: the next hour every 1.2 s, back to 0 after 23
    /// (`startPopTravelPlay`).
    func startPopTravelPlay() {
        guard popTravelPlay == nil else { return }
        isPlayingPopTravel = true
        popTravelPlay = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: PopTravel.playInterval)
                guard !Task.isCancelled, let self else { return }
                self.popTravelHour = PopTravel.nextHour(after: self.popTravelHour)
            }
        }
    }

    func stopPopTravelPlay() {
        popTravelPlay?.cancel()
        popTravelPlay = nil
        isPlayingPopTravel = false
    }
}

/// The keys of the secretary room's settings (decision 175), shared by the
/// game screen and the settings: kept on the device with `@AppStorage`.
enum SecretarySettings {
    static let pauseKey = "secretary.pausesForImportantEvents"
    static let monthlyKey = "secretary.monthlyReport"
    /// Decision 305: skip a quiet night without the shortcut; off.
    static let nightSkipKey = "secretary.skipsQuietNights"
    /// Decision 1206: automatic high-speed (60×+) slowdown guardrail; on.
    static let highSpeedGuardrailKey = "secretary.highSpeedGuardrail"
    static let highSpeedGuardrailTrainStuckKey = "secretary.highSpeedGuardrail.trainStuck"
    static let highSpeedGuardrailStationFullKey = "secretary.highSpeedGuardrail.stationFull"
    static let highSpeedGuardrailCashCrisisKey = "secretary.highSpeedGuardrail.cashCrisis"
}

/// Decision 1206: non-blocking top banner shown when the high-speed guardrail
/// stepped the clock down from 60×+ to 10×. Never dims or pauses the map;
/// offers a one-tap jump to the incident and a one-tap return to the previous
/// speed.
private struct HighSpeedGuardrailBanner: View {
    let notice: HighSpeedGuardrail.Notice
    let language: DisplayLanguage
    let go: () -> Void
    let resumeSpeed: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: notice.category.symbolName)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.onError)
                    .frame(width: 28, height: 28)
                    .background(Theme.error, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: notice.headline(in: language))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityIdentifier("hud.highSpeedGuardrail.headline")
                    Text(verbatim: notice.detail(in: language))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: notice.dismissTitle(in: language)))
                .accessibilityIdentifier("hud.highSpeedGuardrail.dismiss")
            }
            HStack(spacing: 8) {
                Button(action: go) {
                    Text(verbatim: notice.jumpTitle(in: language))
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 36)
                        .padding(.horizontal, 12)
                }
                .buttonStyle(ThemeProminentButtonStyle())
                .accessibilityIdentifier("hud.highSpeedGuardrail.go")
                Button(action: resumeSpeed) {
                    Text(verbatim: notice.resumeTitle(in: language))
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .frame(minHeight: 36)
                        .padding(.horizontal, 10)
                }
                .buttonStyle(ThemeSelectableButtonStyle(isActive: false))
                .accessibilityIdentifier("hud.highSpeedGuardrail.resume")
                Spacer(minLength: 0)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .padding(.vertical, 8)
        .frame(maxWidth: 440)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14)
                .fill(Theme.error)
                .frame(width: 6)
                .accessibilityHidden(true)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.panelBorder, lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hud.highSpeedGuardrail.banner")
    }
}

/// What each of the game's panels shows, on the 2D map and over the 3D one
/// (decision 1840): one list of all of them, with no `default`, so a panel
/// added to ``GameScreenState/Panel`` does not build until it shows
/// somewhere. How it is presented (beside the map, as a sheet, over the whole
/// screen) is the screen's that opens it.
struct GamePanelContent: View {
    let panel: GameScreenState.Panel
    let session: GameSession
    let launcher: GameLauncher
    let audio: GameAudio
    /// The screen it is open on: the 2D map's, or the 3D map's own.
    let screen: GameScreenState

    var body: some View {
        content.environment(screen)
    }

    @ViewBuilder private var content: some View {
        switch panel {
        case .lines:
            LinesPanel(session: session)
        case .station:
            StationPanel(session: session)
        case .economy:
            EconomyPanel(session: session, opening: EconomyLayout(world: session.world).opening(at: screen.economyFocus))
        case .timetable:
            // Its line button opens the lines panel through the screen.
            TimetableEditor(session: session)
                .gameSheetDetents()
        case .fleet:
            FleetOverviewSheet(session: session)
        case .networkFlow:
            NetworkFlowSheet(session: session)
        case .networkOverview:
            NetworkOverviewPanel(session: session)
        case .mapLayers:
            StoredMapLayerSheet(session: session) {
                screen.panel = .dataSources
            }
        case .dataSources:
            DataSourcesView(launcher: launcher)
        case .settings:
            // Decision 127: a problem report from a game says what is in it.
            SettingsView(audio: audio, launcher: launcher, game: session.problemReportGame, lessons: launcher.lessonReport(in: .app), session: session)
        case .yearEnd:
            YearEndSheet(session: session)
                .gameSheetDetents()
        case .goals:
            GoalsPanel(
                session: session, achievements: launcher.achievements, stamps: launcher.stationStamps,
                winterEvent: launcher.winterEvent, openingEvent: launcher.openingEvent
            )
                .gameSheetDetents()
        case .tourism:
            TourismPanel(session: session, focus: screen.sightFocus)
                .gameSheetDetents()
        case .museum:
            NavigationStack {
                RailwayMuseumPage(session: session, closes: true)
            }
            .gameSheetDetents()
        case .news:
            NewsLogView(session: session)
                .gameSheetDetents()
        case .monthEnd:
            MonthlyReportSheet(session: session)
                .gameSheetDetents()
        case .help:
            HelpView(language: session.language, launcher: launcher)
        case .postcard:
            PostcardSheet(session: session, launcher: launcher)
        case .achievements:
            AchievementsSheet(session: session, records: launcher.achievements, stamps: launcher.stationStamps)
                .gameSheetDetents()
        }
    }
}

/// Decision 1833 (UI-A): shared runtime coordinator for ``SheetHost`` across
/// the 2D root (`ContentView`), the 3D full-screen map (`Map3DPreviewScreen`),
/// and any panel sheet presented over 3D (`in3DPanelSheet`).
@MainActor
@Observable
final class GameSessionSheetCoordinator {
    private(set) var hostState = SheetHostState()
    private(set) var is3DOpen = false
    private(set) var hasIn3DPanel = false
    private(set) var presentingHost: SheetHost?
    /// Decision 266: how the lesson just played ended, on its card.
    var lessonResult: LessonResult?
    /// Guards ``GameLauncher/recordChallengeResult(at:)`` so it runs once per
    /// scenario ending even when multiple hosts observe the session.
    var recordedScenarioEnd = false

    var activeHost: SheetHost { hostState.activeHost }

    func ownsSheets(_ host: SheetHost) -> Bool {
        hostState.ownsSheets(host)
    }

    func ownsOverlays(_ host: SheetHost) -> Bool {
        SheetHost.overlayHost(is3DOpen: is3DOpen) == host
    }

    /// True while a session sheet is presented directly over the 3D scene so
    /// ``Map3DView`` lowers its frame rate just as for other 3D sheets.
    var coversScene3D: Bool {
        presentingHost == .scene3D
    }

    func note3DOpenChanged(_ open: Bool) {
        is3DOpen = open
        if !open {
            hasIn3DPanel = false
        }
        hostState.update(
            is3DOpen: is3DOpen,
            hasIn3DPanel: hasIn3DPanel,
            hasActiveCard: presentingHost != nil
        )
    }

    func noteIn3DPanelOpened() {
        is3DOpen = true
        hasIn3DPanel = true
        hostState.update(
            is3DOpen: is3DOpen,
            hasIn3DPanel: hasIn3DPanel,
            hasActiveCard: presentingHost != nil
        )
    }

    func noteSheetPresented(on host: SheetHost) {
        presentingHost = host
        hostState.update(
            is3DOpen: is3DOpen,
            hasIn3DPanel: hasIn3DPanel,
            hasActiveCard: true
        )
    }

    func noteSheetDismissed(from host: SheetHost) {
        if presentingHost == host {
            presentingHost = nil
        }
        hostState.update(
            is3DOpen: is3DOpen,
            hasIn3DPanel: hasIn3DPanel,
            hasActiveCard: presentingHost != nil
        )
    }

    func hostContainerDidDismiss(_ host: SheetHost, is3DOpen: Bool, hasIn3DPanel: Bool) {
        self.is3DOpen = is3DOpen
        self.hasIn3DPanel = is3DOpen ? hasIn3DPanel : false
        if presentingHost == host {
            presentingHost = nil
        }
        hostState.hostDidDismiss(
            host,
            is3DOpen: self.is3DOpen,
            hasIn3DPanel: self.hasIn3DPanel,
            hasActiveCard: presentingHost != nil
        )
    }
}

/// Decision 1833 (UI-A): non-blocking session overlays (new train arrival
/// card, bought-line opening banner, and high-speed guardrail banner) mounted
/// exclusively on the active map stage (`SheetHost.overlayHost(is3DOpen:)`).
struct GameSessionBanners: ViewModifier {
    let session: GameSession
    let coordinator: GameSessionSheetCoordinator?
    let host: SheetHost
    let guardrailTopPadding: CGFloat
    let openLines: () -> Void
    let openEconomyLoans: () -> Void
    /// Decision 1890: opens the 3D map on a line's first train, where its
    /// opening banner offers it; never over the 3D map itself.
    var openingIn3D: (LineOpening) -> (() -> Void)? = { _ in nil }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ownsOverlays: Bool {
        coordinator?.ownsOverlays(host) ?? false
    }

    func body(content: Content) -> some View {
        content
            // Decision 566: a model new to the fleet, its card; under any
            // sheet, so it shows once the sheet it was bought in closes.
            .overlay {
                ZStack {
                    if ownsOverlays, let arrival = session.trainArrivals.first {
                        // The icon's navy in both appearances, so the
                        // game dims behind the card in dark mode too.
                        Theme.onAccent.opacity(0.45)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture { session.dismissTrainArrival(all: true) }
                            .accessibilityHidden(true)
                            .transition(.opacity)
                        NewTrainArrivalCard(
                            arrival: arrival, waiting: session.trainArrivals.count - 1, language: session.language,
                            next: { session.dismissTrainArrival() },
                            skip: { session.dismissTrainArrival(all: true) },
                            playSound: { session.playSound?(.newTrain) }
                        )
                        .id(arrival.id)
                        .transition(.pop(from: 0.9, reduceMotion: reduceMotion))
                    }
                }
                .animation(MotionRule.cardIn.running(reduceMotion: reduceMotion)?.animation, value: ownsOverlays ? session.trainArrivals.first?.id : nil)
            }
            // Decision 1044: a bought line's first train out, its opening
            // banner over the top of the map; the game goes on under it.
            .overlay(alignment: .top) {
                ZStack {
                    if ownsOverlays, let opening = session.lineOpening {
                        LineOpeningBanner(
                            opening: opening, lines: session.world.lines, language: session.language,
                            go: {
                                session.goToLineOpening()
                                openLines()
                            },
                            close: { session.dismissLineOpening() },
                            view3D: openingIn3D(opening)
                        )
                        .padding(.top, 8)
                        .id(opening.id)
                        .transition(.pop(from: 0.9, reduceMotion: reduceMotion))
                    } else if ownsOverlays, let guardrail = session.highSpeedGuardrailNotice {
                        HighSpeedGuardrailBanner(
                            notice: guardrail,
                            language: session.language,
                            go: {
                                let showsLines = session.goToHighSpeedGuardrailNotice()
                                if showsLines {
                                    openLines()
                                } else if case .insolvency = guardrail.alert.kind {
                                    openEconomyLoans()
                                }
                            },
                            resumeSpeed: { session.resumeSpeedAfterGuardrail() },
                            dismiss: { session.dismissHighSpeedGuardrailNotice() }
                        )
                        .padding(.top, guardrailTopPadding)
                        .id(guardrail.id)
                        .transition(.pop(from: 0.9, reduceMotion: reduceMotion))
                    }
                }
                .animation(MotionRule.cardIn.running(reduceMotion: reduceMotion)?.animation, value: ownsOverlays ? session.lineOpening?.id : nil)
                .animation(MotionRule.cardIn.running(reduceMotion: reduceMotion)?.animation, value: ownsOverlays ? session.highSpeedGuardrailNotice?.id : nil)
            }
    }
}

/// Decision 1833 (UI-A): single shared host modifier for all session-driven
/// modal cards (monthly/year-end reports, challenge and lesson results,
/// real-line and real-station offers, new-line confirmation, career goal
/// celebration, island rebuild list prompt, and route hint).
///
/// Mounted on `ContentView` (`.flat2D`), `Map3DPreviewScreen` (`.scene3D`),
/// and `in3DPanelSheet` (`.in3DPanel`), with ``SheetHost`` ensuring at most
/// one host presents a card at any instant and locking ownership until the
/// active card closes.
struct GameSessionSheets: ViewModifier {
    private struct SyncKey: Equatable {
        let ownsSheets: Bool
        let desiredCard: SessionCardKind?
        let currentStillActive: Bool
    }

    let session: GameSession
    let launcher: GameLauncher?
    let coordinator: GameSessionSheetCoordinator?
    let host: SheetHost
    let blocksAutoReports: Bool
    let blocksAllSheets: Bool
    let allowsRouteHint: Bool
    let openLines: () -> Void
    let endAmbient: () -> Void

    @AppStorage(GameSession.islandRebuildListSeenKey) private var islandRebuildSeen = false
    @State private var presentedCard: SessionCardKind?
    @State private var activePresentedCard: SessionCardKind?
    @State private var pendingOpenLinesAfterDismiss = false

    private var ownsSheets: Bool {
        coordinator?.ownsSheets(host) ?? false
    }

    private var desiredCard: SessionCardKind? {
        guard ownsSheets, let coordinator else { return nil }
        return SessionCardKind.active(
            hasRealLineCard: session.shownRealLineOffer != nil || session.preparingRealLine != nil || session.lastLineAcquired != nil,
            hasRealStationOffer: session.shownRealStationOffer != nil,
            hasLineConfirmation: session.lineConfirmation != nil,
            hasLessonResult: coordinator.lessonResult != nil,
            hasScenarioEnd: session.scenarioJustEnded,
            hasYearEnd: session.yearEndYear != nil,
            hasMonthEnd: session.monthEndReport != nil,
            hasCareerGoalCelebration: session.careerGoalCelebrationPending,
            hasIslandRebuildList: session.showsIslandRebuildList,
            blocksAutoReports: blocksAutoReports,
            blocksAllSheets: blocksAllSheets
        )
    }

    private var syncKey: SyncKey {
        SyncKey(
            ownsSheets: ownsSheets,
            desiredCard: desiredCard,
            currentStillActive: presentedCard.map(isCardStillActive) ?? false
        )
    }

    func body(content: Content) -> some View {
        content
            // Decision 86 / 87 / 266: record challenge results once when a
            // scenario ends and convert lesson endings into `LessonResult`.
            .onChange(of: session.scenarioJustEnded, initial: true) { _, ended in
                guard let coordinator else { return }
                if !ended {
                    coordinator.recordedScenarioEnd = false
                    return
                }
                guard ownsSheets else { return }
                handleScenarioEnded(coordinator: coordinator)
            }
            .onChange(of: syncKey, initial: true) { _, _ in
                if let coordinator, ownsSheets, session.scenarioJustEnded {
                    handleScenarioEnded(coordinator: coordinator)
                }
                syncPresentedCard()
            }
            // Decision 770: auto-open the real island stations rebuild list
            // once when real railways finish loading on whichever host owns
            // session sheets.
            .task(id: (!islandRebuildSeen && ownsSheets && !blocksAutoReports) ? session.canTraceRealRailway : false) {
                guard !islandRebuildSeen, ownsSheets, !blocksAutoReports,
                      session.canTraceRealRailway, session.tutorial == nil,
                      session.opensIslandRebuildListByItself
                else { return }
                islandRebuildSeen = true
                session.openIslandRebuildList()
            }
            .sheet(item: $presentedCard, onDismiss: handleSheetDismissed) { card in
                sheetContent(for: card)
                    .coversTheMap(session)
            }
            // Decision 201, later: the one-time card about track numbers and
            // routes, owned by the active `SheetHost`.
            .modifier(RouteHintCard(
                session: session,
                host: host,
                ownsSheets: ownsSheets,
                allowsRouteHint: allowsRouteHint && presentedCard == nil && activePresentedCard == nil,
                openLines: openLines
            ))
    }

    private func handleScenarioEnded(coordinator: GameSessionSheetCoordinator) {
        guard session.scenarioJustEnded else { return }
        if !coordinator.recordedScenarioEnd {
            coordinator.recordedScenarioEnd = true
            launcher?.recordChallengeResult()
        }
        if let result = LessonResult(world: session.world) {
            session.dismissScenarioEnd()
            coordinator.lessonResult = result
        }
    }

    private func isCardStillActive(_ card: SessionCardKind) -> Bool {
        switch card {
        case .realLineAcquisition:
            session.shownRealLineOffer != nil || session.preparingRealLine != nil || session.lastLineAcquired != nil
        case .realStationOffer:
            session.shownRealStationOffer != nil
        case .lineConfirmation:
            session.lineConfirmation != nil
        case .lessonResult:
            coordinator?.lessonResult != nil
        case .scenarioEnd:
            session.scenarioJustEnded
        case .yearEnd:
            session.yearEndYear != nil
        case .monthEnd:
            session.monthEndReport != nil
        case .careerGoal:
            session.careerGoalCelebrationPending
        case .islandRebuild:
            session.showsIslandRebuildList
        }
    }

    private func syncPresentedCard() {
        guard let coordinator else { return }
        if let current = presentedCard {
            if !isCardStillActive(current) {
                presentedCard = nil
            }
            return
        }
        guard activePresentedCard == nil, ownsSheets, let next = desiredCard else { return }
        activePresentedCard = next
        presentedCard = next
        coordinator.noteSheetPresented(on: host)
        endAmbient()
    }

    private func handleSheetDismissed() {
        let closed = activePresentedCard
        activePresentedCard = nil
        if let closed {
            cleanupAfterDismiss(closed)
        }
        let openLinesNow = pendingOpenLinesAfterDismiss
        pendingOpenLinesAfterDismiss = false
        coordinator?.noteSheetDismissed(from: host)
        if openLinesNow {
            openLines()
        }
        syncPresentedCard()
    }

    private func cleanupAfterDismiss(_ card: SessionCardKind) {
        switch card {
        case .realLineAcquisition:
            if session.shownRealLineOffer != nil || session.preparingRealLine != nil {
                session.closeRealLineOffer()
            }
            if session.lastLineAcquired != nil {
                session.lastLineAcquired = nil
            }
        case .realStationOffer:
            if session.shownRealStationOffer != nil {
                session.shownRealStationOffer = nil
            }
        case .lineConfirmation:
            if session.lineConfirmation != nil {
                session.cancelLineConfirmation()
            }
        case .lessonResult:
            coordinator?.lessonResult = nil
        case .scenarioEnd:
            if session.scenarioJustEnded {
                session.dismissScenarioEnd()
            }
        case .yearEnd:
            if session.yearEndYear != nil {
                session.dismissYearEnd()
            }
        case .monthEnd:
            if session.monthEndReport != nil {
                session.dismissMonthEnd()
            }
        case .careerGoal:
            if session.careerGoalCelebrationPending {
                session.dismissCareerGoalCelebration()
            }
        case .islandRebuild:
            if session.showsIslandRebuildList {
                session.showsIslandRebuildList = false
            }
        }
    }

    private func requestOpenLines() {
        if host == .flat2D {
            openLines()
        } else {
            pendingOpenLinesAfterDismiss = true
        }
    }

    @ViewBuilder
    private func sheetContent(for card: SessionCardKind) -> some View {
        switch card {
        case .realLineAcquisition:
            // Decision 315: a real branch line offered, and in the same
            // sheet the card its purchase ends on. Decision 497: open while
            // the offer is still being prepared.
            Group {
                if let acquired = session.lastLineAcquired {
                    AcquisitionCompleteCard(acquired: acquired, language: session.language) {
                        session.lastLineAcquired = nil
                        requestOpenLines()
                    }
                    .gameSheetDetents()
                } else if let offer = session.shownRealLineOffer {
                    RealLineOfferCard(session: session, bundle: offer.bundle, offer: offer)
                        .gameSheetDetents()
                } else if let bundle = session.preparingRealLine {
                    RealLineOfferCard(session: session, bundle: bundle, offer: nil)
                        .gameSheetDetents()
                }
            }
        case .realStationOffer:
            // Decision 400 A.8: a real station offered from its pin.
            if let offer = session.shownRealStationOffer {
                RealStationOfferCard(session: session, offer: offer)
                    .gameSheetDetents()
            }
        case .lineConfirmation:
            // Decision 303: a new line's hours and trains, before they are
            // bought; the lines panel shows the line once it is open.
            LineConfirmationCard(session: session) {
                requestOpenLines()
            }
            .gameSheetDetents()
        case .lessonResult:
            if let result = coordinator?.lessonResult {
                LessonResultCard(
                    result: result, language: session.language,
                    next: {
                        coordinator?.lessonResult = nil
                        if let next = result.next { launcher?.startLesson(next) }
                    },
                    again: {
                        coordinator?.lessonResult = nil
                        launcher?.startLesson(Lesson.all[result.lesson - 1])
                    },
                    keepPlaying: {
                        coordinator?.lessonResult = nil
                        session.keepPlaying()
                    },
                    back: launcher?.gameBeforeLesson == nil ? nil : {
                        coordinator?.lessonResult = nil
                        launcher?.returnToGameBeforeLesson()
                    }
                )
                .gameSheetDetents()
            }
        case .scenarioEnd:
            GoalsPanel(
                session: session,
                achievements: launcher?.achievements,
                stamps: launcher?.stationStamps,
                winterEvent: launcher?.winterEvent,
                openingEvent: launcher?.openingEvent
            )
            .gameSheetDetents()
        case .yearEnd:
            YearEndSheet(session: session)
                .gameSheetDetents()
        case .monthEnd:
            MonthlyReportSheet(session: session)
                .gameSheetDetents()
        case .careerGoal:
            // Decision 1072: one-time celebration and credits when the player's
            // optional long-term career goal is reached; closing lets them keep
            // playing and never shows it again.
            CareerGoalCelebrationSheet(session: session)
        case .islandRebuild:
            // Decision 770: real island stations still on two side platforms.
            IslandRebuildListCard(session: session)
                .gameSheetDetents()
        }
    }
}

/// The one-time card about track numbers and routes (decision 201, later;
/// ``RouteHint``): when a line first gets double track, or the line panel's
/// route menus first come into view. Shown on the active ``SheetHost`` over
/// the map or the lines panel only, never over another sheet; seen once, kept
/// on the device.
private struct RouteHintCard: ViewModifier {
    let session: GameSession
    let host: SheetHost
    let ownsSheets: Bool
    let allowsRouteHint: Bool
    let openLines: () -> Void
    @AppStorage(RouteHint.seenKey) private var seen = false
    /// The lines panel's Advanced switch (decision 196, later), opened by
    /// the card's button.
    @AppStorage("linesPanel.showsAdvanced") private var storedShowsAdvanced: Bool?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    // Decision 379: timed for the frame readout.
    func body(content: Content) -> some View { timed(.screenBody) { timedBody(content: content) } }

    @ViewBuilder private func timedBody(content: Content) -> some View {
        content
            // Decision 465: looked for off the main actor.
            .task(id: watchKey) {
                if watchKey != nil { await session.watchRouteHintOffTheMainActor() }
            }
            .alert(
                Text(verbatim: RouteHint.title(in: session.language)),
                isPresented: shown,
                presenting: session.routeHint
            ) { trigger in
                if let show = RouteHint.showButton(trigger, in: session.language) {
                    Button {
                        showRoutes(trigger)
                    } label: {
                        Text(verbatim: show)
                    }
                }
                Button(role: .cancel) {
                    finish()
                } label: {
                    Text(verbatim: RouteHint.dismissButton(in: session.language))
                }
            } message: { trigger in
                Text(verbatim: RouteHint.message(trigger, in: host == .flat2D ? session.world : session.map3DWorld, language: session.language, advancedShown: advancedShown))
            }
    }

    private var watchKey: RouteHintWatch? {
        guard !seen, ownsSheets else { return nil }
        return RouteHintWatch(world: host == .flat2D ? session.world : session.map3DWorld)
    }

    private var shown: Binding<Bool> {
        Binding {
            !seen && ownsSheets && allowsRouteHint && session.routeHint != nil
        } set: { shown in
            if !shown { finish() }
        }
    }

    private var advancedShown: Bool {
        AdvancedDetails.isShown(
            stored: storedShowsAdvanced,
            roomy: horizontalSizeClass == .regular && verticalSizeClass == .regular
        )
    }

    /// The line with the new double track, in the lines panel with its
    /// route menus unfolded.
    private func showRoutes(_ trigger: RouteHint.Trigger) {
        if case .parallelTrack(let line) = trigger {
            storedShowsAdvanced = true
            session.openLine(line)
            openLines()
        }
        finish()
    }

    private func finish() {
        seen = true
        session.dismissRouteHint()
    }
}

/// Decision 204, later: after a passing loop is built, the offer to add its
/// signal station to the lines it lies on (``PassingLoopOffer``); and the
/// one-time card the first time a line's train waits on single track
/// (``PassingLoopHint``), seen once per device.
private struct PassingLoopCards: ViewModifier {
    private struct WatchKey: Equatable {
        let revision: Int
        let waitingTrains: [TrainID]
    }

    let session: GameSession
    let screen: GameScreenState
    @AppStorage(PassingLoopHint.seenKey) private var seen = false

    func body(content: Content) -> some View {
        content
            // Decision 1254: evaluate waiting single-track lines with topology
            // caching off the main actor, gated out while the 3D view is open
            // and automatically cancelled on 3D entry or topology edits.
            .task(id: watchKey) {
                guard watchKey != nil else { return }
                await session.watchPassingLoopHintOffTheMainActor()
            }
            .alert(
                Text(verbatim: PassingLoopOffer.title(in: session.language)),
                isPresented: offerShown,
                presenting: session.passingLoopOffer
            ) { _ in
                Button {
                    session.acceptPassingLoopOffer()
                } label: {
                    Text(verbatim: PassingLoopOffer.addButton(in: session.language))
                }
                Button(role: .cancel) {
                    session.dismissPassingLoopOffer()
                } label: {
                    Text(verbatim: PassingLoopOffer.skipButton(in: session.language))
                }
            } message: { offer in
                Text(verbatim: offer.message(in: session.world, language: session.language))
            }
            .alert(
                Text(verbatim: PassingLoopHint.title(in: session.language)),
                isPresented: hintShown,
                presenting: session.passingLoopHint
            ) { _ in
                Button {
                    seen = true
                    screen.panel = nil
                    session.showPassingLoopTool()
                } label: {
                    Text(verbatim: PassingLoopHint.showButton(in: session.language))
                }
                Button(role: .cancel) {
                    finishHint()
                } label: {
                    Text(verbatim: PassingLoopHint.dismissButton(in: session.language))
                }
            } message: { line in
                Text(verbatim: PassingLoopHint.message(line: line, in: session.world, language: session.language))
            }
    }

    private var watchKey: WatchKey? {
        guard !seen, !screen.showsMap3D,
              session.tutorial == nil,
              session.passingLoopHint == nil,
              session.routeHint == nil,
              session.passingLoopOffer == nil
        else { return nil }
        let waiting = session.trafficOverlay.waits.map(\.train)
        guard !waiting.isEmpty else { return nil }
        return WatchKey(revision: session.commandRevision, waitingTrains: waiting)
    }

    private var offerShown: Binding<Bool> {
        Binding {
            session.passingLoopOffer != nil && screen.panel == nil
        } set: { shown in
            if !shown { session.dismissPassingLoopOffer() }
        }
    }

    private var hintShown: Binding<Bool> {
        Binding {
            !seen && session.passingLoopHint != nil && screen.panel == nil
        } set: { shown in
            if !shown { finishHint() }
        }
    }

    private func finishHint() {
        seen = true
        session.dismissPassingLoopHint()
    }
}

/// Grabber bar on top of a degraded bottom drawer so the player can toggle
/// between half-height (keeping the map above usable) and expanded height
/// without losing panel state (decision 1194).
private struct DrawerGrabber: View {
    @Binding var expanded: Bool
    let language: DisplayLanguage

    var body: some View {
        Button {
            expanded.toggle()
        } label: {
            Capsule()
                .fill(Theme.textSecondary.opacity(0.45))
                .frame(width: 40, height: 5)
                .frame(maxWidth: .infinity)
                .frame(height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onEnded { value in
                    if value.translation.height < -20 { expanded = true }
                    else if value.translation.height > 20 { expanded = false }
                }
        )
        .accessibilityLabel(Text(verbatim: expanded
            ? language.text("Expanded", "已展開")
            : language.text("Collapsed", "已收合")))
        .accessibilityIdentifier("hud.drawerGrabber")
    }
}

/// Over the game while Back to Start writes the autosave (L1-3): takes
/// every touch, and says the game is being saved.
private struct SavingCover: View {
    let language: DisplayLanguage

    var body: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
            HStack(spacing: 8) {
                ProgressView()
                Text(verbatim: language.text("Saving…", "儲存中…"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassBackground(in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("game.savingCover")
        }
        .ignoresSafeArea()
    }
}
