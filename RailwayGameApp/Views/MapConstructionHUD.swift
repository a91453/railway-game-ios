import GameCore
import GamePresentation
import SwiftUI

/// Floating HUD displaying dimensions, costs, and feedback for the current track preview.
///
/// Ported from the owner's `Ci/` build mode HUD (`.place-distance-hud` and `.metro-cost-preview-pill`).
/// Only reads fields directly provided by `NetworkPreview`: length, start/end height, cost, and problem.
struct MapConstructionHUD: View {
    let preview: NetworkPreview
    let language: DisplayLanguage
    /// Decision 646: the end's height as the build card holds it; the
    /// height cell is slid up and down (held first, so the map still
    /// pans) while it is not `nil`.
    var heights: NetworkHeightCard?
    /// Raises the end by whole metres once the finger lets go.
    var onRaise: (Int) -> Void = { _ in }
    /// Whether a tutorial runs: the line about the height cell
    /// (``HeightSlideHint``) keeps out of its way.
    var tutorialRuns = false
    /// Decision 800: whether the map's ✕ ✓ card says why the stretch is
    /// refused, beside its ✓. Decision 803: this row never says it in
    /// words; while the card is away (a finger still draws) a warning
    /// sign stands for it (``BuildConfirmLayout/hudMark(refused:pillSaysProblem:joins:)``).
    var pillSaysProblem = false

    /// The metres the finger has slid while held, not yet applied, and
    /// whether it holds the cell: gesture state, so a cancelled hold
    /// (which never ends) goes back to nothing (review L14-2).
    @GestureState private var hold = TrackHeightDrag.Hold.idle
    @State private var showsStepper = false
    /// The line about the height cell is done with (``HeightSlideHint``):
    /// kept on the device, not in the save.
    @AppStorage(HeightSlideHint.seenKey) private var heightHintSeen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Decision 1261: the row's colours (``AlongTheme``): teal marks,
    /// the warning in the status orange, figures in tabular digits.
    @Environment(\.alongTheme) private var theme

    private var showsHeightHint: Bool {
        HeightSlideHint.shows(seen: heightHintSeen, card: heights, tutorialRuns: tutorialRuns)
    }

