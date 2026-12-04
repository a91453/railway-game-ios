import Foundation
import GameCore
import GamePresentation
import SwiftUI

/// Decision 269, later: the way the 3D map faces, for its compass, and how
/// to turn it back to north. The camera stays the Metal view's own; this
/// only mirrors its heading, so turning redraws the compass alone.
@MainActor
@Observable
final class Map3DCompassState {
    /// The camera's turn from north, in radians, clockwise.
    var turn: Float = 0
    /// Whether it faces north (``Map3DCamera/facesNorth``).
    var facesNorth = true
    /// Turns the map back to north; with Reduce Motion at once.
    @ObservationIgnored var turnNorth: ((_ reduceMotion: Bool) -> Void)?
}

/// Decision 1074 (CURRENT-PLACE-NAME): mirrors the nearest station, street or
/// place name under the 3D camera's focus so updating it redraws only the
/// badge, not the whole 3D map screen.
@MainActor
@Observable
final class Map3DCurrentPlaceState {
    var place: CurrentPlaceName?
    @ObservationIgnored var onFocusChange: (@MainActor (Double, Double, CurrentPlaceName?, Double) -> Void)?
}

/// Decision 1074 (CURRENT-PLACE-NAME): 3D HUD badge under the clock showing
/// the camera focus's current station, street or place name.
struct Map3DCurrentPlaceBadge: View {
    let state: Map3DCurrentPlaceState
    let language: DisplayLanguage

    var body: some View {
        if let place = state.place {
            CurrentPlacePill(
                place: place,
                language: language,
                accessibilityID: "map3D.currentPlace"
            )
        }
    }
}

/// Decision 1077 (SMALLSF-COMPASS-EDGE-LABELS): mirrors the distant edge
/// destination labels for the 3D camera so updates redraw only the edge
/// overlay, not the whole 3D map screen.
@MainActor
@Observable
final class Map3DCompassEdgeLabelsState {
    var labels: Map3DCompassEdgeLabels = .empty
}

/// Decision 1077 (SMALLSF-COMPASS-EDGE-LABELS): subtle directional destination
/// pills along the top, left and right edges of the 3D map, clear of toolbars,
/// the clock and ``Map3DCurrentPlaceBadge``, and non-interactive.
struct Map3DCompassEdgeLabelsOverlay: View {
    let state: Map3DCompassEdgeLabelsState
    let language: DisplayLanguage

    var body: some View {
        let labels = state.labels
        if !labels.isEmpty {
            VStack(spacing: 0) {
                if let ahead = labels.ahead {
                    edgePill(ahead, accessibilityID: "map3D.edgeLabel.ahead")
                        .padding(.top, CGFloat(HUDMargins.edge) + 2)
                }
                Spacer(minLength: 0)
                HStack(alignment: .center, spacing: 8) {
                    if let left = labels.left {
                        edgePill(left, accessibilityID: "map3D.edgeLabel.left")
                    }
                    Spacer(minLength: 0)
                    if let right = labels.right {
                        edgePill(right, accessibilityID: "map3D.edgeLabel.right")
                    }
                }
                .padding(.horizontal, CGFloat(HUDMargins.edge))
                Spacer(minLength: 0)
            }
            .allowsHitTesting(false)
        }
    }

    private func edgePill(_ label: Map3DCompassEdgeLabels.Label, accessibilityID: String) -> some View {
        HStack(spacing: 4) {
            if label.edge != .right {
                Image(systemName: label.edge.symbolName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            Text(verbatim: label.text)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if label.edge == .right {
                Image(systemName: label.edge.symbolName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .glassBackground(in: Capsule())
        .opacity(0.86)
        .frame(maxWidth: 140, alignment: alignment(for: label.edge))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label.accessibilityLabel(in: language)))
        .accessibilityIdentifier(accessibilityID)
    }

    private func alignment(for edge: Map3DCompassEdgeLabels.Edge) -> Alignment {
        switch edge {
        case .ahead: .center
        case .left: .leading
        case .right: .trailing
        }
    }
}

/// Decision 1080 (SMALLSF-BUILDING-WIREFRAME): compact glass card at the
/// bottom of the 3D map showing the tapped building's name, usage category,
/// estimated floors and height (or a demolition warning when previewing track).
struct Map3DBuildingCardOverlay: View {
    let card: Map3DBuildingCard
    let language: DisplayLanguage
    var bottomClearance: CGFloat = 16
    var onEditBusRoute: ((BusRouteID) -> Void)? = nil
    var onOpenStation: ((StationID) -> Void)? = nil
    let dismiss: () -> Void

    var body: some View {
        VStack {
            Spacer()
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: card.isDemolitionPreview ? "exclamationmark.triangle.fill" : card.category.symbolName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accentColor)
                    .frame(width: 28, height: 28)
                    .background(accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(verbatim: card.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text(verbatim: card.categoryLabel)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accentColor.opacity(0.14), in: Capsule())
                    }

                    Text(verbatim: card.metricsText)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                        .lineLimit(2)

                    if let subtitle = card.subtitle {
                        Text(verbatim: subtitle)
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }

                    if let notice = card.demolitionNotice {
                        Text(verbatim: notice)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Palette.metroRed)
                            .lineLimit(2)
                    }

                    if !card.isDemolitionPreview, (card.busRouteID != nil && onEditBusRoute != nil) || (card.linkedStationID != nil && onOpenStation != nil) {
                        HStack(spacing: 8) {
                            if let stationID = card.linkedStationID, let onOpenStation {
                                Button {
                                    onOpenStation(stationID)
                                } label: {
                                    Label(
                                        language.text("Station", "車站"),
                                        systemImage: "tram.fill"
                                    )
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(accentColor.opacity(0.16), in: Capsule())
                                    .foregroundStyle(accentColor)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("map3D.buildingCard.station")
                            }
                            if let routeID = card.busRouteID, let onEditBusRoute {
                                Button {
                                    onEditBusRoute(routeID)
                                } label: {
                                    Label(
                                        language.text("Move Stops", "改站牌"),
                                        systemImage: "bus.fill"
                                    )
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Theme.primary.opacity(0.16), in: Capsule())
                                    .foregroundStyle(Theme.primary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("map3D.buildingCard.editBus")
                            }
                        }
                        .padding(.top, 2)
                    }
                }

                if !card.isDemolitionPreview {
                    Button(action: dismiss) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.body)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: language.text("Dismiss building info", "收起建物資訊")))
                    .accessibilityIdentifier("map3D.buildingCard.dismiss")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .glassBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(accentColor.opacity(card.isDemolitionPreview ? 0.55 : 0.28), lineWidth: 1)
            )
            .frame(maxWidth: 340)
            .padding(.horizontal, 16)
            .padding(.bottom, bottomClearance)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("map3D.buildingCard")
        }
    }

    private var accentColor: Color {
        card.isDemolitionPreview ? Palette.metroRed : Color(red: 0.20, green: 0.68, blue: 0.92)
    }
}

