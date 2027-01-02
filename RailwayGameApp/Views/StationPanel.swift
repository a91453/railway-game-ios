import Charts
import GameCore
import GamePresentation
import SwiftUI

/// The selected station's ridership (Stage C2), after the `Ci/`
/// reference's custom ridership panel: what kind of place it serves (the
/// four presets) and the trips it starts a day, its trips by hour as they
/// enter and leave it, copying its demand to another station or to every
/// station of its lines, and, read-only, the trips to and from each other
/// station and its passenger ledger.
///
/// Shown in a sheet that leaves the map usable at half height, so another
/// station can be selected while it is open. Everything shown is read from
/// `session.world` when the view is drawn, and every control calls a
/// `GameSession` method that applies `GameWorld` commands.
struct StationPanel: View {
    let session: GameSession
    /// Closes it (decision 106: shown beside the map, not presented, so
    /// the environment's dismiss would do nothing).
    @Environment(GameScreenState.self) private var screen
    /// Decision 1258: the board's figures and its 3D button in the shared
    /// palette (``AlongTheme``).
    @Environment(\.alongTheme) private var theme
    /// The name being typed for the station, while its rename alert is up.
    @State private var renaming: String?
    /// Whether the demolish confirmation is up.
    @State private var confirmingRemoval = false
    /// The panel removal asking first (UI review 2026-10-28, A): Undo is
    /// emptied by the next tick, and the panel leaves the game running.
    @State private var confirmingPanelRemoval: RemovalConfirmation?
    /// The bus route whose closing is being confirmed (decision 400, 10i-5).
    @State private var closingBusRoute: BusRouteID?
    /// The selected station's trips by hour and by station, worked out off
    /// the main actor (``RidershipKey``): drawn from the world on every
    /// tick, they held the main thread for seconds on a real-world map,
    /// and the panel stopped halfway as it slid in.
    /// Decision 332: with them, who took a scooter or a car instead.
    @State private var ridership: (key: RidershipKey, value: StationRidership, modeShift: ModeShiftSummary?)?
    /// Whether the "arriving soon" board is open (decision 178); kept for
    /// the next station and the next launch.
    @AppStorage("stationBoardExpanded") private var boardExpanded = true
    /// Decision 365: Off plays on the flat map only.
    @AppStorage(Map3DQuality.key) private var map3DQuality: Map3DQuality = .forThisDevice
    /// Decision 847 續: the screen doors chosen for the player's own metro
    /// stations (``Map3DScreenDoors/PlayerDoors``), on this device only.
    @AppStorage(Map3DScreenDoors.PlayerDoors.key) private var playerScreenDoors = ""
    /// Decision 184: whether the searchable list of stations is up, and
    /// what was typed in it.
    @State private var choosingStation = false
    /// Decision 883: the melody workshop, while it is open.
    @State private var workshop: MelodyWorkshopSheet?
    @State private var stationSearch = ListSearch()
    /// Decision 423, second step: whether the "How to Get There" section is
    /// open, the station picked in it and the options worked out for it.
    /// All of it is what the panel shows, never saved; the destination goes
    /// when another station is selected.
    @State private var journeyExpanded = false
    @State private var journeyDestination: StationID?
    @State private var journey: JourneyPlan?
    /// Decision 770: the real island stations' card, opened from here.
    @State private var showsIslandList = false
    /// Decision 1076: the concourse live departure board ("TV mode").
    @State private var showsPIDSBoard = false
    /// Decision 2516: the station cutaway, while it is open.
    @State private var cutaway: StationCutawayOpening?
    @State private var highSpeedBoard: StationDepartureBoardAdvisor?
    /// Decision 1091: off-station feeder-bus intelligence card, computed off
    /// the main actor when the selected station or its bus routes change.
    @AppStorage("stationBusTransferExpanded") private var busTransferExpanded = false
    @State private var busTransferCard: StationBusTransferCard?
    @State private var expandedBusCategories: Set<StationBusTransferCard.Category> = []
    /// The option whose rides are listed (``JourneyPlan/Option/id``).
    @State private var openJourneyOption: String?
    @State private var choosingDestination = false
    @State private var destinationSearch = ListSearch()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Decision 477: the group a jump is still scrolling to, and the wait
    /// for the panel to stop moving before the last scrolls (``settleJump(_:)``).
    @State private var pendingJump: StationPanelGroup?
    @State private var jumpSettling: Task<Void, Never>?
    /// Decision 472: the groups folded by their headings, kept for the next
    /// station and the next launch (``StationPanelFolds``).
    @AppStorage("stationPanelFolded") private var foldedGroups = ""

    /// Decision 911: the page shown over the whole screen, and the
    /// window's width, which decides whether it stands in two columns.
    @State private var stationPage: StationPanelGroup = .operations
    @State private var pageWidth: CGFloat?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var folds: StationPanelFolds {
        StationPanelFolds(stored: foldedGroups)
    }

    var body: some View {
        NavigationStack {
            Group {
                // Decision 911: over the whole screen, in pages; beside
                // the map (a lesson), the one folding list.
                if session.stationPanelCoversScreen, let station = session.selectedStation {
                    PagedBody(host: self, station: station)
                } else {
                    FoldingList(host: self)
                }
            }
            .modifier(PanelBars(host: self))
        }
        .modifier(PanelWatches(host: self))
        .modifier(CutawayCover(screen: screen, language: session.language, cutaway: $cutaway))
    }

    // Decision 2271: a section or a group of modifiers is a type of its own,
    // so this view's type stays shallow: the runtime works a type out by
    // recursion on the main thread's 1 MB of stack.

    private struct PanelBars: ViewModifier {
        let host: StationPanel
        func body(content: Content) -> some View { host.panelBars(content) }
    }

    private struct PanelWatches: ViewModifier {
        let host: StationPanel
        func body(content: Content) -> some View { host.panelWatches(content) }
    }

    /// Decision 2516: the cutaway over the whole screen, the 3D map under it
    /// standing still.
    private struct CutawayCover: ViewModifier {
        let screen: GameScreenState
        let language: DisplayLanguage
        @Binding var cutaway: StationCutawayOpening?

        func body(content: Content) -> some View {
            content
                .fullScreenCover(item: $cutaway) { StationCutawayScreen(opening: $0, language: language) }
                .onChange(of: cutaway != nil) { _, isOpen in screen.showsStationCutaway = isOpen }
                .onDisappear { screen.showsStationCutaway = false }
        }
    }

