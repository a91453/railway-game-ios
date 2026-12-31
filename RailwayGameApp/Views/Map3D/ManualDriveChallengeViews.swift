import GameCore
import GamePresentation
import SwiftUI

// Decision 1915: the trip challenge's screens over the 3D map: the way in
// while the player drives by hand, the list of trips and what one asks for,
// the figures on the way, and the card at the end. What they say and when
// they come up is ``ManualDriveChallengeUIState``'s, in GamePresentation.

// MARK: - The way in

/// Under the driving card while the train waits to leave, when there is
/// time to read. The same is always in the driving card's menu.
struct ManualDriveChallengeEntry: View {
    let session: GameSession
    let language: DisplayLanguage

    var body: some View {
        if session.manualDrivePhase == .waiting, session.manualDriveChallenge == nil {
            Button {
                session.openManualDriveChallenges()
            } label: {
                Label {
                    Text(verbatim: ManualDriveChallengeUIState.title(in: language))
                } icon: {
                    Image(systemName: "flag.checkered")
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .glassBackground(in: Capsule(), interactive: true)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.top, 6)
            .accessibilityHint(Text(verbatim: ManualDriveChallengeUIState.hint(in: language)))
            .accessibilityIdentifier("map3D.challenge.open")
        }
    }
}

// MARK: - On the way

/// In the driving card's figures' place on a trip: which stop, how far, how
/// long is left, and the limit, or how near the stopping point is. No higher
/// than the figures it stands for, so the track ahead stays clear.
struct ManualDriveChallengeFigures: View {
    let session: GameSession
    let language: DisplayLanguage
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        // The largest sizes put the figures one under another; a phone on
        // its side has no height for that, so its text stops growing first.
        let most: DynamicTypeSize = verticalSizeClass == .compact ? .xxLarge : .accessibility2
        ZStack(alignment: .leading) {
            if let hud = session.manualDriveChallengeHUD {
                VStack(alignment: .leading, spacing: 1) {
                    if typeSize.isAccessibilitySize, verticalSizeClass != .compact {
                        place(hud, lines: 2)
                        distance(hud)
                        time(hud)
                        mark(hud)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            place(hud, lines: 1)
                            Spacer(minLength: 6)
                            distance(hud)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            time(hud)
                            Spacer(minLength: 6)
                            mark(hud)
                        }
                    }
                    if let last = hud.lastText(in: language) {
                        Text(verbatim: last)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                }
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: hud.label(in: language)))
                .accessibilityIdentifier("map3D.challenge.figures")
                .hudFrameMark("map3D.challenge.figures")
                // Each stop made is felt; the last one as any result is.
                .sensoryFeedback(trigger: hud.last) { _, last in
                    last.map { $0.isMissed ? SensoryFeedback.error : SensoryFeedback.success }
                }
            }
        }
        .dynamicTypeSize(...most)
    }

    private func place(_ hud: ManualDriveChallengeHUD, lines: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: hud.numberText)
                .font(.caption.weight(.heavy))
                .foregroundStyle(Theme.onPrimary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Theme.primary, in: Capsule())
                .fixedSize()
            Text(verbatim: hud.station ?? "")
                .font(.headline.weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(lines)
                .minimumScaleFactor(0.75)
        }
    }

    @ViewBuilder private func distance(_ hud: ManualDriveChallengeHUD) -> some View {
        if let distance = hud.distanceText(in: language) {
            Text(verbatim: distance)
                .font(.headline.weight(.heavy))
                .foregroundStyle(hud.zone == .exact ? Theme.success : Theme.textPrimary)
                .fixedSize()
        }
    }

    private func time(_ hud: ManualDriveChallengeHUD) -> some View {
        Text(verbatim: hud.timeText(in: language))
            .font(.caption.weight(.bold))
            .foregroundStyle(hud.isLate ? Theme.warning : hud.isDriving ? Theme.success : Theme.textSecondary)
            .lineLimit(1)
            .fixedSize()
    }

    /// The limit, and at the stopping point how near it is in its place:
    /// each with a sign, not told by its colour alone.
    @ViewBuilder private func mark(_ hud: ManualDriveChallengeHUD) -> some View {
        if let zone = hud.zoneText(in: language) {
            sign(zone, symbol: hud.zone == .exact ? "checkmark.circle.fill" : "scope",
                 colour: hud.zone == .exact ? Theme.success : Theme.textPrimary)
        } else if let limit = hud.limitText(in: language) {
            sign(limit, symbol: hud.isOverspeed ? "exclamationmark.triangle.fill" : "gauge.with.needle",
                 colour: hud.isOverspeed ? Theme.error : Theme.textSecondary)
        }
    }

    private func sign(_ text: String, symbol: String, colour: Color) -> some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: symbol)
        }
        .labelStyle(.titleAndIcon)
        .font(.caption.weight(.bold))
        .foregroundStyle(colour)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// At the last stop, in the result card's place while the train is looked
