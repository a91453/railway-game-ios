import GameCore
import GamePresentation
import SwiftUI

/// The whole map, small, over the map's bottom trailing corner (decision
/// 116): the ground, the track, the lines and the stations
/// (``MiniMap``), and either a frame round what the 2D map view shows or
/// (decision 1648) a live 3D camera origin dot and field-of-view fan. A tap
/// or a drag on it moves the map there. Folds away and stays folded or open
/// as the player left it (sharing ``openKey`` between 2D and 3D). On the 3D
/// map ``NetworkOverviewOpenButton`` beside it opens the whole network
/// (``NetworkOverviewPanel``, decision 1847).
struct MiniMapView: View {
    /// What indicator is drawn over the small map: the 2D viewport rectangle
    /// or the 3D camera's live position and field-of-view cone.
    enum Indicator: Equatable {
        case frame(WorldRegion)
        case cameraCone(MiniMapCameraPose?)
    }

    /// What it draws; `nil` until it has been worked out.
    let map: MiniMap?
    /// What viewport or 3D camera indicator to draw.
    let indicator: Indicator
    let language: DisplayLanguage
    /// Longer side of the small map, in points.
    let longestSide: Double
    /// Whether folding leaves a compact glass reopen button in the corner
    /// (false in 2D per decision 631, true in 3D where no layer sheet exists).
    let showsCollapsedButton: Bool
    let foldAccessibilityID: String
    let openAccessibilityID: String
    /// Called on tap (or immediate press in 2D) with the tapped world point.
    let onTapJump: (MiniMap.WorldPoint) -> Void
    /// Called continuously while dragging with the dragged world point.
    let onDragJump: (MiniMap.WorldPoint) -> Void
    /// In 3D, a tap waits for finger release to trigger a smooth camera flight
    /// while a drag switches to live tracking after moving past the tap slop.
    let defersTapToRelease: Bool
    /// Decision 1662: optional external fold handler used when a parent view
    /// (``Map3DMiniMapOverlay``) owns collapsed-vs-expanded presentation so
    /// collapsed rendering never observes live 3D camera poses.
    let onFold: (() -> Void)?

    /// The stored choice, shared with the layer list's switch.
    static let openKey = "map.minimap.open"
    @AppStorage(MiniMapView.openKey) private var isOpen = true
    @GestureState private var isJumpGestureActive = false
    @State private var isDraggingJump = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Decision 1751: the lines in the big map's colours: the player's
    /// palette, or the colour-blind-safe one while the system's
    /// Differentiate Without Colour is on (the stored choice unchanged).
    @AppStorage(LinePalette.key) private var linePalette: LinePalette = .standard
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    /// The small map's longer side, in points.
    static let longestSide = 120.0

    /// 2D map initializer: preserves the existing viewport frame and decision 631
    /// folding behavior with no collapsed corner button.
    init(
        map: MiniMap?,
        visible: WorldRegion,
        language: DisplayLanguage,
        onJump: @escaping (MiniMap.WorldPoint) -> Void
    ) {
        self.map = map
        self.indicator = .frame(visible)
        self.language = language
        self.longestSide = Self.longestSide
        self.showsCollapsedButton = false
        self.foldAccessibilityID = "map.minimap.fold"
        self.openAccessibilityID = "map.minimap.open"
        self.onTapJump = onJump
        self.onDragJump = onJump
        self.defersTapToRelease = false
        self.onFold = nil
    }

    /// Decision 1648 (`YEO-2`): 3D map initializer drawing the camera's live
    /// origin dot and field-of-view cone, with smooth flight on tap and live
    /// tracking on drag.
    init(
        map: MiniMap?,
        cameraPose: MiniMapCameraPose?,
        language: DisplayLanguage,
        longestSide: Double = MiniMapView.longestSide,
        showsCollapsedButton: Bool = true,
        foldAccessibilityID: String = "map3D.minimap.fold",
        openAccessibilityID: String = "map3D.minimap.open",
        onFold: (() -> Void)? = nil,
        onTap: @escaping (MiniMap.WorldPoint) -> Void,
        onDrag: @escaping (MiniMap.WorldPoint) -> Void
    ) {
        self.map = map
        self.indicator = .cameraCone(cameraPose)
        self.language = language
        self.longestSide = longestSide
        self.showsCollapsedButton = showsCollapsedButton
        self.foldAccessibilityID = foldAccessibilityID
        self.openAccessibilityID = openAccessibilityID
        self.onFold = onFold
        self.onTapJump = onTap
        self.onDragJump = onDrag
        self.defersTapToRelease = true
    }

    var body: some View {
        Group {
            // Decision 631: put away in 2D, it leaves no button on the map
            // (the layer list's "Overview Map" brings it back). In 3D there
            // is no layer list, so a compact reopen button brings it back.
            if onFold != nil {
                if let map {
                    content(map)
                }
            } else if isOpen, let map {
                content(map)
            } else if !isOpen, showsCollapsedButton, map != nil {
                MiniMapCollapsedButton(
                    language: language,
                    accessibilityID: openAccessibilityID
                ) {
                    isOpen = true
                }
                .transition(.pop(from: 0.6, anchor: .bottomTrailing, reduceMotion: reduceMotion))
            }
        }
        .animation(MotionRule.pop.layout(reduceMotion: reduceMotion), value: isOpen)
        .onChange(of: isJumpGestureActive) { _, active in
            if !active {
                isDraggingJump = false
            }
        }
        .onChange(of: isOpen) { _, open in
            if !open {
                isDraggingJump = false
            }
        }
        .onDisappear {
            isDraggingJump = false
        }
    }

    private var lookingPoint: MiniMap.WorldPoint? {
        switch indicator {
        case .frame(let visible):
            MiniMap.WorldPoint(
                x: (visible.minX + visible.maxX) / 2,
                y: (visible.minY + visible.maxY) / 2
            )
        case .cameraCone(let pose):
            pose?.position
        }
    }

