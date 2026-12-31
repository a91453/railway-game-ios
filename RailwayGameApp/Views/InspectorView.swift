import GameCore
import GamePresentation
import SwiftUI

extension EnvironmentValues {
    /// Decision 1904: whether the details card holds the picked track's
    /// upgrade in its foot (``TrackUpgradeControls``), so the inspector
    /// above does not show it a second time.
    @Entry var trackUpgradeInFoot = false
}

/// Shows the selected station, read from the world (Stage F1; see
/// `GameSession.selectionText()`); with the network tool (Stage C1), what
/// its taps have picked instead. On a station, a button opens its
/// ridership (Stage C2).
struct InspectorView: View {
    let session: GameSession
    @Environment(GameScreenState.self) private var screen
    @Environment(\.trackUpgradeInFoot) private var trackUpgradeInFoot
    /// Decision 336, later: whether the track card's hint about holding a
    /// line's track has been shown.
    @AppStorage(TrackHoldHint.seenKey) private var trackHoldHintSeen = false
    /// The selection head's width, which puts its buttons under the words
    /// on a narrow card (``SelectionHeadLayout``).
    @State private var headWidth: CGFloat = 0
    /// Decision 512: the train whose row of the train roster is open.
    @State private var rosterTrain: RosterFocus?
    private typealias SignalAdvisor = DegradedSignalSingleTrackAdvisor
    @State private var signalAdvice: (request: SignalAdvisor.Request, value: SignalAdvisor)?

    /// The train the roster opens on.
    private struct RosterFocus: Identifiable {
        let id: TrainID
    }

    var body: some View {
        let request = SignalAdvisor.request(for: session)
        VStack(alignment: .leading, spacing: 8) {
            inspector
            if let request, let signalAdvice, signalAdvice.request == request {
                DegradedSignalCard(advice: signalAdvice.value)
            }
        }
        .themeCard(padding: 10, cornerRadius: 12)
        .task(id: request) {
            guard let request else {
                signalAdvice = nil
                return
            }
            let snapshot = SignalAdvisor.Snapshot(world: session.world)
            let value = await SignalAdvisor.advisory(snapshot, request: request)
            guard !Task.isCancelled else { return }
            signalAdvice = value.map { (request, $0) }
        }
        .fullScreenCover(item: $rosterTrain) { focus in
            TrainRosterView(session: session, focus: focus.id)
                .coversTheMap(session)
        }
    }

    @ViewBuilder
    private var inspector: some View {
        if session.tool == .network {
            networkInspector
        } else if session.tool == .bus, session.busMode == .ferries, session.allowsFerryMode {
            // Decision 585: the ferry mode's instruction takes the card's
            // top, as the cable car mode's does under the network tool.
            ferryInspector
        } else {
            VStack(alignment: .leading, spacing: 8) {
                selectionInspector
                selectionDetails
            }
        }
    }