/// at: how it was made, and the way to the trip's card, which comes up by
/// itself after a moment.
struct ManualDriveChallengeArrival: View {
    let session: GameSession

    var body: some View {
        let language = session.language
        if let card = session.manualDriveChallenge?.card {
            VStack(alignment: .leading, spacing: 8) {
                if let last = card.rows.last {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: last.station)
                            .font(.headline)
                            .foregroundStyle(Theme.textPrimary)
                        Text(verbatim: last.resultText(in: language))
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
                Button {
                    session.showManualDriveChallengeCard()
                } label: {
                    Text(verbatim: language.text("See the Trip Report", "看成績單"))
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(ThemeProminentButtonStyle())
                .accessibilityIdentifier("map3D.challenge.report")
            }
            .padding(12)
            .frame(maxWidth: 340)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .hudFrameMark("map3D.challenge.arrival")
            .task {
                try? await Task.sleep(for: .seconds(ManualDriveChallengeUIState.lookSeconds))
                if !Task.isCancelled { session.showManualDriveChallengeCard() }
            }
        }
    }
}

// MARK: - The sheets

/// The list of trips, the card at the end, and the question before a trip
/// is given up. On the 3D map's screen, so that they stay up when the drive
/// under them ends.
struct ManualDriveChallengeSheets: ViewModifier {
    let session: GameSession

    func body(content: Content) -> some View {
        let session = session
        let language = session.language
        content
            .sheet(item: Binding(
                get: { session.manualDriveChallenge?.sheet },
                set: { if $0 == nil { session.closeManualDriveChallenges() } }
            )) { sheet in
                switch sheet {
                case .trips:
                    ManualDriveChallengeTrips(session: session)
                case .card:
                    ManualDriveChallengeReport(session: session)
                }
            }
            .alert(
                Text(verbatim: language.text("Give up this challenge?", "要放棄這趟挑戰嗎？")),
                isPresented: Binding(
                    get: { session.manualDriveChallenge?.asksToGiveUp ?? false },
                    set: { if !$0 { session.keepManualDriveChallenge() } }
                )
            ) {
                Button(role: .cancel) {
                    session.keepManualDriveChallenge()
                } label: {
                    Text(verbatim: language.text("Keep Driving", "繼續挑戰"))
                }
                Button(role: .destructive) {
                    session.giveUpManualDriveChallenge()
                } label: {
                    Text(verbatim: language.text("Give Up the Challenge", "放棄挑戰"))
                }
            } message: {
                Text(verbatim: language.text("There is no grade, but you keep the train and can drive on.", "這趟不會有評級，列車還在你手上，可以繼續開。"))
            }
    }
}

/// The trips that can be driven now; one chosen shows what it asks for.
private struct ManualDriveChallengeTrips: View {
    let session: GameSession
    /// As it last was while choosing: still shown as the sheet slides away.
    @State private var shown: ManualDriveChallengeUIState?

    init(session: GameSession) {
        self.session = session
        _shown = State(initialValue: session.manualDriveChallenge)
    }

