import GameCore
import GamePresentation
import SwiftUI

/// The network tool's options (Stage C1): build track at any angle by
/// tapping where it starts and where it ends, give a station a platform on
/// it, or remove it. The action button builds, adds or removes, and the
/// inspector says what the taps picked.
///
/// Everything shown is read from the session when the view is drawn: the
/// picked ends and place are drafts in the session, and what the stretch
/// would cost comes from GameCore through ``GameSession/networkPreview``.
struct NetworkControls: View {
    @Bindable var session: GameSession
    /// Whether the track options are unfolded (decision 107): view state,
    /// folded again each time the tool is chosen.
    @State private var showsAdvanced = false
    /// Whether the long section and the cost in parts are unfolded on a
    /// phone (decision 124, H3): folded there, so the card's action button
    /// stays in view without scrolling; an iPad has the room and shows them.
    @State private var showsSection = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The map's population and travel layer (``MapView``'s preference of
    /// the same key), which the platform mode can turn to population.
    @AppStorage("mapPopTravelMode") private var popTravelModeName = ""
    /// Decision 574: the cable car the player asked to take down, for
    /// the confirmation.
    @State private var removingCableway: CablewayID?
    /// Decision 583 (CABLEFOLLOW): the card's follow button opens the 3D map.
    @Environment(GameScreenState.self) private var screen: GameScreenState?
    @AppStorage(Map3DQuality.key) private var map3DQuality: Map3DQuality = .forThisDevice

    var body: some View {
        // The mode row is not here: the details card pins it at its top
        // (``NetworkModeRow``), so it never scrolls away under a tall
        // inspector at large text (AI tester round 1, 2026-11-23).
        VStack(alignment: .leading, spacing: 8) {
            // Decision 1024: two stations just built and joined by track
            // lead straight on to their line, above what the mode shows.
            if let offer = session.lineFromBuiltTrack, session.networkMode == .build || session.networkMode == .platform {
                LineFromBuiltTrackRow(session: session, offer: offer) {
                    // Build first: leaving it clears the status line,
                    // which then says the line is ready.
                    session.selectTool(.select)
                    session.startLineFromBuiltTrack()
                    screen?.panel = .lines
                }
            }
            switch session.networkMode {
            case .build:
                BuildOptions(host: self)
            case .platform:
                PlatformOptions(host: self)
            case .remove:
                platformRemovals(showsPlace: false)
            case .passingLoop:
                PassingLoopOptions(host: self)
            case .depot:
                // DEPOT-SIDINGS-HIT: the sidings are chosen in the card's
                // foot, over the button that lays them
                // (``DepotSidingsChoice``).
                EmptyView()
            case .cableway:
                CablewayOptions(host: self)
            }
        }
    }

    // Decision 2271: a section or a group of modifiers is a type of its own,
    // so this view's type stays shallow: the runtime works a type out by
    // recursion on the main thread's 1 MB of stack.

    private struct BuildOptions: View {
        let host: NetworkControls
        var body: some View { host.buildOptions }
    }

    private struct PlatformOptions: View {
        let host: NetworkControls
        var body: some View { host.platformOptions }
    }

    private struct PassingLoopOptions: View {
        let host: NetworkControls
        var body: some View { host.passingLoopOptions }
    }

    private struct CablewayOptions: View {
        let host: NetworkControls
        var body: some View { host.cablewayOptions }
    }

    private struct AdvancedOptions: View {
        let host: NetworkControls
        var body: some View { host.advancedOptions }
    }

    private struct PreviewFacts: View {
        let host: NetworkControls
        let preview: NetworkPreview
        var body: some View { host.previewFacts(preview) }
    }

    // MARK: - Build

    private var buildOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Four buttons in a row did not fit a phone held sideways (the
            // side panel is narrow there): SwiftUI squeezed their words one
            // character to a line. In rows, each button as wide as its
            // words: one row where they fit, else two, else more.
            // NETWORK-PANEL-SIMPLE (2026-11-26, decision 383's later note):
            // only what most stretches need shows; snapping joins the
            // folded options, and Clear shows once there is a start to clear.
            ChipFlow(spacing: 8) {
                systemPicker
                if session.networkSystem == .conventional {
                    gaugePicker
                }
                doubleToggle
                traceToggle
                advancedButton
                if session.networkStart != nil {
                    clearButton
                }
            }
            .buttonStyle(.bordered)
            .font(.footnote)
            // NETWORK-PANEL-SIMPLE: what to tap first, here rather than in
            // a box above the options (``ControlPanel/showsInspector(_:)``).
            if session.networkStart == nil {
                Text(verbatim: session.networkDraftText())
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("network.startHint")
            }
            // Decision 955: what a guideway joins and crosses, said
            // before the player draws it.
            if let note = session.networkSystemNote {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("network.systemNote")
            }
            if showsAdvanced {
                AdvancedOptions(host: self)
            } else if !advancedSummary.isEmpty {
                // Only what was changed from how a new stretch is laid.
                Text(verbatim: advancedSummary)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            // Two places on two tracks make a crossover: one diagonal, or
            // an X with the mirrored one crossing it.
            if session.networkPicksCrossover {
                Toggle("X crossover", isOn: $session.networkBuildsScissors)
                    .toggleStyle(OnOffButtonToggleStyle())
                    .font(.footnote)
                    .accessibilityIdentifier("network.scissors")
            }
            if let preview = session.networkPreview {
                PreviewFacts(host: self, preview: preview)
            }
        }
    }

