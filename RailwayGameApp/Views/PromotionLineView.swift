import GameCore
import GamePresentation
import SwiftUI

/// The company's titles as a line (ARCHITECTURE decision 224, option 1C,
/// `a91453/railway-reference-private: Railway/game-art-previews/docs/art/railway-ui-redesign-2026-10-14/s1-*.png`): each title a
/// station, the ones reached filled navy, the line teal as far as the
/// score has come, and the company's train on a warm disc where it
/// stands. The title held and the next are named; the rest are dots.
struct PromotionLineView: View {
    let line: PromotionLine
    let language: DisplayLanguage
    @ScaledMetric(relativeTo: .caption2) private var height: CGFloat = 44

    var body: some View {
        // A sendable closure, not main-actor code (CRASHSWEEP-3): SwiftUI
        // calls a GeometryReader's closure again whenever its size
        // changes, which its asynchronous renderer may do off the main
        // thread (CRASH101).
        let line = line
        let language = language
        GeometryReader { @Sendable proxy in
            PromotionLineTrack(line: line, language: language, size: proxy.size)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// ``PromotionLineView``'s line at the size its reader gives. On narrow
/// screens where 15 stations need more width than the row provides (decision
/// 1804), it scrolls horizontally and centers the current title; the current
/// and next title labels are laid out via ``PromotionLine/Layout`` so they
/// never overlap or clip.
private struct PromotionLineTrack: View {
    let line: PromotionLine
    let language: DisplayLanguage
    let size: CGSize
    @ScaledMetric(relativeTo: .caption2) private var titleWidth: CGFloat = 80
    @ScaledMetric(relativeTo: .caption2) private var titleHeight: CGFloat = 18

    var body: some View {
        let layout = PromotionLine.Layout(
            stationCount: line.titles.count,
            availableWidth: Double(size.width),
            preferredTitleWidth: Double(titleWidth)
        )
        let currentIndex = line.currentTitleIndex
        let frames = layout.labelFrames(currentIndex: currentIndex)
        if layout.scrollsHorizontally {
            ScrollViewReader { scroll in
                ScrollView(.horizontal, showsIndicators: false) {
                    track(layout: layout, currentIndex: currentIndex, frames: frames)
                }
                .onAppear {
                    scroll.scrollTo(currentIndex, anchor: .center)
                }
                .onChange(of: currentIndex) { _, target in
                    scroll.scrollTo(target, anchor: .center)
                }
            }
        } else {
            track(layout: layout, currentIndex: currentIndex, frames: frames)
        }
    }

    private func track(
        layout: PromotionLine.Layout,
        currentIndex: Int,
        frames: (current: PromotionLine.Layout.LabelFrame, next: PromotionLine.Layout.LabelFrame?)
    ) -> some View {
        let count = line.titles.count
        let inset = CGFloat(layout.inset)
        let trackWidth = CGFloat(layout.trackWidth)
        let span = CGFloat(layout.span)
        let slotWidth = trackWidth / CGFloat(max(1, count))
        let labelY = max(26, size.height - titleHeight)
        return ZStack(alignment: .topLeading) {
            // Invisible equal-width anchors along the track so ScrollViewReader
            // centers the held station's layout slot on narrow screens.
            HStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    Color.clear
                        .frame(width: slotWidth, height: 1)
                        .id(index)
                }
            }
            Capsule()
                .fill(Theme.chip)
                .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
                .frame(width: span, height: 8)
                .offset(x: inset, y: 10)
            Capsule()
                .fill(Theme.primary)
                .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
                .frame(width: max(8, CGFloat(layout.stationX(at: line.position)) - inset), height: 8)
                .offset(x: inset, y: 10)
            ForEach(Array(line.titles.enumerated()), id: \.offset) { index, _ in
                let reached = line.isReached(index)
                Circle()
                    .fill(reached ? Palette.ink : Palette.markerFill)
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 2))
                    .frame(width: 14, height: 14)
                    .offset(x: CGFloat(layout.stationX(at: Double(index))) - 7, y: 7)
            }
            if line.titles.indices.contains(currentIndex) {
                titleLabel(
                    line.titles[currentIndex].title(in: language),
                    isCurrent: true,
                    frame: frames.current,
                    y: labelY
                )
            }
            if let nextFrame = frames.next, line.titles.indices.contains(currentIndex + 1) {
                titleLabel(
                    line.titles[currentIndex + 1].title(in: language),
                    isCurrent: false,
                    frame: nextFrame,
                    y: labelY
                )
            }
            MapGlyph.train.image
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
                .foregroundStyle(Palette.stationSymbol)
                .frame(width: 28, height: 28)
                .background(Palette.station, in: Circle())
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 2))
                .offset(x: CGFloat(layout.stationX(at: line.position)) - 14, y: 0)
        }
        .frame(width: trackWidth, height: size.height, alignment: .topLeading)
    }

    private func titleLabel(
        _ text: String,
        isCurrent: Bool,
        frame: PromotionLine.Layout.LabelFrame,
        y: CGFloat
    ) -> some View {
        Text(verbatim: text)
            .font(.caption2.weight(isCurrent ? .heavy : .medium))
            .foregroundStyle(isCurrent ? Theme.textPrimary : Theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: CGFloat(frame.width), alignment: alignment(for: frame.alignment))
            .offset(x: CGFloat(frame.x), y: y)
    }

    private func alignment(for alignment: PromotionLine.Layout.LabelAlignment) -> Alignment {
        switch alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

/// The rank's seven measures as the cars of a train (decision 224, 1C):
/// each car names its measure, its points out of its full marks, and six
/// squares filled as far as the points go; a coupler between the cars,
/// the last car's nose rounded, wheels under them and the track below.
struct ScoreTrainView: View {
    let rank: CompanyRank
    let language: DisplayLanguage
    @ScaledMetric(relativeTo: .caption2) private var carWidth: CGFloat = 92
    @ScaledMetric(relativeTo: .caption2) private var carHeight: CGFloat = 74

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(Array(rank.parts.enumerated()), id: \.offset) { index, part in
                        car(part, isFront: index == rank.parts.count - 1)
                    }
                }
                Capsule()
                    .fill(Palette.track)
                    .frame(height: 5)
                    .padding(.top, 2)
            }
            .padding(.vertical, 4)
        }
    }

    private func car(_ part: CompanyRank.Part, isFront: Bool) -> some View {
        let shape = UnevenRoundedRectangle(cornerRadii: .init(topLeading: 6, bottomLeading: 6, bottomTrailing: 6,
                                                               topTrailing: isFront ? 18 : 6), style: .continuous)
        return VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: part.measure.title(in: language))
                .font(.caption2.weight(.heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(verbatim: "\(part.points)")
                    .font(.headline.monospacedDigit())
                Text(verbatim: "/\(part.maximum)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: 2) {
                let filled = part.filledCells(of: 6)
                ForEach(0..<6, id: \.self) { cell in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(cell < filled ? Theme.primary : Theme.chip)
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.panelBorder, lineWidth: 1))
                        .frame(height: 8)
                }
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .frame(width: carWidth, height: carHeight, alignment: .topLeading)
        .background(Theme.panel, in: shape)
        .overlay(shape.strokeBorder(Palette.ink, lineWidth: 2))
        .overlay(alignment: .bottom) {
            HStack {
                Circle().fill(Palette.ink).frame(width: 10, height: 10)
                Spacer()
                Circle().fill(Palette.ink).frame(width: 10, height: 10)
            }
            .padding(.horizontal, 16)
            .offset(y: 5)
        }
        .overlay(alignment: .trailing) {
            if !isFront {
                Rectangle().fill(Palette.ink).frame(width: 8, height: 4).offset(x: 7, y: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: rank.partText(part, in: language)))
    }
}
