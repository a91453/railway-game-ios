import GameCore
import GamePresentation
import SwiftUI

/// While a new line's stations are picked on the map, the last two picked
/// side by side (ARCHITECTURE decision 224, option 3B,
/// `a91453/railway-reference-private: Railway/game-art-previews/docs/art/railway-ui-redesign-2026-10-14/s3-*.png`): their names with
/// the distance and running time between them on a warm stamp, and each
/// figure as two bars growing out from the middle, navy for the first and
/// teal for the second, the figure at each end. Folds to its top line.
/// ``StationPairComparison`` works it out (a trial line's path), off the
/// main actor, each time the pair changes.
struct StationPairDrawer: View {
    let session: GameSession
    let from: StationID
    let to: StationID
    @State private var comparison: StationPairComparison?
    @State private var isFolded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var barsHeight: CGFloat = 0
    private let startsFolded: Bool
    private let maxHeight: CGFloat?

    /// `startsFolded`: whether it opens folded to its top line, and folds
    /// again for each station picked (in the map's pill, decision 384);
    /// `maxHeight`: the tallest it may be, its bars scrolling under its top
    /// line beyond it (in the map's pill, decision 384), or `nil` for as
    /// tall as they are.
    init(session: GameSession, from: StationID, to: StationID, startsFolded: Bool = false, maxHeight: CGFloat? = nil) {
        self.session = session
        self.from = from
        self.to = to
        self.startsFolded = startsFolded
        self.maxHeight = maxHeight
        _isFolded = State(initialValue: startsFolded)
    }

    private struct Pair: Hashable {
        let from: StationID
        let to: StationID
        let edits: Int
    }

    var body: some View {
        let language = session.language
        VStack(spacing: 6) {
            if let comparison {
                header(comparison, language: language)
                if !isFolded {
                    if let maxHeight {
                        // Decision 384: in the map's pill, no taller than
                        // the map's clear band; the top line alone when it
                        // has no room for the bars.
                        let room = StationPairDrawerLayout.barsRoom(maximumHeight: Double(maxHeight))
                        if room > 0 {
                            ScrollView {
                                measures(comparison, language: language)
                                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barsHeight = $0 }
                            }
                            .scrollBounceBehavior(.basedOnSize)
                            .frame(height: min(barsHeight, CGFloat(room)))
                        }
                    } else {
                        measures(comparison, language: language)
                    }
                }
            } else {
                ProgressView()
                    .frame(height: 28)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: StationPairDrawerLayout.maximumWidth)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.ink, lineWidth: 1.5))
        .onChange(of: to) {
            // Decision 384: folded again for each station picked, so the
            // map's pill it rides in stays short.
            if startsFolded { isFolded = true }
        }
        .task(id: Pair(from: from, to: to, edits: session.editSerial)) {
            let world = session.world
            let (a, b) = (from, to)
            let result = await Task.detached(priority: .userInitiated) {
                StationPairComparison(world: world, from: a, to: b)
            }.value
            guard !Task.isCancelled else { return }
            comparison = result
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map.stationPair")
    }

    private func header(_ comparison: StationPairComparison, language: DisplayLanguage) -> some View {
        HStack(spacing: 8) {
            swatch(Theme.textPrimary)
            Text(verbatim: comparison.from.name)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            VStack(spacing: 0) {
                Text(verbatim: comparison.distanceText(in: language))
                    .font(.subheadline.weight(.heavy).monospacedDigit())
                Text(verbatim: comparison.timeText(in: language))
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            .background(Theme.accent, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            Text(verbatim: comparison.to.name)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            swatch(Theme.primary)
            Button {
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) { isFolded.toggle() }
            } label: {
                Image(systemName: isFolded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.bold))
                    .frame(width: 32, height: 32)
                    .background(Theme.chip, in: Circle())
            }
            // 6 points round it, within the card's 10 above and below, the 8
            // before it and the 14 after (decision 1946).
            .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 32, height: 32)))
            .accessibilityLabel(Text(verbatim: isFolded ? language.text("Show the comparison", "展開比較") : language.text("Fold the comparison", "收起比較")))
            .accessibilityIdentifier("map.stationPair.fold")
        }
        .foregroundStyle(Theme.textPrimary)
    }

    private func measures(_ comparison: StationPairComparison, language: DisplayLanguage) -> some View {
        VStack(spacing: 6) {
            ForEach(comparison.measures, id: \.self) { measure in
                bars(measure, comparison, language: language)
            }
        }
    }

    /// A square of the side's colour, so the bars' colours have a key.
    private func swatch(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(color)
            .frame(width: 12, height: 12)
            .accessibilityHidden(true)
    }

    /// One figure: the first station's bar growing left from the middle,
    /// the second's growing right, the figures at the outer ends.
    private func bars(_ measure: StationPairComparison.Measure, _ comparison: StationPairComparison, language: DisplayLanguage) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: StationPairComparison.valueText(comparison.from.value(measure)))
                .font(.caption.weight(.bold).monospacedDigit())
                .frame(width: 52, alignment: .trailing)
            MeterBar(fraction: CGFloat(comparison.fraction(measure, of: comparison.from)), fill: Theme.textPrimary, trailing: true)
                .frame(height: 9)
            Text(verbatim: measure.title(in: language))
                .font(.caption2.weight(.heavy))
                .frame(width: 58)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            MeterBar(fraction: CGFloat(comparison.fraction(measure, of: comparison.to)), fill: Theme.primary)
                .frame(height: 9)
            Text(verbatim: StationPairComparison.valueText(comparison.to.value(measure)))
                .font(.caption.weight(.bold).monospacedDigit())
                .frame(width: 52, alignment: .leading)
        }
        .foregroundStyle(Theme.textPrimary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(measure.title(in: language)): \(comparison.from.name) \(StationPairComparison.valueText(comparison.from.value(measure))), \(comparison.to.name) \(StationPairComparison.valueText(comparison.to.value(measure)))"))
    }
}
