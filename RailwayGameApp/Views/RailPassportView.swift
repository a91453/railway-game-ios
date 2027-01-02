import GameCore
import GamePresentation
import SwiftUI

/// Decision 2322: the railway passport's page of ``StationStampPassportView``:
/// how much of it is done, then each region's city stamps and postcards. The
/// player's own region is open, the others a tap away. Decision 2339: a stamp
/// and a postcard each open a page of their own.
struct RailPassportPage: View {
    let records: StationStampRecords
    let railways: RealRailways?
    let world: GameWorld?
    let language: DisplayLanguage
    @State private var opened: RailPassportStore.Opened?
    /// The regions unfolded; `nil` for the player's own.
    @State private var unfolded: Set<StationPassportRegion>?
    @State private var detail: RailPassportDetail?

    private struct Key: Equatable {
        let stamps: Int
        let hasRailways: Bool
    }

    var body: some View {
        Group {
            if let opened {
                let page = RailPassportPresenter(progress: opened.progress, language: language)
                let language = language
                let open = unfolded ?? [RailPassportPresenter.homeRegion(world: world, stamps: records.stamps)]
                let shown = Binding { open } set: { unfolded = $0 }
                let detail = $detail
                ScrollView {
                    // The rows' closures are sendable, not main-actor code: a
                    // lazy stack builds its cells as it lays them out
                    // (CRASHSWEEP-2).
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if let notice = opened.notice { RailPassportNotice(notice: notice, language: language) }
                        RailPassportHeader(page: page)
                        ForEach(page.regions) { @Sendable region in
                            RailPassportRegionSection(region: region, unfolded: shown, detail: detail, language: language)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                }
                .accessibilityIdentifier("stamps.passport")
                .sheet(item: $detail) { RailPassportDetailSheet(detail: $0, progress: opened.progress, railways: railways, language: language) }
            } else {
                VStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            }
        }
        .task(id: Key(stamps: records.count, hasRailways: railways != nil)) {
            opened = await RailPassportStore.open(beside: records, railways: railways)
        }
    }
}

/// Decision 2339: what a tap on a row opens.
private enum RailPassportDetail: Hashable, Identifiable, Sendable {
    case stamp(String)
    case postcard(String)

    var id: Self { self }
}

private struct RailPassportNotice: View {
    let notice: RailPassportStore.Notice
    let language: DisplayLanguage

    var body: some View {
        Label {
            Text(verbatim: RailPassportPresenter.text(of: notice, in: language))
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .font(.footnote)
        .foregroundStyle(Theme.warning)
        .accessibilityIdentifier("stamps.passport.notice")
    }
}

/// The whole passport: the share done, large, and the two counts.
private struct RailPassportHeader: View {
    let page: RailPassportPresenter

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: page.percent)
                .font(.largeTitle.weight(.bold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
            ProgressView(value: page.share)
                .tint(Theme.primary)
            // Side by side where they fit, else one under the other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) {
                    count(page.stamps, symbol: "seal.fill")
                    count(page.postcards, symbol: "photo.on.rectangle.angled")
                }
                VStack(alignment: .leading, spacing: 6) {
                    count(page.stamps, symbol: "seal.fill")
                    count(page.postcards, symbol: "photo.on.rectangle.angled")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .modifier(RailPassportCard())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stamps.passport.progress")
    }

    private func count(_ count: RailPassportPresenter.Count, symbol: String) -> some View {
        Label {
            HStack(spacing: 6) {
                Text(verbatim: count.title)
                    .foregroundStyle(Theme.textSecondary)
                Text(verbatim: count.figure)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
            }
            .fixedSize()
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(Theme.primary)
        }
        .font(.subheadline)
    }
}

private struct RailPassportCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 1))
    }
}

/// A region's name and count, and its stamps and postcards unless folded.
private struct RailPassportRegionSection: View {
    let region: RailPassportPresenter.Region
    @Binding var unfolded: Set<StationPassportRegion>
    @Binding var detail: RailPassportDetail?
    let language: DisplayLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isOpen = unfolded.contains(region.id)
        let id = region.id
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    if isOpen { unfolded.remove(id) } else { unfolded.insert(id) }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: RailPassportPresenter.symbol(of: id))
                        .foregroundStyle(Theme.primary)
                    Text(verbatim: region.title)
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 4)
                    Text(verbatim: region.figure)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(verbatim: isOpen ? language.text("Expanded", "已展開") : language.text("Collapsed", "已收合")))
            .accessibilityIdentifier("stamps.passport.region.\(id.rawValue)")
            if isOpen {
                let detail = $detail
                let language = language
                ForEach(region.stamps) { @Sendable stamp in
                    RailPassportStampRow(stamp: stamp, detail: detail, language: language)
                }
                ForEach(region.postcards) { @Sendable postcard in
                    RailPassportPostcardRow(postcard: postcard, detail: detail, language: language)
                }
            }
        }
    }
}