    private func content(_ map: MiniMap) -> some View {
        let size = MiniMap.size(of: map.region, longestSide: longestSide)
        let projection = MiniMapProjection(region: map.region, size: size)
        return ZStack(alignment: .topTrailing) {
            MiniMapCanvas(
                map: map, projection: projection,
                lineColours: map.lineColours(palette: linePalette.effective(differentiateWithoutColor: differentiateWithoutColor)),
                outlinesLines: differentiateWithoutColor
            )
                .equatable()
                .overlay {
                    switch indicator {
                    case .frame(let visible):
                        if let frame = projection.frame(of: visible) {
                            let rect = CGRect(
                                x: frame.topLeft.x, y: frame.topLeft.y,
                                width: max(4, frame.bottomRight.x - frame.topLeft.x),
                                height: max(4, frame.bottomRight.y - frame.topLeft.y)
                            )
                            Path(rect)
                                .stroke(Theme.primary, lineWidth: 1.5)
                                .allowsHitTesting(false)
                        }
                    case .cameraCone(let pose):
                        if let pose, let cone = projection.cameraCone(for: pose) {
                            MiniMapCameraConeOverlay(cone: cone)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isJumpGestureActive) { _, active, _ in
                            active = true
                        }
                        .onChanged { drag in
                            let worldPoint = projection.worldPoint(at: ScreenPoint(x: drag.location.x, y: drag.location.y))
                            if !defersTapToRelease {
                                onDragJump(worldPoint)
                                return
                            }
                            if !isDraggingJump {
                                let dx = Double(drag.translation.width), dy = Double(drag.translation.height)
                                if dx * dx + dy * dy >= 16 {
                                    isDraggingJump = true
                                    onDragJump(worldPoint)
                                }
                            } else {
                                onDragJump(worldPoint)
                            }
                        }
                        .onEnded { drag in
                            guard defersTapToRelease else { return }
                            let dx = Double(drag.translation.width), dy = Double(drag.translation.height)
                            let wasDragging = isDraggingJump || dx * dx + dy * dy >= 16
                            isDraggingJump = false
                            if !wasDragging {
                                let worldPoint = projection.worldPoint(at: ScreenPoint(x: drag.location.x, y: drag.location.y))
                                onTapJump(worldPoint)
                            }
                        }
                )
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: language.text("Overview map", "小地圖")))
                .accessibilityValue(Text(verbatim: MiniMapVoiceOver.summary(map: map, looking: lookingPoint, language: language)))
                .accessibilityHint(Text(verbatim: language.text("Use the actions to move the map.", "用動作移動地圖。")))
                .accessibilityActions {
                    ForEach(MiniMapVoiceOver.targets(map: map, language: language)) { target in
                        Button {
                            onTapJump(target.point)
                        } label: {
                            Text(verbatim: target.name)
                        }
                    }
                }
            Button {
                isDraggingJump = false
                if let onFold {
                    onFold()
                } else {
                    isOpen = false
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .frame(width: 22, height: 22)
                    // Decision 677: glass, but not `interactive`: pressed, it
                    // would swell past the small map's edge, which clips it.
                    .glassBackground(in: Circle())
            }
            .buttonStyle(CornerFoldButtonStyle())
            .accessibilityLabel(Text(verbatim: language.text("Hide the overview map", "收起小地圖")))
            .accessibilityIdentifier(foldAccessibilityID)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Theme.panelBorder, lineWidth: 1)
        )
        .transition(.pop(from: 0.6, anchor: .bottomTrailing, reduceMotion: reduceMotion))
    }
}

/// Decision 1662: compact reopen button shown when the 3D corner minimap is
/// folded, localized through the in-game ``DisplayLanguage`` and isolated from
/// live 3D camera pose updates.
struct MiniMapCollapsedButton: View {
    let language: DisplayLanguage
    let accessibilityID: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: "rectangle.inset.bottomright.filled")
                .font(.headline)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: language.text("Show the overview map", "顯示小地圖")))
        .accessibilityIdentifier(accessibilityID)
    }
}

/// Decision 1648 (`YEO-2`): live 3D camera origin dot and semi-transparent
/// field-of-view fan drawn over the 2D minimap canvas.
private struct MiniMapCameraConeOverlay: View {
    let cone: MiniMapCameraCone

    var body: some View {
        Canvas { context, _ in
            let apex = CGPoint(x: cone.apex.x, y: cone.apex.y)
            if cone.polygon.count >= 3 {
                var fan = Path()
                fan.addLines(cone.polygon.map { CGPoint(x: $0.x, y: $0.y) })
                fan.closeSubpath()
                let gradient = Gradient(colors: [
                    Theme.primary.opacity(0.42),
                    Theme.primary.opacity(0.08),
                ])
                context.fill(
                    fan,
                    with: .radialGradient(
                        gradient,
                        center: apex,
                        startRadius: 2,
                        endRadius: CGFloat(max(4, cone.radius))
                    )
                )
                if let leftEdge = cone.arcPoints.first, let rightEdge = cone.arcPoints.last {
                    var rays = Path()
                    rays.move(to: apex)
                    rays.addLine(to: CGPoint(x: leftEdge.x, y: leftEdge.y))
                    rays.move(to: apex)
                    rays.addLine(to: CGPoint(x: rightEdge.x, y: rightEdge.y))
                    context.stroke(rays, with: .color(Theme.primary.opacity(0.6)), lineWidth: 1)
                }
            }
            let haloRect = CGRect(x: apex.x - 4.25, y: apex.y - 4.25, width: 8.5, height: 8.5)
            context.fill(Path(ellipseIn: haloRect), with: .color(Theme.panel))
            let dotRect = CGRect(x: apex.x - 2.75, y: apex.y - 2.75, width: 5.5, height: 5.5)
            context.fill(Path(ellipseIn: dotRect), with: .color(Theme.primary))
        }
    }
}

/// The fold button, drawn 22 points round 3 in from the small map's
/// corner, touched over the corner's 44 by 44: the map clips anything
/// past its edge, so the area reaches only inward, over the map a drag
/// would move.
private struct CornerFoldButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .padding(3)
            .padding([.leading, .bottom], 16)
            .contentShape(Rectangle())
            .padding([.leading, .bottom], -16)
    }
}

/// The small map's drawing, redrawn only when what it draws changes, not
/// when the frame moves.
private struct MiniMapCanvas: View, Equatable {
    let map: MiniMap
    let projection: MiniMapProjection
    /// Decision 1751: each line's colour in the colour-blind-safe palette
    /// (``MiniMap/lineColours(palette:)``); empty in the standard one.
    var lineColours: [LineID: Int] = [:]
    /// Decision 1751: a dark edge under every line (Differentiate Without
    /// Colour), not only under those faint on the light map.
    var outlinesLines = false

