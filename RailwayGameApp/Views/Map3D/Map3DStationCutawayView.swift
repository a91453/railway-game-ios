import GameCore
import GamePresentation
import MetalKit
import os
import SwiftUI
import UIKit

// Decision 2516: the station cutaway on iOS, as Android's
// `StationCutawayScreen.kt` (decision 1853): a station of several storeys to
// turn round, take apart, cut through and walk. What to draw, in which order
// and what it says are GamePresentation's (``Map3DStationCutaway``); here is
// the screen and the Metal view of its own, which draws only when something
// changed and is gone with the screen.

/// The station panel's way in: shown for a station that has a cutaway, and
/// nothing at all for any other.
struct StationCutawaySection: View {
    let session: GameSession
    let station: Station
    let open: (StationCutawayOpening) -> Void

    var body: some View {
        if let exhibit = session.stationCutaway(of: station.id) {
            let language = session.language
            Section {
                Button {
                    open(StationCutawayOpening(exhibit: exhibit, stationName: station.name))
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: Map3DStationCutawayText.title(in: language))
                            Text(verbatim: Map3DStationCutawayText.openHint(in: language))
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    } icon: {
                        Image(systemName: "square.3.layers.3d.down.right")
                            .foregroundStyle(Theme.primary)
                    }
                }
                .accessibilityIdentifier("station.cutaway.open")
            }
        }
    }
}

/// The cutaway asked for: kept as it was opened, whatever is selected since.
struct StationCutawayOpening: Identifiable {
    let exhibit: Map3DStationCutaway.Exhibit
    let stationName: String
    var id: String { exhibit.id }
}

/// The station cutaway over the whole screen.
struct StationCutawayScreen: View {
    private enum Loaded {
        case loading, unavailable
        case ready(Map3DStationCutaway.Model)
    }

    let opening: StationCutawayOpening
    let language: DisplayLanguage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.alongTheme) private var theme
    @State private var loaded = Loaded.loading
    @State private var state = Map3DStationCutaway.State()
    /// Whether the storeys go to where `state` has them, or a finger on the
    /// slider has them there already.
    @State private var glides = true
    @State private var viewpoint = Map3DStationCutaway.Viewpoint.whole
    /// The upright cut's line, kept while there is no cut.
    @State private var section = 0
    /// The room under the title.
    @State private var room = CGSize.zero

    var body: some View {
        VStack(spacing: 0) {
            header
            let isBeside = room.width > room.height && room.width >= 560
            let layout = isBeside ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                stage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                ScrollView {
                    StationCutawayControls(exhibit: opening.exhibit, language: language, toggles: toggles, state: state,
                                           section: $section, change: change)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                }
                .frame(width: isBeside ? 300 : nil, height: isBeside ? nil : room.height * 0.46)
                .background(theme.colors.surfaceCard)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Its measuring closure is sendable, not a GeometryReader's,
            // which SwiftUI may call off the main thread (CRASHSWEEP-2).
            .onGeometryChange(for: CGSize.self) { @Sendable proxy in proxy.size } action: { room = $0 }
        }
        .background(theme.colors.canvasBackdrop.ignoresSafeArea())
        .task {
            let exhibit = opening.exhibit
            // Off the main thread: the model's meshes are decoded here.
            let decoding = Task.detached(priority: .userInitiated) { Task.isCancelled ? nil : exhibit.model() }
            let model = await withTaskCancellationHandler { await decoding.value } onCancel: { decoding.cancel() }
            guard !Task.isCancelled else { return }
            loaded = model.map(Loaded.ready) ?? .unavailable
        }
    }

    private var toggles: [Map3DStationCutaway.PartToggle] {
        if case .ready(let model) = loaded { model.toggles } else { [] }
    }

    private func change(_ next: Map3DStationCutaway.State, glides moves: Bool) {
        glides = moves
        state = next
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: Map3DStationCutawayText.title(in: language))
                    .font(theme.typography.panelTitle)
                    .foregroundStyle(theme.colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: opening.stationName)
                    .font(theme.typography.bodyCompact)
                    .foregroundStyle(theme.colors.textSecondary)
            }
            Spacer(minLength: 8)
            StationCutawayIconButton(title: Map3DStationCutawayText.close(in: language), systemImage: "xmark", identifier: "station.cutaway.close") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var stage: some View {
        switch loaded {
        case .loading:
            ProgressView {
                Text(verbatim: Map3DStationCutawayText.loading(in: language))
            }
        case .unavailable:
            unavailable
        case .ready(let model):
            StationCutawayStage(plan: opening.exhibit.plan, model: model, state: state, glides: glides, language: language,
                                viewpoint: $viewpoint, unavailable: { loaded = .unavailable })
        }
    }

    private var unavailable: some View {
        Text(verbatim: Map3DStationCutawayText.unavailable(in: language))
            .font(theme.typography.cardTitle)
            .foregroundStyle(theme.colors.textSecondary)
            .multilineTextAlignment(.center)
            .padding(24)
            .accessibilityIdentifier("station.cutaway.unavailable")
    }
}

