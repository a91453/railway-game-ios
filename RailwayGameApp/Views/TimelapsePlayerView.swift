import GameCore
import GamePresentation
import SwiftUI

/// The seconds the player's state counts in (``NetworkTimelapsePlayerState``).
private func secondsNow() -> Double { Date.now.timeIntervalSinceReferenceDate }

/// The network's growth played back (decision 1916), over the whole screen:
/// the map, a card of that day's figures, a calendar to drag, the speed,
/// the bookmarks, and a clean view for a screenshot. Opened from the
/// postcard sheet with the world as it was then; it changes nothing in the
/// game. What it shows is worked out in ``NetworkTimelapsePlayerState``.
struct TimelapsePlayerView: View {
    let world: GameWorld
    let water: WaterGrid?
    let language: DisplayLanguage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var player: NetworkTimelapsePlayerState?
    @State private var isReady = false

    var body: some View {
        ZStack {
            Palette.land.ignoresSafeArea()
            if let shown = Binding($player) {
                TimelapseStage(player: shown, world: world, water: water, language: language) { dismiss() }
            } else {
                Group {
                    if isReady {
                        ContentUnavailableView {
                            Label {
                                Text(verbatim: language.text("Nothing to Play Yet", "還沒有可以播放的過程"))
                            } icon: {
                                Image(systemName: "film")
                            }
                        } description: {
                            Text(verbatim: NetworkTimelapsePlayerState.emptyText(for: world, in: language))
                        }
                        .accessibilityIdentifier("timelapse.empty")
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) {
                    TimelapseRoundButton(title: language.text("Close", "關閉"), symbol: "xmark", identifier: "timelapse.close") { dismiss() }
                        .padding(12)
                }
            }
        }
        .task {
            guard !isReady else { return }
            // The shapes of a large network's lines take a second or more.
            let world = world
            let work = Task.detached(priority: .userInitiated) { NetworkTimelapsePlayerState(TimelapseHistory(world: world)) }
            var made = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            // With Reduce Motion it stands at today until it is started.
            if reduceMotion { made?.finish() } else { made?.play(at: secondsNow()) }
            player = made
            isReady = true
        }
    }
}

/// A round button of glass over the map, 44 points wide.
private struct TimelapseRoundButton: View {
    let title: String
    let symbol: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
        .accessibilityIdentifier(identifier)
    }
}

/// The map with everything over it. What runs with the film (the map's
/// lines, the card, the timeline) reads the time in a `TimelineView` of its
/// own; the rest changes only when the player does something.
private struct TimelapseStage: View {
    @Binding var player: NetworkTimelapsePlayerState
    let world: GameWorld
    let water: WaterGrid?
    let language: DisplayLanguage
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var screen = CGRect.zero
    @State private var card = CGRect.zero
    @State private var controls = CGRect.zero

    private var isCompact: Bool { verticalSizeClass == .compact }

    /// What the card and the controls cover: the card beside the map on a
    /// phone on its side, over it otherwise. Nothing in the clean view.
    private var insets: TimelapsePlayerLayout.Insets {
        guard !player.hidesInterface, !screen.isEmpty, !card.isEmpty, !controls.isEmpty else { return .init() }
        let bottom = screen.maxY - controls.minY
        return isCompact
            ? .init(leading: card.maxX - screen.minX, bottom: bottom)
            : .init(top: card.maxY - screen.minY, bottom: bottom)
    }

