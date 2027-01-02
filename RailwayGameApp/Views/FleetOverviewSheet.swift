import GameCore
import GamePresentation
import SwiftUI

/// Fleet overview and roster sheet displaying all trains in the network.
/// Each train's load uses the reference's train-panel load bar
/// (``TrainLoadBar``); the roster itself is the app's own (the `Ci/`
/// reference has no fleet list).
struct FleetOverviewSheet: View {
    @Bindable var session: GameSession
    @Environment(\.dismiss) private var dismiss
    /// Decision 1840: over the 3D map a row follows its train there.
    @Environment(\.onMap3D) private var onMap3D
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(GameScreenState.self) private var screen
    /// Decision 1942: the train off the track whose row was tapped over the
    /// 3D map, and the lines it can be given as they were then, so the
    /// choice does not change under the finger.
    @State private var assigning: Assignment?
    /// The train a sale is being confirmed for (decision 180).
    @State private var sellingTrain: Train?
    /// Decision 179: how the roster is ordered.
    @State private var sort: FleetSort = .name
    /// Decision 184: a train's name, or its line's, to find it by.
    @State private var search = ListSearch()
    /// Decision 1952: only the late, the over full or those off the track.
    @State private var status: FleetStatusFilter = .all
    /// The order the roster was sorted in when it opened, the sort key
    /// changed or the player asked (decision 184, later): kept while the
    /// game runs, so a list by load or lateness does not move under the
    /// finger.
    @State private var order: [TrainID]?
    /// Decision 223: the train roster, over the whole screen.
    @State private var showsRoster = false
    /// Decision 915: the train types, only to look at.
    @State private var showsCatalog = false

    /// A train to give a line, and the lines that can take it.
    private struct Assignment {
        let train: Train
        let lines: [(id: LineID, name: String)]
    }

    /// Sorts the roster by ``sort`` as the trains are now, and keeps that
    /// order.
    private func sortNow() {
        order = session.world.fleet(sortedBy: sort, in: session.language).map(\.id)
    }