    var body: some View {
        Canvas { context, _ in
            let whole = CGRect(origin: .zero, size: CGSize(width: projection.size.width, height: projection.size.height))
            context.fill(Path(whole), with: .color(Palette.land))
            func point(_ world: MiniMap.WorldPoint) -> CGPoint {
                let screen = projection.screenPoint(of: world)
                return CGPoint(x: screen.x, y: screen.y)
            }
            MiniMapArt.drawTrack(map.track, width: 1, in: context, at: point)
            MiniMapArt.drawLines(map.lines, colours: lineColours, outlined: outlinesLines, width: 2, in: context, at: point)
            for station in map.stations {
                let at = point(station)
                context.fill(Path(ellipseIn: CGRect(x: at.x - 1.5, y: at.y - 1.5, width: 3, height: 3)),
                             with: .color(Theme.textPrimary))
            }
        }
        .drawingGroup()
    }
}

/// The track and the lines as the small map and the network overview both
/// draw them.
private enum MiniMapArt {
    static func drawTrack(_ track: [MiniMap.Segment], width: CGFloat, in context: GraphicsContext, at point: (MiniMap.WorldPoint) -> CGPoint) {
        var path = Path()
        for segment in track {
            path.move(to: point(segment.from))
            path.addLine(to: point(segment.to))
        }
        context.stroke(path, with: .color(Palette.track.opacity(0.7)), lineWidth: width)
    }

    /// `focus`, when there is one, over the others, which are faint.
    static func drawLines(
        _ lines: [MiniMap.Line], colours: [LineID: Int], outlined: Bool, width: CGFloat, focus: LineID? = nil,
        in context: GraphicsContext, at point: (MiniMap.WorldPoint) -> CGPoint
    ) {
        // Decision 1751: a line faint on the light map (its ground or
        // its track), or every line with Differentiate Without Colour,
        // on a dark edge, all edges under all lines as on the big map.
        let lightMap = context.environment.colorScheme == .light
        var drawn: [(path: Path, color: Color, outlined: Bool)] = []
        func draw(in context: GraphicsContext) {
            for line in drawn where line.outlined {
                context.stroke(line.path, with: .color(Palette.ink.opacity(0.85)),
                               style: StrokeStyle(lineWidth: width + 1.5, lineCap: .round, lineJoin: .round))
            }
            for line in drawn {
                context.stroke(line.path, with: .color(line.color),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            drawn = []
        }
        func add(_ line: MiniMap.Line) {
            var path = Path()
            path.addLines(line.stops.map(point))
            let rgb = colours[line.id] ?? line.color?.rgb ?? LineBadge.automaticColor(of: line.id)
            drawn.append((path, colour(of: line.id, custom: line.color, among: colours),
                          outlined || (lightMap && LineBadge.needsLightMapContrastCasing(rgb: rgb))))
        }
        for line in lines where line.id != focus { add(line) }
        guard let focused = lines.first(where: { $0.id == focus }) else { return draw(in: context) }
        var faint = context
        faint.opacity = 0.3
        draw(in: faint)
        add(focused)
        draw(in: context)
    }

    static func colour(of line: LineID, custom: LineColor?, among colours: [LineID: Int]) -> Color {
        colours[line].map(Palette.rgb) ?? Palette.lineColor(line, custom: custom)
    }
}

// MARK: - The network overview (decision 1847)

/// The network overview as the 3D map holds it: the page and the line it is
/// at, how high its sheet stands, and what was picked on it. The 3D map
/// carries out a pick, so the overview never moves a camera itself.
@MainActor
@Observable
final class NetworkOverviewState {
    /// What was tapped, numbered so the same place can be picked twice.
    struct Pick: Equatable {
        let hit: NetworkOverviewHit
        let serial: Int
    }

    /// What it draws: the corner map's own (``MiniMap/build(world:)``),
    /// worked out once for both.
    var map: MiniMap?
    var page: NetworkOverviewPage = .map
    /// The line shown alone, framed and over the others.
    var line: LineID?
    var detent: PresentationDetent = .medium
    private(set) var pick: Pick?
    /// Decision 1866: whether the button that opens it is lit: the 3D map was
    /// pinched all the way out, and the whole network is seen here.
    private(set) var isPointedAt = false
    @ObservationIgnored private var pointing: Task<Void, Never>?

    /// Pulled up over the whole screen.
    var isWhole: Bool { detent == .large }

    /// Opens it at `page`, at `line` when it is opened for one.
    func open(on screen: GameScreenState, page: NetworkOverviewPage = .map, line: LineID? = nil) {
        self.page = page
        self.line = line
        detent = .medium
        screen.panel = .networkOverview
    }

    /// Lights the button for a moment; again, from the start.
    func pointAtButton() {
        pointing?.cancel()
        isPointedAt = true
        pointing = Task { [weak self] in
            try? await Task.sleep(for: Self.pointingTime)
            guard !Task.isCancelled else { return }
            self?.isPointedAt = false
        }
    }

    /// How long the button is lit. A UI test can make it longer
    /// (`-overview-cue-ms`, Debug builds only), as `-speaking-ms`.
    private static let pointingTime: Duration = {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-overview-cue-ms"), arguments.indices.contains(index + 1),
           let milliseconds = Int(arguments[index + 1]) {
            return .milliseconds(milliseconds)
        }
        #endif
        return .milliseconds(2_500)
    }()

    /// The sheet back to half, so the 3D map shows what was picked.
    func choose(_ hit: NetworkOverviewHit) {
        detent = .medium
        pick = Pick(hit: hit, serial: (pick?.serial ?? 0) + 1)
    }
}

/// Opens the network overview: beside the corner map, and in its place
/// while the camera follows a vehicle.
struct NetworkOverviewOpenButton: View {
    let language: DisplayLanguage
    /// Alone, it stands for the map put away; beside the map, for making it
    /// larger.
    var isAlone = false
    /// Decision 1866: what lights it (``NetworkOverviewState/isPointedAt``).
    var lit: NetworkOverviewState?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: isAlone ? "map.fill" : "arrow.up.left.and.arrow.down.right")
                .font(.headline)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .modifier(OverviewCue(state: lit, shape: Circle()))
        .accessibilityLabel(Text(verbatim: language.text("Open the network overview", "打開路網全覽")))
        .accessibilityIdentifier("networkOverview.open")
    }
}

/// Decision 1866: the 3D map's first button, where the way back to the 2D map
/// stood: the whole network. It keeps that button's identifier.
struct NetworkOverviewStageButton: View {
    let language: DisplayLanguage
    /// The words without the icon, on a phone held upright, where the speed
    /// and the clock need the rest of the row.
    let isShort: Bool
    /// Decision 1903: drawn a little lower while a vehicle is followed; the
    /// finger keeps its room.
    var isLow = false
    let isOpen: Bool
    /// What lights it when there is no button by the small map to light.
    var lit: NetworkOverviewState?
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                if !isShort { Image(systemName: "map") }
                Text(verbatim: language.text("Network", "全路網"))
                    .lineLimit(1)
            }
            .font(.headline)
            .modifier(StageButtonCapsule(isLow: isLow))
        }
        .modifier(OverviewCue(state: lit, shape: Capsule()))
        .accessibilityLabel(Text(verbatim: isOpen
            ? language.text("Close the network overview", "關閉路網全覽")
            : language.text("Open the network overview", "打開路網全覽")))
        .accessibilityIdentifier("map3D.close")
    }
}

