import Charts
import GameCore
import GamePresentation
import SwiftUI

/// The network's flow report (decision 416): the lines by the `Ci/`
/// reference's flow dashboard metrics, the busiest sections and the demand
/// the network leaves unmet. Opened from the lines panel's toolbar and the
/// section flow layer's legend. A section or a pair tapped closes the sheet
/// and shows it on the map; a line tapped opens it in the lines panel.
struct NetworkFlowSheet: View {
    @Bindable var session: GameSession
    @Environment(GameScreenState.self) private var screen
    @State private var page: NetworkFlowReport.Page = .lines
    @State private var metric: NetworkFlowReport.LineMetric = .ridership
    @State private var descending = true
    /// Worked out off the main thread (``NetworkFlowReport/init(world:)``);
    /// `nil` until the first one is ready.
    @State private var report: NetworkFlowReport?
    @State private var bridge: TrackClosureBusBridgeAdvisor?
    /// The section the hour-by-hour chart shows (decision 478); the
    /// fullest when none is picked.
    @State private var chartSection: Int?

    /// The report is worked out again every ten minutes of game time, and
    /// when the lines change.
    private var refreshKey: [Int64] {
        [session.world.clock.now.seconds / 600, Int64(session.world.lines.count)]
    }

    var body: some View {
        let language = session.language
        NavigationStack {
            List {
                Section {
                    Picker(selection: $page) {
                        ForEach(NetworkFlowReport.Page.allCases, id: \.self) { page in
                            Text(verbatim: page.title(in: language)).tag(page)
                        }
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("networkFlow.page")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                if let report {
                    switch page {
                    case .lines: linesPage(report)
                    case .sections: sectionsPage(report)
                    case .unmet: unmetPage(report)
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
                if let bridge {
                    BusBridgeSection(advisor: bridge, language: language, currency: session.displayCurrency)
                }
                // Decision 1345: the direct-or-change comparison
                // (decision 1316), folded until opened, under every page.
                if session.world.stations.count >= 2 {
                    JourneyFeelSection(session: session)
                }
            }
            .navigationTitle(Text(verbatim: NetworkFlowReport.title(in: language)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { screen.panel = nil }
                }
            }
            .task(id: refreshKey) {
                let world = session.world
                let work = Task.detached(priority: .userInitiated) {
                    guard !Task.isCancelled else { return nil as NetworkFlowReport? }
                    return NetworkFlowReport(world: world)
                }
                let worked = await withTaskCancellationHandler {
                    await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled, let worked else { return }
                report = worked
            }
            .task(id: BridgeRefreshKey(session: session)) {
                let world = session.world
                let result = await TrackClosureBusBridgeAdvisor.snapshot(world: world, language: language)
                guard !Task.isCancelled else { return }
                bridge = result
            }
        }
        .gameSheetDetents()
    }

    // MARK: - Lines

    @ViewBuilder
    private func linesPage(_ report: NetworkFlowReport) -> some View {
        let language = session.language
        let rows = report.lines(sortedBy: metric, descending: descending)
        let largest = rows.map { $0.value(metric) }.max() ?? 0
        Section {
            ForEach(rows) { row in
                Button {
                    session.openLine(row.line)
                    screen.panel = .lines
                } label: {
                    lineRow(row, largest: largest)
                }
                .buttonStyle(.plain)
            }
        } header: {
            HStack {
                Picker(selection: $metric) {
                    ForEach(NetworkFlowReport.LineMetric.allCases, id: \.self) { metric in
                        Text(verbatim: metric.title(in: language)).tag(metric)
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("networkFlow.metric")
                Spacer()
                Button {
                    descending.toggle()
                } label: {
                    Image(systemName: descending ? "arrow.down" : "arrow.up")
                }
                .accessibilityLabel(Text(verbatim: descending
                    ? language.text("Largest first", "由高到低") : language.text("Smallest first", "由低到高")))
            }
        } footer: {
            Text(verbatim: metric.subtitle(in: language))
        }
    }

    private func lineRow(_ row: NetworkFlowReport.LineRow, largest: Double) -> some View {
        let color = Palette.lineColor(row.line, custom: session.world.line(id: row.line)?.color, among: session.world.lines)
        let share = largest > 0 ? row.value(metric) / largest : 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: row.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(verbatim: row.valueText(metric, in: session.language))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
            MeterBar(fraction: CGFloat(share), fill: color, minimumWidth: 4)
                .frame(height: 6)
            .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: - Sections

    @ViewBuilder
    private func sectionsPage(_ report: NetworkFlowReport) -> some View {
        let language = session.language
        // Decision 472: the fullest sections ranked, over the list.
        if !report.rankedSections.isEmpty {
            Section {
                SectionRankingChart(spec: report.rankingChart(in: session.world, language: language), rows: report.rankedSections, language: language)
            }
        }
        // Decision 478: one section hour by hour.
        if let row = report.sections.first(where: { $0.section == chartSection }) ?? report.sections.first {
            Section {
                Picker(selection: Binding(get: { row.section }, set: { chartSection = $0 })) {
                    ForEach(report.sections) { choice in
                        Text(verbatim: NetworkFlowReport.title(of: choice, in: session.world)).tag(choice.section)
                    }
                } label: {
                    Text(verbatim: language.text("Section", "區間"))
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("networkFlow.hourly.section")
                SectionHourlyChart(row: row, title: NetworkFlowReport.title(of: row, in: session.world), language: language)
            } header: {
                Text(verbatim: language.text("Hour by hour", "各時段"))
            } footer: {
                Text(verbatim: language.text(
                    "Riders each hour against the seats its trains carry. Tap an hour for its numbers.",
                    "每個小時的乘客對列車的座位。點一個小時看數字。"))
            }
        }
        Section {
            if report.sections.isEmpty {
                Text(verbatim: report.hasPlan
                    ? language.text("Nobody rides the lines yet.", "還沒有人搭車。")
                    : language.text("Run the game a minute to see the riders.", "讓遊戲走一分鐘，就看得到乘客。"))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(report.sections) { row in
                Button {
                    show(from: row.from, to: row.to)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: NetworkFlowReport.title(of: row, in: session.world))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text(verbatim: NetworkFlowReport.valueText(of: row, in: language))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(row.isOverloaded ? Color(SectionFlow.overloadedColor) : Theme.textSecondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "map")
                            .foregroundStyle(Theme.textSecondary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
        } footer: {
            Text(verbatim: language.text(
                "Each section at its fullest hour, riders against what its trains carry. Tap one to see it on the map.",
                "每個區間最擠的那個小時，乘客對列車的運能。點一下在地圖上看。"))
        }
    }

    // MARK: - Unmet demand

    @ViewBuilder
    private func unmetPage(_ report: NetworkFlowReport) -> some View {
        let language = session.language
        ForEach(NetworkFlowReport.UnmetKind.allCases, id: \.self) { kind in
            Section {
                let rows = report.unmet(kind)
                if rows.isEmpty {
                    Text(verbatim: kind.emptyText(in: language))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(rows) { row in
                    Button {
                        show(from: row.from, to: row.to)
                    } label: {
                        HStack {
                            Text(verbatim: row.title(in: session.world))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(verbatim: row.valueText(in: language))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text(verbatim: kind.title(in: language))
            } footer: {
                Text(verbatim: kind.subtitle(in: language))
            }
        }
    }

    /// Closes the sheet and shows the two stations on the map.
    private func show(from a: StationID, to b: StationID) {
        session.lookOver(from: a, to: b)
        screen.panel = nil
    }
}

/// Decision 1631. A closure can finish between commands, even when the
/// flow report's ten-minute window hasn't changed.
private struct BridgeRefreshKey: Equatable {
    let revision: Int
    let closed: [TrackEdgeID]
    let closing: [TrackEdgeID]
    let interval: Int64
    let language: DisplayLanguage

    @MainActor init(session: GameSession) {
        revision = session.commandRevision
        closed = session.world.closedTrack
        closing = session.world.closingTrack
        interval = closed.isEmpty && closing.isEmpty ? 0 : session.world.clock.now.seconds / 600
        language = session.language
    }
}

private struct BusBridgeSection: View {
    let advisor: TrackClosureBusBridgeAdvisor
    let language: DisplayLanguage
    let currency: DisplayCurrency

    var body: some View {
        Section {
            if advisor.isDrill {
                DisclosureGroup {
                    details
                } label: {
                    Text(verbatim: advisor.title(in: language))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("networkFlow.busBridge.drill")
            } else {
                Text(verbatim: advisor.title(in: language))
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("networkFlow.busBridge.closure")
                details
            }
        }
    }

    @ViewBuilder private var details: some View {
        ForEach(advisor.estimates) { @Sendable [language, currency] estimate in
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: estimate.corridor)
                    .font(.subheadline.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: estimate.fleetText(in: language))
                    .bold()
                Text(verbatim: estimate.guidanceText(in: language))
                Text(verbatim: estimate.turnbackText(in: language))
                Text(verbatim: estimate.settlementText(in: language, currency: currency))
                    .foregroundStyle(Theme.textSecondary)
            }
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(Theme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("networkFlow.busBridge.estimate.\(estimate.id)")
        }
        Text(verbatim: advisor.note(in: language))
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Decision 472: the fullest sections as bars of how full each is at its
/// fullest hour, fullest first, with a dashed rule at the trains' seats
/// (100%). A section fuller than its seats is in the error colour and its
/// figure says so; the bars are VoiceOver's audio graph.
private struct SectionRankingChart: View {
    let spec: ChartSpec
    let rows: [NetworkFlowReport.SectionRow]
    let language: DisplayLanguage

    /// Not literals: a literal here would be a string to translate.
    private static let sectionAxis = "Section"
    private static let percentAxis = "Percent"
    /// Each bar's room, growing with the text size so its label fits.
    @ScaledMetric(relativeTo: .caption) private var rowHeight: CGFloat = 30

    var body: some View {
        let top = max(100, rows.compactMap(\.percent).max() ?? 0)
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: spec.title)
                .font(.caption.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Chart {
                ForEach(rows.indices, id: \.self) { index in
                    let row = rows[index]
                    BarMark(x: .value(Self.percentAxis, row.percent ?? 0), y: .value(Self.sectionAxis, spec.xLabels[index]))
                        .foregroundStyle(row.isOverloaded ? Theme.error : Theme.chartBlue)
                        .annotation(position: .trailing, alignment: .leading) {
                            Text(verbatim: "\(row.percent ?? 0)%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(row.isOverloaded ? Theme.error : Theme.textSecondary)
                        }
                }
                RuleMark(x: .value(Self.percentAxis, 100))
                    .foregroundStyle(Theme.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .chartXScale(domain: 0...Double(top) * 1.15)
            .chartXAxis {
                AxisMarks(values: [0, 50, 100]) { value in
                    AxisGridLine().foregroundStyle(Theme.panelBorder)
                    AxisValueLabel {
                        if let number = value.as(Int.self) {
                            Text(verbatim: "\(number)%")
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisValueLabel().foregroundStyle(Theme.textPrimary)
                }
            }
            .frame(height: CGFloat(rows.count) * rowHeight + rowHeight)
            .accessibilityLabel(Text(verbatim: spec.title))
            .accessibilityValue(Text(verbatim: spec.summary))
            .accessibilityChartDescriptor(ChartAudioGraph(spec: spec))
            .accessibilityIdentifier("networkFlow.ranking")
            Text(verbatim: spec.summary)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Decision 1345: how a trip between two stations feels by the direct
/// train and with a change (decision 1316): each way's ride, wait, walk
/// and delay as they take and as they feel, the difference, and a slider
/// that puts a delay of up to half an hour on one of them. Read only: the
/// passengers' choice of route and the accounts never see it. Folded
/// until opened, so the sheet works out nothing for it before then.
private struct JourneyFeelSection: View {
    let session: GameSession
    @State private var expanded = false
    @State private var origin: StationID?
    @State private var destination: StationID?
    /// Worked out off the main thread (``JourneyPlan``), as the station
    /// panel's "How to Get There" does.
    @State private var plan: JourneyPlan?
    @State private var delayMinutes = 0.0
    @State private var delayOn = JourneyFeelComparison.Side.change
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Nothing while folded or until two stations are picked.
    private var inputs: JourneyPlan.Inputs? {
        guard expanded, let origin, let destination, origin != destination else { return nil }
        return JourneyPlan.Inputs(world: session.world, from: origin, to: destination)
    }

    var body: some View {
        let language = session.language
        Section {
            DisclosureGroup(isExpanded: $expanded) {
                stationPicker(JourneyFeelComparison.fromTitle(in: language), selection: $origin, identifier: "journeyFeel.from")
                stationPicker(JourneyFeelComparison.toTitle(in: language), selection: $destination, identifier: "journeyFeel.to")
                if let origin, let destination, origin != destination {
                    results(from: origin, to: destination, language: language)
                } else {
                    Text(verbatim: JourneyFeelComparison.pickText(in: language))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } label: {
                Label {
                    Text(verbatim: JourneyFeelComparison.title(in: language))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "figure.walk.motion")
                }
            }
            .accessibilityIdentifier("journeyFeel.section")
        }
        .onAppear {
            if origin == nil { origin = session.selectedStationID }
        }
        .task(id: inputs) {
            guard inputs != nil, let origin, let destination else { return }
            let world = session.world
            let work = Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled else { return nil as JourneyPlan? }
                return JourneyPlan(world: world, from: origin, to: destination)
            }
            let worked = await withTaskCancellationHandler {
                await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, let worked else { return }
            plan = worked
        }
    }

    /// A station menu, by name; none picked at first.
    private func stationPicker(_ title: String, selection: Binding<StationID?>, identifier: String) -> some View {
        let stations = session.world.stations.sorted { $0.name < $1.name }
        let language = session.language
        return Picker(selection: selection) {
            Text(verbatim: language.text("Choose a station", "選擇車站")).tag(StationID?.none)
            ForEach(stations) { @Sendable station in
                Text(verbatim: station.name).tag(Optional(station.id))
            }
        } label: {
            Text(verbatim: title)
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(identifier)
    }

    /// The two ways, the slider and the difference; or that they are
    /// being looked for.
    @ViewBuilder
    private func results(from origin: StationID, to destination: StationID, language: DisplayLanguage) -> some View {
        if let plan, plan.origin == origin, plan.destination == destination {
            if let message = plan.message(in: language) {
                Text(verbatim: message)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                let comparison = JourneyFeelComparison(plan: plan, delayMinutes: Int(delayMinutes), delayOn: delayOn)
                delayControls(language: language)
                way(JourneyFeelComparison.Side.direct.title(in: language), lines: comparison.directLines,
                    time: comparison.direct, missing: JourneyFeelComparison.noDirectText(in: language), language: language)
                    .accessibilityIdentifier("journeyFeel.direct")
                way(JourneyFeelComparison.Side.change.title(in: language), lines: comparison.changeLines,
                    time: comparison.change, missing: JourneyFeelComparison.noChangeText(in: language), language: language)
                    .accessibilityIdentifier("journeyFeel.change")
                if let verdict = comparison.verdictText(in: language) {
                    Text(verbatim: verdict)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("journeyFeel.verdict")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: JourneyFeelComparison.sensitivityText(in: language))
                    if comparison.isEstimate {
                        Text(verbatim: JourneyFeelComparison.estimateText(in: language))
                    }
                }
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(verbatim: JourneyPlan.findingText(in: language))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    /// Which way the delay falls on, and how long it is.
    private func delayControls(language: DisplayLanguage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // Decision 1403: two segments cut "With a change" at the
            // accessibility sizes in a narrow window; a menu wraps.
            if typeSize.isAccessibilitySize {
                delayOnPicker(language: language)
                    .pickerStyle(.menu)
            } else {
                delayOnPicker(language: language)
                    .pickerStyle(.segmented)
            }
            Text(verbatim: JourneyFeelComparison.delayText(minutes: Int(delayMinutes), in: language))
                .font(.footnote)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            Slider(value: $delayMinutes, in: 0...Double(JourneyFeelComparison.maximumDelayMinutes), step: 1)
                .accessibilityLabel(Text(verbatim: JourneyFeelComparison.delayOnTitle(in: language) + " "
                                         + delayOn.title(in: language)))
                .accessibilityValue(Text(verbatim: JourneyFeelComparison.delayText(minutes: Int(delayMinutes), in: language)))
                .accessibilityIdentifier("journeyFeel.delay")
        }
    }

    /// Which way the delay falls on: the direct train or the change.
    private func delayOnPicker(language: DisplayLanguage) -> some View {
        Picker(selection: $delayOn) {
            Text(verbatim: JourneyFeelComparison.Side.direct.title(in: language)).tag(JourneyFeelComparison.Side.direct)
            Text(verbatim: JourneyFeelComparison.Side.change.title(in: language)).tag(JourneyFeelComparison.Side.change)
        } label: {
            Text(verbatim: JourneyFeelComparison.delayOnTitle(in: language))
        }
        .accessibilityIdentifier("journeyFeel.delayOn")
    }

    /// One way: its name and lines, then each part a line, then its total;
    /// or why there is none.
    private func way(_ title: String, lines: String?, time: PerceivedJourneyTime?, missing: String,
                     language: DisplayLanguage) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: [title, lines].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            if let time {
                Text(verbatim: JourneyFeelComparison.breakdown(of: time, in: language).joined(separator: "\n"))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: JourneyFeelComparison.totalText(of: time, in: language))
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(verbatim: missing)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