// MARK: - The picture

/// Where the labels stand on the picture last drawn.
@MainActor
@Observable
final class StationCutawayLabelState {
    fileprivate(set) var placed: [Map3DStationCutaway.ScreenLabel] = []
}

private struct StationCutawayStage: View {
    let plan: Map3DStationCutaway.Plan
    let model: Map3DStationCutaway.Model
    let state: Map3DStationCutaway.State
    let glides: Bool
    let language: DisplayLanguage
    @Binding var viewpoint: Map3DStationCutaway.Viewpoint
    let unavailable: () -> Void
    @State private var labels = StationCutawayLabelState()
    @ScaledMetric(relativeTo: .caption) private var labelWidth = 32.0
    @ScaledMetric(relativeTo: .caption) private var labelHeight = 22.0

    private typealias Text3D = Map3DStationCutawayText
    private typealias Viewpoint = Map3DStationCutaway.Viewpoint

    /// Larger text, but not so large that the labels hide the station.
    private var labelSize: CGSize { CGSize(width: min(labelWidth, 52), height: min(labelHeight, 36)) }

    var body: some View {
        StationCutawayMetal(plan: plan, model: model, state: state, glides: glides, labelSize: labelSize, labels: labels, viewpoint: $viewpoint,
                            unavailable: unavailable)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: Text3D.view(in: language)))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("station.cutaway.view")
            .overlay { StationCutawayLabels(labels: labels, size: labelSize) }
            .overlay(alignment: .bottom) { buttons }
            .clipped()
    }

    /// The same moves without a gesture.
    private var buttons: some View {
        HStack(spacing: 8) {
            StationCutawayIconButton(title: Text3D.turnLeft(in: language), systemImage: "arrow.counterclockwise", identifier: "station.cutaway.turnLeft") {
                viewpoint.turn(by: -Viewpoint.turnStep)
            }
            StationCutawayIconButton(title: Text3D.turnRight(in: language), systemImage: "arrow.clockwise", identifier: "station.cutaway.turnRight") {
                viewpoint.turn(by: Viewpoint.turnStep)
            }
            StationCutawayIconButton(title: Text3D.zoomIn(in: language), systemImage: "plus", identifier: "station.cutaway.zoomIn") {
                viewpoint.zoom(by: Viewpoint.zoomStep)
            }
            StationCutawayIconButton(title: Text3D.zoomOut(in: language), systemImage: "minus", identifier: "station.cutaway.zoomOut") {
                viewpoint.zoom(by: 1 / Viewpoint.zoomStep)
            }
            StationCutawayIconButton(title: Text3D.reset(in: language), systemImage: "arrow.up.left.and.arrow.down.right", identifier: "station.cutaway.reset") {
                viewpoint = .whole
            }
        }
        .padding(.bottom, 8)
    }
}

/// The storeys' codes and the exits' numbers. The controls say the storeys
/// to VoiceOver, so these are drawn only.
private struct StationCutawayLabels: View {
    let labels: StationCutawayLabelState
    let size: CGSize
    @Environment(\.alongTheme) private var theme

    var body: some View {
        ZStack {
            Color.clear
            ForEach(labels.placed) { item in
                label(item.label)
                    .position(x: CGFloat(item.x), y: CGFloat(item.y))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func label(_ label: Map3DStationCutaway.Label) -> some View {
        let isExit: Bool, isStepFree: Bool
        switch label.kind {
        case .storey: (isExit, isStepFree) = (false, false)
        case .exit(_, let stepFree): (isExit, isStepFree) = (true, stepFree)
        }
        let shape = RoundedRectangle(cornerRadius: isExit ? 5 : size.height / 2, style: .continuous)
        return Text(verbatim: label.text)
            .font(.caption.bold().monospacedDigit())
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .foregroundStyle(isExit ? theme.colors.badgeStationInk : theme.colors.textPrimary)
            .frame(width: size.width, height: size.height)
            .background(isExit ? theme.colors.badgeStationGold : theme.colors.surfaceHud, in: shape)
            // An exit with no steps has the frame of the step-free walk.
            .overlay(shape.strokeBorder(isStepFree ? theme.colors.accentTeal : theme.colors.borderStrong, lineWidth: isStepFree ? 2 : 1))
    }
}

private struct StationCutawayIconButton: View {
    let title: String
    let systemImage: String
    let identifier: String
    let action: () -> Void
    @Environment(\.alongTheme) private var theme

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.headline)
                .foregroundStyle(theme.colors.textPrimary)
                .frame(width: 44, height: 44)
                .background(theme.colors.surfaceHud, in: Circle())
                .overlay(Circle().strokeBorder(theme.colors.borderStrong, lineWidth: 1))
        }
        .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 44, height: 44)))
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: systemImage) }
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - The controls