    /// What the stretch drawn is, costs and runs into.
    private func previewFacts(_ preview: NetworkPreview) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "ruler")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.primary)
                Text(preview.text(in: session.language))
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
            }
            // Decision 1078 (FUSE-STRUCTURE-CARD): side-by-side
            // comparison of surface, elevated and tunnel costs,
            // annual running cost, and payback or advantage.
            if let comparison = session.networkStructureComparison {
                TrackStructureComparisonCard(
                    comparison: comparison,
                    language: session.language,
                    onSelect: { session.selectNetworkStructure($0) }
                )
            }
            if let problem = preview.problem {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.warningOnTint)
                    Text(problem)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.warningOnTint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            // Decision 204: the double track's crossovers where it
            // joins the track there, or why there are none.
            // Decision 213: where a traced stretch stops, and why.
            if let note = preview.traceNote {
                Text(verbatim: note)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("network.traceNote")
            }
            if session.networkFollowsTrack, let hint = preview.freeFirstHint(in: session.language) {
                Text(verbatim: hint)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("network.freeFirstHint")
            }
            if let note = preview.crossoverNote {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("network.crossoverNote")
            }
            // Decision 468, later: a trace along a real line for
            // sale, which can be bought as it is instead.
            if let sale = session.tracedSaleHint {
                TracedSaleRow(sale: sale, language: session.language) {
                    session.offerTracedSaleLine()
                }
            }
            // Decision 124, H3: the stretch over the ground, and
            // what it costs part by part. Only where the world has
            // ground: without it the ground is flat at 0 m and the
            // cost is the track's, which the line above says.
            if session.world.ground.isMapped, preview.longSection != nil || preview.costParts != nil {
                let roomy = horizontalSizeClass == .regular && verticalSizeClass == .regular
                if !roomy {
                    Button {
                        withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) { showsSection.toggle() }
                    } label: {
                        Label {
                            Text(verbatim: session.language.text("Long section and costs", "縱斷面與費用"))
                        } icon: {
                            Image(systemName: showsSection ? "chevron.down" : "chevron.right")
                        }
                    }
                    .buttonStyle(.bordered)
                    .font(.footnote)
                    .accessibilityIdentifier("network.section")
                }
                if roomy || showsSection {
                    if let section = preview.longSection {
                        LongSectionView(chart: LongSectionChart(section), length: section.length, language: session.language)
                    }
                    if let parts = preview.costParts {
                        CostPartsView(parts: parts, language: session.language)
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    /// Decision 955: ordinary track or one of the guideways, chosen
    /// before the track is drawn; a guideway is elevated by default.
    private var systemPicker: some View {
        let language = session.language
        return TickStable(StableKey(session.networkSystem, language)) {
            Picker(selection: Binding(get: { session.networkSystem }, set: { session.chooseNetworkSystem($0) })) {
                ForEach(TrackSystem.offered, id: \.self) { system in
                    Text(verbatim: system.name(in: language)).tag(system)
                }
            } label: {
                Text(verbatim: language.text("Track system", "軌道種類"))
            } currentValueLabel: {
                // The chips' size, not the menu's larger default.
                Text(verbatim: session.networkSystem.name(in: language))
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .pickerStyle(.menu)
        }
        .accessibilityIdentifier("network.system")
    }

    /// Decision 970: the gauge of the next ordinary track; automatic
    /// follows the track it joins. The menu says whom each carries; the
    /// button only the millimetres, on one line (its two lines, in a
    /// narrow card, ran over the buttons below: NETWORK-PANEL-SIMPLE).
    private var gaugePicker: some View {
        let language = session.language
        return TickStable(StableKey(session.networkGauge, language)) {
            Picker(selection: Binding(get: { session.networkGauge }, set: { session.chooseNetworkGauge($0) })) {
                Text(verbatim: TrackGauge.automaticName(in: language)).tag(TrackGauge?.none)
                ForEach(TrackGauge.offered, id: \.self) { gauge in
                    Text(verbatim: gauge.name(in: language)).tag(TrackGauge?.some(gauge))
                }
            } label: {
                Text(verbatim: language.text("Gauge", "軌距"))
            } currentValueLabel: {
                Text(verbatim: session.networkGauge.map { $0.shortName(in: language) } ?? TrackGauge.automaticShortName(in: language))
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .pickerStyle(.menu)
        }
        .accessibilityIdentifier("network.gauge")
    }

    // Decision 107: how the track is built is chosen for the player
    // (ground, smooth, easy grade; decision 383: snapping is beside
    // Double); changing it is one tap
    // further away, folded until wanted.
    private var advancedButton: some View {
        Button {
            withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) { showsAdvanced.toggle() }
        } label: {
            Label {
                Text(verbatim: NetworkOptionsEntry.title(in: session.language))
            } icon: {
                Image(systemName: showsAdvanced ? "chevron.down" : "chevron.right")
            }
        }
        .accessibilityValue(Text(verbatim: advancedSummary))
        .accessibilityIdentifier("network.advanced")
    }

    /// Decision 204: a second track 5 m beside each stretch, in one step;
    /// which side is among the folded options. Decision 247, later: on
    /// while a traced stretch is double because the real line is.
    private var doubleToggle: some View {
        Toggle(isOn: $session.networkDoubleShown) {
            Text(verbatim: session.language.text("Double", "複線"))
        }
        .toggleStyle(OnOffButtonToggleStyle())
        .accessibilityIdentifier("network.double")
    }

    /// Off: every tap is a new point, for a parallel track a few metres
    /// beside another (closer than a tap reaches). Decision 383 put it
    /// beside Double; NETWORK-PANEL-SIMPLE folded it again, first among
    /// the options, as it is rarely turned off.
    private var snapToggle: some View {
        Toggle("Snap to track", isOn: $session.networkSnapsToTrack)
            .toggleStyle(OnOffButtonToggleStyle())
            .accessibilityIdentifier("network.snap")
    }

    /// Decision 213: on a real-world map, follow the real railway drawn
    /// under it.
    @ViewBuilder
    private var traceToggle: some View {
        if session.canTraceRealRailway {
            Toggle(isOn: $session.networkTracesRealRailway) {
                Text(verbatim: session.language.text("Trace real", "沿真實鐵路"))
            }
            .toggleStyle(OnOffButtonToggleStyle())
            .accessibilityIdentifier("network.trace")
        }
    }

    private var clearButton: some View {
        Button("Clear") {
            session.clearNetworkDraft()
        }
        .disabled(session.networkStart == nil)
    }

    /// The structure, the height of new nodes, and how the track follows
    /// other track and the ground (decision 107: folded by default).
    private var advancedOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                // Decision 184, later: a menu the ticks leave alone.
                let language = session.language
                TickStable(StableKey(session.networkStructure, language)) {
                    Picker("Structure", selection: $session.networkStructure) {
                        ForEach(TrackStructure.offered, id: \.self) { structure in
                            Text(structure.name(in: language)).tag(structure)
                        }
                    }
                    .pickerStyle(.menu)
                }
                Stepper(
                    value: $session.networkHeight,
                    in: NetworkBuilding.heightRange,
                    // An `Int`: `Int64`'s stride.
                    step: Int(NetworkBuilding.heightStep)
                ) {
                    Text(session.networkHeightText())
                        .font(.footnote)
                        .monospacedDigit()
                }
            }
            // The second under the first where the two do not fit side
            // by side.
            ChipFlow(spacing: 8) {
                snapToggle
                Toggle("Smooth curves", isOn: $session.networkFollowsTrack)
                Toggle("Ease the grade", isOn: $session.networkEasesGrade)
            }
            .toggleStyle(OnOffButtonToggleStyle())
            .font(.footnote)
            if session.networkDoubleShown {
                Picker(selection: $session.networkDoubleSide) {
                    Text(verbatim: session.language.text("Second track on the left", "第二條在左側")).tag(PlatformTrackSide.left)
                    Text(verbatim: session.language.text("Second track on the right", "第二條在右側")).tag(PlatformTrackSide.right)
                } label: {
                    Text(verbatim: session.language.text("Second track", "第二條軌道"))
                }
                .pickerStyle(.segmented)
                .font(.footnote)
                .accessibilityIdentifier("network.doubleSide")
            }
            // Decision 107, later: a player did not know how to lay a
            // second track beside the first.
            Text(verbatim: session.language.text(
                "Turn off Snap to track to lay a parallel track 4 m or more beside another by hand; \"Double\" lays both at once.",
                "關掉「吸附軌道」可以自己鋪相距 4 m 以上的平行軌；「複線」會一次鋪好兩條。"
            ))
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .transition(.opacity.animation(MotionRule.change.running(reduceMotion: reduceMotion)?.animation))
    }

    /// The folded options changed from how a new stretch is laid, in a
    /// line; empty while none is (NETWORK-PANEL-SIMPLE: the line said
    /// "Automatic" under every card).
    private var advancedSummary: String {
        let language = session.language
        var parts: [String] = []
        if session.networkStructure != .automatic { parts.append(session.networkStructure.name(in: language)) }
        if !session.networkSnapsToTrack { parts.append(language.text("not snapping", "不吸附")) }
        if !session.networkFollowsTrack { parts.append(language.text("sharp curves", "不平順曲線")) }
        if !session.networkEasesGrade { parts.append(language.text("steep grade", "不緩和坡度")) }
        if session.networkDoubleShown, session.networkDoubleSide == .right {
            parts.append(language.text("second track right", "第二條在右"))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Passing loop

    /// Decision 204: which side of the picked single track the loop goes,
    /// by compass, and why it cannot go there (the inspector says what the
    /// tap picked).
    private var passingLoopOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let point = session.networkEdgePoint {
                Picker(selection: $session.networkLoopSide) {
                    ForEach(PlatformTrackSide.allCases, id: \.self) { side in
                        Text(verbatim: session.edgeSideText(side, at: point)).tag(side)
                    }
                } label: {
                    Text(verbatim: session.language.text("Side", "側"))
                }
                .pickerStyle(.segmented)
                .font(.footnote)
                .accessibilityIdentifier("network.loopSide")
            }
        }
    }



    // MARK: - Cable car

    /// Decision 574: the cable car mode. Taps put down the stops in turn;
    /// here whether the next is an angle station, the last taken back, the
    /// real cable cars on this map laid as they are, and the company's cable
    /// cars, each on a card that can take it down.
    private var cablewayOptions: some View {
        let language = session.language
        return VStack(alignment: .leading, spacing: 8) {
            ChipFlow(spacing: 8) {
                Toggle(isOn: $session.cablewayPlacesAngle) {
                    Text(verbatim: language.text("Angle station", "轉角站"))
                }
                .toggleStyle(.button)
                .accessibilityIdentifier("network.cablewayAngle")
                Button {
                    session.undoCablewayStop()
                } label: {
                    Label {
                        Text(verbatim: language.text("Last Stop", "上一站"))
                    } icon: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                }
                .disabled(session.cablewayDraft.isEmpty)
                .accessibilityIdentifier("network.cablewayUndo")
                // Decision 870: every real cable car on the map, nearest first.
                let offers = session.realCablewayOffers
                ForEach(Array(offers.enumerated()), id: \.element.name) { index, real in
                    Button {
                        session.traceRealCableway(real)
                    } label: {
                        Label {
                            Text(verbatim: language.text("Lay the \(real.englishName)", "照真實路線拉\(real.name)"))
                        } icon: {
                            // Decision 1040: the Peak Tram runs on rails.
                            Image(systemName: real.kind == .funicular ? "tram" : "cablecar")
                        }
                    }
                    .accessibilityIdentifier(index == 0 ? "network.cablewayReal" : "network.cablewayReal.\(index)")
                }
            }
            .buttonStyle(.bordered)
            .font(.footnote)
            Text(verbatim: language.text(
                "Cabins come with the line: no trains to buy and no timetable. It stands still on Mondays and in thunderstorms.",
                "吊廂跟著纜線一起來，不用買車、不用排班。週一保養與雷雨時停駛。"
            ))
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            let cards = session.world.cableways.compactMap { session.cablewayCard($0.id) }
            ForEach(cards) { card in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verbatim: card.title)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        // Decision 583 (CABLEFOLLOW): ride a cabin on the 3D map.
                        if let screen, session.tutorial == nil, map3DQuality.shows3D {
                            Button {
                                session.followCabin(on: card.id)
                                screen.map3DHandoff = nil
                                screen.showsMap3D = true
                            } label: {
                                Text(verbatim: language.text("Follow", "跟隨"))
                            }
                            .buttonStyle(.borderless)
                            .font(.footnote)
                            .accessibilityHint(Text(verbatim: language.text("Rides along in a cabin on the 3D map.", "在 3D 地圖上跟著一台吊廂。")))
                            .accessibilityIdentifier("network.cablewayFollow")
                            .disabled(!session.hasCabinToFollow(on: card.id))
                        }
                        Button(role: .destructive) {
                            removingCableway = card.id
                        } label: {
                            Text(verbatim: language.text("Take Down", "拆除"))
                        }
                        .buttonStyle(.borderless)
                        .font(.footnote)
                        .accessibilityIdentifier("network.cablewayRemove")
                    }
                    ForEach(Array(card.rows.enumerated()), id: \.element) { index, row in
                        Text(verbatim: row)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(index == 2 && !card.runs ? Theme.warning : Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("network.cablewayCard")
            }
        }
        .confirmationDialog(
            Text(verbatim: language.text("Take this cable car down?", "要拆掉這條纜車嗎？")),
            isPresented: Binding(get: { removingCableway != nil }, set: { if !$0 { removingCableway = nil } }),
            titleVisibility: .visible,
            presenting: removingCableway
        ) { id in
            Button(role: .destructive) {
                session.removeCableway(id)
            } label: {
                Text(verbatim: language.text("Take Down", "拆除"))
            }
        } message: { _ in
            Text(verbatim: language.text("Its stations, rope and cabins go. Nothing is refunded.", "車站、纜線與吊廂都會拆掉。不退還費用。"))
        }
    }

    // MARK: - Platforms

    private var platformOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            // What to tap first, here rather than in the card's pinned
            // head, where it covered the line offer above (report of
            // 2026-12-03), as the build mode's does.
            if session.networkHintStandsInOptions {
                Text(verbatim: session.networkDraftText())
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("network.stationHint")
            }
            // Decision 108: where people live, while choosing where a
            // station goes; the map's layers button turns it off again.
            if popTravelModeName != PopTravelMode.population.rawValue {
                Button {
                    popTravelModeName = PopTravelMode.population.rawValue
                } label: {
                    Label {
                        Text(verbatim: session.language.text("Show where people live", "顯示人口分布"))
                    } icon: {
                        Image(systemName: "person.3.fill")
                    }
                }
                .buttonStyle(.bordered)
                .font(.footnote)
                .accessibilityIdentifier("network.showPopulation")
            }
            // Decision 1206: prebuilt 1 / 2 / 4-track straight station
            // templates with optional front/rear crossovers.
            stationTemplateSection
            // Decision 507: how the station's platforms and tracks stand,
            // picked before ✓ builds them all; a layout for the other kind
            // of track than the one tapped is greyed with why.
            let layouts = session.stationLayoutChoices
            TickStable(StableKey(layouts, session.networkStationLayout)) {
                // A Menu, not a menu Picker: a Picker shows only the
                // chosen value without its label, and does not grey the
                // rows that do not fit.
                HStack {
                    Text(verbatim: session.language.text("Platform layout", "月台排法"))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 8)
                    Menu {
                        ForEach(layouts) { choice in
                            Button {
                                session.stationLayout = choice.layout
                            } label: {
                                if choice.layout == session.networkStationLayout {
                                    Label(choice.title, systemImage: "checkmark")
                                } else {
                                    Text(verbatim: choice.title)
                                }
                            }
                            .disabled(!choice.fits)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(verbatim: session.networkStationLayout.title(in: session.language))
                            Image(systemName: "chevron.up.chevron.down")
                                .imageScale(.small)
                        }
                        .font(.footnote)
                    }
                    .accessibilityIdentifier("network.stationLayout")
                }
            }
            Text(verbatim: session.networkStationLayout.summary(in: session.language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Stepper(value: $session.platformCars, in: Train.minimumCars...Train.maximumCars) {
                Text(session.platformLengthText())
                    .font(.footnote)
                    .monospacedDigit()
            }
            .accessibilityIdentifier("network.platformCars")
            // Decision 184, later: drawn from the stations' names alone, so
            // a running game's ticks leave the open menu alone. Decision
            // 519: the nearest the picked track first, with how far.
            let stations = session.platformStationMenuChoices
            TickStable(StableKey(stations, session.platformStationID)) {
                Picker("Platform station", selection: $session.platformStationID) {
                    Text("New station").tag(StationID?.none)
                    ForEach(stations) { station in
                        Text(verbatim: station.title).tag(StationID?.some(station.id))
                    }
                }
                .pickerStyle(.menu)
            }
            if session.platformStationID == nil {
                TextField("Station name", text: $session.stationName)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                stationNameChoices
            }
            platformRemovals(showsPlace: true)
        }
    }

    /// Decision 1206: 1 / 2 / 4-track straight station template cards,
    /// 2-track platform style switch, individual front/rear crossover toggles,
    /// and a large-expense warning when the station uses over half of cash.
    private var stationTemplateSection: some View {
        let language = session.language
        let cards = session.stationTemplateCards
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: language.text("Station templates", "車站預組模板"))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 6) {
                ForEach(cards) { card in
                    Button {
                        session.applyStationTemplate(card.template)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: card.badge)
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                            Text(verbatim: card.title)
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                            Text(verbatim: card.subtitle)
                                .font(.caption2)
                                .opacity(card.isSelected ? 0.9 : 0.75)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(ThemeSelectableButtonStyle(isActive: card.isSelected))
                    .disabled(!card.fits)
                    .opacity(card.fits ? 1 : 0.45)
                    .accessibilityLabel(Text(verbatim: "\(card.badge), \(card.title), \(card.subtitle)"))
                    .accessibilityHint(Text(verbatim: card.unfitReason ?? ""))
                    .accessibilityAddTraits(card.isSelected ? .isSelected : [])
                    .accessibilityIdentifier("network.stationTemplate.\(card.template.rawValue)")
                }
            }
            if session.showsTwoTrackStylePicker {
                HStack(spacing: 6) {
                    Text(verbatim: language.text("2-track style", "2 股月台型式"))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 4)
                    ForEach(StationTemplate.TwoTrackStyle.allCases) { style in
                        let active = session.stationTwoTrackStyle == style
                        Button {
                            session.setStationTwoTrackStyle(style)
                        } label: {
                            Text(verbatim: style.title(in: language))
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .frame(minHeight: 36)
                        }
                        .buttonStyle(ThemeSelectableButtonStyle(isActive: active))
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .accessibilityIdentifier("network.stationTemplate.style.\(style.rawValue)")
                    }
                }
            }
            if session.showsStationCrossoverControls {
                ChipFlow(spacing: 6) {
                    Toggle(isOn: Binding(
                        get: { session.stationTemplateCrossovers.start },
                        set: { session.stationTemplateCrossovers.start = $0 }
                    )) {
                        Text(verbatim: language.text("Start crossover", "起點渡線"))
                    }
                    .toggleStyle(OnOffButtonToggleStyle())
                    .font(.caption)
                    .accessibilityIdentifier("network.stationTemplate.crossoverStart")
                    Toggle(isOn: Binding(
                        get: { session.stationTemplateCrossovers.end },
                        set: { session.stationTemplateCrossovers.end = $0 }
                    )) {
                        Text(verbatim: language.text("End crossover", "終點渡線"))
                    }
                    .toggleStyle(OnOffButtonToggleStyle())
                    .font(.caption)
                    .accessibilityIdentifier("network.stationTemplate.crossoverEnd")
                }
            }
            if let warning = session.stationTemplateCostWarning {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.warningOnTint)
                        .accessibilityHidden(true)
                    Text(verbatim: warning)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.warningOnTint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityIdentifier("network.stationTemplate.costWarning")
            }
        }
    }

    /// Decision 569: the names nearby (the place, a landmark, a bus stop,
    /// the crossing, a park, the road), a tap from the name field, in one
    /// row that scrolls sideways rather than adding lines to the panel; the
    /// one the field holds shows chosen.
    @ViewBuilder private var stationNameChoices: some View {
        let choices = session.stationNameChoices
        if !choices.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                        Button {
                            session.stationName = choice.name
                        } label: {
                            Text(verbatim: choice.name)
                                .font(.footnote)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 36)
                        }
                        .buttonStyle(ThemeSelectableButtonStyle(isActive: choice.name == session.stationName))
                        .accessibilityLabel(Text(verbatim: "\(choice.name), \(choice.kindText(in: session.language))"))
                        .accessibilityAddTraits(choice.name == session.stationName ? .isSelected : [])
                        .accessibilityIdentifier("network.stationNameChoice.\(index)")
                    }
                }
            }
        }
    }

    // MARK: - Removing platforms

    /// A button for each platform on the picked track, which removes it
    /// (56.1: track with a platform on it cannot be removed, and players
    /// found no way to remove the platform). The platform mode also says
    /// where along the track each lies.
    private func platformRemovals(showsPlace: Bool) -> some View {
        ForEach(Array(session.platformsOnPickedEdge.enumerated()), id: \.element) { index, platform in
            // The button beside the place where they fit, else under it:
            // squeezed beside it, the words stood one character to a line.
            ChipFlow(spacing: 8) {
                if showsPlace {
                    Text(verbatim: session.platformText(platform))
                        .font(.footnote)
                        .monospacedDigit()
                }
                removePlatformButton(platform, index: index)
            }
        }
    }

    private func removePlatformButton(_ platform: TrackPlatform, index: Int) -> some View {
        Button(role: .destructive) {
            session.removeNetworkPlatform(platform)
        } label: {
            Label {
                Text(verbatim: session.removePlatformTitle(platform))
            } icon: {
                Image(systemName: "trash")
            }
        }
        .buttonStyle(.bordered)
        .font(.footnote)
        .accessibilityIdentifier("network.removePlatform.\(index)")
    }
}

