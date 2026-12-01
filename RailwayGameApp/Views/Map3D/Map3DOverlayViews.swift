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
            .padding(.bottom, 16)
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

/// Decision 314: over the front of a few trains near the middle, close up,
/// the line's badge (decision 216) and its riders over its capacity, on a
/// small tag whose foot points at the train. Not touchable: the map under
/// it takes the fingers.
struct Map3DTrainLabelsView: View {
    let state: Map3DTrainLabelState
    let world: GameWorld

    var body: some View {
        // CRASHSWEEP-3: each tag's foot placed by a Layout of the app's own,
        // which SwiftUI calls as plain (not main-actor) code, rather than
        // by alignment guides, whose closures are main-actor code that its
        // asynchronous renderer may call off the main thread (CRASH101).
        Map3DTrainLabelsLayout {
            ForEach(state.labels, id: \.train) { label in
                tag(label.info)
                    .layoutValue(key: Map3DTrainLabelFoot.self, value: CGPoint(x: CGFloat(label.x), y: CGFloat(label.y)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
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