/// Decision 269, later & Decision 1077: the 3D map's compass, only while the
/// map does not face north, as in Apple Maps. A round button the size of the
/// close button above it; the needle, red to the north and white to the south
/// (MapLibre's compass, the reference's map), points where north is on the
/// screen. A tap resets the camera back to north.
struct Map3DCompassButton: View {
    let state: Map3DCompassState
    let language: DisplayLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !state.facesNorth {
            Button {
                state.turnNorth?(reduceMotion)
            } label: {
                ZStack {
                    Circle().fill(Theme.panel)
                    Circle().strokeBorder(Theme.textPrimary, lineWidth: 1.5)
                    ZStack {
                        needle(north: true, fill: Palette.metroRed)
                        needle(north: false, fill: .white)
                    }
                    .rotationEffect(.radians(Double(-state.turn)))
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Turn to north", "轉回北方")))
            .accessibilityHint(Text(verbatim: language.text("Resets the camera to face north.", "一鍵將鏡頭轉回正北。")))
            .accessibilityIdentifier("map3D.compass")
        }
    }

    private func needle(north: Bool, fill: Color) -> some View {
        let half = Map3DCompassNeedle(north: north)
        return half.fill(fill)
            .overlay(half.stroke(Theme.textPrimary, style: StrokeStyle(lineWidth: 1.25, lineJoin: .round)))
    }
}

/// Half the compass's needle, in a 44-point square: from the middle to
/// the tip, 13.5 points long and 10 wide where the halves meet.
private struct Map3DCompassNeedle: Shape {
    let north: Bool

    func path(in rect: CGRect) -> Path {
        let scale = rect.width / 44
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
        }
        var path = Path()
        path.move(to: point(22, north ? 8.5 : 35.5))
        path.addLine(to: point(27, 22))
        path.addLine(to: point(17, 22))
        path.closeSubpath()
        return path
    }
}

/// Decision 517 續: the station tapped on the 3D map, and where its tag
/// stands: set by the screen on a tap, placed by the Metal view each frame
/// as the camera moves, only when it moves a whole point.
@MainActor
@Observable
final class Map3DStationTagState {
    private(set) var station: StationID?
    /// Where the station is drawn, in the view's points; `nil` behind the eye.
    private(set) var point: CGPoint?
    @ObservationIgnored private var anchor: Map3DPoint?

    func show(_ id: StationID?, at anchor: Map3DPoint?, seenBy camera: Map3DCamera) {
        station = anchor == nil ? nil : id
        self.anchor = anchor
        point = anchor.flatMap { camera.screenPoint(of: $0) }.map { CGPoint(x: CGFloat($0.x.rounded()), y: CGFloat($0.y.rounded())) }
        pending = point
    }

    /// Called from the Metal view's frame: the move is taken after the
    /// frame, once, not while the frame (which a view update can start) is
    /// being drawn, so placing the tag never starts another update inside
    /// one.
    func place(seenBy camera: Map3DCamera) {
        let next = anchor.flatMap { camera.screenPoint(of: $0) }.map { CGPoint(x: CGFloat($0.x.rounded()), y: CGFloat($0.y.rounded())) }
        pending = next
        guard next != point, !isPlacing else { return }
        isPlacing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            isPlacing = false
            if pending != point { point = pending }
        }
    }

    @ObservationIgnored private var pending: CGPoint?
    @ObservationIgnored private var isPlacing = false
}

/// Decision 699: the airports' marks on the 3D map: where each stands over
/// its terminal, placed by the Metal view each frame as the camera moves,
/// only when one moves a whole point.
@MainActor
@Observable
final class Map3DAirportMarkState {
    struct Mark: Equatable, Identifiable {
        let id: Int
        let name: String
        let point: CGPoint
        /// Whether the camera is near enough for its name.
        let named: Bool
    }

    /// How high over the terminal's ground a mark points, metres.
    static let height: Float = 45
    /// Within this of the eye a mark carries its airport's name, metres.
    static let namedWithin: Float = 6_000