    /// Decision 184: what a train or the track picked by the select tool
    /// adds: the train's line, load and lateness, the lines along the track,
    /// and a way to each line's details.
    @ViewBuilder
    private var selectionDetails: some View {
        if let train = session.tappedTrainID, let text = session.world.trainInspectionText(of: train, in: session.language) {
            // Decision 223: a train on a trip shows it as a flight card;
            // one without a trip keeps the line of text.
            if let card = session.world.trainCard(of: train, in: session.language) {
                TrainCardView(card: card, language: session.language)
            } else {
                Text(verbatim: text)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("inspector.train.details")
            }
            // Decision 536: on a real line bought, what the train is.
            if let stock = session.world.boughtStockText(of: train, in: session.language) {
                Label(stock, systemImage: "tram.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("train.stock")
            }
            // TestFlight 56.1: a train looked at with no tool had no way to
            // follow it; the train tool's button (`train.follow`) sat behind
            // Build since decision 114. The card's head never scrolls, so
            // the button shows with the line beside it. The train tool has
            // its own button among its options.
            // Decision 648: Follow stands in the card's head now, beside
            // the title, so it never waits below the fold.
            if let line = session.world.assignedLine(of: train) {
                lineButtons([line])
            }
            // Decision 336, later: the train's timetable and the fleet
            // (where trains are sold), not only behind Build → Train.
            // Decision 383: holding, resuming and turning it round too, in
            // rows as wide as the card allows.
            if session.tool == .select {
                ChipFlow(spacing: 6) {
                    chip("calendar.badge.clock", session.language.text("Timetable", "時刻表"), id: "inspector.train.timetable") {
                        session.selectTrain(train)
                        screen.panel = .timetable
                    }
                    chip("list.bullet.rectangle.portrait", session.language.text("Fleet", "車隊總覽"), id: "inspector.train.fleet") {
                        screen.panel = .fleet
                    }
                    ForEach(session.trainCardActions(of: train), id: \.self) { action in
                        chip(Self.systemImage(of: action), action.title(in: session.language), id: "inspector.train.\(action.rawValue)") {
                            session.runTrainCardAction(action, on: train)
                        }
                    }
                    // Decision 512: this train's row of the roster, in one tap,
                    // last, so the chips before it keep their places.
                    chip("chart.bar.doc.horizontal", session.language.text("Roster", "運用表"), id: "inspector.train.roster") {
                        rosterTrain = RosterFocus(id: train)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if session.tool == .select, session.selectedStationID == nil, let edge = session.selectedTrackEdge {
            if let inspection = session.trackInspection(of: edge), !inspection.lines.isEmpty {
                // Decision 383: "Open …" in words, not only by holding the
                // track.
                lineButtons(inspection.lines, opens: true)
                // Decision 336, later: once, that holding the track opens
                // the line (decision 276).
                if TrackHoldHint.shows(lines: inspection.lines, seen: trackHoldHintSeen, tutorialRuns: session.tutorial != nil) {
                    Text(verbatim: TrackHoldHint.text(in: session.language))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("inspector.track.holdHint")
                        .onDisappear { trackHoldHintSeen = true }
                }
            }
            // Decision 247: make it double, or add an X crossover.
            if !trackUpgradeInFoot {
                TrackUpgradeControls(session: session)
            }
            TrackClosureControls(session: session)
        }
    }

    /// The symbol of a train card's action (decision 383), as the train
    /// tool's buttons show them.
    private static func systemImage(of action: TrainCardAction) -> String {
        switch action {
        case .hold: "pause.fill"
        case .resume: "play.fill"
        case .reverse: "arrow.uturn.backward"
        }
    }

    /// A small capsule button of the card, as ``followButton(_:)`` looks.
    private func chip(_ systemImage: String, _ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.bold))
                Text(verbatim: title)
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.chip)
            .foregroundStyle(Theme.textPrimary)
            .clipShape(Capsule())
            .fixedSize()
            .frame(minHeight: Self.chipRow)
        }
        .buttonStyle(Self.chipStyle)
        .accessibilityIdentifier(id)
    }

    /// Follows train `id` with the camera, or stops; looks and acts as the
    /// train tool's follow button (`TrainControls`).
    private func followButton(_ id: TrainID) -> some View {
        let following = session.isFollowing(id)
        let language = session.language
        return Button {
            session.toggleFollowTrain(id)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: following ? "location.fill" : "location")
                    .font(.caption2.weight(.bold))
                Text(verbatim: following ? language.text("Following", "跟隨中") : language.text("Follow", "跟隨"))
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(following ? Theme.primary.opacity(0.14) : Theme.chip)
            .foregroundStyle(following ? Theme.primary : Theme.textPrimary)
            .clipShape(Capsule())
            .fixedSize()
            .frame(minHeight: Self.chipRow)
        }
        .buttonStyle(Self.chipStyle)
        .accessibilityIdentifier("inspector.train.follow")
    }

    /// The card's capsules, about 21 points high, each in a row 38 high and
    /// touched past it by half the 6 between them (decision 1944): 44
    /// points, and wrapped rows' areas meet without sharing any.
    private static let chipRow: CGFloat = 38
    private static let chipStyle = TouchTargetButtonStyle(size: CGSize(width: 44, height: chipRow), reach: 3)