// MARK: - The stretch over the ground (decision 124, H3)

/// The build card's long section of the stretch the network tool would
/// build (``LongSectionChart``): chainage across, height up; water shaded,
/// each stretch between the rail and the ground in the colour of what
/// carries it, the ground's line and the rail's over them; the heights at
/// the top and bottom, the length, and a key of the kinds it shows.
/// Decision 1024: the line between two stations the track tools just
/// built, offered on the build card: what it joins, and the button that
/// leaves Build for Lines with the line ready.
private struct LineFromBuiltTrackRow: View {
    let session: GameSession
    let offer: LineFromBuiltTrack
    let start: () -> Void

    var body: some View {
        let language = session.language
        let from = session.world.station(id: offer.from)?.name ?? ""
        let to = session.world.station(id: offer.to)?.name ?? ""
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: offer.title(from: from, to: to, in: language))
                .font(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: offer.detail(in: language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: start) {
                Label {
                    Text(verbatim: LineFromBuiltTrack.buttonTitle(in: language))
                        .font(.subheadline.weight(.semibold))
                } icon: {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(ThemeProminentButtonStyle())
            .accessibilityIdentifier("network.lineFromTrack")
        }
        .padding(10)
        .background(Theme.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("network.lineFromTrackCard")
    }
}

private struct LongSectionView: View {
    let chart: LongSectionChart
    let length: Int64
    let language: DisplayLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Canvas { context, size in
                func point(_ p: LongSectionChart.Point) -> CGPoint {
                    CGPoint(x: p.x * size.width, y: (1 - p.y) * size.height)
                }
                func line(_ points: [LongSectionChart.Point]) -> Path {
                    var path = Path()
                    path.addLines(points.map(point))
                    return path
                }
                for range in chart.water {
                    let rect = CGRect(x: range.lowerBound * size.width, y: 0, width: (range.upperBound - range.lowerBound) * size.width, height: size.height)
                    context.fill(Path(rect), with: .color(Palette.water.opacity(0.35)))
                }
                for band in chart.bands {
                    var outline = line(band.outline)
                    outline.closeSubpath()
                    context.fill(outline, with: .color(Palette.section(band.kind).opacity(band.kind == .surface ? 0.35 : 0.6)))
                }
                context.stroke(line(chart.ground), with: .color(Palette.groundLine), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                // A tunnel's rail dashed, as on the map: drawn band by band.
                for band in chart.bands {
                    let rail = Array(band.outline.prefix(band.outline.count / 2))
                    let dash: [CGFloat] = band.kind == .tunnel ? [4, 3] : []
                    context.stroke(line(rail), with: .color(Palette.ink), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: dash))
                }
            }
            .frame(height: 72)
            .background(Theme.panel.opacity(0.5), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(alignment: .topLeading) { axisLabel(chart.top) }
            .overlay(alignment: .bottomLeading) { axisLabel(chart.bottom) }
            .overlay(alignment: .bottomTrailing) {
                Text(verbatim: NetworkBuilding.lengthText(length, in: language))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .padding(2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: language.text("Long section", "縱斷面")))
            .accessibilityValue(Text(verbatim: chart.kinds.map { $0.name(in: language) }.joined(separator: ", ")))
            .accessibilityIdentifier("network.longSection")
            HStack(spacing: 8) {
                ForEach(chart.kinds, id: \.self) { kind in
                    HStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2).fill(Palette.section(kind)).frame(width: 10, height: 8)
                        Text(verbatim: kind.name(in: language))
                    }
                }
            }
            .font(.caption2)
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    /// A height on the chart's edge, to the metre.
    private func axisLabel(_ height: Int64) -> some View {
        Text(verbatim: NetworkBuilding.lengthText(height, in: language))
            .font(.caption2.monospacedDigit())
            .foregroundStyle(Theme.textSecondary)
            .padding(2)
    }
}

/// A switch drawn as a button that shows whether it is on (decision 107,
/// later; a player's report): on, filled with the accent colour and a tick,
/// so it does not rest on the colour alone; off, the bordered button the
/// other buttons beside it are.
private struct OnOffButtonToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let button = Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 4) {
                if configuration.isOn {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
                configuration.label
            }
        }
        return Group {
            if configuration.isOn {
                button.buttonStyle(.borderedProminent).tint(Theme.primary)
            } else {
                button.buttonStyle(.bordered)
            }
        }
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// What the stretch costs, part by part (``NetworkCostParts``): the
/// track, earthwork, viaducts and bridges, tunnels and demolition where
/// they cost anything, and the total GameCore charged on the preview's
/// copy of the world.
private struct CostPartsView: View {
    let parts: NetworkCostParts
    let language: DisplayLanguage

