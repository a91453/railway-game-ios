import Charts
import GameCore
import GamePresentation
import SwiftUI

/// Service lines (Phase 4 Stage R): every line and whether it runs now; for
/// the selected line, each of its services (its own and its patterns) with
/// the trains it is set to run at each level, what it can run and how far
/// apart, its trains, and stretches no service covers; whether it is a
/// ring (decision 49); its stops (Stage C2); adding patterns and assigning
/// the selected train; and picking stations for a new line. At the top, the traffic control switch (Phase
/// 4.6 Stage T) and the service day's bands (Stage C2).
///
/// Shown in a sheet that leaves the map usable at half height, so stations
/// can be selected for a new line while it is open. Everything shown is
/// read from `session.world` when the view is drawn. The blueprint planner
/// (1627) keeps its trial and undo entirely on its own page.
struct LinesPanel: View {
    let session: GameSession

    init(session: GameSession) {
        self.session = session
        // Decision 481: opened on the line's page when a line is opened,
        // with no slide as the panel comes in.
        _path = State(initialValue: LinesPanelPage.path([], opened: session.openedLine != nil))
    }
    /// Closes it (decision 106: shown beside the map, not presented, so
    /// the environment's dismiss would do nothing).
    @Environment(GameScreenState.self) private var screen
    /// Decision 1848: over the 3D map a new line's stations are picked with
    /// this panel put away, the map's draft bar in its place.
    @Environment(\.onMap3D) private var onMap3D
    /// Decision 1947: the 3D map's network overview, which a line's page
    /// opens at its line; `nil` on the 2D map, which has none.
    @Environment(NetworkOverviewState.self) private var overview: NetworkOverviewState?
    @State private var patternFirst = 0
    @State private var patternLast = 1
    @State private var patternExpress = false
    /// The name being typed for the selected line, while its rename alert
    /// is up.
    @State private var renamingLine: String?
    /// Decision 1308: discard the snapshot when the dialog closes.
    @State private var lineRemoval: LineRemovalConfirmation?
    /// Decision 557: the real depot being offered to the selected line.
    @State private var realDepotOffer: RealLineDepotOffer?
    /// Decision 605: the rebuild as real being offered to the selected line.
    @State private var realRebuildOffer: RealLineRebuildOffer?
    /// Decision 1761: the latest timetable being offered to the selected line.
    @State private var timetableRefreshOffer: RealLineTimetableRefreshOffer?
    /// The panel removal asking first (UI review 2026-10-28, A): Undo is
    /// emptied by the next tick, and the panel leaves the game running.
    @State private var confirmingPanelRemoval: RemovalConfirmation?
    /// Decision 216: the code being typed for the selected line, while its
    /// alert is up.
    @State private var editingCode: String?
    /// Decision 216: redraws the badges and colours when the line palette
    /// changes.
    @AppStorage(LinePalette.key) private var linePalette: LinePalette = .standard
    /// How often a train should come, for the selected line's trains
    /// (decision 101).
    @State private var staffHeadway: Int64 = 10
    /// The type and the cars of the trains a line is staffed with or re-formed
    /// into (decision 180); `nil`: the line's own pick.
    @State private var staffType: TrainType?
    @State private var staffCars = 1
    /// Decision 224 (2A): whether the train types' showroom is open.
    @State private var showsCatalog = false
    /// Decision 960: the type a line that runs changes its trains to,
    /// chosen afresh on each line; and whether its showroom is open.
    @State private var refitType: TrainType?
    @State private var showsRefitCatalog = false
    @State private var refitCars = 4
    /// Decision 179: how the lines are ordered, or `nil` for the order
    /// they were made in.
    @State private var lineSort: LineReportSort?
    /// The order the lines were sorted in when the panel opened, the sort
    /// changed or the player asked (decision 184, later): kept while the
    /// game runs, so a list by profit, riders or load does not move under
    /// the finger at midnight.
    @State private var lineOrder: [LineID]?
    /// What the selected line shows that only a command changes, kept
    /// while the game runs (decision 184, later).
    @State private var memo = LinePanelMemo()
    /// Mac playtest C2: the line whose page ``memo`` made ready last, so
    /// the page is drawn again once it is.
    @State private var preparedPage: LineID?
    /// Its fares, costs and why it loses money, kept for a command and a
    /// game day (decision 194).
    @State private var lossMemo = LineLossMemo()
    @State private var satisfactionMemo = LineSatisfactionMemo()
    /// Decision 332: who rides or drives instead of taking the selected
    /// line, worked out off the main actor as the station panel's
    /// ridership is, from every station's day.
    @State private var modeShift: (key: LineModeShiftKey, value: ModeShiftSummary?)?
    /// Decision 184: the name typed to find a line, and which lines show.
    @State private var lineSearch = ListSearch()
    @State private var lineFilter: LineFilter = .all
    /// Decision 486: whether the search field is open over a short panel,
    /// where it waits behind a button.
    @State private var searchOpened = false
    @FocusState private var searchFocused: Bool
    /// Decision 481: the pages over the list of lines; the line page
    /// follows ``GameSession/openedLine``.
    @State private var path: [LinesPanelPage] = []
    /// Decision 481, later: the line whose page was left, for the list to
    /// scroll back to it.
    @State private var returningTo: LineID?
    /// Decision 481, later: the groups of a long list folded away
    /// (``LineGroup/stored(_:)``); all open at first.
    @AppStorage("linesPanel.foldedGroups") private var storedFoldedGroups = ""
    /// Decision 206: whether the selected line's train diagram is open.
    @State private var showsDiagram = false
    /// The leg whose route list is open (player's report on 154).
    @State private var routeChoosing: RouteChoosing?
    /// Decision 1606: selected service lane (`nil` = shared) while editing
    /// routes of a four-track line (`line.hasRouteLanes`).
    @State private var routeLaneChoice: RouteLaneSelection?
    /// Decision 512: whether the selected line's train roster is open.
    @State private var showsRoster = false
    /// Decision 1344: whether the selected line's service capacity
    /// estimate is open (decision 1315).
    @State private var showsCapacity = false
    /// Decision 1344: whether the selected line's gradient profile is open
    /// (decision 1317).
    @State private var showsProfile = false
    /// Decision 1195: Melody Workshop & Sound Hub modal sheet.
    @State private var soundHub: MelodyWorkshopSheet?
    /// Decision 1834: the line whose trains' appearance is being chosen.
    @State private var appearanceChoosing: TrainAppearanceChoosing?
    /// Decision 779: the page of a line's page shown, kept while the arrows
    /// go to the line before or after; the overview again once the list
    /// is back.
    @State private var linePage: LineDetailPage = .overview
    /// Decision 779: the line page's width, measured; `nil` until it is.
    @State private var linePageWidth: CGFloat?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Decision 1258: the line page's figures and stops in the shared
    /// palette (``AlongTheme``): its metric tiles, status colours and badge.
    @Environment(\.alongTheme) private var theme
    /// Decision 196, later: the player's choice for the "Advanced" switch,
    /// or `nil` for the device's default (folded on a phone).
    @AppStorage("linesPanel.showsAdvanced") private var storedShowsAdvanced: Bool?
    /// Decision 201, later: whether the card about track numbers and
    /// routes has been seen.
    @AppStorage(RouteHint.seenKey) private var routeHintSeen = false
    /// Decision 1890: whether the line about trains' appearances was seen.
    @AppStorage(TrainAppearanceHint.seenKey) private var appearanceHintSeen = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Target headways offered in the menu, in minutes.
    private static let targets: [Int64] = [5, 10, 15, 20, 30, 60]
    /// Where the panel scrolls once the new line's form comes first
    /// (decision 299): its Pick on Map button, under the draft's summary.
    private static let draftAnchor = "line.draft.anchor"

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                Form { FormParts(host: self) }
                    .modifier(FormFace(host: self))
                    .modifier(FormScrolls(host: self, proxy: proxy))
            }
            .modifier(RootPage(host: self))
        }
        .modifier(PathWatches(host: self))
        .modifier(PanelWatches(host: self))
    }

    // Decision 2271: a section or a group of modifiers is a type of its own,
    // so this view's type stays shallow: the runtime works a type out by
    // recursion on the main thread's 1 MB of stack.

    private struct FormParts: View {
        let host: LinesPanel
        var body: some View { host.formParts }
    }

    private struct FormFace: ViewModifier {
        let host: LinesPanel
        func body(content: Content) -> some View { host.formFace(content) }
    }

    private struct FormScrolls: ViewModifier {
        let host: LinesPanel
        let proxy: ScrollViewProxy
        func body(content: Content) -> some View { host.formScrolls(content, proxy) }
    }

    private struct RootPage: ViewModifier {
        let host: LinesPanel
        func body(content: Content) -> some View { host.rootPage(content) }
    }

    private struct PathWatches: ViewModifier {
        let host: LinesPanel
        func body(content: Content) -> some View { host.pathWatches(content) }
    }

    private struct PanelWatches: ViewModifier {
        let host: LinesPanel
        func body(content: Content) -> some View { host.panelWatches(content) }
    }

    private struct DraftPart: View {
        let host: LinesPanel
        var body: some View { host.draftSection }
    }

    private struct TrainsPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.trainsSection(line) }
    }

    private struct FeedbackPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.lineFeedbackSections(line) }
    }

    private struct BuyablePart: View {
        let host: LinesPanel
        var body: some View { host.buyableLinesSection }
    }

    private struct NetworkPart: View {
        let host: LinesPanel
        var body: some View { host.networkSection }
    }

    private struct ServiceDayPart: View {
        let host: LinesPanel
        var body: some View { host.serviceDaySection }
    }

    private struct LinesPart: View {
        let host: LinesPanel
        var body: some View { host.linesSection }
    }

    private struct AdvancedPart: View {
        let host: LinesPanel
        var body: some View { host.advancedSection }
    }

    private struct HoursPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.serviceHoursSection(line) }
    }

    private struct RealRebuildPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.realRebuildSection(line) }
    }

    private struct DepotPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.depotSection(line) }
    }

    private struct SettingsPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.lineSection(line) }
    }

    private struct OperatingPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.operatingSection(line) }
    }

    private struct LoadPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.loadSection(line) }
    }

    private struct StopsPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.stopsSection(line) }
    }

    private struct ServicesPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.servicesSections(line) }
    }

    private struct SummaryPart: View {
        let host: LinesPanel
        let line: ServiceLine
        var body: some View { host.lineSummarySection(line) }
    }

    private struct InlineControlsPart: View {
        let host: LinesPanel
        var body: some View { host.inlineControlsSection }
    }

    private struct ListedPart: View {
        let host: LinesPanel
        var body: some View { host.listedLines }
    }

    private struct EntriesPart: View {
        let host: LinesPanel
        var body: some View { host.entriesSection }
    }

    private struct ListControlsPart: View {
        let host: LinesPanel
        var body: some View { host.listControls }
    }

    private struct LinePage: View {
        let host: LinesPanel
        var body: some View { host.lineDetailPage }
    }

    private struct NetworkPage: View {
        let host: LinesPanel
        var body: some View { host.networkPage }
    }

    private struct ForSalePage: View {
        let host: LinesPanel
        var body: some View { host.forSalePage }
    }

    private struct AirRoutesListPage: View {
        let host: LinesPanel
        var body: some View { host.airRoutesPage }
    }

    /// The first page's sections.
    @ViewBuilder
    private var formParts: some View {
        if listsLinesFirst {
            // Decision 196 (TestFlight 54.1): with lines made and
            // none being picked, the lines come first. Decision
            // 481: a short list, its search, filter and sort
            // pinned above it, the network's switches, Advanced,
            // a new line and the lines for sale as rows over
            // it; a line's own settings on its own page.
            // Decision 486: on a short panel, the controls in
            // one row over the lines that scrolls away with
            // them; decision 498: the lines there before the
            // other rows, so opening the panel shows some.
            ForEach(controlsStyle.parts, id: \.self) { part in
                listPart(part)
            }
        } else {
            // Decision 100: a new line first, where the panel beside
            // the map (decision 106) shows it while stations are
            // picked on the map. Decision 508: in its place, while
            // there are not two stations to pick, what is missing
            // and the button to Build.
            if let need = session.linesPanelFirstLineNeed, need.action == .build {
                firstLineSection(need)
            } else {
                DraftPart(host: self)
            }
            if session.world.lines.isEmpty, session.tutorial == nil {
                Section { blueprintLink }
            }
            // Decision 101: a line without trains offers them next.
            if let line = session.selectedLine {
                TrainsPart(host: self, line: line)
                FeedbackPart(host: self, line: line)
            }
            // Decision 336: with no line made too.
            BuyablePart(host: self)
            // Decision 759: the air routes, on their own page.
            if session.showsAirRoutes {
                Section { airRoutesLink }
            }
            NetworkPart(host: self)
            if showsAdvanced {
                ServiceDayPart(host: self)
            }
            LinesPart(host: self)
            AdvancedPart(host: self)
            if let line = session.selectedLine {
                HoursPart(host: self, line: line)
                RealRebuildPart(host: self, line: line)
                DepotPart(host: self, line: line)
                SettingsPart(host: self, line: line)
                OperatingPart(host: self, line: line)
                LoadPart(host: self, line: line)
                StopsPart(host: self, line: line)
                ServicesPart(host: self, line: line)
            }
        }
    }

    private func formFace(_ content: some View) -> some View {
        content
            .hardTopScrollEdge()
            // Decision 486: a short panel's rows take more of its width.
            .contentMargins(.horizontal, listsLinesFirst && controlsStyle == .inline ? 8 : nil, for: .scrollContent)
            // Decision 498: and less room between its sections, so the
            // first lines show under the controls' row.
            .listSectionSpacing(listsLinesFirst && controlsStyle == .inline ? .compact : .default)
            // Decision 481: what finds and orders the lines stays at the
            // top while the list scrolls under it; decision 486: not on
            // a short panel, where it left one line in view.
            .safeAreaInset(edge: .top, spacing: 0) {
                if listsLinesFirst, controlsStyle == .pinned {
                    ListControlsPart(host: self)
                }
            }
    }

    /// What scrolls the form by itself.
    private func formScrolls(_ content: some View, _ proxy: ScrollViewProxy) -> some View {
        content
            .onChange(of: searchOpened) { _, opened in
                guard opened else { return }
                Task { @MainActor in
                    await Task.yield()
                    searchFocused = true
                }
            }
            // The tutorial's targets in the form report their place on the
            // screen themselves (`tutorialPanelTarget(_:)`); the overlay
            // counts them only inside the panel.
            // Decision 188: the button a tutorial step asks for is scrolled
            // into view, below the fold on a phone once stations are picked.
            .onChange(of: RevealKey(session), initial: true) { _, key in
                guard let target = key.target else { return }
                Task { @MainActor in
                    await Task.yield()
                    withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) { proxy.scrollTo(target, anchor: .center) }
                }
            }
            // Decision 481, later: Back from a line's page leaves the
            // list where that line is, its group unfolded.
            .onChange(of: returningTo) { _, line in
                guard let line else { return }
                returningTo = nil
                if let group = session.world.line(id: line).map({ session.world.lineGroup(of: $0) }), foldedGroups.contains(group) {
                    var folded = foldedGroups
                    folded.remove(group)
                    storedFoldedGroups = LineGroup.stored(folded)
                }
                Task { @MainActor in
                    await Task.yield()
                    proxy.scrollTo(Self.rowAnchor(line), anchor: .center)
                }
            }
            // Decision 299: the first station added (or picking begun)
            // moves the new line's form from under the lines to the top;
            // the panel follows it there rather than staying where the
            // button was, among the selected line's stops.
            .onChange(of: listsLinesFirst) { was, now in
                guard was, !now else { return }
                Task { @MainActor in
                    await Task.yield()
                    withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) { proxy.scrollTo(Self.draftAnchor, anchor: .center) }
                }
            }
    }

    /// The first page's bars, its alerts and the pages over it.
    private func rootPage(_ content: some View) -> some View {
        content
            // On the tutorial's line steps picking starts by itself (the
            // reference's `openUI`), without the status line's how-to, which
            // would shrink the form: the card says it.
            .onChange(of: session.tutorial?.index, initial: true) { _, _ in
                guard let step = session.tutorial?.step, step.picksLineStops,
                      !session.isPickingLineStops, session.lineDraft.count < 2
                else { return }
                session.startPickingLineStops(announces: false)
            }
            .navigationTitle("Lines")
            .navigationBarTitleDisplayMode(.inline)
            // Decision 481: the selected line's alerts and diagram belong to
            // the page that shows its sections.
            .lineModals(of: self, active: !listsLinesFirst)
            .navigationDestination(for: LinesPanelPage.self) { page in
                switch page {
                case .line: LinePage(host: self)
                case .network: NetworkPage(host: self)
                case .forSale: ForSalePage(host: self)
                case .airRoutes: AirRoutesListPage(host: self)
                case .blueprint:
                    if let initial = BlueprintMultilineDraftAdvisor.initial {
                        BlueprintMultilinePanel(session: session, initial: initial)
                            .panelTitle(BlueprintMultilineDraftAdvisor.title(in: session.language))
                            .toolbar { doneItem }
                    }
                }
            }
            .toolbar {
                // Decision 416: the network's flow report, at the top of
                // the panel where the lines are.
                if session.showsNetworkFlowReport {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            screen.panel = .networkFlow
                        } label: {
                            Label {
                                Text(verbatim: NetworkFlowReport.title(in: session.language))
                            } icon: {
                                Image(systemName: "chart.bar.xaxis")
                            }
                            .labelStyle(.titleAndIcon)
                        }
                        .accessibilityIdentifier("lines.networkFlow")
                    }
                }
                doneItem
            }
            .safeAreaInset(edge: .bottom) {
                StatusBanner(session: session, announces: false)
            }
    }

    private func pathWatches(_ content: some View) -> some View {
        content
            // Decision 481: a line opened anywhere (a row, the map, a report)
            // shows on its own page; Back to the list closes it.
            .onChange(of: session.openedLine?.id) { _, opened in
                if opened == nil { linePage = .overview }
                let wanted = LinesPanelPage.path(path, opened: opened != nil)
                guard wanted != path else { return }
                // Reduce Motion: the page is there at once, with no slide
                // (motion skill §3).
                var transaction = Transaction()
                transaction.disablesAnimations = reduceMotion
                withTransaction(transaction) { path = wanted }
            }
            .onChange(of: path) { was, now in
                let left = was.contains(.line) && !now.contains(.line) ? session.openedLineID : nil
                session.linesPanelPathChanged(to: now)
                if let left {
                    returningTo = left
                }
            }
            // Decision 481: on the panel, not its first page, which disappears
            // under a line's page.
            .task(id: modeShiftKey) {
                await workOutModeShift(modeShiftKey)
            }
    }

    private func panelWatches(_ content: some View) -> some View {
        content
            .onAppear { sortLinesNow() }
            .onChange(of: lineSort) { sortLinesNow() }
            // The pattern's stops are indices into the selected line's:
            // another line starts from its own first two.
            .onChange(of: session.selectedLineID) {
                lineRemoval = nil
                refitType = nil
                patternFirst = 0
                patternLast = 1
                patternExpress = false
            }
            // A stop removed from the line can leave either index past its
            // last stop: the picker would show none, and adding the pattern
            // would be refused.
            .onChange(of: session.selectedLine?.stops.count) { _, count in
                guard let count, patternFirst >= count || patternLast >= count else { return }
                patternFirst = 0
                patternLast = min(1, max(0, count - 1))
            }
            // Decision 201: folding the route menus away ends their preview.
            .onChange(of: showsAdvanced) { _, shown in
                if !shown { session.endRoutePreviews() }
            }
            // Decision 376: lesson 6's guide waits for the switch.
            .onChange(of: showsAdvanced, initial: true) { _, shown in
                session.linesAdvancedDidChange(isShown: shown)
            }
            // Taps on the 2D map select again once the panel is closed. Decision
            // 1848: on the 3D map picking goes on; its draft bar ends it.
            .onDisappear {
                if !onMap3D { session.stopPickingLineStops() }
                // Decision 201: the map stops showing a leg once the
                // menu it came from is closed.
                session.endRoutePreviews()
            }
    }

    /// The panel's Done, on every page of its stack.
    private var doneItem: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Done") {
                screen.panel = nil
            }
        }
    }

    /// What decides whether the tutorial's step asks for a button the
    /// panel scrolls to: the step, and what moves the button.
    private struct RevealKey: Equatable {
        let step: String?
        let target: TutorialTarget?
        let picked: Int
        let line: LineID?

        @MainActor
        init(_ session: GameSession) {
            step = session.tutorial?.step.id
            target = session.tutorial?.step.revealsInPanel
            picked = session.lineDraft.count
            line = session.selectedLineID
        }
    }

    /// Decision 196: the lines come first once there are some, unless a
    /// new line is being picked or the tutorial leads (its steps point at
    /// the form for a new line at the top).
    private var listsLinesFirst: Bool {
        session.linesPanelListsLinesFirst
    }

    /// Decision 498: one part of the list while the lines come first.
    @ViewBuilder
    private func listPart(_ part: LinesListPart) -> some View {
        switch part {
        case .controls: InlineControlsPart(host: self)
        case .lines: ListedPart(host: self)
        case .entries: EntriesPart(host: self)
        }
    }

    /// The new line's form folded into one row while the lines come first
    /// (decision 196). Decision 1024 (the owner, 2026-11-27: 「按新路線每次
    /// 都要往下滑3次」): the row starts picking on the map at once, which
    /// puts the form at the top of the panel (``listsLinesFirst``), its
    /// Pick on Map in view, rather than unfolding it under the list.
    private var newLineButton: some View {
        Button {
            pickStationsOnMap()
        } label: {
            Label {
                Text(verbatim: session.language.text("New Line…", "新路線…"))
            } icon: {
                Image(systemName: "plus.circle")
            }
        }
        .accessibilityIdentifier("line.new")
    }

    /// Starts picking the new line's stations on the map; over the 3D map
    /// the panel makes way for them (decision 1848).
    private func pickStationsOnMap() {
        session.startPickingLineStops()
        if onMap3D { screen.panel = nil }
    }

    /// Decision 481: the rows over the short list (under it on a short
    /// panel, decision 498), one each for what is not a line: the
    /// network's switches and service day (their own page), Advanced, a
    /// new line, and the real lines for sale (their own page).
    private var entriesSection: some View {
        Section {
            if session.allows(UnlockableTool.lineDetails) {
                NavigationLink(value: LinesPanelPage.network) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: NetworkSwitches.title(in: session.language))
                            Text(verbatim: NetworkSwitches.summary(of: session.world, in: session.language))
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    } icon: {
                        Image(systemName: "point.3.connected.trianglepath.dotted")
                    }
                }
                .accessibilityIdentifier("lines.network")
                // The network's row above says what the summary would.
                advancedRows(summary: false)
            }
            newLineButton
            blueprintLink
            if !session.buyableRealLines.isEmpty || session.realLinesForSaleNote != nil {
                NavigationLink(value: LinesPanelPage.forSale) {
                    Label {
                        Text(verbatim: NetworkSwitches.forSaleTitle(count: session.buyableRealLines.count, in: session.language))
                    } icon: {
                        Image(systemName: "signature")
                    }
                }
                .accessibilityIdentifier("lines.forSale")
            }
            airRoutesLink
        }
    }

    private var blueprintLink: some View {
        NavigationLink(value: LinesPanelPage.blueprint) {
            Text(verbatim: BlueprintMultilineDraftAdvisor.title(in: session.language))
        }
        .accessibilityIdentifier("lines.blueprint")
    }

    /// Decision 759: the row that opens the air routes page, on a map
    /// with airports.
    @ViewBuilder
    private var airRoutesLink: some View {
        if session.showsAirRoutes {
            NavigationLink(value: LinesPanelPage.airRoutes) {
                Label {
                    Text(verbatim: NetworkSwitches.airRoutesTitle(flown: session.world.airRoutes.count, in: session.language))
                } icon: {
                    Image(systemName: "airplane")
                }
            }
            .accessibilityIdentifier("lines.airRoutes")
        }
    }

    private var airRoutesPage: some View {
        AirRoutesPage(session: session)
            .panelTitle(session.language.text("Air routes", "航線"))
            .toolbar { doneItem }
            .safeAreaInset(edge: .bottom) {
                StatusBanner(session: session, announces: false)
            }
    }

    // MARK: - Pages over the list (decision 481)

    /// The switches for every line and the service day, on a page of their
    /// own: the service day shows here with Advanced folded too, since the
    /// page is opened for it.
    private var networkPage: some View {
        Form {
            // The page's title already names it (IPHLAND: on a phone on
            // its side the two stood one under the other).
            trafficSection(titled: false)
            ServiceDayPart(host: self)
        }
        .panelTitle(NetworkSwitches.title(in: session.language))
        .toolbar { doneItem }
        .safeAreaInset(edge: .bottom) {
            StatusBanner(session: session, announces: false)
        }
    }

    private var forSalePage: some View {
        Form {
            BuyablePart(host: self)
        }
        .panelTitle(NetworkSwitches.forSaleTitle(count: 0, in: session.language))
        .toolbar { doneItem }
        .safeAreaInset(edge: .bottom) {
            StatusBanner(session: session, announces: false)
        }
    }

    /// The opened line's own page: what its row in the list leaves out,
    /// the lines before and after it, then its trains, depots, stops,
    /// settings, operations and services (decision 196). Decision 779:
    /// over the whole screen in pages, as the company's figures
    /// (decision 717), two columns side by side where the screen is wide.
    @ViewBuilder
    private var lineDetailPage: some View {
        if let line = session.openedLine {
            let layout = lineDetailLayout(line)
            let shown = layout.showing(linePage)
            let columns = layout.columns(of: shown)
            // Mac playtest C2: what the rest reads is worked out off the
            // main actor the first time the page shows.
            let prepared = preparedPage == line.id || memo.hasPrepared(line.id)
            Group {
                if let width = linePageWidth, layout.isSplit(shown, width: width, accessibilitySize: dynamicTypeSize.isAccessibilitySize) {
                    HStack(spacing: 0) {
                        lineDetailForm(columns.leading, of: line, prepared: prepared)
                            .accessibilityIdentifier("line.detail")
                        lineDetailForm(columns.trailing, of: line, prepared: prepared)
                            .accessibilityIdentifier("line.detail.trailing")
                    }
                } else if linePageWidth != nil {
                    lineDetailForm(columns.all, of: line, prepared: prepared)
                        .accessibilityIdentifier("line.detail")
                } else {
                    // Not measured yet: nothing for a frame, rather than
                    // one column that turns into two.
                    Color(uiColor: .systemGroupedBackground)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { linePageWidth = $0 }
            .task(id: line.id) {
                await memo.prepare(line.id, headway: staffHeadway, of: session)
                preparedPage = line.id
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                lineDetailBar(line, layout: layout, shown: shown)
            }
            .panelTitle(line.name)
            // Two lists side by side: a bar of the lists' own background
            // hides both under it (as the company's figures).
            .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { doneItem }
            .safeAreaInset(edge: .bottom) {
                StatusBanner(session: session, announces: false)
            }
            .lineModals(of: self, active: true)
        }
    }

    /// Decision 779: what of the opened line decides its page's pages.
    private func lineDetailLayout(_ line: ServiceLine) -> LineDetailLayout {
        let depotRow = session.selectedLineDepotRow
        let showsDepots = depotRow.map {
            !$0.chosen.isEmpty || !$0.choices.isEmpty || showsAdvanced || !session.missingRealDepots(of: line.id).isEmpty
        } ?? false
        let showsTrains = !line.isRing
            && (line.trains.isEmpty || session.allows(UnlockableTool.addTrain)
                || (session.allows(UnlockableTool.passingLoop) && session.selectedLinePassingShortfall != nil))
        let hasServices = !memo.serviceSummaries(line.id, of: session).isEmpty
            || (!line.isRing && session.allows(UnlockableTool.lineDetails))
        return LineDetailLayout(LineDetailLayout.Facts(
            isFreight: line.isFreight,
            hasReport: session.world.lineReport(line.id) != nil,
            showsTrains: showsTrains,
            showsDepots: showsDepots,
            rebuildsAsReal: session.rebuildsAsReal(line.id) || session.refreshesRealTimetable(line.id),
            hasServices: hasServices
        ))
    }

    /// One column of a line's page: its sections, in order. Another line
    /// (the arrows, the map) starts at the top.
    private func lineDetailForm(_ sections: [LineDetailSection], of line: ServiceLine, prepared: Bool) -> some View {
        Form {
            ForEach(sections, id: \.self) { section in
                if section == .summary || prepared {
                    lineDetailSection(section, of: line)
                } else if section == sections.first {
                    Section {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("line.detail.preparing")
                    }
                }
            }
        }
        .id(line.id)
        .hardTopScrollEdge()
    }

    @ViewBuilder
    private func lineDetailSection(_ section: LineDetailSection, of line: ServiceLine) -> some View {
        switch section {
        case .summary: SummaryPart(host: self, line: line)
        case .feedback: FeedbackPart(host: self, line: line)
        case .operations: OperatingPart(host: self, line: line)
        case .load: LoadPart(host: self, line: line)
        case .trains: TrainsPart(host: self, line: line)
        case .depots: DepotPart(host: self, line: line)
        case .stops: StopsPart(host: self, line: line)
        case .services: ServicesPart(host: self, line: line)
        case .settings:
            HoursPart(host: self, line: line)
            SettingsPart(host: self, line: line)
        case .realRebuild: RealRebuildPart(host: self, line: line)
        }
    }

    /// Decision 779: over a line's page, on every page of it, the lines
    /// before and after it and the control that picks the page.
    private func lineDetailBar(_ line: ServiceLine, layout: LineDetailLayout, shown: LineDetailPage) -> some View {
        let language = session.language
        let all = sortedLines.map(\.id)
        let listed = shownLines.map(\.id)
        let neighbours = LineNeighbours.around(line.id, shown: listed, all: all)
        let position = LineNeighbours.positionText(line.id, shown: listed, all: all, in: language)
        let hasNeighbours = neighbours.previous != nil || neighbours.next != nil
        let picker = Picker(selection: Binding(get: { shown }, set: { linePage = $0 })) {
            ForEach(layout.pages, id: \.self) { page in
                Text(verbatim: page.title(in: language)).tag(page)
            }
        } label: {
            Text(verbatim: language.text("Page", "分頁"))
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 440)
        .accessibilityIdentifier("line.pages")
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                if hasNeighbours {
                    neighbourButton(neighbours.previous, title: LineNeighbours.previousTitle(in: language),
                                    symbol: "chevron.up", identifier: "line.previous")
                        .fixedSize()
                }
                Spacer(minLength: 0)
                picker
                Spacer(minLength: 0)
                if hasNeighbours {
                    if let position {
                        Text(verbatim: position)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize()
                    }
                    neighbourButton(neighbours.next, title: LineNeighbours.nextTitle(in: language),
                                    symbol: "chevron.down", identifier: "line.next")
                        .fixedSize()
                }
            }
            // A narrow page: the arrows alone, named for VoiceOver.
            HStack(spacing: 8) {
                if hasNeighbours {
                    neighbourButton(neighbours.previous, title: LineNeighbours.previousTitle(in: language),
                                    symbol: "chevron.up", identifier: "line.previous")
                        .labelStyle(.iconOnly)
                }
                picker
                if hasNeighbours {
                    neighbourButton(neighbours.next, title: LineNeighbours.nextTitle(in: language),
                                    symbol: "chevron.down", identifier: "line.next")
                        .labelStyle(.iconOnly)
                        .accessibilityValue(Text(verbatim: position ?? ""))
                }
            }
        }
        // Two buttons and a picker in one row: each answers its own touch.
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    /// The top of a line's page: its hours, stops in full, whether it runs now,
    /// yesterday's figures with its trend. Decision 779: the lines before
    /// and after it are over the page (``lineDetailBar``), on every page.
    private func lineSummarySection(_ line: ServiceLine) -> some View {
        let status = session.world.lineStatusText(line.id, at: session.world.clock.now, in: session.language)
        // Decision 1258: the headway only once the page's memo has it
        // (Mac playtest C2: worked out off the main actor first).
        let prepared = preparedPage == line.id || memo.hasPrepared(line.id)
        let metrics = session.world.lineDetailMetrics(
            line.id,
            headway: prepared ? memo.runningHeadway(line.id, of: session) : nil,
            at: session.world.clock.now,
            in: session.language
        )
        return Section {
            // Decision 1625: Settings starts with these controls, even on a ring.
            Button {
                linePage = .settings
            } label: {
                HStack {
                    Text(verbatim: line.serviceHoursSummary(in: session.language))
                        .monospacedDigit()
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .accessibilityHidden(true)
                }
                .font(.subheadline)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("line.summary.serviceHours")
            if let overview, NetworkOverviewLineLink.shows(line.id, on: overview.map) {
                Button {
                    overview.open(on: screen, line: line.id)
                } label: {
                    Label {
                        Text(verbatim: NetworkOverviewLineLink.overviewTitle(in: session.language))
                    } icon: {
                        Image(systemName: "map")
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(verbatim: NetworkOverviewLineLink.overviewLabel(line: line.name, in: session.language)))
                .accessibilityIdentifier("line.summary.networkOverview")
            }
            if let metrics {
                lineMetrics(metrics)
            }
            Text(verbatim: "\(line.stops.map { name(of: $0) }.joined(separator: " – ")) · \(status)")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("line.summary.stops")
            if let report = session.world.lineReport(line.id), !line.isFreight {
                Text(verbatim: report.rowText(in: session.language))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(report.lostMoneyYesterday ? Theme.error : Theme.textSecondary)
                    .accessibilityIdentifier("line.summary.report")
                LineTrendStrip(report: report, language: session.language)
            }
            // Decision 1139: on the page's first section, each leg no train
            // can drive, why and what to do, and "Show me", which closes the
            // panel on the place.
            ForEach(memo.blockRows(line.id, of: session)) { row in
                lineBlockRow(row)
            }
        }
    }

    /// Decision 1258: how the line stands, in a badge, over its headway,
    /// trains, riders and punctuality, two tiles a row (one at the
    /// accessibility sizes), as the Android version's line detail.
    private func lineMetrics(_ metrics: LineDetailMetrics) -> some View {
        let colors = theme.colors
        func color(_ tone: LineDetailMetrics.Tone) -> Color? {
            switch tone {
            case .plain: nil
            case .good: colors.statusGreen
            case .warning: colors.statusOrange
            case .bad: colors.statusRed
            }
        }
        let items = metrics.tiles.map { tile in
            AlongMetricItem(
                id: tile.id,
                label: tile.title,
                value: tile.value,
                valueColor: color(tile.tone),
                progress: tile.fraction,
                progressColor: color(tile.tone)
            )
        }
        // An icon beside the words: never by colour alone.
        let badge: (tone: AlongStatusTone, symbol: String)? = metrics.health.map { (health) -> (tone: AlongStatusTone, symbol: String) in
            switch health {
            case .onTime: (.onTime, "checkmark")
            case .minorDelay: (.minorDelay, "clock")
            case .delayed: (.delayed, "exclamationmark.triangle.fill")
            case .closed: (.suspended, "moon.zzz.fill")
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            if let health = metrics.health, let badge {
                AlongStatusBadge(text: health.text(in: session.language), tone: badge.tone, systemImage: badge.symbol)
                    .accessibilityIdentifier("line.metric.status")
            }
            AlongMetricGrid(items: items, columns: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("line.metrics")
    }

    /// Decision 1258: closes the line's page on stop `station`: selected,
    /// the map at it and its panel open, as the mode shift's row does.
    private func showStop(_ station: StationID) {
        guard let place = session.world.station(id: station) else { return }
        session.selectStation(station)
        session.lookAt(place.point)
        screen.panel = .station
    }

    /// Goes to the line before or after on the same page: what the page
    /// shows changes in place, as a tap on another line's row would, with
    /// no slide (decision 481; the stack keeps its one page).
    private func neighbourButton(_ id: LineID?, title: String, symbol: String, identifier: String) -> some View {
        Button {
            if let id { session.openLine(id) }
        } label: {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: symbol)
            }
            .font(.subheadline)
        }
        .disabled(id == nil)
        .accessibilityIdentifier(identifier)
    }

    /// Decision 508: what the first line still needs, in a sentence, over
    /// how.
    private func firstLineHeading(_ need: FirstLineNeed) -> some View {
        let language = session.language
        // Decision 2303: the 3D map's Build by its own name.
        let detail = need.detail(in: language)
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: need.title(in: language))
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(verbatim: onMap3D ? MapStageHUD.namingTheDocksBuild(detail, in: language) : detail)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lines.firstLine")
    }

    /// Decision 508: at the top of a panel with fewer than two stations,
    /// in the new line's place, what is missing and the one button that
    /// goes there: Build, its track tools chosen.
    private func firstLineSection(_ need: FirstLineNeed) -> some View {
        let language = session.language
        let title = need.buttonTitle(in: language)
        return Section {
            firstLineHeading(need)
            Button {
                screen.panel = nil
                if onMap3D {
                    // Decision 1848: 3D's own station tool, without leaving
                    // the 3D map; with no track yet, its card lays it first.
                    session.chooseMap3DTool(.station)
                } else {
                    session.selectTool(.network)
                }
            } label: {
                Label {
                    Text(verbatim: onMap3D ? MapStageHUD.namingTheDocksBuild(title, in: language) : title)
                        .fontWeight(.semibold)
                } icon: {
                    Image(systemName: need.buttonSymbol)
                }
            }
            .accessibilityIdentifier("lines.firstLine.go")
        }
    }

    /// Decision 315: the real branch lines this map sells; decision 336:
    /// listed whether or not lines are made, and on a map that sells none,
    /// a line saying why.
    @ViewBuilder
    private var buyableLinesSection: some View {
        let lines = session.buyableRealLines
        if !lines.isEmpty || session.realLinesForSaleNote != nil {
            Section {
                if lines.isEmpty, let note = session.realLinesForSaleNote {
                    Text(verbatim: note)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("line.acquire.none")
                }
                // Decision 649: nearest the land owned first; one the
                // land does not reach is greyed, with how far it is.
                // Decision 862: the lines that share a station in one
                // row, sold together.
                ForEach(session.realLineListings, id: \.bundle.id) { listing in
                    let line = listing.line
                    let title = listing.bundle.title(in: session.language)
                    Button {
                        session.offerRealLine(line)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label {
                                Text(verbatim: session.language.text("Buy \(title)…", "收購\(title)…"))
                            } icon: {
                                Image(systemName: "signature")
                            }
                            if let together = listing.bundle.togetherText(in: session.language) {
                                Text(verbatim: together)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            // Decision 1403: the Airport Express's shared
                            // track west of Tsing Yi, said before the card.
                            if let shared = listing.sharedTrackNote(in: session.language) {
                                Label {
                                    Text(verbatim: shared)
                                } icon: {
                                    Image(systemName: "arrow.triangle.merge")
                                }
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                            if let note = listing.note {
                                Text(verbatim: note.text(in: session.language))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .disabled(!listing.isBuyable)
                    .accessibilityIdentifier("line.acquire.\(line.network)")
                }
            } header: {
                Text(verbatim: session.language.text("Real lines for sale", "可收購的真實路線"))
            }
            .onAppear { session.showRealLineList(true) }
            .onDisappear { session.showRealLineList(false) }
        }
    }

    /// Decision 196, later (TestFlight 54.1 #6): whether the panel shows
    /// the service day, stopping patterns, the tracks each leg takes,
    /// target headways and the network's switches. Folded, their rules run
    /// as they were set; only the panel leaves them out.
    private var showsAdvanced: Bool {
        AdvancedDetails.isShown(
            stored: storedShowsAdvanced,
            roomy: horizontalSizeClass == .regular && verticalSizeClass == .regular,
            unlocked: session.allows(UnlockableTool.lineDetails)
        )
    }

    /// The "Advanced" switch, under the lines where it is seen at once;
    /// folded, what the network has set there in one line. Decision 266:
    /// none in a lesson before the details are unlocked.
    @ViewBuilder
    private var advancedSection: some View {
        if session.allows(UnlockableTool.lineDetails) {
            Section {
                advancedRows(summary: true)
            }
        }
    }

    /// The switch and, folded, its summary.
    @ViewBuilder
    private func advancedRows(summary: Bool) -> some View {
        Toggle(isOn: Binding(get: { showsAdvanced }, set: { storedShowsAdvanced = $0 })) {
            Label {
                // Decision 336, later: what it holds, in words, not
                // only for VoiceOver; under the switch's own name, so
                // the summary below stays the row after the switch.
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: session.language.text("Advanced", "進階"))
                    Text(verbatim: AdvancedDetails.contentsText(in: session.language))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("lines.advanced.contents")
                }
            } icon: {
                Image(systemName: "slider.horizontal.3")
            }
        }
        .accessibilityIdentifier("lines.advanced")
        .tutorialPanelTarget(.advancedSwitch)
        .id(TutorialTarget.advancedSwitch)
        .accessibilityHint(Text(verbatim: session.language.text(
            "Hidden, they keep working as set.",
            "收起時，這些設定照常運作。"
        )))
        if summary, !showsAdvanced {
            Text(verbatim: AdvancedDetails.networkSummary(of: session.world, in: session.language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("lines.advanced.summary")
        }
    }

    private func servicesSections(_ line: ServiceLine) -> some View {
        Group {
            ForEach(memo.serviceSummaries(line.id, of: session), id: \.pattern) { summary in
                // Decision 383: a stopping pattern shows with Advanced
                // folded too, as the button that adds it does.
                serviceSection(summary, of: line)
            }
            // A ring has no patterns. Decision 383: not behind Advanced,
            // so an express is found on the line's own page; a lesson
            // before the details are taught still leaves it out.
            if !line.isRing, session.allows(UnlockableTool.lineDetails) {
                addPatternSection(line)
            }
        }
    }

    private func name(of station: StationID) -> String {
        session.world.station(id: station)?.name ?? "#\(station.rawValue)"
    }

    // MARK: - Traffic control

    /// Traffic control and how passengers route, read from the world: the
    /// switches for every line (decision 383: their own block at the top
    /// of the panel, not at the bottom of Advanced). Turning traffic
    /// control on is refused while two trains need the same track: the
    /// status banner says which, and the switch stays off. Decision 266:
    /// none in a lesson before the details are taught.
    @ViewBuilder
    private var networkSection: some View {
        if session.allows(UnlockableTool.lineDetails) {
            trafficSection(titled: true)
        }
    }

    /// `titled`: with the block's name as its header, where no page title
    /// above names it.
    private func trafficSection(titled: Bool) -> some View {
        Section {
            Toggle("Traffic control", isOn: Binding(
                get: { session.world.isTrafficControlEnabled },
                set: { session.setTrafficControl($0) }
            ))
            // Decision 756: only with traffic control on.
            Toggle("Switches take time to throw", isOn: Binding(
                get: { session.world.switchInterlocking },
                set: { session.setSwitchInterlocking($0) }
            ))
            .disabled(!session.world.isTrafficControlEnabled)
            Toggle("Network passenger routes", isOn: Binding(
                get: { session.world.passengerRoutingMode == .network },
                set: { session.setPassengerRoutingMode($0 ? .network : .direct) }
            ))
        } header: {
            if titled {
                Text(verbatim: NetworkSwitches.title(in: session.language))
            }
        } footer: {
            Text("When on, a train takes its whole route before it leaves, and other trains wait until it has cleared it.")
            Text("With traffic control on, a train waits 4 seconds before it moves when a switch on its route has to be thrown the other way.")
            Text("With network routes, passengers change lines and walk to stations nearby; otherwise they ride only a line serving both stations.")
        }
    }

    // MARK: - Service day (Stage C2)

    /// The bands of the day, for every line: each with its level and, after
    /// the first, a stepper for when it starts; adding splits the longest
    /// band, and the standard day can be restored.
    private var serviceDaySection: some View {
        let day = session.world.serviceDay
        let language = session.language
        return Section {
            ForEach(Array(day.bands.enumerated()), id: \.offset) { index, band in
                VStack(alignment: .leading, spacing: 4) {
                    // Decision 184, later: a menu the ticks leave alone.
                    let bandText = day.bandText(index, in: language)
                    TickStable(StableKey(index, band.level, bandText, language)) {
                        Picker(selection: Binding(get: { band.level }, set: { session.setServiceDayBand(index, to: $0) })) {
                            ForEach(ServiceLevel.allCases, id: \.self) { level in
                                Text(level.title(in: language)).tag(level)
                            }
                        } label: {
                            Text(verbatim: bandText)
                                .monospacedDigit()
                        }
                        .pickerStyle(.menu)
                    }
                    if index > 0 {
                        Stepper(
                            onIncrement: ServiceDayEditing.canMove(index, later: true, in: day)
                                ? { session.moveServiceDayBand(index, by: ServiceDayEditing.step) } : nil,
                            onDecrement: ServiceDayEditing.canMove(index, later: false, in: day)
                                ? { session.moveServiceDayBand(index, by: -ServiceDayEditing.step) } : nil
                        ) {
                            Text("Starts")
                                .font(.footnote)
                        }
                        .accessibilityHint(Text(verbatim: session.language.text("Half an hour later or earlier, between the bands around it.", "每次加減半小時，介於前後兩個時段之間。")))
                    }
                }
                .deleteDisabled(index == 0)
            }
            .onDelete { offsets in
                for index in offsets.sorted(by: >) where index > 0 {
                    session.removeServiceDayBand(index)
                }
            }
            Button {
                session.addServiceDayBand()
            } label: {
                Label("Split the Longest Band", systemImage: "plus.circle")
            }
            Button {
                confirmingPanelRemoval = .standardDay
            } label: {
                Label("Standard Day", systemImage: "arrow.counterclockwise")
            }
            .disabled(day == .standard)
            .removalConfirmation(.standardDay, isPresented: confirming(.standardDay), language: session.language) {
                session.resetServiceDay()
            }
        } header: {
            Text("Service day")
        } footer: {
            Text("Every line runs its peak, off-peak and low trains in these bands. Swipe a band to remove it; the band before it runs on.")
        }
    }

    // MARK: - Lines

    private var linesSection: some View {
        Section {
            if session.world.lines.isEmpty {
                // Decision 122, later: the empty state's picture over its words.
                VStack(spacing: 8) {
                    Image("EmptyLines")
                        .resizable()
                        .frame(width: 96, height: 96)
                        .accessibilityHidden(true)
                    Text("No lines yet. Pick stations under New Line to create one.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            } else {
                // Decision 481: pinned above the list while the lines come
                // first (``listControls``); on the one form, in it.
                if !listsLinesFirst {
                    if showsSort {
                        lineSortMenu(short: false)
                    }
                    if showsSearch {
                        lineSearchField
                    }
                    if showsFilter {
                        lineFilterPicker
                    }
                }
                let shown = shownLines
                if shown.isEmpty {
                    ListSearchEmpty(text: session.language.text("No line matches.", "沒有符合的路線。"))
                }
                ForEach(shown) { line in
                    lineButton(line)
                }
            }
        } header: {
            // Decision 498: not on a short panel, under its own "Lines".
            if !listsLinesFirst || controlsStyle.showsLinesHeading {
                Text("Lines")
            }
        }
    }

    /// A line's row as a button. Decision 481: it opens the line's own
    /// page; on the one form it selects the line below.
    private func lineButton(_ line: ServiceLine) -> some View {
        Button {
            if listsLinesFirst {
                session.openLine(line.id)
            } else {
                session.selectLine(line.id)
            }
        } label: {
            lineRow(line)
        }
        .foregroundStyle(Theme.textPrimary)
        .accessibilityAddTraits(line.id == session.selectedLineID ? .isSelected : [])
        // Decision 486: a short panel's rows closer together and wider,
        // so three or four show.
        .listRowInsets(listsLinesFirst && controlsStyle == .inline ? EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12) : nil)
        .id(Self.rowAnchor(line.id))
    }

    /// Where the list scrolls to show line `id`'s row.
    private static func rowAnchor(_ id: LineID) -> String {
        "line.row.\(id.rawValue)"
    }

    /// Decision 481, later: the short list, in groups by kind (the
    /// player's own, bought, high-speed, freight) once it is long enough
    /// to search and holds more than one kind; else one section.
    @ViewBuilder
    private var listedLines: some View {
        let groups = showsSearch ? session.world.lineGroups(shownLines) : []
        if groups.count > 1 {
            ForEach(groups) { rows in
                lineGroupSection(rows)
            }
        } else {
            LinesPart(host: self)
        }
    }

    private var foldedGroups: Set<LineGroup> {
        LineGroup.folded(from: storedFoldedGroups)
    }

    /// One group of the list, its heading a button that folds it away.
    private func lineGroupSection(_ rows: LineGroupRows) -> some View {
        let folded = foldedGroups.contains(rows.group)
        let language = session.language
        return Section {
            if !folded {
                ForEach(rows.lines) { line in
                    lineButton(line)
                }
            }
        } header: {
            Button {
                var groups = foldedGroups
                if folded {
                    groups.remove(rows.group)
                } else {
                    groups.insert(rows.group)
                }
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    storedFoldedGroups = LineGroup.stored(groups)
                }
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: rows.group.title(in: language))
                    Text(verbatim: "\(rows.lines.count)")
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(folded ? -90 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(verbatim: folded ? language.text("Folded", "已收合") : language.text("Shown", "已展開")))
            .accessibilityHint(Text(verbatim: language.text("Shows or hides this group's lines.", "顯示或收合這一組的路線。")))
            .accessibilityIdentifier("lines.group.\(rows.group.rawValue)")
        }
    }

    // Decision 184: a long list can be searched and filtered.
    private var showsSearch: Bool { session.world.lines.count >= ListSearchField.minimumRows }
    private var showsSort: Bool { session.world.lineAccounts != nil && session.world.lines.count > 1 }
    private var showsFilter: Bool { session.world.lines.count > 1 && session.world.lineFilters.count > 1 }

    private var lineSearchField: some View {
        ListSearchField(
            search: $lineSearch,
            prompt: session.language.text("Search lines or stations", "搜尋路線或車站"),
            identifier: "lines.search",
            language: session.language
        )
    }

    /// Decision 481: the search, the filter and the sort, pinned over the
    /// short list; the filter and the sort side by side where they fit.
    @ViewBuilder
    private var listControls: some View {
        if showsSearch || showsSort || showsFilter {
            VStack(alignment: .leading, spacing: 8) {
                if showsSearch {
                    lineSearchField
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        if showsFilter { lineFilterPicker }
                        if showsSort { lineSortMenu(short: false).fixedSize() }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        if showsFilter { lineFilterPicker }
                        if showsSort { lineSortMenu(short: false) }
                    }
                }
                .font(.subheadline)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
            // Where the UI tests find the rows' top (decision 486).
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("lines.controls.pinned")
        }
    }

    /// Decision 486: pinned over the list, or one row in it on a panel of
    /// compact height (a phone held sideways).
    private var controlsStyle: LinesListControls {
        .style(compactHeight: verticalSizeClass == .compact)
    }

    /// Decision 486: the search, the filter and the sort in one row at the
    /// top of the list on a short panel, scrolling away with the lines;
    /// the search field opens from its button, over that row.
    @ViewBuilder
    private var inlineControlsSection: some View {
        if showsSearch || showsSort || showsFilter {
            let language = session.language
            let showsField = showsSearch && LinesListControls.inline.showsSearchField(opened: searchOpened, search: lineSearch)
            Section {
                if showsField {
                    HStack(spacing: 8) {
                        lineSearchField
                            .focused($searchFocused)
                        Button {
                            lineSearch = ListSearch()
                            searchFocused = false
                            searchOpened = false
                        } label: {
                            Text(verbatim: LinesListControls.closeSearchTitle(in: language))
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("lines.search.close")
                    }
                }
                if showsFilter || showsSort || !showsField {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            inlineControls(showsField: showsField, iconOnly: false)
                        }
                        // A player's report (2026-11-14): on a phone held
                        // sideways the filter's and the sort's words were
                        // cut to "…" and "建…"; their icons alone there.
                        HStack(spacing: 12) {
                            inlineControls(showsField: showsField, iconOnly: true)
                        }
                        // Large text: the sort under the rest.
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 12) {
                                inlineSearchButton(showsField: showsField)
                                if showsFilter { lineFilterMenu(iconOnly: false) }
                            }
                            if showsSort { lineSortMenu(short: true) }
                        }
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    @ViewBuilder
    private func inlineControls(showsField: Bool, iconOnly: Bool) -> some View {
        inlineSearchButton(showsField: showsField)
        // At their whole width, so a row their words do not fit is
        // passed over for the icons' (not cut to "…").
        if showsFilter { lineFilterMenu(iconOnly: iconOnly).fixedSize() }
        Spacer(minLength: 0)
        if showsSort { lineSortMenu(short: true, iconOnly: iconOnly).fixedSize() }
    }

    @ViewBuilder
    private func inlineSearchButton(showsField: Bool) -> some View {
        if showsSearch, !showsField {
            Button {
                searchOpened = true
            } label: {
                Label {
                    Text(verbatim: LinesListControls.searchTitle(in: session.language))
                } icon: {
                    Image(systemName: "magnifyingglass")
                }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("lines.search.open")
        }
    }

    /// Decision 486: the filter as a menu, its choice on its label (filled
    /// once it hides some lines).
    /// `iconOnly`: its icon alone, where its words would be cut short.
    private func lineFilterMenu(iconOnly: Bool) -> some View {
        let language = session.language
        let filter = session.world.lineFilters.contains(lineFilter) ? lineFilter : .all
        return Menu {
            Picker(selection: $lineFilter) {
                ForEach(session.world.lineFilters, id: \.self) { filter in
                    Text(verbatim: filter.displayName(in: language)).tag(filter)
                }
            } label: {
                Text(verbatim: language.text("Show", "顯示"))
            }
            .pickerStyle(.inline)
        } label: {
            Label {
                Text(verbatim: filter.displayName(in: language))
                    .lineLimit(1)
            } icon: {
                Image(systemName: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
            }
            .labelStyle(IconOrTitleAndIcon(iconOnly: iconOnly))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(verbatim: LinesListControls.filterLabel(filter, in: language)))
        .accessibilityIdentifier("lines.filter")
    }

    /// The lines in the order chosen (decision 179), as they were sorted
    /// last (``lineOrder``); a line made since goes last.
    private var sortedLines: [ServiceLine] {
        guard let lineSort, session.world.lineAccounts != nil else { return session.world.lines }
        if let lineOrder { return session.world.lines(keeping: lineOrder) }
        return session.world.lineReports(sortedBy: lineSort).compactMap { session.world.line(id: $0.line) }
    }

    /// Sorts the lines by ``lineSort`` as their reports are now, and keeps
    /// that order.
    private func sortLinesNow() {
        lineOrder = lineSort.map { session.world.lineReports(sortedBy: $0).map(\.line) }
    }

    /// The sorted lines the search and the filter keep (decision 184). A
    /// filter this world no longer offers counts as all lines.
    private var shownLines: [ServiceLine] {
        let filter = session.world.lineFilters.contains(lineFilter) ? lineFilter : .all
        let search = showsSearch ? lineSearch : ListSearch()
        return session.world.lines(sortedLines, matching: search, filter: filter)
    }

    private var lineFilterPicker: some View {
        let language = session.language
        return Picker(selection: $lineFilter) {
            // A sendable closure, not main-actor code (CRASHSWEEP): the
            // segments stand in a ViewThatFits, whose layouts SwiftUI's
            // asynchronous renderer may measure off the main thread
            // (CRASH101).
            ForEach(session.world.lineFilters, id: \.self) { @Sendable filter in
                LineFilterSegment(filter: filter, language: language)
            }
        } label: {
            Text(verbatim: session.language.text("Show", "顯示"))
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("lines.filter")
    }

    /// The sort's menu; `short`: its label only the order (decision 486).
    private func lineSortMenu(short: Bool, iconOnly: Bool = false) -> some View {
        let language = session.language
        // Decision 184, later: a menu the ticks leave alone.
        return TickStable(StableKey(lineSort, language, short, iconOnly)) {
            Menu {
                Button {
                    lineSort = nil
                } label: {
                    Label {
                        Text(verbatim: language.text("Creation order", "建立順序"))
                    } icon: {
                        Image(systemName: lineSort == nil ? "checkmark" : "")
                    }
                }
                ForEach(LineReportSort.allCases, id: \.self) { order in
                    Button {
                        lineSort = order
                    } label: {
                        Label {
                            Text(verbatim: order.displayName(in: language))
                        } icon: {
                            Image(systemName: lineSort == order ? "checkmark" : "")
                        }
                    }
                }
                if lineSort != nil {
                    Button {
                        sortLinesNow()
                    } label: {
                        Label {
                            Text(verbatim: language.text("Sort Again Now", "立即重新排序"))
                        } icon: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .accessibilityIdentifier("lines.sortAgain")
                }
            } label: {
                Label {
                    Text(verbatim: LinesListControls.sortTitle(lineSort, short: short, in: language))
                        .lineLimit(1)
                } icon: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .labelStyle(IconOrTitleAndIcon(iconOnly: iconOnly))
                .frame(minWidth: short ? 44 : nil, minHeight: short ? 44 : nil)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(verbatim: LinesListControls.sortLabel(lineSort, in: language)))
            .accessibilityIdentifier("lines.sort")
        }
    }

    /// Decision 481: a line's row in two lines. Its badge, name and
    /// trains; then yesterday's riders and profit (red for a loss) beside
    /// its riders' trend line. Its stops in full, fares, peak and trend in
    /// words are on its own page.
    private func lineRow(_ line: ServiceLine) -> some View {
        let color = Palette.lineColor(line.id, custom: line.color, among: session.world.lines)
        let report = line.isFreight ? nil : session.world.lineReport(line.id)
        return HStack(spacing: 10) {
            // Decision 216: the line's code on its badge, where a disc of
            // its colour with its number in white was (white did not read
            // on the pale colours); a ring has its arrows by its name.
            LineCodeBadge(code: LineBadge.codes(for: session.world.lines)[line.id] ?? "", color: color)
                .frame(minWidth: 44, alignment: .leading)

            // Decision 486: two lines where they fit; on a narrow panel
            // the trains go under the name, beside the trend, and the
            // profit under the riders, rather than cut each short.
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        lineName(line, report: report)
                        Spacer(minLength: 6)
                        trainsText(line)
                    }
                    if let report {
                        HStack(spacing: 8) {
                            reportText(report, report.compactRowText(in: session.language), id: line.id)
                            Spacer(minLength: 4)
                            sparkline(report, id: line.id)
                        }
                    } else {
                        statusText(line)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        lineName(line, report: report)
                    }
                    if let report {
                        // The trend left out before the trains are cut.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                trainsText(line)
                                Spacer(minLength: 4)
                                sparkline(report, id: line.id)
                            }
                            trainsText(line)
                        }
                    } else {
                        trainsText(line)
                    }
                    if let report {
                        ViewThatFits(in: .horizontal) {
                            reportText(report, report.compactRowText(in: session.language), id: line.id)
                            // No ForEach here (CRASH101, 2026-11-01): its row
                            // closure is main-actor code, and SwiftUI's
                            // asynchronous renderer built a narrow row's
                            // items off the main thread while measuring this
                            // ViewThatFits, which stopped the app. The two
                            // lines are built here, with the row.
                            let lines = report.compactRowLines(in: session.language)
                            VStack(alignment: .leading, spacing: 1) {
                                compactRowLine(lines.first, lostMoney: report.lostMoneyYesterday)
                                if let second = lines.second {
                                    compactRowLine(second, lostMoney: report.lostMoneyYesterday)
                                }
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("line.report.\(line.id.rawValue)")
                        }
                    } else {
                        statusText(line)
                    }
                }
            }
            if listsLinesFirst {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
            } else if line.id == session.selectedLineID {
                Image(systemName: "checkmark")
                    .foregroundStyle(Theme.primary)
                    .accessibilityHidden(true)
            }
        }
    }

    /// One line of a narrow row's riders and profit (decision 486).
    private func compactRowLine(_ text: String, lostMoney: Bool) -> some View {
        Text(verbatim: text)
            .font(.caption2.monospacedDigit())
            .foregroundStyle(lostMoney ? Theme.error : Theme.textSecondary)
            .lineLimit(1)
    }

    /// A row's name and its marks: ring, high-speed, needs a look.
    @ViewBuilder
    private func lineName(_ line: ServiceLine, report: LineReport?) -> some View {
        // Decision 168: a high-speed line's name carries a bolt.
        Text(line.name)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
        if line.isRing {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.caption2.weight(.bold))
                .accessibilityLabel(Text(verbatim: session.language.text("Ring", "環狀")))
        }
        if line.isHighSpeed {
            Image(systemName: "bolt.fill")
                .font(.caption2.weight(.bold))
                .accessibilityLabel(Text(verbatim: session.language.text("High-speed", "高鐵")))
        }
        // Decision 481, later: a line that needs a look, by a
        // mark and its words, not by colour alone.
        if let attention = LineAttention.label(session.world.lineAttention(line, report: report), in: session.language) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Theme.warning)
                .accessibilityLabel(Text(verbatim: attention))
                .accessibilityIdentifier("line.attention.\(line.id.rawValue)")
        }
    }

    /// TestFlight 56.1: how many trains run it, and how often.
    private func trainsText(_ line: ServiceLine) -> some View {
        Text(verbatim: memo.trainsRowText(line.id, of: session))
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .accessibilityIdentifier("line.trainsRow.\(line.id.rawValue)")
    }

    /// Decision 179: yesterday's riders and profit, red for a loss.
    private func reportText(_ report: LineReport, _ text: String, id: LineID) -> some View {
        Text(verbatim: text)
            .font(.caption2.monospacedDigit())
            .foregroundStyle(report.lostMoneyYesterday ? Theme.error : Theme.textSecondary)
            .lineLimit(1)
            .accessibilityIdentifier("line.report.\(id.rawValue)")
    }

    /// Decision 472: its riders over the last days.
    private func sparkline(_ report: LineReport, id: LineID) -> some View {
        LineSparkline(values: report.sparkline)
            .accessibilityIdentifier("line.trend.\(id.rawValue)")
    }

    private func statusText(_ line: ServiceLine) -> some View {
        Text(verbatim: session.world.lineStatusText(line.id, at: session.world.clock.now, in: session.language))
            .font(.caption2)
            .foregroundStyle(Theme.textSecondary)
    }

    // MARK: - The selected line

    /// Decision 605: a line bought before its real layout came can be
    /// rebuilt as real, as a depot it lacks can be added (decision 557).
    @ViewBuilder
    private func realRebuildSection(_ line: ServiceLine) -> some View {
        if session.rebuildsAsReal(line.id) {
            let language = session.language
            Section {
                Button {
                    realRebuildOffer = session.selectedLineRealRebuildOffer
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.triangle.branch")
                            .foregroundStyle(Theme.primary)
                            .frame(width: 18, height: 18)
                            .accessibilityHidden(true)
                        Text(verbatim: RealLineRebuildOffer.buttonTitle(in: language))
                            .foregroundStyle(Theme.primary)
                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("line.rebuildAsReal")
                .confirmationDialog(
                    Text(verbatim: language.text("Rebuild the line as real?", "照真實改建這條線？")),
                    isPresented: Binding(get: { realRebuildOffer != nil }, set: { if !$0 { realRebuildOffer = nil } }),
                    titleVisibility: .visible,
                    presenting: realRebuildOffer
                ) { offer in
                    if offer.canRebuild(balance: session.world.economy.balance) {
                        Button {
                            session.rebuildRealLine(offer)
                        } label: {
                            Text(verbatim: language.text("Rebuild for \(offer.price?.moneyText ?? "")", "改建（\(offer.price?.moneyText ?? "")）"))
                        }
                        .accessibilityIdentifier("line.rebuildAsReal.confirm")
                    }
                    Button(role: .cancel) {} label: {
                        Text(verbatim: language.text("Cancel", "取消"))
                    }
                } message: { offer in
                    Text(verbatim: [offer.summaryText(in: language), offer.shortfallText(balance: session.world.economy.balance, in: language)]
                        .compactMap(\.self).joined(separator: "\n"))
                }
            }
        }
        timetableRefreshSection(line)
    }

    /// Decision 1761: a line bought with an older timetable can be given
    /// the latest one, as it can be rebuilt as real (decision 605).
    @ViewBuilder
    private func timetableRefreshSection(_ line: ServiceLine) -> some View {
        if session.refreshesRealTimetable(line.id) {
            let language = session.language
            Section {
                Button {
                    timetableRefreshOffer = session.selectedLineTimetableRefreshOffer
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar.badge.clock")
                            .foregroundStyle(Theme.primary)
                            .frame(width: 18, height: 18)
                            .accessibilityHidden(true)
                        Text(verbatim: RealLineTimetableRefreshOffer.buttonTitle(in: language))
                            .foregroundStyle(Theme.primary)
                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("line.refreshTimetable")
                .confirmationDialog(
                    Text(verbatim: RealLineTimetableRefreshOffer.questionText(in: language)),
                    isPresented: Binding(get: { timetableRefreshOffer != nil }, set: { if !$0 { timetableRefreshOffer = nil } }),
                    titleVisibility: .visible,
                    presenting: timetableRefreshOffer
                ) { offer in
                    if offer.canRefresh(balance: session.world.economy.balance) {
                        Button {
                            session.refreshRealTimetable(offer)
                        } label: {
                            Text(verbatim: offer.confirmTitle(in: language))
                        }
                        .accessibilityIdentifier("line.refreshTimetable.confirm")
                    }
                    Button(role: .cancel) {} label: {
                        Text(verbatim: language.text("Cancel", "取消"))
                    }
                } message: { offer in
                    Text(verbatim: [offer.summaryText(in: language), offer.shortfallText(balance: session.world.economy.balance, in: language)]
                        .compactMap(\.self).joined(separator: "\n"))
                }
            }
        }
    }

    /// Decision 214: the depots the line keeps its trains at (decision
    /// 209), a checklist since a line may have several (decision 221), with
    /// how many stand in them now; shown once there is a depot to choose,
    /// or with Advanced unfolded to say how to get one.
    @ViewBuilder
    private func depotSection(_ line: ServiceLine) -> some View {
        let missingDepot = session.missingRealDepots(of: line.id).first
        if let row = session.selectedLineDepotRow, !row.chosen.isEmpty || !row.choices.isEmpty || showsAdvanced || missingDepot != nil {
            let language = session.language
            Section {
                // Decision 557: the real depot a line bought before it
                // came with one can still have.
                if let missingDepot {
                    Button {
                        realDepotOffer = session.selectedLineRealDepotOffer
                    } label: {
                        HStack(spacing: 10) {
                            MapGlyph.depot.image
                                .resizable()
                                .scaledToFit()
                                .frame(width: 18, height: 18)
                                .accessibilityHidden(true)
                            Text(verbatim: language.text("Add \(missingDepot)", "加建\(missingDepot)"))
                                .foregroundStyle(Theme.primary)
                            Spacer(minLength: 8)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("line.addRealDepot")
                    .confirmationDialog(
                        Text(verbatim: realDepotOffer.map { language.text("Add \($0.name)?", "加建\($0.name)？") } ?? ""),
                        isPresented: Binding(get: { realDepotOffer != nil }, set: { if !$0 { realDepotOffer = nil } }),
                        titleVisibility: .visible,
                        presenting: realDepotOffer
                    ) { offer in
                        if offer.canAdd(balance: session.world.economy.balance) {
                            Button {
                                session.addRealDepot(offer)
                            } label: {
                                Text(verbatim: language.text("Add for \(offer.price?.moneyText ?? "")", "加建（\(offer.price?.moneyText ?? "")）"))
                            }
                            .accessibilityIdentifier("line.addRealDepot.confirm")
                        }
                        Button(role: .cancel) {} label: {
                            Text(verbatim: language.text("Cancel", "取消"))
                        }
                    } message: { offer in
                        Text(verbatim: [offer.summaryText(in: language), offer.shortfallText(balance: session.world.economy.balance, in: language)]
                            .compactMap(\.self).joined(separator: "\n"))
                    }
                }
                if row.choices.isEmpty, missingDepot == nil {
                    Text(verbatim: row.problem ?? "")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    ForEach(row.choices) { choice in
                        Button {
                            session.toggleSelectedLineDepot(choice.station)
                        } label: {
                            HStack(spacing: 10) {
                                MapGlyph.depot.image
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 18, height: 18)
                                    .accessibilityHidden(true)
                                Text(verbatim: choice.name)
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer(minLength: 8)
                                if choice.isChosen {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Theme.primary)
                                        .accessibilityHidden(true)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(choice.isChosen ? .isSelected : [])
                        .accessibilityIdentifier("line.depot.\(choice.station.rawValue)")
                        // Decision 376: lesson 7's step points at the first.
                        .tutorialPanelTarget(choice.id == row.choices.first?.id ? .lineDepot : nil)
                        .id(choice.id == row.choices.first?.id ? AnyHashable(TutorialTarget.lineDepot) : AnyHashable(choice.id))
                    }
                }
                if row.inDepot > 0 {
                    DepotBadge(text: language.text("\(row.inDepot) in depot", "在庫 \(row.inDepot) 列"))
                        .accessibilityIdentifier("line.inDepot")
                }
                // Decision 547 (L6-3): a depot whose sidings are all too
                // short for the line's trains.
                if let tooShort = row.tooShort {
                    Text(verbatim: tooShort)
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                        .accessibilityIdentifier("line.depotTooShort")
                }
            } header: {
                Text(verbatim: language.text("Depots", "所屬機廠"))
            } footer: {
                if missingDepot != nil, row.choices.isEmpty {
                    Text(verbatim: language.text(
                        "This line came without its real depot. Add it and the line's trains go back to it at night.",
                        "這條線收購時沒有帶真實機廠。加建後，列車晚上回機廠過夜。"
                    ))
                } else if !row.choices.isEmpty {
                    Text(verbatim: language.text(
                        "Tick the depots this line's trains go back to at night; standing there they pay only upkeep. With none ticked they stay at the line's ends.",
                        "勾選這條線的列車晚上回哪些機廠，停在機廠只付保養費。都不勾時，列車停在路線兩端。"
                    ))
                }
            }
        }
    }

    /// The selected line's last days (decision 179), and its fares, costs
    /// and why it loses money (decision 194).
    @ViewBuilder
    private func operatingSection(_ line: ServiceLine) -> some View {
        if let report = session.world.lineReport(line.id), !line.isFreight {
            Section {
                LineOperatingCharts(report: report, language: session.language)
                // Decision 731 (PAT-2): with passengers' patience on, how
                // many at its stops waited too long and left.
                if let row = session.world.lineGaveUpRow(line.id, in: session.language) {
                    LabeledContent(row.title, value: row.countText)
                        .font(.footnote)
                        .monospacedDigit()
                        .accessibilityIdentifier("line.gaveUp")
                }
                if let diagnosis = lossMemo.diagnosis(line.id, of: session) {
                    // Decision 194, later: a fix beside each reason.
                    let fixes = lossMemo.fixes(line.id, of: session)
                    // Decision 200: unlimited funds are never short.
                    let economy = session.world.economy
                    LineLossCard(
                        diagnosis: diagnosis, language: session.language, session: session, lineName: line.name, fixes: fixes,
                        shortOfMoney: Set(fixes.filter { !economy.canAfford($0.value.cost) }.keys)
                    )
                        .equatable()
                        .tutorialPanelTarget(.lineLoss)
                        .id(TutorialTarget.lineLoss)
                }
                // Decision 301: how riders find the line, and the fix
                // beside its weakest score.
                if let satisfaction = satisfactionMemo.satisfaction(line.id, of: session) {
                    let fix = satisfactionMemo.fix(line.id, of: session)
                    LineSatisfactionCard(
                        satisfaction: satisfaction, language: session.language, session: session, lineName: line.name, fix: fix,
                        shortOfMoney: fix.map { !session.world.economy.canAfford($0.cost) } ?? false
                    )
                        .equatable()
                }
            } header: {
                Text(verbatim: session.language.text("Operations", "營運"))
            } footer: {
                Text(verbatim: session.language.text(
                    "Profit is this line's fares less its own running costs, before interest, buildings and tax.",
                    "損益是這條線的票收減去它自己的營運成本，不含利息、建物與稅。"
                ))
            }
        }
    }

    /// Decision 478: the selected line's riders between each pair of its
    /// stops, both ways.
    @ViewBuilder
    private func loadSection(_ line: ServiceLine) -> some View {
        if !line.isFreight {
            Section {
                LineLoadProfileChart(session: session, line: line)
            } header: {
                Text(verbatim: session.language.text("Riders between stops", "各站間載客"))
            } footer: {
                Text(verbatim: session.language.text(
                    "Riders a day on each stretch, both ways. Tap a row for its fullest hour.",
                    "每一段一天的乘客，兩個方向。點一列看它最擠的時段。"
                ))
            }
        }
    }

    /// Decision 1625: shared by the settings page and the lessons' long form.
    private func serviceHoursSection(_ line: ServiceLine) -> some View {
        let language = session.language
        return Section {
            hoursRows(line)
        } header: {
            Text(verbatim: line.hasRuns || line.window == .allDay
                ? language.text("Service hours", "營運時間")
                : language.text("Service hours · \(LineConfirmation.minuteStep)-minute steps",
                                "營運時間 · 每次調整 \(LineConfirmation.minuteStep) 分鐘"))
        }
    }

    /// Decision 1150: when the line runs, its first and last train moved
    /// ten minutes at a time as on the new line's card, or, on a line with
    /// a real timetable, one run at a time (its later note).
    @ViewBuilder
    private func hoursRows(_ line: ServiceLine) -> some View {
        let language = session.language
        if let timetable = line.timetableHoursText(in: language) {
            VStack(alignment: .leading, spacing: 4) {
                // Decision 1150, later: a run at a time, the runs before
                // the first train and after the last left out.
                if let (first, last) = line.timetableTrainTimes(in: language) {
                    hoursStepper(
                        title: language.text("First train", "首班車"), time: first, id: "line.hours.first",
                        earlier: line.runHoursMovingFirst(by: -1) != nil,
                        later: line.runHoursMovingFirst(by: 1) != nil, step: 1
                    ) { session.moveSelectedLineFirstRun(by: $0) }
                    hoursStepper(
                        title: language.text("Last train", "末班車"), time: last, id: "line.hours.last",
                        earlier: line.runHoursMovingLast(by: -1) != nil,
                        later: line.runHoursMovingLast(by: 1) != nil, step: 1
                    ) { session.moveSelectedLineLastRun(by: $0) }
                }
                Text(verbatim: timetable)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                    .accessibilityIdentifier("line.hours.timetable")
                if line.runHours != nil {
                    Button {
                        session.sendSelectedLineWholeTimetable()
                    } label: {
                        Text(verbatim: language.text("Run the Whole Timetable", "恢復完整時刻表"))
                    }
                    .accessibilityIdentifier("line.hours.whole")
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(isOn: Binding(
                    get: { session.selectedLine?.window == .allDay },
                    set: { session.setSelectedLineAllDay($0) }
                )) {
                    Text(verbatim: language.text("Run All Day", "全天營運"))
                }
                .accessibilityIdentifier("line.window")
                // Decision 376: lesson 6's guide.
                .tutorialPanelTarget(.serviceHours)
                .id(TutorialTarget.serviceHours)
                if line.window == .allDay {
                    Button {
                        session.setSelectedLineAllDay(false)
                    } label: {
                        Text(verbatim: language.text("Set First & Last Train", "自訂首班車與末班車"))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("line.hours.customize")
                } else if let first = line.window.firstTrainText, let last = line.window.lastTrainText(in: language) {
                    hoursStepper(
                        title: language.text("First train", "首班車"), time: first, id: "line.hours.first",
                        earlier: line.window.movingOpen(by: -LineConfirmation.minuteStep) != line.window,
                        later: line.window.movingOpen(by: LineConfirmation.minuteStep) != line.window,
                        step: LineConfirmation.minuteStep
                    ) { session.moveSelectedLineFirstTrain(by: $0) }
                    hoursStepper(
                        title: language.text("Last train", "末班車"), time: last, id: "line.hours.last",
                        earlier: line.window.movingClose(by: -LineConfirmation.minuteStep) != line.window,
                        later: line.window.movingClose(by: LineConfirmation.minuteStep) != line.window,
                        step: LineConfirmation.minuteStep
                    ) { session.moveSelectedLineLastTrain(by: $0) }
                }
                Text(verbatim: line.window == .allDay
                    ? language.text("Trains run all night. Turn it off to set the first and last train.",
                                    "整夜都有車。關掉後可以調首班車和末班車。")
                    : language.text("Outside these hours the trains rest, which costs less.",
                                    "營運時間外列車停駛，比較省。"))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    /// One of the line's hours, `step` (ten minutes, or one run) back or
    /// on with the stepper; a side that cannot move further is off.
    private func hoursStepper(title: String, time: String, id: String, earlier: Bool, later: Bool,
                              step: Int, move: @escaping (Int) -> Void) -> some View {
        let increment: (() -> Void)? = later ? { move(step) } : nil
        let decrement: (() -> Void)? = earlier ? { move(-step) } : nil
        return Stepper(onIncrement: increment, onDecrement: decrement) {
            HStack {
                Text(verbatim: title)
                Spacer()
                Text(verbatim: time)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityIdentifier(id)
    }

    private func lineSection(_ line: ServiceLine) -> some View {
        Section {
            // The reference's line name and colour (`PRESET_COLORS`).
            HStack {
                Button {
                    renamingLine = line.name
                } label: {
                    Label {
                        Text(verbatim: session.language.text("Rename", "更名"))
                    } icon: {
                        Image(systemName: "pencil")
                    }
                }
                .accessibilityIdentifier("line.rename")
                // Decision 216: the line's code, typed in an alert.
                let code = LineBadge.codes(for: session.world.lines)[line.id] ?? ""
                Button {
                    editingCode = line.code?.text ?? ""
                } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: session.language.text("Code", "線號"))
                        LineCodeBadge(code: code, color: Palette.lineColor(line.id, custom: line.color, among: session.world.lines), size: .small)
                    }
                }
                .accessibilityLabel(Text(verbatim: session.language.text("Line code \(code)", "線號 \(code)")))
                .accessibilityIdentifier("line.code")
                Spacer()
                // Decision 184, later: a menu the ticks leave alone.
                // Decision 2452: kept by the colour the line is drawn in, so
                // that the palette, the system's setting and the other
                // lines' colours show in it at once.
                let language = session.language
                let drawn = LinePalette.current.drawnColor(of: line.id, custom: line.color, among: session.world.lines)
                TickStable(StableKey(line.id, line.color, language, drawn)) {
                    Menu {
                        Button {
                            session.setSelectedLineColor(nil)
                        } label: {
                            Label {
                                Text(verbatim: language.text("Automatic", "自動"))
                            } icon: {
                                Image(systemName: line.color == nil ? "checkmark.circle.fill" : "circle")
                            }
                        }
                        ForEach(LineBadge.menuColors(current: line.color), id: \.self) { color in
                            Button {
                                session.setSelectedLineColor(color)
                            } label: {
                                Label {
                                    Text(verbatim: color.nameText(in: language))
                                } icon: {
                                    Image(systemName: line.color == color ? "checkmark.circle.fill" : "circle.fill")
                                }
                                .tint(Palette.color(color))
                            }
                        }
                    } label: {
                        Label {
                            Text(verbatim: language.text("Colour", "顏色"))
                        } icon: {
                            Circle()
                                .fill(Palette.lineColor(line.id, custom: line.color, among: session.world.lines))
                                .frame(width: 16, height: 16)
                        }
                    }
                    .accessibilityIdentifier("line.color")
                }
            }
            .buttonStyle(.borderless)
            // Decision 983: the paints this line's models of train can wear,
            // on this device only. No row for most lines.
            if !line.isFreight {
                // Decision 1834: none while they are drawn as another train.
                if session.trainAppearance(of: line.id)?.usesSystemDefault ?? true {
                    TrainPaintRows(session: session, line: line.id,
                                   offersEveryLine: session.world.lines.filter({ !$0.isFreight }).count > 1)
                }
                lineDepartureMelodyControls(line)
            }
            // Decision 1095 (FUSE-LINE-ERA): 3D trackside line-era style
            // (modern vs vintage catenary masts, semaphores and timber fences),
            // presentation-only on this device.
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verbatim: Map3DLineEra.pickerTitle(in: session.language))
                    Spacer()
                    Picker(selection: Binding(
                        get: { session.lineEra(for: line.id) },
                        set: { session.setLineEra($0, for: line.id) }
                    )) {
                        ForEach(Map3DLineEra.allCases, id: \.self) { era in
                            Text(verbatim: era.title(in: session.language)).tag(era)
                        }
                    } label: {
                        Text(verbatim: Map3DLineEra.pickerTitle(in: session.language))
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 180)
                    .accessibilityIdentifier("line.era")
                }
                Text(verbatim: Map3DLineEra.note(in: session.language))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            // Decision 795: the winter event's livery, on this device only.
            if session.christmasLiveryAvailable, !line.isFreight {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: Binding(
                        get: { session.wearsChristmasLivery(line.id) },
                        set: { session.setChristmasLivery($0, for: line.id) }
                    )) {
                        Label {
                            Text(verbatim: session.language.text("Christmas livery", "聖誕塗裝"))
                        } icon: {
                            Image(systemName: "gift.fill")
                        }
                    }
                    .accessibilityIdentifier("line.christmasLivery")
                    Text(verbatim: session.language.text(
                        "Paints this line's trains red with a white band and a gold line.",
                        "這條路線的列車換成紅色車身、白色腰帶與金色細線。"
                    ))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    // Decision 795 (later): every passenger line at once.
                    if session.world.lines.filter({ !$0.isFreight }).count > 1 {
                        let all = session.allPassengerLinesWearChristmasLivery
                        Button {
                            session.setChristmasLiveryOnAllPassengerLines(!all)
                        } label: {
                            Text(verbatim: all
                                ? session.language.text("Take It Off Every Line", "全部路線取消")
                                : session.language.text("Put It on Every Passenger Line", "全部客運路線套用"))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("line.christmasLivery.all")
                    }
                }
            }
            // Decision 2173: the opening livery, once unlocked, for good.
            if session.openingLiveryAvailable, !line.isFreight {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: Binding(
                        get: { session.wearsOpeningLivery(line.id) },
                        set: { session.setOpeningLivery($0, for: line.id) }
                    )) {
                        Label {
                            Text(verbatim: session.language.text("Opening livery", "套用開業紀念塗裝"))
                        } icon: {
                            Image(systemName: "party.popper.fill")
                        }
                    }
                    .accessibilityIdentifier("line.openingLivery")
                    Text(verbatim: session.language.text(
                        "Paints this line's trains navy with a gold line and a round headmark.",
                        "這條路線的列車換成深藍車身、金色腰線，車頭掛上圓形紀念牌。"
                    ))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    if session.world.lines.filter({ !$0.isFreight }).count > 1 {
                        let all = session.allPassengerLinesWearOpeningLivery
                        Button {
                            session.setOpeningLiveryOnAllPassengerLines(!all)
                        } label: {
                            Text(verbatim: all
                                ? session.language.text("Take It Off Every Line", "全部路線取消")
                                : session.language.text("Put It on Every Passenger Line", "全部客運路線套用"))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("line.openingLivery.all")
                    }
                }
            }
            // Decision 1834: another appearance for the line's trains, on
            // this device only.
            if session.offersTrainAppearance(on: line.id) {
                if session.showsTrainAppearanceHint(on: line.id, seen: appearanceHintSeen, isAutomatedTest: AutomatedRun.isOn) {
                    Text(verbatim: TrainAppearanceHint.text(in: session.language))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .onDisappear { appearanceHintSeen = true }
                        .accessibilityIdentifier("line.trainAppearance.hint")
                }
                trainAppearanceRow(line.id)
            }
            // Decision 49: a ring's trains go on from its last stop to the
            // first, half each way round.
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Ring line", isOn: Binding(
                    get: { session.selectedLine?.isRing ?? false },
                    set: { session.setSelectedLineRing($0) }
                ))
                Text("Trains go on from the last stop back to the first: half in the order of the stops, half the other way. They run in pairs.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            // Decision 155: a line that carries freight, offered once the
            // game has a freight yard (or the line already carries freight).
            if line.isFreight || session.world.freight?.facilities.isEmpty == false {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: Binding(
                        get: { session.selectedLine?.isFreight ?? false },
                        set: { session.setSelectedLineFreight($0) }
                    )) {
                        Text(verbatim: session.language.text("Freight line", "貨運路線"))
                    }
                    .disabled(!line.assignedTrains.isEmpty)
                    .accessibilityIdentifier("line.freight")
                    Text(verbatim: session.world.freightLineFooter(line.id, in: session.language))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            } else if session.showsFreight, let hint = session.world.freightYardFirstText(in: session.language) {
                Text(verbatim: hint)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            // Stage C3: the performance its journeys are planned with
            // (Stage W2c); decision 962: only its speed limit is chosen
            // here, a train runs as its model does.
            PerformanceMenu(performance: line.performance, language: session.language, identifier: "line.performance") { performance in
                session.setSelectedLinePerformance(performance)
            }
            .equatable()
            // Decision 168: planned at high speed, a line is a high-speed
            // line: what that pays and fills it with. There is no switch; a
            // high-speed set put on a line that runs nothing else does the
            // same.
            if line.isHighSpeed {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: session.world.highSpeedLineHelp(in: session.language))
                    if let people = session.world.highSpeedLineText(line.id, in: session.language) {
                        Text(verbatim: people)
                    }
                }
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("line.highSpeedText")
            }
            if let journey = memo.journeyText(line.id, of: session) {
                Text(journey)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
            // Decision 1138: what its trains' riders pay and how full the
            // trains get, when either is not the ordinary.
            if let fares = session.world.lineFareClassText(line.id, in: session.language) {
                Label(fares, systemImage: "ticket")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                    .accessibilityIdentifier("line.fareClass")
            }
            // Stage C2: single or double track between its stops (Stage S1),
            // an advanced detail (decision 196, later); folded, what the
            // line has set among them in one line.
            if showsAdvanced {
                ForEach(Array(memo.trackCountTexts(line.id, of: session).enumerated()), id: \.offset) { _, text in
                    Label(text, systemImage: "road.lanes")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            } else if let summary = AdvancedDetails.lineSummary(line, in: session.language) {
                Label {
                    Text(verbatim: summary)
                } icon: {
                    Image(systemName: "slider.horizontal.3")
                }
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("line.advanced.summary")
            }
            capacityWarning(line)
            ForEach(ServiceLevel.allCases, id: \.self) { level in
                if let gap = memo.coverageText(line.id, at: level, of: session) {
                    Label("\(level.title(in: session.language)): \(gap)", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                }
            }
            // Decision 80: MapBuilder's fork, without the trains.
            Button {
                session.duplicateSelectedLine()
            } label: {
                Label("Duplicate Line", systemImage: "plus.square.on.square")
            }
            .accessibilityHint(Text(verbatim: session.language.text("Copies the line's stops and settings as a new line, without its trains.", "把這條路線的車站與設定複製成新路線，不含列車。")))
            .accessibilityIdentifier("line.duplicate")
            Button("Remove \(line.name)", role: .destructive) {
                lineRemoval = session.lineRemovalConfirmation(line.id)
            }
            // Decision 327: the line's trains are sold with it.
            .confirmationDialog(
                Text(verbatim: session.language.text("Remove \(line.name)?", "刪除 \(line.name)？")),
                isPresented: Binding(get: { lineRemoval?.line == line.id }, set: { if !$0 { lineRemoval = nil } }),
                titleVisibility: .visible,
                presenting: lineRemoval
            ) { confirmation in
                if confirmation.canRemove {
                    Button(role: .destructive) {
                        guard session.selectedLineID == confirmation.line else { return }
                        session.removeSelectedLine()
                    } label: {
                        Text(verbatim: session.language.text("Remove Line", "刪除路線"))
                    }
                }
            } message: { confirmation in
                Text(verbatim: confirmation.message)
            }
        } header: {
            Text(verbatim: line.name)
        } footer: {
            Text(verbatim: session.world.serviceDay.summaryText(in: session.language))
        }
    }

    // MARK: - The selected line's stops (Stage C2)

    /// The line's stops in order, each with a menu to move it, insert a
    /// station before it or remove it, and a menu to add a stop at the end.
    private func stopsSection(_ line: ServiceLine) -> some View {
        let stations = session.stationMenuChoices
        return Section {
            // Decision 110: the line drawn as its stops, on its colour,
            // with its trains on it (decision 113).
            RouteStrip(
                names: line.stops.map { name(of: $0) },
                color: Palette.lineColor(line.id, custom: line.color, among: session.world.lines),
                mark: Palette.lineMark(line.id, custom: line.color, among: session.world.lines),
                trains: session.world.lineTrainDots(line.id)
            )
            // Decision 206: the line's train diagram, view only.
            Button {
                showsDiagram = true
            } label: {
                Label {
                    Text(verbatim: session.language.text("Train diagram", "運行圖"))
                } icon: {
                    Image(systemName: "chart.xyaxis.line")
                }
            }
            .accessibilityIdentifier("line.trainDiagram")
            // Decision 512: the line's trains on the roster, where they
            // can be moved.
            Button {
                showsRoster = true
            } label: {
                Label {
                    Text(verbatim: session.language.text("Train roster", "列車運用表"))
                } icon: {
                    Image(systemName: "chart.bar.doc.horizontal")
                }
            }
            .accessibilityIdentifier("line.trainRoster")
            // Decision 1344: how often its trains can come and what one
            // more buys, and its heights and grades along the route; both
            // read only.
            Button {
                showsCapacity = true
            } label: {
                Label {
                    Text(verbatim: LineCapacityCard.title(in: session.language))
                } icon: {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                }
            }
            .accessibilityIdentifier("line.capacity")
            Button {
                showsProfile = true
            } label: {
                Label {
                    Text(verbatim: LineProfileChart.title(in: session.language))
                } icon: {
                    Image(systemName: "mountain.2")
                }
            }
            .accessibilityIdentifier("line.profile")
            // Decision 1258: the stops on the line's spine, in its colour,
            // a train calling at one ringed in the station gold (the
            // train's own marker, AlongTrainProgressBar), each name a way
            // to its station.
            let lineColor = Palette.lineColor(line.id, custom: line.color, among: session.world.lines)
            let calling = Set(session.world.lineTrainDots(line.id).compactMap { dot in
                dot.position == dot.position.rounded() ? Int(dot.position) : nil
            })
            ForEach(Array(line.stops.enumerated()), id: \.offset) { index, station in
                HStack(spacing: 8) {
                    Button {
                        showStop(station)
                    } label: {
                        Text(verbatim: "\(index + 1). \(name(of: station))")
                            .font(.subheadline)
                            .foregroundStyle(theme.colors.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    // A row with two controls: each answers its own touch.
                    .buttonStyle(.borderless)
                    .accessibilityHint(Text(verbatim: session.language.text("Shows the station's details.", "顯示車站的詳細資料。")))
                    .accessibilityIdentifier("line.stop.\(index)")
                    // TestFlight 54.1: menus of every station, built from
                    // their names alone, so a running game's ticks leave an
                    // open one alone.
                    StopMenu(session: session, index: index, count: line.stops.count, stationName: name(of: station), choices: stations)
                        .equatable()
                }
                .padding(.leading, 26)
                .frame(minHeight: 44)
                // The spine fills the row's whole height: rows meet, so it
                // runs on unbroken (a background, not a measured guide).
                .background(alignment: .leading) {
                    LineStopSpine(
                        isFirst: index == 0,
                        isLast: index == line.stops.count - 1 && !line.isRing,
                        hasTrain: calling.contains(index),
                        lineColor: lineColor,
                        trainFill: theme.colors.badgeStationGold,
                        trainRing: theme.colors.badgeStationInk,
                        ground: Color(uiColor: .secondarySystemGroupedBackground)
                    )
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                .listRowSeparator(.hidden)
            }
            // Decision 196: the station selected on the map, where it fits.
            if let station = session.selectedStation, !line.stops.contains(station.id) {
                Button {
                    session.addStationToSelectedLine(station.id)
                } label: {
                    Label {
                        Text(verbatim: session.language.text("Add \(station.name) to \(line.name)", "把 \(station.name) 加入 \(line.name)"))
                    } icon: {
                        Image(systemName: "mappin.and.ellipse")
                    }
                }
                .accessibilityIdentifier("line.addSelectedStation")
                // Decision 390: lesson 2's guide.
                .tutorialPanelTarget(.addSelectedStation)
                .id(TutorialTarget.addSelectedStation)
            }
            AddStopMenu(session: session, place: .end(line.stops.count), choices: stations)
                .equatable()
            // Decision 80: MapBuilder's add to line, where the station fits.
            AddStopMenu(session: session, place: .whereItFits, choices: stations)
                .equatable()
            Button {
                session.reverseSelectedLine()
            } label: {
                Label("Reverse Stop Order", systemImage: "arrow.left.arrow.right")
            }
            // Decision 134: without flexible dispatch its trains would stop
            // at the new last stop. Decision 172: with it only a ring with
            // a train running cannot go the other way round.
            .disabled(session.world.flexDispatch ? ringHasRunningTrain(line) : !line.assignedTrains.isEmpty)
            .accessibilityIdentifier("line.reverse")
        } header: {
            Text("Stops")
        } footer: {
            if line.isRing {
                Text("The last stop runs on to the first. Passengers waiting for a trip the line no longer takes leave.")
            } else {
                Text("Patterns keep calling at the same positions in the list. Passengers waiting for a trip the line no longer takes leave.")
            }
            if session.world.flexDispatch {
                if ringHasRunningTrain(line) {
                    Text("A ring cannot be reversed while one of its trains is running.")
                }
            } else if !line.assignedTrains.isEmpty {
                Text("Take the line's trains off it to reverse its stops.")
            }
        }
    }

    /// Decision 196: single track that holds the line to fewer trains
    /// under traffic control, and what to build.
    @ViewBuilder
    private func capacityWarning(_ line: ServiceLine) -> some View {
        if let warning = memo.capacityWarning(line.id, of: session) {
            Label {
                Text(verbatim: warning)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.footnote)
            .foregroundStyle(Theme.warning)
            .accessibilityIdentifier("line.capacityWarning")
        }
    }

    /// Whether `line` is a ring with a train running a service (decision
    /// 172), which `GameWorld.reverseLineStops(_:)` refuses.
    private func ringHasRunningTrain(_ line: ServiceLine) -> Bool {
        line.isRing && line.trains.contains { session.world.train(id: $0)?.execution != nil }
    }

    private func serviceSection(_ summary: LineServiceSummary, of line: ServiceLine) -> some View {
        Section {
            if showsAdvanced {
                routeMenus(line, pattern: summary.pattern)
            }
            Text(summary.callsText)
                .font(.footnote)
            ForEach(summary.levels, id: \.level) { level in
                levelRow(level, pattern: summary.pattern, of: line)
            }
            Text("\(summary.assigned) assigned · \(summary.running) on a trip")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            // Decision 196: the trains on the track without a line, not
            // only the one selected last (which may run for another line).
            AssignTrainMenu(session: session, line: line.id, pattern: summary.pattern, choices: session.unassignedTrainMenuChoices, language: session.language)
                .equatable()
            if let pattern = summary.pattern {
                Button("Remove This Pattern", role: .destructive) {
                    confirmingPanelRemoval = .removePattern(title: summary.title)
                }
                .removalConfirmation(
                    .removePattern(title: summary.title), isPresented: confirming(.removePattern(title: summary.title)),
                    language: session.language
                ) {
                    session.removePatternFromSelectedLine(pattern)
                }
            }
        } header: {
            Text(summary.title)
        }
    }

    /// Each ordered leg can keep its platform flexible, or bind the whole
    /// displayed directed walk. IDs are the map's physical track numbers;
    /// decision 201: the map button beside a leg shows its path on the map
    /// (arrows the way the trains go, the numbers along it), and each
    /// choice's map button in the route list shows it before it is picked.
    /// Decision 1606: four-track lines select stopping vs fast vs shared
    /// tracks for the line's main service.
    @ViewBuilder
    private func routeMenus(_ line: ServiceLine, pattern: Int?) -> some View {
        let calls = pattern.map { line.patterns[$0].calls } ?? Array(line.stops.indices)
        let outward = line.isRing ? calls + [0] : calls
        let order = line.isRing ? outward + outward.dropLast().reversed() : calls + calls.dropLast().reversed()
        let pairs = Array(zip(order, order.dropFirst()))
        let preview = session.routePreview
        let lane = routeLane(for: line, pattern: pattern)
        let language = session.language
        if pattern == nil, line.hasRouteLanes {
            TickStable(StableKey(line.id, lane, language)) {
                Picker(language.text("Service tracks", "依車種分線"), selection: Binding<Int>(
                    get: {
                        switch lane {
                        case nil: 0
                        case .local: 1
                        case .express: 2
                        }
                    },
                    set: { pick in
                        let next: RunLane? = pick == 1 ? .local : (pick == 2 ? .express : nil)
                        routeLaneChoice = RouteLaneSelection(line: line.id, lane: next)
                    }
                )) {
                    Text(verbatim: language.text("Shared", "共用")).tag(0)
                    Text(verbatim: language.text("Local", "普通車")).tag(1)
                    Text(verbatim: language.text("Express", "快車")).tag(2)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("line.route.lane")
            }
        }
        ForEach(pairs.indices, id: \.self) { index in
            let pair = pairs[index]
            let routeID = routeIdentifier(pattern: pattern, from: pair.0, to: pair.1, lane: lane)
            // Player's report on 154: worked out once a command, not at
            // every tick (decision 912's texts walk every line calling at
            // the station).
            let route = memo.routeLeg(line.id, from: pair.0, to: pair.1, pattern: pattern, lane: lane, of: session)
            let leg = "\(name(of: line.stops[pair.0])) → \(name(of: line.stops[pair.1]))"
            let previewing = session.isPreviewingRoute(from: pair.0, to: pair.1, pattern: pattern, lane: lane)
            let previewText = previewing ? preview.map { drawn in
                let text = drawn.text(in: language)
                return drawn.laneText(in: language).map { language.text("\($0) · \(text)", "\($0)・\(text)") } ?? text
            } : nil
            // Decision 184, later: drawn from these values alone, so a
            // running game's ticks leave the row alone.
            TickStable(StableKey(line.id, pattern, lane, pair.0, pair.1, route, leg, previewing, previewText)) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        // Player's report on 154: the choices in a list of
                        // their own, not a menu, which a running game drew
                        // again and sent back to its top while it was
                        // scrolled (and cut a long walk of tracks short).
                        Button {
                            routeChoosing = RouteChoosing(line: line.id, pattern: pattern, lane: lane, from: pair.0, to: pair.1, leg: leg)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: leg)
                                if let selectedText = route.selectedText {
                                    Text(selectedText).font(.caption)
                                } else if let fallbackText = route.fallbackText {
                                    Text(verbatim: language.text("Shared: \(fallbackText)", "共用：\(fallbackText)"))
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                } else {
                                    Text(verbatim: language.text("Automatic route", "自動選路")).font(.caption)
                                }
                                if let transferNote = route.transferNote {
                                    Label {
                                        Text(verbatim: transferNote)
                                    } icon: {
                                        Image(systemName: "arrow.triangle.swap")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("line.route.\(routeID)")
                        Button {
                            if previewing {
                                session.endRoutePreview(from: pair.0, to: pair.1, pattern: pattern, lane: lane)
                            } else {
                                session.previewRoute(from: pair.0, to: pair.1, pattern: pattern, lane: lane)
                            }
                        } label: {
                            Image(systemName: previewing ? "map.fill" : "map")
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text(verbatim: "\(previewing ? language.text("Hide from map", "從地圖隱藏") : language.text("Show on map", "在地圖上看")) · \(leg)"))
                        .accessibilityIdentifier("line.route.preview.\(routeID)")
                    }
                    if let previewText {
                        Text(verbatim: previewText)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .accessibilityIdentifier("line.route.preview.text")
                    }
                    if let platforms = route.platforms {
                        platformListRows(platforms, from: pair.0, to: pair.1, pattern: pattern, lane: lane)
                    }
                }
            }
            .onAppear {
                // Decision 201, later: the first route menus seen bring up
                // the card about track numbers and routes, once.
                if !routeHintSeen { session.routeMenusDidAppear() }
            }
        }
    }

    private func routeLane(for line: ServiceLine, pattern: Int?) -> RunLane? {
        guard pattern == nil, line.hasRouteLanes else { return nil }
        if let kept = routeLaneChoice, kept.line == line.id { return kept.lane }
        return line.defaultRouteLane
    }

    private func routeIdentifier(pattern: Int?, from: Int, to: Int, lane: RunLane?) -> String {
        let base = "\(pattern ?? -1).\(from).\(to)"
        return lane.map { "\(base).\($0.rawValue)" } ?? base
    }

    /// Decision 1834: the appearance `line`'s trains have now, which opens
    /// the picker, and what the choice does.
    private func trainAppearanceRow(_ line: LineID) -> some View {
        let language = session.language, now = session.trainAppearance(of: line)
        let title = TrainAppearanceOverrideRegistry.pickerSectionTitle.text(in: language)
        let name = now?.effectiveOption?.displayName(in: language)
            ?? TrainAppearanceOverrideRegistry.defaultAppearanceTitle.text(in: language)
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                appearanceHintSeen = true
                appearanceChoosing = TrainAppearanceChoosing(id: line)
            } label: {
                HStack(spacing: 8) {
                    Label {
                        Text(verbatim: title)
                    } icon: {
                        Image(systemName: "tram.fill")
                    }
                    Spacer(minLength: 8)
                    Text(verbatim: name)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(Text(verbatim: name))
            .accessibilityIdentifier("line.trainAppearance")
            // A choice kept but not usable now says so.
            Text(verbatim: now?.didFallbackToSystemDefault == true
                ? TrainAppearanceGateVerdict.fallbackToSystemDefaultAfterRevocation.message(in: language)
                : language.text(
                    "Changes how this line's trains look in 3D. Their speed and capacity stay the same.",
                    "換這條路線列車在 3D 裡的樣子，速度與載客量不變。"
                ))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    /// The route list of the leg being chosen (``routeChoosing``), worked
    /// out once a command as its row is.
    @ViewBuilder
    private func routeChoiceList(_ choosing: RouteChoosing) -> some View {
        let route = memo.routeLeg(choosing.line, from: choosing.from, to: choosing.to, pattern: choosing.pattern, lane: choosing.lane, of: session)
        RouteChoiceList(
            leg: choosing.leg, choices: route.choiceTexts, chosen: route.selected.flatMap { route.choices.firstIndex(of: $0) },
            hasChosen: route.selected != nil, pattern: choosing.pattern, lane: choosing.lane, from: choosing.from, to: choosing.to, language: session.language
        ) { choice in
            routeChoosing = nil
            session.setSelectedLineRoute(from: choosing.from, to: choosing.to, preference: choice.map { route.choices[$0] }, pattern: choosing.pattern, lane: choosing.lane)
        } preview: { choice in
            routeChoosing = nil
            session.previewRoute(from: choosing.from, to: choosing.to, pattern: choosing.pattern, lane: choosing.lane,
                                 choice: choice.map { .preference(route.choices[$0]) } ?? .automatic)
        } close: {
            routeChoosing = nil
        }
        .equatable()
    }

    /// Decision 755 (PLATFORM-BOOK PB-3): a leg's platforms in the order
    /// its trains try them, each but the first with buttons to move it up,
    /// down or off the list; a menu adding another of the station's
    /// platforms; and what keeps the list from working.
    private func platformListRows(_ leg: PlatformListLeg, from: Int, to: Int, pattern: Int?, lane: RunLane?) -> some View {
        let language = session.language
        let id = routeIdentifier(pattern: pattern, from: from, to: to, lane: lane)
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(leg.entries.indices, id: \.self) { index in
                let entry = leg.entries[index]
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: "\(index + 1). \(entry.text)")
                            .font(.caption)
                        if let problem = entry.problem {
                            Text(verbatim: problem)
                                .font(.caption2)
                                .foregroundStyle(Theme.warning)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("line.platforms.entry.\(id).\(index)")
                    if index >= 1 {
                        platformButton("chevron.up", label: language.text("Move up", "往前移"), disabled: index == 1) {
                            session.moveSelectedLinePlatform(at: index, by: -1, from: from, to: to, pattern: pattern, lane: lane)
                        }
                        platformButton("chevron.down", label: language.text("Move down", "往後移"), disabled: index == leg.entries.count - 1) {
                            session.moveSelectedLinePlatform(at: index, by: 1, from: from, to: to, pattern: pattern, lane: lane)
                        }
                        platformButton("minus.circle", label: language.text("Remove from the list", "從清單移除"), disabled: false) {
                            session.removeSelectedLinePlatform(at: index, from: from, to: to, pattern: pattern, lane: lane)
                        }
                        .accessibilityIdentifier("line.platforms.remove.\(id).\(index)")
                    }
                }
            }
            if leg.isList {
                Text(verbatim: language.text(
                    "Trains stop only at these, taking the first free one in order; when all are taken they wait.",
                    "列車只停這幾座，依序找空的停；都滿了就等。"
                ))
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
            }
            if !leg.choices.isEmpty {
                Menu {
                    ForEach(leg.choices.indices, id: \.self) { choice in
                        Button {
                            session.addSelectedLinePlatform(leg.choices[choice], from: from, to: to, pattern: pattern, lane: lane)
                        } label: {
                            Text(verbatim: leg.choiceTexts[choice])
                        }
                    }
                } label: {
                    Label {
                        Text(verbatim: language.text("Add a platform to try next", "加入備用月台"))
                    } icon: {
                        Image(systemName: "plus.circle")
                    }
                    .font(.caption)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("line.platforms.add.\(id)")
            }
            if let warning = leg.warning {
                Label {
                    Text(verbatim: warning)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.caption)
                .foregroundStyle(Theme.warning)
                .accessibilityIdentifier("line.platforms.warning.\(id)")
            }
        }
        .padding(.leading, 8)
    }

    /// One of a platform row's small buttons, a finger's width.
    private func platformButton(_ symbol: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .accessibilityLabel(Text(verbatim: label))
    }

    /// The trains a service is set to run at one level, with a stepper to
    /// change it (two at a time on a ring, one each way), what it can run
    /// and how far apart, and a menu for a target headway.
    private func levelRow(_ level: LevelServiceSummary, pattern: Int?, of line: ServiceLine) -> some View {
        let counts = pattern.map { line.patterns[$0].trainsInService } ?? line.trainsInService
        let targets = pattern.map { line.patterns[$0].targetHeadways } ?? line.targetHeadways
        let wanted = counts[level.level]
        let target = targets[level.level]
        let step = line.isRing ? 2 : 1
        return VStack(alignment: .leading, spacing: 4) {
            Stepper(
                onIncrement: {
                    session.setSelectedLineTrains(wanted + step, at: level.level, pattern: pattern)
                },
                onDecrement: {
                    session.setSelectedLineTrains(max(0, wanted - step), at: level.level, pattern: pattern)
                }
            ) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(levelSettingText(level.level, trains: wanted, target: target, in: session.language))
                        .font(.subheadline)
                    Text(level.text(in: session.language))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                }
            }
            // Decision 184, later: a menu the ticks leave alone. Decision
            // 196, later: a target headway is an advanced detail.
            let language = session.language
            if showsAdvanced {
                TickStable(StableKey(level.level, pattern, target, language)) {
                    Menu {
                        Button("By train count") {
                            session.setSelectedLineTargetHeadway(nil, at: level.level, pattern: pattern)
                        }
                        ForEach(Self.targets, id: \.self) { minutes in
                            Button(headwayText(minutes: minutes, in: language)) {
                                session.setSelectedLineTargetHeadway(minutes, at: level.level, pattern: pattern)
                            }
                        }
                    } label: {
                        Label(targetHeadwayText(target, in: language), systemImage: "clock.arrow.circlepath")
                            .font(.caption)
                    }
                }
            }
        }
    }

    private func addPatternSection(_ line: ServiceLine) -> some View {
        // Decision 184, later: menus drawn from the stops' names alone, so
        // a running game's ticks leave an open one alone.
        let names = line.stops.map { name(of: $0) }
        return Section {
            TickStable(StableKey(names, patternFirst)) {
                Picker("From", selection: $patternFirst) {
                    ForEach(names.indices, id: \.self) { index in
                        Text(names[index]).tag(index)
                    }
                }
            }
            TickStable(StableKey(names, patternLast)) {
                Picker("To", selection: $patternLast) {
                    ForEach(names.indices, id: \.self) { index in
                        Text(names[index]).tag(index)
                    }
                }
            }
            Toggle("Non-stop: call at the two ends only", isOn: $patternExpress)
            Button("Add") {
                session.addPatternToSelectedLine(from: patternFirst, to: patternLast, express: patternExpress)
            }
            .accessibilityIdentifier("line.pattern.add")
            // Decision 376: lesson 6's guide.
            .tutorialPanelTarget(.addPattern)
            .id(TutorialTarget.addPattern)
        } header: {
            Text(verbatim: StoppingPatternEntry.title(in: session.language))
        } footer: {
            Text("Services share every stretch of the line: at most one train every 2 minutes each way, the line's own service first.")
        }
    }

    // MARK: - Trains for a line (decision 101)

    /// A line's trains: decision 101's staffing while it has none, then its
    /// headway and trains (TestFlight 56.1). A ring runs each way's trains
    /// and has neither.
    @ViewBuilder
    private func trainsSection(_ line: ServiceLine) -> some View {
        if !line.isRing {
            // Decision 264: trains that cannot pass on single track shared
            // with another line, and the one tap that mends it.
            // Decision 266: in a lesson, once passing loops are unlocked.
            if session.allows(UnlockableTool.passingLoop), let shortfall = session.selectedLinePassingShortfall {
                passingShortfallSection(shortfall)
            }
            if line.trains.isEmpty {
                staffSection(line)
            } else if session.allows(UnlockableTool.addTrain) {
                // Decision 266: a lesson's lines run the train they open
                // with until more trains are taught.
                headwaySection(line)
            }
            // Decision 960: a line that runs changes its trains' type.
            if !line.trains.isEmpty, session.allows(UnlockableTool.addTrain) {
                refitSection(line)
            }
        }
    }

    /// Decision 274: how well its trains fit, and who waits at its ends;
    /// decision 332: who drives instead. Decision 779: on the overview.
    @ViewBuilder
    private func lineFeedbackSections(_ line: ServiceLine) -> some View {
        if !line.isRing, let feedback = session.world.lineFeedback(line.id) {
            feedbackSection(feedback)
        }
        modeShiftSection(line)
    }

    /// Decision 332: how many of the line's riders take a scooter or a car
    /// instead, between which stations most do, and what brings most of
    /// them back; nothing without riders switching. A tap opens the card
    /// of the station most of them switch from.
    @ViewBuilder
    private func modeShiftSection(_ line: ServiceLine) -> some View {
        if let modeShift, modeShift.key.line == line.id, let summary = modeShift.value {
            Section {
                let row = ModeShiftRow(summary: summary, text: summary.lineText(in: session.world, language: session.language),
                                       language: session.language)
                if let from = summary.top?.from, let station = session.world.station(id: from) {
                    Button {
                        session.selectStation(from)
                        session.lookAt(station.point)
                        screen.panel = .station
                    } label: {
                        row.foregroundStyle(Theme.textPrimary)
                    }
                    .accessibilityHint(Text(verbatim: session.language.text("Shows the station's details.", "顯示車站的詳細資料。")))
                    .accessibilityIdentifier("line.modeShift")
                } else {
                    row.accessibilityIdentifier("line.modeShift")
                }
            }
        }
    }

    /// What ``modeShift`` is worked out from for the selected line.
    private var modeShiftKey: LineModeShiftKey? {
        session.selectedLineID.map { LineModeShiftKey(world: session.world, line: $0) }
    }

    /// Works out ``modeShift`` for the line as `key` reads it, off the
    /// main actor; kept until what it depends on changes.
    /// Decision 1236: forwards task cancellation to the detached worker so
    /// switching lines or closing the panel stops background work immediately.
    private func workOutModeShift(_ key: LineModeShiftKey?) async {
        guard let key else { return }
        let world = session.world
        let id = key.line
        let task = Task.detached(priority: .utility) {
            world.lineModeShift(id) { !Task.isCancelled }
        }
        let value = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard !Task.isCancelled else { return }
        modeShift = (key, value)
    }

    /// Decision 274: yesterday's fit of the line's trains, and the people
    /// waiting at each end now as one, two or three people (art style).
    private func feedbackSection(_ feedback: LineFeedback) -> some View {
        let language = session.language
        return Section {
            if let fit = feedback.fit {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: fit.title(in: language))
                            .font(.footnote.weight(.semibold))
                        Text(verbatim: fit.advice(peakPercent: feedback.peakPercent, in: language))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                } icon: {
                    Image(systemName: fit == .justRight ? "checkmark.circle" : "exclamationmark.circle")
                        .foregroundStyle(fit == .justRight ? Theme.success : Theme.warning)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("line.trainFit")
            }
            ForEach(feedback.ends, id: \.station) { end in
                Label {
                    Text(verbatim: language.text(
                        "\(end.name): \(end.waiting) waiting · \(end.demand.title(in: language))",
                        "\(end.name)：\(end.waiting) 人在等・\(end.demand.title(in: language))"
                    ))
                    .font(.footnote)
                } icon: {
                    Image(systemName: Self.peopleSymbol(end.demand))
                        .foregroundStyle(Self.demandColor(end.demand))
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("line.endDemand")
            }
        } header: {
            Text(verbatim: language.text("How It Runs", "營運狀況"))
        }
    }

    /// One, two or three people, as the map's crowding marks count them.
    private static func peopleSymbol(_ demand: EndDemand) -> String {
        switch demand {
        case .calm: "person.fill"
        case .busy: "person.2.fill"
        case .crowded: "person.3.fill"
        }
    }

    private static func demandColor(_ demand: EndDemand) -> Color {
        switch demand {
        case .calm: Theme.success
        case .busy: Theme.warning
        case .crowded: Theme.error
        }
    }

    /// Decision 264: the line shares single track with another line's
    /// trains and has no place for them to pass.
    private func passingShortfallSection(_ shortfall: PassingPlaceShortfall) -> some View {
        let language = session.language
        return Section {
            Label {
                Text(verbatim: session.passingShortfallText(shortfall))
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.footnote)
            .foregroundStyle(Theme.warning)
            .accessibilityIdentifier("line.passingShortfall")
            Button {
                session.addPassingLoopToSelectedLine()
            } label: {
                Label {
                    Text(verbatim: language.text("Add a Passing Loop Here", "在這裡加待避線"))
                } icon: {
                    Image(systemName: "arrow.triangle.branch")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("line.addPassingLoop")
        }
    }

    /// The headway of a line that runs and its trains (TestFlight 54.1 and
    /// 56.1): choose how often a train comes and tap once; the trains it
    /// lacks are bought and placed where its trips start, those it no
    /// longer needs go to no line (those waiting back to the depot, the
    /// others after their trip), and its targets keep them evenly apart. Shown with Advanced folded too: it is the main
    /// way to run more trains, not a detail.
    private func headwaySection(_ line: ServiceLine) -> some View {
        let language = session.language
        let change = memo.headwayChange(line.id, headway: staffHeadway, of: session)
        let shortfall = memo.trainShortfall(line.id, of: session)
        return Section {
            Text(verbatim: language.text("Now: ", "目前：") + memo.trainsRowText(line.id, of: session))
                .font(.subheadline.monospacedDigit())
                .accessibilityIdentifier("line.headway.now")
            // Decision 2303: longer or shorter trains of the same type,
            // where the line's trains are counted.
            TrainCarsEditor(session: session, scope: .line(line.id), identifier: "line.cars")
                .id(line.id)
            // Decision 1344: what one more train would buy, before buying it.
            Button {
                showsCapacity = true
            } label: {
                Label {
                    Text(verbatim: LineCapacityCard.title(in: language))
                } icon: {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                }
                .font(.footnote)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("line.headway.capacity")
            // Decision 264: under simple rules, one more train in one tap,
            // with the passing loop it needs.
            if session.runsLinesForThePlayer {
                // Decision 682, later: what the one train it buys would do
                // to the line's day, as the headway button below says it.
                let estimate = memo.addTrainEstimate(line.id, of: session)
                if let estimate {
                    purchaseEstimate(estimate, identifier: "line.addTrain.estimate")
                }
                Button {
                    session.addTrainToSelectedLine()
                } label: {
                    Label {
                        Text(verbatim: language.text("Add a Train", "加開一列車"))
                    } icon: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(ThemeProminentButtonStyle())
                .accessibilityIdentifier("line.addTrain")
                // Decision 376: lesson 3's guide.
                .tutorialPanelTarget(.addTrain)
                .id(TutorialTarget.addTrain)
                if let estimate {
                    purchaseEstimateDetail(estimate, identifier: "line.addTrain.estimate.detail")
                }
            }
            if let shortfall {
                Label {
                    Text(verbatim: shortfall.warning(in: language))
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.footnote)
                .foregroundStyle(Theme.warning)
                .accessibilityIdentifier("line.trains.shortfall")
                Button {
                    session.fillSelectedLineTrains(shortfall)
                } label: {
                    Label {
                        Text(verbatim: shortfall.title(in: language))
                    } icon: {
                        Image(systemName: "plus.circle")
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!session.world.economy.canAfford(shortfall.cost))
                .accessibilityIdentifier("line.trains.fill")
            }
            headwayPicker
            // Decision 309: how two trains or more leave (TestFlight 77.1).
            if line.trains.count >= 2 {
                dispatchPatternMenu(line)
            }
            capacityWarning(line)
            if let change {
                if let limit = change.limitText(in: language) {
                    Text(verbatim: limit)
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                        .accessibilityIdentifier("line.headway.limit")
                }
                // Decision 682: what the trains it buys would do to the line's day.
                let estimate = change.buying > 0 ? memo.purchaseEstimate(
                    line.id, buying: change.buying, type: change.type, cars: change.cars, headway: staffHeadway, price: change.cost, of: session
                ) : nil
                if let estimate {
                    purchaseEstimate(estimate, identifier: "line.headway.estimate")
                }
                Button {
                    session.changeSelectedLineHeadway(change)
                } label: {
                    Label {
                        Text(verbatim: change.title(in: language))
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(ThemeProminentButtonStyle())
                .disabled(change.isUnchanged || !session.world.economy.canAfford(change.cost))
                .accessibilityIdentifier("line.headway.change")
                // Decision 376: lesson 6's guide.
                .tutorialPanelTarget(.headwayChange)
                .id(TutorialTarget.headwayChange)
                if let estimate {
                    purchaseEstimateDetail(estimate, identifier: "line.headway.estimate.detail")
                }
            }
        } header: {
            Text(verbatim: language.text("Headway and trains", "班距與列車數"))
        } footer: {
            Text(verbatim: language.text(
                "Pick how often a train comes and tap once: missing trains are bought and wait at the first station, extra ones leave the line after their trip, and the rest keep evenly apart.",
                "選班距後按一下：不夠的車會買好在第一站等候，多的車跑完這一趟後離開路線，其餘的保持等間隔。"
            ))
        }
        // The line's own headway, nearest of the choices, when it is
        // selected.
        .task(id: line.id) {
            guard let now = memo.runningHeadway(line.id, of: session) else { return }
            staffHeadway = GameWorld.staffingHeadways.min { abs($0 - now) < abs($1 - now) } ?? staffHeadway
        }
    }

    /// Decision 309: how the line's trains leave, evenly apart, from both
    /// ends at once or in pairs, and a line on what that does. A menu the
    /// ticks leave alone (decision 184, later).
    @ViewBuilder
    private func dispatchPatternMenu(_ line: ServiceLine) -> some View {
        let language = session.language
        let choices = session.selectedLineDispatchChoices
        if !choices.isEmpty {
            let current = LineDispatchPatternChoice(pattern: line.dispatchPattern)
            VStack(alignment: .leading, spacing: 4) {
                TickStable(StableKey(choices, current, language)) {
                    Menu {
                        ForEach(choices) { choice in
                            Button {
                                session.setSelectedLineDispatchPattern(choice.pattern)
                            } label: {
                                if choice == current {
                                    Label(choice.title(in: language), systemImage: "checkmark")
                                } else {
                                    Text(verbatim: choice.title(in: language))
                                }
                            }
                        }
                    } label: {
                        Label {
                            Text(verbatim: language.text("How trains leave: ", "發車方式：") + current.title(in: language))
                        } icon: {
                            Image(systemName: "arrow.left.arrow.right")
                        }
                        .font(.subheadline)
                    }
                    .accessibilityIdentifier("line.dispatchPattern")
                }
                Text(verbatim: session.dispatchPatternFooter(line.dispatchPattern))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    /// How often a train should come, for ``headwaySection(_:)`` and
    /// ``staffSection(_:)``. Author's report, 2026-10-14: six segments of
    /// "10 min" were cut to "1…" beside the map on a phone held on its
    /// side, so the segments hold the minutes alone and the unit is said
    /// once above them (and to VoiceOver on each).
    private var headwayPicker: some View {
        let language = session.language
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: language.text("Minutes between trains", "班距（分鐘）"))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityHidden(true)
            Picker(selection: $staffHeadway) {
                ForEach(GameWorld.staffingHeadways, id: \.self) { minutes in
                    Text(verbatim: "\(minutes)")
                        .accessibilityLabel(Text(verbatim: language.text("\(minutes) min", "\(minutes) 分")))
                        .tag(minutes)
                }
            } label: {
                Text(verbatim: language.text("A train every", "班距"))
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("line.staff.headway")
            .tutorialPanelTarget(.headwayPicker)
        }
    }

    /// How often a train should come on `line`, and what that takes: the
    /// trains its round trip needs, their price, and one button that buys,
    /// places and assigns them.
    /// Decision 682: over the button that buys, in one line, what the
    /// line would make a day with the trains and how that compares with
    /// now. On a phone on its side the page is a few lines high: the
    /// headway, this line and the button fit it together.
    private func purchaseEstimate(_ estimate: TrainPurchaseEstimate, identifier: String) -> some View {
        let language = session.language
        return Text(verbatim: estimate.summary(in: language))
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(estimate.tone == .better ? Theme.success : estimate.tone == .worse ? Theme.error : Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
    }

    /// Decision 682: under the button, the estimate's fares and running
    /// cost, how soon the trains pay for themselves, the riders, and what
    /// to make of it.
    private func purchaseEstimateDetail(_ estimate: TrainPurchaseEstimate, identifier: String) -> some View {
        let texts = estimate.detailTexts(in: session.language)
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(texts.enumerated()), id: \.offset) { _, text in
                Text(verbatim: text)
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(Theme.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    /// Decision 960: the line's trains changed to another type, each
    /// keeping its cars; those on a trip are left as they are.
    private func refitSection(_ line: ServiceLine) -> some View {
        let language = session.language
        let types = session.trainTypeCardChoices(forLine: line.id)
        return Section {
            TickStable(StableKey(types, refitType, language)) {
                Menu {
                    ForEach(types) { candidate in
                        Button {
                            refitType = candidate.id
                        } label: {
                            Text(verbatim: candidate.title)
                            Text(verbatim: candidate.detail ?? "")
                        }
                    }
                } label: {
                    Label {
                        Text(verbatim: refitType.map { Train.typeText($0, in: language) } ?? language.text("Choose a type", "選擇車種"))
                    } icon: {
                        Image(systemName: "tram")
                    }
                    .font(.footnote)
                    .frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("line.refit.type")
            }
            Button {
                showsRefitCatalog = true
            } label: {
                Label {
                    Text(verbatim: language.text("See the train types", "看車種型錄"))
                } icon: {
                    Image(systemName: "tram.circle")
                }
                .font(.footnote)
                .frame(minHeight: 44, alignment: .leading)
            }
            .accessibilityIdentifier("line.refit.catalog")
            .fullScreenCover(isPresented: $showsRefitCatalog) {
                RollingStockCatalogView(session: session, line: line.id, type: $refitType, cars: $refitCars)
                    .coversTheMap(session)
            }
            if let type = refitType {
                Button {
                    session.reformSelectedLine(type: type, cars: nil)
                } label: {
                    Label {
                        Text(verbatim: language.text(
                            "Change the line's trains to \(Train.typeText(type, in: language))",
                            "整線換成\(Train.typeText(type, in: language))"
                        ))
                    } icon: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("line.refit.start")
            }
        } header: {
            Text(verbatim: language.text("Change train type", "換車型"))
        } footer: {
            Text(verbatim: language.text(
                "Trains waiting for their next trip change type and keep their cars; the refit is paid for. Trains on a trip are left as they are.",
                "等下一趟的列車換成選的車種，節數不變，要付改裝費；正在行駛的列車維持原樣。"
            ))
        }
    }

    private func staffSection(_ line: ServiceLine) -> some View {
        let language = session.language
        let plan = memo.staffingPlan(line.id, headway: staffHeadway, type: staffType, cars: staffCars, of: session)
        return Section {
            // Decision 584: a train standing at one of its stops with no
            // line runs for it without buying another.
            ForEach(session.world.idleTrainsAtStops(of: line.id), id: \.self) { idle in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: session.world.idleTrainAtStopText(idle.train, at: idle.station, line: line.id, in: language))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        session.assignTrain(idle.train, toLine: line.id)
                    } label: {
                        Label {
                            Text(verbatim: language.text("Give It This Line", "配屬給這條線"))
                        } icon: {
                            Image(systemName: "arrow.turn.down.right")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("line.staff.idleTrain")
                }
            }
            headwayPicker
            // Decision 180: the type and the cars of the trains it buys.
            // Decision 184, later: a menu the ticks leave alone.
            let types = session.trainTypeCardChoices(forLine: line.id)
            TickStable(StableKey(types, staffType, language)) {
                Menu {
                    Button {
                        staffType = nil
                    } label: {
                        Text(verbatim: language.text("Line's default", "依路線預設"))
                    }
                    ForEach(types) { candidate in
                        Button {
                            staffType = candidate.id
                        } label: {
                            Text(verbatim: candidate.title)
                            Text(verbatim: candidate.detail ?? "")
                        }
                    }
                } label: {
                    Label {
                        Text(verbatim: staffType.map { Train.typeText($0, in: language) } ?? language.text("Line's default", "依路線預設"))
                    } icon: {
                        Image(systemName: "tram")
                    }
                    .font(.footnote)
                }
                .accessibilityIdentifier("line.staff.type")
            }
            // Decision 224 (2A): the same choice in the showroom, with the
            // train drawn and its price.
            Button {
                showsCatalog = true
            } label: {
                Label {
                    Text(verbatim: language.text("See the train types", "看車種型錄"))
                } icon: {
                    Image(systemName: "tram.circle")
                }
                .font(.footnote)
            }
            .accessibilityIdentifier("line.staff.catalog")
            // Decision 915: over the whole screen. A line with no trains
            // yet is started from it (report of 2026-12-03: a type chosen
            // there was taken for bought, and the line left with none).
            .fullScreenCover(isPresented: $showsCatalog) {
                RollingStockCatalogView(session: session, line: line.id, type: $staffType, cars: $staffCars,
                                        startsAtHeadway: line.assignedTrains.isEmpty ? staffHeadway : nil)
                    .coversTheMap(session)
            }
            capacityWarning(line)
            Stepper(value: $staffCars, in: Train.minimumCars...Train.maximumCars) {
                Text(verbatim: language.text("Cars a train: \(staffCars)", "每列節數：\(staffCars)"))
                    .monospacedDigit()
            }
            .accessibilityIdentifier("line.staff.cars")
            if let plan {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: language.text(
                        "Round trip \(plan.roundTripMinutes) min: \(plan.trains) \(plan.trains == 1 ? "train" : "trains"), \(headwayText(minutes: plan.actualHeadway, in: language).lowercased())",
                        "來回 \(plan.roundTripMinutes) 分鐘：需要 \(plan.trains) 列，\(headwayText(minutes: plan.actualHeadway, in: language))"
                    ))
                    .font(.subheadline)
                    Text(verbatim: language.text("Cost \(plan.cost.moneyText)", "費用 \(plan.cost.moneyText)"))
                        .font(.caption)
                        .foregroundStyle(session.world.economy.canAfford(plan.cost) ? Theme.textSecondary : Theme.error)
                    Text(verbatim: language.text(
                        "\(plan.pricePerTrain.moneyText) a train, \(plan.dailyCostPerTrain.moneyText) a day to keep on the line",
                        "每列 \(plan.pricePerTrain.moneyText)，在線上每列每日 \(plan.dailyCostPerTrain.moneyText)"
                    ))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("line.staff.plan")
                // Decision 682: what these trains would do to the line's day.
                let estimate = memo.purchaseEstimate(
                    line.id, buying: plan.trains, type: plan.type, cars: plan.cars, headway: staffHeadway, price: plan.cost, of: session
                )
                if let estimate {
                    purchaseEstimate(estimate, identifier: "line.staff.estimate")
                }
                Button {
                    session.staffSelectedLine(headway: staffHeadway, type: staffType, cars: staffCars)
                } label: {
                    Label {
                        Text(verbatim: language.text(
                            "Buy \(plan.trains) and Start Service",
                            "購買 \(plan.trains) 列並開始營運"
                        ))
                    } icon: {
                        Image(systemName: "tram.fill")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                // Decision 110: the section's main action, as the theme draws one.
                .buttonStyle(ThemeProminentButtonStyle())
                .disabled(!session.world.economy.canAfford(plan.cost))
                .accessibilityIdentifier("line.staff.start")
                // Decision 125: the tutorial's first line starts here.
                .tutorialPanelTarget(.staffLine)
                .id(TutorialTarget.staffLine)
                if let estimate {
                    purchaseEstimateDetail(estimate, identifier: "line.staff.estimate.detail")
                }
                // Decision 180: the trains already on the line, into this type and cars.
                if !line.assignedTrains.isEmpty {
                    Button {
                        session.reformSelectedLine(type: staffType ?? plan.type, cars: staffCars)
                    } label: {
                        Label {
                            Text(verbatim: language.text("Re-form the line's trains", "整線改編組"))
                        } icon: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("line.staff.reform")
                    .accessibilityHint(Text(verbatim: language.text(
                        "Trains waiting for their next trip are given the chosen type and cars; trains on a trip are left as they are.",
                        "正在等下一趟的列車換成選擇的車種與節數；正在行駛的列車維持原樣。"
                    )))
                }
            } else {
                Text(verbatim: language.text(
                    "Build track joining the line's stations, with a platform at each, and its trains can run.",
                    "鋪設連接各站的軌道並在每站設置月台後，列車就能行駛。"
                ))
                .font(.footnote)
                .foregroundStyle(Theme.warning)
            }
        } header: {
            Text(verbatim: language.text("Trains for \(line.name)", "\(line.name) 的列車"))
        } footer: {
            Text(verbatim: language.text(
                "The trains wait at the first station and leave one by one. Change counts per time of day below.",
                "列車在第一站等候，依班距逐一發車。各時段的列車數可在下方調整。"
            ))
        }
    }

    // MARK: - New line

    private func names(_ stations: [StationID]) -> String {
        stations.map { name(of: $0) }.joined(separator: " → ")
    }

    /// A new line from its ends (decision 100): the player picks the first
    /// and last stations on the map (and any on the way, to choose where
    /// the line goes), the stations the track passes between are found,
    /// and the player chooses which of them it calls at.
    private var draftSection: some View {
        let language = session.language
        let draft = session.lineDraft
        let stops = session.lineDraftStops
        // Decision 568: the map's pill says the draft's line and what
        // opening it brings; the panel keeps the stations.
        // Decision 1848: not over the 3D map, whose draft bar goes while
        // this panel is open.
        let drawsOnMap = !onMap3D && !session.lineDrawingChrome(linesPanelOpen: true).panelShowsSummary
        let stopsPicking = session.isPickingLineStops && !onMap3D
        return Section {
            if draft.isEmpty, let need = session.linesPanelFirstLineNeed {
                // Decision 508: with no line yet, what this form is for, its
                // Pick on Map the button that does it.
                firstLineHeading(need)
            } else if draft.isEmpty {
                Text(verbatim: language.text(
                    "Pick the line's first and last stations. The stations the track passes between them are found for you.",
                    "選路線的起點和終點，沿途經過的車站會依軌道自動找出。"
                ))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            } else {
                // The draft's one line: stops, length, time and price, or
                // why no track joins them. Decision 568: not while the
                // map's pill says it, beside the last station picked.
                if !drawsOnMap {
                    LineDraftSummaryRow(session: session)
                }
                LabeledContent {
                    Text(verbatim: names(draft))
                } label: {
                    Text(verbatim: language.text("Picked", "已點選"))
                }
            }
            Button {
                if stopsPicking {
                    session.stopPickingLineStops()
                } else {
                    pickStationsOnMap()
                }
            } label: {
                Label {
                    Text(verbatim: stopsPicking
                         ? language.text("Stop Picking", "停止選站")
                         : language.text("Pick on Map", "在地圖上選站"))
                } icon: {
                    Image(systemName: stopsPicking ? "hand.tap.fill" : "hand.tap")
                }
            }
            .accessibilityIdentifier("line.draft.pick")
            .tutorialPanelTarget(.pickLineStops)
            .id(Self.draftAnchor)
            Button("Add Selected Station") {
                session.addSelectedStationToLineDraft()
            }
            Button("Remove Last Stop") {
                session.removeLastLineDraftStop()
            }
            .disabled(draft.isEmpty)
            if draft.count >= 2 {
                if let route = session.lineDraftRoute {
                    if route.count > draft.count {
                        stoppingControls(route)
                    }
                } else if let gap = session.lineDraftGap {
                    // Decision 284: why, and what joins them.
                    Text(verbatim: session.world.lineDraftGapText(gap, in: language))
                    .font(.footnote)
                    .foregroundStyle(Theme.warning)
                    .accessibilityIdentifier("line.draft.gap")
                }
                // Decision 110: the new line drawn as its stops.
                RouteStrip(names: stops.map { name(of: $0) }, color: Theme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: names(stops))
                        .font(.subheadline)
                    Text(verbatim: language.text("\(stops.count) stops", "共 \(stops.count) 站"))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("line.draft.stops")
                // Decision 264: under simple rules, the train and the
                // passing loop the line opens with, and their price.
                if !drawsOnMap, let opening = session.lineOpeningPreview {
                    Text(verbatim: opening.contentsText(in: language))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("line.draft.opening")
                }
            }
            Button {
                // Decision 303: the card with its hours and trains first,
                // where the game runs the line's trains.
                session.confirmLineDraft()
            } label: {
                Text("Create Line")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            // Decision 110: the section's main action, as the theme draws one.
            .buttonStyle(ThemeProminentButtonStyle())
            .disabled(stops.count < 2)
            .accessibilityIdentifier("line.draft.create")
            .tutorialPanelTarget(.createLine)
            .id(TutorialTarget.createLine)
            if !draft.isEmpty {
                Button(role: .destructive) {
                    session.clearLineDraft()
                } label: {
                    Text(verbatim: language.text("Clear", "清除"))
                }
            }
        } header: {
            Text("New line")
        }
    }

    /// Which stations along `route` the new line calls at: every one, only
    /// those picked, or the player's own choice, one switch a station (the
    /// ends always on).
    @ViewBuilder
    private func stoppingControls(_ route: [StationID]) -> some View {
        let language = session.language
        Picker(selection: Binding(get: { session.lineDraftStopping }, set: { session.lineDraftStopping = $0 })) {
            ForEach(LineDraftStopping.allCases, id: \.self) { stopping in
                Text(verbatim: stopping.title(in: language)).tag(stopping)
            }
        } label: {
            Text(verbatim: language.text("Calls at", "停靠方式"))
        }
        .pickerStyle(.inline)
        .accessibilityIdentifier("line.draft.stopping")
        if session.lineDraftStopping == .custom {
            ForEach(Array(route.enumerated()), id: \.offset) { index, station in
                let isEnd = index == 0 || index == route.count - 1
                Toggle(isOn: Binding(
                    get: { isEnd || !session.lineDraftSkipped.contains(station) },
                    set: { _ in session.toggleLineDraftStop(station) }
                )) {
                    Text(verbatim: name(of: station))
                }
                .disabled(isEnd)
            }
        }
    }
}

private extension View {
    func lineModals(of panel: LinesPanel, active: Bool) -> some View {
        panel.modals(self, active: active)
    }
}

/// Decision 194: a line's fares and four running costs over its report's
/// days, as bars, and for a line that lost money why: at most two reasons,
/// each with the figure that shows it. An equatable view of the diagnosis,
/// which only a command or a new game day changes: the game's ticks leave
/// it alone.
///
/// Decision 194, later: beside each reason the change that answers it
/// (``LineLossFix``), asked before it is made; one the balance does not
/// pay for is off, and says so.
extension LinesPanel {
    /// Decision 1139: a leg no train can drive, why and what to do, and
    /// "Show me": the panel closes and the map frames the place.
    fileprivate func lineBlockRow(_ row: LineBlockRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: row.title)
                        .fontWeight(.semibold)
                    Text(verbatim: row.reason)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.warning)
            }
            .font(.footnote)
            if row.region != nil {
                Button {
                    session.showLineBlock(row)
                    screen.panel = nil
                } label: {
                    Label {
                        Text(verbatim: session.lineBlockShowTitle)
                    } icon: {
                        Image(systemName: "scope")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("line.block.show.\(row.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("line.block.\(row.id)")
    }

    /// Decision 1195 (`MELODY-WORKSHOP-SOUND-HUB`): line outbound/inbound
    /// departure melody pickers, quick previews, and Sound Hub entry.
    @ViewBuilder
    private func lineDepartureMelodyControls(_ line: ServiceLine) -> some View {
        let language = session.language
        if let sounds = session.lineSoundsChoice(for: line.id) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: LineSoundsChoice.sectionTitle(in: language))
                    .font(.subheadline.weight(.medium))
                lineMelodyRow(sounds: sounds, direction: .outbound, identifier: "line.melody.outbound")
                lineMelodyRow(sounds: sounds, direction: .inbound, identifier: "line.melody.inbound")
                Button {
                    soundHub = MelodyWorkshopSheet(
                        id: (soundHub?.id ?? 0) + 1,
                        draft: MelodyDraft(newIn: session.world, language: language),
                        initialTab: .library,
                        lineID: line.id
                    )
                } label: {
                    Label {
                        Text(verbatim: MelodyWorkshopHubText.openHubButtonTitle(in: language))
                    } icon: {
                        Image(systemName: "music.note.house")
                    }
                    .font(.footnote)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("line.soundHub")
                Text(verbatim: LineSoundsChoice.note(in: language))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private func lineMelodyRow(
        sounds: LineSoundsChoice,
        direction: LineDirection,
        identifier: String
    ) -> some View {
        let language = session.language
        return HStack(spacing: 4) {
            Picker(selection: Binding(
                get: { sounds.pick(for: direction) },
                set: { session.setLineDepartureMelody(sounds.lineID, direction: direction, to: $0) }
            )) {
                ForEach(sounds.picks, id: \.self) { pick in
                    Text(verbatim: sounds.title(for: pick, in: language)).tag(pick)
                }
            } label: {
                Text(verbatim: sounds.directionTitle(direction, in: language))
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier(identifier)

            Button {
                session.previewLineMelody(sounds.lineID, direction: direction)
            } label: {
                Label {
                    Text(verbatim: language.text(
                        "Play \(sounds.directionTitle(direction, in: language))",
                        "試聽\(sounds.directionTitle(direction, in: language))"
                    ))
                } icon: {
                    Image(systemName: "play.circle.fill")
                }
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(minWidth: 36, minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("\(identifier).play")
        }
    }

    /// The selected line's rename and code alerts and its train diagram,
    /// on the page that shows its sections (decision 481); `active` false
    /// leaves them to the other page.
    fileprivate func modals(_ content: some View, active: Bool) -> some View {
        content
            .renameAlert(
                title: session.language.text("Rename Line", "路線更名"),
                name: active ? $renamingLine : .constant(nil),
                language: session.language
            ) { name in
                session.renameSelectedLine(to: name)
            }
            .lineCodeAlert(code: active ? $editingCode : .constant(nil), language: session.language) { code in
                session.setSelectedLineCode(code)
            }
            // REVIEW-L40: the route list of a leg, on whichever page shows
            // the line's services: the panel's first page shows them too
            // (a tutorial, or stations being picked), and tapping a leg
            // there opened nothing until a line's page did.
            .sheet(item: active ? $routeChoosing : .constant(nil)) { choosing in
                routeChoiceList(choosing)
            }
            // Decision 1834: the appearances of a line's trains.
            .sheet(item: active ? $appearanceChoosing : .constant(nil)) { choosing in
                TrainAppearanceSheet(session: session, line: choosing.id)
                    .coversTheMap(session)
            }
            // Decision 206: the train diagram over the whole screen.
            .fullScreenCover(isPresented: active ? $showsDiagram : .constant(false)) {
                if let id = session.selectedLineID {
                    TrainDiagramView(session: session, line: id)
                        .coversTheMap(session)
                }
            }
            .fullScreenCover(isPresented: active ? $showsRoster : .constant(false)) {
                if let id = session.selectedLineID {
                    TrainRosterView(session: session, line: id)
                        .coversTheMap(session)
                }
            }
            // Decision 1344: the capacity estimate and the gradient profile.
            .sheet(isPresented: active ? $showsCapacity : .constant(false)) {
                if let id = session.selectedLineID {
                    LineCapacitySheet(session: session, line: id)
                        .coversTheMap(session)
                }
            }
            .sheet(isPresented: active ? $showsProfile : .constant(false)) {
                if let id = session.selectedLineID {
                    LineProfileSheet(session: session, line: id)
                        .coversTheMap(session)
                }
            }
            .sheet(item: active ? $soundHub : .constant(nil)) { sheet in
                MelodyWorkshopView(
                    session: session,
                    draft: sheet.draft,
                    initialTab: sheet.initialTab,
                    lineID: sheet.lineID
                )
                .coversTheMap(session)
            }
    }

    /// Whether the panel removal `removal` is the one asking first.
    fileprivate func confirming(_ removal: RemovalConfirmation) -> Binding<Bool> {
        Binding(
            get: { confirmingPanelRemoval == removal },
            set: { if !$0, confirmingPanelRemoval == removal { confirmingPanelRemoval = nil } }
        )
    }
}

/// Decision 1258: a stop's piece of a line's spine (the Android version's
/// stop spine): the line's colour above and below its dot, none above the
/// first or below the last; a train calling there in the station gold
/// ringed in ink, larger. Drawn in its own size, the row's height.
private struct LineStopSpine: View {
    let isFirst: Bool
    let isLast: Bool
    let hasTrain: Bool
    let lineColor: Color
    let trainFill: Color
    let trainRing: Color
    let ground: Color

    var body: some View {
        let (first, last, train) = (self.isFirst, self.isLast, self.hasTrain)
        let (line, fill, ring, ground) = (self.lineColor, self.trainFill, self.trainRing, self.ground)
        // Ring then dot: the train's larger, in ink and gold.
        let dots: [(radius: CGFloat, color: Color)] = train ? [(7.5, ring), (5.5, fill)] : [(5.5, ground), (4, line)]
        Canvas { @Sendable context, size in
            let x = size.width / 2
            let y = size.height / 2
            let width: CGFloat = 3.5
            if !first {
                context.fill(Path(CGRect(x: x - width / 2, y: 0, width: width, height: y)), with: .color(line))
            }
            if !last {
                context.fill(Path(CGRect(x: x - width / 2, y: y, width: width, height: size.height - y)), with: .color(line))
            }
            for dot in dots {
                let r = dot.radius
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(dot.color))
            }
        }
        .frame(width: 18)
        .accessibilityHidden(true)
    }
}

private struct LineLossCard: View, Equatable {
    let diagnosis: LineLossDiagnosis
    let language: DisplayLanguage
    let session: GameSession
    let lineName: String
    let fixes: [LineLossReason.Kind: LineLossFix]
    /// The reasons whose fix the balance does not pay for.
    let shortOfMoney: Set<LineLossReason.Kind>
    /// The fix whose confirmation is open.
    @State private var asking: LineLossFix?

    nonisolated static func == (lhs: LineLossCard, rhs: LineLossCard) -> Bool {
        lhs.diagnosis == rhs.diagnosis && lhs.language == rhs.language && lhs.session === rhs.session
            && lhs.lineName == rhs.lineName && lhs.fixes == rhs.fixes && lhs.shortOfMoney == rhs.shortOfMoney
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: diagnosis.spanText(in: language))
                .font(.caption.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(diagnosis.bars(in: language)) { bar in
                    barRow(bar)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("line.costs")
            // NEXT_PRIORITIES §22.17: the last seven days' punctuality,
            // with Taiwan Railway's real year beside it.
            if let weekly = diagnosis.weeklyPunctuality {
                Text(verbatim: weekly.text(in: language))
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("line.weeklyPunctuality")
            }
            // Decision 207: with realistic operation, how many trips were
            // on time.
            if let punctuality = diagnosis.punctualityText(in: language) {
                Text(verbatim: punctuality)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("line.punctuality")
            }
            if diagnosis.isLosing {
                Text(verbatim: language.text("Why it loses money", "為什麼虧錢"))
                    .font(.caption.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                ForEach(diagnosis.reasons, id: \.self) { reason in
                    reasonRow(reason)
                }
                if let text = diagnosis.noReasonText(in: language) {
                    Text(verbatim: text)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("line.loss")
        .confirmationDialog(
            Text(verbatim: asking.map { $0.kind.title(in: language) } ?? ""),
            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
            titleVisibility: .visible,
            presenting: asking
        ) { fix in
            Button {
                session.applyLineLossFix(fix, to: diagnosis.line)
            } label: {
                Text(verbatim: fix.title(in: language))
            }
            Button(role: .cancel) {
            } label: {
                Text(verbatim: language.text("Cancel", "取消"))
            }
        } message: { fix in
            Text(verbatim: fix.question(on: lineName, in: language))
        }
    }

    /// The item and its amount, over a bar as long as the amount next to
    /// the largest of the five: green for the fares, red for a cost.
    private func barRow(_ bar: LineLossDiagnosis.Bar) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: bar.title)
                    .font(bar.isFares ? Font.footnote.weight(.semibold) : Font.footnote)
                Spacer(minLength: 8)
                Text(verbatim: bar.amount.moneyText)
                    .font(.footnote.monospacedDigit())
            }
            MeterBar(fraction: CGFloat(bar.permille) / 1_000, fill: bar.isFares ? Theme.success : Theme.error, track: Theme.chip,
                     minimumWidth: CGFloat(bar.permille > 0 ? 3 : 0))
                .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: bar.text))
        .accessibilityIdentifier("line.cost.\(bar.id)")
    }

    private func reasonRow(_ reason: LineLossReason) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            reasonLabel(reason)
            if let fix = fixes[reason.kind] {
                // The tutorial points at the first fix shown (decision 188).
                if reason.kind == diagnosis.reasons.first(where: { fixes[$0.kind] != nil })?.kind {
                    fixButton(fix)
                        .tutorialPanelTarget(.lineLossFix)
                } else {
                    fixButton(fix)
                }
            }
        }
    }

    /// The fix's button, at least 44 points each way; off, with the
    /// reason under it, when the money does not reach.
    private func fixButton(_ fix: LineLossFix) -> some View {
        let short = shortOfMoney.contains(fix.kind)
        return VStack(alignment: .leading, spacing: 2) {
            Button {
                asking = fix
            } label: {
                Text(verbatim: fix.title(in: language))
                    .font(.footnote.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(short)
            .accessibilityHint(Text(verbatim: short ? fix.shortOfMoneyText(in: language) : ""))
            .accessibilityIdentifier("line.loss.fix.\(fix.kind.rawValue)")
            if short {
                Text(verbatim: fix.shortOfMoneyText(in: language))
                    .font(.caption)
                    .foregroundStyle(Theme.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 28)
    }

    private func reasonLabel(_ reason: LineLossReason) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: reason.title(in: language))
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: reason.detail(in: language))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } icon: {
            Image(systemName: Self.symbol(of: reason.kind))
                .foregroundStyle(Theme.warning)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("line.loss.reason.\(reason.kind.rawValue)")
    }

    private static func symbol(of kind: LineLossReason.Kind) -> String {
        switch kind {
        case .tooManyTrains: "tram.fill"
        case .longHeadway: "clock"
        case .emptyRuns: "arrow.uturn.left"
        case .lowLoad: "person.2"
        }
    }
}

/// Decision 301: how riders find a line, three scores out of 100 each
/// with a face, the figure it comes from, and for the weakest one below good
/// what helps; beside it decision 194's one-tap fix, asked before it is made.
/// An equatable view, which only a command or a new game day changes.
private struct LineSatisfactionCard: View, Equatable {
    let satisfaction: LineSatisfaction
    let language: DisplayLanguage
    let session: GameSession
    let lineName: String
    let fix: LineLossFix?
    let shortOfMoney: Bool
    @State private var asking: LineLossFix?

    nonisolated static func == (lhs: LineSatisfactionCard, rhs: LineSatisfactionCard) -> Bool {
        lhs.satisfaction == rhs.satisfaction && lhs.language == rhs.language && lhs.session === rhs.session
            && lhs.lineName == rhs.lineName && lhs.fix == rhs.fix && lhs.shortOfMoney == rhs.shortOfMoney
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: satisfaction.spanText(in: language))
                .font(.caption.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if let text = satisfaction.waitingText(in: language) {
                Text(verbatim: text)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(satisfaction.items) { item in
                itemRow(item, weakest: item.aspect == satisfaction.weakest?.aspect)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("line.satisfaction")
        .confirmationDialog(
            Text(verbatim: asking.map { $0.title(in: language) } ?? ""),
            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
            titleVisibility: .visible,
            presenting: asking
        ) { fix in
            Button {
                session.applyLineLossFix(fix, to: satisfaction.line)
            } label: {
                Text(verbatim: fix.title(in: language))
            }
            Button(role: .cancel) {
            } label: {
                Text(verbatim: language.text("Cancel", "取消"))
            }
        } message: { fix in
            Text(verbatim: fix.question(on: lineName, in: language))
        }
    }

    private func itemRow(_ item: LineSatisfaction.Item, weakest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                face(item.grade)
                Text(verbatim: item.title(in: language))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(verbatim: item.scoreText(in: language))
                    .font(item.score == nil ? Font.footnote : Font.footnote.monospacedDigit().weight(.semibold))
                    .foregroundStyle(item.score == nil ? Theme.textSecondary : Theme.textPrimary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: item.spokenText(in: language)))
            if let score = item.score {
                MeterBar(fraction: CGFloat(score) / 100, fill: Self.colour(of: item.grade), track: Theme.chip,
                         minimumWidth: CGFloat(score > 0 ? 3 : 0))
                    .frame(height: 6)
                .padding(.leading, 28)
                .accessibilityHidden(true)
            }
            Text(verbatim: item.detail(in: language))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 28)
                .accessibilityHidden(true)
            if weakest, let advice = item.advice(in: language) {
                Text(verbatim: advice)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 28)
                if let fix, item.aspect.fixKind != nil {
                    fixButton(fix)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("line.satisfaction.\(item.aspect.rawValue)")
    }

    /// The face of `grade` (our own drawings, decision 301), or a dash's
    /// circle before there is a score.
    @ViewBuilder
    private func face(_ grade: LineSatisfaction.Grade?) -> some View {
        Group {
            switch grade {
            case .good: Image("RatingGood").renderingMode(.template).resizable()
            case .fair: Image("RatingFair").renderingMode(.template).resizable()
            case .poor: Image("RatingPoor").renderingMode(.template).resizable()
            case nil: Image(systemName: "circle.dashed").resizable()
            }
        }
        .scaledToFit()
        .frame(width: 20, height: 20)
        .foregroundStyle(Self.colour(of: grade))
        .accessibilityHidden(true)
    }

    private static func colour(of grade: LineSatisfaction.Grade?) -> Color {
        switch grade {
        case .good: Theme.success
        case .fair: Theme.warning
        case .poor: Theme.error
        case nil: Theme.textSecondary
        }
    }

    /// The fix's button, at least 44 points each way; off, with the
    /// reason under it, when the money does not reach.
    private func fixButton(_ fix: LineLossFix) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                asking = fix
            } label: {
                Text(verbatim: fix.title(in: language))
                    .font(.footnote.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(shortOfMoney)
            .accessibilityHint(Text(verbatim: shortOfMoney ? fix.shortOfMoneyText(in: language) : ""))
            .accessibilityIdentifier("line.satisfaction.fix")
            if shortOfMoney {
                Text(verbatim: fix.shortOfMoneyText(in: language))
                    .font(.caption)
                    .foregroundStyle(Theme.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 28)
    }
}

/// A stop's menu on the selected line: move it, insert a station before
/// it, or remove it. An equatable view of the stop and the stations' names:
/// the game loop replaces the world every tick, and an open native menu
/// drawn again is rebuilt, back to its top (TestFlight 54.1).
private struct StopMenu: View, Equatable {
    let session: GameSession
    let index: Int
    let count: Int
    let stationName: String
    let choices: [MenuChoice<StationID>]
    /// Whether Remove Stop is asking first (UI review 2026-10-28, A).
    @State private var confirmsRemoval = false

    nonisolated static func == (lhs: StopMenu, rhs: StopMenu) -> Bool {
        lhs.session === rhs.session && lhs.index == rhs.index && lhs.count == rhs.count
            && lhs.stationName == rhs.stationName && lhs.choices == rhs.choices
    }

    var body: some View {
        Menu {
            Button("Move Up") {
                session.moveStopOfSelectedLine(at: index, by: -1)
            }
            .disabled(index == 0)
            Button("Move Down") {
                session.moveStopOfSelectedLine(at: index, by: 1)
            }
            .disabled(index == count - 1)
            Menu("Insert Before") {
                ForEach(choices) { station in
                    Button(station.title) {
                        session.insertStopIntoSelectedLine(station.id, at: index)
                    }
                }
            }
            Button("Remove Stop", role: .destructive) {
                confirmsRemoval = true
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: 44, minHeight: 32)
        }
        .accessibilityLabel(Text(verbatim: session.language.text("Edit stop \(index + 1), \(stationName)", "編輯第 \(index + 1) 站，\(stationName)")))
        .removalConfirmation(.removeStop(station: stationName), isPresented: $confirmsRemoval, language: session.language) {
            session.removeStopFromSelectedLine(at: index)
        }
    }
}

/// The trains on the track without a line, to give one to a service of
/// line `line` (decision 196). Equatable, as ``StopMenu``; with none, it
/// says how to get one.
private struct AssignTrainMenu: View, Equatable {
    let session: GameSession
    let line: LineID
    let pattern: Int?
    let choices: [MenuChoice<TrainID>]
    let language: DisplayLanguage

    nonisolated static func == (lhs: AssignTrainMenu, rhs: AssignTrainMenu) -> Bool {
        lhs.session === rhs.session && lhs.line == rhs.line && lhs.pattern == rhs.pattern
            && lhs.choices == rhs.choices && lhs.language == rhs.language
    }

    var body: some View {
        if choices.isEmpty {
            Text(verbatim: language.text(
                "Every train on the track has a line. Buy one and place it at a station, or take one off its line, to assign it here.",
                "軌道上的列車都已有路線。買一列放到車站，或把一列移出原路線，就能配屬到這裡。"
            ))
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
        } else {
            Menu {
                ForEach(choices) { train in
                    Button(train.title) {
                        session.assignTrain(train.id, toLine: line, pattern: pattern)
                    }
                }
            } label: {
                Label {
                    Text(verbatim: language.text("Assign a Train…", "配屬列車…"))
                } icon: {
                    Image(systemName: "tram.fill")
                }
            }
            .accessibilityIdentifier("line.assignTrain.\(pattern ?? -1)")
        }
    }
}

/// A menu of every station to add to the selected line, at the end or
/// where it fits (decision 80, MapBuilder's add to line). Equatable, as
/// ``StopMenu``.
private struct AddStopMenu: View, Equatable {
    enum Place: Equatable {
        /// After the last of the line's `count` stops.
        case end(Int)
        case whereItFits
    }

    let session: GameSession
    let place: Place
    let choices: [MenuChoice<StationID>]

    nonisolated static func == (lhs: AddStopMenu, rhs: AddStopMenu) -> Bool {
        lhs.session === rhs.session && lhs.place == rhs.place && lhs.choices == rhs.choices
    }

    var body: some View {
        switch place {
        case let .end(count):
            Menu {
                buttons { session.insertStopIntoSelectedLine($0, at: count) }
            } label: {
                Label("Add Stop at the End", systemImage: "plus.circle")
            }
        case .whereItFits:
            Menu {
                buttons { session.addStationToSelectedLine($0) }
            } label: {
                Label("Add Stop Where It Fits", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            }
            .accessibilityIdentifier("line.addStopWhereItFits")
        }
    }

    /// A button for every station, calling `choose` with its ID.
    private func buttons(_ choose: @escaping @MainActor (StationID) -> Void) -> some View {
        ForEach(choices) { station in
            Button(station.title) {
                choose(station.id)
            }
        }
    }
}

/// An alert to type a new name in, shown while `name` is not `nil`: the
/// rename button calls `rename` with what was typed. Kept out of the
/// panel's redraw on every tick (``TickStable``), so the field is not
/// rebuilt under the player's finger and keeps its keyboard (TestFlight
/// 60.1). So `rename` must depend on nothing but the key: both panels'
/// rename whichever line or station is selected when it is pressed.
private struct RenameAlert: ViewModifier {
    let title: String
    @Binding var name: String?
    let language: DisplayLanguage
    let rename: (String) -> Void

    func body(content: Content) -> some View {
        content.background {
            TickStable(StableKey(title, name, language)) {
                alert
            }
        }
    }

    private var alert: some View {
        Color.clear.alert(
            Text(verbatim: title),
            isPresented: Binding(get: { name != nil }, set: { if !$0 { name = nil } })
        ) {
            TextField(text: Binding(get: { name ?? "" }, set: { name = $0 })) {
                Text(verbatim: language.text("Name", "名稱"))
            }
            .accessibilityIdentifier("rename.field")
            Button {
                if let typed = name { rename(typed) }
                name = nil
            } label: {
                Text(verbatim: language.text("Rename", "更名"))
            }
            Button(role: .cancel) {
                name = nil
            } label: {
                Text(verbatim: language.text("Cancel", "取消"))
            }
        }
    }
}

/// Decision 216: an alert to type a line's code in, shown while `code` is
/// not `nil`; blank asks for the app's own code again. Kept out of the
/// panel's redraw on every tick as ``RenameAlert`` is, so the field keeps
/// its keyboard; `save` sets whichever line is selected when it is pressed.
private struct LineCodeAlert: ViewModifier {
    @Binding var code: String?
    let language: DisplayLanguage
    let save: (String) -> Void

    func body(content: Content) -> some View {
        content.background {
            TickStable(StableKey(code, language)) {
                alert
            }
        }
    }

    private var alert: some View {
        Color.clear.alert(
            Text(verbatim: language.text("Line Code", "線號")),
            isPresented: Binding(get: { code != nil }, set: { if !$0 { code = nil } })
        ) {
            TextField(text: Binding(get: { code ?? "" }, set: { code = $0 })) {
                Text(verbatim: language.text("Automatic", "自動"))
            }
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .accessibilityIdentifier("lineCode.field")
            Button {
                if let typed = code { save(typed) }
                code = nil
            } label: {
                Text(verbatim: language.text("Save", "儲存"))
            }
            Button(role: .cancel) {
                code = nil
            } label: {
                Text(verbatim: language.text("Cancel", "取消"))
            }
        } message: {
            Text(verbatim: language.text(
                "One to three letters A–Z or digits, such as BL or R2. Leave it empty for a code from the line's colour.",
                "一到三個英文字母或數字，例如 BL、R2。留空就依路線顏色自動給。"
            ))
        }
    }
}

extension View {
    /// Decision 216: a line code alert (see `LineCodeAlert`).
    func lineCodeAlert(code: Binding<String?>, language: DisplayLanguage, save: @escaping (String) -> Void) -> some View {
        modifier(LineCodeAlert(code: code, language: language, save: save))
    }

    /// A rename alert (see `RenameAlert`).
    func renameAlert(title: String, name: Binding<String?>, language: DisplayLanguage,
                     rename: @escaping (String) -> Void) -> some View {
        modifier(RenameAlert(title: title, name: name, language: language, rename: rename))
    }
}

/// What a line's ``GameWorld/lineModeShift(_:)`` is worked out from: the
/// line and what every station's day reads (``RidershipInputs``).
struct LineModeShiftKey: Equatable {
    let line: LineID
    let inputs: RidershipInputs

    init(world: GameWorld, line: LineID) {
        self.line = line
        inputs = RidershipInputs(world: world)
    }
}

/// Decision 472: a line's row's small trend line of riders over its last
/// days, beside a bar of how full its fullest train was (the trains' load
/// bar: ink, red only over 100%), and the week's change in words. The
/// trend line is a picture of the words beside it, so VoiceOver reads the
/// words; the selected line's charts below have the audio graph.
private struct LineTrendStrip: View {
    let report: LineReport
    let language: DisplayLanguage

    var body: some View {
        let sparkline = report.sparkline
        let gauge = report.loadGauge
        if !sparkline.isEmpty || gauge != nil {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 10) {
                    if !sparkline.isEmpty {
                        LineSparkline(values: sparkline)
                    }
                    if let gauge {
                        MeterBar(fraction: CGFloat(gauge.fraction), fill: gauge.isOverload ? Theme.error : Theme.textPrimary, track: Theme.panelBorder)
                            .frame(height: 5)
                        .frame(maxWidth: 120)
                        .accessibilityHidden(true)
                    }
                }
                let words = [report.trendText(in: language), gauge?.text(in: language)].compactMap { $0 }
                if !words.isEmpty {
                    Text(verbatim: words.joined(separator: " · "))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Decision 472: a line's riders over its last days as a small trend line,
/// a picture of words said beside it (VoiceOver reads those); nothing with
/// fewer than two days. Decision 481: alone on a row of the short list.
private struct LineSparkline: View {
    let values: [Int64]

    var body: some View {
        if !values.isEmpty {
            // A sendable closure, not main-actor code (CRASHSWEEP): the
            // trend stands in the list row's ViewThatFits, whose layouts
            // SwiftUI's asynchronous renderer may measure off the main
            // thread (CRASH101).
            Chart(Array(values.enumerated()), id: \.offset) { @Sendable day in
                LineSparklineDay(day: day.offset, riders: day.element)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: 0...Double(max(values.max() ?? 0, 1)))
            .frame(width: 64, height: 18)
            .accessibilityHidden(true)
        }
    }
}

/// One day of ``LineSparkline``'s trend.
private struct LineSparklineDay: ChartContent {
    let day: Int
    let riders: Int64

    /// Not literals: a literal here would be a string to translate.
    private static let dayAxis = "Day"
    private static let ridersAxis = "Riders"

    var body: some ChartContent {
        LineMark(x: .value(Self.dayAxis, day), y: .value(Self.ridersAxis, riders))
            .foregroundStyle(Theme.chartBlue)
            .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.monotone)
    }
}

/// One of the lines list's filters (decision 184) as a segment.
private struct LineFilterSegment: View {
    let filter: LineFilter
    let language: DisplayLanguage

    var body: some View {
        Text(verbatim: filter.displayName(in: language)).tag(filter)
    }
}

/// A label's icon alone, or its title and icon (the lines list's filter
/// and sort on a narrow row; a player's report, 2026-11-14).
private struct IconOrTitleAndIcon: LabelStyle {
    let iconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        if iconOnly {
            configuration.icon
        } else {
            HStack(spacing: 6) {
                configuration.icon
                configuration.title
            }
        }
    }
}

/// Decision 983: a line page's menus of the paints its models of train can
/// wear, one for each model on the line that has any, and under each a
/// button that puts the line's choice on every line running that model.
private struct TrainPaintRows: View {
    let session: GameSession
    let line: LineID
    /// Whether the company has another passenger line to put it on.
    let offersEveryLine: Bool

    /// Decision 338: the train pack's sets drawn as the map draws them
    /// while the pack is locked.
    private static var locked: Set<String> {
        let defaults = UserDefaults.standard
        let unlocked = TrainPack.isUnlocked
        return TrainPack.locked(unlocked: unlocked, pushPullE1000: defaults.bool(forKey: TrainPack.pushPullE1000Key))
    }

    var body: some View {
        let language = session.language, locked = Self.locked
        ForEach(session.trainPaintMenus(on: line, locked: locked)) { menu in
            VStack(alignment: .leading, spacing: 4) {
                // Decision 184, later: a menu the ticks leave alone.
                TickStable(StableKey(line, menu, language)) {
                    Menu {
                        ForEach(menu.rows) { row in
                            Button {
                                session.chooseTrainPaint(row.id, in: menu.id, on: line)
                            } label: {
                                Label {
                                    Text(verbatim: row.name)
                                } icon: {
                                    Image(systemName: row.isChosen ? "checkmark.circle.fill" : "circle.fill")
                                }
                                .tint(Palette.rgb(row.swatch))
                            }
                        }
                    } label: {
                        Label {
                            Text(verbatim: language.text("\(menu.title): \(menu.chosen.name)", "\(menu.title)：\(menu.chosen.name)"))
                        } icon: {
                            Circle()
                                .fill(Palette.rgb(menu.chosen.swatch))
                                .frame(width: 16, height: 16)
                        }
                    }
                    .accessibilityIdentifier("line.trainPaint.\(menu.id)")
                }
                Text(verbatim: language.text(
                    "Changes how this line's trains look on the 3D map. Kept on this device.",
                    "換這條路線列車在 3D 地圖上的外觀，選擇記在這台裝置。"
                ))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                if offersEveryLine {
                    Button {
                        session.putTrainPaintOnEveryLine(of: menu.id, from: line, locked: locked)
                    } label: {
                        Text(verbatim: language.text("Put It on Every Line With This Train", "同款列車的路線全部套用"))
                    }
                    .accessibilityIdentifier("line.trainPaint.\(menu.id).all")
                }
            }
            .buttonStyle(.borderless)
        }
    }
}

/// Decision 1834: the line whose trains' appearance is being chosen.
private struct TrainAppearanceChoosing: Identifiable {
    let id: LineID
}

/// Decision 1834: the appearances a line's trains can be given, this map's
/// region first. One the player has not unlocked wears a lock and says how
/// to: Unlock All Maps opens from it, a real line to buy is only said.
private struct TrainAppearanceSheet: View {
    let session: GameSession
    let line: LineID
    @Environment(\.dismiss) private var dismiss
    @Environment(IAPStoreModel.self) private var store: IAPStoreModel?
    @State private var unlocking: MapUnlockPresentation?

    var body: some View {
        let language = session.language
        NavigationStack {
            Group {
                if let menu = session.trainAppearanceMenu(for: line) {
                    TrainAppearanceList(
                        menu: menu, defaultKey: session.trainAppearancePortraitKey(for: line, asDefault: true),
                        stripe: Palette.lineColor(line, custom: session.world.line(id: line)?.color, among: session.world.lines),
                        language: language
                    ) { entry in
                        choose(entry)
                    }
                    .equatable()
                }
            }
            .navigationTitle(Text(verbatim: TrainAppearanceOverrideRegistry.pickerSectionTitle.text(in: language)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: language.text("Done", "完成"))
                    }
                    .accessibilityIdentifier("trainAppearance.done")
                }
            }
        }
        .sheet(item: $unlocking) { _ in
            if let store {
                MapUnlockSheet(store: store, language: language)
            }
        }
    }

    /// `nil` for the line's own trains.
    private func choose(_ entry: TrainAppearanceMenuEntry?) {
        guard let entry else {
            session.restoreDefaultTrainAppearance(on: line)
            return
        }
        // Judged again as it is chosen: an unlock may have come or gone.
        let verdict = session.chooseTrainAppearance(entry.id, on: line)
        if verdict?.upsellProductKind != nil, store != nil {
            unlocking = MapUnlockPresentation(region: entry.option.region)
        }
    }
}

/// The rows of ``TrainAppearanceSheet``: drawn again only when the menu
/// changes, not at every tick.
private struct TrainAppearanceList: View, Equatable {
    let menu: TrainAppearanceMenuSnapshot
    /// The picture of the line's own trains, `nil` with none on it.
    let defaultKey: String?
    let stripe: Color
    let language: DisplayLanguage
    let choose: (TrainAppearanceMenuEntry?) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    nonisolated static func == (lhs: TrainAppearanceList, rhs: TrainAppearanceList) -> Bool {
        lhs.menu == rhs.menu && lhs.defaultKey == rhs.defaultKey && lhs.stripe == rhs.stripe && lhs.language == rhs.language
    }

    var body: some View {
        let groups = menu.regionGroups
        List {
            Section {
                row(
                    key: defaultKey, name: TrainAppearanceOverrideRegistry.defaultAppearanceTitle.text(in: language), detail: nil,
                    note: nil, isChosen: menu.activeResolution.usesSystemDefault, isLocked: false, id: "default"
                ) {
                    choose(nil)
                }
            } footer: {
                Text(verbatim: groups.isEmpty
                    ? language.text("No other appearance suits this line's trains.", "沒有其他外觀適合這條路線的車種。")
                    : language.text(
                        "Only appearances that suit this line's trains are listed. Your choice is kept on this device.",
                        "只列出適合這條路線車種的外觀，選擇記在這台裝置。"
                    ))
            }
            ForEach(groups) { group in
                Section {
                    ForEach(group.entries) { entry in
                        row(
                            key: entry.option.trainSetKey, name: entry.option.displayName(in: language),
                            detail: entry.option.formationSummary(in: language), note: entry.isSelectable ? nil : entry.statusText(in: language),
                            isChosen: entry.isSelected, isLocked: !entry.isSelectable, id: entry.id
                        ) {
                            choose(entry)
                        }
                        // A real line to buy first: nothing to open here.
                        .disabled(!entry.isSelectable && entry.upsellProductKind == nil)
                    }
                } header: {
                    Text(verbatim: MapUnlockCopy.regionName(group.region, in: language))
                }
            }
        }
        .accessibilityIdentifier("trainAppearance.list")
    }

    private func row(
        key: String?, name: String, detail: String?, note: String?, isChosen: Bool, isLocked: Bool, id: String, action: @escaping () -> Void
    ) -> some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        return Button(action: action) {
            HStack(spacing: 12) {
                layout {
                    TrainPortraitView(key: key, cars: 2, stripe: stripe, dimmed: isLocked)
                        .frame(width: 96, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: name)
                            .foregroundStyle(isLocked ? Theme.textSecondary : Theme.textPrimary)
                        if let detail {
                            Text(verbatim: detail)
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        if let note {
                            Text(verbatim: note)
                                .font(.caption)
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if isLocked {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityLabel(Text(verbatim: language.text("Locked", "未解鎖")))
                } else if isChosen {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.primary)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("trainAppearance.\(id)")
    }
}

/// Decision 1606: which lane is open for a line's service tracks in
/// ``LinesPanel`` (`nil` means shared fallback).
private struct RouteLaneSelection: Equatable {
    let line: LineID
    let lane: RunLane?
}

/// The leg whose route list is open (``RouteChoiceList``).
struct RouteChoosing: Identifiable, Hashable {
    let line: LineID
    let pattern: Int?
    let lane: RunLane?
    let from: Int
    let to: Int
    /// "Taipei → Banqiao".
    let leg: String

    var id: Self { self }
}

/// Player's report on 154: a leg's route choices in a list of their own,
/// not a menu. A menu drawn again while it was open went back to its top
/// and showed its rows twice (the game redraws the page at every tick),
/// and cut a long walk of tracks short; a list keeps its place and shows
/// each walk whole. Each choice has a map button that shows it on the map
/// before it is picked (decision 201's Show on Map First). An equatable
/// view of the texts, which only a command changes.
struct RouteChoiceList: View, Equatable {
    let leg: String
    /// ``GameSession/routeChoiceTexts(_:line:)`` of the leg's choices.
    let choices: [String]
    /// The chosen route among `choices`, `nil` for the automatic one.
    let chosen: Int?
    /// Whether the leg names a route (one perhaps no longer among the
    /// choices).
    let hasChosen: Bool
    let pattern: Int?
    let lane: RunLane?
    let from: Int
    let to: Int
    let language: DisplayLanguage
    /// Picks the choice at the index, `nil` for the automatic route.
    let choose: (Int?) -> Void
    /// Shows the choice at the index on the map, `nil` the automatic route.
    let preview: (Int?) -> Void
    let close: () -> Void

    nonisolated static func == (lhs: RouteChoiceList, rhs: RouteChoiceList) -> Bool {
        lhs.leg == rhs.leg && lhs.choices == rhs.choices && lhs.chosen == rhs.chosen && lhs.hasChosen == rhs.hasChosen
            && lhs.pattern == rhs.pattern && lhs.lane == rhs.lane && lhs.from == rhs.from && lhs.to == rhs.to && lhs.language == rhs.language
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(nil, isChosen: !hasChosen)
                    ForEach(choices.indices, id: \.self) { choice in
                        row(choice, isChosen: chosen == choice)
                    }
                } header: {
                    if let laneText = RoutePreview.laneText(lane, in: language) {
                        Text(verbatim: laneText)
                    }
                } footer: {
                    Text(verbatim: language.text(
                        "The map button shows a route on the map before you choose it.",
                        "按地圖按鈕可以先在地圖上看這條路，再決定。"
                    ))
                }
            }
            .navigationTitle(Text(verbatim: leg))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: close)
                }
            }
        }
    }

    private func row(_ choice: Int?, isChosen: Bool) -> some View {
        let base = "\(pattern ?? -1).\(from).\(to)"
        let id = lane.map { "\(base).\($0.rawValue)" } ?? base
        let choiceLabel = choice.map { choices[$0] } ?? language.text("Automatic route", "自動選路")
        return HStack(spacing: 8) {
            Button {
                choose(choice)
            } label: {
                HStack(spacing: 8) {
                    Text(verbatim: choiceLabel)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if isChosen {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            .accessibilityIdentifier(choice.map { "line.route.choice.\(id).\($0)" } ?? "line.route.automatic.\(id)")
            Button {
                preview(choice)
            } label: {
                Image(systemName: "map")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(verbatim: "\(language.text("Show on map first", "先在地圖上看")) · \(choiceLabel)"))
            .accessibilityIdentifier("line.route.choice.preview.\(id).\(choice ?? -1)")
        }
    }
}

// MARK: - Decision 1344: capacity and gradient profile sheets

/// Decision 1344: how often a line's trains can come now, with one more
/// and at most, what limits them and what one more train buys (decision
/// 1315). Worked out off the main actor from a copy of the world; nothing
/// on the line changes.
private struct LineCapacitySheet: View {
    let session: GameSession
    let line: LineID
    @Environment(\.dismiss) private var dismiss

    /// The estimate once worked out; `nil` inside when there is none.
    private struct Loaded {
        let card: LineCapacityCard?
        let insight: LineCapacityInsight?
    }

    @State private var loaded: Loaded?

    var body: some View {
        let language = session.language
        NavigationStack {
            List {
                if let loaded {
                    if let card = loaded.card {
                        Section {
                            ForEach(card.rows) { row in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: row.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(verbatim: row.value)
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(Theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("line.capacity.\(row.id)")
                            }
                        } header: {
                            Text(verbatim: session.world.line(id: line)?.name ?? "")
                        }
                        Section {
                            Label {
                                Text(verbatim: card.gain)
                                    .fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: card.gainHelps ? "arrow.up.forward.circle.fill" : "info.circle")
                                    .foregroundStyle(card.gainHelps ? Theme.success : Theme.textSecondary)
                            }
                            .font(.subheadline)
                            .accessibilityIdentifier("line.capacity.gain")
                            Label {
                                Text(verbatim: card.limit)
                                    .fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .font(.subheadline)
                            .accessibilityIdentifier("line.capacity.limit")
                            if let insight = loaded.insight {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: insight.hourlyLimitText(in: language))
                                        .font(.subheadline.bold())
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(verbatim: insight.capacityExplanationText(in: language))
                                        .font(.footnote)
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                .monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("line.capacity.insight")
                            }
                        } footer: {
                            Text(verbatim: card.note)
                        }
                    } else {
                        Text(verbatim: LineCapacityCard.unavailableText(in: language))
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("line.capacity.unavailable")
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(Text(verbatim: LineCapacityCard.title(in: language)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: language.text("Done", "完成"))
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        // Again when the line changes: a train bought, a stop moved.
        .task(id: session.world.line(id: line)) { await load() }
    }

    private func load() async {
        let world = session.world
        let id = line
        let task = Task.detached(priority: .userInitiated) { [world, id] in
            let advice = world.lineCapacityAdvice(id)
            let insight = advice.flatMap { plan in
                world.lineCapacityInsight(id, tphLimit: LineCapacityInsight.departuresPerHourAtMinimumHeadway, using: plan)
            }
            return (advice, insight)
        }
        let (advice, insight) = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard !Task.isCancelled else { return }
        let names = world.line(id: id)?.stops.map { world.station(id: $0)?.name ?? "#\($0.rawValue)" } ?? []
        let card = advice.map { LineCapacityCard(advice: $0, stopNames: names, in: session.language) }
        loaded = Loaded(card: card, insight: insight)
    }
}

/// Decision 1344: a line's heights along its route as a chart, with the
/// track, the ground, bridges and tunnels and its stops, and the height,
/// grade and nearest stop wherever a finger or the slider is (decision
/// 1317). Worked out off the main actor from a copy of the world.
private struct LineProfileSheet: View {
    let session: GameSession
    let line: LineID
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The chart once worked out; `nil` inside when the line cannot be measured.
    private struct Loaded {
        let chart: LineProfileChart?
    }

    @State private var loaded: Loaded?
    /// The distance read, in world units; the first stop until moved.
    @State private var queried: Int64 = 0

    /// About two samples a point on the widest sheet.
    private static let sampleBudget = LineProfileChart.sampleBudget(forWidth: 600)

    var body: some View {
        let language = session.language
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let loaded {
                        if let chart = loaded.chart {
                            content(chart, language: language)
                        } else {
                            Text(verbatim: LineProfileChart.unavailableText(in: language))
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("line.profile.unavailable")
                        }
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding()
            }
            .navigationTitle(Text(verbatim: LineProfileChart.title(in: language)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: language.text("Done", "完成"))
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task(id: session.world.line(id: line)) { await load() }
    }

    @ViewBuilder
    private func content(_ chart: LineProfileChart, language: DisplayLanguage) -> some View {
        let readout = chart.readout(at: queried, name: { session.world.station(id: $0)?.name ?? "#\($0.rawValue)" }, in: language)
        let serviceLine = session.world.line(id: line)
        let lineColor = serviceLine.map { Palette.lineColor($0.id, custom: $0.color, among: session.world.lines) } ?? Theme.chartBlue
        Text(verbatim: chart.summary(in: language))
            .font(.footnote.monospacedDigit())
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        LineProfileCanvas(chart: chart, readout: readout, lineColor: lineColor) { fraction in
            queried = chart.distance(atFraction: fraction)
        }
        .frame(height: dynamicTypeSize.isAccessibilitySize ? 220 : 180)
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: chart.summary(in: language)))
        .accessibilityValue(Text(verbatim: [readout.distanceText, readout.stationText, readout.heightText, readout.gradeText]
            .joined(separator: ", ")))
        .accessibilityAdjustableAction { direction in
            // From stop to stop.
            let distances = chart.stops.map(\.distance)
            switch direction {
            case .increment: queried = distances.first { $0 > queried } ?? chart.profile.length
            case .decrement: queried = distances.last { $0 < queried } ?? 0
            @unknown default: break
            }
        }
        .accessibilityIdentifier("line.profile.chart")
        Slider(
            value: Binding(
                get: { Double(queried) / Double(max(1, chart.profile.length)) },
                set: { queried = chart.distance(atFraction: $0) }
            ),
            in: 0...1
        ) {
            Text(verbatim: language.text("Distance along the line", "沿線里程"))
        }
        .accessibilityIdentifier("line.profile.slider")
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: readout.distanceText)
                .font(.headline.monospacedDigit())
            Text(verbatim: readout.stationText)
                .font(.subheadline)
            Text(verbatim: readout.heightText)
                .font(.subheadline.monospacedDigit())
            Text(verbatim: readout.gradeText + " · " + readout.structureText)
                .font(.subheadline.monospacedDigit())
        }
        .foregroundStyle(Theme.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("line.profile.readout")
        legend(lineColor: lineColor, language: language)
        Text(verbatim: LineProfileChart.hint(in: language))
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Four fixed keys: in a row where they fit, else two rows (no
    /// `ForEach` in the `ViewThatFits`, CRASH101).
    private func legend(lineColor: Color, language: DisplayLanguage) -> some View {
        let track = legendKey(language.text("Track", "軌面"), color: lineColor)
        let ground = legendKey(language.text("Ground", "地面"), color: Theme.chartGreen.opacity(0.5))
        let bridge = legendKey(language.text("Bridge or viaduct", "橋梁或高架"), color: Theme.chartBlue.opacity(0.3))
        let tunnel = legendKey(language.text("Tunnel", "隧道"), color: Theme.chartViolet.opacity(0.3))
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { track; ground; bridge; tunnel }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) { track; ground }
                HStack(spacing: 12) { bridge; tunnel }
            }
            VStack(alignment: .leading, spacing: 4) { track; ground; bridge; tunnel }
        }
        .font(.caption)
        .foregroundStyle(Theme.textSecondary)
    }

    private func legendKey(_ title: String, color: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 14, height: 8)
                .accessibilityHidden(true)
            // Decision 1403: measured a line long for the rows above, and
            // wrapped in the last, one key a line, rather than run past a
            // 320-point window at the largest sizes.
            Text(verbatim: title)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func load() async {
        let world = session.world
        let id = line
        let budget = Self.sampleBudget
        let task = Task.detached(priority: .userInitiated) {
            LineElevationProfile(line: id, in: world, sampleBudget: budget).map { LineProfileChart(profile: $0) }
        }
        let chart = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard !Task.isCancelled else { return }
        if let chart { queried = min(queried, chart.profile.length) }
        loaded = Loaded(chart: chart)
    }
}

/// Decision 1344: the profile drawn: bridges and tunnels as bands, the
/// ground filled under its known runs, the track in the line's colour, a
/// tick at each stop and the point read. A drag anywhere reads that point.
private struct LineProfileCanvas: View {
    let chart: LineProfileChart
    let readout: LineProfileChart.Readout
    let lineColor: Color
    let onScrub: (Double) -> Void
    @State private var plotWidth: CGFloat = 1

    var body: some View {
        let (chart, readout, lineColor) = (self.chart, self.readout, self.lineColor)
        let ground = Theme.chartGreen, bridge = Theme.chartBlue, tunnel = Theme.chartViolet
        let tick = Theme.textSecondary, marker = Theme.accent, ink = Theme.textPrimary
        let width = max(1, plotWidth)
        // CRASHSWEEP-3: read width from `onGeometryChange`, whose measuring
        // closure is sendable, not from a `GeometryReader` (CRASH101).
        Canvas { @Sendable context, size in
                let inset: CGFloat = 10
                let height = max(1, size.height - inset * 2)
                func point(_ p: LineProfileChart.Point) -> CGPoint {
                    CGPoint(x: p.x * size.width, y: inset + (1 - p.y) * height)
                }
                for band in chart.bands {
                    let rect = CGRect(x: band.start * size.width, y: 0,
                                      width: max(1, (band.end - band.start) * size.width), height: size.height)
                    context.fill(Path(rect), with: .color((band.structure == .tunnel ? tunnel : bridge).opacity(0.18)))
                }
                for run in chart.ground where run.count > 1 {
                    var path = Path()
                    path.move(to: CGPoint(x: run[0].x * size.width, y: size.height))
                    for p in run { path.addLine(to: point(p)) }
                    path.addLine(to: CGPoint(x: run[run.count - 1].x * size.width, y: size.height))
                    path.closeSubpath()
                    context.fill(path, with: .color(ground.opacity(0.28)))
                }
                for stop in chart.stops {
                    var path = Path()
                    let x = stop.x * size.width
                    path.move(to: CGPoint(x: x, y: size.height - 8))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(path, with: .color(tick), lineWidth: 2)
                }
                if chart.track.count > 1 {
                    var path = Path()
                    path.move(to: point(chart.track[0]))
                    for p in chart.track.dropFirst() { path.addLine(to: point(p)) }
                    context.stroke(path, with: .color(lineColor), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                let at = point(LineProfileChart.Point(x: readout.x, y: readout.y))
                var rule = Path()
                rule.move(to: CGPoint(x: at.x, y: 0))
                rule.addLine(to: CGPoint(x: at.x, y: size.height))
                context.stroke(rule, with: .color(ink.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                let dot = CGRect(x: at.x - 5, y: at.y - 5, width: 10, height: 10)
                context.fill(Path(ellipseIn: dot), with: .color(marker))
                context.stroke(Path(ellipseIn: dot), with: .color(ink), lineWidth: 1.5)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                onScrub(value.location.x / width)
            })
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { plotWidth = $0 }
    }
}

// MARK: - Multi-line blueprint planner (decision 1627)

private struct BlueprintMultilinePanel: View {
    private typealias Advisor = BlueprintMultilineDraftAdvisor
    let session: GameSession
    @State private var advisor: Advisor
    private var language: DisplayLanguage { session.language }

    init(session: GameSession, initial: BlueprintMultilineDraftAdvisor) {
        self.session = session
        _advisor = State(initialValue: initial)
    }

    var body: some View {
        let balance = session.world.economy.balance
        let result = advisor.trial ?? advisor.quote(balance: balance)
        let stretches = advisor.stretches
        // Decision 1687: keep every Section as a direct child of Form so
        // SwiftUI does not collapse wrapped sections into a single overlapping
        // row cell; isolate only each individual menu Picker in TickStable.
        Form {
            planSection
            summary(result, balance: balance)
            if !result.cost.lineIDs.isEmpty {
                breakdown(result.cost)
                forecast(result.estimate)
            }
            if !stretches.isEmpty {
                constructionSection(stretches)
            }
        }
        .hardTopScrollEdge()
    }

    private var planSection: some View {
        let scenarioID = advisor.scenario.id
        let selection = advisor.selection
        let language = self.language
        return Section {
            TickStable(StableKey(scenarioID, language)) {
                Picker(selection: Binding(get: { scenarioID }, set: { advisor.selectScenario($0) })) {
                    ForEach(BlueprintMultilineDraftSpec.scenarios, id: \.id) { scenario in
                        Text(verbatim: Advisor.scenarioTitle(scenario.id, in: language)).tag(scenario.id)
                    }
                } label: {
                    Text(verbatim: language.text("Blueprint", "藍圖方案"))
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("blueprint.scenario")
            }
            TickStable(StableKey(selection, language)) {
                Picker(selection: Binding(get: { selection }, set: { advisor.selectPhase($0) })) {
                    ForEach(BlueprintMultilineDraftSelection.allCases, id: \.self) { phase in
                        Text(verbatim: Advisor.phaseTitle(phase, in: language)).tag(phase)
                    }
                } label: {
                    Text(verbatim: language.text("Construction phase", "施工分期"))
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("blueprint.phase")
            }
        } footer: {
            if selection == .phase2AfterPhase1 {
                Text(verbatim: language.text("Phase 2 excludes stations and track already built in Phase 1.", "第二期不重複計入第一期已建的車站與軌道。"))
            }
        }
    }

    private func summary(_ result: BlueprintMultilineDraftVerdict, balance: Money) -> some View {
        Section {
            if !result.cost.lineIDs.isEmpty {
                amount(language.text("Total cost", "總造價"), result.cost.totalCredits)
                    .font(.headline)
                    .accessibilityIdentifier("blueprint.total")
                LabeledContent(language.text("Lines", "路線"), value: result.cost.lineIDs.joined(separator: " · "))
            }
            LabeledContent(language.text("Company balance", "公司餘額"), value: balance.moneyText)
                .monospacedDigit()
                .accessibilityIdentifier("blueprint.balance")
            Toggle(isOn: $advisor.usesScenarioFunds) {
                Text(verbatim: language.text("Use sample funds instead", "改用情境資金"))
            }
            .accessibilityIdentifier("blueprint.sampleFunds")
            if advisor.usesScenarioFunds {
                let funds = advisor.scenario.ledger
                amount(language.text("Sample cash", "情境現金"), funds.cashCredits)
                amount(language.text("Unused credit", "剩餘信用額度"), funds.creditLimitCredits - funds.creditDrawnCredits)
                amount(language.text("Operating reserve", "營運準備金"), funds.reserveBufferCredits)
            }
            Button {
                advisor.simulate(balance: session.world.economy.balance)
            } label: {
                Text(verbatim: language.text("Simulate building all selected lines", "試算原子開工"))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("blueprint.simulate")
            trialResult(result)
        } header: {
            Text(verbatim: language.text("Construction estimate", "開工試算"))
        } footer: {
            Text(verbatim: language.text("All selected lines must qualify together. No lines are built or money spent.", "所選路線須全部通過才能一起開工。試算不會建線或扣款。"))
        }
    }

    @ViewBuilder
    private func trialResult(_ result: BlueprintMultilineDraftVerdict) -> some View {
        if let trial = advisor.trial {
            if trial.receipt == nil {
                amount(language.text("Cash before construction", "試算前現金"), trial.ledgerAfter.cashCredits)
            }
            Text(verbatim: result.isApproved
                 ? language.text("All selected lines approved", "所選路線全數通過")
                 : language.text("Blocked. No funds used.", "無法開工，資金未動用。"))
                .foregroundStyle(result.isApproved ? Theme.success : Theme.warning)
                .accessibilityIdentifier("blueprint.verdict")
        }
        ForEach(result.blockers, id: \.self) { issue in
            Text(verbatim: Advisor.reason(issue, in: language))
                .foregroundStyle(Theme.warning)
                .accessibilityIdentifier("blueprint.blocker.\(issue.code)")
        }
        if advisor.hasHiddenConstructionIssue(result) {
            Text(verbatim: language.text("Select All phases to fix the other sections.", "切換至「全部」即可調整其他分期的路段。"))
                .foregroundStyle(Theme.textSecondary)
        }
        if let receipt = advisor.trial?.receipt {
            amount(language.text("Cash before construction", "試算前現金"), receipt.before.cashCredits)
            if receipt.creditDrawnCredits > 0 {
                amount(language.text("New borrowing", "新增借款"), receipt.creditDrawnCredits)
            }
            amount(language.text("Cash after construction", "試算開工後現金"), receipt.after.cashCredits)
                .accessibilityIdentifier("blueprint.after")
            Button {
                advisor.previewUndo()
            } label: {
                Text(verbatim: language.text("Preview undo", "預覽撤銷"))
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("blueprint.undo")
            switch advisor.undoOutcome {
            case .restored(let ledger):
                amount(language.text("Undo fee", "撤銷手續費"), BlueprintMultilineDraftSpec.undoFeeCredits)
                    .accessibilityIdentifier("blueprint.undoFee")
                amount(language.text("Cash restored", "撤銷後現金"), ledger.cashCredits)
                    .accessibilityIdentifier("blueprint.restored")
                if receipt.creditDrawnCredits > 0 {
                    amount(language.text("Borrowing after undo", "撤銷後已借款"), ledger.creditDrawnCredits)
                }
            case .stale:
                Text(verbatim: language.text("Run the simulation again before undoing.", "請重新試算開工再預覽撤銷。"))
                    .foregroundStyle(Theme.warning)
            case nil:
                EmptyView()
            }
        }
    }

    private func amount(_ label: String, _ credits: Int) -> some View {
        LabeledContent(label, value: Money(Int64(credits)).moneyText)
            .monospacedDigit()
    }

    private func breakdown(_ cost: BlueprintMultilineDraftCost) -> some View {
        Section {
            amount(language.text("Track", "軌道"), cost.trackCredits)
            amount(language.text("Land", "用地"), cost.landCredits)
            amount(language.text("Demolition", "拆屋"), cost.buildingCredits)
            amount(language.text("Stations (\(cost.stationCount))", "車站（\(cost.stationCount) 座）"), cost.stationCredits)
            amount(language.text("Crossovers (\(cost.crossoverCount))", "渡線（\(cost.crossoverCount) 組）"), cost.crossoverCredits)
        } header: {
            Text(verbatim: language.text("Cost breakdown", "造價明細"))
                .accessibilityIdentifier("blueprint.cost")
        }
    }

    private func forecast(_ estimate: BlueprintMultilineDraftEstimate) -> some View {
        Section {
            LabeledContent(language.text("Daily riders", "預估日運量"), value: estimate.ridersPerDay.groupedText)
                .monospacedDigit()
                .accessibilityIdentifier("blueprint.riders")
            amount(language.text("Daily revenue", "每日營收"), estimate.revenueCreditsPerDay)
            amount(language.text("Daily upkeep", "每日維護費"), estimate.upkeepCreditsPerDay)
            let days = estimate.paybackDays.map { count in
                language.text("\(count.groupedText) days", "\(count.groupedText) 天")
            } ?? language.text("No payback", "無法回本")
            LabeledContent(language.text("Payback period", "回本天數"), value: days)
                .monospacedDigit()
                .foregroundStyle(estimate.warnings.isEmpty ? Theme.textPrimary : Theme.warning)
                .accessibilityIdentifier("blueprint.payback")
        } header: {
            Text(verbatim: language.text("Ridership and payback", "運量與回本試算"))
        } footer: {
            if estimate.paybackDays == nil {
                Text(verbatim: language.text("Fares do not cover upkeep.", "票收不足以支應維護費。"))
            } else if !estimate.warnings.isEmpty {
                Text(verbatim: language.text("Payback takes more than 20 years.", "預估超過 20 年才能回本。"))
            }
        }
    }

    private func constructionSection(_ stretches: [Advisor.Stretch]) -> some View {
        Section {
            ForEach(stretches) { stretch in
                let stretchID = stretch.id
                DisclosureGroup {
                    constructionPickers(stretch.construction, id: stretchID) { updated in
                        advisor.revise(stretchID, to: updated)
                    }
                    amount(language.text("Track", "軌道"), stretch.trackCredits)
                    amount(language.text("Land", "用地"), stretch.landCredits)
                } label: {
                    stretchLabel(stretch)
                }
            }
        } header: {
            Text(verbatim: language.text("Adjust track sections", "調整各段工法"))
        }
    }

    private func stretchLabel(_ stretch: Advisor.Stretch) -> some View {
        let phase = Advisor.phaseTitle(stretch.phase == .phase1 ? .phase1Only : .phase2AfterPhase1, in: language)
        let section = language.text("\(stretch.lineID), section \(stretch.number)", "\(stretch.lineID) 第 \(stretch.number) 段")
        let meters = language.text("\(stretch.segment.meters.groupedText) m", "\(stretch.segment.meters.groupedText) 公尺")
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: [phase, section, stretch.from + "–" + stretch.to, meters].joined(separator: " · "))
                .monospacedDigit()
            Text(verbatim: [
                Advisor.tierTitle(stretch.segment.tier, in: language),
                Advisor.waterTitle(stretch.segment.water, in: language),
                Advisor.trackTitle(stretch.segment.tracks, in: language),
            ].joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
        .accessibilityIdentifier("blueprint.section.\(stretch.id)")
    }

    @ViewBuilder
    private func constructionPickers(_ construction: Advisor.Construction, id: String, revise: @escaping (Advisor.Construction) -> Void) -> some View {
        let language = self.language
        TickStable(StableKey(id, construction.tier, language)) {
            Picker(language.text("Elevation", "高程"), selection: Binding(
                get: { construction.tier },
                set: { tier in
                    var updated = construction
                    updated.tier = tier
                    revise(updated)
                }
            )) {
                ForEach(BlueprintMultilineDraftElevationTier.allCases, id: \.self) { tier in
                    Text(verbatim: Advisor.tierTitle(tier, in: language)).tag(tier)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("blueprint.tier.\(id)")
        }
        TickStable(StableKey(id, construction.water, language)) {
            Picker(language.text("Water crossing", "水域跨越"), selection: Binding(
                get: { construction.water },
                set: { water in
                    var updated = construction
                    updated.water = water
                    revise(updated)
                }
            )) {
                ForEach(BlueprintMultilineDraftWaterCrossing.allCases, id: \.self) { water in
                    Text(verbatim: Advisor.waterTitle(water, in: language)).tag(water)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("blueprint.water.\(id)")
        }
        TickStable(StableKey(id, construction.tracks, language)) {
            Picker(language.text("Track count", "股道"), selection: Binding(
                get: { construction.tracks },
                set: { tracks in
                    var updated = construction
                    updated.tracks = tracks
                    revise(updated)
                }
            )) {
                ForEach(BlueprintMultilineDraftTrackCount.allCases, id: \.self) { tracks in
                    Text(verbatim: Advisor.trackTitle(tracks, in: language)).tag(tracks)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("blueprint.tracks.\(id)")
        }
    }
}