    /// A chip for each of `lines` that opens the line's details; with
    /// `opens`, its name says so in words (decision 383).
    private func lineButtons(_ lines: [LineID], opens: Bool = false) -> some View {
        let codes = LineBadge.codes(for: session.world.lines)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(lines, id: \.self) { id in
                    if let line = session.world.line(id: id) {
                        Button {
                            session.openLine(id)
                            screen.panel = .lines
                        } label: {
                            HStack(spacing: 4) {
                                // Decision 216: the line's badge.
                                LineCodeBadge(code: codes[id] ?? "", color: Palette.lineColor(id, custom: line.color, among: session.world.lines), size: .small)
                                Text(verbatim: opens ? TrackHoldHint.openTitle(line.name, in: session.language) : line.name)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, 8)
                            .frame(minHeight: 30)
                        }
                        .buttonStyle(InspectorButtonStyle())
                        .accessibilityLabel(Text(verbatim: TrackHoldHint.openTitle(line.name, in: session.language)))
                        .accessibilityIdentifier("inspector.line.\(id.rawValue)")
                    }
                }
            }
            // The scroll view takes no touch outside itself: it is as high
            // as its buttons' touch, and laid out as high as they are drawn.
            .padding(.vertical, 3)
        }
        .padding(.vertical, -3)
    }

    private var networkInspector: some View {
        Group {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.primary.opacity(0.14))
                        .frame(width: 30, height: 30)
                    Image(systemName: "pencil.and.ruler.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.primary)
                }
                .accessibilityHidden(true)

                Text(session.networkDraftText())
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    // Not two lines: a start's hint, a platform's place
                    // with its grade warning, and a real map's height and
                    // line took three or four in a phone's card, and lost
                    // their end (TestFlight 54.1).
                    .lineLimit(8)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("inspector.status")
        }
    }

    /// The ferry mode's instruction, or the drawn route's summary or
    /// problem (decision 585).
    private var ferryInspector: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.primary.opacity(0.14))
                    .frame(width: 30, height: 30)
                Image(systemName: "ferry.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.primary)
            }
            .accessibilityHidden(true)

            Text(verbatim: session.ferryDraftText())
                .font(.subheadline)
                .foregroundStyle(session.ferryPreview?.problem == nil ? Theme.textSecondary : Theme.error)
                .lineLimit(8)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ferry.hint")
    }

    /// The selection's mark: track, or a station, train or building.
    private var selectionGlyph: String {
        session.selectedStationID == nil && session.tappedTrainID == nil && session.selectedBuildingID == nil
            && session.selectedTrackEdge != nil ? "point.topleft.down.to.point.bottomright.curvepath" : "tram.fill"
    }

    /// Decision 648: the train the head's Follow button follows.
    private var followableTrain: TrainID? {
        guard let train = session.tappedTrainID,
              SelectionHeadLayout.showsFollow(
                  selectTool: session.tool == .select,
                  trainOnMap: session.world.train(id: train)?.position != nil
              ) else { return nil }
        return train
    }

    private var selectionInspector: some View {
        // On an iPhone held sideways the side panel's card is narrow: the
        // buttons go under the words, so neither is cut short.
        let below = SelectionHeadLayout.buttonsBelow(width: headWidth)
        let layout = below
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            HStack(spacing: 10) {
                if let text = session.selectionText() {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Theme.accent)
                            .frame(width: 30, height: 30)
                        Image(systemName: selectionGlyph)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.onAccent)
                    }
                    .accessibilityHidden(true)

                    Text(verbatim: text)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        // A station's text is at most six short lines (its
                        // waiting list is capped), so it is shown whole; a
                        // phone's card lost the end of the long single line.
                        .lineLimit(session.selectedStation != nil ? nil : session.selectedBuildingID == nil && session.selectedTrackEdge == nil ? 3 : 7)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Theme.panelBorder)
                            .frame(width: 30, height: 30)
                        Image(systemName: "scope")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityHidden(true)

                    Text(verbatim: session.language.text("Tap a station, a train or the track to see it.", "點車站、列車或軌道來查看。"))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("inspector.status")
            if !below {
                Spacer(minLength: 0)
            }
            // Only with a button: an empty row would add its spacing.
            if session.selectedBuildingID != nil || session.selectedStation != nil || followableTrain != nil {
                HStack(spacing: 10) {
                    if let train = followableTrain {
                        followButton(train)
                    }
                    if session.selectedBuildingID != nil {
                        Button {
                            session.sellSelectedBuilding()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "dollarsign.circle.fill")
                                    .font(.caption.weight(.bold))
                                Text("Sell")
                                    .font(.caption.weight(.semibold))
                            }
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 8)
                            .frame(minHeight: 30)
                        }
                        .buttonStyle(InspectorButtonStyle())
                        .accessibilityLabel(Text(verbatim: session.language.text("Sell", "出售")))
                        .accessibilityHint(Text(verbatim: session.language.text("Opens the building tool's sale of this building, with the price it would bring.", "在建築工具開啟這棟建物的出售，並顯示它能賣的價錢。")))
                    }
                    // Decision 696: the railway museum opens its exhibits.
                    if let id = session.selectedBuildingID, session.world.railwayMuseum?.id == id {
                        Button {
                            screen.panel = .museum
                        } label: {
                            HStack(spacing: 4) {
                                MapGlyph.railwayMuseum.image
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 14, height: 14)
                                Text(verbatim: session.language.text("Exhibits…", "館藏…"))
                                    .font(.caption.weight(.semibold))
                            }
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 8)
                            .frame(minHeight: 30)
                        }
                        .buttonStyle(InspectorButtonStyle())
                        .accessibilityLabel(Text(verbatim: session.language.text("Exhibits", "館藏")))
                        .accessibilityHint(Text(verbatim: session.language.text("Opens the museum's exhibits, one type of train at a time.", "打開博物館的館藏，一種列車一種列車地看。")))
                        .accessibilityIdentifier("inspector.museum")
                    }
                    if session.selectedStation != nil {
                        Button {
                            // The tutorial's ridership step: at the riders it speaks of.
                            screen.stationFocus = StationPanelGroup.opening(for: session.tutorial?.step)
                            screen.panel = .station
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "person.2.fill")
                                    .font(.caption.weight(.bold))
                                // Decision 336: named for the panel it opens.
                                Text("Station…")
                                    .font(.caption.weight(.semibold))
                            }
                            // The words give way, never the button's name.
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 8)
                            .frame(minHeight: 30)
                        }
                        .buttonStyle(InspectorButtonStyle(isActive: screen.panel == .station))
                        .accessibilityLabel(Text(verbatim: session.language.text("Station…", "車站…")))
                        .accessibilityHint(Text(verbatim: session.language.text("Opens the station panel: its platforms, shops, transfers, riders, depot and more.", "打開車站面板：月台、商店、轉乘、客源、機廠等。")))
                        .accessibilityIdentifier("inspector.ridership")
                        // Decision 188: the tutorial's ridership step points at it.
                        .tutorialTarget(.ridership)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { headWidth = $0 }
    }
}