/// A city's stamp: grey with how far it is and what to do, then in its ink
/// with what it gave.
private struct RailPassportStampRow: View {
    let stamp: RailPassportPresenter.Stamp
    @Binding var detail: RailPassportDetail?
    let language: DisplayLanguage

    var body: some View {
        Button { detail = .stamp(stamp.id) } label: { row }
            .buttonStyle(RailPassportRowTap())
            .accessibilityLabel(Text(verbatim: ([stamp.name, stamp.emblemLabel, stamp.state].compactMap(\.self) + (stamp.isUnlocked ? [] : stamp.counts) + [stamp.detail]).joined(separator: "\n")))
            .accessibilityHint(Text(verbatim: RailPassportPresenter.stampHint(in: language)))
            .accessibilityIdentifier("stamps.passport.stamp.\(stamp.id)")
    }

    private var row: some View {
        HStack(alignment: .top, spacing: 14) {
            RailPassportStampMark(frame: stamp.frame, emblem: stamp.emblem, isUnlocked: stamp.isUnlocked)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: stamp.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                if let label = stamp.emblemLabel {
                    Text(verbatim: label)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                if stamp.isUnlocked {
                    Label {
                        Text(verbatim: stamp.state)
                    } icon: {
                        Image(systemName: "checkmark.seal.fill")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.success)
                } else {
                    ProgressView(value: stamp.share)
                        .tint(Theme.primary)
                    Text(verbatim: stamp.counts.joined(separator: " · "))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                Text(verbatim: stamp.detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .modifier(RailPassportOpens())
        .padding(12)
        .modifier(RailPassportCard())
        .contentShape(Rectangle())
    }
}

/// A row opens by a tap alone. With the plain style a finger that rested on
/// a row before it scrolled the list opened the row as it lifted.
private struct RailPassportRowTap: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        // Decision 2597: keep tap-only scroll safety while restoring button semantics for VoiceOver.
        configuration.label
            .onTapGesture { configuration.trigger() }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { configuration.trigger() }
    }
}

/// That a row opens something.
private struct RailPassportOpens: ViewModifier {
    func body(content: Content) -> some View {
        HStack(spacing: 10) {
            content
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

/// A postcard: its landmark, from where, with what settings, and its tip.
private struct RailPassportPostcardRow: View {
    let postcard: RailPassportPresenter.Postcard
    @Binding var detail: RailPassportDetail?
    let language: DisplayLanguage

    var body: some View {
        Button { detail = .postcard(postcard.id) } label: { row }
            .buttonStyle(RailPassportRowTap())
            .accessibilityLabel(Text(verbatim: [postcard.title, postcard.state, postcard.vantage, postcard.settings, postcard.tip].joined(separator: "\n")))
            .accessibilityHint(Text(verbatim: RailPassportPresenter.postcardHint(in: language)))
            .accessibilityIdentifier("stamps.passport.postcard.\(postcard.id)")
    }

    private var row: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: postcard.isCollected ? "photo.fill.on.rectangle.fill" : "photo.on.rectangle.angled")
                .font(.title3)
                .foregroundStyle(postcard.isCollected ? Theme.primary : Theme.textSecondary)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: postcard.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Label {
                    Text(verbatim: postcard.vantage)
                } icon: {
                    Image(systemName: postcard.isFromTheTrain ? "tram.fill" : "camera.fill")
                }
                .font(.caption)
                .foregroundStyle(Theme.textPrimary)
                Text(verbatim: postcard.settings)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textPrimary)
                Text(verbatim: postcard.tip)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Label {
                Text(verbatim: postcard.state)
            } icon: {
                Image(systemName: postcard.isCollected ? "checkmark.circle.fill" : "circle")
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            .foregroundStyle(postcard.isCollected ? Theme.success : Theme.textSecondary)
        }
        .modifier(RailPassportOpens())
        .padding(12)
        .modifier(RailPassportCard())
        .contentShape(Rectangle())
    }
}

// MARK: - The pages

/// Decision 2339: a stamp's page or a postcard's.
private struct RailPassportDetailSheet: View {
    let detail: RailPassportDetail
    let progress: RailPassportProgress
    let railways: RealRailways?
    let language: DisplayLanguage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch detail {
                    case .stamp(let id):
                        let names = RailPassportPresenter.stationNames(stampID: id, in: progress, railways: railways, language: language)
                        if let stamp = RailPassportPresenter.stampDetail(id, in: progress, language: language, name: { names[$0] }) {
                            RailPassportStampPage(detail: stamp)
                        }
                    case .postcard(let id):
                        if let postcard = RailPassportPresenter.postcardDetail(id, in: progress, language: language) {
                            RailPassportPostcardPage(detail: postcard)
                        }
                    }
                }
                .frame(maxWidth: 520)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .accessibilityIdentifier("stamps.passport.detail")
            .navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(verbatim: language.text("Done", "完成")) }
                        .accessibilityIdentifier("stamps.passport.detail.done")
                }
            }
        }
    }

    private var title: String {
        switch detail {
        case .stamp: RailPassportPresenter.stampPageTitle(in: language)
        case .postcard: RailPassportPresenter.postcardPageTitle(in: language)
        }
    }
}

