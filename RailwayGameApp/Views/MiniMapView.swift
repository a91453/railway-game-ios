import GameCore
import GamePresentation
import SwiftUI

/// The whole map, small, over the map's bottom trailing corner (decision
/// 116): the ground, the track, the lines and the stations
/// (``MiniMap``), and either a frame round what the 2D map view shows or
/// (decision 1648) a live 3D camera origin dot and field-of-view fan. A tap
/// or a drag on it moves the map there. Folds away and stays folded or open
/// as the player left it (sharing ``openKey`` between 2D and 3D).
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
            var track = Path()
            for segment in map.track {
                track.move(to: point(segment.from))
                track.addLine(to: point(segment.to))
            }
            context.stroke(track, with: .color(Palette.track.opacity(0.7)), lineWidth: 1)
            // Decision 1751: a line faint on the light map (its ground or
            // its track), or every line with Differentiate Without Colour,
            // on a dark edge, all edges under all lines as on the big map.
            let lightMap = context.environment.colorScheme == .light
            var drawn: [(path: Path, color: Color, outlined: Bool)] = []
            for line in map.lines {
                var path = Path()
                path.addLines(line.stops.map(point))
                let rgb = lineColours[line.id] ?? line.color?.rgb ?? LineBadge.automaticColor(of: line.id)
                let color = lineColours[line.id].map(Palette.rgb) ?? Palette.lineColor(line.id, custom: line.color)
                drawn.append((path, color, outlinesLines || (lightMap && LineBadge.needsLightMapContrastCasing(rgb: rgb))))
            }
            for line in drawn where line.outlined {
                context.stroke(line.path, with: .color(Palette.ink.opacity(0.85)),
                               style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            }
            for line in drawn {
                context.stroke(line.path, with: .color(line.color),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            for station in map.stations {
                let at = point(station)
                context.fill(Path(ellipseIn: CGRect(x: at.x - 1.5, y: at.y - 1.5, width: 3, height: 3)),
                             with: .color(Theme.textPrimary))
            }
        }
        .drawingGroup()
    }
}