/// Decision 1635. Keep the selection's actions above the collapsed advice.
private struct DegradedSignalCard: View {
    let advice: DegradedSignalSingleTrackAdvisor

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: advice.section)
                    .accessibilityIdentifier("inspector.degradedSignal.section")
                estimate(advice.current)
                if !advice.comparisons.isEmpty {
                    Divider()
                    Text(verbatim: advice.comparisonTitle)
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.textPrimary)
                    ForEach(advice.comparisons) { row in
                        estimate(row)
                    }
                }
                Divider()
                Text(verbatim: advice.token)
                    .accessibilityIdentifier("inspector.degradedSignal.token")
                Text(verbatim: advice.bus)
                    .accessibilityIdentifier("inspector.degradedSignal.bus")
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        } label: {
            Text(verbatim: advice.title)
                .font(.footnote.bold())
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .tint(Theme.primary)
        .accessibilityIdentifier("inspector.degradedSignal")
    }

    private func estimate(_ row: DegradedSignalSingleTrackAdvisor.Estimate) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: row.title)
                .bold()
                .foregroundStyle(Theme.textPrimary)
            Text(verbatim: row.metrics)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("inspector.degradedSignal.\(row.id)")
    }
}

/// The train card's trip (ARCHITECTURE decision 223, option A "航班條",
/// `docs/art/airline-ui-borrow-2026-10-14/`): first and last stops large
/// at either end with their times, the timetable's arrival struck through
/// beside the expected one when late; a bar with the train on it and the
/// distance left; when it left and when it gets in; and its speed, next
/// stop and load. ``TrainCard`` works it out from the world.
struct TrainCardView: View {
    let card: TrainCard
    let language: DisplayLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(verbatim: language.text("This trip", "本趟"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 4)
                TrainStatusCapsule(card: card, language: language)
            }
            if let turnedBack = card.turnedBackText(in: language) {
                Text(verbatim: turnedBack)
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: card.origin)
                        .font(.title3.weight(.heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    HStack(spacing: 3) {
                        Text(verbatim: card.departure.clockText).fontWeight(.bold)
                        Text(verbatim: language.text("dep", "發"))
                    }
                    .font(.caption2.monospacedDigit())
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(verbatim: card.terminus)
                        .font(.title3.weight(.heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    HStack(spacing: 3) {
                        LateTimeText(scheduled: card.arrival.clockText, expected: card.isLate ? card.expectedArrival.clockText : nil)
                        Text(verbatim: language.text("arr", "到"))
                    }
                    .font(.caption2.monospacedDigit())
                }
            }
            .foregroundStyle(Theme.textPrimary)
            TrainTripProgressBar(progress: card.progress)
            Text(verbatim: card.remainingText(in: language))
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
            HStack {
                Text(verbatim: card.departureText(in: language))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 4)
                Text(verbatim: card.arrivalText(in: language))
                    .fontWeight(.semibold)
                    .foregroundStyle(card.isLate ? Theme.warning : Theme.textPrimary)
            }
            .font(.caption2.monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            HStack(spacing: 6) {
                stat(language.text("Speed", "時速"), "\(card.speed) km/h")
                stat(language.text("Next stop", "下一站"), card.nextStopText(in: language))
                if let load = card.load {
                    stat(load.titleText(in: language), "\(load.percentage)%", fill: Double(min(load.percentage, 100)) / 100)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("inspector.train.card")
    }

    /// One of the three figures: its name small, its value bold, on a chip;
    /// with `fill`, a load bar under it.
    private func stat(_ title: String, _ value: String, fill: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: title)
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(verbatim: value)
                .font(.footnote.weight(.bold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let fill {
                MeterBar(fraction: CGFloat(fill), fill: Palette.ink, track: Theme.chip)
                    .frame(height: 4)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// A trip's bar (decision 223): a `chip` groove filled in `primary` up to
/// how far the train has gone, with the map's train (``MapGlyph/train``)
/// on a warm station disc at its head.
struct TrainTripProgressBar: View {
    let progress: Double
    var height: CGFloat = 8
    var marker: CGFloat = 22

    var body: some View {
        let progress = progress
        let height = height
        let marker = marker
        // A sendable closure, not main-actor code (CRASHSWEEP): the follow
        // bar stands in a ViewThatFits, whose layouts SwiftUI's
        // asynchronous renderer may measure off the main thread (CRASH101).
        GeometryReader { @Sendable proxy in
            TrainTripProgressTrack(width: proxy.size.width, progress: progress, height: height, marker: marker)
        }
        .frame(height: marker)
        .accessibilityHidden(true)
    }
}

/// ``TrainTripProgressBar`` drawn at the width it was given.
private struct TrainTripProgressTrack: View {
    let width: CGFloat
    let progress: Double
    let height: CGFloat
    let marker: CGFloat

    var body: some View {
        let head = width * min(1, max(0, progress))
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.chip).frame(height: height)
            Capsule().fill(Theme.primary).frame(width: max(height, head), height: height)
            MapGlyph.train.image
                .resizable()
                .scaledToFit()
                .frame(width: marker * 0.68, height: marker * 0.68)
                .foregroundStyle(Palette.stationSymbol)
                .frame(width: marker, height: marker)
                .background(Palette.station, in: Circle())
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 1.5))
                .offset(x: min(max(0, head - marker / 2), max(0, width - marker)))
        }
        .frame(height: marker)
    }
}

/// A time that may have moved (decision 223): on time, the time alone;
/// late, the timetable's struck through in `textSecondary` and the
/// expected one bold in `warning`.
struct LateTimeText: View {
    let scheduled: String
    let expected: String?

    var body: some View {
        if let expected {
            HStack(spacing: 3) {
                Text(verbatim: scheduled)
                    .strikethrough(true, color: Theme.textSecondary)
                    .foregroundStyle(Theme.textSecondary)
                Text(verbatim: expected)
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.warning)
            }
        } else {
            Text(verbatim: scheduled).fontWeight(.bold)
        }
    }
}

/// The status capsule of the train card, the follow bar and the station's
/// board (decision 223): an icon and words on a solid colour, so a late
/// train never shows by colour alone (`success` and `warning` are nearly
/// the same grey, `docs/UI_THEME.md`).
struct TrainStatusCapsule: View {
    enum Kind {
        case onTime, late, lateBehind, boarding, neutral
    }

    let text: String
    let kind: Kind
    /// The icon alone, where the words do not fit (the station's board on
    /// a narrow card); VoiceOver still reads the words.
    var symbolOnly = false
    /// Decision 1258: the palette's status pairs (``AlongTheme``).
    @Environment(\.alongTheme) private var theme

    init(text: String, kind: Kind) {
        self.text = text
        self.kind = kind
    }

    init(card: TrainCard, language: DisplayLanguage) {
        self.text = card.statusText(in: language)
        self.kind = card.showsPunctuality ? (card.isLate ? .late : .onTime) : .neutral
    }

    init(row: DepartureBoard.Row, language: DisplayLanguage, symbolOnly: Bool = false) {
        self.text = row.status.text(in: language)
        self.symbolOnly = symbolOnly
        switch row.status {
        case .boarding: self.kind = .boarding
        case .passes: self.kind = .neutral
        case .onTime: self.kind = .onTime
        case .late: self.kind = .late
        case .lateBehind: self.kind = .lateBehind
        }
    }

    var body: some View {
        if symbolOnly {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(fill, in: Capsule())
                    .foregroundStyle(foreground)
                    .fixedSize()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: text))
            }
        } else {
            HStack(spacing: 3) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 9, weight: .bold))
                        .accessibilityHidden(true)
                }
                Text(verbatim: text)
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
            }
            .padding(.leading, symbol == nil ? 7 : 5)
            .padding(.trailing, 7)
            .padding(.vertical, 2)
            .background(fill, in: Capsule())
            .foregroundStyle(foreground)
            .fixedSize()
        }
    }

    private var symbol: String? {
        switch kind {
        case .onTime: "checkmark"
        case .late: "clock"
        case .lateBehind: "arrow.down.to.line"
        case .boarding, .neutral: nil
        }
    }

    /// Decision 1258: each status's tinted ground under its own colour,
    /// as ``AlongStatusBadge`` (AA in light and dark); a train boarding in
    /// the railway teal, as the palette's selected state.
    private var fill: Color {
        switch kind {
        case .onTime: theme.colors.statusGreenBg
        case .late, .lateBehind: theme.colors.statusOrangeBg
        case .boarding: theme.colors.accentTeal
        case .neutral: Theme.chip
        }
    }

    private var foreground: Color {
        switch kind {
        case .onTime: theme.colors.statusGreen
        case .late, .lateBehind: theme.colors.statusOrange
        case .boarding: theme.colors.onAccentTeal
        case .neutral: Theme.textSecondary
        }
    }
}