/// The glass capsule of the 3D map's first button; decision 1903: 40 points
/// high, not 44, while a vehicle is followed.
struct StageButtonCapsule: ViewModifier {
    let isLow: Bool

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .frame(minWidth: 44, minHeight: isLow ? 40 : 44)
            .glassBackground(in: Capsule(), interactive: true)
            .frame(minHeight: 44, alignment: .top)
            .contentShape(Rectangle())
    }
}

/// Decision 1866: a button of the network overview lit for a moment: a ring
/// round it, and a small swell but with Reduce Motion.
private struct OverviewCue<Outline: InsettableShape>: ViewModifier {
    let state: NetworkOverviewState?
    let shape: Outline
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isLit = state?.isPointedAt == true
        content
            .overlay {
                shape.strokeBorder(Theme.accent, lineWidth: 3)
                    .opacity(isLit ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .scaleEffect(isLit && !reduceMotion ? 1.12 : 1)
            .animation(MotionRule.pop.running(reduceMotion: reduceMotion)?.animation, value: isLit)
            .accessibilityAddTraits(isLit ? .isSelected : [])
    }
}

/// The network overview: the map with its layers, and the lines and the
/// stations as lists.
struct NetworkOverviewPanel: View {
    let session: GameSession
    @Environment(NetworkOverviewState.self) private var shared: NetworkOverviewState?
    @State private var own = NetworkOverviewState()
    @Environment(GameScreenState.self) private var screen

    private var state: NetworkOverviewState { shared ?? own }