private struct StationCutawayControls: View {
    let exhibit: Map3DStationCutaway.Exhibit
    let language: DisplayLanguage
    let toggles: [Map3DStationCutaway.PartToggle]
    let state: Map3DStationCutaway.State
    @Binding var section: Int
    let change: (_ next: Map3DStationCutaway.State, _ glides: Bool) -> Void
    @Environment(\.alongTheme) private var theme

    private typealias Text3D = Map3DStationCutawayText

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            solo
            storeys
            explode
            if !toggles.isEmpty { parts }
            cut
            walks
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// `state` with `edit` made to it, shown.
    private func edit(glides: Bool = true, _ edit: (inout Map3DStationCutaway.State) -> Void) {
        var next = state
        edit(&next)
        change(next, glides)
    }

    private var solo: some View {
        group(Text3D.solo(in: language)) {
            ChipFlow(spacing: 8) {
                chip(Text3D.allStoreys(in: language), isOn: state.solo == nil, identifier: "station.cutaway.solo.all") {
                    edit { $0.showAllStoreys() }
                }
                ForEach(exhibit.plan.storeys, id: \.id) { storey in
                    chip("\(storey.id.rawValue) \(exhibit.storeyName(storey.id, in: language))", isOn: state.solo == storey.id,
                         identifier: "station.cutaway.solo.\(storey.id.rawValue)") {
                        edit { $0.toggleSolo(storey.id) }
                    }
                }
            }
        }
    }

    private var storeys: some View {
        group(Text3D.storeys(in: language)) {
            ChipFlow(spacing: 8) {
                ForEach(exhibit.plan.storeys, id: \.id) { storey in
                    chip(storey.id.rawValue, spoken: "\(storey.id.rawValue) \(exhibit.storeyName(storey.id, in: language))",
                         isOn: state.shows(storey.id), identifier: "station.cutaway.storey.\(storey.id.rawValue)") {
                        edit { $0.toggle(storey.id) }
                    }
                }
            }
            // One alone goes before these switches, and leaves them as they were.
            .disabled(state.solo != nil)
        }
    }

    private var explode: some View {
        group(Text3D.explode(in: language)) {
            slider(Text3D.explode(in: language), value: state.explode, in: 0...1, identifier: "station.cutaway.explode") { value in
                edit(glides: false) { $0.explode = value }
            }
            let isApart = state.explode > 0
            AlongActionButton(isApart ? Text3D.together(in: language) : Text3D.apart(in: language),
                              systemImage: isApart ? "arrow.down.right.and.arrow.up.left" : "arrow.up.and.down", style: .secondary, expands: true) {
                edit { $0.explode = isApart ? 0 : 1 }
            }
            .accessibilityIdentifier("station.cutaway.apart")
        }
    }

    private var parts: some View {
        group(Text3D.parts(in: language)) {
            ChipFlow(spacing: 8) {
                ForEach(toggles, id: \.self) { part in
                    chip(part.name(in: language), isOn: !state.hiddenParts.contains(part), identifier: "station.cutaway.part.\(part)") {
                        edit { $0.toggle(part) }
                    }
                }
            }
        }
    }