    var body: some View {
        panel
            // The panel gives way to the line about the height cell
            // (``MotionRule/change``).
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: showsHeightHint)
    }

    /// Raises the end, and with a real change the player has used the
    /// cell: the line about it never comes again.
    private func raise(_ steps: Int) {
        onRaise(steps)
        if HeightSlideHint.isUse(raisingBy: steps) { heightHintSeen = true }
    }

    /// The one-time line about the height cell (``HeightSlideHint``): the
    /// cell's own arrows, what holding and sliding it does, and a ✕. Only
    /// the ✕ takes touches; the rest lets them through to the map, as the
    /// HUD. Decision 803: under the row on the first stretch alone; once
    /// it has left the screen it is done with, and takes no room again.
    private var heightHint: some View {
        HStack(spacing: 6) {
            VStack(spacing: 0) {
                Image(systemName: "chevron.up").font(.system(size: 8, weight: .bold))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(theme.colors.accentTeal)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            Text(verbatim: HeightSlideHint.text(in: language))
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.colors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .allowsHitTesting(false)
                .accessibilityIdentifier("map.constructionHUD.heightHint")
            Button {
                heightHintSeen = true
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.colors.textSecondary)
            }
            .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 24, height: 24)))
            .accessibilityLabel(Text(verbatim: HeightSlideHint.dismissLabel(in: language)))
            .accessibilityIdentifier("map.constructionHUD.heightHint.dismiss")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background { glass(inset: 0) }
        .onDisappear { heightHintSeen = true }
    }

    /// The glass and its edge behind a row, `inset` points shorter above
    /// and below than the row's touch area; it lets touches through to
    /// the map.
    private func glass(inset: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        return Color.clear
            .glassBackground(in: shape)
            .overlay { shape.strokeBorder(theme.colors.borderSubtle, lineWidth: 1) }
            .padding(.vertical, inset)
            .allowsHitTesting(false)
    }

    /// Decision 803 (the owner, 2026-11-16: too cluttered): one small
    /// capsule, the length and the height, and a mark where the stretch
    /// joins track or is refused while the ✕ ✓ card is away. Why it is
    /// refused is the card's to say; the price is on its ✓ (decision 744).
    private var panel: some View {
        VStack(spacing: 6) {
            // Decision 469 (UI review 2-22): one line where it fits, the
            // figures one under another where it does not (a small phone
            // at the largest text).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    lengthFigure
                    Divider()
                        .frame(height: 14)
                    heightFigure
                    mark
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                // The capsule is drawn 34 points tall; the height cell is
                // touched over 44. With − and + out it is as tall as they.
                .background { glass(inset: showsStepper ? 0 : 5) }
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        lengthFigure
                        mark
                    }
                    heightFigure
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background { glass(inset: 0) }
            }
            if showsHeightHint {
                heightHint
                    .transition(.opacity)
            }
        }
        .foregroundStyle(theme.colors.textPrimary)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map.constructionHUD")
    }

    /// The row's one mark (``BuildConfirmLayout/HUDMark``).
    @ViewBuilder private var mark: some View {
        switch BuildConfirmLayout.hudMark(
            refused: preview.problem != nil, pillSaysProblem: pillSaysProblem,
            joins: preview.joinsStart || preview.joinsEnd
        ) {
        case .none:
            EmptyView()
        case .joins:
            Image(systemName: "link")
                .font(.caption.weight(.bold))
                .foregroundStyle(theme.colors.textSecondary)
                .allowsHitTesting(false)
                .accessibilityLabel(Text(verbatim: continuityText))
                .accessibilityIdentifier("map.constructionHUD.joins")
        case .refused:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(theme.colors.statusOrange)
                .allowsHitTesting(false)
                .accessibilityLabel(Text(verbatim: text("Problem: \(preview.problem ?? "")", "問題：\(preview.problem ?? "")")))
                .accessibilityIdentifier("map.constructionHUD.problem")
        }
    }

    private var lengthFigure: some View {
        lengthFigureContent.allowsHitTesting(false)
    }

    private var lengthFigureContent: some View {
        HStack(spacing: 4) {
            Image(systemName: "ruler")
                .font(.caption2.weight(.bold))
                .foregroundStyle(theme.colors.accentTeal)
            Text(NetworkBuilding.lengthText(preview.length, in: language))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text("Length: \(NetworkBuilding.lengthText(preview.length, in: language))", "長度：\(NetworkBuilding.lengthText(preview.length, in: language))"))
    }

    @ViewBuilder private var heightFigure: some View {
        if let heights, !heights.label.isEmpty {
            slidingHeightFigure(heights)
        } else {
            plainHeightFigure.allowsHitTesting(false)
        }
    }

    /// Decision 646: how high the end stands over the ground; held and
    /// slid up or down a metre at a time (a tap opens − and +, for a
    /// finger that cannot slide; VoiceOver adjusts it).
    private func slidingHeightFigure(_ card: NetworkHeightCard) -> some View {
        let reading = card.readout(steps: hold.steps, in: language)
        let holdAndSlide = LongPressGesture(minimumDuration: TrackHeightDrag.holdSeconds)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($hold) { value, state, _ in
                guard case .second(true, let drag) = value else { return }
                state.hold(at: drag.map { Double($0.translation.height) }, card: card)
            }
            .onEnded { value in
                guard case .second(true, let drag) = value else { return }
                let steps = TrackHeightDrag.stepsApplied(endingAt: drag.map { Double($0.translation.height) }, card: card)
                if steps != 0 { raise(steps) }
            }
        return HStack(spacing: 6) {
            if showsStepper {
                stepButton(systemName: "minus", enabled: card.canLower, steps: -1,
                           label: text("Lower 1 m", "降低 1 公尺"), identifier: "map.build.lower")
            }
            VStack(spacing: 0) {
                Image(systemName: "chevron.up").font(.system(size: 8, weight: .bold))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(theme.colors.accentTeal)
            Text(verbatim: reading)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            if showsStepper {
                stepButton(systemName: "plus", enabled: card.canRaise, steps: 1,
                           label: text("Raise 1 m", "架高 1 公尺"), identifier: "map.build.raise")
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
        .background {
            Capsule().fill(hold.isHeld ? theme.colors.accentTeal.opacity(0.18) : Color.clear)
                .padding(.vertical, showsStepper ? 0 : 7)
        }
        .contentShape(Rectangle())
        .onTapGesture { showsStepper.toggle() }
        .gesture(holdAndSlide)
        .sensoryFeedback(.selection, trigger: hold.steps)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text("Height above ground", "離地高度"))
        .accessibilityValue(reading)
        .accessibilityHint(text("Hold and slide up or down, or swipe up or down to adjust by 1 m.", "按住上下滑動，或用上下滑調整，每次 1 公尺。"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if card.canRaise { raise(1) }
            case .decrement: if card.canLower { raise(-1) }
            @unknown default: break
            }
        }
        .accessibilityIdentifier("map.constructionHUD.height")
    }

    private func stepButton(systemName: String, enabled: Bool, steps: Int, label: String, identifier: String) -> some View {
        Button {
            raise(steps)
        } label: {
            Image(systemName: systemName)
                .font(.body.weight(.bold))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(AlongSelectableButtonStyle(isActive: false))
        .disabled(!enabled)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityIdentifier(identifier)
    }

    private var plainHeightFigure: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.up.and.down")
                .font(.caption2.weight(.bold))
                .foregroundStyle(theme.colors.accentTeal)
            if preview.startHeight == preview.endHeight {
                Text(NetworkBuilding.lengthText(preview.startHeight, in: language))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            } else {
                Text(verbatim: "\(NetworkBuilding.lengthText(preview.startHeight, in: language)) → \(NetworkBuilding.lengthText(preview.endHeight, in: language))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(heightAccessibilityLabel)
    }

    /// `english` or `chinese` for the session's language (in Japanese the
    /// table's Japanese for `english`, decision 1034).
    private func text(_ english: String, _ chinese: String) -> String {
        language.text(english, chinese)
    }

    private var continuityText: String {
        switch (preview.joinsStart, preview.joinsEnd) {
        case (true, true): return text("Joins track at both ends", "兩端均與軌道相接")
        case (true, false): return text("Continues existing track", "延續既有軌道")
        case (false, true): return text("Joins track at end", "終點與軌道相接")
        case (false, false): return ""
        }
    }

    private var heightAccessibilityLabel: String {
        if preview.startHeight == preview.endHeight {
            return text("Height: \(NetworkBuilding.lengthText(preview.startHeight, in: language))", "高度：\(NetworkBuilding.lengthText(preview.startHeight, in: language))")
        } else {
            return text("Height: \(NetworkBuilding.lengthText(preview.startHeight, in: language)) to \(NetworkBuilding.lengthText(preview.endHeight, in: language))", "高度：\(NetworkBuilding.lengthText(preview.startHeight, in: language)) 至 \(NetworkBuilding.lengthText(preview.endHeight, in: language))")
        }
    }
}

/// Decision 1345: the build estimate (decision 1311) under the
/// construction HUD. "Add to Estimate" puts the stretch drawn on it and
/// carries on from its end, building nothing; the card then says what the
/// stretches cost together, whether the cash in hand covers them, how many
/// it covers from the first, and which one cannot be built as drawn. The
/// stretches are kept here, not in the session or the save, and go with
/// the network tool.
struct MapBuildQuoteStrip: View {
    let session: GameSession
    @State private var draft = BuildQuoteDraft()
    /// Worked out in a task, not in `body` (decision 590): pricing builds
    /// every stretch on a copy of the world.
    @State private var quote: MultiBuildQuote?
    @State private var expanded = true
    @Environment(\.alongTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    /// What the estimate is worked out again for: its stretches, and any
    /// command the player gives (a stretch built changes the prices). The
    /// cash moving with the clock is weighed in `body` instead.
    private struct QuoteKey: Equatable {
        let steps: [MultiBuildQuote.Step]
        let revision: Int
    }

    var body: some View {
        let language = session.language
        VStack(spacing: 6) {
            if session.networkMode == .build {
                if let quote, !draft.isEmpty {
                    card(BuildQuoteSummary(quote: quote, stepCount: draft.count, economy: session.world.economy), language: language)
                } else if session.networkDraftJoinsQuote {
                    addButton(language: language)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .task(id: QuoteKey(steps: draft.steps, revision: session.commandRevision)) {
            quote = session.buildQuote(of: draft)
        }
    }

    private func add() {
        var next = draft
        if session.addNetworkDraft(to: &next) {
            draft = next
            expanded = true
        }
    }

    private func addButton(language: DisplayLanguage) -> some View {
        Button(action: add) {
            Label {
                Text(verbatim: BuildQuoteSummary.addTitle(in: language))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } icon: {
                Image(systemName: "plus.forwardslash.minus")
                    .foregroundStyle(theme.colors.accentTeal)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(theme.colors.textPrimary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background {
                let shape = Capsule()
                Color.clear
                    .glassBackground(in: shape)
                    .overlay { shape.strokeBorder(theme.colors.borderSubtle, lineWidth: 1) }
                    .padding(.vertical, 5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("map.buildQuote.add")
    }

    /// The card: title and total on one line (tapped, it folds to that
    /// line), then the cash, the gap, how far the cash goes, the stretch
    /// that cannot be built, and its buttons. The words wrap rather than
    /// being cut, and the buttons stand one under another at the largest
    /// text sizes; no `ViewThatFits` (CRASH101).
    private func card(_ summary: BuildQuoteSummary, language: DisplayLanguage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                expanded.toggle()
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "plus.forwardslash.minus")
                        .foregroundStyle(theme.colors.accentTeal)
                        .accessibilityHidden(true)
                    Text(verbatim: summary.titleText(in: language))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(verbatim: summary.totalText(in: language))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.trailing)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(theme.colors.textSecondary)
                        .accessibilityHidden(true)
                }
                // Decision 1403: folded or unfolded by a touch 44 high.
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: summary.accessibilityText(in: language)))
            .accessibilityIdentifier("map.buildQuote.title")

            Text(verbatim: summary.fundsText(in: language))
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(summary.shortfall > .zero ? theme.colors.statusOrange : theme.colors.statusGreen)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)

            if expanded {
                Text(verbatim: summary.cashText(in: language))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(theme.colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
                if let progress = summary.progressText(in: language) {
                    Text(verbatim: progress)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                }
                if let blocked = summary.blockedText(in: language) {
                    Label {
                        Text(verbatim: blocked)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(theme.colors.statusOrange)
                    }
                    .font(.footnote)
                    .accessibilityHidden(true)
                }
                Text(verbatim: BuildQuoteSummary.noteText(in: language))
                    .font(.caption)
                    .foregroundStyle(theme.colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) { cardButtons(language: language) }
                } else {
                    HStack(spacing: 8) { cardButtons(language: language) }
                }
            }
        }
        .foregroundStyle(theme.colors.textPrimary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: 380, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
            Color.clear
                .glassBackground(in: shape)
                .overlay { shape.strokeBorder(theme.colors.borderSubtle, lineWidth: 1) }
        }
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map.buildQuote")
    }

    /// Add the stretch drawn (when it can go on), take the last off, or
    /// clear the estimate.
    @ViewBuilder private func cardButtons(language: DisplayLanguage) -> some View {
        if session.networkDraftJoinsQuote {
            cardButton(BuildQuoteSummary.addTitle(in: language), systemImage: "plus", identifier: "map.buildQuote.addMore", action: add)
        }
        cardButton(BuildQuoteSummary.removeLastTitle(in: language), systemImage: "arrow.uturn.backward",
                   identifier: "map.buildQuote.removeLast") { draft.removeLast() }
        cardButton(BuildQuoteSummary.clearTitle(in: language), systemImage: "xmark",
                   identifier: "map.buildQuote.clear") { draft.removeAll() }
    }

    private func cardButton(_ title: String, systemImage: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(verbatim: title)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: systemImage)
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
        }
        .buttonStyle(AlongSelectableButtonStyle(isActive: false))
        .accessibilityIdentifier(identifier)
    }
}