    var body: some View {
        let size = ScreenSize(width: screen.width, height: screen.height)
        let tallest = TimelapsePlayerLayout.tallest(height: screen.height, isCompact: isCompact)
        ZStack {
            TimelapseMap(
                player: player, region: TimelapsePlayerLayout.framed(player.region, in: size, insets: insets), size: size, world: world, water: water
            )
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { screen = $0 }
            .ignoresSafeArea()
            .accessibilityHidden(true)
            if player.hidesInterface {
                cleanView
                    .transition(.opacity)
            } else {
                VStack(spacing: 8) {
                    let layout = isCompact ? AnyLayout(HStackLayout(alignment: .top, spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
                    layout {
                        if isCompact {
                            closeButton
                            cardView(tallest: tallest.card)
                                .frame(maxWidth: TimelapsePlayerLayout.compactCardWidth)
                            Spacer(minLength: 0)
                            hideButton
                        } else {
                            HStack {
                                closeButton
                                Spacer(minLength: 0)
                                hideButton
                            }
                            cardView(tallest: tallest.card)
                                .frame(maxWidth: 560)
                        }
                    }
                    Spacer(minLength: 0)
                    TimelapseCredit(world: world, language: language)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    TimelapseControls(player: $player, language: language, isCompact: isCompact, tallest: tallest.controls)
                        .frame(maxWidth: isCompact ? .infinity : 560)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { controls = $0 }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .transition(.opacity)
            }
        }
        .animation(MotionRule.change.running(reduceMotion: reduceMotion)?.animation, value: player.hidesInterface)
        .statusBarHidden(player.hidesInterface)
        .persistentSystemOverlays(player.hidesInterface ? .hidden : .automatic)
        // The film ends by itself, also while nothing is drawn.
        .task(id: player.startedAt) {
            guard player.isPlaying else { return }
            do { try await Task.sleep(for: .seconds(player.remaining(at: secondsNow()))) } catch { return }
            player.finish()
        }
    }

    private var closeButton: some View {
        TimelapseRoundButton(title: language.text("Close", "關閉"), symbol: "xmark", identifier: "timelapse.close", action: close)
    }

    private var hideButton: some View {
        TimelapseRoundButton(
            title: language.text("Hide Controls", "隱藏介面"), symbol: "eye.slash", identifier: "timelapse.hideControls"
        ) { player.hideInterface() }
            .accessibilityHint(Text(verbatim: language.text("Shows only the map, for a screenshot. Tap the map to bring the controls back.", "只留下地圖，方便截圖。點一下地圖就會恢復。")))
    }

    private func cardView(tallest: Double) -> some View {
        TimelapseCard(player: player, language: language, isCompact: isCompact, tallest: tallest)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { card = $0 }
    }

    /// The map alone, the day and the map's credit in its corner: a tap
    /// anywhere brings the controls back.
    private var cleanView: some View {
        Button { player.showInterface() } label: {
            Color.clear
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .ignoresSafeArea()
        .accessibilityLabel(Text(verbatim: language.text("Show Controls", "顯示介面")))
        .accessibilityIdentifier("timelapse.showControls")
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 2) {
                TimelineView(.animation(paused: !player.isPlaying)) { timeline in
                    Text(verbatim: player.moment(at: timeline.date.timeIntervalSinceReferenceDate).date.text(in: language))
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .modifier(TimelapsePlate())
                }
                TimelapseCredit(world: world, language: language)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .allowsHitTesting(false)
        }
    }
}

/// The credit a real-world map's railways need, as the postcard writes it.
private struct TimelapseCredit: View {
    let world: GameWorld
    let language: DisplayLanguage

    var body: some View {
        if world.geoAnchor != nil {
            Text(verbatim: DataSourceCredits.mapCorner(baseMap: false, railways: true, at: world.geoAnchor, in: language))
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .modifier(TimelapsePlate())
        }
    }
}

/// Words straight on the map: on the land at 80 %, as its name plates are
/// (decision 205), so they read over the sea and the lines too.
private struct TimelapsePlate: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 4)
            .background(Palette.land.opacity(0.8), in: RoundedRectangle(cornerRadius: 3))
    }
}

// MARK: - The map

/// The ground, the sea on a real-world map, and the lines as the film has
/// them. The network stands still in it: only its lines change.
private struct TimelapseMap: View {
    let player: NetworkTimelapsePlayerState
    let region: WorldRegion
    let size: ScreenSize
    let world: GameWorld
    let water: WaterGrid?
    @State private var sea: DrawnSea?

    /// The sea and the framing it was worked out for: under another it is
    /// stretched to fit until that one's own is ready.
    private struct DrawnSea {
        let path: Path
        let framing: Framing
    }

    private struct Framing: Hashable {
        let region: WorldRegion
        let size: ScreenSize
        var projection: PostcardProjection { PostcardProjection(region: region, size: size) }
    }

    private static let lineWidth = 4.0
    private static let casing = 2.0