    var body: some View {
        // Decision 2070: the filters' counts and the list under the chosen
        // one, from one look at each train a frame.
        let fleetStatus = session.world.fleetStatusIndex()
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    Section {
                        SummaryCard(host: self)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                    Section {
                        if session.world.trains.isEmpty {
                            // Decision 122, later: the empty state's picture over its words.
                            VStack(spacing: 8) {
                                Image("EmptyTrains")
                                    .resizable()
                                    .frame(width: 96, height: 96)
                                    .accessibilityHidden(true)
                                Text(verbatim: session.language.text("No trains in fleet yet. Purchase a train to begin operations.", "車隊中尚無列車。購買列車後即可開始營運。"))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                        } else {
                            if session.world.trains.count >= ListSearchField.minimumRows {
                                ListSearchField(
                                    search: $search,
                                    prompt: session.language.text("Search trains or lines", "搜尋列車或路線"),
                                    identifier: "fleet.search",
                                    language: session.language
                                )
                            }
                            let sorted = order.map { session.world.fleet(keeping: $0) } ?? session.world.fleet(sortedBy: sort, in: session.language)
                            let asked = session.world.trains.count >= ListSearchField.minimumRows ? search : ListSearch()
                            let found = session.world.trains(sorted, matching: asked)
                            let shown = fleetStatus.fleet(found, matching: status)
                            if shown.isEmpty {
                                // A search that finds nothing by itself says so,
                                // whatever the filter.
                                ListSearchEmpty(text: (asked.isActive ? FleetStatusFilter.all : status).emptyText(in: session.language))
                                if status != .all {
                                    showAllButton
                                }
                            }
                            ForEach(shown) { train in
                                TrainRow(host: self, train: train)
                            }
                        }
                    } header: {
                        rosterHeader(counts: fleetStatus.counts)
                            .id(Self.rosterAnchor)
                    }

                    // Decision 1644: keep the traction advisor below the train roster
                    // so Train 1 stays visible immediately in landscape iPhone sheets.
                    if !session.world.trains.isEmpty {
                        Section {
                            FleetTractionCard(session: session)
                                .listRowBackground(Theme.panel)
                        }
                    }
                }
                .onAppear { sortNow() }
                .onChange(of: sort) { sortNow() }
                // Decision 1952: a phone on its side shows the summary and
                // little of the roster, so a filter brings its trains up.
                .onChange(of: status) {
                    guard verticalSizeClass == .compact else { return }
                    withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) { proxy.scrollTo(Self.rosterAnchor, anchor: Self.rosterPlace) }
                }
            }
            .navigationTitle(Text(verbatim: session.language.text("Fleet Overview", "車隊總覽")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Decision 179: in the bar, not a row of the list, so the
                // rows (and the UI tests that tap them) stay where they were.
                ToolbarItem(placement: .cancellationAction) {
                    // Decision 184, later: a menu the ticks leave alone.
                    let language = session.language
                    TickStable(StableKey(sort, language)) {
                        Menu {
                            Picker(selection: $sort) {
                                ForEach(FleetSort.allCases, id: \.self) { order in
                                    Text(verbatim: order.displayName(in: language)).tag(order)
                                }
                            } label: {
                                Text(verbatim: language.text("Sort by", "排序"))
                            }
                            Button {
                                sortNow()
                            } label: {
                                Label {
                                    Text(verbatim: language.text("Sort Again Now", "立即重新排序"))
                                } icon: {
                                    Image(systemName: "arrow.clockwise")
                                }
                            }
                            .accessibilityIdentifier("fleet.sortAgain")
                        } label: {
                            Label {
                                Text(verbatim: language.text("Sort", "排序"))
                            } icon: {
                                Image(systemName: "arrow.up.arrow.down")
                            }
                        }
                        .accessibilityIdentifier("fleet.sort")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: session.language.text("Done", "完成"))
                    }
                    .accessibilityIdentifier("fleet.done")
                }
            }
            // Decision 1942: a train given a line or sold here says how that
            // went here, not only on the map under the sheet.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                StatusBanner(session: session, announces: false)
            }
        }
        .gameSheetDetents()
        .presentationDragIndicator(.visible)
        // Decision 1942: a row tapped over the 3D map whose train has no
        // line yet: the same choice as its Assign button.
        .confirmationDialog(
            Text(verbatim: assigning?.train.name ?? ""),
            isPresented: Binding(get: { assigning != nil }, set: { if !$0 { assigning = nil } }),
            titleVisibility: .visible,
            presenting: assigning
        ) { assignment in
            ForEach(assignment.lines, id: \.id) { line in
                Button {
                    session.assignUnplacedTrain(assignment.train.id, to: line.id)
                } label: {
                    Text(verbatim: line.name)
                }
            }
        } message: { _ in
            Text(verbatim: session.language.text("Assign to line…", "配屬到路線…"))
        }
        .confirmationDialog(
            Text(verbatim: sellingTrain.map {
                session.language.text("Sell \($0.name)?", "出售 \($0.name)？")
            } ?? ""),
            isPresented: Binding(get: { sellingTrain != nil }, set: { if !$0 { sellingTrain = nil } }),
            titleVisibility: .visible,
            presenting: sellingTrain
        ) { train in
            Button(role: .destructive) {
                session.sellTrain(train.id)
            } label: {
                Text(verbatim: session.language.text(
                    "Sell for \(session.world.trainSaleQuote(train.id).moneyText)",
                    "以 \(session.world.trainSaleQuote(train.id).moneyText) 出售"
                ))
            }
        } message: { train in
            Text(verbatim: train.position == nil
                ? session.language.text(
                    "Brings \(session.world.trainSaleQuote(train.id).moneyText).",
                    "可取回 \(session.world.trainSaleQuote(train.id).moneyText)。"
                )
                : session.language.text(
                    "Takes it off the track and brings \(session.world.trainSaleQuote(train.id).moneyText).",
                    "會先把它移出軌道，可取回 \(session.world.trainSaleQuote(train.id).moneyText)。"
                ))
        }
        .fullScreenCover(isPresented: $showsRoster) {
            TrainRosterView(session: session)
                .coversTheMap(session)
        }
        .fullScreenCover(isPresented: $showsCatalog) {
            RollingStockCatalogView(browsing: session)
                .coversTheMap(session)
        }
    }

    // Decision 2271: a section or a group of modifiers is a type of its own,
    // so this view's type stays shallow: the runtime works a type out by
    // recursion on the main thread's 1 MB of stack.

    private struct SummaryCard: View {
        let host: FleetOverviewSheet
        var body: some View { host.summaryCard }
    }

    private struct TrainRow: View {
        let host: FleetOverviewSheet
        let train: Train
        var body: some View { host.trainRow(train) }
    }

    private static let rosterAnchor = "fleet.roster.top"
    /// Where a filter brings the roster's title: clear of the bar, which
    /// covers the top fifth of the list on a phone on its side.
    private static let rosterPlace = UnitPoint(x: 0, y: 0.25)

    /// The roster's title with the quick filters beside it (decision 1952):
    /// a row of their own pushed the first train off a phone on its side.
    /// Under it at the accessibility sizes, where a line holds only one.
    @ViewBuilder
    private func rosterHeader(counts: FleetStatusCounts) -> some View {
        let count = session.world.trains.count
        let title = Text(verbatim: session.language.text("Trains (\(count))", "列車清單（\(count)）"))
        if count == 0 {
            title
        } else if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                title
                statusFilters(counts: counts)
            }
        } else {
            HStack(spacing: 12) {
                title.fixedSize()
                statusFilters(counts: counts)
            }
        }
    }

    /// Decision 1952: the quick filters, each with how many trains it
    /// shows (`counts`, read once in ``body``), in one row that scrolls
    /// sideways where the words are too long for the screen.
    private func statusFilters(counts: FleetStatusCounts) -> some View {
        let language = session.language
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FleetStatusFilter.allCases, id: \.self) { filter in
                    let isSelected = filter == status
                    Button {
                        status = filter
                    } label: {
                        Text(verbatim: filter.title(count: counts[filter], in: language))
                            .font(.footnote.weight(isSelected ? .bold : .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(isSelected ? Theme.primary : Theme.chip, in: Capsule())
                            .foregroundStyle(isSelected ? Theme.onPrimary : Theme.textPrimary)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(Self.filterStyle)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("fleet.filter.\(filter.rawValue)")
                }
            }
        }
    }

    /// Back to every train from an empty list: the filter, and the search
    /// with it, or the list could stay empty.
    private var showAllButton: some View {
        Button {
            status = .all
            search = ListSearch()
        } label: {
            Text(verbatim: session.language.text("List all trains", "顯示全部列車"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(Self.filterStyle)
        .accessibilityIdentifier("fleet.filter.reset")
    }

    /// Decision 180: a train on no line is sold back at 70 % of its books;
    /// decision 327: one on the track is taken off it first.
    @ViewBuilder
    private func sellButton(_ train: Train) -> some View {
        if session.world.canSellTrainWhereItStands(train.id) {
            let language = session.language
            Button {
                sellingTrain = train
            } label: {
                Text(verbatim: language.text(
                    "Sell \(session.world.trainSaleQuote(train.id).moneyText)",
                    "出售 \(session.world.trainSaleQuote(train.id).moneyText)"
                ))
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.chip)
                .foregroundStyle(Theme.textPrimary)
                .clipShape(Capsule())
                .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(Self.sellStyle)
            .accessibilityIdentifier("fleet.sell.\(train.name)")
        }
    }

    /// Decision 960, buy first, assign later: a train off the track with
    /// no line is given one here, put where its trips start.
    @ViewBuilder
    private func assignMenu(_ train: Train) -> some View {
        if session.offersAssignToLine(for: train.id) {
            let language = session.language
            let lines = session.assignToLineChoices(for: train.id).map { (id: $0.id, name: $0.name) }
            // Decision 184, later: a menu the ticks leave alone.
            TickStable(StableKey(train.id, lines.map(\.id), lines.map(\.name), language)) {
                Menu {
                    ForEach(lines, id: \.id) { line in
                        Button {
                            session.assignUnplacedTrain(train.id, to: line.id)
                        } label: {
                            Text(verbatim: line.name)
                        }
                    }
                } label: {
                    Text(verbatim: language.text("Assign to line…", "配屬到路線…"))
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.primary.opacity(0.14))
                        .foregroundStyle(Theme.primaryOnTint)
                        .clipShape(Capsule())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("fleet.assign.\(train.name)")
            }
        }
    }

    private var summaryCard: some View {
        let trains = session.world.trains
        let placedCount = trains.filter { $0.position != nil }.count
        // Trains on the track only: one in the depot is not in service.
        let fleetLoad = session.world.fleetLoadInfo()

        // Decision 1942: three figures side by side cut their words at the
        // accessibility sizes, so they stand under one another there.
        let stacks = dynamicTypeSize.isAccessibilitySize
        let figures = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))

        return VStack(alignment: .leading, spacing: 10) {
            figures {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: session.language.text("Fleet Size", "車隊規模"))
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                    Text(verbatim: "\(trains.count) \(session.language.text("trains", "列"))")
                        .font(.headline.weight(.bold).monospacedDigit())
                }

                if !stacks {
                    Divider()
                        .frame(height: 28)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: session.language.text("In Service", "運轉中"))
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                    Text(verbatim: "\(placedCount) \(session.language.text("trains", "列"))")
                        .font(.headline.weight(.bold).monospacedDigit())
                        .foregroundStyle(Theme.primary)
                }

                if !stacks {
                    Divider()
                        .frame(height: 28)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: session.language.text("Avg Load", "平均滿載率"))
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                    Text(verbatim: fleetLoad.map { "\($0.percentage)%" } ?? "--")
                        .font(.headline.weight(.bold).monospacedDigit())
                        .foregroundStyle(fleetLoad?.isOverload == true ? Theme.error : Theme.textPrimary)
                }
            }

            // Side by side where both fit on one line.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { summaryButtons }
                VStack(alignment: .leading, spacing: 8) { summaryButtons }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.panelBorder, lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var summaryButtons: some View {
        // Decision 223: what each train did today, trip by trip.
        if !session.world.trains.isEmpty {
            Button {
                showsRoster = true
            } label: {
                Label {
                    Text(verbatim: session.language.text("Train roster", "列車運用表"))
                } icon: {
                    Image(systemName: "chart.bar.doc.horizontal")
                }
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("fleet.roster")
        }
        // Decision 915: the train types, only to look at, at any time.
        Button {
            showsCatalog = true
        } label: {
            Label {
                Text(verbatim: session.language.text("Train types", "車種型錄"))
            } icon: {
                Image(systemName: "tram.circle")
            }
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("fleet.catalog")
    }

    /// Follow, about 21 points high, touched over 44: a tap just off it
    /// picks the train instead. The only button on its line of the row;
    /// its touch reaches 11.5 points over and under it, and no further.
    private static let followStyle = TouchTargetButtonStyle(size: CGSize(width: 44, height: 21), reach: 11.5)

    /// Decision 1942: Sell stands beside Assign, so its 44 by 44 points are
    /// laid out in its label, as Assign's are, and nothing reaches past
    /// them: the space between the two belongs to neither.
    private static let sellStyle = TouchTargetButtonStyle(size: CGSize(width: 44, height: 44), reach: 0)

    /// Decision 1952: the quick filters' 44 points are in their labels too,
    /// and neighbours share none.
    private static let filterStyle = TouchTargetButtonStyle(size: CGSize(width: 44, height: 44), reach: 0)

    /// The space between Assign and Sell, in points.
    private static let chipSpacing: CGFloat = 12

    /// A row tapped: its train picked, and over the 3D map followed there
    /// when it is on the track (decision 1840); one off the track leads to
    /// what puts it to work (decision 1942, ``FleetRowTap``).
    private func open(_ train: Train) {
        let tap = session.fleetRowTap(on: train.id, onMap3D: onMap3D)
        session.selectTrain(train.id)
        switch tap {
        case .showOnMap:
            if onMap3D, train.position != nil { session.followTrain(train.id) }
            dismiss()
        case .openLine(let line):
            session.openLine(line)
            screen.panel = .lines
        case .chooseLine:
            assigning = Assignment(train: train, lines: session.assignToLineChoices(for: train.id).map { ($0.id, $0.name) })
        case .openLines:
            session.closeLineDetails()
            screen.panel = .lines
        }
    }

    /// Why a train off the track is not running: its line, or that it has
    /// none yet.
    private func offTrackText(_ train: Train) -> String {
        let language = session.language
        let line = session.world.assignedServiceName(of: train.id, in: language)
            ?? language.text("Not assigned to a line", "未配屬路線")
        return "\(language.text("In depot / off track", "未上軌（機廠待命中）")) · \(line)"
    }

    private func trainRow(_ train: Train) -> some View {
        let isSelected = session.selectedTrainID == train.id
        let isFollowing = session.isFollowing(train.id)
        let language = session.language

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "train.side.front.car")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isSelected ? Theme.primary : Theme.textSecondary)

                Text(verbatim: train.name)
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()

                // TRAIN-IDENTITY: the one name the card gives it.
                Text(verbatim: "\(train.identityName(in: language)) · \(train.carsText(in: language))")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)

                Spacer()

                if train.position != nil {
                    Button {
                        if isFollowing {
                            session.stopFollowingTrain()
                        } else {
                            session.selectTrain(train.id)
                            session.followTrain(train.id)
                            dismiss()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isFollowing ? "location.fill" : "location")
                                .font(.caption2.weight(.bold))
                            Text(verbatim: isFollowing ? language.text("Following", "跟隨中") : language.text("Follow", "跟隨"))
                                .font(.caption2.weight(.bold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(isFollowing ? Theme.primary.opacity(0.14) : Theme.chip)
                        .foregroundStyle(isFollowing ? Theme.primaryOnTint : Theme.textPrimary)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(Self.followStyle)
                    .accessibilityIdentifier("fleet.follow.\(train.name)")
                }
            }

            if train.position != nil {
                HStack(spacing: 6) {
                    // Decision 214: in its depot, or on its way out or in.
                    if let depot = session.world.depotState(of: train.id) {
                        DepotBadge(depot, language: language)
                            .accessibilityIdentifier("fleet.depot.\(train.name)")
                    }
                    if let service = session.world.trainServiceStatus(of: train.id, in: language) {
                        if let name = service.serviceName {
                            Text(verbatim: name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.primary)
                        }
                        Text(verbatim: service.stopText)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)

                        if let punctuality = service.punctuality {
                            Text(verbatim: punctuality.text(in: language))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(punctuality == .onTime ? Theme.success : Theme.warning)
                        }
                    } else if let stop = session.world.stationStopText(of: train.id, in: language) {
                        Text(verbatim: stop)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        Text(verbatim: session.trainPathStatusText(of: train.id))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                if let load = session.world.trainLoadInfo(of: train.id) {
                    TrainLoadBar(load: load, language: language)
                }
                // Decision 327: a train on no line is sold from the track too.
                if session.world.canSellTrainWhereItStands(train.id) {
                    HStack {
                        Spacer()
                        sellButton(train)
                    }
                }
            } else {
                let status = Text(verbatim: offTrackText(train))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        status
                        assignMenu(train)
                        sellButton(train)
                    }
                } else {
                    HStack(spacing: Self.chipSpacing) {
                        status
                        Spacer(minLength: 0)
                        assignMenu(train)
                        sellButton(train)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { open(train) }
        // The row holds its own buttons (follow, sell), so it cannot be
        // a Button itself; VoiceOver gets the row as a button that
        // contains them.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(train) }
    }
}

/// Decision 1633. Opening this row is the only action the advisor offers.
private struct FleetTractionCard: View {
    private typealias Advisor = TractionPowerNeutralSectionAdvisor
    let session: GameSession
    @State private var expanded = false
    @State private var report: Advisor.Report?

    var body: some View {
        let language = session.language
        DisclosureGroup(isExpanded: $expanded) {
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    if let report {
                        contents(report, language: language)
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .font(.footnote)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .task(id: StableKey(session.commandRevision, session.world.trains.count, session.world.geoAnchor, language)) {
                    let snapshot = session.world
                    let result = await Advisor.report(in: snapshot, language: language)
                    guard !Task.isCancelled else { return }
                    report = result
                }
            }
        } label: {
            Text(verbatim: Advisor.title(in: language))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .tint(Theme.primary)
        .accessibilityIdentifier("fleet.traction")
    }

    @ViewBuilder
    private func contents(_ report: Advisor.Report, language: DisplayLanguage) -> some View {
        Text(verbatim: report.heading)
            .fontWeight(.semibold)
            .foregroundStyle(Theme.textPrimary)
        ForEach(report.supplies) { row in
            let count = row.count == 1
                ? language.text("1 train", "1 列")
                : language.text("\(row.count) trains", "\(row.count) 列")
            let label = Text(verbatim: row.label).foregroundStyle(Theme.textSecondary)
            let value = Text(verbatim: count).fontWeight(.semibold).foregroundStyle(Theme.textPrimary)
            ViewThatFits(in: .horizontal) {
                HStack {
                    label
                    Spacer(minLength: 8)
                    value
                }
                VStack(alignment: .leading, spacing: 2) {
                    label
                    value
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("fleet.traction.supply.\(row.id)")
        }
        Text(verbatim: report.caption)
            .foregroundStyle(Theme.textSecondary)
        ForEach(report.crossings) { crossing in
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: crossing.title)
                    .fontWeight(.semibold)
                Text(verbatim: crossing.supply)
                    .foregroundStyle(Theme.textSecondary)
                if let detail = crossing.detail { Text(verbatim: detail) }
                if let warning = crossing.warning {
                    Text(verbatim: warning)
                        .foregroundStyle(Theme.warning)
                }
            }
            .foregroundStyle(Theme.textPrimary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("fleet.traction.crossing.\(crossing.id)")
        }
    }
}