    var body: some View {
        let lines = parts.lines(in: language)
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack {
                    Text(verbatim: line.name)
                    Spacer(minLength: 8)
                    Text(verbatim: line.cost.moneyText)
                        .monospacedDigit()
                }
                .font(index == lines.count - 1 ? .caption.weight(.semibold) : .caption)
                .foregroundStyle(index == lines.count - 1 ? Theme.textPrimary : Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("network.costParts")
    }
}

/// Side-by-side comparison of surface, elevated and tunnel track options
/// (decision 1078, FUSE-STRUCTURE-CARD). Tapping an available column switches
/// the drafted stretch's structure directly.
private struct TrackStructureComparisonCard: View {
    let comparison: TrackStructureComparison
    let language: DisplayLanguage
    let onSelect: (TrackStructure) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: TrackStructureComparison.title(in: language))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            HStack(alignment: .top, spacing: 6) {
                ForEach(comparison.options) { option in
                    optionCell(option)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("network.structureCompare")
    }

    private func optionCell(_ option: TrackStructureComparison.Option) -> some View {
        Button {
            onSelect(option.structure)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 3) {
                    Image(systemName: option.symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(option.isSelected ? Theme.primary : Theme.textSecondary)
                    Text(verbatim: option.title(in: language))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(option.isAvailable ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 2)
                    if option.isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(Theme.primary)
                            .accessibilityHidden(true)
                    }
                }
                Text(verbatim: option.constructionCostText())
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(costColor(for: option))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                if let annual = option.annualCostText(in: language) {
                    Text(verbatim: annual)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                let note = option.noteText(in: language)
                if !note.isEmpty {
                    Text(verbatim: note)
                        .font(.caption2)
                        .foregroundStyle(option.paybackYears != nil ? Theme.success : Theme.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
            .background(
                option.isSelected ? Theme.primary.opacity(0.14) : Theme.chip,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(option.isSelected ? Theme.primary : Theme.panelBorder, lineWidth: option.isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!option.isAvailable)
        .opacity(option.isAvailable ? 1.0 : 0.55)
        .accessibilityLabel(Text(verbatim: option.accessibilityLabel(in: language)))
        .accessibilityAddTraits(option.isSelected ? .isSelected : [])
        .accessibilityIdentifier("network.structureCompare.\(option.structure.rawValue)")
    }

    private func costColor(for option: TrackStructureComparison.Option) -> Color {
        guard option.isAvailable else { return Theme.textSecondary }
        return option.isAffordable ? Theme.textPrimary : Theme.warning
    }
}

/// Decision 468, later: the real line for sale a trace runs along, what it
/// costs as it is, what the company lacks for it, and a button to its
/// purchase card.
private struct TracedSaleRow: View {
    let sale: TracedSaleHint
    let language: DisplayLanguage
    let buy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "signature")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.primary)
                Text(verbatim: sale.text)
                    .font(.footnote)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("network.forSale")
            }
            if let shortfall = sale.shortfall {
                Text(verbatim: shortfall)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.warning)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("network.forSale.short")
            }
            Button(action: buy) {
                Label {
                    Text(verbatim: TracedSaleHint.buttonTitle(in: language))
                } icon: {
                    Image(systemName: "signature")
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .font(.footnote)
            .accessibilityIdentifier("network.forSale.buy")
        }
        .padding(.top, 2)
    }
}

/// The network tool's modes (decision 574): segments where they fit,
/// else a row of chips that slides sideways. The details card pins it at
/// its top, above the inspector, so a tall inspector at a large text size
/// cannot push it out of reach (AI tester round 1, 2026-11-23: tutorial
/// step 5's Station was below the card's fold).
struct NetworkModeRow: View {
    let session: GameSession