    var body: some View {
        let framing = Framing(region: region, size: size)
        ZStack {
            Canvas { context, _ in
                guard let sea else { return }
                let from = sea.framing.projection, to = framing.projection
                let scale = to.pointsPerUnit / from.pointsPerUnit
                let corner = from.worldPosition(at: ScreenPoint(x: 0, y: 0))
                let moved = to.screenPoint(worldX: corner.x, worldY: corner.y)
                context.fill(
                    sea.path.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: moved.x, ty: moved.y)), with: .color(Palette.water)
                )
            }
            TimelineView(.animation(paused: !player.isPlaying)) { timeline in
                let moment = player.moment(at: timeline.date.timeIntervalSinceReferenceDate)
                Canvas { context, _ in
                    draw(moment, by: framing.projection, in: context)
                }
            }
        }
        .background(Palette.land)
        .task(id: framing) { await workOutSea(for: framing) }
    }

    private func workOutSea(for framing: Framing) async {
        guard let water, let frame = RealWorldFrame(world: world), framing.size.width > 0, framing.size.height > 0 else { return }
        let work = Task.detached(priority: .userInitiated) { () -> Path? in
            guard !Task.isCancelled else { return nil }
            let sea = PostcardSea(water: water, frame: frame, projection: framing.projection, size: framing.size, cell: 1)
            var path = Path()
            for run in sea.runs {
                // A hair over a cell, so the cells meet without seams.
                path.addRect(CGRect(
                    x: Double(run.columns.lowerBound) * sea.cell, y: Double(run.row) * sea.cell,
                    width: Double(run.columns.count) * sea.cell + 0.05, height: sea.cell + 0.05
                ))
            }
            return path
        }
        let path = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        guard !Task.isCancelled, let path else { return }
        sea = DrawnSea(path: path, framing: framing)
    }

    /// The lines there, then what is being built: fading in, and broader
    /// than the rest half way.
    private func draw(_ moment: TimelapsePlayback.Moment, by projection: PostcardProjection, in context: GraphicsContext) {
        draw(moment.frame.lines, width: Self.lineWidth, by: projection, in: context)
        guard !moment.arriving.isEmpty else { return }
        var arriving = context
        arriving.opacity = moment.reveal
        draw(moment.arriving, width: Self.lineWidth * (1 + moment.glow), by: projection, in: arriving)
    }

    private func draw(_ lines: [TimelapseLine], width: Double, by projection: PostcardProjection, in context: GraphicsContext) {
        let paths = lines.map { line in
            var path = Path()
            for points in line.paths {
                path.addLines(points.map { point in
                    let at = projection.screenPoint(worldX: Double(point.x), worldY: Double(point.y))
                    return CGPoint(x: at.x, y: at.y)
                })
            }
            return path
        }
        func round(_ width: Double) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        for path in paths {
            context.stroke(path, with: .color(Palette.markerFill), style: round(width + Self.casing))
        }
        for (line, path) in zip(lines, paths) {
            context.stroke(path, with: .color(Palette.lineColor(line.id, custom: line.color)), style: round(width))
        }
    }
}

// MARK: - The card

/// That day's date and figures, and the bookmarks reached. Its height does
/// not change as the film runs, so the map stays where it is; with the
/// largest text it scrolls inside itself.
private struct TimelapseCard: View {
    let player: NetworkTimelapsePlayerState
    let language: DisplayLanguage
    let isCompact: Bool
    let tallest: Double
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var height: Double?