    private(set) var marks: [Mark] = []
    @ObservationIgnored private var anchors: [(id: Int, name: String, at: Map3DPoint)] = []
    @ObservationIgnored private var pending: [Mark] = []
    @ObservationIgnored private var isPlacing = false

    func set(_ anchors: [(id: Int, name: String, at: Map3DPoint)]) {
        self.anchors = anchors
    }

    /// Called from the Metal view's frame; the move is taken after it, as
    /// the station tag's is (``Map3DStationTagState/place(seenBy:)``).
    func place(seenBy camera: Map3DCamera) {
        let eye = camera.eye
        pending = anchors.compactMap { anchor in
            guard let at = camera.screenPoint(of: anchor.at), at.x > 0, at.y > 60, at.x < camera.viewport.width, at.y < camera.viewport.height
            else { return nil }
            return Mark(id: anchor.id, name: anchor.name, point: CGPoint(x: CGFloat(at.x.rounded()), y: CGFloat(at.y.rounded())),
                        named: (anchor.at - eye).length < Self.namedWithin)
        }
        guard pending != marks, !isPlacing else { return }
        isPlacing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            isPlacing = false
            if pending != marks { marks = pending }
        }
    }
}

/// Decision 699: an aircraft in a capsule over each airport, with its name
/// from near. A tap opens the airports' flights and passengers (the
/// sights' panel) on the 2D map.
struct Map3DAirportMarksView: View {
    let state: Map3DAirportMarkState
    let open: (() -> Void)?