    var body: some View {
        let language = session.language
        let offers = shown?.offers ?? []
        NavigationStack {
            List {
                Section {
                    Picker(selection: Binding(
                        get: { shown?.length ?? .short },
                        set: { session.setManualDriveChallengeLength($0) }
                    )) {
                        ForEach(ManualDriveChallengeLength.allCases, id: \.self) { length in
                            Text(verbatim: length.text(in: language))
                        }
                    } label: {
                        Text(verbatim: language.text("Length", "長度"))
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("map3D.challenge.length")
                } footer: {
                    Text(verbatim: ManualDriveChallengeUIState.hint(in: language))
                }
                if offers.isEmpty {
                    ContentUnavailableView {
                        Label {
                            Text(verbatim: ManualDriveChallengeUIState.emptyTitle(in: language))
                        } icon: {
                            Image(systemName: "tram")
                        }
                    } description: {
                        Text(verbatim: ManualDriveChallengeUIState.emptyText(in: language))
                    }
                    .accessibilityIdentifier("map3D.challenge.empty")
                } else {
                    Section {
                        ForEach(offers) { offer in
                            NavigationLink(value: offer) {
                                ManualDriveChallengeTripRow(session: session, offer: offer)
                            }
                            .accessibilityIdentifier("map3D.challenge.trip.\(offer.isFollowed ? "own" : "other")")
                        }
                    }
                }
            }
            .navigationTitle(Text(verbatim: ManualDriveChallengeUIState.title(in: language)))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ManualDriveChallengeOffer.self) { offer in
                ManualDriveChallengeBriefing(session: session, offer: offer)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        session.closeManualDriveChallenges()
                    } label: {
                        Text(verbatim: language.text("Cancel", "取消"))
                    }
                    .accessibilityIdentifier("map3D.challenge.cancel")
                }
            }
        }
        .onChange(of: session.manualDriveChallenge) { _, state in
            if state?.sheet == .trips { shown = state }
        }
        .gameSheetDetents()
    }
}

private struct ManualDriveChallengeTripRow: View {
    let session: GameSession
    let offer: ManualDriveChallengeOffer