/// A city's stamp, large, how far it is, and the stations and postcards that count for it.
private struct RailPassportStampPage: View {
    let detail: RailPassportPresenter.StampDetail

    var body: some View {
        let stamp = detail.stamp
        VStack(spacing: 8) {
            RailPassportStampMark(frame: stamp.frame, emblem: stamp.emblem, isUnlocked: stamp.isUnlocked, side: 132)
                .padding(.vertical, 6)
            Text(verbatim: stamp.name)
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: [stamp.emblemLabel, detail.region].compactMap(\.self).joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            RailPassportBadge(text: stamp.state, isDone: stamp.isUnlocked)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                RailPassportHeading(text: detail.hintTitle)
                Spacer(minLength: 8)
                Text(verbatim: detail.percent)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Theme.textPrimary)
            }
            ProgressView(value: stamp.share)
                .tint(stamp.isUnlocked ? Theme.success : Theme.primary)
                .accessibilityHidden(true)
            ForEach(detail.goals) { @Sendable goal in
                RailPassportCheckRow(title: goal.title, figure: goal.figure, isDone: goal.isDone)
            }
            RailPassportBody(text: detail.hint)
        }
        .modifier(RailPassportSection())

        VStack(alignment: .leading, spacing: 6) {
            RailPassportHeading(text: detail.rewardTitle)
            RailPassportBody(text: detail.reward)
        }
        .modifier(RailPassportSection())

        VStack(alignment: .leading, spacing: 6) {
            RailPassportHeading(text: detail.stationsTitle)
            RailPassportBody(text: detail.stationsLine)
            if let stations = detail.stations {
                Text(verbatim: stations)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .modifier(RailPassportSection())

        // East Taiwan has none.
        if !detail.spots.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    RailPassportHeading(text: detail.postcards.title)
                    Spacer(minLength: 8)
                    Text(verbatim: detail.postcards.figure)
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                ForEach(detail.spots) { @Sendable spot in
                    RailPassportCheckRow(title: spot.title, figure: spot.state, isDone: spot.isCollected)
                }
            }
            .modifier(RailPassportSection())
        }
    }
}

/// A landmark's postcard as a card with its postmark, how to frame it, and the way to send it.
private struct RailPassportPostcardPage: View {
    let detail: RailPassportPresenter.PostcardDetail

    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        // A phone on its side is short: a smaller card shows whole.
        RailPassportPostcardCard(detail: detail)
            .frame(maxWidth: height == .compact ? 400 : .infinity)
            .frame(maxWidth: .infinity)

        VStack(alignment: .leading, spacing: 10) {
            RailPassportHeading(text: detail.guideTitle)
            ForEach(detail.guide) { @Sendable advice in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: advice.id.symbol)
                        .foregroundStyle(Theme.primary)
                        .frame(width: 26)
                        .accessibilityHidden(true)
                    Text(verbatim: advice.title)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 8)
                    Text(verbatim: advice.value)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(Theme.textPrimary)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
        }
        .modifier(RailPassportSection())

        VStack(alignment: .leading, spacing: 6) {
            RailPassportHeading(text: detail.tipTitle)
            RailPassportBody(text: detail.postcard.tip)
        }
        .modifier(RailPassportSection())

        ShareLink(item: detail.shareText) {
            Label {
                Text(verbatim: detail.shareLabel)
            } icon: {
                Image(systemName: "square.and.arrow.up")
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(ThemeProminentButtonStyle())
        .accessibilityIdentifier("stamps.passport.detail.share")
    }
}

/// The card itself, wide as a postcard is: the landmark on the left, the
/// city's postmark on the right.
private struct RailPassportPostcardCard: View {
    let detail: RailPassportPresenter.PostcardDetail