    /// The modes the row shows. Decision 266: in a lesson, only the modes
    /// it has unlocked. Decision 2303: the cable car is the transit tool's.
    private var modes: [NetworkToolMode] { session.trackModes }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            modePicker
            NetworkModeScrollRow(session: session, modes: modes)
        }
        .tutorialTarget(.networkModes)
    }

    /// The network tool's modes, one segment each. It stands in a
    /// ViewThatFits, so its row closure is sendable and makes a view of
    /// its own (CRASH101).
    private var modePicker: some View {
        let session = session
        let modes = self.modes
        let language = session.language
        return Picker("Network mode", selection: Binding(get: { session.networkMode }, set: { session.setNetworkMode($0) })) {
            ForEach(modes, id: \.self) { @Sendable mode in
                NetworkModeSegment(mode: mode, language: language)
            }
        }
        .pickerStyle(.segmented)
    }
}

/// The transit tool's modes (decision 2303): buses, cable cars, ferries and
/// roads, chosen in one row where the network's stand. Segments where they
/// fit, else chips that slide sideways.
struct FeederModeRow: View {
    let session: GameSession

    var body: some View {
        ViewThatFits(in: .horizontal) {
            FeederModePicker(session: session)
                .accessibilityIdentifier("bus.mode")
            ScrollView(.horizontal, showsIndicators: false) {
                FeederModeChips(session: session)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .accessibilityIdentifier("bus.modeRow")
        }
    }
}

/// The transit tool's modes, one segment each. It stands in a ViewThatFits,
/// so each segment is written out, with no row closure (CRASH101).
private struct FeederModePicker: View {
    let session: GameSession