    private struct PagedBody: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.pagedBody(station) }
    }

    private struct FoldingList: View {
        let host: StationPanel
        var body: some View { host.foldingList }
    }

    private struct BuyLinePart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.buyLineSection(station) }
    }

    private struct DepartureBoardPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.departureBoardSection(station) }
    }

    private struct JourneyPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.journeySection(station) }
    }

    private struct RenamePart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.renameSection(station) }
    }

    private struct OperationPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.operationSection(station) }
    }

    private struct DepotPart: View {
        let host: StationPanel
        var body: some View { host.depotSection }
    }

    private struct TransferPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.transferSection(station) }
    }

    private struct BusTransferPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.busTransferSection(station) }
    }

    private struct PlatformsPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.platformsSection(station) }
    }

    private struct SoundsPart: View {
        let host: StationPanel
        var body: some View { host.soundsSection }
    }

    private struct TripsByHourPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.tripsByHourSection(station) }
    }

    private struct PassengersPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.passengersSection(station) }
    }

    private struct DemandPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.demandSection(station) }
    }

    private struct EventsPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.eventsSection(station) }
    }

    private struct TripsByStationPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.tripsByStationSection(station) }
    }

    private struct RealStationPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.realStationSection(station) }
    }

    private struct CatchmentPopulationPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.catchmentPopulationSection(station) }
    }

    private struct LandPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.landSection(station) }
    }

    private struct RoadPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.roadSection(station) }
    }

    private struct BusPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.busSection(station) }
    }

    private struct FreightPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.freightSection(station) }
    }

    private struct RemovalPart: View {
        let host: StationPanel
        let station: Station
        var body: some View { host.removalSection(station) }
    }

    private func panelBars(_ content: some View) -> some View {
        content
            .panelTitle(session.selectedStation?.name ?? session.language.text("Station", "車站"))
            .hardTopScrollEdge()
            .renameAlert(
                title: session.language.text("Rename Station", "車站更名"),
                name: $renaming,
                language: session.language
            ) { name in
                session.renameSelectedStation(to: name)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    stationMenu
                }
                if session.selectedStation != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showsPIDSBoard = true
                        } label: {
                            Label {
                                Text(verbatim: StationPIDSBoard.openButtonTitle(in: session.language))
                            } icon: {
                                Image(systemName: "tv")
                            }
                        }
                        .accessibilityIdentifier("station.pids.open")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        screen.panel = nil
                    }
                    .accessibilityIdentifier("station.done")
                }
            }
            .safeAreaInset(edge: .bottom) {
                StatusBanner(session: session, announces: false)
            }
    }

    private func panelWatches(_ content: some View) -> some View {
        content
            .fullScreenCover(isPresented: $showsPIDSBoard) {
                if let station = session.selectedStation {
                    StationPIDSBoardView(session: session, stationID: station.id)
                }
            }
            .onAppear(perform: renameIfAsked)
            .onChange(of: screen.renamesStationOnOpen) { _, _ in renameIfAsked() }
            .task(id: RidershipKey(world: session.world, station: session.selectedStationID, active: !screen.showsMap3D)) {
                await workOutRidership()
            }
            .task(id: departureBoardKey) {
                guard let key = departureBoardKey else {
                    highSpeedBoard = nil
                    return
                }
                let board = await StationDepartureBoardAdvisor.snapshot(
                    world: session.world, station: key.station, region: key.region, language: key.language)
                guard !Task.isCancelled, highSpeedBoard != board else { return }
                highSpeedBoard = board
            }
            .task(id: journeyInputs) {
                await workOutJourney()
            }
            .task(id: busTransferKey) {
                await workOutBusTransfers()
            }
            .onChange(of: session.selectedStationID) { _, _ in
                journeyDestination = nil
                journey = nil
                openJourneyOption = nil
                expandedBusCategories = []
            }
    }

    /// Decisions 472 and 477: the one list, its groups folded by their
    /// headings and reached from the toolbar's menu. Beside the map, in a
    /// lesson (decision 746), and with no station selected.
    private var foldingList: some View {
        ScrollViewReader { proxy in
        Form {
            if let station = session.selectedStation {
                // Decision 472 (UI health check N): the sections in
                // four groups, the everyday ones first. The first has
                // no heading, so the panel opens on the same rows as
                // before; the others fold by their headings and are
                // reached from the toolbar's menu.
                ForEach(StationPanelGroup.allCases) { group in
                    if group.isFoldable { groupHeader(group) }
                    if !folds.isFolded(group) {
                        ForEach(group.parts, id: \.self) { part in
                            self.part(part, of: station)
                        }
                    }
                }
            } else {
                Section {
                    Text("Select a station on the map, or choose one above.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        // Decision 376: the button a tutorial step asks for (lesson 8's
        // freight yard, last in the form) is scrolled into view.
        .onChange(of: RevealKey(step: session.tutorial?.step.id, target: session.tutorial?.step.revealsInPanel, station: session.selectedStationID), initial: true) { _, key in
            guard let target = key.target else { return }
            if let group = StationPanelGroup.holding(target), folds.isFolded(group) {
                var unfolded = folds
                unfolded.unfold(group)
                foldedGroups = unfolded.stored
            }
            Task { @MainActor in
                await Task.yield()
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) { proxy.scrollTo(target, anchor: .center) }
            }
        }
        // Decision 477: a map bubble's group (a town short of
        // materials: freight), as the toolbar's menu goes to it.
        .onChange(of: screen.stationFocus, initial: true) { _, focus in
            guard let focus else { return }
            screen.stationFocus = nil
            jump(to: focus, proxy)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { _ in
            if pendingJump != nil { settleJump(proxy) }
        }
        .toolbar {
            if session.selectedStation != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    groupJumpMenu(proxy)
                }
            }
        }
        }
    }

    // MARK: - Pages (decision 911)

    /// What of the game decides the pages' sections.
    private var pageLayout: StationPageLayout {
        StationPageLayout(StationPageLayout.Facts(showsFreight: session.showsFreight))
    }

    /// Decision 911: the panel over the whole screen, a page for each
    /// group, two columns side by side where the window is wide, one of a
    /// readable width in the middle where it is not (or the text is large).
    private func pagedBody(_ station: Station) -> some View {
        let layout = pageLayout
        let page = stationPage
        let columns = layout.columns(of: page)
        return Group {
            if let width = pageWidth, layout.isSplit(page, width: width, accessibilitySize: dynamicTypeSize.isAccessibilitySize) {
                HStack(spacing: 0) {
                    pageForm(columns.leading, of: station, page: page)
                        .accessibilityIdentifier("station.page")
                    pageForm(columns.trailing, of: station, page: page)
                        .accessibilityIdentifier("station.page.trailing")
                }
            } else if let width = pageWidth {
                pageForm(columns.all, of: station, page: page)
                    .accessibilityIdentifier("station.page")
                    .frame(maxWidth: StationPageLayout.oneColumnWidth(in: width))
                    .frame(maxWidth: .infinity)
            } else {
                // Not measured yet: nothing for a frame, rather than one
                // column that turns into two.
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
        .safeAreaInset(edge: .top, spacing: 0) {
            pageBar(layout)
        }
        // Two lists side by side: a bar of the lists' own background hides
        // both under it (as the company's figures and a line's page).
        .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        // Decision 477: a map bubble's group (a town short of materials:
        // freight) opens its page.
        .onChange(of: screen.stationFocus, initial: true) { _, focus in
            guard let focus else { return }
            screen.stationFocus = nil
            stationPage = layout.opening(at: focus)
        }
        // Decision 376: the page of a button a tutorial step asks for.
        .onChange(of: RevealKey(step: session.tutorial?.step.id, target: session.tutorial?.step.revealsInPanel, station: session.selectedStationID), initial: true) { _, key in
            guard let target = key.target, let holding = layout.page(holding: target) else { return }
            stationPage = holding
        }
    }

    /// One column of a page: its sections, in order. Another station or
    /// another page starts at the top.
    private func pageForm(_ parts: [StationPanelPart], of station: Station, page: StationPanelGroup) -> some View {
        Form {
            ForEach(parts, id: \.self) { part in
                self.part(part, of: station)
            }
        }
        .id(PageID(station: station.id, page: page))
        .hardTopScrollEdge()
    }

    private struct PageID: Hashable {
        let station: StationID
        let page: StationPanelGroup
    }

    /// Over every page, the control that picks it.
    private func pageBar(_ layout: StationPageLayout) -> some View {
        let language = session.language
        return Picker(selection: $stationPage) {
            ForEach(layout.pages) { page in
                Text(verbatim: page.pageTitle(in: language)).tag(page)
            }
        } label: {
            Text(verbatim: language.text("Page", "分頁"))
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 520)
        .accessibilityIdentifier("station.pages")
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    /// What decides the tutorial's button to scroll to: the step, and the
    /// station shown.
    private struct RevealKey: Equatable {
        let step: String?
        let target: TutorialTarget?
        let station: StationID?
    }

    // MARK: - Groups (decision 472)

    /// The section `part` of the panel, for `station`.
    @ViewBuilder
    private func part(_ part: StationPanelPart, of station: Station) -> some View {
        switch part {
        // Decision 336: a real line on sale through here, above everything else.
        case .buyLine: BuyLinePart(host: self, station: station)
        // Decision 224: the platforms and the weather, first.
        case .operations:
            StationOperationsSection(session: session, station: station.id)
            // Decision 2516: only the station that has a cutaway of its own.
            StationCutawaySection(session: session, station: station) { cutaway = $0 }
            // Decision 1344: how long the busiest door holds a train, and
            // what a wider platform or two sides would save.
            if !station.isDepot {
                StationDwellLabSection(session: session, station: station.id)
                    .id(station.id)
            }
        case .departureBoard:
            DepartureBoardPart(host: self, station: station)
            if let board = highSpeedBoard, board.station == station.id, station.operationMode != .closed {
                StationHighSpeedBoard(board: board).id(station.id)
            }
        case .journey: JourneyPart(host: self, station: station)
        case .rename: RenamePart(host: self, station: station)
        case .operationMode: OperationPart(host: self, station: station)
        case .depot: DepotPart(host: self)
        case .transfer:
            TransferPart(host: self, station: station)
            BusTransferPart(host: self, station: station)
        case .platforms: PlatformsPart(host: self, station: station)
        case .sounds: SoundsPart(host: self)
        case .tripsByHour: TripsByHourPart(host: self, station: station)
        case .passengers: PassengersPart(host: self, station: station)
        // Decision 506: room for more to wait, once busy enough.
        case .expansion: StationExpansionSection(session: session, station: station.id)
        case .demand: DemandPart(host: self, station: station)
        case .events: EventsPart(host: self, station: station)
        case .tripsByStation: TripsByStationPart(host: self, station: station)
        // Decision 222: the station's shops.
        case .commerce: StationCommerceSection(session: session, station: station.id)
        case .realStation: RealStationPart(host: self, station: station)
        case .catchment: CatchmentPopulationPart(host: self, station: station)
        case .land: LandPart(host: self, station: station)
        case .road: RoadPart(host: self, station: station)
        case .bus: BusPart(host: self, station: station)
        case .freight: FreightPart(host: self, station: station)
        case .removal: RemovalPart(host: self, station: station)
        }
    }

    /// The toolbar's menu of the folding groups: each unfolds its group
    /// and scrolls to its heading.
    private func groupJumpMenu(_ proxy: ScrollViewProxy) -> some View {
        let language = session.language
        return Menu {
            ForEach(StationPanelGroup.allCases.filter(\.isFoldable)) { group in
                Button {
                    jump(to: group, proxy)
                } label: {
                    Label {
                        Text(verbatim: group.title(in: language))
                    } icon: {
                        Image(systemName: group.systemImage)
                    }
                }
                .accessibilityIdentifier("station.jump.\(group.rawValue)")
            }
        } label: {
            Label {
                Text(verbatim: language.text("Go to…", "跳到…"))
            } icon: {
                Image(systemName: "list.bullet")
            }
        }
        .accessibilityIdentifier("station.jump")
    }

    /// A group's heading: its name, and a chevron that folds or unfolds it.
    private func groupHeader(_ group: StationPanelGroup) -> some View {
        let language = session.language
        let folded = folds.isFolded(group)
        return Section {
            Button {
                var changed = folds
                changed.toggle(group)
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    foldedGroups = changed.stored
                }
            } label: {
                HStack {
                    Label {
                        Text(verbatim: group.title(in: language))
                    } icon: {
                        Image(systemName: group.systemImage)
                            .foregroundStyle(Theme.primary)
                    }
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .rotationEffect(.degrees(folded ? -90 : 0))
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(Text(verbatim: folded ? language.text("Folded", "已收合") : language.text("Unfolded", "已展開")))
            .accessibilityHint(Text(verbatim: folded ? language.text("Shows its sections.", "顯示這一組。") : language.text("Hides its sections.", "收起這一組。")))
            .accessibilityIdentifier("station.group.\(group.rawValue)")
            .listRowBackground(Color.clear)
            .id(group)
        }
    }

    /// Unfolds `group` and scrolls to its heading.
    private func jump(to group: StationPanelGroup, _ proxy: ScrollViewProxy) {
        var changed = folds
        changed.unfold(group)
        foldedGroups = changed.stored
        pendingJump = group
        Task { @MainActor in
            await Task.yield()
            withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) { proxy.scrollTo(group, anchor: .top) }
        }
        settleJump(proxy)
    }

    /// Scrolls to ``pendingJump`` again once the panel has stopped moving.
    /// The form places the rows it has not drawn yet by an estimate, so a
    /// scroll to a group far down, as the panel opens, stops short: the
    /// Freight heading mid-panel and its materials row off screen (full
    /// lane runs 40842224823, 40865620118, 40866617267), or the panel at
    /// Road, a group above it (run 40889151223). A second scroll a fixed
    /// time later was not enough: on a slow runner the panel took some ten
    /// seconds to slide in and every scroll was made before it was in
    /// place (run 40891750884; the recordings show each). So each move of
    /// the panel starts the wait again, and only then three scrolls at once
    /// (no animation), each landing closer as it draws the rows it reaches;
    /// one already there does not move.
    private func settleJump(_ proxy: ScrollViewProxy) {
        jumpSettling?.cancel()
        jumpSettling = Task { @MainActor in
            try? await Task.sleep(for: .seconds(MotionRule.cardIn.seconds))
            for _ in 0..<3 {
                guard !Task.isCancelled, let group = pendingJump else { return }
                var settle = Transaction()
                settle.disablesAnimations = true
                withTransaction(settle) { proxy.scrollTo(group, anchor: .top) }
                try? await Task.sleep(for: .seconds(MotionRule.change.seconds))
            }
            guard !Task.isCancelled else { return }
            pendingJump = nil
        }
    }

    private func renameSection(_ station: Station) -> some View {
        Section {
            Button {
                renaming = station.name
            } label: {
                Label {
                    Text(verbatim: session.language.text("Rename Station", "車站更名"))
                } icon: {
                    Image(systemName: "pencil")
                }
            }
            .accessibilityIdentifier("station.rename")
        }
    }

    /// Puts up the rename alert when the station tag's pencil opened the
    /// panel (``GameScreenState/renamesStationOnOpen``).
    private func renameIfAsked() {
        guard screen.renamesStationOnOpen else { return }
        screen.renamesStationOnOpen = false
        if let station = session.selectedStation {
            renaming = station.name
        }
    }

    /// Works out the selected station's ridership for the world as it is,
    /// off the main actor; kept until what it depends on changes.
    /// Decision 1250: skips work while the 3D cover is open, shares one
    /// `DailyDemandContext` between ridership and mode-shift queries, and
    /// forwards task cancellation to the detached worker.
    private func workOutRidership() async {
        let key = RidershipKey(world: session.world, station: session.selectedStationID, active: !screen.showsMap3D)
        guard key.active, let id = key.station else { return }
        let world = session.world
        let task = Task.detached(priority: .userInitiated) { () -> (StationRidership, ModeShiftSummary?)? in
            guard let context = world.dailyDemandContext(shouldContinue: { !Task.isCancelled }) else { return nil }
            guard let value = world.stationRidership(of: id, context: context, shouldContinue: { !Task.isCancelled }) else {
                return nil
            }
            let modeShift = world.stationModeShift(of: id, context: context, shouldContinue: { !Task.isCancelled })
            guard !Task.isCancelled else { return nil }
            return (value, modeShift)
        }
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard !Task.isCancelled, let (value, modeShift) = result else { return }
        ridership = (key, value, modeShift)
    }

    private struct DepartureBoardKey: Equatable {
        let station: StationID
        let region: RegionID?
        let language: DisplayLanguage
        let revision: Int
        let minute: Int64
    }

    private var departureBoardKey: DepartureBoardKey? {
        guard !screen.showsMap3D, !showsPIDSBoard,
              !session.stationPanelCoversScreen || stationPage == .operations,
              let id = session.selectedStationID else { return nil }
        let region = session.overseasCity?.regionID
        guard StationDepartureBoardAdvisor.mayApply(world: session.world, station: id, region: region) else {
            return nil
        }
        return DepartureBoardKey(station: id, region: region, language: session.language,
                                 revision: session.commandRevision, minute: session.world.clock.now.minute)
    }

    /// Decision 178: the trains due at the station, a direction at a time,
    /// soonest first (``DepartureBoard``, the `Railway/` site's board):
    /// the line's colour, the train, where it goes, and in how many minutes
    /// (or "Arriving" under one, "Boarding" at the platform); a late train
    /// carries "N min late" from its lateness, a fast train that does not
    /// call "Passes", and a fixed-timetable line's runs not yet sent out
    /// are listed at their timetable's time. Read from the world on every
    /// tick; collapsible. Decision 354: a platform at a time, each with its
    /// trains due within 15 minutes or, when none is, its next one at its
    /// time; a train whose platform is not known yet under the way it goes.
    private func departureBoardSection(_ station: Station) -> some View {
        let language = session.language
        let board = DepartureBoard(world: session.world, station: station.id)
        // Decision 334: a train calling here opens the 3D map at its
        // platform; not in the tutorial or with 3D off, as the map's 3D button.
        let shows3D = session.tutorial == nil && map3DQuality.shows3D && !session.world.trackPlatforms(of: station.id).isEmpty
        return Section {
            DisclosureGroup(isExpanded: $boardExpanded) {
                if board.isEmpty {
                    Text(verbatim: language.text("No train is due in the next three hours.", "未來三小時沒有列車進站。"))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(board.byPlatform(in: session.world)) { group in
                    Text(verbatim: group.title(in: language, world: session.world))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                    if let note = group.noteText(in: language) {
                        Text(verbatim: note)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    ForEach(group.rows) { row in
                        if shows3D, let train = row.train, !row.passes {
                            departureRow(row, language: language, opens3D: true)
                                .contentShape(Rectangle())
                                .onTapGesture { showInThreeD(train, at: board.station) }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityHint(Text(verbatim: language.text("Shows the train at its platform in 3D.", "在 3D 看這班車停的月台。")))
                                .accessibilityAction { showInThreeD(train, at: board.station) }
                        } else {
                            departureRow(row, language: language)
                        }
                    }
                }
            } label: {
                Label {
                    Text(verbatim: language.text("Arriving Soon", "即將進站"))
                } icon: {
                    Image(systemName: "clock")
                }
            }
            .accessibilityIdentifier("station.board")
            // Decision 1258: the board's one main action, in the gold kept
            // for main actions: the soonest train calling here, in 3D at
            // its platform (what a tap on its row does).
            if shows3D, let train = board.nextCalling?.train {
                AlongActionButton(
                    language.text("Watch the next train in 3D", "在 3D 看下一班車"),
                    systemImage: "view.3d",
                    style: .gold,
                    expands: true
                ) {
                    showInThreeD(train, at: board.station)
                }
                .accessibilityHint(Text(verbatim: language.text("Shows the train at its platform in 3D.", "在 3D 看這班車停的月台。")))
                .accessibilityIdentifier("station.board.next3D")
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
            Button {
                showsPIDSBoard = true
            } label: {
                Label {
                    Text(verbatim: StationPIDSBoard.openButtonTitle(in: language))
                } icon: {
                    Image(systemName: "tv")
                        .foregroundStyle(Theme.primary)
                }
            }
            .accessibilityIdentifier("station.board.openPIDS")
        }
    }

    // MARK: - How to get there

    /// What decides the journey options: nothing while the section is shut
    /// or no destination is picked, so a station panel nobody asks anything
    /// of works out nothing.
    private var journeyInputs: JourneyPlan.Inputs? {
        guard journeyExpanded, let from = session.selectedStationID, let to = journeyDestination else { return nil }
        return JourneyPlan.Inputs(world: session.world, from: from, to: to)
    }

    /// Works out the options for the picked destination off the main actor
    /// (GameCore builds the timetable graph for every query), kept until
    /// ``journeyInputs`` changes.
    private func workOutJourney() async {
        guard journeyExpanded, let from = session.selectedStationID, let to = journeyDestination else { return }
        let world = session.world
        let plan = await Task.detached(priority: .userInitiated) {
            JourneyPlan(world: world, from: from, to: to)
        }.value
        guard !Task.isCancelled else { return }
        journey = plan
    }

    /// Decision 423, second step: how to ride from this station to another
    /// (``JourneyPlan``, the routes and fares the passengers get): pick the
    /// station, read up to three ways with their lines, minutes and fare, and
    /// open one for its rides. Shut until asked.
    private func journeySection(_ station: Station) -> some View {
        let language = session.language
        let destination = journeyDestination.flatMap { session.world.station(id: $0) }
        return Section {
            DisclosureGroup(isExpanded: $journeyExpanded) {
                Button {
                    destinationSearch = ListSearch()
                    choosingDestination = true
                } label: {
                    let destinationLayout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                        : AnyLayout(HStackLayout(spacing: 4))
                    HStack {
                        destinationLayout {
                            Text(verbatim: language.text("Destination", "目的地"))
                                .foregroundStyle(Theme.textPrimary)
                            if !dynamicTypeSize.isAccessibilitySize {
                                Spacer(minLength: 0)
                            }
                            // Decision 2597: middle truncation preserves start and terminal suffix
                            // on long station names; accessibility sizes stack onto two lines.
                            Text(verbatim: destination?.name ?? language.text("Choose a station", "選擇車站"))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                                .minimumScaleFactor(0.85)
                                .truncationMode(.middle)
                        }
                        if dynamicTypeSize.isAccessibilitySize {
                            Spacer(minLength: 8)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityIdentifier("journey.destination")
                .sheet(isPresented: $choosingDestination) {
                    destinationChooser(from: station)
                        .coversTheMap(session)
                }
                if let destination {
                    journeyResults(from: station, to: destination, language: language)
                }
            } label: {
                Label {
                    Text(verbatim: language.text("How to Get There", "怎麼搭"))
                } icon: {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond")
                }
            }
            .accessibilityIdentifier("journey.section")
        }
    }

    /// The options, or the sentence for why there are none, or that they are
    /// being looked for.
    @ViewBuilder
    private func journeyResults(from station: Station, to destination: Station, language: DisplayLanguage) -> some View {
        if let plan = journey, plan.origin == station.id, plan.destination == destination.id {
            if let message = plan.message(in: language) {
                Text(verbatim: message)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("journey.message")
            }
            ForEach(Array(plan.options.enumerated()), id: \.element.id) { index, option in
                journeyOptionRow(option, index: index, language: language)
            }
        } else {
            Text(verbatim: JourneyPlan.findingText(in: language))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("journey.finding")
        }
    }

    /// One way to make the journey, how it feels, and its rides when
    /// tapped; a ride that starts with a walk says so first.
    private func journeyOptionRow(_ option: JourneyPlan.Option, index: Int, language: DisplayLanguage) -> some View {
        let rows = option.rows(in: language)
        let isOpen = openJourneyOption == option.id
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    openJourneyOption = isOpen ? nil : option.id
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: rows.headline)
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(verbatim: rows.lines)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                    Text(verbatim: rows.breakdown)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: rows.spoken))
            .accessibilityValue(Text(verbatim: isOpen ? language.text("Expanded", "已展開") : language.text("Collapsed", "已收合")))
            .accessibilityHint(Text(verbatim: language.text("Shows or hides each ride.", "顯示或隱藏每一段。")))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("journey.option.\(index)")
            // Keep the summary outside the button's combined VoiceOver label.
            if let summary = option.perceivedSummaryText(in: language), !summary.isEmpty {
                Text(verbatim: summary)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("station.journey.perceived")
            }
            if isOpen {
                ForEach(rows.legs) { leg in
                    VStack(alignment: .leading, spacing: 2) {
                        if let walk = leg.walkText {
                            Label {
                                Text(verbatim: walk)
                            } icon: {
                                Image(systemName: "figure.walk")
                            }
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                        }
                        Text(verbatim: leg.text)
                            .font(.footnote)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("journey.option.\(index).leg")
                }
            }
        }
    }

    /// Every other station by name, past ``ListSearchField/minimumRows`` with
    /// a search field; picking one closes the list. Drawn from the names
    /// alone (``TickStable``), so the game's ticks leave it as it is.
    private func destinationChooser(from station: Station) -> some View {
        let language = session.language
        let all = JourneyPlan.destinations(among: session.stationMenuChoices, from: station.id)
        let current = journeyDestination
        return NavigationStack {
            TickStable(StableKey(all, destinationSearch, current)) {
                let shown = JourneyPlan.destinations(among: all, from: station.id, matching: destinationSearch)
                List {
                    if all.count >= ListSearchField.minimumRows {
                        ListSearchField(search: $destinationSearch, prompt: language.text("Search stations", "搜尋車站"),
                                        identifier: "journey.destination.search", language: language)
                    }
                    if shown.isEmpty {
                        ListSearchEmpty(text: language.text("No station matches.", "沒有符合的車站。"))
                    }
                    ForEach(shown) { choice in
                        Button {
                            if choice.id != journeyDestination {
                                journey = nil
                                openJourneyOption = nil
                            }
                            journeyDestination = choice.id
                            choosingDestination = false
                        } label: {
                            HStack {
                                Text(verbatim: choice.title)
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer(minLength: 8)
                                if choice.id == current {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Theme.primary)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .accessibilityAddTraits(choice.id == current ? .isSelected : [])
                        .accessibilityIdentifier("journey.destination.\(choice.id.rawValue)")
                    }
                }
            }
            .navigationTitle(Text(verbatim: language.text("Choose a Destination", "選擇目的地")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        choosingDestination = false
                    } label: {
                        Text(verbatim: language.text("Cancel", "取消"))
                    }
                }
            }
        }
        .gameSheetDetents()
    }

    /// Decision 334: the 3D map over the platform train `train` stops at
    /// at `station`, flying there with the train ringed; following stops.
    private func showInThreeD(_ train: TrainID, at station: StationID) {
        let departure = Map3DNextDeparture(train: train, station: station, in: session.world)
        guard let opening = departure.opening(in: session.world) else { return }
        if session.isFollowingVehicle { session.stopFollowingTrain() }
        screen.map3DHandoff = nil
        screen.map3DOpenedAt = opening
        screen.map3DDeparture = departure
        screen.showsMap3D = true
    }

    /// A train on the board in two lines (TestFlight, the station card on
    /// a phone held sideways: in one line the capsule and the minutes left
    /// the train's name and its time a character or two wide, "區間／車",
    /// "1／2:／5／5"): the badge, the train and in how many minutes on the
    /// first; the time it is due and how it stands on the second. The
    /// time, the minutes and the capsule never break; where the line is
    /// short the capsule keeps only its symbol, then gives way, and the
    /// line and the way it goes take a second line before they are cut
    /// short.
    /// `opens3D`: a tap shows it in 3D (decision 334), marked with the 3D
    /// map's glyph after its minutes.
    private func departureRow(_ row: DepartureBoard.Row, language: DisplayLanguage, opens3D: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // Decision 216: the line's badge.
            LineCodeBadge(code: LineBadge.codes(for: session.world.lines)[row.line] ?? "", color: Palette.lineColor(row.line, custom: row.color, among: session.world.lines), size: .small)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: row.trainName.isEmpty ? row.lineName : row.trainName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    // Decision 1258: the minutes in the palette's status
                    // colours: at the platform green, late orange (the
                    // capsule beside the time says it in words).
                    Text(verbatim: row.awayText(in: language))
                        .font(theme.typography.metricValue)
                        .foregroundStyle(row.isBoarding ? theme.colors.statusGreen : row.status.isLate ? theme.colors.statusOrange : theme.colors.textPrimary)
                        .fixedSize()
                        .accessibilityIdentifier("station.board.row.away")
                    if opens3D {
                        Image("Glyph3DMap")
                            .resizable()
                            .renderingMode(.template)
                            .frame(width: 14, height: 14)
                            .foregroundStyle(Theme.textSecondary)
                            .accessibilityHidden(true)
                    }
                }
                // Decision 223: the time it is due, the timetable's struck
                // through when late.
                HStack(spacing: 4) {
                    LateTimeText(scheduled: row.replacedTimeText ?? row.expected.clockText,
                                 expected: row.replacedTimeText == nil ? nil : row.expected.clockText)
                        .fixedSize()
                        .accessibilityIdentifier("station.board.row.time")
                    // The capsule says how it stands in words (decision
                    // 223); a train at the platform says so in the minutes.
                    if !row.isBoarding {
                        ViewThatFits(in: .horizontal) {
                            TrainStatusCapsule(row: row, language: language)
                            TrainStatusCapsule(row: row, language: language, symbolOnly: true)
                            Color.clear.frame(width: 0, height: 0)
                        }
                        .layoutPriority(1)
                    }
                    // Two lines where the line's name is long: on a phone's
                    // side panel "High Speed Rail, nine stops · to Nangang"
                    // lost its way after a word.
                    Text(verbatim: departureDetail(row, language: language))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption.monospacedDigit())
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("station.board.row")
    }

    /// "Line 1 · to East", "Line 1 · ends here" or the line alone.
    private func departureDetail(_ row: DepartureBoard.Row, language: DisplayLanguage) -> String {
        let destination = session.world.station(id: row.destination)?.name ?? ""
        if row.endsHere { return row.lineName + " · " + language.text("ends here", "終點到達") }
        return row.lineName + " · " + language.text("to \(destination)", "往 \(destination)")
    }

    /// How the station is run (Phase 5F, the reference's `operationMode`):
    /// normal, flow control or closed, through
    /// `GameSession.setSelectedStationOperationMode(_:)`.
    @ViewBuilder
    private func operationSection(_ station: Station) -> some View {
        if let signal = session.world.station(id: station.id)?.signalNote(in: session.language) {
            // Decision 1153: a signal station takes no passengers.
            Section {
                LabeledContent {
                    Text(verbatim: signal.title)
                } label: {
                    Text(verbatim: session.language.text("Operation", "營運狀態"))
                }
                .accessibilityIdentifier("station.signal")
            } footer: {
                Text(verbatim: signal.detail)
            }
        } else {
            modeSection(station)
        }
    }

    private func modeSection(_ station: Station) -> some View {
        let mode = session.world.station(id: station.id)?.operationMode ?? .normalFlow
        return Section {
            Picker(selection: Binding(
                get: { mode },
                set: { session.setSelectedStationOperationMode($0) }
            )) {
                ForEach(StationOperationMode.allCases, id: \.self) { mode in
                    Text(verbatim: mode.title(in: session.language)).tag(mode)
                }
            } label: {
                Text(verbatim: session.language.text("Operation", "營運狀態"))
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("station.operation")
        } footer: {
            Text(verbatim: mode.detail(in: session.language))
        }
    }

    /// Decision 866: the arrival chime and the departure melody the
    /// station plays, picked from menus; each pick plays once
    /// (`GameSession.setSelectedStationChime(_:)`,
    /// `setSelectedStationDepartureMelody(_:)`). Not at a depot.
    @ViewBuilder private var soundsSection: some View {
        if let sounds = session.selectedStationSounds {
            let language = session.language
            Section {
                HStack(spacing: 4) {
                    Picker(selection: Binding(
                        get: { sounds.chime },
                        set: { session.setSelectedStationChime($0) }
                    )) {
                        Text(verbatim: sounds.chimeTitle(nil, in: language)).tag(StationChime?.none)
                        ForEach(StationChime.allCases, id: \.self) { chime in
                            Text(verbatim: sounds.chimeTitle(chime, in: language)).tag(StationChime?.some(chime))
                        }
                    } label: {
                        Label {
                            Text(verbatim: language.text("Arrival bell", "到站鈴"))
                        } icon: {
                            Image(systemName: "bell")
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("station.chime")
                    soundPreviewButton(language.text("Play the arrival bell", "試聽到站鈴"), identifier: "station.chime.play") {
                        session.previewSelectedStationChime()
                    }
                }
                HStack(spacing: 4) {
                    Picker(selection: Binding(
                        get: { sounds.melodyPick },
                        set: { session.setSelectedStationMelody($0) }
                    )) {
                        ForEach(sounds.melodyPicks, id: \.self) { pick in
                            Text(verbatim: sounds.melodyTitle(pick, in: language)).tag(pick)
                        }
                    } label: {
                        Label {
                            Text(verbatim: language.text("Departure melody", "發車旋律"))
                        } icon: {
                            Image(systemName: "music.note")
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("station.departureMelody")
                    soundPreviewButton(language.text("Play the departure melody", "試聽發車旋律"), identifier: "station.departureMelody.play") {
                        session.previewSelectedStationMelody()
                    }
                }
                // Decision 883: write a melody for this station, or
                // rewrite the one it plays.
                if case .player(let id) = sounds.melodyPick, let melody = session.world.playerMelody(id: id) {
                    Button {
                        openWorkshop(MelodyDraft(editing: melody))
                    } label: {
                        Label {
                            Text(verbatim: language.text("Edit \(melody.name)", "編輯「\(melody.name)」"))
                        } icon: {
                            Image(systemName: "pencil")
                        }
                    }
                    .accessibilityIdentifier("station.editMelody")
                }
                Button {
                    openWorkshop(MelodyDraft(newIn: session.world, language: language))
                } label: {
                    Label {
                        Text(verbatim: language.text("Write a melody…", "自己寫一段旋律…"))
                    } icon: {
                        Image(systemName: "pianokeys")
                    }
                }
                .disabled(sounds.playerMelodies.count >= PlayerMelody.maximumMelodies)
                .accessibilityIdentifier("station.writeMelody")
                Button {
                    openWorkshop(MelodyDraft(newIn: session.world, language: language), tab: .library)
                } label: {
                    Label {
                        Text(verbatim: MelodyWorkshopHubText.openHubButtonTitle(in: language))
                    } icon: {
                        Image(systemName: "music.note.house")
                    }
                }
                .accessibilityIdentifier("station.soundHub")
                .sheet(item: $workshop) { sheet in
                    MelodyWorkshopView(
                        session: session,
                        draft: sheet.draft,
                        initialTab: sheet.initialTab,
                        lineID: sheet.lineID
                    )
                    .coversTheMap(session)
                }
            } header: {
                Text(verbatim: language.text("Station Sounds", "車站鈴聲"))
            } footer: {
                Text(verbatim: StationSoundsChoice.note(in: language))
            }
        }
    }

    /// Decision 883 (later): the play button beside a sound's picker, which plays
    /// what the station is set to once more.
    private func soundPreviewButton(_ title: String, identifier: String, play: @escaping () -> Void) -> some View {
        Button(action: play) {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: "play.circle.fill")
            }
            .labelStyle(.iconOnly)
            .font(.title2)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        // Its own press, not the row's (the picker's menu).
        .buttonStyle(.borderless)
        .accessibilityIdentifier(identifier)
    }

    /// Decision 883 + 1195: opens the melody workshop or sound hub on `tab`.
    private func openWorkshop(_ draft: MelodyDraft, tab: MelodyWorkshopHubText.Tab = .compose) {
        workshop = MelodyWorkshopSheet(id: (workshop?.id ?? 0) + 1, draft: draft, initialTab: tab)
    }

    /// Decision 214: make the station a depot (decision 209), or an
    /// ordinary one again, through `GameSession.setSelectedStationDepot(_:)`;
    /// off limits, with why, while a line stops here or keeps its trains
    /// here.
    @ViewBuilder private var depotSection: some View {
        if let depot = session.selectedStationDepotSwitch {
            Section {
                Button {
                    session.setSelectedStationDepot(!depot.isDepot)
                } label: {
                    Label {
                        Text(verbatim: depot.title(in: session.language))
                    } icon: {
                        Image("MapGlyphDepot").renderingMode(.template)
                    }
                }
                .disabled(depot.problem != nil)
                .accessibilityIdentifier("station.depot")
            } footer: {
                Text(verbatim: depot.problem ?? StationDepotSwitch.note(in: session.language))
            }
        }
    }

    /// The station's transfer group (decision 81, MapBuilder's
    /// interchanges): the stations passengers walk to from here however far
    /// apart, a menu of the nearest stations to link it with, and leaving
    /// the group.
    private func transferSection(_ station: Station) -> some View {
        let language = session.language
        let group = session.world.transferGroupText(of: station.id)
        // Decision 912: how long a change between each two lines here
        // takes, by the platforms they stop at.
        let changes = StationTransfers(world: session.world, station: station.id)
        return Section {
            ForEach(changes.pairs) { pair in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: pair.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(verbatim: pair.text(in: language))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("station.lineChange.\(pair.first.rawValue).\(pair.second.rawValue)")
            }
            // Decision 912 續: the stations passengers walk to from here to
            // change trains, and the lines there.
            ForEach(changes.walks) { walk in
                Label {
                    Text(verbatim: walk.text(in: language))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                } icon: {
                    Image(systemName: "figure.walk")
                }
                .accessibilityIdentifier("station.walkTransfer.\(walk.station.rawValue)")
            }
            if let group {
                Label {
                    Text(verbatim: group)
                } icon: {
                    Image(systemName: "arrow.triangle.swap")
                }
                .accessibilityIdentifier("station.transferGroup")
            }
            // TestFlight 54.1: built from the stations' names alone, so a
            // running game's ticks leave the open menu alone.
            TransferLinkMenu(session: session, choices: session.transferMenuChoices(for: station.id), language: language)
                .equatable()
            if group != nil {
                Button(role: .destructive) {
                    confirmingPanelRemoval = .leaveTransferGroup
                } label: {
                    Text(verbatim: language.text("Leave Transfer Group", "離開轉乘群組"))
                }
                .accessibilityIdentifier("station.unlinkTransfer")
                .removalConfirmation(.leaveTransferGroup, isPresented: confirming(.leaveTransferGroup), language: language) {
                    session.unlinkSelectedStationTransfer()
                }
            }
        } header: {
            Text(verbatim: language.text("Transfers", "轉乘"))
        } footer: {
            Text(verbatim: language.text(
                "Changing lines here is quickest across one island platform. Pick each line's platforms on its page. Passengers walk between the stations of a group to change trains, however far apart, at 5 km/h. Without one they walk only to stations under 450 m away.",
                "在這站換線，同一座島式月台對面換最快；每條線停哪座月台在路線頁挑。同一轉乘群組的車站之間，乘客不論距離都會以時速 5 公里步行轉乘；沒有群組時只會走到 450 公尺內的車站。"
            ))
        }
    }

    // MARK: - Off-Station Bus Feeders (decision 1091)

    private struct BusTransferKey: Equatable {
        let stationID: StationID?
        let busRoutes: [BusRoute]
        let coachStopCount: Int
        let language: DisplayLanguage
    }

    private var busTransferKey: BusTransferKey {
        BusTransferKey(
            stationID: session.selectedStationID,
            busRoutes: session.world.busRoutes,
            coachStopCount: session.world.coachStops.count,
            language: session.language
        )
    }

    /// Decision 1091: builds the off-station feeder-bus card off the main
    /// actor so scanning real city bus and coach files never hitches the UI.
    private func workOutBusTransfers() async {
        guard let stationID = session.selectedStationID else {
            busTransferCard = nil
            return
        }
        let world = session.world
        let realBuses = session.realBuses
        let language = session.language
        let card = await Task.detached(priority: .userInitiated) {
            let coaches = StationBusTransferCoachCache.shared.coachesIfNeeded(for: world)
            return StationBusTransferCard.build(
                world: world,
                stationID: stationID,
                realBuses: realBuses,
                realCoaches: coaches,
                in: language
            )
        }.value
        guard !Task.isCancelled, session.selectedStationID == stationID else { return }
        busTransferCard = card
    }

    @ViewBuilder
    private func busTransferSection(_ station: Station) -> some View {
        if let card = busTransferCard, card.stationID == station.id, !card.isEmpty {
            let language = session.language
            Section {
                Button {
                    withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                        busTransferExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(verbatim: card.overallTier.badgeText(in: language))
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .foregroundStyle(busTransferTierColor(card.overallTier))
                                    .background(busTransferTierColor(card.overallTier).opacity(0.14), in: Capsule())
                                Text(verbatim: card.summaryText(in: language))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Theme.textPrimary)
                            }
                        }
                        Spacer(minLength: 8)
                        Image(systemName: busTransferExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(Text(verbatim: busTransferExpanded ? language.text("Expanded", "已展開") : language.text("Collapsed", "已收合")))
                .accessibilityIdentifier("station.busTransfer.toggle")

                if busTransferExpanded {
                    ForEach(card.groups) { group in
                        busTransferGroupRows(group, language: language)
                    }
                }
            } header: {
                Text(verbatim: StationBusTransferCard.sectionTitle(in: language))
            } footer: {
                if busTransferExpanded {
                    Text(verbatim: StationBusTransferCard.footerText(in: language))
                }
            }
        }
    }

    @ViewBuilder
    private func busTransferGroupRows(_ group: StationBusTransferCard.Group, language: DisplayLanguage) -> some View {
        let isCategoryExpanded = expandedBusCategories.contains(group.category)
        let limit = StationBusTransferCard.defaultCategoryPreviewLimit
        let visibleStops = isCategoryExpanded ? group.stops : Array(group.stops.prefix(limit))
        let remaining = max(0, group.stops.count - limit)

        Label {
            Text(verbatim: group.category.title(in: language))
                .font(.caption.weight(.semibold))
                .foregroundStyle(busTransferCategoryColor(group.category))
        } icon: {
            Image(systemName: group.category.systemImage)
                .font(.caption)
                .foregroundStyle(busTransferCategoryColor(group.category))
        }
        .accessibilityIdentifier("station.busTransfer.group.\(group.category.rawValue)")

        ForEach(visibleStops) { stop in
            busTransferStopRow(stop, language: language)
        }

        if remaining > 0 {
            Button {
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    if isCategoryExpanded {
                        expandedBusCategories.remove(group.category)
                    } else {
                        expandedBusCategories.insert(group.category)
                    }
                }
            } label: {
                Text(verbatim: isCategoryExpanded
                     ? StationBusTransferCard.showLessText(in: language)
                     : StationBusTransferCard.showMoreText(remaining: remaining, in: language))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.primary)
            }
            .accessibilityIdentifier("station.busTransfer.more.\(group.category.rawValue)")
        }
    }

    private func busTransferStopRow(_ stop: StationBusTransferCard.Stop, language: DisplayLanguage) -> some View {
        let accent = busTransferCategoryColor(stop.category)
        return Button {
            screen.panel = nil
            session.lookAt(stop.point)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: stop.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    HStack(spacing: 3) {
                        Image(systemName: "location.fill")
                            .font(.caption2)
                            .accessibilityHidden(true)
                        Text(verbatim: stop.distanceText(in: language))
                            .font(.caption.monospacedDigit())
                    }
                    .foregroundStyle(Theme.primary)
                }

                if !stop.visibleRoutes.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(stop.visibleRoutes) { badge in
                                Text(verbatim: badge.label)
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                            if stop.hiddenRouteCount > 0 {
                                Text(verbatim: "+\(stop.hiddenRouteCount)")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(Theme.textSecondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.chip, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                        }
                    }
                }

                HStack(spacing: 6) {
                    Text(verbatim: stop.frequencyText(in: language))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 4)
                    Text(verbatim: stop.activityTier.badgeText(in: language))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(busTransferTierColor(stop.activityTier))
                }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("station.busTransfer.stop.\(stop.id)")
    }

    private func busTransferCategoryColor(_ category: StationBusTransferCard.Category) -> Color {
        switch category {
        case .playerBus: Theme.chartAqua
        case .intercityCoach: Theme.chartOrange
        case .cityBus: Theme.chartBlue
        }
    }

    private func busTransferTierColor(_ tier: StationBusTransferCard.ActivityTier) -> Color {
        switch tier {
        case .high: Theme.success
        case .steady: Theme.primary
        case .local: Theme.textSecondary
        }
    }

    /// The station's platforms, each with a menu that adds a platform track
    /// beside it in one step (`GameSession.addPlatformTrack(beside:layout:side:)`):
    /// island or side, on either side of its track; and a button that
    /// removes it (`GameSession.removeNetworkPlatform(_:)`).
    private func platformsSection(_ station: Station) -> some View {
        let language = session.language
        let platforms = session.world.trackPlatforms(of: station.id)
        return Section {
            if platforms.isEmpty {
                Text(verbatim: language.text("No platform yet. Add one with the network tool.", "還沒有月台。請用路網工具加上月台。"))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(Array(platforms.enumerated()), id: \.offset) { index, platform in
                // Decision 184, later: a menu the ticks leave alone.
                let choices = session.platformTrackMenuChoices(beside: platform)
                TickStable(StableKey(index, platform, choices, language)) {
                    Menu {
                        ForEach(choices) { choice in
                            Button {
                                session.addPlatformTrack(beside: platform, layout: choice.id.layout, side: choice.id.side)
                            } label: {
                                Text(verbatim: choice.title)
                                if let detail = choice.detail {
                                    Text(verbatim: detail)
                                }
                            }
                        }
                    } label: {
                        Label {
                            Text(verbatim: language.text("Platform \(index + 1): add a platform track", "第 \(index + 1) 月台：加月台軌道"))
                        } icon: {
                            Image(systemName: "plus.rectangle.on.rectangle")
                        }
                    }
                    .accessibilityIdentifier("station.platformTrack.\(index)")
                }
                // Decision 687: lengthened where it stands, to a whole
                // number of cars.
                let longer = session.platformExtensionMenuChoices(for: platform)
                let lengthenTitle = language.text(
                    "Platform \(index + 1): lengthen (now \(session.platformLengthText(of: platform)))",
                    "第 \(index + 1) 月台：加長（現在 \(session.platformLengthText(of: platform))）"
                )
                TickStable(StableKey(index, platform, longer, lengthenTitle)) {
                    Menu {
                        ForEach(longer) { choice in
                            Button {
                                session.extendPlatform(choice.id)
                            } label: {
                                Text(verbatim: choice.title)
                                if let detail = choice.detail {
                                    Text(verbatim: detail)
                                }
                            }
                        }
                        if longer.isEmpty {
                            Text(verbatim: session.platformExtensionNoRoomText)
                        }
                    } label: {
                        Label {
                            Text(verbatim: lengthenTitle)
                        } icon: {
                            Image(systemName: "arrow.left.and.right")
                        }
                    }
                    .accessibilityIdentifier("station.extendPlatform.\(index)")
                }
                // 56.1: a platform can be removed here too (Undo brings it
                // back); the track under it then can be.
                Button(role: .destructive) {
                    confirmingPanelRemoval = .removePlatform(number: index + 1)
                } label: {
                    Label {
                        Text(verbatim: language.text("Remove platform \(index + 1)", "拆除第 \(index + 1) 月台"))
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
                .accessibilityIdentifier("station.removePlatform.\(index)")
                .removalConfirmation(
                    .removePlatform(number: index + 1), isPresented: confirming(.removePlatform(number: index + 1)), language: language
                ) {
                    session.removeNetworkPlatform(platform)
                }
            }
            // Decision 847 續: the screen doors of one of the player's own
            // metro stations, on the 3D map only.
            if map3DQuality != .off, Map3DScreenDoors.PlayerDoors.choosable(world: session.world, station: station.id) {
                VStack(alignment: .leading, spacing: 4) {
                    Picker(selection: Binding(
                        get: { Map3DScreenDoors.PlayerDoors.choice(for: station, in: playerScreenDoors) },
                        set: { playerScreenDoors = Map3DScreenDoors.PlayerDoors.setting($0, for: station, in: playerScreenDoors) }
                    )) {
                        ForEach(Map3DScreenDoors.PlayerChoice.allCases, id: \.self) { choice in
                            Text(verbatim: choice.title(in: language)).tag(choice)
                        }
                    } label: {
                        Text(verbatim: language.text("Platform screen doors", "月台門"))
                    }
                    .accessibilityIdentifier("station.screenDoors")
                    Text(verbatim: Map3DScreenDoors.PlayerDoors.note(in: language))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            // Decision 572: a station on both tracks of a double track
            // with no crossover between them (built before decision 571).
            if let offer = session.stationCrossoverOffer(for: station.id) {
                Button {
                    session.addStationCrossovers(station.id)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: session.stationCrossoverButtonText(offer))
                            Text(verbatim: offer.problem ?? session.stationCrossoverHelp(offer))
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    } icon: {
                        Image(systemName: "arrow.triangle.swap")
                    }
                }
                .disabled(offer.problem != nil)
                .accessibilityIdentifier("station.crossovers")
            }
            // Decision 761: two side platforms rebuilt as an island.
            if let offer = session.stationIslandOffer(for: station.id) {
                Button {
                    session.rebuildStationAsIsland(station.id)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: session.stationIslandButtonText(offer))
                            Text(verbatim: offer.problem ?? session.stationIslandHelp)
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    } icon: {
                        Image(systemName: "rectangle.split.3x1")
                    }
                }
                .disabled(offer.problem != nil)
                .accessibilityIdentifier("station.islandRebuild")
                // Decision 770: every real island station at once.
                if session.hasRealIslandsToRebuild {
                    Button {
                        showsIslandList = true
                    } label: {
                        Label {
                            Text(verbatim: session.islandRebuildListButtonText)
                        } icon: {
                            Image(systemName: "list.bullet")
                        }
                    }
                    .accessibilityIdentifier("station.islandList")
                    .sheet(isPresented: $showsIslandList) {
                        IslandRebuildListCard(session: session)
                            .gameSheetDetents()
                    }
                }
            }
        } header: {
            Text(verbatim: language.text("Platforms", "月台"))
        } footer: {
            Text(verbatim: language.text(
                "A platform track runs beside the platform with a turnout at each end. Island: one platform between the tracks, 11 m apart. Side: a platform outside each track, 5 m apart.",
                "月台軌道會建在月台旁，兩端各有一組轉轍器。島式：兩軌之間共用一座月台，軌距 11 公尺。岸式：兩軌外側各有月台，軌距 5 公尺。"
            ) + "\n" + language.text(
                "Lengthening a platform is free; it grows along its own track, as far as the track is level and clear.",
                "加長月台不用錢；月台沿著自己那段軌道加長，到軌道不平或有別的月台為止。"
            ) + "\n" + session.ownTrackPlatformHelp(for: station))
            .accessibilityIdentifier("station.platforms.footer")
        }
    }

    /// Demolishing the station (decision 83), after a confirmation that
    /// says what goes with it, through `GameSession.removeSelectedStation()`;
    /// Undo puts it back.
    /// Freight (decision 155): the station's freight yard, what it holds and
    /// the industry round it makes, or the button that builds one. Shown
    /// only in a game with freight, last in the form.
    @ViewBuilder
    private func freightSection(_ station: Station) -> some View {
        let language = session.language
        let world = session.world
        // Decision 271: in a lesson, from lesson 8.
        if session.showsFreight {
            Section {
                // Decision 156: the station's building materials.
                if let materials = world.materialsText(at: station.id, in: language) {
                    Text(verbatim: materials)
                        .font(.footnote)
                        .accessibilityIdentifier("station.materials")
                }
                // Decision 1151: materials nobody uses pay rent.
                if let rent = world.storageRentText(at: station.id, in: language) {
                    Text(verbatim: rent)
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                        .accessibilityIdentifier("station.materials.rent")
                }
                if let text = world.freightYardText(at: station.id, in: language) {
                    Text(verbatim: text)
                        .font(.subheadline)
                        .accessibilityIdentifier("station.freight.status")
                    // Decision 1151: an outside connection's yard sells.
                    if let export = world.freightExportText(at: station.id, in: language) {
                        Text(verbatim: export)
                            .font(.footnote)
                            .accessibilityIdentifier("station.freight.export")
                    }
                    // Decision 156: what the yard sends.
                    if world.hasBuildingMaterials {
                        // Decision 184, later: a menu the ticks leave alone.
                        let product = world.freightFacility(at: station.id)?.product ?? .goods
                        TickStable(StableKey(product, language)) {
                            Picker(selection: Binding(
                                get: { product },
                                set: { session.setFreightProductAtSelectedStation($0) }
                            )) {
                                ForEach(CargoKind.allCases, id: \.self) { kind in
                                    Text(verbatim: kind.title(in: language)).tag(kind)
                                }
                            } label: {
                                Text(verbatim: language.text("Sends", "出貨"))
                            }
                            .accessibilityIdentifier("station.freight.product")
                        }
                    }
                    // Decision 2257: express cargo, with the deeper economy.
                    if world.offersFreightExpress(at: station.id) {
                        let isExpress = world.sendsExpress(at: station.id)
                        TickStable(StableKey(isExpress, station.id, language)) {
                            Toggle(isOn: Binding(
                                get: { isExpress },
                                set: { session.setFreightExpressAtSelectedStation($0) }
                            )) {
                                Text(verbatim: language.text("Express cargo", "快遞貨運"))
                            }
                            .accessibilityHint(Text(verbatim: GameWorld.freightExpressHelp(in: language)))
                            .accessibilityIdentifier("station.freight.express")
                        }
                        Text(verbatim: GameWorld.freightExpressHelp(in: language))
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .accessibilityHidden(true)
                    }
                    Button(role: .destructive) {
                        confirmingPanelRemoval = .removeFreightYard
                    } label: {
                        Label {
                            Text(verbatim: language.text("Remove Freight Yard", "拆除貨運場"))
                        } icon: {
                            Image(systemName: "shippingbox")
                        }
                    }
                    .accessibilityIdentifier("station.freight.remove")
                    .removalConfirmation(.removeFreightYard, isPresented: confirming(.removeFreightYard), language: language) {
                        session.removeFreightYardAtSelectedStation()
                    }
                } else {
                    Button {
                        session.buildFreightYardAtSelectedStation()
                    } label: {
                        Label {
                            Text(verbatim: language.text(
                                "Build Freight Yard \(world.freightYardPrice.moneyText)",
                                "蓋貨運場 \(world.freightYardPrice.moneyText)"
                            ))
                        } icon: {
                            Image(systemName: "shippingbox")
                        }
                    }
                    .accessibilityIdentifier("station.freight.build")
                    .tutorialPanelTarget(.freightYard)
                    .id(TutorialTarget.freightYard)
                }
            } header: {
                Text(verbatim: language.text("Freight", "貨運"))
            } footer: {
                Text(verbatim: world.freightYardHelp(in: language))
            }
        }
    }

    /// Decision 400: a road from the station to the nearest road, or why
    /// none can be built yet. Shown only while the roads do not reach it.
    @ViewBuilder
    private func roadSection(_ station: Station) -> some View {
        let language = session.language
        if let offer = session.world.stationRoadOffer(of: station.id, in: language) {
            Section {
                if offer.canBuild {
                    Button {
                        session.buildStationRoadAtSelectedStation()
                    } label: {
                        Label {
                            Text(verbatim: offer.text)
                        } icon: {
                            Image(systemName: "road.lanes")
                        }
                    }
                    .accessibilityIdentifier("station.road.build")
                } else {
                    Text(verbatim: offer.text)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("station.road.status")
                }
            } header: {
                Text(verbatim: language.text("Road", "道路"))
            } footer: {
                Text(verbatim: language.text(
                    "Each month the nearest road grows a little closer to this station. A station road joins it to the nearest road now.",
                    "最近的路每個月會往這座車站長一點。站前路現在就把車站接上最近的路。"
                ))
            }
        }
    }

    /// Decision 400 (10i-5): the company's bus routes feeding the station,
    /// each with its last day's account, its headway and buses, and a way
    /// to move its stops or close it; and a new route from here.
    @ViewBuilder
    private func busSection(_ station: Station) -> some View {
        let language = session.language
        let cards = session.world.busRouteCards(feeding: station.id, in: language)
        // Decision 574: the cable cars that meet this station.
        let cableCards = session.world.cableways.filter { $0.transfer?.station == station.id }.compactMap { session.cablewayCard($0.id) }
        if !cards.isEmpty || session.allowsBusTool || !cableCards.isEmpty {
            Section {
                ForEach(cards) { card in
                    busRouteRow(card, language: language)
                }
                ForEach(cableCards) { card in
                    VStack(alignment: .leading, spacing: 2) {
                        Label {
                            Text(verbatim: card.title)
                        } icon: {
                            Image(systemName: "cablecar")
                        }
                        .font(.subheadline.weight(.semibold))
                        ForEach(card.rows.dropFirst(2), id: \.self) { row in
                            Text(verbatim: row)
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("station.cableway")
                }
                if session.allowsBusTool {
                    Button {
                        screen.panel = nil
                        session.startBusRoute(from: station.id)
                    } label: {
                        Label {
                            Text(verbatim: language.text("New Bus Route from Here", "從這裡開公車路線"))
                        } icon: {
                            Image(systemName: "bus")
                        }
                    }
                    .accessibilityIdentifier("station.bus.new")
                }
            } header: {
                Text(verbatim: language.text("Buses", "公車"))
            } footer: {
                Text(verbatim: language.text(
                    "Buses bring riders from the stops to this station. Their fares and costs are counted with the company's properties.",
                    "公車把站牌附近的人載來這座車站。票收和成本算在公司的物業裡。"
                ))
            }
            .confirmationDialog(
                Text(verbatim: language.text("Close this bus route?", "要讓這條公車路線停駛嗎？")),
                isPresented: Binding(get: { closingBusRoute != nil }, set: { if !$0 { closingBusRoute = nil } }),
                titleVisibility: .visible,
                presenting: closingBusRoute
            ) { id in
                Button(role: .destructive) {
                    session.removeBusRoute(id)
                } label: {
                    Text(verbatim: language.text("Close Route", "停駛"))
                }
                .accessibilityIdentifier("station.bus.close.confirm")
            } message: { _ in
                Text(verbatim: language.text(
                    "Its stops come down and its buses go. Nothing is refunded.",
                    "站牌會拆掉，公車也會開走。不退還費用。"
                ))
            }
        }
    }

    private func busRouteRow(_ card: BusRouteCard, language: DisplayLanguage) -> some View {
        let choices = BusRouteDraft.headwayChoices.contains(card.headway)
            ? BusRouteDraft.headwayChoices : (BusRouteDraft.headwayChoices + [card.headway]).sorted()
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: card.title)
                .font(.headline)
            Text(verbatim: card.wayText)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            Text(verbatim: card.dayText)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(card.net.map { $0 < .zero ? Theme.error : Theme.textPrimary } ?? Theme.textSecondary)
            Picker(selection: Binding(get: { card.vehicle }, set: { session.setBusVehicle(card.id, to: $0) })) {
                ForEach(BusVehicleKind.allCases, id: \.self) { kind in
                    Text(verbatim: BusRouteText.vehicleSpec(kind, in: language)).tag(kind)
                }
            } label: {
                Text(verbatim: language.text("Vehicle", "車型"))
            }
            .accessibilityIdentifier("station.bus.vehicle")
            Picker(selection: Binding(get: { card.headway }, set: { session.setBusHeadway(card.id, to: $0) })) {
                ForEach(choices, id: \.self) { minutes in
                    Text(verbatim: language.text("\(minutes) min", "\(minutes) 分")).tag(minutes)
                }
            } label: {
                Text(verbatim: language.text("A bus every", "班距"))
            }
            .accessibilityIdentifier("station.bus.headway")
            Picker(selection: Binding(get: { card.schedulePreset }, set: { session.setBusSchedulePreset(card.id, to: $0) })) {
                ForEach(BusSchedulePreset.allCases, id: \.self) { preset in
                    Text(verbatim: BusRouteText.schedulePresetName(preset, in: language)).tag(preset)
                }
            } label: {
                Text(verbatim: language.text("Schedule", "時段班距"))
            }
            .accessibilityIdentifier("station.bus.schedule")
            Stepper(value: Binding(get: { card.buses }, set: { session.setBusCount(card.id, to: $0) }), in: 0...BusRoute.maximumBuses) {
                Text(verbatim: card.serviceText)
                    .font(.footnote)
            }
            .accessibilityIdentifier("station.bus.count")
            HStack {
                Button {
                    screen.panel = nil
                    session.editBusRoute(card.id)
                } label: {
                    Text(verbatim: language.text("Move Stops", "改站牌"))
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("station.bus.edit")
                .disabled(!session.allowsBusTool)
                Spacer()
                // Decision 400 (FOLLOWBUS): watch a bus of this route from
                // the 3D map.
                if session.tutorial == nil, map3DQuality.shows3D {
                    Button {
                        screen.panel = nil
                        session.followBus(onRoute: card.id)
                        screen.map3DHandoff = nil
                        screen.showsMap3D = true
                    } label: {
                        Text(verbatim: language.text("Follow a Bus", "跟隨公車"))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("station.bus.follow")
                    .disabled(!session.hasBusToFollow(onRoute: card.id))
                    Spacer()
                }
                Button(role: .destructive) {
                    closingBusRoute = card.id
                } label: {
                    Text(verbatim: language.text("Close Route", "停駛"))
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("station.bus.close")
            }
        }
    }

    private func removalSection(_ station: Station) -> some View {
        let language = session.language
        return Section {
            Button(role: .destructive) {
                confirmingRemoval = true
            } label: {
                Label {
                    Text(verbatim: language.text("Demolish Station", "拆除車站"))
                } icon: {
                    Image(systemName: "trash")
                }
            }
            .accessibilityIdentifier("station.remove")
            .confirmationDialog(
                Text(verbatim: language.text("Demolish \(station.name)?", "要拆除 \(station.name) 嗎？")),
                isPresented: $confirmingRemoval,
                titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    session.removeSelectedStation()
                } label: {
                    Text(verbatim: language.text("Demolish", "拆除"))
                }
                .accessibilityIdentifier("station.remove.confirm")
            } message: {
                Text(verbatim: language.text(
                    "Its platforms go, and its lines no longer call there; a line left with too few stops goes too. Passengers waiting there leave. Nothing is refunded.",
                    "它的月台會拆除，路線不再停靠這站；剩下的車站不足的路線也會刪除。在站裡等車的乘客會離開。不退還費用。"
                ))
            }
        } footer: {
            Text(verbatim: language.text(
                "Stop the service of every train that calls here or carries its passengers first; take a line's train off its line to stop it.",
                "請先停止停靠這站或載著這站乘客的列車的服務；路線的列車要先離開路線才能停止。"
            ))
        }
    }

    /// Chooses another station: a menu, or past ``ListSearchField/minimumRows``
    /// stations a list that can be searched by name (decision 184).
    @ViewBuilder
    private var stationMenu: some View {
        if session.world.stations.count < ListSearchField.minimumRows {
            // Decision 184, later: drawn from the stations' names alone, so
            // a running game's ticks leave the open menu alone.
            let stations = session.stationMenuChoices
            TickStable(stations) {
                Menu {
                    ForEach(stations) { station in
                        Button(station.title) {
                            session.selectStation(station.id)
                        }
                    }
                } label: {
                    Image(systemName: "tram.fill")
                }
                .accessibilityLabel(Text(verbatim: session.language.text("Choose a station", "選擇車站")))
            }
            .disabled(stations.isEmpty)
        } else {
            Button {
                stationSearch = ListSearch()
                choosingStation = true
            } label: {
                Image(systemName: "tram.fill")
            }
            .accessibilityLabel(Text(verbatim: session.language.text("Choose a station", "選擇車站")))
            .accessibilityIdentifier("station.choose")
            .sheet(isPresented: $choosingStation) {
                stationChooser
                    .coversTheMap(session)
            }
        }
    }

    /// Every station, the ones whose name matches what was typed.
    private var stationChooser: some View {
        let language = session.language
        let shown = session.world.stations(matching: stationSearch)
        return NavigationStack {
            List {
                if shown.isEmpty {
                    ListSearchEmpty(text: language.text("No station matches.", "沒有符合的車站。"))
                }
                ForEach(shown) { station in
                    Button {
                        session.selectStation(station.id)
                        choosingStation = false
                    } label: {
                        HStack {
                            Text(verbatim: station.name)
                                .foregroundStyle(Theme.textPrimary)
                            Spacer(minLength: 8)
                            if station.id == session.selectedStationID {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Theme.primary)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .accessibilityAddTraits(station.id == session.selectedStationID ? .isSelected : [])
                }
            }
            .searchable(text: $stationSearch.query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: Text(verbatim: language.text("Search stations", "搜尋車站")))
            .navigationTitle(Text(verbatim: language.text("Choose a Station", "選擇車站")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        choosingStation = false
                    } label: {
                        Text(verbatim: language.text("Cancel", "取消"))
                    }
                }
            }
        }
        .gameSheetDetents()
    }

    // MARK: - Real station

    /// What the real data knows of the station, where it is a real one:
    /// codes, grade, address, transfers (`GameSession.realStationDetails(of:)`),
    /// and whether its stamp is collected (decision 353).
    @ViewBuilder
    private func realStationSection(_ station: Station) -> some View {
        let details = session.realStationDetails(of: station.id)
        // Decision 353: whether its station stamp is in the passport.
        let stamp = session.stationStampStatus(of: station.id)
        // Decision 1614: on the Taitung and South-Link Lines, the tracks
        // and how the trains open their doors (decision 1592's card).
        let sdo = session.realStationSDOGuide(of: station.id)
        if !details.isEmpty || stamp != nil || sdo != nil {
            Section {
                ForEach(details, id: \.self) { line in
                    Text(verbatim: line)
                        .font(.footnote)
                }
                if let stamp {
                    Label {
                        Text(verbatim: stamp.text(in: session.language))
                    } icon: {
                        Image(systemName: stamp.isCollected ? "checkmark.seal.fill" : "seal")
                            .foregroundStyle(Theme.primary)
                    }
                    .font(.footnote)
                    .accessibilityIdentifier("station.stamp")
                }
                if let sdo {
                    stationTrackSDORows(sdo)
                }
            } header: {
                Text("Real Station")
            }
        }
    }

    /// Decision 1614: decision 1592's card in the real station's section:
    /// the kind of track and the platform's usable length, how the longest
    /// train stopping here opens its doors, the usual 4, 8 and 12 cars in
    /// one text, and whether the 3D map has the station's own building.
    @ViewBuilder
    private func stationTrackSDORows(_ sdo: StationTrackSDOCard) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: sdo.kindText)
                .font(.subheadline.weight(.semibold))
            Text(verbatim: sdo.trackSummary)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("station.sdo.tracks")
        Label {
            Text(verbatim: sdo.sdoHint)
        } icon: {
            Image(systemName: Self.sdoSymbol(sdo.requested?.verdict))
                .foregroundStyle(Self.sdoColor(sdo.requested?.verdict))
        }
        .font(.footnote)
        .accessibilityIdentifier("station.sdo.hint")
        Text(verbatim: sdo.commonStops.map(\.hint).joined(separator: "\n"))
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityIdentifier("station.sdo.stops")
        if !sdo.studioText.isEmpty {
            Text(verbatim: sdo.studioText)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private static func sdoSymbol(_ verdict: TraStopVerdict?) -> String {
        switch verdict {
        case .allDoorsOpen: "checkmark.circle"
        case .selectiveDoorOperation: "door.left.hand.open"
        case .rejected: "exclamationmark.triangle.fill"
        case nil: "questionmark.circle"
        }
    }

    private static func sdoColor(_ verdict: TraStopVerdict?) -> Color {
        switch verdict {
        case .allDoorsOpen: Theme.success
        case .selectiveDoorOperation: Theme.warning
        case .rejected: Theme.error
        case nil: Theme.textSecondary
        }
    }

    /// Decision 315: a real branch line on sale through here; first in the
    /// panel (decision 336).
    @ViewBuilder
    private func buyLineSection(_ station: Station) -> some View {
        if let buyable = session.buyableRealLine(at: station.id) {
            // Decision 862: with the lines it is sold with.
            let title = session.realLineBundle(of: buyable).title(in: session.language)
            Section {
                Button {
                    session.offerRealLine(buyable)
                } label: {
                    Label {
                        Text(verbatim: session.language.text("Buy the \(title)…", "收購\(title)…"))
                    } icon: {
                        Image(systemName: "signature")
                    }
                }
                .accessibilityIdentifier("station.acquireLine")
            }
        }
    }

    // MARK: - Catchment & Demographics

    @ViewBuilder
    private func catchmentPopulationSection(_ station: Station) -> some View {
        if let residents = session.stationCatchmentPopulation(of: station.id) {
            let estimatedTrips = StationDemand.realWorld(residents: residents).dailyTrips
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label {
                            Text(verbatim: session.language.text("800m Catchment Population", "800m 車站腹地人口"))
                                .font(.subheadline.weight(.semibold))
                        } icon: {
                            Image(systemName: "person.3.sequence.fill")
                                .foregroundStyle(Theme.primary)
                        }

                        Spacer()

                        Text(verbatim: "\(residents.formatted()) \(session.language.text("people", "人"))")
                            .font(.headline.weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.primary)
                    }

                    Text(verbatim: session.language.text(
                        "About a 10-minute walk · about \(estimatedTrips.formatted()) trips a day",
                        "約 10 分鐘步行範圍 · 每日約 \(estimatedTrips.formatted()) 旅次"
                    ))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                }
                .padding(.vertical, 2)
            } header: {
                Text(verbatim: session.language.text("Catchment & Demographics", "站區腹地與人口"))
            }
        }
    }

    /// Who lives and works within 800 m (Phase 6a): the world's land, and
    /// the buildings standing there (Phase 6c-1).
    @ViewBuilder
    private func landSection(_ station: Station) -> some View {
        if let text = session.world.landCatchmentText(of: station.id, in: session.language) {
            Section {
                Text(verbatim: text)
                    .font(.footnote)
                    .monospacedDigit()
                    .accessibilityIdentifier("station.land")
                // Phase 6c-1: the cells there by their buildings' density.
                if let buildings = session.world.catchmentBuildingsText(of: station.id, in: session.language) {
                    Text(verbatim: buildings)
                        .font(.footnote)
                        .monospacedDigit()
                        .accessibilityIdentifier("station.buildings")
                }
                // Phase 6c-2: what town growth measured, and whether full
                // buildings rise.
                if let growth = session.world.cityGrowthText(of: station.id, in: session.language) {
                    Text(verbatim: growth)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("station.cityGrowth")
                }
                // Phase 6c-3: what the land within 800 m is worth.
                if let value = session.world.catchmentLandValueText(of: station.id, in: session.language) {
                    Text(verbatim: value)
                        .font(.footnote)
                        .monospacedDigit()
                        .accessibilityIdentifier("station.landValue")
                }
            } header: {
                Text(verbatim: session.language.text("Land", "土地"))
            }
        }
    }

    // MARK: - Demand

    @ViewBuilder
    private func demandSection(_ station: Station) -> some View {
        if session.canEditStationDemand {
            editableDemandSection(station)
        } else {
            // A managed company's city sets the ridership (decision 46).
            Section {
                Text(verbatim: session.world.stationDemand(of: station.id)?.displayText(in: session.language) ?? "—")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                // Item 5: how the town round it has grown.
                if let growth = session.world.townGrowthText(of: station.id, in: session.language) {
                    Text(verbatim: growth)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                        .accessibilityIdentifier("station.growth")
                }
            } header: {
                Text("Ridership")
            } footer: {
                Text("A managed company's city sets each station's ridership. Free play can change it.")
            }
        }
    }

    /// Item 4: the demand events announced or running at the station, and
    /// (decision 154) the public holidays announced or running everywhere.
    @ViewBuilder
    private func eventsSection(_ station: Station) -> some View {
        let lines = session.world.holidayTexts(in: session.language) + session.world.weatherTexts(at: station.id, in: session.language)
            + session.world.demandEventTexts(at: station.id, in: session.language)
        if !lines.isEmpty {
            Section {
                // By position: two typhoons alike can read the same.
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Label {
                        Text(verbatim: line)
                    } icon: {
                        Image(systemName: "person.3.fill")
                    }
                    .font(.footnote)
                }
            } header: {
                Text(verbatim: session.language.text("Events", "活動"))
            }
            .accessibilityIdentifier("station.events")
        }
    }

    private func editableDemandSection(_ station: Station) -> some View {
        let demand = session.world.stationDemand(of: station.id)
        let language = session.language
        return Section {
            HStack(spacing: 6) {
                ForEach(StationDemandKind.allCases, id: \.self) { kind in
                    let isActive = demand?.kind == kind
                    Button {
                        session.setSelectedStationDemandKind(kind)
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: kind.systemImage)
                                .font(.body.weight(.semibold))
                            Text(kind.title(in: language))
                                .font(.caption2.weight(isActive ? .bold : .regular))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(ThemeSelectableButtonStyle(isActive: isActive))
                    .accessibilityLabel(kind.title(in: language))
                    .accessibilityHint(Text(verbatim: session.language.text("Sets when its trips start and end over the day.", "決定一天中旅次何時出發、何時抵達。")))
                    .accessibilityAddTraits(isActive ? .isSelected : [])
                }
            }
            if let demand {
                tripsStepper(demand)
            }
            Button {
                session.copySelectedStationDemand()
            } label: {
                Label("Copy Ridership", systemImage: "doc.on.doc")
            }
            .disabled(demand == nil)
            Button {
                session.pasteDemandToSelectedStation()
            } label: {
                if let copied = session.demandClipboard {
                    Label("Paste \(copied.kind.title(in: language))", systemImage: "doc.on.clipboard")
                } else {
                    Label("Paste Ridership", systemImage: "doc.on.clipboard")
                }
            }
            .disabled(session.demandClipboard == nil)
            Button {
                session.applySelectedStationDemandToItsLines()
            } label: {
                Label("Apply to Its Lines", systemImage: "point.3.connected.trianglepath.dotted")
            }
            .disabled(demand == nil)
            if demand != nil {
                Button(role: .destructive) {
                    confirmingPanelRemoval = .removeRidership
                } label: {
                    Label("Remove Ridership", systemImage: "xmark.circle")
                }
                .removalConfirmation(.removeRidership, isPresented: confirming(.removeRidership), language: session.language) {
                    session.removeSelectedStationDemand()
                }
            }
        } header: {
            Text("Ridership")
        } footer: {
            Text(demand == nil
                ? "Choose what kind of place the station serves. A station without ridership starts no trips and draws none."
                : "A preset keeps the station's daily trips; they travel to the stations its lines reach.")
        }
    }

    /// Steps the daily trips through ``StationDemand/dailyTripSteps``; the
    /// end that has no further step is disabled.
    private func tripsStepper(_ demand: StationDemand) -> some View {
        let above = StationDemand.dailyTrips(above: demand.dailyTrips)
        let below = StationDemand.dailyTrips(below: demand.dailyTrips)
        var increment: (() -> Void)?
        var decrement: (() -> Void)?
        if let above {
            increment = { session.setSelectedStationDailyTrips(above) }
        }
        if let below {
            decrement = { session.setSelectedStationDailyTrips(below) }
        }
        return Stepper(onIncrement: increment, onDecrement: decrement) {
            Text(StationDemand.tripsText(demand.dailyTrips, in: session.language))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .accessibilityHint(Text(verbatim: session.language.text("Steps through 100, 200, 500, 1,000 and so on, up to 1,000,000 a day.", "依 100、200、500、1,000 等級距調整，最多每日 1,000,000 人次。")))
    }

    // MARK: - Trips by hour

    private func flowSection(_ flow: StationFlow) -> some View {
        let now = session.world.clock.now.minuteOfDay / 60
        return Section {
            // Decision 1073 (FUSE-HOUR-BAR): 24-hour ridership strip and
            // plain-language operating hint at a glance.
            StationHourBarView(bar: StationHourBar(flow: flow), now: now, language: session.language)
                .accessibilityIdentifier("station.flow.hourBar")
            HourlyBarChart(title: "Entries", spec: flow.chart(.entries, in: session.language), hours: flow.entries, now: now, language: session.language)
                .accessibilityIdentifier("station.flow.entries")
            HourlyBarChart(title: "Exits", spec: flow.chart(.exits, in: session.language), hours: flow.exits, now: now, language: session.language)
        } header: {
            Text("Trips by hour")
        } footer: {
            Text(flow.isShape
                ? "No line links it to another station with ridership yet: the bars show how its own trips would spread over the day."
                : "Entries start their trip here and exits end it here. Tap a bar to read its hour.")
        }
    }

    private func civicRidersSection(_ riders: [CivicRiders]) -> some View {
        Section {
            ForEach(riders, id: \.kind) { entry in
                Label {
                    Text(verbatim: entry.text(in: session.language))
                        .font(.footnote)
                        .monospacedDigit()
                } icon: {
                    entry.kind.mapGlyph.image
                        .resizable()
                        .scaledToFit()
                        .frame(width: 20, height: 20)
                        .foregroundStyle(Theme.primary)
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("station.civicRiders.\(entry.kind.rawValue)")
            }
        } header: {
            Text(verbatim: session.language.text("Riders from Your Buildings", "自有建築帶來的旅客"))
        }
    }

    /// Decision 695: the airports the station serves, each with today's
    /// flights, air passengers and riders on the company's trains.
    private func airportsSection(_ days: [AirportDay]) -> some View {
        Section {
            ForEach(days, id: \.airport.id) { day in
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: day.airport.title(in: session.language))
                            .font(.subheadline.weight(.semibold))
                        Text(verbatim: day.summary(in: session.language))
                            .font(.footnote)
                            .monospacedDigit()
                        if let destinations = day.destinationsText(in: session.language) {
                            Text(verbatim: destinations)
                                .font(.footnote)
                                .monospacedDigit()
                        }
                        if let yesterday = day.yesterdayText(in: session.language) {
                            Text(verbatim: yesterday)
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(Theme.textSecondary)
                        }
                        // Decision 712 / 1791: how far its flights are from
                        // opening a city's map, or the paywall notice when active.
                        if let route = day.airRouteText(
                            in: session.language,
                            routes: session.airRoutes,
                            lockedByPurchase: { session.airRoutes.isLockedByPurchase($0) }
                        ) {
                            Text(verbatim: route)
                                .font(.footnote)
                                .monospacedDigit()
                        }
                    }
                } icon: {
                    Image(systemName: "airplane")
                        .foregroundStyle(Theme.primary)
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("station.airport.\(day.airport.id)")
            }
        } header: {
            Text(verbatim: session.language.text("Airport", "機場"))
        }
    }

    /// Decision 706: the coach stops the station serves, each with today's
    /// coaches, coach passengers and riders on the company's trains.
    private func coachesSection(_ days: [CoachDay]) -> some View {
        Section {
            ForEach(days, id: \.stop.id) { day in
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: day.stop.name)
                            .font(.subheadline.weight(.semibold))
                        Text(verbatim: day.summary(in: session.language))
                            .font(.footnote)
                            .monospacedDigit()
                        if let yesterday = day.stop.yesterdayText(in: session.language) {
                            Text(verbatim: yesterday)
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                } icon: {
                    Image(systemName: "bus.fill")
                        .foregroundStyle(Theme.primary)
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("station.coach.\(day.stop.id)")
            }
        } header: {
            Text(verbatim: session.language.text("Intercity Coaches", "長途客運"))
        }
    }

    // MARK: - Read-only

    /// The trips by hour, once worked out for this station; the last ones
    /// while they are worked out again.
    @ViewBuilder
    private func tripsByHourSection(_ station: Station) -> some View {
        if let ridership, ridership.key.station == station.id {
            if let flow = ridership.value.flow {
                flowSection(flow)
            }
            // Decision 533: the riders the company's schools and hospitals
            // near the station bring today.
            if !ridership.value.civic.isEmpty {
                civicRidersSection(ridership.value.civic)
            }
            if !ridership.value.airports.isEmpty {
                airportsSection(ridership.value.airports)
            }
            if !ridership.value.coaches.isEmpty {
                coachesSection(ridership.value.coaches)
            }
        } else {
            Section {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(verbatim: session.language.text("Working out its trips…", "正在計算客流…"))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
            } header: {
                Text("Trips by hour")
            }
        }
    }

    /// The trips to and from each other station, once worked out.
    @ViewBuilder
    private func tripsByStationSection(_ station: Station) -> some View {
        if let ridership, ridership.key.station == station.id {
            pairsSection(ridership.value.pairs, modeShift: ridership.modeShift)
        }
    }

    private func pairsSection(_ pairs: [StationDemandPair], modeShift: ModeShiftSummary?) -> some View {
        Section {
            if pairs.isEmpty {
                Text("No trips to or from other stations yet.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(pairs, id: \.station) { pair in
                Text(session.world.demandPairText(pair, in: session.language))
                    .font(.footnote)
                    .monospacedDigit()
            }
            // Decision 332: how many ride or drive instead, and what
            // brings most of them back.
            if let modeShift {
                ModeShiftRow(summary: modeShift, text: modeShift.stationText(in: session.language), language: session.language)
                    .accessibilityIdentifier("station.modeShift")
            }
        } header: {
            Text("Trips a day by station")
        }
    }

    private func passengersSection(_ station: Station) -> some View {
        Section {
            // Decision 179: how many got on and off here yesterday.
            if let flow = session.world.stationFlowText(at: station.id, in: session.language) {
                Label(flow, systemImage: "arrow.left.arrow.right")
                    .font(.footnote)
                    .monospacedDigit()
                    .accessibilityIdentifier("station.flow.yesterday")
            }
            // TestFlight 59.1: who waits for which line and way, how many
            // of them change trains here, and whether the line has closed.
            ForEach(session.world.waitingBreakdown(at: station.id, in: session.language), id: \.self) { group in
                Label(group, systemImage: "person.2")
                    .font(.footnote)
                    .monospacedDigit()
            }
            .accessibilityIdentifier("station.waiting")
            if let note = session.world.crowdedStationNote(at: station.id, in: session.language) {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("station.crowdedNote")
            }
            ForEach(session.world.passengerLedgerRows(of: station.id, in: session.language), id: \.title) { row in
                LabeledContent(row.title, value: row.countText)
                    .font(.footnote)
                    .monospacedDigit()
            }
        } header: {
            Text("Passengers")
        } footer: {
            Text("Everyone who set out from here is waiting, riding, has arrived, or left a full station or gave up. Left behind counts the times a full train left people waiting.")
        }
    }
}

/// What a station's ridership (``GameWorld/stationRidership(of:)``) is
/// worked out from, so the panel works it out again only when one of them
/// changes, not on every tick: the station and what its day reads
/// (``RidershipInputs``, shared with the map's travel layers).
extension StationPanel {
    /// Whether the panel removal `removal` is the one asking first.
    fileprivate func confirming(_ removal: RemovalConfirmation) -> Binding<Bool> {
        Binding(
            get: { confirmingPanelRemoval == removal },
            set: { if !$0, confirmingPanelRemoval == removal { confirmingPanelRemoval = nil } }
        )
    }
}

private struct RidershipKey: Equatable {
    let station: StationID?
    let active: Bool
    let inputs: RidershipInputs?

    init(world: GameWorld, station: StationID?, active: Bool) {
        self.station = station
        self.active = active
        inputs = active && station != nil ? RidershipInputs(world: world) : nil
    }
}

/// One single-series chart of trips by hour of the day, after the
/// reference's canvas (`drawStationFlowAdjustCanvas`): a bar an hour from
/// one baseline, the hour shown at full strength and the rest muted.
/// Decision 472: drawn with Swift Charts in the finance charts' blue, with
/// the rush hours named under it and the bars as VoiceOver's audio graph.
/// Touching a bar, or swiping up and down with VoiceOver, reads that hour
/// instead; the text below always says the day's total, the busiest hour,
/// the rush and the hour shown, so nothing depends on colour alone.
private struct HourlyBarChart: View {
    let title: LocalizedStringKey
    let spec: ChartSpec
    let hours: [Int64]
    let now: Int
    let language: DisplayLanguage
    @State private var picked: String?

    /// Not a literal: a literal here would be a string to translate.
    private static let hourAxis = "Hour"
    /// Grows with the text size, with the axis labels under it.
    @ScaledMetric(relativeTo: .caption) private var chartHeight: CGFloat = 96

    var body: some View {
        let shown = picked.flatMap { spec.xLabels.firstIndex(of: $0) } ?? now
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Chart {
                ForEach(0..<24, id: \.self) { hour in
                    BarMark(x: .value(Self.hourAxis, spec.xLabels[hour]), y: .value(spec.title, hours[hour]))
                        .foregroundStyle(Theme.chartBlue.opacity(hour == shown ? 1 : 0.45))
                }
            }
            .chartXSelection(value: $picked)
            .chartXAxis {
                // Every sixth hour named. A list of the hours to mark was
                // not honoured on this category axis: all 24 were named,
                // and in a column of a two-column page (decision 911) they
                // ran into each other.
                AxisMarks(values: spec.xLabels) { value in
                    AxisValueLabel {
                        if let label = value.as(String.self), let hour = spec.xLabels.firstIndex(of: label), hour % 6 == 0 {
                            Text(verbatim: label)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine().foregroundStyle(Theme.panelBorder)
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(verbatim: number.formatted(.number.notation(.compactName)))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
            .frame(height: chartHeight)
            Text(verbatim: StationFlow.summaryText(of: hours, in: language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            if let rush = StationFlow.rushText(of: hours, in: language) {
                Text(verbatim: rush)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Text(verbatim: StationFlow.hourText(shown, of: hours, in: language))
                .font(.caption.weight(.semibold))
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(Text(verbatim: "\(StationFlow.hourText(shown, of: hours, in: language)). \(spec.summary)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: picked = spec.xLabels[(shown + 1) % 24]
            case .decrement: picked = spec.xLabels[(shown + 23) % 24]
            @unknown default: break
            }
        }
        .accessibilityChartDescriptor(ChartAudioGraph(spec: spec))
    }
}

/// Decision 1073 (FUSE-HOUR-BAR): compact 24-hour ridership strip (00–23)
/// showing busy, steady, quiet and empty hours by both bar height and colour,
/// with a plain-language operating hint below.
private struct StationHourBarView: View {
    let bar: StationHourBar
    let now: Int
    let language: DisplayLanguage
    @State private var picked: Int?
    @ScaledMetric(relativeTo: .caption) private var barMaxHeight: CGFloat = 24

    var body: some View {
        let shown = picked ?? min(max(now, 0), 23)
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: StationHourBar.title(in: language))
                .font(.subheadline.weight(.semibold))
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(bar.slots) { slot in
                    VStack(spacing: 2) {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(fill(for: slot.level))
                            .frame(height: barHeight(for: slot.level))
                            .overlay {
                                if slot.hour == shown {
                                    RoundedRectangle(cornerRadius: 2)
                                        .strokeBorder(Theme.textPrimary, lineWidth: 1)
                                }
                            }
                        Circle()
                            .fill(slot.hour == shown ? Theme.textPrimary : Color.clear)
                            .frame(width: 3, height: 3)
                    }
                    .frame(maxWidth: .infinity, minHeight: barMaxHeight + 5, maxHeight: barMaxHeight + 5)
                    .contentShape(Rectangle())
                    .onTapGesture { picked = slot.hour }
                }
            }
            HStack {
                Text(verbatim: "00")
                Spacer()
                Text(verbatim: "06")
                Spacer()
                Text(verbatim: "12")
                Spacer()
                Text(verbatim: "18")
                Spacer()
                Text(verbatim: "23")
            }
            .font(.caption2)
            .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 10) {
                ForEach([StationHourBar.Level.high, .medium, .low, .empty], id: \.self) { level in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(fill(for: level))
                            .frame(width: 8, height: legendHeight(for: level))
                        Text(verbatim: level.title(in: language))
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            Text(verbatim: bar.hourDetail(shown, in: language))
                .font(.caption.weight(.semibold))
            Label {
                Text(verbatim: bar.hint.text(in: language))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: bar.hint.symbol)
                    .font(.caption)
                    .foregroundStyle(Theme.primary)
                    .accessibilityHidden(true)
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: StationHourBar.title(in: language)))
        .accessibilityValue(Text(verbatim: "\(bar.hourDetail(shown, in: language)). \(bar.summaryText(in: language))"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: picked = (shown + 1) % 24
            case .decrement: picked = (shown + 23) % 24
            @unknown default: break
            }
        }
    }

    private func barHeight(for level: StationHourBar.Level) -> CGFloat {
        switch level {
        case .high: barMaxHeight
        case .medium: barMaxHeight * 0.65
        case .low: barMaxHeight * 0.38
        case .empty: max(3, barMaxHeight * 0.16)
        }
    }

    private func legendHeight(for level: StationHourBar.Level) -> CGFloat {
        switch level {
        case .high: 10
        case .medium: 7
        case .low: 5
        case .empty: 3
        }
    }

    private func fill(for level: StationHourBar.Level) -> Color {
        switch level {
        case .high: Theme.chartBlue
        case .medium: Theme.chartAqua
        case .low: Theme.chartBlue.opacity(0.35)
        case .empty: Theme.panelBorder
        }
    }
}

extension StationDemandKind {
    /// The reference's preset icons (`station-icon-residential`, the
    /// office building, `station-icon-shopping`'s cart and
    /// `station-icon-scenic`'s mountains) as SF Symbols, which follow the
    /// text size and dark mode; decision 91's schools and services, a
    /// mortarboard.
    var systemImage: String {
        switch self {
        case .residential: "house.fill"
        case .office: "building.2.fill"
        case .shopping: "cart.fill"
        case .scenic: "mountain.2.fill"
        case .civic: "graduationcap.fill"
        }
    }
}

/// The menu of the nearest stations to link a station with for transfers
/// (decision 81), each with how far away it is. An equatable view of what
/// it lists: the game loop replaces the world every tick, and an open
/// native menu drawn again is rebuilt, back to its top (TestFlight 54.1).
private struct TransferLinkMenu: View, Equatable {
    let session: GameSession
    let choices: [MenuChoice<StationID>]
    let language: DisplayLanguage

    nonisolated static func == (lhs: TransferLinkMenu, rhs: TransferLinkMenu) -> Bool {
        lhs.session === rhs.session && lhs.choices == rhs.choices && lhs.language == rhs.language
    }

    var body: some View {
        Menu {
            ForEach(choices) { candidate in
                Button {
                    session.linkSelectedStationForTransfer(with: candidate.id)
                } label: {
                    Text(verbatim: candidate.title)
                }
            }
        } label: {
            Label {
                Text(verbatim: language.text("Link for Transfers", "設為轉乘"))
            } icon: {
                Image(systemName: "link")
            }
        }
        .accessibilityIdentifier("station.linkTransfer")
    }
}

/// Decision 332: on the station and line cards, how many riders take a
/// scooter or a car instead, and below it what brings most of them back.
struct ModeShiftRow: View {
    let summary: ModeShiftSummary
    let text: String
    let language: DisplayLanguage

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: text)
                    .monospacedDigit()
                if summary.reason != .nearby {
                    Text(verbatim: summary.reasonText(in: language))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: summary.symbol)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }
}

/// Decision 1628. The direction is local to this card. Its rows only
/// receive display values, including when SwiftUI measures a narrow list.
private struct StationHighSpeedBoard: View {
    let board: StationDepartureBoardAdvisor
    @State private var selection: ShinkansenDirection?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let direction = selection ?? board.initialDirection
        let rows = board.rows(direction)
        let stacked = typeSize.isAccessibilitySize
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: board.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                let layout = stacked
                    ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
                layout {
                    choice(.westbound, board.down, selected: direction)
                    choice(.eastbound, board.up, selected: direction)
                }
                VStack(alignment: .leading, spacing: 8) {
                    if rows.isEmpty {
                        Text(verbatim: board.empty)
                            .font(.footnote)
                            .foregroundStyle(AlongTheme.darkColors.textSecondary)
                    }
                    ForEach(rows) { @Sendable row in
                        StationHighSpeedRow(row: row, stacked: stacked)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(AlongTheme.darkColors.canvasBackdrop, in: RoundedRectangle(cornerRadius: 10))
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("station.highSpeedBoard")
        }
    }

    private func choice(_ direction: ShinkansenDirection, _ label: String, selected: ShinkansenDirection) -> some View {
        Button {
            selection = direction
        } label: {
            Text(verbatim: label)
                .font(.subheadline.bold())
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(direction == selected ? Theme.onPrimary : Theme.textPrimary)
                .background(direction == selected ? Theme.primary : Theme.chip, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(direction == selected ? .isSelected : [])
        .accessibilityIdentifier(direction == .westbound ? "station.highSpeedBoard.down" : "station.highSpeedBoard.up")
    }
}

private struct StationHighSpeedRow: View {
    let row: StationDepartureBoardAdvisor.Row
    let stacked: Bool
    private var colors: AlongColors { AlongTheme.darkColors }

    private var statusColor: Color {
        switch row.status {
        case .onTime: colors.statusGreen
        case .delayed: colors.statusOrange
        case .departing: colors.accentTeal
        case .departed: colors.textSecondary
        }
    }

    var body: some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        VStack(alignment: .leading, spacing: 4) {
            layout {
                Text(verbatim: row.departureHHMM)
                    .font(.system(.headline, design: .monospaced))
                    .foregroundStyle(colors.accentAmber)
                    .layoutPriority(1)
                Text(verbatim: row.service)
                    .font(.caption.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .foregroundStyle(colors.onAccentTeal)
                    .background(colors.accentTeal, in: RoundedRectangle(cornerRadius: 4))
                Text(verbatim: row.numberText)
                    .font(.subheadline.bold())
            }
            Text(verbatim: row.destination)
                .font(.body.bold())
            layout {
                Text(verbatim: row.platform)
                    .foregroundStyle(colors.textSecondary)
                Text(verbatim: row.statusText)
                    .bold()
                    .foregroundStyle(statusColor)
            }
            .font(.footnote)
        }
        .monospacedDigit()
        .foregroundStyle(colors.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(colors.surfaceInset, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("station.highSpeedBoard.row.\(row.id)")
    }
}

/// Decision 1076 (SMALLSF-STATION-PIDS) & Decision 1094 (REF-NIGHT-BOARD-HUD):
/// full-screen concourse live departure board ("TV mode") with one-tap toggle
/// between TRA classic Solari split-flap and modern luminous LED styles,
/// automatic night high-contrast LED mode synced with Decision 1083, and
/// per-second arrival countdowns. Reads directly from `session.world` so the
/// clock, countdowns and delay badges stay live.
private struct StationPIDSBoardView: View {
    let session: GameSession
    let stationID: StationID
    @AppStorage(StationPIDSBoard.DisplayStyle.storageKey)
    private var displayStyle: StationPIDSBoard.DisplayStyle = StationPIDSBoard.DisplayStyle.defaultStyle
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let language = session.language
        let board = StationPIDSBoard(world: session.world, station: stationID, language: language)
        let visualTheme = board.visualTheme(for: displayStyle)
        let palette = BoardPalette(theme: visualTheme)
        ZStack {
            palette.background
                .ignoresSafeArea()
            VStack(spacing: 0) {
                headerBar(board: board, visualTheme: visualTheme, palette: palette, language: language)
                Divider()
                    .overlay(palette.divider)
                if let reason = board.emptyReason {
                    emptyView(reason: reason, palette: palette, language: language)
                } else {
                    boardContent(board: board, visualTheme: visualTheme, palette: palette, language: language)
                }
            }
        }
        .preferredColorScheme(visualTheme.isDark ? .dark : .light)
        .accessibilityIdentifier("station.pids.board")
    }

    private func headerBar(
        board: StationPIDSBoard,
        visualTheme: StationPIDSBoard.VisualTheme,
        palette: BoardPalette,
        language: DisplayLanguage
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(palette.liveDot)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(verbatim: StationPIDSBoard.concourseSubtitle(in: language))
                        .font(.caption.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(palette.subtitle)
                        .lineLimit(1)
                    if visualTheme.isNightHighContrast {
                        HStack(spacing: 3) {
                            Image(systemName: "moon.stars.fill")
                                .font(.caption2.weight(.semibold))
                                .accessibilityHidden(true)
                            Text(verbatim: StationPIDSBoard.nightHighContrastBadgeTitle(in: language))
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(palette.clockText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.clockText.opacity(0.14), in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.clockText.opacity(0.4), lineWidth: 1))
                        .lineLimit(1)
                        .fixedSize()
                        .accessibilityIdentifier("station.pids.nightBadge")
                    }
                }
                Text(verbatim: board.stationName)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityIdentifier("station.pids.stationName")
            }
            Spacer(minLength: 8)
            headerClock(board: board, visualTheme: visualTheme, palette: palette)
            styleToggleButton(palette: palette, language: language)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(palette.controlFill, in: Circle())
                    .overlay(Circle().strokeBorder(palette.controlBorder, lineWidth: 1))
            }
            .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 36, height: 36), reach: 4))
            .accessibilityLabel(Text(verbatim: StationPIDSBoard.closeTitle(in: language)))
            .accessibilityIdentifier("station.pids.close")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private func headerClock(
        board: StationPIDSBoard,
        visualTheme: StationPIDSBoard.VisualTheme,
        palette: BoardPalette
    ) -> some View {
        if visualTheme == .splitFlap {
            SplitFlapTile(
                text: board.currentTimeText,
                font: .headline.monospacedDigit().weight(.bold),
                textColor: palette.clockText,
                horizontalPadding: 10,
                verticalPadding: 6,
                countsDown: false,
                reduceMotion: reduceMotion
            )
            .accessibilityIdentifier("station.pids.clock")
        } else {
            Text(verbatim: board.currentTimeText)
                .font(.headline.monospacedDigit().weight(.bold))
                .foregroundStyle(palette.clockText)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: board.currentTimeText)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(palette.clockFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(palette.clockBorder, lineWidth: 1)
                )
                .accessibilityIdentifier("station.pids.clock")
        }
    }

    private func styleToggleButton(palette: BoardPalette, language: DisplayLanguage) -> some View {
        Button {
            withAnimation(MotionRule.change.running(reduceMotion: reduceMotion)?.animation) {
                displayStyle = displayStyle.toggled
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: displayStyle.symbolName)
                    .font(.caption.weight(.bold))
                Text(verbatim: displayStyle.title(in: language))
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.toggleText)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(palette.toggleFill, in: Capsule())
            .overlay(Capsule().strokeBorder(palette.toggleBorder, lineWidth: 1))
            .fixedSize()
        }
        .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 76, height: 36), reach: 4))
        .accessibilityLabel(Text(verbatim: displayStyle.switchAccessibilityLabel(in: language)))
        .accessibilityIdentifier("station.pids.styleToggle")
    }

    private func boardContent(
        board: StationPIDSBoard,
        visualTheme: StationPIDSBoard.VisualTheme,
        palette: BoardPalette,
        language: DisplayLanguage
    ) -> some View {
        let isWide = horizontalSizeClass == .regular
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if isWide {
                    wideColumnHeaders(palette: palette, language: language)
                }
                VStack(spacing: 10) {
                    ForEach(board.entries) { entry in
                        if isWide {
                            wideRow(entry, visualTheme: visualTheme, palette: palette, language: language)
                        } else {
                            compactRow(entry, visualTheme: visualTheme, palette: palette, language: language)
                        }
                    }
                }
                if let footer = board.footerText(in: language) {
                    Text(verbatim: footer)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 4)
                        .accessibilityIdentifier("station.pids.footer")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
    }

    private func wideColumnHeaders(palette: BoardPalette, language: DisplayLanguage) -> some View {
        HStack(spacing: 14) {
            Text(verbatim: StationPIDSBoard.departureColumnTitle(in: language))
                .frame(width: 112, alignment: .leading)
            Text(verbatim: StationPIDSBoard.lineColumnTitle(in: language))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: StationPIDSBoard.destinationColumnTitle(in: language))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: StationPIDSBoard.platformColumnTitle(in: language))
                .frame(width: 88, alignment: .center)
            Text(verbatim: StationPIDSBoard.statusColumnTitle(in: language))
                .frame(width: 148, alignment: .trailing)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(palette.textSecondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }

    private func wideRow(
        _ entry: StationPIDSBoard.Entry,
        visualTheme: StationPIDSBoard.VisualTheme,
        palette: BoardPalette,
        language: DisplayLanguage
    ) -> some View {
        let lineColor = Palette.lineColor(entry.line, custom: entry.lineColor, among: session.world.lines)
        return HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(lineColor)
                .frame(width: 5)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 5) {
                departureTimeView(entry, visualTheme: visualTheme, palette: palette)
                HStack(spacing: 5) {
                    if let scheduled = entry.scheduledTimeText {
                        Text(verbatim: scheduled)
                            .font(.caption2.monospacedDigit())
                            .strikethrough()
                            .foregroundStyle(palette.textSecondary)
                    }
                    countdownBadge(entry, visualTheme: visualTheme, palette: palette, language: language)
                }
            }
            .frame(width: 104, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    LineCodeBadge(code: entry.lineCode, color: lineColor, size: .small)
                    Text(verbatim: entry.lineName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                }
                Text(verbatim: trainSubtitle(entry))
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            destinationView(entry, visualTheme: visualTheme, palette: palette, language: language)
                .frame(maxWidth: .infinity, alignment: .leading)

            platformBadge(entry.platformNumber, visualTheme: visualTheme, palette: palette, language: language)
                .frame(width: 88, alignment: .center)

            statusBadge(entry.status, shouldPulse: entry.countdownPhase.shouldPulse, palette: palette, language: language)
                .frame(width: 148, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(rowBackground(visualTheme: visualTheme, palette: palette))
        .overlay(
            RoundedRectangle(cornerRadius: visualTheme == .splitFlap ? 8 : 12, style: .continuous)
                .strokeBorder(entry.status.isUrgent ? palette.urgentBorder : palette.rowBorder, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: entry.accessibilitySummary(in: language)))
        .accessibilityIdentifier("station.pids.row")
    }

    private func compactRow(
        _ entry: StationPIDSBoard.Entry,
        visualTheme: StationPIDSBoard.VisualTheme,
        palette: BoardPalette,
        language: DisplayLanguage
    ) -> some View {
        let lineColor = Palette.lineColor(entry.line, custom: entry.lineColor, among: session.world.lines)
        return HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(lineColor)
                .frame(width: 5)
                .padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 6) {
                    departureTimeView(entry, visualTheme: visualTheme, palette: palette)
                    if let scheduled = entry.scheduledTimeText {
                        Text(verbatim: scheduled)
                            .font(.caption.monospacedDigit())
                            .strikethrough()
                            .foregroundStyle(palette.textSecondary)
                    }
                    countdownBadge(entry, visualTheme: visualTheme, palette: palette, language: language)
                    Spacer(minLength: 4)
                    statusBadge(entry.status, shouldPulse: entry.countdownPhase.shouldPulse, palette: palette, language: language)
                }
                HStack(alignment: .center, spacing: 8) {
                    destinationView(entry, visualTheme: visualTheme, palette: palette, language: language)
                    Spacer(minLength: 4)
                    if let number = entry.platformNumber {
                        platformBadge(number, visualTheme: visualTheme, palette: palette, language: language)
                    }
                }
                HStack(spacing: 6) {
                    LineCodeBadge(code: entry.lineCode, color: lineColor, size: .small)
                    Text(verbatim: entry.lineName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Text(verbatim: "·")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                    Text(verbatim: trainSubtitle(entry))
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(rowBackground(visualTheme: visualTheme, palette: palette))
        .overlay(
            RoundedRectangle(cornerRadius: visualTheme == .splitFlap ? 8 : 12, style: .continuous)
                .strokeBorder(entry.status.isUrgent ? palette.urgentBorder : palette.rowBorder, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: entry.accessibilitySummary(in: language)))
        .accessibilityIdentifier("station.pids.row")
    }

    @ViewBuilder
    private func rowBackground(visualTheme: StationPIDSBoard.VisualTheme, palette: BoardPalette) -> some View {
        let radius: CGFloat = visualTheme == .splitFlap ? 8 : 12
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(palette.rowFill)
            if visualTheme == .splitFlap {
                Rectangle()
                    .fill(palette.flapSeam)
                    .frame(height: 1)
                    .opacity(0.45)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    @ViewBuilder
    private func departureTimeView(
        _ entry: StationPIDSBoard.Entry,
        visualTheme: StationPIDSBoard.VisualTheme,
        palette: BoardPalette
    ) -> some View {
        let color = entry.status.isDelayed ? palette.warning : palette.timeText
        if visualTheme == .splitFlap {
            SplitFlapTile(
                text: entry.departureTimeText,
                font: .title3.monospacedDigit().weight(.bold),
                textColor: color,
                horizontalPadding: 7,
                verticalPadding: 3,
                countsDown: false,
                reduceMotion: reduceMotion
            )
        } else {
            Text(verbatim: entry.departureTimeText)
                .font(.title3.monospacedDigit().weight(.bold))
                .foregroundStyle(color)
        }
    }

    @ViewBuilder
    private func destinationView(
        _ entry: StationPIDSBoard.Entry,
        visualTheme: StationPIDSBoard.VisualTheme,
        palette: BoardPalette,
        language: DisplayLanguage
    ) -> some View {
        if visualTheme == .splitFlap {
            SplitFlapTile(
                text: entry.destinationText(in: language),
                font: .headline.weight(.bold),
                textColor: palette.textPrimary,
                horizontalPadding: 8,
                verticalPadding: 4,
                countsDown: false,
                reduceMotion: reduceMotion,
                fillsWidth: false
            )
        } else {
            Text(verbatim: entry.destinationText(in: language))
                .font(.headline.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private func countdownBadge(
        _ entry: StationPIDSBoard.Entry,
        visualTheme: StationPIDSBoard.VisualTheme,
        palette: BoardPalette,
        language: DisplayLanguage
    ) -> some View {
        let text = entry.liveCountdownText(in: language)
        let phase = entry.countdownPhase
        let color: Color = switch phase {
        case .boarding, .imminent: palette.urgentText
        case .approaching: palette.clockText
        case .scheduled: palette.textSecondary
        }

        if visualTheme == .splitFlap {
            HStack(spacing: 4) {
                if phase.shouldPulse {
                    PIDSPulseDot(color: color, reduceMotion: reduceMotion)
                }
                SplitFlapTile(
                    text: text,
                    font: .caption.monospacedDigit().weight(.bold),
                    textColor: color,
                    horizontalPadding: 6,
                    verticalPadding: 2,
                    countsDown: true,
                    reduceMotion: reduceMotion
                )
            }
            .fixedSize()
        } else {
            HStack(spacing: 4) {
                if phase.shouldPulse {
                    PIDSPulseDot(color: color, reduceMotion: reduceMotion)
                }
                Text(verbatim: text)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(color)
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                    .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: text)
            }
            .padding(.horizontal, phase == .scheduled ? 0 : 6)
            .padding(.vertical, phase == .scheduled ? 0 : 2)
            .background(
                phase == .scheduled ? Color.clear : color.opacity(visualTheme == .ledNight ? 0.16 : 0.12),
                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(phase == .scheduled ? Color.clear : color.opacity(0.45), lineWidth: 1)
            )
            .fixedSize()
        }
    }

    private func trainSubtitle(_ entry: StationPIDSBoard.Entry) -> String {
        if entry.trainName.isEmpty {
            return entry.trainTypeText
        }
        return "\(entry.trainTypeText) · \(entry.trainName)"
    }

    @ViewBuilder
    private func platformBadge(
        _ number: Int?,
        visualTheme: StationPIDSBoard.VisualTheme,
        palette: BoardPalette,
        language: DisplayLanguage
    ) -> some View {
        if let number {
            let label = language.text("Platform \(number)", "第 \(number) 月台")
            if visualTheme == .splitFlap {
                SplitFlapTile(
                    text: label,
                    font: .caption.monospacedDigit().weight(.bold),
                    textColor: palette.platformText,
                    horizontalPadding: 8,
                    verticalPadding: 4,
                    countsDown: false,
                    reduceMotion: reduceMotion
                )
                .fixedSize()
            } else {
                Text(verbatim: label)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(palette.platformText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.platformFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(palette.platformBorder, lineWidth: 1)
                    )
                    .fixedSize()
            }
        } else {
            Text(verbatim: "—")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func statusBadge(
        _ status: StationPIDSBoard.Status,
        shouldPulse: Bool,
        palette: BoardPalette,
        language: DisplayLanguage
    ) -> some View {
        let tint: Color = switch status {
        case .boarding, .arriving: palette.urgentText
        case .onTime: palette.success
        case .delayed(let minutes, _): minutes >= 5 ? palette.error : palette.warning
        }
        return HStack(spacing: 4) {
            if shouldPulse {
                PIDSPulseDot(color: tint, reduceMotion: reduceMotion)
            }
            Text(verbatim: status.badgeText(in: language))
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tint.opacity(0.16), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.5), lineWidth: 1))
        .fixedSize()
    }

    private func emptyView(
        reason: StationPIDSBoard.EmptyReason,
        palette: BoardPalette,
        language: DisplayLanguage
    ) -> some View {
        VStack(spacing: 14) {
            Image(systemName: reason == .noOperatingLines ? "tram.fill" : "clock")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            Text(verbatim: reason.title(in: language))
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            Text(verbatim: reason.detail(in: language))
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("station.pids.empty")
    }
}

/// Decision 1094: colour palette resolved from ``StationPIDSBoard.VisualTheme``.
private struct BoardPalette {
    let background: Color
    let divider: Color
    let rowFill: Color
    let rowBorder: Color
    let urgentBorder: Color
    let flapSeam: Color
    let textPrimary: Color
    let textSecondary: Color
    let subtitle: Color
    let liveDot: Color
    let timeText: Color
    let clockText: Color
    let clockFill: Color
    let clockBorder: Color
    let toggleText: Color
    let toggleFill: Color
    let toggleBorder: Color
    let controlFill: Color
    let controlBorder: Color
    let platformText: Color
    let platformFill: Color
    let platformBorder: Color
    let urgentText: Color
    let success: Color
    let warning: Color
    let error: Color

    init(theme: StationPIDSBoard.VisualTheme) {
        switch theme {
        case .splitFlap:
            // Classic TRA Solari split-flap: matte charcoal housing, warm ivory & amber-gold lettering.
            background = Self.rgb(0x111316)
            divider = Self.rgb(0x2A2F37)
            rowFill = Self.rgb(0x181C21)
            rowBorder = Self.rgb(0x2D333B)
            urgentBorder = Self.rgb(0xFFC44D, opacity: 0.7)
            flapSeam = Self.rgb(0x07080A)
            textPrimary = Self.rgb(0xF7F3E6)
            textSecondary = Self.rgb(0xA6A39A)
            subtitle = Self.rgb(0xFFC44D)
            liveDot = Self.rgb(0xFFC44D)
            timeText = Self.rgb(0xFFC44D)
            clockText = Self.rgb(0xFFC44D)
            clockFill = Self.rgb(0x1E2228)
            clockBorder = Self.rgb(0x383E47)
            toggleText = Self.rgb(0xF7F3E6)
            toggleFill = Self.rgb(0x22272F)
            toggleBorder = Self.rgb(0x444B56)
            controlFill = Self.rgb(0x22272F)
            controlBorder = Self.rgb(0x3C424C)
            platformText = Self.rgb(0xFFC44D)
            platformFill = Self.rgb(0x232830)
            platformBorder = Self.rgb(0x454C57)
            urgentText = Self.rgb(0xFFC44D)
            success = Self.rgb(0x5CE08A)
            warning = Self.rgb(0xFFB443)
            error = Self.rgb(0xFF6B6B)
        case .ledDay:
            // Modern daytime LED concourse board: crisp, bright and airy.
            background = Theme.background
            divider = Theme.panelBorder
            rowFill = Theme.panel
            rowBorder = Theme.panelBorder
            urgentBorder = Theme.primary.opacity(0.65)
            flapSeam = Color.clear
            textPrimary = Theme.textPrimary
            textSecondary = Theme.textSecondary
            subtitle = Theme.primary
            liveDot = Theme.primary
            timeText = Theme.textPrimary
            clockText = Theme.primary
            clockFill = Theme.panel
            clockBorder = Theme.panelBorder
            toggleText = Theme.textPrimary
            toggleFill = Theme.panel
            toggleBorder = Theme.panelBorder
            controlFill = Theme.panel
            controlBorder = Theme.panelBorder
            platformText = Theme.onAccent
            platformFill = Theme.accent
            platformBorder = Color.clear
            urgentText = Theme.primary
            success = Theme.success
            warning = Theme.warning
            error = Theme.error
        case .ledNight:
            // Night high-contrast luminous LED (synced with Decision 1083):
            // pitch-black housing + glowing warm amber, emerald green & signal red.
            background = Self.rgb(0x07090D)
            divider = Self.rgb(0x1D2838)
            rowFill = Self.rgb(0x10151E)
            rowBorder = Self.rgb(0x202D40)
            urgentBorder = Self.rgb(0x34E88A, opacity: 0.72)
            flapSeam = Color.clear
            textPrimary = Self.rgb(0xF4F7FC)
            textSecondary = Self.rgb(0x9BAAC2)
            subtitle = Self.rgb(0x34E88A)
            liveDot = Self.rgb(0x34E88A)
            timeText = Self.rgb(0xFFB833)
            clockText = Self.rgb(0xFFB833)
            clockFill = Self.rgb(0x131A26)
            clockBorder = Self.rgb(0xFFB833, opacity: 0.45)
            toggleText = Self.rgb(0xF4F7FC)
            toggleFill = Self.rgb(0x141C29)
            toggleBorder = Self.rgb(0x2F415B)
            controlFill = Self.rgb(0x141C29)
            controlBorder = Self.rgb(0x2B3B52)
            platformText = Self.rgb(0x07090D)
            platformFill = Self.rgb(0xFFB833)
            platformBorder = Self.rgb(0xFFD27A, opacity: 0.6)
            urgentText = Self.rgb(0x34E88A)
            success = Self.rgb(0x34E88A)
            warning = Self.rgb(0xFFA630)
            error = Self.rgb(0xFF5C5C)
        }
    }

    private static func rgb(_ hex: UInt32, opacity: Double = 1) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// Decision 1094: mechanical Solari split-flap plate with upper/lower shading,
/// horizontal center split seam, side hinge pins and Reduce-Motion-aware numeric
/// flip transitions (``MotionRule/press``).
private struct SplitFlapTile: View {
    let text: String
    let font: Font
    let textColor: Color
    var horizontalPadding: CGFloat = 8
    var verticalPadding: CGFloat = 4
    var countsDown: Bool = false
    let reduceMotion: Bool
    var fillsWidth: Bool = false

    var body: some View {
        Text(verbatim: text)
            .font(font)
            .foregroundStyle(textColor)
            .lineLimit(1)
            .contentTransition(reduceMotion ? .identity : .numericText(countsDown: countsDown))
            .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: text)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
            .background {
                VStack(spacing: 0) {
                    Color(red: 0x25 / 255.0, green: 0x2A / 255.0, blue: 0x32 / 255.0)
                    Color(red: 0x17 / 255.0, green: 0x1B / 255.0, blue: 0x20 / 255.0)
                }
            }
            .overlay {
                // Horizontal split-flap seam line + left/right mechanical hinge notches.
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(Color(red: 0x07 / 255.0, green: 0x08 / 255.0, blue: 0x0A / 255.0))
                        .frame(width: 2, height: 5)
                    Rectangle()
                        .fill(Color(red: 0x07 / 255.0, green: 0x08 / 255.0, blue: 0x0A / 255.0).opacity(0.82))
                        .frame(height: 1)
                    Rectangle()
                        .fill(Color(red: 0x07 / 255.0, green: 0x08 / 255.0, blue: 0x0A / 255.0))
                        .frame(width: 2, height: 5)
                }
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color(red: 0x3A / 255.0, green: 0x41 / 255.0, blue: 0x4B / 255.0), lineWidth: 1)
            )
    }
}

/// Decision 1094: gentle live pulse indicator for boarding/imminent departures.
/// Stays static when Reduce Motion is enabled (Decision 253 / `.agents/skills/motion`).
private struct PIDSPulseDot: View {
    let color: Color
    let reduceMotion: Bool

    var body: some View {
        if reduceMotion {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
        } else {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .phaseAnimator([false, true]) { content, dimmed in
                    content.opacity(dimmed ? 0.3 : 1.0)
                } animation: { _ in
                    MotionRule.builtRing.animation
                }
                .accessibilityHidden(true)
        }
    }
}

/// Decision 1091: lazily loads `real_coaches.json` once off the main actor
/// for the station panel's off-station feeder-bus card.
private final class StationBusTransferCoachCache: @unchecked Sendable {
    static let shared = StationBusTransferCoachCache()

    private let lock = NSLock()
    private var loaded = false
    private var cached: RealCoaches?

    func coachesIfNeeded(for world: GameWorld) -> RealCoaches? {
        guard world.geoAnchor != nil else { return nil }
        lock.lock()
        if loaded {
            let result = cached
            lock.unlock()
            return result
        }
        lock.unlock()

        let name = RealCoaches.file as NSString
        let decoded: RealCoaches?
        if let url = Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension),
           let data = try? Data(contentsOf: url) {
            decoded = try? RealCoaches(data: data)
        } else {
            decoded = nil
        }

        lock.lock()
        if !loaded {
            cached = decoded
            loaded = true
        }
        let result = cached
        lock.unlock()
        return result
    }
}