    var body: some View {
        @Bindable var state = state
        let language = session.language
        NavigationStack {
            Group {
                if let map = state.map {
                    switch state.page {
                    case .map: NetworkOverviewMapPage(map: map, session: session, state: state)
                    case .lines: NetworkOverviewLines(map: map, session: session, state: state)
                    case .stations: NetworkOverviewStations(map: map, session: session, state: state)
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(Text(verbatim: language.text("Network overview", "路網全覽")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker(selection: $state.page) {
                        ForEach(NetworkOverviewPage.allCases) { page in
                            Text(verbatim: page.title(in: language)).tag(page)
                        }
                    } label: {
                        Text(verbatim: language.text("Network overview", "路網全覽"))
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("networkOverview.page")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        screen.panel = nil
                    } label: {
                        Text(verbatim: language.text("Done", "完成"))
                    }
                    .accessibilityIdentifier("networkOverview.done")
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $state.detent)
        // The 3D map over a half sheet stays lit and can be moved.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .onDisappear { screen.stopPopTravelPlay() }
    }
}

/// The stations by name: what the map's dots are, for VoiceOver and the
/// largest text.
private struct NetworkOverviewStations: View {
    let map: MiniMap
    let session: GameSession
    let state: NetworkOverviewState
    @State private var search = ListSearch()

    var body: some View {
        let language = session.language
        let all = NetworkOverviewList.stations(of: map)
        let searches = all.count >= ListSearchField.minimumRows
        let shown = searches ? NetworkOverviewList.stations(of: map, matching: search) : all
        List {
            if searches {
                ListSearchField(search: $search, prompt: language.text("Search stations", "搜尋車站"),
                                identifier: "networkOverview.stations.search", language: language)
            }
            if shown.isEmpty {
                ListSearchEmpty(text: language.text("No station matches.", "沒有符合的車站。"))
            }
            ForEach(shown) { station in
                Button {
                    state.choose(.station(station.id))
                } label: {
                    HStack {
                        Text(verbatim: station.name)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer(minLength: 8)
                        if session.selectedStationID == station.id {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Theme.primary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(session.selectedStationID == station.id ? .isSelected : [])
                .accessibilityIdentifier("networkOverview.station")
            }
        }
        .accessibilityIdentifier("networkOverview.stations")
    }
}

/// The lines by name; one tapped is framed on the map.
private struct NetworkOverviewLines: View {
    let map: MiniMap
    let session: GameSession
    let state: NetworkOverviewState
    @State private var search = ListSearch()
    @State private var codes: [LineID: String] = [:]
    @AppStorage(LinePalette.key) private var linePalette: LinePalette = .standard
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        let language = session.language
        let all = NetworkOverviewList.lines(of: map)
        let searches = all.count >= ListSearchField.minimumRows
        let shown = searches ? NetworkOverviewList.lines(of: map, matching: search) : all
        let colours = map.lineColours(palette: linePalette.effective(differentiateWithoutColor: differentiateWithoutColor))
        let custom = Dictionary(uniqueKeysWithValues: map.lines.map { ($0.id, $0.color) })
        List {
            if searches {
                ListSearchField(search: $search, prompt: language.text("Search Lines", "搜尋路線"),
                                identifier: "networkOverview.lines.search", language: language)
            }
            if shown.isEmpty {
                ListSearchEmpty(text: language.text("No line matches.", "沒有符合的路線。"))
            }
            ForEach(shown) { line in
                Button {
                    state.line = line.id
                    state.page = .map
                } label: {
                    HStack(spacing: 8) {
                        LineCodeBadge(code: codes[line.id] ?? "",
                                      color: MiniMapArt.colour(of: line.id, custom: custom[line.id] ?? nil, among: colours))
                        Text(verbatim: line.name)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer(minLength: 8)
                        Text(verbatim: language.text("\(line.stopCount) stops", "\(line.stopCount) 站"))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(state.line == line.id ? .isSelected : [])
                .accessibilityIdentifier("networkOverview.line")
            }
        }
        .accessibilityIdentifier("networkOverview.lines")
        .task(id: session.commandRevision) {
            codes = LineBadge.codes(for: session.map3DWorld.lines)
        }
    }
}

/// The map page: the layers' buttons over the map.
private struct NetworkOverviewMapPage: View {
    let map: MiniMap
    let session: GameSession
    let state: NetworkOverviewState
    @AppStorage(NetworkOverviewLayers.storageKey) private var storedLayer = ""
    @State private var layer = NetworkOverviewLayer()
    @State private var track: NetworkOverviewTrack?
    @Environment(GameScreenState.self) private var screen
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Decision 1859: buying land, the tiles and their prices show alone,
        // and the buying is done where the layers' buttons are.
        let buys = session.isChoosingMapTile
        let mode = buys ? nil : NetworkOverviewLayers.mode(stored: storedLayer)
        VStack(spacing: 0) {
            if buys {
                NetworkOverviewLandBar(session: session)
            } else {
                layerRow(shown: mode)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
            NetworkOverviewMap(
                map: map, track: track?.segments ?? map.track, session: session, state: state, mode: mode, layer: layer,
                putLayerAway: { storedLayer = "" }
            )
        }
        .background { NetworkOverviewLayerLoader(session: session, mode: mode, layer: $layer) }
        .task(id: map) {
            guard let made = await NetworkOverviewTrack.build(world: session.map3DWorld) else { return }
            track = made
        }
        .onChange(of: mode) { _, mode in
            if mode?.followsTimeline != true { screen.stopPopTravelPlay() }
        }
    }

    /// Decision 1947: the names whole, at the player's text size or the
    /// largest below it that fits (the panel beside the map on a phone on
    /// its side is narrow), and the pictures alone where none does.
    @ViewBuilder private func layerRow(shown: PopTravelMode?) -> some View {
        // The largest text has room for the pictures alone.
        if typeSize.isAccessibilitySize {
            layerButtons(shown: shown, named: false)
        } else {
            ViewThatFits(in: .horizontal) {
                layerButtons(shown: shown, named: true)
                layerButtons(shown: shown, named: true).dynamicTypeSize(...DynamicTypeSize.xLarge)
                layerButtons(shown: shown, named: true).dynamicTypeSize(...DynamicTypeSize.large)
                layerButtons(shown: shown, named: false)
            }
        }
    }

    /// One by one: a `ForEach`'s closure in a `ViewThatFits` may be called
    /// off the main thread (CRASH101).
    private func layerButtons(shown: PopTravelMode?, named: Bool) -> some View {
        HStack(spacing: 8) {
            layerButton(.population, isOn: shown == .population, named: named)
            layerButton(.sectionFlow, isOn: shown == .sectionFlow, named: named)
            layerButton(.coverage, isOn: shown == .coverage, named: named)
        }
    }

    private func layerButton(_ mode: PopTravelMode, isOn: Bool, named: Bool) -> some View {
        let title = NetworkOverviewLayers.title(of: mode, in: session.language)
        let symbol = NetworkOverviewLayers.symbolName(of: mode)
        return Button {
            storedLayer = NetworkOverviewLayers.pressing(mode, stored: storedLayer)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.subheadline)
                    .frame(height: 18)
                if named {
                    Text(verbatim: title)
                        .font(.caption)
                        .fixedSize()
                }
            }
            .fontWeight(.semibold)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(ThemeSelectableButtonStyle(isActive: isOn))
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Label { Text(verbatim: title) } icon: { Image(systemName: symbol) }
        }
        .accessibilityIdentifier("networkOverview.layer.\(mode.rawValue)")
    }
}

/// Decision 1859: buying land on the overview: what the tile tapped costs,
/// or what it still needs, and the button that buys it.
private struct NetworkOverviewLandBar: View {
    let session: GameSession

    var body: some View {
        if let draft = session.map3DToolDraft {
            let refusal = !draft.isBegun && session.message?.kind == .failure ? session.message?.text : nil
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    if draft.isBegun, let price = draft.price {
                        Text(verbatim: price.moneyText)
                            .font(.headline)
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                    }
                    Text(verbatim: refusal ?? draft.text)
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(draft.isProblem || refusal != nil ? Theme.error : Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("networkOverview.land.text")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if draft.isBegun, let title = draft.confirmTitle {
                    Button {
                        session.confirmMap3DTool()
                    } label: {
                        Text(verbatim: title)
                            .font(.subheadline.weight(.bold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(ThemeProminentButtonStyle(isPurchase: true))
                    .disabled(!draft.canConfirm)
                    .accessibilityIdentifier("networkOverview.land.buy")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }
}

/// The tiles of the map while one is chosen to buy, as the 2D map draws
/// them: past the land owned in shade, those for sale with their prices,
/// the one tapped filled in.
private struct NetworkOverviewLandCanvas: View {
    let land: MapExpansionOverlay
    let region: WorldRegion
    let projection: NetworkOverviewProjection
    let language: DisplayLanguage

    var body: some View {
        Canvas { context, _ in
            let from = projection.screenPoint(worldX: region.minX, worldY: region.minY)
            let to = projection.screenPoint(worldX: region.maxX, worldY: region.maxY)
            let all = Path(CGRect(x: from.x, y: from.y, width: to.x - from.x, height: to.y - from.y))
            MapArt.drawMapExpansion(land, land: all, clear: nil, shortIn: language, projection: projection, in: context)
        }
    }
}

/// The layer worked out, and a version that says when it changed: its data
/// is compared by it, not cell by cell.
private struct NetworkOverviewLayer {
    var mode: PopTravelMode?
    var data: NetworkOverviewLayerData?
    var bounds: WorldBounds?
    var version = 0
}

/// Works out the layer shown when ``NetworkOverviewLayerKey`` says it has
/// changed. A view of its own: it reads the world, so a tick asks only it.
private struct NetworkOverviewLayerLoader: View {
    let session: GameSession
    let mode: PopTravelMode?
    @Binding var layer: NetworkOverviewLayer

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .task(id: NetworkOverviewLayerKey(mode: mode, world: session.map3DWorld, commandRevision: session.commandRevision,
                                              hasPopulation: session.population != nil)) {
                guard let mode else {
                    layer = NetworkOverviewLayer(version: layer.version + 1)
                    return
                }
                let world = session.map3DWorld
                let data = await NetworkOverviewLayerData.build(mode: mode, world: world, population: session.population)
                guard !Task.isCancelled else { return }
                layer = NetworkOverviewLayer(mode: mode, data: data, bounds: world.bounds, version: layer.version + 1)
            }
    }
}

/// The network, moved with a finger and zoomed with two, the trains on it.
/// A tap picks a station, a train or a place (``NetworkOverviewHit``).
private struct NetworkOverviewMap: View {
    let map: MiniMap
    let track: [MiniMap.Segment]
    let session: GameSession
    let state: NetworkOverviewState
    let mode: PopTravelMode?
    let layer: NetworkOverviewLayer
    let putLayerAway: () -> Void

    @Environment(GameScreenState.self) private var screen
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(LinePalette.key) private var linePalette: LinePalette = .standard
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @State private var projection: NetworkOverviewProjection?
    @State private var size: CGSize = .zero
    @State private var trains = NetworkOverviewTrains()
    @State private var targets: [MiniMapVoiceOver.Target] = []
    @State private var foldsLegend = true
    /// Decision 1999: the real place under a real-world map.
    @State private var backdrop = NetworkOverviewBackdropModel()
    @Environment(\.colorSchemeContrast) private var contrast
    /// How far the finger, and the two of a pinch, had gone when last taken.
    @State private var dragged: CGSize = .zero
    @State private var pinched: CGFloat = 1
    /// Whether this touch has moved the map, and so is no tap.
    @State private var hasMoved = false
    @GestureState private var isTouching = false

    /// A finger strays this far, in points, in a tap.
    private static let tapSlop: CGFloat = 8

    var body: some View {
        let language = session.language
        let colours = map.lineColours(palette: linePalette.effective(differentiateWithoutColor: differentiateWithoutColor))
        let land = self.land
        let ground = backdrop.wanted(in: projection)
        ZStack {
            if let projection {
                NetworkOverviewCanvas(
                    map: map, track: track, projection: projection, lineColours: colours, outlinesLines: differentiateWithoutColor,
                    focus: state.line, layer: layer.mode == mode ? layer : NetworkOverviewLayer(version: -1), hour: screen.popTravelHour,
                    opacity: opacity, backdrop: backdrop.layer(of: ground), quietsBackdrop: mode != nil || land != nil,
                    strengthensCoast: differentiateWithoutColor || contrast == .increased, language: language
                )
                .equatable()
                if let land {
                    NetworkOverviewLandCanvas(land: land, region: projection.region, projection: projection, language: session.language)
                        .allowsHitTesting(false)
                }
                NetworkOverviewCamera(projection: projection)
                    .allowsHitTesting(false)
                NetworkOverviewTrainsCanvas(
                    trains: trains, selected: map.stationMarks.first { $0.id == session.selectedStationID },
                    projection: projection, map: map, lineColours: colours
                )
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        // Over the sheet's own drag, which a finger here would also pull.
        .highPriorityGesture(touch)
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: language.text("Network overview", "路網全覽")))
        .accessibilityValue(Text(verbatim: MiniMapVoiceOver.summary(map: map, looking: projection?.centre, language: language)))
        .accessibilityHint(Text(verbatim: language.text("Use the actions to move the map.", "用動作移動地圖。")))
        .accessibilityActions {
            ForEach(land?.forSale ?? [], id: \.self) { tile in
                Button {
                    buyLand(at: PlanPoint(x: (tile.area.minX + tile.area.maxX) / 2, y: (tile.area.minY + tile.area.maxY) / 2))
                } label: {
                    Text(verbatim: session.mapTileName(tile))
                }
            }
            ForEach(land == nil ? targets : []) { target in
                Button {
                    state.choose(.ground(PlanPoint(x: Int64(target.point.x.rounded()), y: Int64(target.point.y.rounded()))))
                } label: {
                    Text(verbatim: target.name)
                }
            }
        }
        .accessibilityIdentifier("networkOverview.map")
        .overlay(alignment: .topLeading) { focusedLine }
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 0) {
                legend
                credit
            }
        }
        .overlay(alignment: .bottomTrailing) { zoomButtons }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
            size = newSize
            settle()
        }
        .onChange(of: map, initial: true) { _, map in
            targets = MiniMapVoiceOver.targets(map: map, language: language)
            settle()
        }
        // Buying land shows all there is to buy, and then the network again.
        .onChange(of: land?.region) { _, _ in settle() }
        .onChange(of: state.line) { _, line in
            projection = projection?.showing(map.overviewFocus(line: line))
        }
        .task(id: map.region) { await backdrop.open(session) }
        .task(id: ground) { await backdrop.load(ground) }
        // The trains, each second while this page shows: the task goes with
        // the view, and nothing else reads them.
        .task {
            while !Task.isCancelled {
                let now = NetworkOverviewTrains(world: session.map3DWorld)
                if now != trains { trains = now }
                try? await Task.sleep(for: NetworkOverviewTrains.refreshInterval)
            }
        }
        .onChange(of: isTouching) { _, touching in
            // Also when the system takes the touch away.
            guard !touching else { return }
            dragged = .zero
            pinched = 1
            hasMoved = false
        }
    }

    /// The view for the size and the map there are now, where the player
    /// left it.
    private func settle() {
        guard size.width > 0, size.height > 0 else { return }
        let size = ScreenSize(width: size.width, height: size.height)
        let land = self.land?.region, region = land.map(map.region.union) ?? map.region
        if let projection, projection.region == region {
            self.projection = projection.resized(to: size)
        } else {
            projection = NetworkOverviewProjection(region: region, size: size, showing: land ?? map.overviewFocus(line: state.line))
        }
    }

    /// The land owned and for sale while a tile is chosen to buy.
    private var land: MapExpansionOverlay? {
        session.isChoosingMapTile ? session.mapExpansionOverlay : nil
    }

    /// Decision 1859: a tap while buying land is the tile's under it, a
    /// station or a train there or not, as on the other maps
    /// (``MapToolTap``).
    private func buyLand(at point: PlanPoint) {
        session.tapChosenTool(at: point, reach: 0)
    }

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, touching, _ in touching = true }
            .onChanged { drag in
                let step = CGSize(width: drag.translation.width - dragged.width, height: drag.translation.height - dragged.height)
                if !hasMoved {
                    guard hypot(drag.translation.width, drag.translation.height) > Self.tapSlop else { return }
                    hasMoved = true
                }
                dragged = drag.translation
                projection = projection?.panned(byX: step.width, y: step.height)
            }
            .onEnded { drag in
                // Decision 1848: while a new line's stations are picked, a
                // tap by a train is not one to follow it.
                guard !hasMoved, let projection else { return }
                if land != nil {
                    let at = ScreenPoint(x: drag.location.x, y: drag.location.y)
                    if case .ground(let point)? = NetworkOverviewHit.pick(point: at, projection: projection, stations: [], trains: []) {
                        buyLand(at: point)
                    }
                    return
                }
                guard let hit = NetworkOverviewHit.pick(point: ScreenPoint(x: drag.location.x, y: drag.location.y), projection: projection,
                                                        stations: map.stationMarks, trains: session.isPickingLineStops ? [] : trains.marks)
                else { return }
                state.choose(hit)
            }
            .simultaneously(with: MagnifyGesture()
                .onChanged { pinch in
                    hasMoved = true
                    projection = projection?.zoomed(by: pinch.magnification / pinched,
                                                    about: ScreenPoint(x: pinch.startLocation.x, y: pinch.startLocation.y))
                    pinched = pinch.magnification
                }
                .onEnded { _ in pinched = 1 })
    }

    private var opacity: Double {
        mode.map { screen.popTravelOpacity ?? PopTravel.baseOpacity(for: $0, compactWidth: sizeClass == .compact) } ?? 1
    }

    /// The line shown alone: the way back to all of them, and (decision
    /// 1947) to its page; one under the other where a row has no room.
    @ViewBuilder private var focusedLine: some View {
        if let line = state.line, let name = map.lineNames[line] {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { focusedLineButtons(line, name: name) }
                VStack(alignment: .leading, spacing: 8) { focusedLineButtons(line, name: name) }
            }
            .padding(8)
            // Clear of the zoom buttons.
            .padding(.trailing, 52)
        }
    }

    @ViewBuilder private func focusedLineButtons(_ line: LineID, name: String) -> some View {
        allLinesButton(name)
        if session.opensLinePages { detailsButton(line, name: name) }
    }

    private func allLinesButton(_ name: String) -> some View {
        Button {
            state.line = nil
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: name)
                    .lineLimit(1)
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(Theme.textSecondary)
            }
            .modifier(FocusedLineCapsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(verbatim: session.language.text("Shows every line again.", "重新顯示所有路線。")))
        .accessibilityIdentifier("networkOverview.focusedLine")
    }

    private func detailsButton(_ line: LineID, name: String) -> some View {
        Button {
            if session.openLineFromOverview(line) { screen.panel = .lines }
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: NetworkOverviewLineLink.detailsTitle(in: session.language))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .modifier(FocusedLineCapsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: NetworkOverviewLineLink.detailsLabel(line: name, in: session.language)))
        .accessibilityIdentifier("networkOverview.focusedLine.details")
    }

    @ViewBuilder private var legend: some View {
        if let mode {
            PopulationLegendView(
                mode: mode,
                language: session.language,
                opacity: Binding { opacity } set: { screen.popTravelOpacity = PopTravel.clampedOpacity($0) },
                hour: Bindable(screen).popTravelHour,
                isPlaying: screen.isPlayingPopTravel,
                onTogglePlay: {
                    if screen.isPlayingPopTravel { screen.stopPopTravelPlay() } else { screen.startPopTravelPlay() }
                },
                isFolded: $foldsLegend,
                coverage: coverage,
                maxHeight: max(60, size.height - (backdrop.isShown ? 36 : 16)),
                onDismiss: putLayerAway
            )
            .padding(8)
            // Clear of the zoom buttons.
            .padding(.trailing, 52)
        }
    }

    /// Whose the backdrop is, as in the 2D map's corner.
    @ViewBuilder private var credit: some View {
        if backdrop.isShown {
            Text(verbatim: DataSourceCredits.mapCorner(baseMap: true, railways: false, at: session.map3DWorld.geoAnchor, in: session.language))
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 4)
                .background(Palette.markerFill.opacity(0.75), in: RoundedRectangle(cornerRadius: 3))
                .padding([.leading, .bottom], 4)
                // Clear of the zoom buttons.
                .padding(.trailing, 60)
                .allowsHitTesting(false)
                .accessibilityIdentifier("networkOverview.credit")
        }
    }

    private var coverage: CoverageSummary? {
        guard mode == .coverage, case .coverage(let city)? = layer.data else { return nil }
        return city.coverage
    }

    private var zoomButtons: some View {
        VStack(spacing: 0) {
            zoomButton("plus", session.language.text("Zoom in", "放大"), "in", isOn: projection?.canZoomIn ?? false) {
                projection = projection?.zoomed(by: NetworkOverviewProjection.zoomStep)
            }
            zoomButton("minus", session.language.text("Zoom out", "縮小"), "out", isOn: projection?.canZoomOut ?? false) {
                projection = projection?.zoomed(by: 1 / NetworkOverviewProjection.zoomStep)
            }
            zoomButton("arrow.down.right.and.arrow.up.left", session.language.text("Whole network", "整個路網"), "whole", isOn: projection != nil) {
                state.line = nil
                projection = projection?.showing(map.overviewFocus())
            }
        }
        .glassBackground(in: Capsule())
        .padding(8)
    }

    private func zoomButton(_ symbol: String, _ label: String, _ id: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(isOn ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityIdentifier("networkOverview.zoom.\(id)")
    }
}

/// The glass capsule of the buttons over the overview's map.
private struct FocusedLineCapsule: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .glassBackground(in: Capsule(), interactive: true)
    }
}

/// Decision 1947: where the 3D map's camera is and which way it looks, as
/// the corner map shows it. A view of its own, so the camera moving draws
/// only it; nothing where there is no 3D camera to read.
private struct NetworkOverviewCamera: View {
    let projection: NetworkOverviewProjection
    @Environment(Map3DMiniMapState.self) private var camera: Map3DMiniMapState?
    @Environment(GameScreenState.self) private var screen

    var body: some View {
        ZStack {
            if let pose = camera?.pose, let cone = projection.cameraCone(for: pose) {
                MiniMapCameraConeOverlay(cone: cone)
            }
        }
        // The corner map makes way for the overview and, going, turns the
        // camera's pose off, perhaps after this shows: on again within a
        // second. Not once the overview is closing: by then the corner map
        // is back and says itself whether it is folded.
        .task {
            while !Task.isCancelled {
                if screen.panel == .networkOverview { camera?.setActive(true) }
                try? await Task.sleep(for: NetworkOverviewTrains.refreshInterval)
            }
        }
    }
}

/// The overview's ground, layer, track, lines, stations and their names:
/// redrawn when the view, the network or the layer changes, not as the
/// trains run.
private struct NetworkOverviewCanvas: View, Equatable {
    let map: MiniMap
    let track: [MiniMap.Segment]
    let projection: NetworkOverviewProjection
    let lineColours: [LineID: Int]
    let outlinesLines: Bool
    let focus: LineID?
    let layer: NetworkOverviewLayer
    let hour: Int
    let opacity: Double
    /// Decision 1999: the real place under the network; `nil` where there
    /// is none, and the ground is plain.
    let backdrop: NetworkOverviewBackdropLayer?
    let quietsBackdrop: Bool
    let strengthensCoast: Bool
    let language: DisplayLanguage

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.projection == rhs.projection && lhs.backdrop?.version == rhs.backdrop?.version && lhs.quietsBackdrop == rhs.quietsBackdrop
            && lhs.strengthensCoast == rhs.strengthensCoast && lhs.language == rhs.language && lhs.layer.version == rhs.layer.version && lhs.hour == rhs.hour && lhs.opacity == rhs.opacity
            && lhs.focus == rhs.focus && lhs.outlinesLines == rhs.outlinesLines && lhs.lineColours == rhs.lineColours && lhs.map == rhs.map
            && lhs.track == rhs.track
    }

    var body: some View {
        Canvas { context, _ in
            func point(_ world: MiniMap.WorldPoint) -> CGPoint {
                let screen = projection.screenPoint(of: world)
                return CGPoint(x: screen.x, y: screen.y)
            }
            let first = point(.init(x: map.region.minX, y: map.region.minY)), last = point(.init(x: map.region.maxX, y: map.region.maxY))
            let style = NetworkOverviewBackdropStyle(isDark: context.environment.colorScheme == .dark, isQuiet: quietsBackdrop, isStrong: strengthensCoast)
            context.fill(Path(CGRect(x: first.x, y: first.y, width: last.x - first.x, height: last.y - first.y)),
                         with: .color(backdrop == nil ? Palette.land : Palette.rgb(style.land)))
            if let backdrop { NetworkOverviewBackdropArt.draw(backdrop, style: style, projection: projection, in: context) }
            // The 2D map's own drawing of the layer.
            if let ground, let bounds = layer.bounds {
                MapArt.drawBase(bounds: bounds, drawsLand: false, skyline: nil, growth: nil, growthOnly: false,
                                layer: ground, projection: projection, in: context)
            }
            let view = projection.visibleRegion
            let names = NetworkOverviewNames.labels(of: map.stationMarks, projection: projection)
            if let backdrop {
                // Under the network, and clear of its stations.
                let places = NetworkOverviewPlaceNames.labels(of: backdrop.places, names: names, stations: map.stationMarks,
                                                              projection: projection, isQuiet: quietsBackdrop, in: language)
                NetworkOverviewBackdropArt.drawNames(places, style: style, in: context)
            }
            MiniMapArt.drawTrack(track.filter { segment in
                WorldRegion(minX: min(segment.from.x, segment.to.x), minY: min(segment.from.y, segment.to.y),
                            maxX: max(segment.from.x, segment.to.x), maxY: max(segment.from.y, segment.to.y)).intersects(view)
            }, width: 1.5, in: context, at: point)
            if case .flow(let flow)? = layer.data {
                // As on the 2D map, in place of the lines' colours.
                for stroke in flow.strokes(at: hour, projection: projection) {
                    var path = Path()
                    path.move(to: CGPoint(x: stroke.from.x, y: stroke.from.y))
                    path.addLine(to: CGPoint(x: stroke.to.x, y: stroke.to.y))
                    context.stroke(path, with: .color(Color(stroke.color)), style: StrokeStyle(lineWidth: stroke.width, lineCap: .butt))
                }
            } else {
                MiniMapArt.drawLines(map.lines, colours: lineColours, outlined: outlinesLines, width: 3, focus: focus, in: context, at: point)
            }
            let metresPerPoint = 1 / (projection.pointsPerUnit * Double(WorldCoordinate.unitsPerMetre))
            // Small far out, where they are many and close together.
            let radius = min(4, max(1.8, 160 / metresPerPoint))
            for station in map.stationMarks where view.minX...view.maxX ~= station.point.x && view.minY...view.maxY ~= station.point.y {
                let at = point(station.point)
                let dot = Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: 2 * radius, height: 2 * radius))
                context.fill(dot, with: .color(station.isDepot ? Palette.track : Palette.markerFill))
                context.stroke(dot, with: .color(Palette.ink), lineWidth: radius > 3 ? 1.5 : 1)
            }
            for label in names {
                let name = context.resolve(Text(verbatim: label.name)
                    .font(.system(size: NetworkOverviewNames.fontSize, weight: .semibold))
                    .foregroundStyle(Palette.ink))
                let size = name.measure(in: CGSize(width: projection.size.width, height: projection.size.height))
                // A plate under it, to be read over a layer's dark colours.
                let plate = CGRect(x: label.point.x, y: label.point.y - size.height / 2, width: size.width, height: size.height)
                context.fill(Path(roundedRect: plate.insetBy(dx: -2, dy: 0), cornerRadius: 3), with: .color(Palette.markerFill.opacity(0.75)))
                context.draw(name, at: CGPoint(x: label.point.x, y: label.point.y), anchor: .leading)
            }
        }
    }