    var body: some View {
        let language = session.language
        Picker(selection: Binding(get: { session.feederMode ?? .buses }, set: { session.setFeederMode($0) })) {
            Text(verbatim: FeederMode.buses.title(in: language)).tag(FeederMode.buses)
            Text(verbatim: FeederMode.cableways.title(in: language)).tag(FeederMode.cableways)
            Text(verbatim: FeederMode.ferries.title(in: language)).tag(FeederMode.ferries)
            Text(verbatim: FeederMode.roads.title(in: language)).tag(FeederMode.roads)
        } label: {
            Text(verbatim: BuildToolbarButton.bus.title(in: language))
        }
        .pickerStyle(.segmented)
    }
}

private struct FeederModeChips: View {
    let session: GameSession

    var body: some View {
        HStack(spacing: 6) {
            FeederModeChip(session: session, mode: .buses)
            FeederModeChip(session: session, mode: .cableways)
            FeederModeChip(session: session, mode: .ferries)
            FeederModeChip(session: session, mode: .roads)
        }
    }
}

private struct FeederModeChip: View {
    let session: GameSession
    let mode: FeederMode

    var body: some View {
        let chosen = session.feederMode == mode
        Button {
            session.setFeederMode(mode)
        } label: {
            Text(verbatim: mode.title(in: session.language))
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
        }
        // The style's 4 points above and below make it 44 high.
        .buttonStyle(ThemeSelectableButtonStyle(isActive: chosen))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// The mode row when it does not fit (decision 574's next step): a row of
/// chips that scrolls sideways, keeps the chosen mode in view (each time
/// it shows, as when the panel opens again, and whenever the choice
/// changes, by a tap, a lesson or another way into a mode), and fades out
/// at an end with more past it (``ScrollEdgeFade``). Chips, not the
/// segmented control: a scroll view does not take a drag that starts on a
/// control, and the segments filled the row, so it slid only now and then
/// (the owner on 112.1; runs 41830206452 and 41833421660). With Reduce
/// Motion the row jumps to the mode instead of sliding; the fades follow
/// the scroll position and are never animated.
private struct NetworkModeScrollRow: View {
    let session: GameSession
    let modes: [NetworkToolMode]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far the row is scrolled, how wide it is and how wide the room
    /// it shows through: transient view state, for the fades.
    @State private var offset = 0.0
    @State private var rowWidth = 0.0
    @State private var viewWidth = 0.0

    var body: some View {
        let session = session
        let selection = session.networkMode
        let fade = ScrollEdgeFade(offset: offset, contentWidth: rowWidth, viewportWidth: viewWidth)
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    // It stands in a ViewThatFits: the row closure is
                    // sendable and makes a view of its own (CRASH101).
                    ForEach(modes, id: \.self) { @Sendable mode in
                        NetworkModeChip(session: session, mode: mode)
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("network.modeRow")) } action: { frame in
                    offset = -Double(frame.minX)
                    rowWidth = Double(frame.width)
                }
            }
            // Where the scroll position is read. The name is written out at
            // both ends: the geometry closure is sendable, so it reads no
            // property of this main-actor view.
            .coordinateSpace(.named("network.modeRow"))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewWidth = Double($0) }
            .accessibilityIdentifier("network.modeRow")
            .mask { EdgeFadeMask(fade: fade) }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
            .onChange(of: selection) { _, mode in
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    proxy.scrollTo(mode, anchor: .center)
                }
            }
            .onChange(of: modes) { _, _ in proxy.scrollTo(selection, anchor: .center) }
        }
    }
}