/// The picked track's upgrades (ARCHITECTURE decision 247): "Make double
/// track" on single track, with the side the second track goes and how far
/// it runs, and "Add X crossover" on double track. The map's ✓ beside the
/// track shows the price and builds it (`MapBuildConfirm`).
struct TrackUpgradeControls: View {
    @Bindable var session: GameSession

    /// Whether there is an upgrade to show on the picked track.
    static func shows(_ session: GameSession) -> Bool {
        guard session.tool == .select, session.selectedStationID == nil, session.tappedTrainID == nil,
              session.selectedTrackEdge != nil else { return false }
        return switch session.trackUpgrade {
        case .doubleTrack?: true
        case .scissors?: false
        case nil: session.canDoubleSelectedTrack || session.canAddScissorsOnSelectedTrack
        }
    }

    var body: some View {
        let language = session.language
        switch session.trackUpgrade {
        case .doubleTrack?:
            VStack(alignment: .leading, spacing: 6) {
                Picker(selection: $session.trackUpgradeSide) {
                    ForEach(PlatformTrackSide.allCases, id: \.self) { side in
                        Text(verbatim: session.trackUpgradeSideText(side)).tag(side)
                    }
                } label: {
                    Text(verbatim: language.text("Second track", "第二條軌道"))
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("inspector.track.doubleSide")
                Picker(selection: $session.trackUpgradeWholeRun) {
                    Text(verbatim: language.text("To the switches", "到兩端道岔")).tag(true)
                    Text(verbatim: language.text("This piece only", "只有這一段")).tag(false)
                } label: {
                    Text(verbatim: language.text("How far", "範圍"))
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("inspector.track.doubleRun")
            }
            .font(.footnote)
        case .scissors?:
            EmptyView()
        case nil:
            if session.canDoubleSelectedTrack {
                TrackCardButton(title: language.text("Make double track", "升級為複線"), systemImage: "equal", id: "inspector.track.double") {
                    session.beginTrackUpgrade(.doubleTrack)
                }
                // Decision 376: lesson 5's guide.
                .tutorialTarget(.doubleTrack)
            } else if session.canAddScissorsOnSelectedTrack {
                TrackCardButton(title: language.text("Add X crossover", "加 X 渡線"), systemImage: "xmark", id: "inspector.track.scissors") {
                    session.beginTrackUpgrade(.scissors)
                }
            }
        }
    }
}

/// Closing the picked track to trains and opening it again (decision 716),
/// under its upgrades; not while an upgrade is drafted.
private struct TrackClosureControls: View {
    let session: GameSession

    var body: some View {
        let language = session.language
        // Decision 716: closed to trains, being closed, or open again.
        if session.trackUpgrade == nil, session.canCloseSelectedTrack, let edge = session.selectedTrackEdge {
            let closure = session.selectedTrackClosure
            // Decision 1097: preview or inspect passenger and detour impact of this track closure.
            TrackClosureImpactCard(session: session, edge: edge, closure: closure)
            if closure != .open {
                Label {
                    Text(verbatim: closure == .closed
                        ? language.text("Closed to trains", "已封閉，列車不能通過")
                        : language.text("Closing once trains have passed", "列車通過後封閉"))
                } icon: {
                    Image(systemName: closure == .closed ? "nosign" : "hourglass").accessibilityHidden(true)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier(closure == .closed ? "inspector.track.closedNote" : "inspector.track.closingNote")
            }
            switch closure {
            case .open:
                TrackCardButton(title: language.text("Close track", "封閉軌道"), systemImage: "nosign", id: "inspector.track.close") {
                    session.toggleSelectedTrackClosure()
                }
            case .closing:
                TrackCardButton(title: language.text("Cancel closing", "取消封閉"), systemImage: "arrow.uturn.backward.circle", id: "inspector.track.cancelClosing") {
                    session.toggleSelectedTrackClosure()
                }
            case .closed:
                TrackCardButton(title: language.text("Open track", "開放軌道"), systemImage: "checkmark.circle", id: "inspector.track.open") {
                    session.toggleSelectedTrackClosure()
                }
            }
        }
    }
}

/// Decision 1944: the inspector's outlined buttons: ``ThemeSelectableButtonStyle``'s
/// look, 38 points high, touched over 44; the 3 more above and below are in
/// the 8 between the card's rows. Written out, as a style made inside
/// another's body does not read Reduce Motion.
private struct InspectorButtonStyle: ButtonStyle {
    var isActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .padding(.vertical, 4)
            .foregroundStyle(isActive ? Theme.onPrimary : Theme.textPrimary)
            .background(isActive ? Theme.primary : Color.clear, in: shape)
            .overlay(shape.strokeBorder(isActive ? Color.clear : Theme.panelBorder, lineWidth: 1))
            // Decision 253: with Reduce Motion it only dims.
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: configuration.isPressed)
            .touchTarget(around: CGSize(width: 44, height: 38), reach: 3)
            .pressSound(.uiToggle, isPressed: configuration.isPressed)
    }
}

/// A button of the track card. At a large text size its words take as many
/// lines as they need, the button growing with them (decision 1904: a
/// fixed height cut them off).
private struct TrackCardButton: View {
    let title: String
    let systemImage: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.bold))
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.caption.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 30)
        }
        .buttonStyle(InspectorButtonStyle())
        .accessibilityIdentifier(id)
    }
}