    var body: some View {
        ScrollView {
            TimelineView(.animation(paused: !player.isPlaying)) { timeline in
                content(player.moment(at: timeline.date.timeIntervalSinceReferenceDate))
            }
            .padding(12)
            .onGeometryChange(for: Double.self) { Double($0.size.height) } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height ?? tallest, tallest))
        .glassBackground(cornerRadius: 16)
        .accessibilityIdentifier("timelapse.card")
    }

    private func content(_ moment: TimelapsePlayback.Moment) -> some View {
        let figures = player.figures(at: moment, in: language)
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: moment.date.text(in: language))
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1, reservesSpace: true)
                .minimumScaleFactor(0.7)
            if dynamicTypeSize.isAccessibilitySize {
                ForEach(figures) { figure in
                    VStack(alignment: .leading, spacing: 0) {
                        label(figure)
                        value(figure)
                    }
                }
            } else if isCompact {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    ForEach([0, 2], id: \.self) { first in
                        GridRow {
                            ForEach(figures[first..<min(first + 2, figures.count)]) { column($0) }
                        }
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(figures) { column($0) }
                }
            }
            badges(player.reached(at: moment))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func column(_ figure: TimelapseFigure) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            value(figure)
            label(figure)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func value(_ figure: TimelapseFigure) -> some View {
        Text(verbatim: figure.value)
            .font(.headline)
            .monospacedDigit()
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func label(_ figure: TimelapseFigure) -> some View {
        Text(verbatim: figure.label)
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    /// A badge for each bookmark reached, the last one's name beside them.
    private func badges(_ reached: [TimelapseBookmark]) -> some View {
        HStack(spacing: 6) {
            ForEach(reached.suffix(5)) { bookmark in
                Image(systemName: bookmark.symbolName)
                    .foregroundStyle(Theme.onAccent)
                    .padding(4)
                    .background(Theme.accent, in: Circle())
                    .accessibilityHidden(true)
            }
            // Keeps the row's height before the first.
            Text(verbatim: reached.last?.title(in: language) ?? " ")
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.vertical, 5)
        }
        .font(.caption)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

// MARK: - The controls

/// The calendar to drag, play and pause, the speed and the bookmarks.
private struct TimelapseControls: View {
    @Binding var player: NetworkTimelapsePlayerState
    let language: DisplayLanguage
    let isCompact: Bool
    let tallest: Double
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var height: Double?

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                TimelapseCalendar(player: $player, language: language)
                if isCompact {
                    HStack(spacing: 12) {
                        playButton
                        speedPicker
                        bookmarks
                    }
                } else {
                    HStack(spacing: 12) {
                        playButton
                        speedPicker
                        Spacer(minLength: 0)
                    }
                    bookmarks
                }
            }
            .padding(12)
            .onGeometryChange(for: Double.self) { Double($0.size.height) } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height ?? tallest, tallest))
        .glassBackground(cornerRadius: 16)
    }

    private var playButton: some View {
        Button {
            player.togglePlaying(at: secondsNow())
        } label: {
            Image(systemName: "play")
                .symbolVariant(.fill)
                .opacity(player.isPlaying ? 0 : 1)
                .overlay { Image(systemName: "pause.fill").opacity(player.isPlaying ? 1 : 0) }
                .font(.title3)
                .foregroundStyle(Theme.onPrimary)
                .frame(minWidth: 48, minHeight: 48)
                .background(Theme.primary, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: player.isPlaying ? language.text("Pause", "暫停") : language.text("Play Timelapse", "播放縮時")))
        .accessibilityIdentifier("timelapse.play")
    }

    @ViewBuilder
    private var speedPicker: some View {
        let picker = Picker(selection: Binding(get: { player.speed }, set: { player.setSpeed($0, at: secondsNow()) })) {
            ForEach(NetworkTimelapsePlayerState.Speed.allCases) { speed in
                Text(verbatim: speed.text).tag(speed)
            }
        } label: {
            Text(verbatim: language.text("Playback Speed", "播放速度"))
        }
        .accessibilityIdentifier("timelapse.speed")
        if dynamicTypeSize.isAccessibilitySize {
            picker.pickerStyle(.menu)
                .frame(minHeight: 44)
        } else {
            picker.pickerStyle(.segmented)
                .frame(maxWidth: 220, minHeight: 44)
        }
    }

    private var bookmarks: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(player.bookmarks) { bookmark in
                    Button {
                        player.jump(to: bookmark)
                    } label: {
                        Label {
                            Text(verbatim: bookmark.title(in: language))
                        } icon: {
                            Image(systemName: bookmark.symbolName)
                        }
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Theme.chip, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text(verbatim: GameDate(day: bookmark.day).text(in: language)))
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .accessibilityIdentifier("timelapse.bookmarks")
    }
}

/// The calendar from the first day to today, a mark at each bookmark.
private struct TimelapseCalendar: View {
    @Binding var player: NetworkTimelapsePlayerState
    let language: DisplayLanguage

    /// Half the slider's thumb: its middle stands that far in at either end.
    private static let thumb = 14.0

    var body: some View {
        let first = Double(player.firstDay), last = Double(player.lastDay)
        VStack(spacing: 0) {
            Canvas { context, size in
                for bookmark in player.bookmarks {
                    let share = (Double(bookmark.day) - first) / (last - first)
                    let x = Self.thumb + share * (size.width - 2 * Self.thumb)
                    context.fill(Path(ellipseIn: CGRect(x: x - 3, y: 0, width: 6, height: 6)), with: .color(Theme.primary))
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
            TimelineView(.animation(paused: !player.isPlaying)) { timeline in
                let moment = player.moment(at: timeline.date.timeIntervalSinceReferenceDate)
                Slider(
                    value: Binding(
                        get: { Double(moment.day) },
                        set: { player.scrub(toDay: Int64($0.rounded()), at: secondsNow()) }
                    ),
                    in: first...last
                ) {
                    Text(verbatim: language.text("Date", "日期"))
                } onEditingChanged: { isHeld in
                    if isHeld { player.beginScrubbing(at: secondsNow()) } else { player.endScrubbing(at: secondsNow()) }
                }
                .tint(Theme.primary)
                .accessibilityValue(Text(verbatim: moment.date.text(in: language)))
                .accessibilityIdentifier("timelapse.calendar")
            }
            .frame(minHeight: 44)
            HStack {
                Text(verbatim: NetworkTimelapsePlayerState.dayText(player.firstDay, in: language))
                Spacer(minLength: 8)
                Text(verbatim: language.text("Today", "今天"))
            }
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityHidden(true)
        }
    }
}