    /// The layer under the track, as the 2D map takes it.
    private var ground: PopTravelLayer? {
        switch layer.data {
        case .population(let heatmap):
            PopTravelLayer(content: .population(heatmap), key: .population(version: layer.version), opacity: opacity)
        case .land(let tiles):
            PopTravelLayer(content: .travel(tiles), key: .land(version: layer.version), opacity: opacity)
        case .coverage(let city):
            PopTravelLayer(content: .city(city, .coverage), key: .city(version: layer.version, mode: .coverage), opacity: opacity)
        case .flow, nil:
            nil
        }
    }
}

/// What moves on the overview: the trains, and a ring round the station
/// picked.
private struct NetworkOverviewTrainsCanvas: View {
    let trains: NetworkOverviewTrains
    let selected: MiniMap.StationMark?
    let projection: NetworkOverviewProjection
    let map: MiniMap
    let lineColours: [LineID: Int]

    var body: some View {
        Canvas { context, size in
            let view = CGRect(origin: .zero, size: size).insetBy(dx: -6, dy: -6)
            let custom = Dictionary(uniqueKeysWithValues: map.lines.map { ($0.id, $0.color) })
            for train in trains.marks {
                let screen = projection.screenPoint(of: train.point), at = CGPoint(x: screen.x, y: screen.y)
                guard view.contains(at) else { continue }
                // A square, so it is no station without its colour.
                let body = Path(roundedRect: CGRect(x: at.x - 4, y: at.y - 4, width: 8, height: 8), cornerRadius: 2)
                let color = train.line.map { MiniMapArt.colour(of: $0, custom: custom[$0] ?? nil, among: lineColours) } ?? Palette.train
                context.fill(body, with: .color(color))
                context.stroke(body, with: .color(Palette.ink), lineWidth: 1.5)
            }
            if let selected {
                let at = projection.screenPoint(of: selected.point)
                let ring = Path(ellipseIn: CGRect(x: at.x - 9, y: at.y - 9, width: 18, height: 18))
                context.stroke(ring, with: .color(Theme.primary), lineWidth: 2.5)
            }
        }
    }
}