/// Decision 1097: compact passenger, detour, and cross-line impact preview shown
/// inline inside the track inspector whenever track closure is available.
private struct TrackClosureImpactCard: View {
    let session: GameSession
    let edge: TrackEdgeID
    let closure: TrackClosureState

    private struct CacheKey: Equatable {
        let revision: Int
        let edge: TrackEdgeID
        let closure: TrackClosureState
        let keepsPassengerPlan: Bool
    }

    @MainActor
    private final class ImpactCache {
        var key: CacheKey?
        var impact: TrackClosureImpact?

        func value(for key: CacheKey, compute: () -> TrackClosureImpact?) -> TrackClosureImpact? {
            if self.key == key { return impact }
            let computed = compute()
            self.key = key
            self.impact = computed
            return computed
        }
    }

    @State private var cache = ImpactCache()

    var body: some View {
        let key = CacheKey(
            revision: session.commandRevision,
            edge: edge,
            closure: closure,
            keepsPassengerPlan: session.world.keepsPassengerPlan
        )
        if let impact = cache.value(for: key, compute: { session.selectedTrackClosureImpact }) {
            let language = session.language
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(verbatim: impact.severity.badgeText(in: language))
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badgeBackground(impact.severity))
                        .foregroundStyle(badgeForeground(impact.severity))
                        .clipShape(Capsule())
                        .accessibilityIdentifier("inspector.track.closureImpact.severity")

                    if let metrics = impact.metricsSummary(in: language) {
                        Text(verbatim: metrics)
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 0)
                }

                Text(verbatim: impact.headline(in: language))
                    .font(.caption)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                if let detour = impact.detourAdvice(in: language), !impact.affectedLines.isEmpty {
                    Label {
                        Text(verbatim: detour)
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: impact.detourAvailable ? "arrow.triangle.branch" : "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(impact.detourAvailable ? Theme.primary : Theme.error)
                            .accessibilityHidden(true)
                    }
                }

                if let cross = impact.crossLineSummary(in: language) {
                    Label {
                        Text(verbatim: cross)
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.caption2)
                            .foregroundStyle(impact.crossLineImpacts.contains(where: \.isStranded) ? Theme.error : Theme.warning)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.chip)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: impact.summary(in: language)))
            .accessibilityIdentifier("inspector.track.closureImpact")
        }
    }

    private func badgeBackground(_ severity: TrackClosureImpact.Severity) -> Color {
        switch severity {
        case .low: Theme.success
        case .moderate: Theme.warning
        case .high: Theme.error
        }
    }

    private func badgeForeground(_ severity: TrackClosureImpact.Severity) -> Color {
        switch severity {
        case .low, .moderate: Theme.onPrimary
        case .high: Theme.onError
        }
    }
}
