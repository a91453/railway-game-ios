import GameCore
import GamePresentation
import SwiftUI

/// The loading screen of a real-world map (ARCHITECTURE decision 307): the
/// company's name, the place the map starts at, and three lines in the
/// game's line colours with a train running back and forth on each. Where
/// the lines and trains are is GamePresentation's (``LoadingRoutes``); with
/// Reduce Motion the trains stand still.
///
/// Decision 473: under them, the step being done and a bar of the steps
/// finished (``RealWorldLoading``), and a button back to the screen it
/// was opened from.
///
/// Decision 2560: the button is there from the first frame and never cut
/// off; at the largest text sizes the words above it scroll.
struct RealWorldLoadingView: View {
    let loading: RealWorldLoading
    let language: DisplayLanguage
    /// Stops the loading (``GameLauncher/cancelLoading()``).
    let cancel: () -> Void
    /// The name the player gave the company on the postcard.
    @AppStorage("postcard.companyName") private var companyName = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var shown = Date.now
    /// The screen's height, measured rather than read in a GeometryReader
    /// (CRASHSWEEP-3). Until then, that of the smallest iPhone held
    /// sideways, which the lines already fit at full size.
    @State private var height: CGFloat = 320

    var body: some View {
        let company = NetworkPostcard.companyName(companyName, in: language)
        let preparing = language.text("Preparing the map…", "正在準備地圖…")
        // Decision 473: sideways on an iPhone (compact height) the lines
        // sit left of the text so the whole screen fits.
        let sideBySide = verticalSizeClass == .compact
        // CRASHSWEEP-3: the height from `onGeometryChange`, whose
        // measuring closure is sendable, not a GeometryReader's closure,
        // which SwiftUI calls again as the screen turns and its
        // asynchronous renderer may call off the main thread (CRASH101).
        let side = LoadingLayout.mapSide(height: height, sideBySide: sideBySide)
        let layout = sideBySide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 20))
        layout {
            TimelineView(.animation(paused: reduceMotion)) { timeline in
                Canvas { context, size in
                    draw(in: &context, size: size, elapsed: timeline.date.timeIntervalSince(shown))
                }
            }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
            VStack(spacing: 20) {
                // The button takes its height first; the words scroll in
                // what is left when they do not fit.
                ViewThatFits(in: .vertical) {
                    words(company: company, preparing: preparing)
                    ScrollView {
                        words(company: company, preparing: preparing)
                            .frame(maxWidth: .infinity)
                    }
                }
                Button(action: cancel) {
                    Text(verbatim: loading.cancelTitle(in: language))
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                }
                .buttonStyle(ThemeSelectableButtonStyle(isActive: false))
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                .accessibilityIdentifier("loading.cancel")
            }
            .frame(maxWidth: sideBySide ? (dynamicTypeSize.isAccessibilitySize ? 440 : 320) : nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .background(Theme.background)
    }

    private func words(company: String, preparing: String) -> some View {
        VStack(spacing: 20) {
            titles(company: company, preparing: preparing)
            progress
        }
    }

    private func titles(company: String, preparing: String) -> some View {
        VStack(spacing: 8) {
            Text(verbatim: company)
                .font(.system(.title2, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
            if let place = loading.place {
                Text(verbatim: place)
                    .font(.headline)
                    .foregroundStyle(Theme.primary)
            }
            Text(verbatim: preparing)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: [company, loading.place, preparing].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityIdentifier("loading.realWorld")
    }

    /// The step being done, and the bar of the steps finished: it moves
    /// only as a step ends (or, reading roads, as its tiles are read).
    @ViewBuilder private var progress: some View {
        if let line = loading.stepLine(in: language) {
            VStack(spacing: 8) {
                if loading.showsProgress {
                    ProgressView(value: loading.fraction)
                        .tint(Theme.primary)
                        .frame(maxWidth: 240)
                        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: loading.fraction)
                }
                Text(verbatim: line)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: line))
            .accessibilityValue(Text(verbatim: loading.showsProgress ? loading.percentText() : ""))
            .accessibilityIdentifier("loading.progress")
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, elapsed: Double) {
        func point(_ p: ScreenPoint) -> CGPoint {
            CGPoint(x: p.x * size.width, y: p.y * size.height)
        }
        let routes = LoadingRoutes.routes
        for (index, route) in routes.enumerated() {
            var track = Path()
            track.addLines(route.stations.map(point))
            context.stroke(track, with: .color(Palette.lineColor(LineID(rawValue: index))), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
        }
        for station in Set(routes.flatMap(\.stations)) {
            let dot = Path(ellipseIn: CGRect(origin: point(station), size: .zero).insetBy(dx: -6, dy: -6))
            context.fill(dot, with: .color(Theme.panel))
            context.stroke(dot, with: .color(Theme.textPrimary), lineWidth: 2.5)
        }
        var glyph = context.resolve(MapGlyph.train.image)
        glyph.shading = .color(Theme.onAccent)
        for route in routes {
            let at = point(LoadingRoutes.train(of: route, elapsed: elapsed, reduceMotion: reduceMotion))
            let disc = Path(ellipseIn: CGRect(origin: at, size: .zero).insetBy(dx: -14, dy: -14))
            context.fill(disc, with: .color(Theme.accent))
            context.stroke(disc, with: .color(Theme.onAccent), lineWidth: 2)
            context.draw(glyph, in: CGRect(origin: at, size: .zero).insetBy(dx: -9, dy: -9))
        }
    }
}