    var body: some View {
        Map3DTrainLabelsLayout {
            ForEach(state.marks) { mark in
                Button {
                    open?()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "airplane")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.accent)
                            .accessibilityHidden(true)
                        if mark.named {
                            Text(verbatim: mark.name)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    .padding(.horizontal, 6)
                    .frame(minHeight: 22)
                    .background(Theme.panel, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.accent, lineWidth: 1.5))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(open != nil)
                .accessibilityLabel(Text(verbatim: mark.name))
                .accessibilityHint(Text(verbatim: DisplayLanguage.app.text("Opens the airports' flights and passengers.", "打開機場的航班與旅客。")))
                .accessibilityIdentifier("map3D.airport.\(mark.id)")
                .layoutValue(key: Map3DTrainLabelFoot.self, value: mark.point)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Decision 517 續: the 2D map's station tag (decision 119,
/// ``StationTagCard``) under the station tapped on the 3D map; its details
/// and pencil open on the 2D map. Shown while that station stays selected
/// and nothing is followed; it pops up as on the 2D map (``MotionRule/pop``).
struct Map3DStationTagView: View {
    let state: Map3DStationTagState
    let session: GameSession
    let open: (_ rename: Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var size = CGSize(width: 160, height: 44)
    /// The map's viewport, measured rather than read in a GeometryReader
    /// (CRASHSWEEP-3).
    @State private var viewport: CGSize = .zero

    /// The controls along the top and the hint along the bottom, kept clear.
    private static let clear: (top: Float, leading: Float, bottom: Float, trailing: Float) = (72, 0, 64, 0)

    // CRASHSWEEP-3: the viewport from `onGeometryChange`, whose measuring
    // closure is sendable, not a GeometryReader's closure, which SwiftUI
    // calls again as the map's size changes and its asynchronous renderer
    // may call off the main thread (CRASH101). The tag waits for the
    // first size.
    var body: some View {
        ZStack(alignment: .topLeading) {
            if viewport != .zero, let tag, let origin = origin(in: viewport) {
                StationTagCard(tag: tag, session: session, details: { open(false) }, rename: { open(true) }, identifier: "map3D.stationTag")
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                    .offset(origin)
                    .transition(.pop(anchor: .top, reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .animation(MotionRule.pop.layout(reduceMotion: reduceMotion), value: state.station)
    }

    private var tag: StationTag? {
        guard session.tool == .select, session.tutorial == nil, !session.isFollowingVehicle,
              let id = state.station, id == session.selectedStationID else { return nil }
        return StationTag(world: session.map3DWorld, station: id)
    }

    private func origin(in viewport: CGSize) -> CGSize? {
        guard let point = state.point,
              let origin = Map3DTap.tagOrigin(under: Float(point.x), Float(point.y), width: Float(size.width), height: Float(size.height),
                                              viewport: (Float(viewport.width), Float(viewport.height)), clear: Self.clear)
        else { return nil }
        return CGSize(width: CGFloat(origin.x), height: CGFloat(origin.y))
    }
}

/// Decision 314: the trains' labels now, set by the Metal view each frame
/// and drawn by ``Map3DTrainLabelsView``; set only when they move a whole
/// point or change, so a still map redraws nothing.
@MainActor
@Observable
final class Map3DTrainLabelState {
    private(set) var labels: [Map3DTrainLabels.Label] = []

    func show(_ next: [Map3DTrainLabels.Label]) {
        let rounded = next.map { Map3DTrainLabels.Label(train: $0.train, info: $0.info, x: $0.x.rounded(), y: $0.y.rounded()) }
        if rounded != labels { labels = rounded }
    }
}

/// Decision 314 & Playable 3D (Step 1): over the front of a few trains near
/// the middle, close up, the line's badge (decision 216) and its riders over
/// its capacity, on a small tag whose foot points at the train. When `onTap`
/// is provided, tapping a tag follows that train directly in 3D.
struct Map3DTrainLabelsView: View {
    let state: Map3DTrainLabelState
    let world: GameWorld
    var onTap: ((TrainID) -> Void)? = nil

    var body: some View {
        // CRASHSWEEP-3: each tag's foot placed by a Layout of the app's own,
        // which SwiftUI calls as plain (not main-actor) code, rather than
        // by alignment guides, whose closures are main-actor code that its
        // asynchronous renderer may call off the main thread (CRASH101).
        Map3DTrainLabelsLayout {
            ForEach(state.labels, id: \.train) { label in
                if let onTap {
                    Button {
                        onTap(label.train)
                    } label: {
                        tag(label.info)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text(verbatim: DisplayLanguage.app.text("Follows this train in 3D.", "在 3D 中跟隨這班列車。")))
                    .accessibilityIdentifier("map3D.trainLabel.\(label.train.rawValue)")
                    .layoutValue(key: Map3DTrainLabelFoot.self, value: CGPoint(x: CGFloat(label.x), y: CGFloat(label.y)))
                } else {
                    tag(label.info)
                        .layoutValue(key: Map3DTrainLabelFoot.self, value: CGPoint(x: CGFloat(label.x), y: CGFloat(label.y)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(onTap != nil)
    }

    private func tag(_ info: Map3DTrainLabels.Info) -> some View {
        HStack(spacing: 4) {
            LineCodeBadge(code: info.code, color: Palette.lineColor(info.line, custom: world.line(id: info.line)?.color), size: .small)
            Text(verbatim: DisplayLanguage.app.text("\(info.riders)/\(info.capacity)", "\(info.riders)／\(info.capacity)"))
                .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(Palette.markerFill, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: DisplayLanguage.app.text("Line \(info.code), \(info.riders) riding of \(info.capacity)",
                                                                    "\(info.code) 線，載客 \(info.riders)／定員 \(info.capacity)")))
    }
}

/// Where a train's tag points, in the 3D map's points: the middle of the
/// tag's bottom edge (``Map3DTrainLabelsLayout``).
private struct Map3DTrainLabelFoot: LayoutValueKey {
    static let defaultValue = CGPoint.zero
}

/// ``Map3DTrainLabelsView``'s tags, each with the middle of its bottom
/// edge at its ``Map3DTrainLabelFoot``. As large as it is offered. (The
/// alignment guides it replaced placed the tags only against one another:
/// the stack shrank to them, so a lone tag sat in the screen's top-left
/// corner rather than over its train.)
private struct Map3DTrainLabelsLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let foot = subview[Map3DTrainLabelFoot.self]
            subview.place(at: CGPoint(x: bounds.minX + foot.x, y: bounds.minY + foot.y), anchor: .bottom,
                          proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// Playable 3D (Step 1): projects ``MapMarks/Bubble`` alerts into 3D screen
/// space each camera frame, updating SwiftUI only when the layout changes by
/// a whole point (same off-frame coalescing pattern as ``Map3DAirportMarkState``).
@MainActor
@Observable
final class Map3DAlertBubblesState {
    private(set) var layout: Map3DAlertProjection.Layout = .empty
    @ObservationIgnored private var anchors: [Map3DAlertProjection.Anchor] = []
    @ObservationIgnored private var pending: Map3DAlertProjection.Layout = .empty
    @ObservationIgnored private var isPlacing = false
    /// Device safe-area insets (Dynamic Island / notch / home indicator) so
    /// projected bubbles never overlap hardware cutouts in portrait or landscape.
    @ObservationIgnored var safeAreaInsets = EdgeInsets()

    func set(_ anchors: [Map3DAlertProjection.Anchor]) {
        self.anchors = anchors
        if anchors.isEmpty {
            pending = .empty
            if layout != .empty { layout = .empty }
        }
    }

    func place(seenBy camera: Map3DCamera) {
        let next = Map3DAlertProjection.layout(
            anchors: anchors,
            camera: camera,
            clearTop: Float(safeAreaInsets.top) + 112,
            clearBottom: Float(safeAreaInsets.bottom) + 84,
            clearLeading: Float(safeAreaInsets.leading) + 24,
            clearTrailing: Float(safeAreaInsets.trailing) + 24
        )
        pending = next
        guard next != layout, !isPlacing else { return }
        isPlacing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            isPlacing = false
            if pending != layout { layout = pending }
        }
    }
}

/// Playable 3D (Step 1): world-anchored alert bubbles floating over stations,
/// stuck trains and sights in 3D, plus a compact corner badge for overflow alerts.
/// Tapping any alert acts directly inside 3D without bouncing back to 2D.
struct Map3DAlertBubblesView: View {
    let state: Map3DAlertBubblesState
    let language: DisplayLanguage
    let onSelect: (MapAlert) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var listOpen = false
    @State private var viewportHeight: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // Projected 3D world coordinates align 1:1 with the full-screen Metal
            // view, while Map3DAlertProjection clamps bubbles inside safe areas.
            Map3DTrainLabelsLayout {
                ForEach(state.layout.onMap) { placed in
                    bubbleButton(placed.bubble, more: placed.more)
                        .layoutValue(key: Map3DTrainLabelFoot.self, value: CGPoint(x: CGFloat(placed.x), y: CGFloat(placed.y)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()

            // Corner badge lives inside the safe area at the bottom-leading corner
            // (never overlapping the Dynamic Island / notch or the top HUD).
            if !state.layout.folded.isEmpty {
                foldedBadge(state.layout.folded)
                    .padding(.leading, CGFloat(HUDMargins.edge))
                    .padding(.bottom, CGFloat(HUDMargins.edge))
                    .transition(.pop(reduceMotion: reduceMotion))
            }
        }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { insets in
            state.safeAreaInsets = insets
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            viewportHeight = height
        }
        .animation(MotionRule.pop.layout(reduceMotion: reduceMotion), value: state.layout.folded.isEmpty)
        .onChange(of: state.layout.folded.isEmpty) { _, empty in
            if empty { listOpen = false }
        }
    }

    private func bubbleButton(_ bubble: MapMarks.Bubble, more: Int) -> some View {
        let alert = bubble.alert
        let text = Self.bubbleText(bubble, more: more, in: language)
        let why = bubble.waitReason?.text(in: language)
        return Button {
            listOpen = false
            onSelect(alert)
        } label: {
            HStack(spacing: 4) {
                Self.glyph(alert).image
                    .resizable()
                    .scaledToFit()
                    .frame(width: 12, height: 12)
                    .foregroundStyle(Theme.panel)
                    .frame(width: 19, height: 19)
                    .background(Self.tint(alert), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: text)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let why {
                        Text(verbatim: why)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, 8)
            .frame(maxWidth: 200, minHeight: 28, alignment: .leading)
            .background(Theme.panel, in: Capsule())
            .overlay(Capsule().strokeBorder(Self.tint(alert), lineWidth: 1.5))
            .background(Capsule().fill(Color.black.opacity(0.18)).offset(y: 2))
            .contentShape(Capsule())
        }
        .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 44, height: 28)))
        .accessibilityLabel(Text(verbatim: why.map { "\(text), \($0)" } ?? text))
        .accessibilityHint(Text(verbatim: language.text("Opens it right here in 3D.", "在 3D 畫面直接處理。")))
        .accessibilityIdentifier("map3D.alert")
    }

    private func foldedBadge(_ bubbles: [MapMarks.Bubble]) -> some View {
        let rowHeight: CGFloat = 34
        let maxListHeight: CGFloat = {
            if verticalSizeClass == .compact {
                // Keep well below the top-left 2D / Build / Spotter buttons in landscape.
                let room = viewportHeight > 0 ? viewportHeight - 196 : 110
                return max(76, min(room, 110))
            }
            let room = viewportHeight > 0 ? viewportHeight - 260 : 178
            return max(110, min(room, 178))
        }()
        return VStack(alignment: .leading, spacing: 4) {
            if listOpen {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(bubbles, id: \.alert.id) { item in
                            let alert = item.alert
                            let text = Self.bubbleText(item, more: 0, in: language)
                            Button {
                                listOpen = false
                                onSelect(alert)
                            } label: {
                                HStack(spacing: 6) {
                                    Self.glyph(alert).image
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 11, height: 11)
                                        .foregroundStyle(Theme.panel)
                                        .frame(width: 18, height: 18)
                                        .background(Self.tint(alert), in: Circle())
                                        .accessibilityHidden(true)
                                    Text(verbatim: text)
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8)
                                .frame(minHeight: rowHeight)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: text))
                            .accessibilityIdentifier("map3D.alerts.row")
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(width: 228, height: min(CGFloat(bubbles.count) * rowHeight + 8, maxListHeight))
                .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.textSecondary.opacity(0.35), lineWidth: 1))
                .transition(.pop(reduceMotion: reduceMotion))
            }

            Button {
                listOpen.toggle()
            } label: {
                HStack(spacing: 4) {
                    MapGlyph.warning.image
                        .resizable()
                        .scaledToFit()
                        .frame(width: 12, height: 12)
                        .foregroundStyle(Theme.panel)
                        .frame(width: 19, height: 19)
                        .background(Self.tint(bubbles[0].alert), in: Circle())
                        .accessibilityHidden(true)
                    Text(verbatim: "\(bubbles.count)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: listOpen ? "chevron.down" : "chevron.up")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityHidden(true)
                }
                .padding(.leading, 4)
                .padding(.trailing, 8)
                .frame(minHeight: 28)
                .glassBackground(in: Capsule(), interactive: true)
                .overlay(Capsule().strokeBorder(Self.tint(bubbles[0].alert), lineWidth: 1.5))
                .contentShape(Capsule())
            }
            .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 44, height: 28)))
            .accessibilityLabel(Text(verbatim: MapClutter.badgeText(bubbles.count, in: language)))
            .accessibilityIdentifier("map3D.alerts")
        }
        .animation(MotionRule.pop.layout(reduceMotion: reduceMotion), value: listOpen)
    }

    private static func bubbleText(_ bubble: MapMarks.Bubble, more: Int, in language: DisplayLanguage) -> String {
        let subject = bubble.trainName ?? bubble.sight.map { language.text($0.englishName, $0.name) }
        let text = bubble.alert.text(in: language, lineName: bubble.lineName, subject: subject)
        return more > 0 ? "\(text) \(MapClutter.moreText(more))" : text
    }

    private static func glyph(_ alert: MapAlert) -> MapGlyph {
        switch alert.kind {
        case .crowded: .crowd
        case .full: .full
        case .lineWithoutTrains: .train
        case .lineLosingMoney: .warning
        case .materialsShort: .office
        case .trainStuck: .train
        case .sightWithoutStation: .star
        case .insolvency: .warningSolid
        }
    }

    private static func tint(_ alert: MapAlert) -> Color {
        switch alert.kind {
        case .crowded: Theme.warning
        case .full: Theme.error
        case .lineWithoutTrains: Theme.primary
        case .lineLosingMoney: Theme.error
        case .materialsShort: Theme.warning
        case .trainStuck: Theme.error
        case .sightWithoutStation: Theme.primary
        case .insolvency: Theme.error
        }
    }
}

/// Playable 3D (Step 2): quick in-3D construction modes that run directly on
/// top of the 3D scene with live ghost tracks and catchment radius rings.
enum Map3DQuickBuildTool: Equatable {
    case track
    case station
}

/// Playable 3D (Steps 1 & 2): compact management and quick-build pills along
/// the bottom edge so players can lay track, place stations, and manage Lines
/// or Finance directly over the 3D scene without bouncing back to 2D.
struct Map3DManageDock: View {
    let language: DisplayLanguage
    let startTrack: () -> Void
    let startStation: () -> Void
    let openLines: () -> Void
    let openEconomy: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            dockButton(
                title: language.text("Track", "鋪軌"),
                systemImage: "point.topleft.down.curvedto.point.bottomright.up",
                id: "map3D.manage.track",
                action: startTrack
            )
            dockButton(
                title: language.text("Station", "設站"),
                systemImage: "tram.fill",
                id: "map3D.manage.station",
                action: startStation
            )
            dockButton(
                title: language.text("Lines", "路線"),
                systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                id: "map3D.manage.lines",
                action: openLines
            )
            dockButton(
                title: language.text("Finance", "財務"),
                systemImage: "chart.line.uptrend.xyaxis",
                id: "map3D.manage.economy",
                action: openEconomy
            )
        }
    }

    private func dockButton(title: String, systemImage: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: systemImage)
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minHeight: 38)
            .glassBackground(in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// Playable 3D (Step 2): compact floating construction bar and confirm pill
/// for laying track or placing stations directly in 3D with live ghost preview
/// and terrain-draped catchment rings.
struct Map3DBuildBar: View {
    let session: GameSession
    let language: DisplayLanguage
    let activeTool: Map3DQuickBuildTool
    let switchTool: (Map3DQuickBuildTool) -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            confirmBanner

            HStack(spacing: 6) {
                modeChip(
                    title: language.text("Track", "鋪軌"),
                    systemImage: "point.topleft.down.curvedto.point.bottomright.up",
                    selected: activeTool == .track,
                    id: "map3D.buildBar.track"
                ) {
                    switchTool(.track)
                }

                modeChip(
                    title: language.text("Station", "設站"),
                    systemImage: "tram.fill",
                    selected: activeTool == .station,
                    id: "map3D.buildBar.station"
                ) {
                    switchTool(.station)
                }

                if activeTool == .track {
                    Button {
                        session.networkBuildsDouble.toggle()
                    } label: {
                        Text(verbatim: session.networkBuildsDouble
                             ? language.text("Double", "雙線")
                             : language.text("Single", "單線"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(session.networkBuildsDouble ? Theme.primary : Theme.textPrimary)
                            .padding(.horizontal, 9)
                            .frame(minHeight: 36)
                            .glassBackground(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map3D.buildBar.double")

                    heightControl
                }

                if session.canUndo {
                    Button {
                        session.undo()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 36, height: 36)
                            .glassBackground(in: Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: language.text("Undo", "復原")))
                    .accessibilityIdentifier("map3D.buildBar.undo")
                }

                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 36, height: 36)
                        .glassBackground(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: language.text("Done building", "完成建設")))
                .accessibilityIdentifier("map3D.buildBar.done")
            }
        }
    }

    @ViewBuilder
    private var confirmBanner: some View {
        switch activeTool {
        case .track:
            if let preview = session.networkPreview {
                let canBuild = preview.problem == nil && preview.cost != nil
                let lengthText = NetworkBuilding.lengthText(preview.length, in: language)
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        if let cost = preview.cost, preview.problem == nil {
                            Text(verbatim: "\(lengthText) · \(cost.moneyText)")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                        } else {
                            Text(verbatim: preview.problemBrief ?? preview.problem ?? language.text("Cannot build here", "此處無法鋪設"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.error)
                                .lineLimit(2)
                        }
                    }
                    Button {
                        session.clearNetworkDraft()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .frame(width: 30, height: 30)
                            .background(Theme.textSecondary.opacity(0.16), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: language.text("Cancel track draft", "取消軌道預覽")))
                    .accessibilityIdentifier("map3D.buildBar.cancel")

                    Button {
                        session.buildNetworkTrack()
                    } label: {
                        Label(language.text("Build", "鋪設"), systemImage: "checkmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(canBuild ? Theme.panel : Theme.textSecondary)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .background(canBuild ? Theme.primary : Theme.textSecondary.opacity(0.2), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canBuild)
                    .accessibilityIdentifier("map3D.buildBar.confirm")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassBackground(in: Capsule())
            } else if session.networkStart != nil, session.networkEnd != nil {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(verbatim: language.text("Calculating track…", "計算軌道中…"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                    Button {
                        session.clearNetworkDraft()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .frame(width: 24, height: 24)
                            .background(Theme.textSecondary.opacity(0.16), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map3D.buildBar.cancel")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassBackground(in: Capsule())
            } else if session.networkStart != nil {
                HStack(spacing: 8) {
                    Text(verbatim: language.text("Tap destination on the 3D map", "在 3D 地圖點選終點"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                    Button {
                        session.clearNetworkDraft()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .frame(width: 24, height: 24)
                            .background(Theme.textSecondary.opacity(0.16), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map3D.buildBar.cancel")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassBackground(in: Capsule())
            } else {
                Text(verbatim: language.text("Tap the 3D map to start laying track", "點 3D 地圖選擇軌道起點"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassBackground(in: Capsule())
            }

        case .station:
            if let site = session.platformSitePlanPoint,
               session.networkPlatformStretch != nil {
                Map3DStationConfirmBanner(session: session, site: site, language: language)
            } else {
                Text(verbatim: language.text("Tap an existing track to place a station", "點現有軌道放置車站並預覽集客圈"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassBackground(in: Capsule())
            }
        }
    }

    private func modeChip(title: String, systemImage: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(selected ? Theme.panel : Theme.textPrimary)
                .padding(.horizontal, 10)
                .frame(minHeight: 36)
                .background(selected ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Color.clear), in: Capsule())
                .glassBackground(in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private static let heightPresetsMetres: [Int] = [64, 48, 32, 24, 16, 8, 0, -8, -16, -24, -32, -48, -64]

    private var heightControl: some View {
        let canLower = session.networkHeight > NetworkBuilding.heightRange.lowerBound
        let canRaise = session.networkHeight < NetworkBuilding.heightRange.upperBound
        return HStack(spacing: 0) {
            Button {
                adjustHeight(by: -TrackStructure.clearance)
            } label: {
                Image(systemName: "minus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(canLower ? Theme.textPrimary : Theme.textSecondary.opacity(0.45))
                    .frame(width: 28, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canLower)
            .accessibilityLabel(Text(verbatim: language.text("Lower track 8 m", "降低 8 公尺")))
            .accessibilityIdentifier("map3D.buildBar.heightDown")

            Menu {
                Section(language.text("Fine adjust (±2 m)", "微調（±2 公尺）")) {
                    Button {
                        adjustHeight(by: NetworkBuilding.heightStep)
                    } label: {
                        Label(language.text("+2 m", "+2 公尺"), systemImage: "arrow.up")
                    }
                    .disabled(!canRaise)
                    Button {
                        adjustHeight(by: -NetworkBuilding.heightStep)
                    } label: {
                        Label(language.text("-2 m", "-2 公尺"), systemImage: "arrow.down")
                    }
                    .disabled(!canLower)
                }
                Section(language.text("Track height (-64 m to +64 m)", "軌道高度（-64m ～ +64m）")) {
                    ForEach(Self.heightPresetsMetres, id: \.self) { metres in
                        let value = Int64(metres) * WorldCoordinate.unitsPerMetre
                        Button {
                            session.networkStructure = .automatic
                            session.networkHeight = value
                        } label: {
                            let label = presetLabel(metres)
                            if session.networkHeight == value {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(verbatim: label)
                            }
                        }
                    }
                }
            } label: {
                Text(verbatim: heightBadgeText)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(session.networkHeight == 0 ? Theme.textPrimary : Theme.primary)
                    .padding(.horizontal, 4)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("map3D.buildBar.height")

            Button {
                adjustHeight(by: TrackStructure.clearance)
            } label: {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(canRaise ? Theme.textPrimary : Theme.textSecondary.opacity(0.45))
                    .frame(width: 28, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canRaise)
            .accessibilityLabel(Text(verbatim: language.text("Raise track 8 m", "升高 8 公尺")))
            .accessibilityIdentifier("map3D.buildBar.heightUp")
        }
        .padding(.horizontal, 2)
        .glassBackground(in: Capsule(), interactive: true)
    }

    private func presetLabel(_ metres: Int) -> String {
        if metres > 0 {
            return language.text("Elevated +\(metres) m", "高架 +\(metres) 公尺")
        } else if metres < 0 {
            return language.text("Tunnel \(metres) m", "地下 \(metres) 公尺")
        }
        return language.text("Ground 0 m", "地面 0 公尺")
    }

    private var heightBadgeText: String {
        let metres = Int((Double(session.networkHeight) / Double(WorldCoordinate.unitsPerMetre)).rounded())
        if metres > 0 {
            return "+\(metres)m"
        } else if metres < 0 {
            return "\(metres)m"
        }
        return language.text("0m", "地面")
    }

    private func adjustHeight(by delta: Int64) {
        session.networkStructure = .automatic
        let clamped = min(
            max(session.networkHeight + delta, NetworkBuilding.heightRange.lowerBound),
            NetworkBuilding.heightRange.upperBound
        )
        session.networkHeight = clamped
    }
}

/// Playable 3D (Step 2): caches the catchment land-cell scan per picked site
/// so 600× simulation ticks never re-scan `world.land.totals` on the main thread.
private struct Map3DStationConfirmBanner: View {
    let session: GameSession
    let site: PlanPoint
    let language: DisplayLanguage
    @State private var cachedSite: PlanPoint?
    @State private var cachedCaption: String = ""

    var body: some View {
        let layout = session.networkStationLayoutPreview
        let cost = layout.map(\.cost) ?? session.networkPlatformCost
        let title: String = {
            if let existingID = session.platformStationID,
               let existing = session.map3DWorld.station(id: existingID) {
                return language.text("Add platform at \(existing.name)", "\(existing.name) 增建月台")
            }
            let name = session.stationName.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? language.text("New Station", "新車站") : name
        }()
        let problem = layout?.problem
        let canBuild = problem == nil

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if let cost {
                        Text(verbatim: cost.moneyText)
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.primary)
                    }
                }
                Text(verbatim: problem ?? cachedCaption)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(problem != nil ? Theme.error : Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: 220, alignment: .leading)

            Button {
                session.clearNetworkDraft()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .frame(width: 30, height: 30)
                    .background(Theme.textSecondary.opacity(0.16), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Cancel station placement", "取消設站預覽")))
            .accessibilityIdentifier("map3D.buildBar.cancel")

            Button {
                session.addNetworkPlatform()
            } label: {
                Label(language.text("Place", "設站"), systemImage: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(canBuild ? Theme.panel : Theme.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .background(canBuild ? Theme.primary : Theme.textSecondary.opacity(0.2), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canBuild)
            .accessibilityIdentifier("map3D.buildBar.confirm")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassBackground(in: Capsule())
        .onChange(of: site, initial: true) { _, nextSite in
            guard cachedSite != nextSite else { return }
            cachedSite = nextSite
            if let catchment = session.platformSiteCatchment {
                cachedCaption = session.platformSiteCaption(catchment, at: nextSite)
            } else {
                cachedCaption = ""
            }
        }
    }
}

/// Playable 3D (Step 2): unified, performance-budgeted projection state for
/// railway stations (bird's-eye only), bus stops, ferry piers, and cableway stations.
@MainActor
@Observable
final class Map3DTransitMarkState {
    private(set) var marks: [Map3DTransitMarks.Placed] = []
    @ObservationIgnored private var anchors: [Map3DTransitMarks.Anchor] = []
    @ObservationIgnored private var pending: [Map3DTransitMarks.Placed] = []
    @ObservationIgnored private var isPlacing = false
    @ObservationIgnored var safeAreaInsets = EdgeInsets()

    func set(_ anchors: [Map3DTransitMarks.Anchor]) {
        self.anchors = anchors
        if anchors.isEmpty {
            pending = []
            if !marks.isEmpty { marks = [] }
        }
    }

    func place(seenBy camera: Map3DCamera) {
        let next = Map3DTransitMarks.layout(
            anchors: anchors,
            camera: camera,
            clearTop: Float(safeAreaInsets.top) + 96,
            clearBottom: Float(safeAreaInsets.bottom) + 76,
            clearLeading: Float(safeAreaInsets.leading) + 18,
            clearTrailing: Float(safeAreaInsets.trailing) + 18
        )
        pending = next
        guard next != marks, !isPlacing else { return }
        isPlacing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            isPlacing = false
            if pending != marks { marks = pending }
        }
    }
}

/// Playable 3D (Step 2): unified tappable 3D transit stop pins covering railway
/// stations (bird's-eye), bus stops, ferry piers, and cableway stations under a
/// strict on-screen performance cap (≤ 16 simultaneous pins).
struct Map3DTransitMarksView: View {
    let state: Map3DTransitMarkState
    let world: GameWorld
    let language: DisplayLanguage
    let onSelect: (Map3DTransitMarks.Anchor) -> Void

    var body: some View {
        ZStack {
            Map3DTrainLabelsLayout {
                ForEach(state.marks) { placed in
                    let tint = tintColor(for: placed.anchor)
                    let icon = symbolName(for: placed.anchor.target)
                    Button {
                        onSelect(placed.anchor)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: icon)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.panel)
                                .frame(width: 18, height: 18)
                                .background(tint, in: Circle())
                                .accessibilityHidden(true)
                            if placed.named {
                                Text(verbatim: placed.anchor.label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: 112, alignment: .leading)
                            }
                        }
                        .padding(.leading, 3)
                        .padding(.trailing, placed.named ? 7 : 3)
                        .frame(minHeight: 24)
                        .background(Theme.panel, in: Capsule())
                        .overlay(Capsule().strokeBorder(tint, lineWidth: 1.5))
                        .background(Capsule().fill(Color.black.opacity(0.16)).offset(y: 1.5))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 44, height: 32)))
                    .accessibilityLabel(Text(verbatim: accessibilityTitle(for: placed.anchor)))
                    .accessibilityHint(Text(verbatim: language.text("Inspects this stop in 3D.", "在 3D 查看此站點。")))
                    .accessibilityIdentifier("map3D.transit.\(placed.anchor.id)")
                    .layoutValue(key: Map3DTrainLabelFoot.self, value: CGPoint(x: CGFloat(placed.x), y: CGFloat(placed.y)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
        }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { insets in
            state.safeAreaInsets = insets
        }
    }

    private func symbolName(for target: Map3DTransitMarks.Target) -> String {
        switch target {
        case .railStation: "tram.fill"
        case .busStop: "bus.fill"
        case .ferryPier: "ferry.fill"
        case .cablewayStop: "cablecar.fill"
        }
    }

    private func tintColor(for anchor: Map3DTransitMarks.Anchor) -> Color {
        switch anchor.target {
        case .railStation:
            if let lineID = anchor.lineID {
                return Palette.lineColor(lineID, custom: world.line(id: lineID)?.color)
            }
            return Theme.primary
        case .busStop:
            if let lineID = anchor.lineID {
                return Palette.lineColor(lineID, custom: world.line(id: lineID)?.color)
            }
            return Theme.accent
        case .ferryPier:
            return Color(red: 0.14, green: 0.56, blue: 0.88)
        case .cablewayStop:
            return Color(red: 0.88, green: 0.52, blue: 0.14)
        }
    }

    private func accessibilityTitle(for anchor: Map3DTransitMarks.Anchor) -> String {
        let prefix = switch anchor.target {
        case .railStation: language.text("Station", "車站")
        case .busStop: language.text("Bus stop", "公車站牌")
        case .ferryPier: language.text("Ferry pier", "渡輪碼頭")
        case .cablewayStop: language.text("Cableway station", "纜車站")
        }
        return "\(prefix) \(anchor.label)"
    }
}