    /// One cut at a time: moving one slider puts the other back.
    private var cut: some View {
        let upright: Float, level: Float
        switch state.clip?.axis {
        case .section: (upright, level) = (state.clip?.position ?? -1, -1)
        case .height: (upright, level) = (-1, state.clip?.position ?? -1)
        case nil: (upright, level) = (-1, -1)
        }
        func move(_ axis: Map3DStationCutaway.ClipAxis, to position: Float) {
            edit { $0.clip = position <= -1 ? nil : Map3DStationCutaway.Clip(axis: axis, position: position) }
        }
        return group(Text3D.cut(in: language)) {
            caption(Text3D.cutUpright(in: language))
            ChipFlow(spacing: 8) {
                ForEach(Array(exhibit.plan.sections.indices), id: \.self) { index in
                    chip(exhibit.sectionName(index, in: language), isOn: section == index, identifier: "station.cutaway.section.\(index)") {
                        section = index
                        if upright > -1 { move(.section(index), to: upright) }
                    }
                }
            }
            slider(Text3D.cutUpright(in: language), value: upright, in: -1...1, identifier: "station.cutaway.cutUpright") { move(.section(section), to: $0) }
            caption(Text3D.cutLevel(in: language))
            slider(Text3D.cutLevel(in: language), value: level, in: -1...1, identifier: "station.cutaway.cutLevel") { move(.height, to: $0) }
        }
    }

    private var walks: some View {
        group(Text3D.walks(in: language)) {
            ChipFlow(spacing: 8) {
                ForEach(Array(exhibit.plan.routes.indices), id: \.self) { index in
                    chip(exhibit.walkName(index, in: language), isOn: state.route == index, identifier: "station.cutaway.walk.\(index)") {
                        edit { $0.toggleRoute(index) }
                    }
                }
            }
            if let index = state.route, exhibit.plan.routes.indices.contains(index) {
                caption(exhibit.plan.routes[index].summary(in: language))
                    .accessibilityIdentifier("station.cutaway.walkLength")
            }
        }
    }