    var body: some View {
        let postcard = detail.postcard, stamp = detail.stamp
        RailPassportPostcardShape {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    RailPassportBadge(text: detail.badge, isDone: postcard.isCollected)
                    Spacer(minLength: 4)
                    Text(verbatim: postcard.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: detail.region)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    Text(verbatim: postcard.settings)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textPrimary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                Rectangle()
                    .fill(Theme.panelBorder)
                    .frame(width: 1)
                VStack(spacing: 8) {
                    RailPassportStampMark(frame: stamp.frame, emblem: stamp.emblem, isUnlocked: stamp.isUnlocked, side: 76)
                    Text(verbatim: stamp.name)
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 0)
                }
                .frame(width: 104)
            }
            .padding(20)
        }
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            // The printed edge inside the paper's.
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(postcard.isCollected ? stamp.frame.ink : Theme.textSecondary,
                              style: StrokeStyle(lineWidth: 1.5, dash: postcard.isCollected ? [] : [5, 4]))
                .padding(8)
        }
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stamps.passport.detail.card")
    }
}

/// Three wide for two tall, or as tall as what is written on it.
private struct RailPassportPostcardShape: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 360, height: 240)).width
        let written = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: max(width / 1.5, written))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

private struct RailPassportSection: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .modifier(RailPassportCard())
    }
}

private struct RailPassportHeading: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.headline)
            .foregroundStyle(Theme.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct RailPassportBody: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.subheadline)
            .foregroundStyle(Theme.textSecondary)
    }
}

/// Done or still to do, in a word.
private struct RailPassportBadge: View {
    let text: String
    let isDone: Bool

    var body: some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: isDone ? "checkmark.seal.fill" : "circle.dashed")
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(isDone ? Theme.success : Theme.textSecondary)
    }
}

/// One thing that counts for a stamp, and whether it is done.
private struct RailPassportCheckRow: View {
    let title: String
    let figure: String
    let isDone: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isDone ? Theme.success : Theme.textSecondary)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 8)
            Text(verbatim: figure)
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

private extension RailPassportPresenter.PostcardDetail.Advice.Kind {
    var symbol: String {
        switch self {
        case .lens: "camera.aperture"
        case .vantage: "mappin.and.ellipse"
        case .hour: "clock"
        case .exposure: "plusminus.circle"
        }
    }
}

// MARK: - The stamp

/// A stamp in one of the passport's five frames, a heavy line and a thin one
/// inside it, round its emblem. The row says what it is.
private struct RailPassportStampMark: View {
    let frame: StationPassportFrame
    let emblem: RailPassportStampEmblem?
    let isUnlocked: Bool
    var side: CGFloat = 72

    var body: some View {
        let ink = isUnlocked ? frame.ink : Theme.textSecondary
        // Its lines are as heavy at any size.
        let scale = side / 72
        ZStack {
            RailPassportFrameShape(frame: frame)
                .fill(ink.opacity(isUnlocked ? 0.14 : 0.06))
            RailPassportFrameShape(frame: frame)
                .stroke(ink, style: StrokeStyle(lineWidth: 3.5 * scale, lineJoin: .round))
            RailPassportFrameShape(frame: frame)
                .stroke(ink, style: StrokeStyle(lineWidth: scale, lineJoin: .round, dash: isUnlocked ? [] : [3 * scale, 3 * scale]))
                .scaleEffect(0.8)
        }
        .padding(3 * scale)
        .overlay {
            if let emblem { RailPassportEmblemMark(emblem: emblem, frame: frame, ink: ink, isUnlocked: isUnlocked) }
        }
        .frame(width: side, height: side)
        .rotationEffect(.degrees(isUnlocked ? -6 : 0))
        .accessibilityHidden(true)
    }
}

/// Decision 2329: a stamp's emblem, in the whole stamp's square: in the
/// frame's ink and one accent, or grey dashes until it is unlocked.
private struct RailPassportEmblemMark: View {
    let emblem: RailPassportStampEmblem
    let frame: StationPassportFrame
    let ink: Color
    let isUnlocked: Bool

