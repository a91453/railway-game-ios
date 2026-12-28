import GameCore
import GamePresentation
import SwiftUI

/// Decision 2322: the railway passport's page of ``StationStampPassportView``:
/// how much of it is done, then each region's city stamps and postcards. The
/// player's own region is open, the others a tap away.
struct RailPassportPage: View {
    let records: StationStampRecords
    let railways: RealRailways?
    let world: GameWorld?
    let language: DisplayLanguage
    @State private var opened: RailPassportStore.Opened?
    /// The regions unfolded; `nil` for the player's own.
    @State private var unfolded: Set<StationPassportRegion>?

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
                ScrollView {
                    // The rows' closures are sendable, not main-actor code: a
                    // lazy stack builds its cells as it lays them out
                    // (CRASHSWEEP-2).
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if let notice = opened.notice { RailPassportNotice(notice: notice, language: language) }
                        RailPassportHeader(page: page)
                        ForEach(page.regions) { @Sendable region in
                            RailPassportRegionSection(region: region, unfolded: shown, language: language)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                }
                .accessibilityIdentifier("stamps.passport")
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
                ForEach(region.stamps) { @Sendable stamp in
                    RailPassportStampRow(stamp: stamp)
                }
                ForEach(region.postcards) { @Sendable postcard in
                    RailPassportPostcardRow(postcard: postcard)
                }
            }
        }
    }
}

/// A city's stamp: grey with how far it is and what to do, then in its ink
/// with what it gave.
private struct RailPassportStampRow: View {
    let stamp: RailPassportPresenter.Stamp

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RailPassportStampMark(frame: stamp.frame, emblem: stamp.emblem, isUnlocked: stamp.isUnlocked)
                .frame(width: 72, height: 72)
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
        .padding(12)
        .modifier(RailPassportCard())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: ([stamp.name, stamp.emblemLabel, stamp.state].compactMap(\.self) + (stamp.isUnlocked ? [] : stamp.counts) + [stamp.detail]).joined(separator: "\n")))
        .accessibilityIdentifier("stamps.passport.stamp.\(stamp.id)")
    }
}

/// A postcard: its landmark, from where, with what settings, and its tip.
private struct RailPassportPostcardRow: View {
    let postcard: RailPassportPresenter.Postcard

    var body: some View {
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
        .padding(12)
        .modifier(RailPassportCard())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [postcard.title, postcard.state, postcard.vantage, postcard.settings, postcard.tip].joined(separator: "\n")))
        .accessibilityIdentifier("stamps.passport.postcard.\(postcard.id)")
    }
}

// MARK: - The stamp

/// A stamp in one of the passport's five frames, a heavy line and a thin one
/// inside it, round its emblem. The row says what it is.
private struct RailPassportStampMark: View {
    let frame: StationPassportFrame
    let emblem: RailPassportStampEmblem?
    let isUnlocked: Bool

    var body: some View {
        let ink = isUnlocked ? frame.ink : Theme.textSecondary
        ZStack {
            RailPassportFrameShape(frame: frame)
                .fill(ink.opacity(isUnlocked ? 0.14 : 0.06))
            RailPassportFrameShape(frame: frame)
                .stroke(ink, style: StrokeStyle(lineWidth: 3.5, lineJoin: .round))
            RailPassportFrameShape(frame: frame)
                .stroke(ink, style: StrokeStyle(lineWidth: 1, lineJoin: .round, dash: isUnlocked ? [] : [3, 3]))
                .scaleEffect(0.8)
        }
        .padding(3)
        .overlay {
            if let emblem { RailPassportEmblemMark(emblem: emblem, frame: frame, ink: ink, isUnlocked: isUnlocked) }
        }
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