    var body: some View {
        let language = session.language
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                ManualDriveChallengeLineBadge(session: session, line: offer.line)
                Text(verbatim: offer.routeText)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: [offer.stopsText(in: language), offer.distanceText, offer.durationText(in: language)].joined(separator: " · "))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
            Text(verbatim: offer.startText(in: language))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            Text(verbatim: offer.bestText(in: language))
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(offer.best == nil ? Theme.textSecondary : Theme.primary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct ManualDriveChallengeLineBadge: View {
    let session: GameSession
    let line: LineID?

    var body: some View {
        if let line {
            LineCodeBadge(code: LineBadge.codes(for: session.map3DWorld.lines)[line] ?? "",
                          color: Palette.lineColor(line, custom: session.map3DWorld.line(id: line)?.color), size: .small)
        }
    }
}

/// What a trip asks for, and the button that starts it.
private struct ManualDriveChallengeBriefing: View {
    let session: GameSession
    let offer: ManualDriveChallengeOffer
    /// Decision 710: the player's own choice, the same as the menu's.
    @AppStorage(ManualDrive.StopAssist.key) private var assist = ManualDrive.StopAssist.isOnByDefault

    var body: some View {
        let language = session.language
        List {
            Section {
                fact(language.text("Train", "列車"), offer.trainName)
                fact(language.text("Start", "起點"), offer.startText(in: language))
                fact(language.text("Stops", "停靠"), "\(offer.stopsText(in: language))\n\(offer.stops.joined(separator: " → "))")
                fact(language.text("Distance", "距離"), "\(offer.distanceText) · \(offer.durationText(in: language))")
                fact(language.text("Punctuality goal", "準點目標"), offer.targetText(in: language))
                fact(language.text("Your best", "歷史最佳"), offer.bestText(in: language))
            } header: {
                Text(verbatim: offer.routeText)
            }
            Section {
                Toggle(isOn: $assist) {
                    Text(verbatim: ManualDrive.StopAssist.title(in: language))
                }
                .accessibilityIdentifier("map3D.challenge.assist")
            } footer: {
                Text(verbatim: ManualDriveChallengeCard.assistNote(in: language))
            }
        }
        .navigationTitle(Text(verbatim: language.text("Trip Briefing", "行前簡報")))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                session.startManualDriveChallenge(offer, assist: assist)
            } label: {
                Text(verbatim: language.text("Start the Challenge", "開始挑戰"))
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(ThemeProminentButtonStyle())
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .accessibilityIdentifier("map3D.challenge.start")
        }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            Text(verbatim: value)
                .font(.body)
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The trip's card: its grade and score, what was taken off, and every stop.
private struct ManualDriveChallengeReport: View {
    let session: GameSession
    /// Still shown as the sheet slides away, when the session has let it go.
    @State private var card: ManualDriveChallengeCard?
    @AppStorage(ManualDrive.StopAssist.key) private var assist = ManualDrive.StopAssist.isOnByDefault
    @Environment(\.dynamicTypeSize) private var typeSize

    init(session: GameSession) {
        self.session = session
        _card = State(initialValue: session.manualDriveChallenge?.card)
    }

    var body: some View {
        let language = session.language
        NavigationStack {
            List {
                if let card {
                    Section {
                        ManualDriveChallengeGrade(session: session, card: card)
                    }
                    Section {
                        Label {
                            Text(verbatim: card.punctualityText(in: language))
                        } icon: {
                            Image(systemName: "clock")
                        }
                        if let accuracy = card.accuracyText(in: language) {
                            Label {
                                Text(verbatim: accuracy)
                            } icon: {
                                Image(systemName: "scope")
                            }
                        }
                        ForEach(ManualDriveChallengeCard.Loss.allCases, id: \.self) { loss in
                            LabeledContent {
                                Text(verbatim: card.loss(loss) == 0 ? "0" : "−\(card.loss(loss))")
                                    .foregroundStyle(card.loss(loss) == 0 ? Theme.textSecondary : Theme.error)
                            } label: {
                                Text(verbatim: loss.text(in: language))
                            }
                        }
                    } header: {
                        Text(verbatim: language.text("Whole Trip", "整趟"))
                    }
                    .monospacedDigit()
                    Section {
                        ForEach(card.rows) { row in
                            ManualDriveChallengeStopRow(row: row, language: language)
                        }
                    } header: {
                        Text(verbatim: language.text("Stop by Stop", "逐站"))
                    }
                }
            }
            .navigationTitle(Text(verbatim: card?.title(in: language) ?? ""))
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) { actions(language: language) }
        }
        .gameSheetDetents()
        // Its two buttons say where to go on to.
        .interactiveDismissDisabled()
    }

    private func actions(language: DisplayLanguage) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button {
                session.leaveManualDriveChallengeCard()
            } label: {
                Text(verbatim: language.text("Back to Free Driving", "返回自由駕駛"))
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(ThemeSelectableButtonStyle(isActive: false))
            .accessibilityIdentifier("map3D.challenge.leave")
            Button {
                session.repeatManualDriveChallenge(assist: assist)
            } label: {
                Text(verbatim: language.text("Drive Another Trip", "再跑一趟"))
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(ThemeProminentButtonStyle())
            .accessibilityHint(Text(verbatim: language.text("Starts this train's next trip.", "從這列車的下一趟開始。")))
            .accessibilityIdentifier("map3D.challenge.again")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

private struct ManualDriveChallengeGrade: View {
    let session: GameSession
    let card: ManualDriveChallengeCard
    @ScaledMetric(relativeTo: .largeTitle) private var side: CGFloat = 64

    var body: some View {
        let language = session.language
        HStack(alignment: .center, spacing: 14) {
            if let grade = card.grade {
                Text(verbatim: grade.rawValue)
                    .font(.largeTitle.weight(.heavy))
                    .foregroundStyle(grade == .s ? Theme.onAccent : grade == .a ? Theme.onPrimary : Theme.textPrimary)
                    .frame(width: side, height: side)
                    .background(grade == .s ? Theme.accent : grade == .a ? Theme.primary : Theme.chip,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel(Text(verbatim: language.text("Grade \(grade.rawValue)", "評級 \(grade.rawValue)")))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: ManualDrive.marksText(card.score, in: language))
                    .font(.title2.weight(.heavy))
                    .monospacedDigit()
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    ManualDriveChallengeLineBadge(session: session, line: card.line)
                    Text(verbatim: card.route)
                        .font(.subheadline.weight(.semibold))
                }
                if card.isBest {
                    Label {
                        Text(verbatim: language.text("Your best on this trip", "這趟的個人最佳"))
                    } icon: {
                        Image(systemName: "star.fill")
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.primary)
                }
                Text(verbatim: card.notes(in: language).joined(separator: "\n"))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            .foregroundStyle(Theme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("map3D.challenge.grade")
    }
}

private struct ManualDriveChallengeStopRow: View {
    let row: ManualDriveChallengeCard.Row
    let language: DisplayLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: row.station)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(verbatim: row.resultText(in: language))
                .font(.subheadline)
                .foregroundStyle(row.stop.isMissed ? Theme.error : Theme.textPrimary)
            if let loss = row.lossText(in: language) {
                Text(verbatim: loss)
                    .font(.footnote)
                    .foregroundStyle(Theme.warning)
            }
        }
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