/// One mode in the scrolling row: its name, filled when chosen, 44 points
/// high to touch.
private struct NetworkModeChip: View {
    let session: GameSession
    let mode: NetworkToolMode

    var body: some View {
        let chosen = session.networkMode == mode
        Button {
            session.setNetworkMode(mode)
        } label: {
            Text(mode.title(in: session.language))
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
        }
        // The style's 4 points above and below make it 44 high.
        .buttonStyle(ThemeSelectableButtonStyle(isActive: chosen))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .id(mode)
    }
}

/// The mask that fades a sideways row out at its ends, as strongly as
/// ``ScrollEdgeFade`` says: the row itself turns see-through toward the
/// edge, so no colour is laid over the panel.
private struct EdgeFadeMask: View {
    let fade: ScrollEdgeFade

    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(1 - fade.leading), .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: ScrollEdgeFade.width)
            Rectangle()
            LinearGradient(colors: [.black, .black.opacity(1 - fade.trailing)], startPoint: .leading, endPoint: .trailing)
                .frame(width: ScrollEdgeFade.width)
        }
    }
}

/// One segment of the network tool's mode row, tagged with its mode.
private struct NetworkModeSegment: View {
    let mode: NetworkToolMode
    let language: DisplayLanguage

    var body: some View {
        Text(mode.title(in: language)).tag(mode)
    }
}

/// Decision 214: how many sidings the Depot mode lays (the inspector says
/// what the tap picked and why it cannot go there; decision 619 fans them
/// out about the picked end, so the side is not asked). It stands in the
/// details card's foot, over Lay Depot Sidings, as a train's cars stand
/// over the button that places it (decision 588): with the mode row pinned
/// on top (#2614), a phone on its side had room for the inspector and the
/// button only, and the sidings, among the options, were below the card's
/// edge (DEPOT-SIDINGS-HIT, full lane `fcaa3f0`).
struct DepotSidingsChoice: View {
    @Bindable var session: GameSession

    static func shows(_ session: GameSession) -> Bool {
        DetailsCardLayout.laysDepot(tool: session.tool, networkMode: session.networkMode)
    }

    var body: some View {
        Stepper(value: $session.networkDepotSidings, in: DepotYard.sidings) {
            Text(verbatim: session.language.text("\(session.networkDepotSidings) sidings", "\(session.networkDepotSidings) 股停車線"))
                .font(.footnote)
                .monospacedDigit()
        }
        .accessibilityIdentifier("network.depotSidings")
    }
}