    var body: some View {
        let frame = frame
        let marks = emblem.marks(isUnlocked: isUnlocked).map { ($0, $0.tone.color(ink: ink)) }
        Canvas { @Sendable context, size in
            let square = RailPassportStampEmblem.square(inStamp: min(size.width, size.height), frame: frame)
            let dash = RailPassportStampEmblem.lockedDash * square.side
            context.translateBy(x: square.x, y: square.y)
            for (mark, toneColor) in marks {
                let path = Path(mark.commands, side: square.side)
                let color = GraphicsContext.Shading.color(toneColor)
                if let width = mark.width {
                    context.stroke(path, with: color, style: StrokeStyle(lineWidth: width * square.side, lineCap: .round, lineJoin: .round,
                                                                         dash: mark.isDashed ? [dash, dash] : []))
                } else {
                    context.fill(path, with: color)
                }
            }
        }
        // The whole of it at once: no darker where two lines cross.
        .opacity(isUnlocked ? 1 : RailPassportStampEmblem.lockedOpacity)
        .accessibilityHidden(true)
    }
}

private extension RailPassportStampEmblem.Tone {
    func color(ink: Color) -> Color {
        switch self {
        case .primary: ink
        case .goldFill: Theme.accent
        case .goldLine: Theme.warning
        case .red: Theme.error
        case .green: Theme.success
        case .teal: Theme.chartAqua
        case .orange: Theme.chartOrange
        }
    }
}

private extension Path {
    /// An emblem's path, its unit square drawn `side` wide.
    init(_ commands: [RailPassportStampEmblem.Command], side: Double) {
        func at(_ point: RailPassportStampEmblem.Point) -> CGPoint { CGPoint(x: point.x * side, y: point.y * side) }
        self.init()
        for command in commands {
            switch command {
            case .move(let to): move(to: at(to))
            case .line(let to): addLine(to: at(to))
            case .quad(let control, let to): addQuadCurve(to: at(to), control: at(control))
            case .cubic(let first, let second, let to): addCurve(to: at(to), control1: at(first), control2: at(second))
            case .close: closeSubpath()
            case .arc(let center, let radius, let start, let end):
                let from = Angle.degrees(start)
                move(to: CGPoint(x: (center.x + radius * cos(from.radians)) * side, y: (center.y + radius * sin(from.radians)) * side))
                // Clockwise on the screen, where y goes down.
                addArc(center: at(center), radius: radius * side, startAngle: from, endAngle: .degrees(end), clockwise: false)
            case .oval(let center, let radiusX, let radiusY, let degrees):
                let middle = at(center)
                addEllipse(in: CGRect(x: -radiusX * side, y: -radiusY * side, width: 2 * radiusX * side, height: 2 * radiusY * side),
                           transform: CGAffineTransform(translationX: middle.x, y: middle.y).rotated(by: degrees * .pi / 180))
            }
        }
    }
}

private extension StationPassportFrame {
    /// A stamp pad's ink for each frame.
    var ink: Color {
        switch self {
        case .circle: Theme.chartBlue
        case .octagon: Theme.chartViolet
        case .stationWindow: Theme.chartGreen
        case .snowflakeArctic: Theme.chartAqua
        case .vermilionTorii: Theme.chartOrange
        }
    }
}

/// The five frames' outlines, in the square given.
private struct RailPassportFrameShape: Shape {
    let frame: StationPassportFrame

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let square = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        func outline(_ points: [(x: CGFloat, y: CGFloat)]) -> Path {
            Path { path in
                path.addLines(points.map { CGPoint(x: square.minX + $0.x * side, y: square.minY + $0.y * side) })
                path.closeSubpath()
            }
        }
        switch frame {
        case .circle:
            return Path(ellipseIn: square)
        case .octagon:
            let cut: CGFloat = 0.293
            return outline([(cut, 0), (1 - cut, 0), (1, cut), (1, 1 - cut), (1 - cut, 1), (cut, 1), (0, 1 - cut), (0, cut)])
        case .stationWindow:
            // An old station's arched window.
            return Path(roundedRect: square.insetBy(dx: side * 0.09, dy: 0),
                        cornerRadii: RectangleCornerRadii(topLeading: side * 0.41, bottomLeading: side * 0.05,
                                                          bottomTrailing: side * 0.05, topTrailing: side * 0.41))
        case .snowflakeArctic:
            // Six points, as a snow crystal's plate.
            return outline((0..<12).map { i in
                let angle = CGFloat(i) * .pi / 6, reach: CGFloat = i.isMultiple(of: 2) ? 0.5 : 0.36
                return (0.5 + reach * sin(angle), 0.5 - reach * cos(angle))
            })
        case .vermilionTorii:
            // A gate: the lintel's ends turned up over two posts and the
            // ground between them.
            return outline([
                (0, 0.02), (0.5, 0.09), (1, 0.02), (0.96, 0.24), (0.86, 0.24), (0.9, 1), (0.1, 1), (0.14, 0.24), (0.04, 0.24),
            ])
        }
    }
}