    // MARK: Pieces of it

    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: title)
                .font(theme.typography.cardTitle)
                .foregroundStyle(theme.colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text)
            .font(theme.typography.bodyCompact)
            .foregroundStyle(theme.colors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func chip(_ title: String, spoken: String? = nil, isOn: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(theme.typography.chipLabel)
        }
        .buttonStyle(StationCutawayChipStyle(isOn: isOn))
        .accessibilityLabel(Text(verbatim: spoken ?? title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func slider(_ title: String, value: Float, in range: ClosedRange<Float>, identifier: String, move: @escaping (Float) -> Void) -> some View {
        let share = Double((value - range.lowerBound) / (range.upperBound - range.lowerBound))
        let said = share.formatted(.percent.precision(.fractionLength(0)))
        return HStack(spacing: 10) {
            // The value stays the state's own: one slider moves the other back.
            Slider(value: Binding(get: { value }, set: move), in: range) {
                Text(verbatim: title)
            }
            .tint(theme.colors.accentTeal)
            .frame(minHeight: 44)
            .accessibilityValue(Text(verbatim: said))
            .accessibilityIdentifier(identifier)
            Text(verbatim: said)
                .font(theme.typography.metricValue)
                .foregroundStyle(theme.colors.textSecondary)
                .frame(minWidth: 48, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}

/// A chip, on or off, touched over 44 points.
private struct StationCutawayChipStyle: ButtonStyle {
    let isOn: Bool
    @Environment(\.alongTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let isFilled = isOn && isEnabled
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .multilineTextAlignment(.leading)
            .foregroundStyle(isFilled ? theme.colors.onAccentTeal : isEnabled ? theme.colors.textSecondary : theme.colors.textTertiary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minWidth: 44, minHeight: 44)
            .background(isFilled ? theme.colors.accentTeal : theme.colors.surfaceInset, in: shape)
            .overlay(shape.strokeBorder(isFilled ? theme.colors.accentTeal : theme.colors.borderStrong, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: configuration.isPressed)
            .contentShape(shape)
            .pressSound(.uiToggle, isPressed: configuration.isPressed)
    }
}

// MARK: - Metal

/// The Metal view in SwiftUI, with its gestures: one finger turns the
/// station, two move and zoom it, a trackpad's or a mouse's scroll zooms it.
private struct StationCutawayMetal: UIViewRepresentable {
    let plan: Map3DStationCutaway.Plan
    let model: Map3DStationCutaway.Model
    let state: Map3DStationCutaway.State
    let glides: Bool
    let labelSize: CGSize
    let labels: StationCutawayLabelState
    @Binding var viewpoint: Map3DStationCutaway.Viewpoint
    let unavailable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(viewpoint: $viewpoint) }

    func makeUIView(context: Context) -> UIView {
        let colors = context.environment.alongTheme.colors
        guard let view = Map3DStationCutawayMetalView(plan: plan, model: model, colours: .init(colors, in: context.environment)) else {
            // Not while SwiftUI is making its views.
            Task { @MainActor in unavailable() }
            return UIView()
        }
        view.onLabels = { [weak labels] placed in
            if let labels, labels.placed != placed { labels.placed = placed }
        }
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.viewpoint = $viewpoint
        guard let view = uiView as? Map3DStationCutawayMetalView else { return }
        view.reduceMotion = context.environment.accessibilityReduceMotion
        view.colours = .init(context.environment.alongTheme.colors, in: context.environment)
        view.labelSize = labelSize
        view.viewpoint = viewpoint
        view.show(state, glides: glides)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        (uiView as? Map3DStationCutawayMetalView)?.stop()
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var viewpoint: Binding<Map3DStationCutaway.Viewpoint>

        init(viewpoint: Binding<Map3DStationCutaway.Viewpoint>) { self.viewpoint = viewpoint }

        func attach(to view: UIView) {
            let turn = UIPanGestureRecognizer(target: self, action: #selector(turn(_:)))
            turn.maximumNumberOfTouches = 1
            let move = UIPanGestureRecognizer(target: self, action: #selector(move(_:)))
            move.minimumNumberOfTouches = 2
            move.maximumNumberOfTouches = 2
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
            let scroll = UIPanGestureRecognizer(target: self, action: #selector(scroll(_:)))
            scroll.allowedScrollTypesMask = .all
            scroll.allowedTouchTypes = []
            for recognizer in [turn, move, pinch, scroll] as [UIGestureRecognizer] {
                recognizer.delegate = self
                view.addGestureRecognizer(recognizer)
            }
        }

        /// Two fingers move and zoom at once.
        func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            one.view === other.view
        }

        /// How far `pan` went since the last time.
        private func step(of pan: UIPanGestureRecognizer) -> CGPoint {
            let step = pan.translation(in: pan.view)
            pan.setTranslation(.zero, in: pan.view)
            return step
        }

        @objc private func turn(_ pan: UIPanGestureRecognizer) {
            let step = step(of: pan), perPoint = Map3DStationCutaway.Viewpoint.turnPerPoint
            viewpoint.wrappedValue.turn(by: step.x * perPoint, height: step.y * perPoint)
        }

        @objc private func move(_ pan: UIPanGestureRecognizer) {
            let step = step(of: pan)
            guard let size = pan.view?.bounds.size else { return }
            viewpoint.wrappedValue.pan(x: step.x, y: step.y, viewport: (Float(size.width), Float(size.height)))
        }

        @objc private func pinch(_ pinch: UIPinchGestureRecognizer) {
            viewpoint.wrappedValue.zoom(by: pinch.scale)
            pinch.scale = 1
        }

        @objc private func scroll(_ pan: UIPanGestureRecognizer) {
            viewpoint.wrappedValue.zoom(by: exp(step(of: pan).y * 0.005))
        }
    }
}

/// Draws the station cutaway. Each piece's mesh is uploaded once; what the
/// player chooses only moves, hides, cuts and orders them
/// (``Map3DStationCutaway/Plan/drawOrder(of:in:eye:)``). It draws a frame
/// when something changed, and one after another only while the storeys move
/// or a walk's light runs.
final class Map3DStationCutawayMetalView: MTKView {
    struct Colours: Equatable {
        let background: SIMD3<Double>
        let route: UInt32
        let light: UInt32

        init(_ colors: AlongColors, in environment: EnvironmentValues) {
            let back = colors.canvasBackdrop.resolve(in: environment)
            // The target is sRGB, and its clear colour linear.
            background = SIMD3(Double(back.linearRed), Double(back.linearGreen), Double(back.linearBlue))
            func packed(_ color: Color) -> UInt32 {
                let color = color.resolve(in: environment)
                func channel(_ value: Float) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
                return Map3DColor.rgb(channel(color.red) << 16 | channel(color.green) << 8 | channel(color.blue))
            }
            route = packed(colors.accentTeal)
            light = packed(colors.accentAmber)
        }
    }

    /// `Map3DCutawayUniforms` in `Map3DStationCutaway.metal`.
    private struct Uniforms {
        var viewProjection: simd_float4x4
        var clip: SIMD4<Float>
        var offset: SIMD4<Float>
        static let noCut = SIMD4<Float>(0, 0, 0, 1)
    }

    private struct Buffers {
        let vertices: MTLBuffer
        let indices: MTLBuffer
        let count: Int

        init?(_ device: MTLDevice, vertices: [Map3DStationCutaway.Vertex], indices: [UInt16]) {
            guard !vertices.isEmpty, !indices.isEmpty,
                  let corners = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<Map3DStationCutaway.Vertex>.stride),
                  let order = device.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt16>.stride) else { return nil }
            self.vertices = corners
            self.indices = order
            count = indices.count
        }
    }

    private let plan: Map3DStationCutaway.Plan
    private let model: Map3DStationCutaway.Model
    private let queue: MTLCommandQueue
    private let solidPipeline: MTLRenderPipelineState
    private let glassPipeline: MTLRenderPipelineState
    private let writesDepth: MTLDepthStencilState
    private let readsDepth: MTLDepthStencilState
    private let overAll: MTLDepthStencilState
    private var pieces: [Buffers]
    private var walkIndices: MTLBuffer?
    private var light: Buffers?

    /// The labels of the picture just drawn.
    var onLabels: (([Map3DStationCutaway.ScreenLabel]) -> Void)?
    var reduceMotion = false { didSet { if reduceMotion != oldValue { changed() } } }
    var labelSize = CGSize(width: 32, height: 22) { didSet { if labelSize != oldValue { changed() } } }
    var viewpoint = Map3DStationCutaway.Viewpoint.whole { didSet { if viewpoint != oldValue { changed() } } }
    var colours: Colours {
        didSet {
            guard colours != oldValue else { return }
            takeColours()
            changed()
        }
    }

    private var state = Map3DStationCutaway.State()
    /// The storeys' move: how far apart they are drawn, and where it began.
    private var explodeShown: Float = 0
    private var explodeFrom: Float = 0
    private var explodeBegan: CFTimeInterval?
    private var routeBegan: CFTimeInterval?
    private var isAway = false
    private var isStopped = false
    /// Decision 2598: tracks the latest submitted command buffer on `queue`
    /// without retaining `self`, drained before backgrounding or stopping.
    private struct CommandBufferRef: @unchecked Sendable {
        let buffer: MTLCommandBuffer
    }
    private struct SubmittedCommandBox: Sendable {
        var command: CommandBufferRef?
        var id: UInt64 = 0
    }
    private let lastSubmittedCommands = OSAllocatedUnfairLock(initialState: SubmittedCommandBox())
    /// Decision 2598: last label snapshot dispatched to SwiftUI and pending
    /// deferred delivery task (prevents synchronous `@Observable` writes
    /// inside `draw(_:)` during drag gestures).
    private static let labelMoveThreshold: Float = 0.5
    private var lastSentLabels: [Map3DStationCutaway.ScreenLabel] = []
    private var pendingLabelsTask: Task<Void, Never>?

    init?(plan: Map3DStationCutaway.Plan, model: Map3DStationCutaway.Model, colours: Colours) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary(),
              let vertex = library.makeFunction(name: "map3dCutawayVertex"), let fragment = library.makeFunction(name: "map3dCutawayFragment") else { return nil }
        // sRGB, so that glass over glass mixes as light does.
        let format = MTLPixelFormat.bgra8Unorm_srgb, depthFormat = MTLPixelFormat.depth32Float
        let samples = device.supportsTextureSampleCount(4) ? 4 : 1

        func pipeline(blends: Bool) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            descriptor.rasterSampleCount = samples
            descriptor.depthAttachmentPixelFormat = depthFormat
            if let target = descriptor.colorAttachments[0] {
                target.pixelFormat = format
                target.isBlendingEnabled = blends
                target.sourceRGBBlendFactor = .one
                target.sourceAlphaBlendFactor = .one
                target.destinationRGBBlendFactor = .oneMinusSourceAlpha
                target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        // Reversed depth (decision 342): 1 at the near plane.
        func depth(_ compare: MTLCompareFunction, writes: Bool) -> MTLDepthStencilState? {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.depthCompareFunction = compare
            descriptor.isDepthWriteEnabled = writes
            return device.makeDepthStencilState(descriptor: descriptor)
        }
        let buffers = model.meshes.compactMap { Buffers(device, vertices: $0.vertices, indices: $0.indices) }
        let legs = plan.routes.map { $0.waypoints.count - 1 }.max() ?? 0
        let walk = Map3DStationCutaway.walkIndices(legs: legs)
        guard buffers.count == model.meshes.count, let solidPipeline = pipeline(blends: false), let glassPipeline = pipeline(blends: true),
              let writesDepth = depth(.greaterEqual, writes: true), let readsDepth = depth(.greaterEqual, writes: false),
              let overAll = depth(.always, writes: false) else { return nil }
        self.plan = plan
        self.model = model
        self.queue = queue
        self.solidPipeline = solidPipeline
        self.glassPipeline = glassPipeline
        self.writesDepth = writesDepth
        self.readsDepth = readsDepth
        self.overAll = overAll
        self.colours = colours
        pieces = buffers
        walkIndices = walk.isEmpty ? nil : device.makeBuffer(bytes: walk, length: walk.count * MemoryLayout<UInt16>.stride)
        super.init(frame: .zero, device: device)
        colorPixelFormat = format
        depthStencilPixelFormat = depthFormat
        // As the 3D map's (decision 1690): never kept past the frame.
        #if !targetEnvironment(simulator)
        depthStencilStorageMode = .memoryless
        #endif
        sampleCount = samples
        clearDepth = 0
        preferredFramesPerSecond = 60
        isMultipleTouchEnabled = true
        takeColours()
        // Decision 2598: stop GPU commits on resign active, drain in-flight
        // commands before backgrounding, and drop drawables on memory warning.
        isAway = UIApplication.shared.applicationState == .background
        NotificationCenter.default.addObserver(self, selector: #selector(appWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appLeft), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appReturned), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(memoryRunsShort), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        updatePace()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("made in code only") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// Shows the station as `next` has it; with `glides` the storeys go
    /// there, else they are there at once.
    func show(_ next: Map3DStationCutaway.State, glides: Bool) {
        guard next != state else { return }
        if next.route != state.route { routeBegan = nil }
        if !glides {
            explodeShown = next.explode
            explodeBegan = nil
        } else if next.explode != state.explode {
            explodeFrom = explodeShown
            explodeBegan = nil
        }
        state = next
        changed()
    }

    /// The screen is gone: no frame after this one, and its memory given
    /// back now rather than when the last reference to the view goes.
    func stop() {
        isStopped = true
        pendingLabelsTask?.cancel()
        pendingLabelsTask = nil
        lastSentLabels = []
        onLabels = nil
        updatePace()
        NotificationCenter.default.removeObserver(self)
        drainSubmittedCommands()
        pieces = []
        walkIndices = nil
        light = nil
        releaseDrawables()
    }

    // MARK: When to draw

    private var isMoving: Bool { explodeShown != state.explode || (state.route != nil && !reduceMotion) }

    /// One frame after another only while something moves; none while the
    /// app is away or the view on no screen.
    private func updatePace() {
        let runs = isMoving && !isAway && !isStopped && window != nil
        if enableSetNeedsDisplay == runs { enableSetNeedsDisplay = !runs }
        if isPaused == runs { isPaused = !runs }
    }

    private func changed() {
        guard !isStopped else { return }
        updatePace()
        if isPaused && !isAway && UIApplication.shared.applicationState != .background { setNeedsDisplay() }
    }

    private func commitTracked(_ commands: MTLCommandBuffer) {
        let tracker = lastSubmittedCommands
        let ref = CommandBufferRef(buffer: commands)
        let token = tracker.withLock { box -> UInt64 in
            box.id &+= 1
            box.command = ref
            return box.id
        }
        commands.addCompletedHandler { @Sendable _ in
            tracker.withLock { box in
                if box.id == token { box.command = nil }
            }
        }
        commands.commit()
    }

    private func drainSubmittedCommands() {
        let pending = lastSubmittedCommands.withLock { box -> CommandBufferRef? in
            let command = box.command
            box.command = nil
            return command
        }
        pending?.buffer.waitUntilCompleted()
    }

    private static func shouldUpdateLabels(
        _ next: [Map3DStationCutaway.ScreenLabel],
        from previous: [Map3DStationCutaway.ScreenLabel]
    ) -> Bool {
        guard next.count == previous.count else { return true }
        for (lhs, rhs) in zip(next, previous) {
            if lhs.label != rhs.label { return true }
            if abs(lhs.x - rhs.x) > labelMoveThreshold || abs(lhs.y - rhs.y) > labelMoveThreshold {
                return true
            }
        }
        return false
    }

    @objc private func appWillResignActive() {
        isAway = true
        updatePace()
    }

    @objc private func appDidBecomeActive() {
        isAway = false
        changed()
    }

    @objc private func appLeft() {
        isAway = true
        updatePace()
        drainSubmittedCommands()
        releaseDrawables()
    }

    @objc private func appReturned() {
        isAway = false
        changed()
    }

    @objc private func memoryRunsShort() {
        releaseDrawables()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        changed()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        changed()
    }

    // MARK: Drawing

    private func takeColours() {
        clearColor = MTLClearColor(red: colours.background.x, green: colours.background.y, blue: colours.background.z, alpha: 1)
        guard let device else { return }
        let ball = Map3DStationCutaway.walkLight(color: colours.light)
        light = Buffers(device, vertices: ball.vertices, indices: ball.indices)
    }

    override func draw(_ rect: CGRect) {
        guard !isStopped, !isAway, UIApplication.shared.applicationState != .background,
              bounds.width > 0, bounds.height > 0,
              let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime()
        if explodeShown != state.explode {
            let began = explodeBegan ?? now
            explodeBegan = began
            explodeShown = Map3DStationCutaway.explode(after: now - began, from: explodeFrom, to: state.explode, reduceMotion: reduceMotion)
        }
        var shown = state
        shown.explode = explodeShown
        let camera = viewpoint.camera(viewport: (Float(bounds.width), Float(bounds.height)))
        let matrix = camera.viewProjection
        var uniforms = Uniforms(viewProjection: simd_float4x4(matrix), clip: Uniforms.noCut, offset: .zero)

        // Both sides of every face: a wall is looked at from either.
        encoder.setCullMode(.none)
        encoder.setRenderPipelineState(solidPipeline)
        encoder.setDepthStencilState(writesDepth)
        let cut = plan.clipPlane(in: shown)?.vector ?? Uniforms.noCut
        var isGlass = false
        for item in plan.drawOrder(of: model.pieces, in: shown, eye: camera.eye) where pieces.indices.contains(item.piece) {
            if item.isTranslucent, !isGlass {
                isGlass = true
                encoder.setRenderPipelineState(glassPipeline)
                encoder.setDepthStencilState(readsDepth)
            }
            uniforms.clip = item.isCut ? cut : Uniforms.noCut
            uniforms.offset.y = item.lift
            draw(pieces[item.piece], uniforms, with: encoder)
        }
        drawWalk(shown, uniforms: uniforms, at: now, with: encoder)
        encoder.endEncoding()
        commands.present(drawable)
        commitTracked(commands)

        if onLabels != nil {
            let placed = Map3DStationCutaway.place(plan.labels(in: shown), camera: camera, width: Float(labelSize.width), height: Float(labelSize.height))
            if Self.shouldUpdateLabels(placed, from: lastSentLabels) {
                lastSentLabels = placed
                pendingLabelsTask?.cancel()
                pendingLabelsTask = Task { @MainActor [weak self] in
                    guard let self, !self.isStopped, !Task.isCancelled else { return }
                    self.onLabels?(placed)
                }
            }
        }
        updatePace()
    }

    private func draw(_ mesh: Buffers, _ uniforms: Uniforms, with encoder: MTLRenderCommandEncoder) {
        var uniforms = uniforms
        encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: .uint16, indexBuffer: mesh.indices, indexBufferOffset: 0)
    }

    /// The walk and its light, over everything and uncut.
    private func drawWalk(_ shown: Map3DStationCutaway.State, uniforms: Uniforms, at now: CFTimeInterval, with encoder: MTLRenderCommandEncoder) {
        guard let line = plan.routeLine(in: shown), line.points.count > 1, let walkIndices else { return }
        var uniforms = uniforms
        uniforms.clip = Uniforms.noCut
        uniforms.offset = .zero
        encoder.setRenderPipelineState(solidPipeline)
        encoder.setDepthStencilState(overAll)
        // Under setVertexBytes' 4 KB (Map3DStationCutawayViewerTests), so
        // there is no buffer the GPU may still be reading.
        let corners = Map3DStationCutaway.walkVertices(line, color: colours.route)
        encoder.setVertexBytes(corners, length: corners.count * MemoryLayout<Map3DStationCutaway.Vertex>.stride, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: (line.points.count - 1) * 36, indexType: .uint16, indexBuffer: walkIndices, indexBufferOffset: 0)

        let began = routeBegan ?? now
        routeBegan = began
        // With Reduce Motion the light stands at the walk's end.
        let share = reduceMotion ? 1 : Map3DStationCutaway.routeShare(after: now - began)
        guard let light, let at = line.point(at: share) else { return }
        uniforms.offset = SIMD4(at.x, at.y, at.z, 0)
        draw(light, uniforms, with: encoder)
    }
}

private extension simd_float4x4 {
    init(_ matrix: Map3DMatrix) {
        let m = matrix.columns
        self.init(SIMD4(m[0], m[1], m[2], m[3]), SIMD4(m[4], m[5], m[6], m[7]), SIMD4(m[8], m[9], m[10], m[11]), SIMD4(m[12], m[13], m[14], m[15]))
    }
}
