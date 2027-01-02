import Foundation
import GameCore
import GamePresentation
import QuartzCore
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

/// Decision 1903: the clock with the place under it in one card, as high as
/// the speeds beside it, while a vehicle is followed on a phone on its side.
/// As wide as the clock: a new place's name moves nothing.
struct Map3DClockPlaceCard: View {
    let session: GameSession
    let currentPlace: Map3DCurrentPlaceState
    let showsPlace: Bool

    var body: some View {
        let language = session.language
        let clock = session.map3DWorld.clock.shortCalendarText(in: language)
        let place = showsPlace ? currentPlace.place : nil
        VStack(alignment: .leading, spacing: 2) {
            row("clock.fill", clock)
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: language.text("Game time \(clock)", "遊戲時間 \(clock)")))
                .accessibilityIdentifier("map3D.clock")
            if place != nil {
                // The place's line, whose own width does not count.
                row("mappin", " ")
                    .hidden()
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let place {
                row(place.symbolName, place.primary)
                    .minimumScaleFactor(0.8)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: place.accessibilityLabel(in: language)))
                    .accessibilityIdentifier("map3D.currentPlace")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minHeight: 48)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .allowsHitTesting(false)
    }

    private func row(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.primary)
                // Both lines' words begin at one edge, whatever the sign.
                .frame(width: 14)
            Text(verbatim: text)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
        }
    }
}

/// Decision 1238 (`MAP3D-DRIVE-MENU-FPS-REBUILD`): mirrors the Metal view's
/// latest frame statistics so 1 Hz FPS ticks redraw only ``Map3DStatsButton``
/// instead of re-evaluating ``Map3DPreviewScreen`` and ``Map3DTopBarStack``
/// (which caused open Liquid Glass menus to ghost and reset scroll).
@MainActor
@Observable
final class Map3DStatsState {
    private(set) var stats: Map3DMetalView.Stats?

    func update(_ next: Map3DMetalView.Stats) {
        if stats != next {
            stats = next
        }
    }
}

/// Decision 1238 (`MAP3D-DRIVE-MENU-FPS-REBUILD`): isolated leaf view for the
/// 3D frame-rate pill and expandable timing details, reading
/// ``Map3DStatsState/stats`` only inside this view.
struct Map3DStatsButton: View {
    let state: Map3DStatsState
    /// Decision 1903: small, for the corner under the speeds.
    var isSmall = false
    @State private var showsDetails = false
    /// The fps pill's height, measured, which the details card opens under.
    @State private var pillHeight: CGFloat = 0

    var body: some View {
        if let stats = state.stats {
            Button {
                showsDetails.toggle()
            } label: {
                let text = Text(verbatim: "\(Int(stats.framesPerSecond.rounded())) fps")
                if isSmall {
                    text
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        // Decision 677: a material, as the large one is.
                        .background(.regularMaterial, in: Capsule())
                        .frame(minWidth: 44, minHeight: 44, alignment: .topTrailing)
                        .contentShape(Rectangle())
                } else {
                    text
                        .font(.headline.monospacedDigit())
                        .statsCard()
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("map3D.stats")
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pillHeight = $0 }
            // Decision 1256: the timing lines open as a card under the
            // pill, over the map rather than in the top bar's row, so
            // opening them no longer widens the row: the speed capsule
            // stays where it was and the card, held to the trailing side,
            // keeps clear of the edge label ahead at the top's middle
            // (iPad portrait, "往中山").
            .overlay(alignment: .topTrailing) {
                if showsDetails {
                    Button {
                        showsDetails = false
                    } label: {
                        statsDetails(stats)
                    }
                    .buttonStyle(.plain)
                    .offset(y: pillHeight + 6)
                    .accessibilityIdentifier("map3D.statsDetails")
                }
            }
            .zIndex(1)
        }
    }

    private func statsDetails(_ stats: Map3DMetalView.Stats) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Group {
                Text(verbatim: String(format: "CPU %.1f ms · GPU %.1f ms", stats.cpuMilliseconds, stats.gpuMilliseconds))
                // Decision 485: the main thread's busy time a frame
                // and its longest stretch, the game loop's ticks with it.
                Text(verbatim: String(format: "main %.1f ms · longest %.0f ms", stats.mainMilliseconds, stats.mainLongestMilliseconds))
                // The CPU waiting for the screen, apart from its work
                // (the far view's 16.6 ms, 2026-10-21), and the pixels a
                // point drawn (Map3DDrawScale).
                Text(verbatim: String(format: "wait %.1f ms · %.0f×", stats.waitMilliseconds, stats.drawScale))
                Text(verbatim: "\(stats.drawCalls) draws · \(stats.triangles.formatted()) triangles")
                // Decision 1244: the frame's triangles taken apart, to
                // set beside the two budgets below: the still scene, the
                // rest (what moves, the closest detail, the sky), and the
                // sun's shadow map each time it is drawn again.
                Text(verbatim: "scene budgeted \(stats.sceneTriangles.formatted()) · rest \(stats.restTriangles.formatted())"
                    + " · sun map \(stats.sunMapTriangles.formatted()) a redraw")
                Text(verbatim: "\(stats.people) people · \(stats.vehicles) vehicles · \(stats.streetDetail)")
                // Decision 417: the rung climbed to; decision 1062: its
                // two budgets, and Low Power Mode.
                if let level = stats.level { Text(verbatim: level.debugLine(lowPower: stats.lowPower)) }
                // Decision 394: the cab deep in a tunnel draws only
                // what is under the ground.
                if stats.underground { Text(verbatim: "underground") }
                // Decision 645 (D6): the light the last frame drew.
                // Decision 750: the models on the GPU so far.
                Text(verbatim: String(format: "models %d/%d · %.0f MB", stats.modelsMade, stats.models, stats.modelMegabytes))
                // WURI-FPS (decision 1027): the still scene held, and the
                // longest handing over of its chunks on the main thread.
                Text(verbatim: String(format: "scene %d chunks · %.0f MB · placing %.0f ms", stats.sceneChunks, stats.sceneMegabytes,
                                      stats.placingLongestMilliseconds))
                Text(verbatim: String(format: "light %02d:%02d · night %.2f · lights %.2f", Int(stats.drawnHour) % 24,
                                      Int(stats.drawnHour * 60) % 60, stats.drawnNight, stats.drawnLights))
            }
            .font(.caption2.monospacedDigit())
            .multilineTextAlignment(.trailing)
        }
        // A set width: an overlay is offered the pill's own small width.
        .frame(width: 280, alignment: .trailing)
        .fixedSize(horizontal: false, vertical: true)
        .statsCard()
    }
}

private extension View {
    /// Decision 677: stays a material, so the frame rate read here compares
    /// with the readings before it.
    func statsCard() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Decision 1077 (SMALLSF-COMPASS-EDGE-LABELS): mirrors the distant edge
/// destination labels for the 3D camera so updates redraw only the edge
/// overlay, not the whole 3D map screen.
@MainActor
@Observable
final class Map3DCompassEdgeLabelsState {
    var labels: Map3DCompassEdgeLabels = .empty
    /// Decision 2572: the company bar's own row on a phone on its side
    /// reaches the middle of the edges; the two there stand under it.
    var isUnderBarRow = false
}

/// Decision 1648 (`YEO-2`) & Decision 1662: mirrors the 3D camera's world-space
/// pose for the corner minimap's live FOV cone with time-and-delta throttling
/// and active-state gating so collapsed or hidden minimaps never trigger 60–120 Hz
/// SwiftUI redraws.
@MainActor
@Observable
final class Map3DMiniMapState {
    private(set) var pose: MiniMapCameraPose?
    /// Decision 1859: the square of the plan the camera looks at, which
    /// changes about once a kilometre: where the tools mark the ground.
    private(set) var square: CellPosition?

    @ObservationIgnored private var tracker = MiniMapCameraPoseTracker()

    func setActive(_ active: Bool, at time: Double = CACurrentMediaTime()) {
        if tracker.setActive(active, at: time) {
            pose = tracker.currentPose
        }
    }

    func update(camera: Map3DCamera, in scene: Map3DScene, at time: Double, force: Bool = false) {
        let looked = Map3DToolBackdrop.square(at: camera, in: scene)
        if square != looked { square = looked }
        if tracker.update(MiniMapCameraPoseTracker.Sample(camera: camera, in: scene), at: time, force: force) {
            pose = tracker.currentPose
        }
    }
}

/// Decision 1648 (`YEO-2`) & Decision 1662: splits collapsed and expanded 3D
/// minimap states so the collapsed button never observes
/// ``Map3DMiniMapState/pose``; expanding immediately syncs the latest camera
/// pose.
struct Map3DMiniMapOverlay: View {
    let map: MiniMap
    let state: Map3DMiniMapState
    let language: DisplayLanguage
    let longestSide: Double
    /// Whether it stands at the bottom leading corner, not the trailing one
    /// (``MapStageHUD/miniMapLeads``).
    var leads = false
    let onTap: (MiniMap.WorldPoint) -> Void
    let onDrag: (MiniMap.WorldPoint) -> Void

    @AppStorage(MiniMapView.openKey) private var isOpen = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if isOpen {
                Map3DExpandedMiniMap(
                    map: map,
                    state: state,
                    language: language,
                    longestSide: longestSide,
                    onFold: {
                        state.setActive(false)
                        isOpen = false
                    },
                    onTap: onTap,
                    onDrag: onDrag
                )
                .transition(.pop(from: 0.6, anchor: leads ? .bottomLeading : .bottomTrailing, reduceMotion: reduceMotion))
            } else {
                MiniMapCollapsedButton(
                    language: language,
                    accessibilityID: "map3D.minimap.open"
                ) {
                    state.setActive(true)
                    isOpen = true
                }
                .transition(.pop(from: 0.6, anchor: leads ? .bottomLeading : .bottomTrailing, reduceMotion: reduceMotion))
            }
        }
        .animation(MotionRule.pop.layout(reduceMotion: reduceMotion), value: isOpen)
        .onChange(of: isOpen, initial: true) { _, expanded in
            state.setActive(expanded)
        }
        .onDisappear {
            state.setActive(false)
        }
    }
}

/// Decision 1662: mounted only while the 3D corner minimap is expanded, keeping
/// observation of ``Map3DMiniMapState/pose`` strictly out of collapsed rendering.
private struct Map3DExpandedMiniMap: View {
    let map: MiniMap
    let state: Map3DMiniMapState
    let language: DisplayLanguage
    let longestSide: Double
    let onFold: () -> Void
    let onTap: (MiniMap.WorldPoint) -> Void
    let onDrag: (MiniMap.WorldPoint) -> Void

    var body: some View {
        MiniMapView(
            map: map,
            cameraPose: state.pose,
            language: language,
            longestSide: longestSide,
            showsCollapsedButton: false,
            foldAccessibilityID: "map3D.minimap.fold",
            openAccessibilityID: "map3D.minimap.open",
            onFold: onFold,
            onTap: onTap,
            onDrag: onDrag
        )
    }
}

/// Decision 1077 (SMALLSF-COMPASS-EDGE-LABELS): subtle directional destination
/// pills along the top, left and right edges of the 3D map, clear of toolbars,
/// the clock and ``Map3DCurrentPlaceBadge``, and non-interactive.
struct Map3DCompassEdgeLabelsOverlay: View {
    let state: Map3DCompassEdgeLabelsState
    let language: DisplayLanguage
    /// Decision 2558: not where the company bar stands
    /// (``MapStageHUD/aheadLabelPlace(hasCompanyBar:middleIsTaken:showsMessage:)``).
    let showsAhead: Bool

    var body: some View {
        let labels = state.labels
        if !labels.isEmpty {
            VStack(spacing: 0) {
                if showsAhead, let ahead = labels.ahead {
                    Map3DEdgePill(label: ahead, language: language, accessibilityID: "map3D.edgeLabel.ahead")
                        .padding(.top, CGFloat(HUDMargins.edge) + 2)
                }
                Spacer(minLength: 0)
                HStack(alignment: .center, spacing: 8) {
                    if let left = labels.left {
                        Map3DEdgePill(label: left, language: language, accessibilityID: "map3D.edgeLabel.left")
                    }
                    Spacer(minLength: 0)
                    if let right = labels.right {
                        Map3DEdgePill(label: right, language: language, accessibilityID: "map3D.edgeLabel.right")
                    }
                }
                .padding(.horizontal, CGFloat(HUDMargins.edge))
                .padding(.top, state.isUnderBarRow ? 96 : 0)
                Spacer(minLength: 0)
            }
            .allowsHitTesting(false)
        }
    }
}

/// One of ``Map3DCompassEdgeLabelsOverlay``'s pills; the one ahead hangs under
/// the company bar where there is one.
struct Map3DEdgePill: View {
    let label: Map3DCompassEdgeLabels.Label
    let language: DisplayLanguage
    let accessibilityID: String
    @Environment(\.alongTheme) private var theme

    var body: some View {
        HStack(spacing: 4) {
            if label.edge != .right {
                Image(systemName: label.edge.symbolName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.colors.textSecondary)
            }
            Text(verbatim: label.text)
                .font(.caption2.weight(.medium))
                .foregroundStyle(theme.colors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if label.edge == .right {
                Image(systemName: label.edge.symbolName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.colors.textSecondary)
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
                    .foregroundStyle(accentInk)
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
                            .foregroundStyle(accentInk)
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
                            .foregroundStyle(Theme.errorOnTint)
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
                                    .foregroundStyle(accentInk)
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
                                    .foregroundStyle(Theme.primaryOnTint)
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

    /// The card's colour, of its edge and its tints; words and signs take
    /// ``accentInk`` (decision 2572: the blue was 2.2:1 on its own tint).
    private var accentColor: Color {
        card.isDemolitionPreview ? Theme.error : Palette.rgb(Int(Self.blue))
    }

    private var accentInk: Color {
        card.isDemolitionPreview ? Theme.errorOnTint : Theme.onTint(of: Self.blue)
    }

    private static let blue: UInt32 = 0x33ADEB
}

/// Decision 1615: the card of a spot tapped inside an open cutaway
/// building in the photo mode, at the top of the 3D map: the building, how
/// the network runs (its lamp), the spot and its live numbers.
struct Map3DCutawayCardOverlay: View {
    let card: Map3DPhotoModeState.CutawayCard
    let language: DisplayLanguage
    let close: () -> Void

    var body: some View {
        VStack {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "cube.transparent")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primaryOnTint)
                    .frame(width: 28, height: 28)
                    .background(Theme.primary.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: card.hotspot.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    HStack(spacing: 6) {
                        Text(verbatim: card.facilityTitle)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.textSecondary)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)
                            Text(verbatim: card.statusTitle)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(statusInk)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(statusColor.opacity(0.14), in: Capsule())
                    }
                    Text(verbatim: card.hotspot.summary)
                        .font(.caption)
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, -8)
                .padding(.trailing, -8)
                .accessibilityLabel(Text(verbatim: language.text("Close", "關閉")))
                .accessibilityIdentifier("map3D.cutaway.close")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .glassBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(statusColor.opacity(0.35), lineWidth: 1)
            )
            .frame(maxWidth: 360)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("map3D.cutaway.card")
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private var statusInk: Color {
        switch card.status {
        case .nominal: Theme.successOnTint
        case .watch: Theme.warningOnTint
        case .congested: Theme.errorOnTint
        }
    }

    private var statusColor: Color {
        switch card.status {
        case .nominal: Theme.success
        case .watch: Theme.warning
        case .congested: Theme.error
        }
    }
}

/// Decision 269, later & Decision 1077: the 3D map's compass, only while the
/// map does not face north, as in Apple Maps (``MapStageHUD/CompassPlace``).
/// A round button the size of those it stands with; the needle, red to the
/// north and white to the south (MapLibre's compass, the reference's map),
/// points where north is on the screen. A tap resets the camera back to
/// north.
struct Map3DCompassButton: View {
    let state: Map3DCompassState
    let language: DisplayLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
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
/// is provided, tapping a tag follows that train directly in 3D; decision
/// 1890: and the tag's Cab end (`onTapCab`) follows it from the driver's cab.
struct Map3DTrainLabelsView: View {
    let state: Map3DTrainLabelState
    let session: GameSession
    var onTap: ((TrainID) -> Void)? = nil
    var onTapCab: ((TrainID) -> Void)? = nil

    var body: some View {
        let lines = serviceLines()
        // CRASHSWEEP-3: each tag's foot placed by a Layout of the app's own,
        // which SwiftUI calls as plain (not main-actor) code, rather than
        // by alignment guides, whose closures are main-actor code that its
        // asynchronous renderer may call off the main thread (CRASH101).
        Map3DTrainLabelsLayout {
            ForEach(state.labels, id: \.train) { label in
                if let onTap {
                    HStack(spacing: 2) {
                        Button {
                            onTap(label.train)
                        } label: {
                            tag(label.info, lines: lines)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text(verbatim: DisplayLanguage.app.text("Follows this train in 3D.", "在 3D 中跟隨這班列車。")))
                        .accessibilityIdentifier("map3D.trainLabel.\(label.train.rawValue)")
                        if let onTapCab {
                            Button {
                                onTapCab(label.train)
                            } label: {
                                cabTag
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: "\(label.info.code) \(Map3DFollow.View.cab.text(in: DisplayLanguage.app))"))
                            .accessibilityHint(Text(verbatim: Map3DFollow.View.cab.hint(in: DisplayLanguage.app)))
                            .accessibilityIdentifier("map3D.trainLabel.\(label.train.rawValue).cab")
                        }
                    }
                    .layoutValue(key: Map3DTrainLabelFoot.self, value: CGPoint(x: CGFloat(label.x), y: CGFloat(label.y)))
                } else {
                    tag(label.info, lines: lines)
                        .layoutValue(key: Map3DTrainLabelFoot.self, value: CGPoint(x: CGFloat(label.x), y: CGFloat(label.y)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(onTap != nil)
    }

    /// Decision 2466: read only the service lines so `GameWorld` stays off
    /// the overlay stack's and view body's stack frames.
    @inline(never) private func serviceLines() -> [ServiceLine] {
        session.map3DWorld.lines
    }

    /// Decision 1890: the Cab end of a tag, as small as the tag; the finger
    /// has more room round it than it shows, away from the tag's own.
    private var cabTag: some View {
        Text(verbatim: Map3DFollow.View.cab.text(in: DisplayLanguage.app))
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(Palette.markerFill)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(Palette.ink, in: Capsule())
            .padding(.trailing, 10)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
            .padding(.trailing, -10)
            .padding(.vertical, -11)
    }

    private func tag(_ info: Map3DTrainLabels.Info, lines: [ServiceLine]) -> some View {
        HStack(spacing: 4) {
            LineCodeBadge(code: info.code, color: Palette.lineColor(info.line, custom: lines.first { $0.id == info.line }?.color, among: lines), size: .small)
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
    /// Decision 1840: extra room past a bottom-leading small map (on a phone
    /// on its side) or above the bottom dock (on an upright phone), so the
    /// overflow pill never collides with either.
    var foldedLeadingClearance: CGFloat = 0
    var foldedBottomClearance: CGFloat = 0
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
                    .padding(.leading, CGFloat(HUDMargins.edge) + foldedLeadingClearance)
                    .padding(.bottom, CGFloat(HUDMargins.edge) + foldedBottomClearance)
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
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: foldedLeadingClearance)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: foldedBottomClearance)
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

/// The 3D map's tools and what the open one unfolds (decision 1840): lines,
/// stations, build, trains and camera, in a row at the bottom or, on a phone
/// on its side, in a column down the trailing edge (``MapStageHUD``). Build
/// unfolds laying track, placing a station and the city; camera unfolds the
/// camera's own controls (`cameraControls`).
struct Map3DDock<CameraControls: View>: View {
    let language: DisplayLanguage
    let hud: MapStageHUD
    /// The tool whose panel is open.
    let openTool: MapStageHUD.Tool?
    /// The tool whose row is unfolded.
    let unfolded: MapStageHUD.Tool?
    let select: (MapStageHUD.Tool) -> Void
    let startBuild: (Map3DQuickBuildTool) -> Void
    @ViewBuilder let cameraControls: () -> CameraControls
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How much larger than usual the player's text is, in hundredths.
    @ScaledMetric(relativeTo: .caption2) private var textPercent = 100.0

    var body: some View {
        let iconsOnly = MapStageHUD.showsIconsOnly(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, textScale: textPercent / 100)
        let layout = hud.toolsInColumn
            ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 8))
            : AnyLayout(VStackLayout(spacing: 8))
        layout {
            unfoldedRow
            Map3DManageDock(language: language, hud: hud, lit: unfolded ?? openTool, iconsOnly: iconsOnly, select: select)
        }
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: unfolded)
    }

    @ViewBuilder private var unfoldedRow: some View {
        let edge: Edge = hud.toolsInColumn ? .trailing : .bottom
        switch unfolded {
        case .build:
            Map3DBuildChoices(language: language, inColumn: hud.toolsInColumn, start: startBuild)
                .transition(.card(from: edge, reduceMotion: reduceMotion))
        case .camera:
            let layout = hud.toolsInColumn ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
            layout { cameraControls() }
                .transition(.card(from: edge, reduceMotion: reduceMotion))
        case .lines, .stations, .trains, nil:
            EmptyView()
        }
    }
}

/// The five tools of ``Map3DDock``, in one glass bar.
/// Decision 1260: its icons in ``AlongTheme``'s `accentTeal` and its words
/// in `textPrimary`, as the status bar's buttons are; no gold, which is kept
/// for a build being confirmed.
struct Map3DManageDock: View {
    let language: DisplayLanguage
    let hud: MapStageHUD
    /// The tool that is open, or unfolded.
    let lit: MapStageHUD.Tool?
    /// At the large text sizes the icons stand alone; VoiceOver and the
    /// Large Content Viewer say their names.
    let iconsOnly: Bool
    let select: (MapStageHUD.Tool) -> Void
    @Environment(\.alongTheme) private var theme

    var body: some View {
        Group {
            if iconsOnly {
                tools(named: false)
            } else {
                // A language with longer names, or a very narrow window.
                ViewThatFits(in: hud.toolsInColumn ? .vertical : .horizontal) {
                    tools(named: true)
                    tools(named: false)
                }
            }
        }
        .padding(4)
        .background {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            Color.clear.glassBackground(in: shape)
                .overlay { HUDHairline(shape: shape) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func tools(named: Bool) -> some View {
        let layout = hud.toolsInColumn ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        // One by one: a `ForEach`'s closure in a `ViewThatFits` may be called
        // off the main thread (CRASH101).
        return layout {
            dockButton(.lines, named: named)
            dockButton(.stations, named: named)
            dockButton(.build, named: named)
            dockButton(.trains, named: named)
            dockButton(.camera, named: named)
        }
    }

    private func dockButton(_ tool: MapStageHUD.Tool, named: Bool) -> some View {
        let title = tool.title(in: language)
        // Side by side where the screen is wide, the name under the icon on
        // a phone.
        let label = hud.mode == .wide ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 2))
        return Button {
            select(tool)
        } label: {
            label {
                Image(systemName: tool.symbolName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.colors.accentTeal)
                if named {
                    Text(verbatim: title)
                        .font(hud.mode == .wide ? .footnote.weight(.semibold) : .caption2.weight(.semibold))
                        .foregroundStyle(theme.colors.textPrimary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, hud.mode == .wide ? 12 : 4)
            .frame(minWidth: named ? 52 : 44)
            .frame(minHeight: 44)
            .background {
                if lit == tool {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(theme.colors.accentTeal.opacity(0.18))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(lit == tool ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: tool.symbolName)
        }
        .accessibilityIdentifier(tool.accessibilityIdentifier)
    }
}

/// What the Build tool unfolds: laying track, placing a station, the city
/// and, since decision 2303, the buses, cable cars and ferries, each
/// straight on the 3D map.
struct Map3DBuildChoices: View {
    let language: DisplayLanguage
    let inColumn: Bool
    let start: (Map3DQuickBuildTool) -> Void
    @Environment(\.alongTheme) private var theme

    var body: some View {
        Group {
            if inColumn {
                VStack(alignment: .trailing, spacing: 6) {
                    railway
                    town
                }
            } else {
                // Two rows where larger text or a longer language takes one
                // past a narrow phone's edges.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        railway
                        town
                    }
                    VStack(spacing: 6) {
                        HStack(spacing: 6) { railway }
                        HStack(spacing: 6) { town }
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    @ViewBuilder private var railway: some View {
        choice(
            .track,
            title: language.text("Lay track", "鋪軌"),
            systemImage: "point.topleft.down.curvedto.point.bottomright.up",
            id: "map3D.manage.track"
        )
        choice(
            .station,
            title: language.text("Station", "設站"),
            systemImage: "tram.fill",
            id: "map3D.manage.station"
        )
    }

    @ViewBuilder private var town: some View {
        choice(
            .city,
            title: language.text("City", "造鎮"),
            systemImage: "building.2.fill",
            id: "map3D.manage.city"
        )
        choice(
            .bus,
            title: Map3DQuickBuildTool.bus.title(in: language),
            systemImage: "bus.fill",
            id: "map3D.manage.transit"
        )
    }

    private func choice(_ tool: Map3DQuickBuildTool, title: String, systemImage: String, id: String) -> some View {
        Button {
            start(tool)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.colors.accentTeal)
                Text(verbatim: title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.colors.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .glassBackground(in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityIdentifier(id)
    }
}

/// Playable 3D (Steps 2 & 3): single-row Liquid Glass construction bar and
/// confirm pill for laying track (with system, gauge, structure & height),
/// placing stations (with platform layout & length), and developing city
/// buildings directly in 3D with live ghost previews. Decision 1848: also
/// taking down track and buildings, and buying, placing and sending trains.
/// Decision 1859: and the tools of its More menu, with one banner and the
/// 2D map's own options (``ToolOptions``).
struct Map3DBuildBar: View {
    let session: GameSession
    let language: DisplayLanguage
    let activeTool: Map3DQuickBuildTool
    /// Whether the map is too narrow for one row (a phone held upright).
    let isNarrow: Bool
    /// How wide the map is, for whether the tool chosen is named beside its
    /// icon (``Map3DBuildBarFit``).
    let width: CGFloat
    let switchTool: (Map3DQuickBuildTool) -> Void
    /// Opens the network overview, where land is bought.
    let openOverview: () -> Void
    /// Makes the line offered between the stations just built.
    let makeBuiltLine: () -> Void
    let close: () -> Void
    /// Decision 1706: at the accessibility text sizes the bar takes two
    /// rows, the tools over their controls, so it stays on a 390 pt iPhone.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Decision 1859: whether the tool's options are unfolded over the bar.
    @State private var showsOptions = false
    /// How tall those options are, whole.
    @State private var optionsHeight: CGFloat = 0
    /// How high the bar's words are at the player's text size.
    @ScaledMetric(relativeTo: .caption) private var captionHeight = Map3DBuildBarFit.captionHeight
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            BuiltLineOffer(host: self)
            if showsOptions || needsOptions, hasOptions { OptionsCard(host: self) }
            ConfirmBanner(host: self)

            // Decision 1848: with five tools, two rows on a narrow map too.
            if dynamicTypeSize.isAccessibilitySize {
                TwoRows(host: self)
            } else if isNarrow {
                TwoRows(host: self)
            } else {
                HStack(spacing: 5) {
                    ModeSwitcher(host: self)
                    ToolControls(host: self)
                    UndoAndRedo(host: self)
                    MoreMenu(host: self)
                    DoneButton(host: self)
                }
            }
        }
        .onChange(of: activeTool) { _, _ in showsOptions = false }
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: showsOptions)
    }

    @ViewBuilder
    private var twoRows: some View {
        // Decision 2303: six tools here; the round buttons' touch areas
        // stand off their glass, so nothing looks to touch.
        HStack(spacing: 0) {
            ModeSwitcher(host: self)
            MoreMenu(host: self)
            DoneButton(host: self)
        }
        HStack(spacing: 5) {
            ToolControls(host: self)
            UndoAndRedo(host: self)
        }
    }

    // Decision 2271: a section or a group of modifiers is a type of its own,
    // so this view's type stays shallow: the runtime works a type out by
    // recursion on the main thread's 1 MB of stack.

    private struct ModeSwitcher: View {
        let host: Map3DBuildBar
        var body: some View { host.modeSwitcher }
    }

    private struct ToolControls: View {
        let host: Map3DBuildBar
        var body: some View { host.toolControls }
    }

    private struct UndoAndRedo: View {
        let host: Map3DBuildBar
        var body: some View { host.undoAndRedo }
    }

    private struct MoreMenu: View {
        let host: Map3DBuildBar
        var body: some View { host.moreMenu }
    }

    private struct DoneButton: View {
        let host: Map3DBuildBar
        var body: some View { host.doneButton }
    }

    private struct TwoRows: View {
        let host: Map3DBuildBar
        var body: some View { host.twoRows }
    }

    private struct BuiltLineOffer: View {
        let host: Map3DBuildBar
        var body: some View { host.builtLineOffer }
    }

    private struct ConfirmBanner: View {
        let host: Map3DBuildBar
        var body: some View { host.confirmBanner }
    }

    private struct FeederModes: View {
        let host: Map3DBuildBar
        var body: some View { host.feederModePicker }
    }

    private struct OptionsCard: View {
        let host: Map3DBuildBar
        var body: some View { host.optionsCard }
    }

    @ViewBuilder
    private var toolControls: some View {
        switch activeTool {
        case .track:
            trackSpecMenu
            heightControl
        case .station:
            stationLayoutMenu
        case .city:
            cityBuildingMenu
        case .remove:
            EmptyView()
        case .train:
            trainPicker
            buyTrainButton
        case .bus:
            if session.map3DOffersDrawing { drawSwitch }
            if hasOptions { optionsButton }
        case .zoning:
            zoneMenu
            drawSwitch
        case .passingLoop:
            loopSideMenu
        case .depot:
            depotSidings
        case .cableway:
            optionsButton
        case .sell:
            EmptyView()
        case .expandMap:
            Button(action: openOverview) {
                Label(language.text("Network overview", "路網全覽"), systemImage: "map.fill")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 34)
                    .glassBackground(in: Capsule(), interactive: true)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("map3D.buildBar.overview")
        }
    }

    /// Decision 1706: each round button as it looks, a finger's 44 × 44 pt
    /// round it.
    @ViewBuilder
    private var undoAndRedo: some View {
        if session.canUndo {
            Button {
                session.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 34, height: 34)
                    .glassBackground(in: Circle(), interactive: true)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Undo", "復原")))
            .accessibilityIdentifier("map3D.buildBar.undo")
        }
        // Decision 1848: what Undo took back, put back.
        if session.canRedo {
            Button {
                session.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 34, height: 34)
                    .glassBackground(in: Circle(), interactive: true)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Redo", "重做")))
            .accessibilityIdentifier("map3D.buildBar.redo")
        }
    }

    private var doneButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.subheadline.weight(.bold))
                .frame(width: 34, height: 34)
                .glassBackground(in: Circle(), interactive: true)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: language.text("Done building", "完成建設")))
        .accessibilityIdentifier("map3D.buildBar.done")
    }

    /// The tools beyond the six in the bar. Decision 1859: those built
    /// here; the one chosen shows on the button itself.
    @ViewBuilder
    private var moreMenu: some View {
        let tools = session.map3DMoreTools
        if !tools.isEmpty {
            let chosen = activeTool.isInMoreMenu ? activeTool : nil
            TickStable(StableKey(tools, chosen, language)) {
                Menu {
                    ForEach(tools, id: \.self) { tool in
                        Button {
                            switchTool(tool)
                        } label: {
                            Label(tool.title(in: language), systemImage: Self.symbol(of: tool))
                        }
                        .accessibilityIdentifier("map3D.buildBar.\(tool.identifier)")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: chosen.map(Self.symbol(of:)) ?? "ellipsis")
                            .font(.subheadline.weight(.bold))
                        if let chosen {
                            Text(verbatim: chosen.title(in: language))
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .foregroundStyle(chosen == nil ? Theme.textPrimary : Theme.panel)
                    .padding(.horizontal, chosen == nil ? 0 : 10)
                    .frame(minWidth: 34)
                    .background(chosen == nil ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Theme.primary), in: Capsule().inset(by: 2))
                    .frame(minHeight: 34)
                    .glassBackground(in: Capsule(), interactive: true)
                    .frame(minWidth: 44)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(Text(verbatim: language.text("More", "更多")))
                .accessibilityValue(Text(verbatim: chosen?.title(in: language) ?? ""))
                .accessibilityIdentifier("map3D.buildBar.more")
            }
        }
    }

    private static func symbol(of tool: Map3DQuickBuildTool) -> String {
        switch tool {
        case .track: "point.topleft.down.curvedto.point.bottomright.up"
        case .station: "tram.fill"
        case .city: "building.2.fill"
        case .remove: "trash.fill"
        case .train: "train.side.front.car"
        case .bus: "bus.fill"
        case .zoning: "square.grid.3x3.fill"
        case .passingLoop: "arrow.triangle.branch"
        case .depot: "house.lodge.fill"
        case .cableway: "cablecar.fill"
        case .sell: "dollarsign.circle.fill"
        case .expandMap: "map"
        }
    }

    /// Compact grouped mode capsule (Track · Station · City · Transit ·
    /// Remove · Train): the active tool shows icon + label while inactive
    /// tools compress to clean icons.
    private var modeSwitcher: some View {
        let offered = session.map3DQuickBuildTools
        return HStack(spacing: 2) {
            modeSegment(
                tool: .track,
                title: language.text("Lay track", "鋪軌"),
                systemImage: "point.topleft.down.curvedto.point.bottomright.up",
                id: "map3D.buildBar.track"
            )
            modeSegment(
                tool: .station,
                title: language.text("Station", "設站"),
                systemImage: "tram.fill",
                id: "map3D.buildBar.station"
            )
            if offered.contains(.city) {
                modeSegment(
                    tool: .city,
                    title: language.text("City", "造鎮"),
                    systemImage: "building.2.fill",
                    id: "map3D.buildBar.city"
                )
            }
            // Decision 2303: buses, cable cars and ferries, not under More.
            if offered.contains(.bus) {
                modeSegment(
                    tool: .bus,
                    title: Map3DQuickBuildTool.bus.title(in: language),
                    systemImage: "bus.fill",
                    id: "map3D.buildBar.bus"
                )
            }
            modeSegment(
                tool: .remove,
                title: language.text("Remove", "拆除"),
                systemImage: "trash.fill",
                id: "map3D.buildBar.remove"
            )
            if offered.contains(.train) {
                modeSegment(
                    tool: .train,
                    title: language.text("Train", "列車"),
                    systemImage: "train.side.front.car",
                    id: "map3D.buildBar.train"
                )
            }
        }
        // Six tools and the two buttons beside them on a 375 pt iPhone.
        .dynamicTypeSize(...(isNarrow ? DynamicTypeSize.xxxLarge : .accessibility1))
        .padding(.horizontal, 3)
        // The glass stays 36 pt high round the 44 pt hit areas.
        .background {
            Color.clear
                .glassBackground(in: Capsule(), interactive: true)
                .padding(.vertical, 4)
        }
    }

    /// Decision 1760: each segment's pill stays 30 pt high, its hit area
    /// 44 pt.
    private func modeSegment(tool: Map3DQuickBuildTool, title: String, systemImage: String, id: String) -> some View {
        let selected = activeTool == tool || (tool == .bus && activeTool.isFeeder)
        let isNamed = selected && Map3DBuildBarFit.names(title, width: width, isNarrow: isNarrow, textHeight: captionHeight)
        return Button {
            // Pressed again, the cable car stays, not the buses in its place.
            if !(selected && activeTool == .cableway) { switchTool(tool) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.bold))
                if isNamed {
                    Text(verbatim: title)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .foregroundStyle(selected ? Theme.panel : Theme.textPrimary)
            .padding(.horizontal, selected ? 9 : 7)
            .frame(minHeight: 30)
            .background(selected ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Color.clear), in: Capsule())
            .frame(minWidth: 36)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    // MARK: - Trains (decision 1848)

    /// The train the tool places, sends or gives a line.
    @ViewBuilder
    private var trainPicker: some View {
        let choices = session.trainMenuChoices
        if let train = session.selectedTrain, !choices.isEmpty {
            TickStable(StableKey(choices, train.id, train.name, language)) {
                Menu {
                    ForEach(choices) { choice in
                        Button {
                            session.selectTrain(choice.id)
                        } label: {
                            menuCheckLabel(choice.title, selected: choice.id == train.id)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: train.name)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 34)
                    .glassBackground(in: Capsule(), interactive: true)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(Text(verbatim: language.text("Train: \(train.name)", "列車：\(train.name)")))
                .accessibilityIdentifier("map3D.buildBar.trainPicker")
            }
        }
    }

    private var buyTrainButton: some View {
        let price = session.map3DWorld.chargedCosts.train.moneyText
        return Button {
            session.purchaseTrain()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                Text(verbatim: price)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(Theme.primary)
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .glassBackground(in: Capsule(), interactive: true)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: language.text("Buy a train for \(price)", "花 \(price) 購買列車")))
        .accessibilityIdentifier("map3D.buildBar.buyTrain")
    }

    /// The train chosen, what it needs next, and the one button that does
    /// it: put on the track at the station tapped, sent there, or given a
    /// line; the 2D map's own rules (``GameSession/applyTool()``).
    @ViewBuilder
    private var trainBanner: some View {
        if let train = session.selectedTrain {
            let ready = session.trainActionIsReady
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: train.name)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                if let next = session.map3DWorld.trainNextStepText(of: train.id, in: language)
                    ?? session.map3DWorld.trainWhereText(of: train.id, in: language) {
                    Text(verbatim: next)
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if ready {
                    TrainPlacementChoices(session: session)
                }
                HStack(spacing: 8) {
                    if session.offersLineMenu(for: train.id) {
                        assignMenu(train.id)
                    }
                    Spacer(minLength: 0)
                    if let title = session.trainActionTitle {
                        Button {
                            session.applyTool()
                        } label: {
                            Text(verbatim: title)
                                .font(.caption.weight(.bold))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .foregroundStyle(ready ? Theme.panel : Theme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                                .frame(minHeight: 30)
                                .background(ready ? Theme.primary : Theme.textSecondary.opacity(0.2), in: Capsule())
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!ready)
                        .accessibilityIdentifier("map3D.buildBar.confirm")
                    }
                }
            }
            .frame(maxWidth: 340, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassBackground(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            Text(verbatim: language.text("No train yet", "還沒有列車"))
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassBackground(in: Capsule())
        }
    }

    private func assignMenu(_ train: TrainID) -> some View {
        let lines = session.lineMenuChoices
        return TickStable(StableKey(lines, train, language)) {
            Menu {
                ForEach(lines) { line in
                    Button(line.title) {
                        session.assignTrain(train, toLine: line.id)
                    }
                }
            } label: {
                Text(verbatim: language.text("Assign to a Line", "配屬路線"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.primaryOnTint)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .background(Theme.primary.opacity(0.14), in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("map3D.buildBar.assignLine")
        }
    }

    // MARK: - Taking down (decision 1848)

    /// What is under the finger, taken down by the red button; a platform
    /// on the track first, one button each, as the 2D map's Remove.
    @ViewBuilder
    private var removeBanner: some View {
        if let removal = session.map3DRemoval {
            VStack(alignment: .trailing, spacing: 0) {
                HStack(spacing: 8) {
                    Text(verbatim: session.map3DRemovalText ?? "")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(3)
                        .frame(maxWidth: 230, alignment: .leading)
                    Button {
                        session.cancelMap3DRemoval()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .frame(width: 30, height: 30)
                            .background(Theme.textSecondary.opacity(0.16), in: Circle())
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: language.text("Cancel", "取消")))
                    .accessibilityIdentifier("map3D.buildBar.cancel")
                    removalButton(removal.isBuilding ? language.text("Demolish", "拆除") : language.text("Remove", "拆除")) {
                        session.confirmMap3DRemoval()
                    }
                    .accessibilityIdentifier("map3D.buildBar.confirm")
                }
                if !removal.isBuilding {
                    ForEach(session.platformsOnPickedEdge, id: \.self) { platform in
                        removalButton(session.removePlatformTitle(platform)) {
                            session.removeNetworkPlatform(platform)
                        }
                        .accessibilityIdentifier("map3D.buildBar.removePlatform")
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassBackground(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            VStack(spacing: 1) {
                Text(verbatim: language.text("Tap the track to remove.", "請點選要拆除的軌道。"))
                if !session.map3DWorld.placedBuildings.isEmpty {
                    Text(verbatim: language.text("Tap one of your buildings to demolish it.", "請點選要拆除的建物。"))
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.textPrimary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassBackground(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func removalButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            Label(title, systemImage: "trash")
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(Theme.panel)
                .padding(.horizontal, 10)
                .frame(minHeight: 30)
                .background(Theme.error, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - The line between the stations just built (decision 1848)

    /// The 2D build card's offer (decision 1024): the two stations built
    /// last, joined by track, made a line.
    @ViewBuilder
    private var builtLineOffer: some View {
        if activeTool == .track || activeTool == .station,
           session.networkStart == nil, session.networkEdgePoint == nil,
           let offer = session.lineFromBuiltTrack {
            let world = session.map3DWorld
            Button(action: makeBuiltLine) {
                Label(
                    offer.title(from: world.station(id: offer.from)?.name ?? "", to: world.station(id: offer.to)?.name ?? "", in: language),
                    systemImage: "point.3.connected.trianglepath.dotted"
                )
                .font(.caption.weight(.bold))
                .lineLimit(2)
                .foregroundStyle(Theme.panel)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .frame(minHeight: 34)
                .background(Theme.primary, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("map3D.buildBar.lineFromTrack")
        }
    }

    // MARK: - Track Spec Menu (Single/Double · System · Gauge · Structure)

    private var trackSpecMenu: some View {
        let isDouble = session.networkBuildsDouble
        let system = session.networkSystem
        let gauge = session.networkGauge
        let structure = session.networkStructure
        let badge = trackSpecBadgeText(isDouble: isDouble, system: system, gauge: gauge, structure: structure)
        let isCustom = isDouble || system != .conventional || gauge != nil || structure != .automatic

        return TickStable(StableKey(isDouble, system, gauge, structure, language)) {
            Menu {
                Section(language.text("Tracks", "線數")) {
                    Button {
                        session.networkBuildsDouble = false
                    } label: {
                        menuCheckLabel(language.text("Single track", "單線"), selected: !isDouble)
                    }
                    Button {
                        session.networkBuildsDouble = true
                    } label: {
                        menuCheckLabel(language.text("Double track", "雙線"), selected: isDouble)
                    }
                }

                Section(language.text("Track system", "軌道種類")) {
                    ForEach(TrackSystem.offered, id: \.self) { candidate in
                        Button {
                            session.chooseNetworkSystem(candidate)
                        } label: {
                            menuCheckLabel(candidate.name(in: language), selected: system == candidate)
                        }
                    }
                }

                if system == .conventional {
                    Section(language.text("Gauge", "軌距")) {
                        Button {
                            session.chooseNetworkGauge(nil)
                        } label: {
                            menuCheckLabel(TrackGauge.automaticName(in: language), selected: gauge == nil)
                        }
                        ForEach(TrackGauge.offered, id: \.self) { candidate in
                            Button {
                                session.chooseNetworkGauge(candidate)
                            } label: {
                                menuCheckLabel(candidate.name(in: language), selected: gauge == candidate)
                            }
                        }
                    }
                }

                Section(language.text("Structure", "結構")) {
                    ForEach(TrackStructure.offered, id: \.self) { candidate in
                        Button {
                            session.networkStructure = candidate
                        } label: {
                            menuCheckLabel(candidate.name(in: language), selected: structure == candidate)
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(verbatim: badge)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .foregroundStyle(isCustom ? Theme.primary : Theme.textPrimary)
                .padding(.horizontal, 9)
                .frame(minHeight: 34)
                .glassBackground(in: Capsule(), interactive: true)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("map3D.buildBar.trackSpec")
        }
    }

    private func trackSpecBadgeText(
        isDouble: Bool,
        system: TrackSystem,
        gauge: TrackGauge?,
        structure: TrackStructure
    ) -> String {
        let countTag = isDouble ? language.text("2×", "雙") : language.text("1×", "單")
        let kindTag: String
        switch system {
        case .conventional:
            if let gauge {
                switch gauge {
                case .cape: kindTag = "1067"
                case .standard: kindTag = "1435"
                case .shinkansen: kindTag = language.text("HSR", "高鐵")
                case .forest: kindTag = "762"
                case .broad: kindTag = "1524"
                default: kindTag = gauge.shortName(in: language)
                }
            } else {
                kindTag = language.text("Auto", "自動")
            }
        case .straddle:
            kindTag = language.text("Mono", "單軌")
        case .maglev:
            kindTag = language.text("Maglev", "磁浮")
        case .suspended:
            kindTag = language.text("Susp.", "懸吊")
        }
        if structure != .automatic {
            return "\(countTag)·\(kindTag)·\(structure.name(in: language))"
        }
        return "\(countTag)·\(kindTag)"
    }

    // MARK: - Station Layout & Platform Length Menu

    private static let platformCarPresets: [Int] = [2, 4, 6, 8, 10, 12, 16]

    private var stationLayoutMenu: some View {
        let layouts = session.stationLayoutChoices
        let currentLayout = session.networkStationLayout
        let currentCars = session.platformCars
        let badge = "\(currentLayout.title(in: language)) · \(currentCars)\(language.text("c", "節"))"

        return TickStable(StableKey(layouts, currentLayout, currentCars, language)) {
            Menu {
                Section(language.text("Platform layout", "月台排法")) {
                    ForEach(layouts) { choice in
                        Button {
                            session.stationLayout = choice.layout
                        } label: {
                            menuCheckLabel(choice.title, selected: choice.layout == currentLayout)
                        }
                        .disabled(!choice.fits)
                    }
                }

                Section(language.text("Platform length", "月台長度")) {
                    ForEach(Self.platformCarPresets.filter { (Train.minimumCars...Train.maximumCars).contains($0) }, id: \.self) { cars in
                        let metres = Int((Int64(cars) * Train.carLength) / WorldCoordinate.unitsPerMetre)
                        let label = language.text("\(cars) cars (\(metres) m)", "\(cars) 節（\(metres) 公尺）")
                        Button {
                            session.platformCars = cars
                        } label: {
                            menuCheckLabel(label, selected: currentCars == cars)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(verbatim: badge)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .glassBackground(in: Capsule(), interactive: true)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("map3D.buildBar.stationLayout")
        }
    }

    // MARK: - City Development ("造鎮") Building Picker Menu

    private static let residentialCommercialKinds: [PlacedBuildingKind] = [
        .house, .shop, .office, .officeTower, .departmentStore, .hotel,
    ]
    private static let civicParkKinds: [PlacedBuildingKind] = [
        .park, .school, .hospital, .morningMarket, .nightMarket,
    ]
    private static let tourismVenueKinds: [PlacedBuildingKind] = [
        .wharf, .marina, .temple, .theatre, .sportsArena, .leisureFarm, .amusementPark, .railwayMuseum,
    ]

    private var cityBuildingMenu: some View {
        let offered = session.buildingKindsOffered
        let offeredSet = Set(offered)
        let currentKind = session.buildingKind
        let currentLook = session.buildingLook
        let isManagement = session.world.accounts.mode == .management
        let lookSuffix = currentKind.looks > 1 ? currentKind.lookTitle(currentLook, in: language) : nil
        let badge = lookSuffix.map { "\(currentKind.title(in: language))·\($0)" } ?? currentKind.title(in: language)

        let resCom = Self.residentialCommercialKinds.filter { offeredSet.contains($0) }
        let civic = Self.civicParkKinds.filter { offeredSet.contains($0) }
        let tourism = Self.tourismVenueKinds.filter { offeredSet.contains($0) }
        let listed = Set(resCom + civic + tourism)
        let others = offered.filter { !listed.contains($0) }

        return TickStable(StableKey(offered, currentKind, currentLook, isManagement, language)) {
            Menu {
                if currentKind.looks > 1 {
                    Section(language.text("Style — \(currentKind.title(in: language))", "外觀：\(currentKind.title(in: language))")) {
                        ForEach(0..<currentKind.looks, id: \.self) { look in
                            let title = currentKind.lookTitle(look, in: language) ?? "\(look + 1)"
                            Button {
                                session.buildingLook = look
                            } label: {
                                menuCheckLabel(title, selected: currentLook == look)
                            }
                        }
                    }
                }

                if !resCom.isEmpty {
                    Section(language.text("Homes & Commerce", "住宅與商業")) {
                        ForEach(resCom, id: \.self) { kind in
                            cityKindButton(kind, selected: currentKind == kind, isManagement: isManagement)
                        }
                    }
                }

                if !civic.isEmpty {
                    Section(language.text("Parks & Civic", "公園與生活公設")) {
                        ForEach(civic, id: \.self) { kind in
                            cityKindButton(kind, selected: currentKind == kind, isManagement: isManagement)
                        }
                    }
                }

                if !tourism.isEmpty {
                    Section(language.text("Tourism & Venues", "觀光與大型場館")) {
                        ForEach(tourism, id: \.self) { kind in
                            cityKindButton(kind, selected: currentKind == kind, isManagement: isManagement)
                        }
                    }
                }

                if !others.isEmpty {
                    Section(language.text("More", "其他")) {
                        ForEach(others, id: \.self) { kind in
                            cityKindButton(kind, selected: currentKind == kind, isManagement: isManagement)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(verbatim: badge)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .glassBackground(in: Capsule(), interactive: true)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("map3D.buildBar.buildingKind")
        }
    }

    private func cityKindButton(_ kind: PlacedBuildingKind, selected: Bool, isManagement: Bool) -> some View {
        let baseCost = isManagement ? Money(kind.floorArea * PlacedBuildingRules.floorCost.amount).moneyText : nil
        let title = baseCost.map { "\(kind.title(in: language)) · \($0)" } ?? kind.title(in: language)
        return Button {
            session.buildingKind = kind
        } label: {
            menuCheckLabel(title, selected: selected)
        }
    }

    @ViewBuilder
    private func menuCheckLabel(_ title: String, selected: Bool) -> some View {
        if selected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(verbatim: title)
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
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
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
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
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
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: language.text("Cancel track draft", "取消軌道預覽")))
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
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: language.text("Cancel track draft", "取消軌道預覽")))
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
            } else if session.map3DWorld.network.edges.isEmpty {
                // Decision 1848: a station stands on track; with none yet,
                // the way to lay it.
                HStack(spacing: 8) {
                    Text(verbatim: language.text("Tap an existing track to place a station", "點現有軌道放置車站並預覽集客圈"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                    Button {
                        switchTool(.track)
                    } label: {
                        Text(verbatim: language.text("Lay track", "鋪軌"))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.panel)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .background(Theme.primary, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map3D.buildBar.layTrackFirst")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassBackground(in: Capsule())
            } else {
                Text(verbatim: language.text("Tap an existing track to place a station", "點現有軌道放置車站並預覽集客圈"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassBackground(in: Capsule())
            }

        case .city:
            if let preview = session.buildingPreview {
                cityConfirmBanner(preview)
            } else {
                cityIdleBanner
            }

        case .remove:
            removeBanner

        case .train:
            trainBanner

        case .bus, .zoning, .passingLoop, .depot, .cableway, .sell, .expandMap:
            toolBanner
        }
    }

    // MARK: - The More menu's tools (decision 1859)

    /// What to tap or what was picked, its price or why it cannot be built,
    /// and ✕ ↶ ✓: one banner for every tool of the More menu, and for the
    /// transit tool.
    @ViewBuilder
    private var toolBanner: some View {
        if let draft = session.map3DToolDraft {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: draft.text)
                    .font(.caption.weight(draft.isBegun ? .semibold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(draft.isProblem ? Theme.error : Theme.textPrimary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 6 : 4)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("map3D.buildBar.hint")
                // Decision 2303: until something is picked, where its ✕ and
                // ✓ come.
                if !draft.isBegun, activeTool.isFeeder, !session.feederModes.isEmpty { FeederModes(host: self) }
                if draft.isBegun {
                    HStack(spacing: 4) {
                        if let price = draft.price, price > .zero {
                            Text(verbatim: price.moneyText)
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.primary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if draft.canStepBack {
                            bannerButton("arrow.uturn.backward", language.text("Take back the last one", "收回上一個"), "map3D.buildBar.stepBack") {
                                session.stepBackMap3DTool()
                            }
                        }
                        bannerButton("xmark", language.text("Cancel", "取消"), "map3D.buildBar.cancel") {
                            session.cancelMap3DTool()
                        }
                        if let title = draft.confirmTitle {
                            if draft.isRemoval, draft.canConfirm {
                                removalButton(title) { session.confirmMap3DTool() }
                                    .accessibilityIdentifier("map3D.buildBar.confirm")
                            } else {
                                toolConfirmButton(title, isOn: draft.canConfirm)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 340, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassBackground(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func bannerButton(_ symbol: String, _ label: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .frame(width: 30, height: 30)
                .background(Theme.textSecondary.opacity(0.16), in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityIdentifier(id)
    }

    private func toolConfirmButton(_ title: String, isOn: Bool) -> some View {
        // Land is bought in words, so it is not taken for a build's ✓.
        let buysLand = activeTool == .expandMap
        let text = buysLand ? Theme.onAccent : Theme.panel
        let fill = buysLand ? Theme.accent : Theme.primary
        return Button {
            session.confirmMap3DTool()
        } label: {
            HStack(spacing: 4) {
                if !buysLand { Image(systemName: "checkmark") }
                Text(verbatim: title)
            }
            .font(.caption.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(isOn ? text : Theme.textSecondary)
            .padding(.horizontal, 10)
            .frame(minHeight: 30)
            .background(isOn ? fill : Theme.textSecondary.opacity(0.2), in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .accessibilityIdentifier("map3D.buildBar.confirm")
    }

    /// Whether the tool has more to choose than the bar holds.
    private var hasOptions: Bool {
        activeTool == .cableway || needsOptions || (activeTool == .bus && session.busMode != .roads)
    }

    /// Whether nothing can be done before something in the options is: a
    /// game without roads turns them on there (decision 428).
    private var needsOptions: Bool {
        activeTool == .bus && session.busMode != .ferries && session.roadsOffer != nil
    }

    /// What one finger does on the map: moves it, or draws.
    private var drawSwitch: some View {
        HStack(spacing: 2) {
            drawSegment(draws: false, title: language.text("Move", "移動"), systemImage: "hand.raised.fill", id: "map3D.buildBar.move")
            drawSegment(draws: true, title: language.text("Draw", "畫"), systemImage: "hand.draw.fill", id: "map3D.buildBar.draw")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 3)
        .background {
            Color.clear
                .glassBackground(in: Capsule(), interactive: true)
                .padding(.vertical, 4)
        }
    }

    private func drawSegment(draws: Bool, title: String, systemImage: String, id: String) -> some View {
        let selected = session.map3DDraws == draws
        return Button {
            session.map3DDraws = draws
        } label: {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.bold))
                Text(verbatim: title)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? Theme.panel : Theme.textPrimary)
            .padding(.horizontal, 9)
            .frame(minHeight: 30)
            .background(selected ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Color.clear), in: Capsule())
            .frame(minWidth: 44)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    /// What the zoning tool makes of a cell; its colour is the one on the
    /// ground.
    private var zoneMenu: some View {
        let zone = session.zoningZone
        func name(_ zone: Zone?) -> String { zone?.title(in: language) ?? language.text("Clear", "清除") }
        return TickStable(StableKey(zone, language)) {
            Menu {
                ForEach(Zone.allCases.map { $0 } + [nil], id: \.self) { choice in
                    Button {
                        session.zoningZone = choice
                    } label: {
                        menuCheckLabel(name(choice), selected: choice == zone)
                    }
                    .accessibilityIdentifier("map3D.buildBar.zone.\(choice?.rawValue ?? "clear")")
                }
            } label: {
                menuPill(name(zone), dot: zone.map { Color(CityMap.zoneColor($0)) })
            }
            .accessibilityLabel(Text(verbatim: language.text("Zone", "分區")))
            .accessibilityValue(Text(verbatim: name(zone)))
            .accessibilityIdentifier("map3D.buildBar.zone")
        }
    }

    /// Decision 2303: what the transit tool puts down: buses, cable cars,
    /// ferries or roads, one tap each.
    private var feederModePicker: some View {
        HStack(spacing: 2) {
            ForEach(session.feederModes, id: \.self) { mode in
                feederSegment(mode)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map3D.buildBar.transitMode")
    }

    private func feederSegment(_ mode: FeederMode) -> some View {
        let selected = session.feederMode == mode
        let title = mode.title(in: language)
        return Button {
            let tool: Map3DQuickBuildTool = mode == .cableways ? .cableway : .bus
            if activeTool != tool { switchTool(tool) }
            session.setFeederMode(mode)
        } label: {
            Text(verbatim: title)
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? Theme.panel : Theme.textPrimary)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(selected ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.textSecondary.opacity(0.14)), in: Capsule())
                .frame(minWidth: 44)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("map3D.buildBar.transit.\(mode.rawValue)")
    }

    private var optionsButton: some View {
        Button {
            showsOptions.toggle()
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(showsOptions ? Theme.primary : Theme.textPrimary)
                .frame(width: 34, height: 34)
                .glassBackground(in: Circle(), interactive: true)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: language.text("Options", "選項")))
        .accessibilityAddTraits(showsOptions ? .isSelected : [])
        .accessibilityIdentifier("map3D.buildBar.options")
    }

    /// The 2D map's own options of the tool, over the bar.
    private var optionsCard: some View {
        ScrollView {
            ToolOptions(session: session)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { optionsHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // As tall as its options, up to where they scroll: the map stays in
        // sight over it.
        .frame(maxWidth: 420)
        .frame(height: min(optionsHeight, verticalSizeClass == .compact ? 120 : 230))
        .glassBackground(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .environment(\.onMap3D, true)
        .transition(.card(from: .bottom, reduceMotion: reduceMotion))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map3D.buildBar.optionsCard")
    }

    /// Which side of the track picked the passing loop goes.
    @ViewBuilder
    private var loopSideMenu: some View {
        if let point = session.networkEdgePoint {
            let side = session.networkLoopSide
            TickStable(StableKey(point, side, language)) {
                Menu {
                    ForEach(PlatformTrackSide.allCases, id: \.self) { choice in
                        Button {
                            session.networkLoopSide = choice
                        } label: {
                            menuCheckLabel(session.edgeSideText(choice, at: point), selected: choice == side)
                        }
                    }
                } label: {
                    menuPill(session.edgeSideText(side, at: point))
                }
                .accessibilityLabel(Text(verbatim: language.text("Side", "側")))
                .accessibilityValue(Text(verbatim: session.edgeSideText(side, at: point)))
                .accessibilityIdentifier("map3D.buildBar.loopSide")
            }
        }
    }

    private var depotSidings: some View {
        DepotSidingsChoice(session: session)
            .fixedSize()
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .frame(minHeight: 44)
            .glassBackground(in: Capsule())
    }

    private func menuPill(_ title: String, dot: Color? = nil) -> some View {
        HStack(spacing: 4) {
            if let dot {
                Circle()
                    .fill(dot)
                    .stroke(Theme.textPrimary.opacity(0.4), lineWidth: 1)
                    .frame(width: 10, height: 10)
            }
            Text(verbatim: title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
        }
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, 10)
        .frame(minHeight: 34)
        .glassBackground(in: Capsule(), interactive: true)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var cityIdleBanner: some View {
        let kind = session.buildingKind
        let title = kind.title(in: language)
        let effect = kind.effectText(in: language)
        let cap = kind.capacity
        let capacityHint: String? = (cap.residents + cap.jobs > 0)
            ? language.text("\(cap.residents) residents · \(cap.jobs) jobs", "可容納 \(cap.residents) 居民 · \(cap.jobs) 就業")
            : nil
        let sub = effect ?? capacityHint

        return VStack(spacing: 1) {
            Text(verbatim: language.text("Tap the 3D map to place \(title)", "點 3D 地圖放置「\(title)」"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            if let sub {
                Text(verbatim: sub)
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 320)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassBackground(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func cityConfirmBanner(_ preview: BuildingPreview) -> some View {
        let canBuild = preview.problem == nil
        let kind = preview.kind
        let lookTitle = kind.looks > 1 ? kind.lookTitle(session.buildingLook, in: language) : nil
        let title = lookTitle.map { "\(kind.title(in: language))·\($0)" } ?? kind.title(in: language)
        let cap = kind.capacity
        let fallbackCaption: String = {
            if let effect = kind.effectText(in: language) { return effect }
            if cap.residents + cap.jobs > 0 {
                return language.text("\(cap.residents) residents · \(cap.jobs) jobs", "容納 \(cap.residents) 居民 · \(cap.jobs) 就業")
            }
            return language.text("Tap again or confirm to build", "再點一次或按建造完成")
        }()
        let subtitle = preview.problem ?? session.buildingPreviewText ?? fallbackCaption

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if let cost = preview.cost, cost > .zero {
                        Text(verbatim: cost.moneyText)
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.primary)
                            .lineLimit(1)
                    }
                }
                Text(verbatim: subtitle)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(canBuild ? Theme.textSecondary : Theme.error)
                    .lineLimit(2)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: 230, alignment: .leading)

            Button {
                session.clearBuildingSite()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .frame(width: 30, height: 30)
                    .background(Theme.textSecondary.opacity(0.16), in: Circle())
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Cancel building site", "取消建築預覽")))
            .accessibilityIdentifier("map3D.buildBar.cancel")

            Button {
                session.confirmBuilding()
            } label: {
                Label(language.text("Build", "建造"), systemImage: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(canBuild ? Theme.panel : Theme.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .background(canBuild ? Theme.primary : Theme.textSecondary.opacity(0.2), in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canBuild)
            .accessibilityIdentifier("map3D.buildBar.confirm")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassBackground(in: Capsule())
    }

    private static let heightPresetsMetres: [Int] = [64, 48, 32, 24, 16, 8, 0, -8, -16, -24, -32, -48, -64]

    private var heightControl: some View {
        let canLower = session.networkHeight > NetworkBuilding.heightRange.lowerBound
        let canRaise = session.networkHeight < NetworkBuilding.heightRange.upperBound
        let currentHeight = session.networkHeight
        let badgeText = heightBadgeText
        return HStack(spacing: 0) {
            Button {
                adjustHeight(by: -TrackStructure.clearance)
            } label: {
                Image(systemName: "minus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(canLower ? Theme.textPrimary : Theme.textSecondary.opacity(0.45))
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canLower)
            .accessibilityLabel(Text(verbatim: language.text("Lower track 8 m", "降低 8 公尺")))
            .accessibilityIdentifier("map3D.buildBar.heightDown")

            TickStable(StableKey(currentHeight, canRaise, canLower, language)) {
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
                                menuCheckLabel(presetLabel(metres), selected: currentHeight == value)
                            }
                        }
                    }
                } label: {
                    Text(verbatim: badgeText)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(currentHeight == 0 ? Theme.textPrimary : Theme.primary)
                        .padding(.horizontal, 3)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("map3D.buildBar.height")
            }

            Button {
                adjustHeight(by: TrackStructure.clearance)
            } label: {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(canRaise ? Theme.textPrimary : Theme.textSecondary.opacity(0.45))
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canRaise)
            .accessibilityLabel(Text(verbatim: language.text("Raise track 8 m", "升高 8 公尺")))
            .accessibilityIdentifier("map3D.buildBar.heightUp")
        }
        .padding(.horizontal, 2)
        // Decision 1760: the glass stays 34 pt high round the 44 pt hit areas.
        .background {
            Color.clear
                .glassBackground(in: Capsule(), interactive: true)
                .padding(.vertical, 5)
        }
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
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Cancel station placement", "取消設站預覽")))
            .accessibilityIdentifier("map3D.buildBar.cancel")

            Button {
                session.addNetworkPlatform()
            } label: {
                Label(language.text("Build station", "設站"), systemImage: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(canBuild ? Theme.panel : Theme.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .background(canBuild ? Theme.primary : Theme.textSecondary.opacity(0.2), in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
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

/// Decision 1848 (UI-D): the new line being picked on the 3D map, in the
/// dock's place while the lines panel is put away: the stations picked, the
/// draft's one line (``LineDraftSummary``: its stops, length, time and
/// price, or what to tap next, or why no track joins them), and the way to
/// the panel, back a stop, out of it and on to the line's card.
struct Map3DLineDraftBar: View {
    let session: GameSession
    let language: DisplayLanguage
    let openLines: () -> Void
    let confirm: () -> Void

    var body: some View {
        let names = session.lineDraftNamesText
        let canCreate = session.lineDraftStops.count >= 2
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                if !names.isEmpty {
                    Text(verbatim: names)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                        // The end being picked stays in sight.
                        .truncationMode(.head)
                }
                if let summary = session.lineDraftSummary {
                    Text(verbatim: summary.text)
                        .font(names.isEmpty ? .footnote.weight(.semibold) : .caption)
                        .monospacedDigit()
                        .foregroundStyle(summary.isProblem ? Theme.warning : names.isEmpty ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("map3D.lineDraft.summary")

            HStack(spacing: 2) {
                round("list.bullet", name: language.text("Lines", "路線"), id: "map3D.lineDraft.panel", action: openLines)
                Spacer(minLength: 8)
                if session.lineDraft.count >= 2 {
                    round("arrow.uturn.backward", name: language.text("Take Back the Last Stop", "取消上一站"), id: "map3D.lineDraft.undo") {
                        session.removeLastLineDraftStop()
                    }
                }
                round("xmark", name: language.text("Cancel", "取消"), id: "map3D.lineDraft.cancel") {
                    session.clearLineDraft()
                    session.clearSelection()
                }
                Button(action: confirm) {
                    Label(language.text("Create this line", "建立這條路線"), systemImage: "checkmark")
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(canCreate ? Theme.panel : Theme.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(canCreate ? Theme.primary : Theme.textSecondary.opacity(0.2), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canCreate)
                .accessibilityIdentifier("map3D.lineDraft.confirm")
            }
        }
        // Decision 1866: at the largest text sizes the bar would leave no map
        // to pick the stations on; its buttons show their names held down.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(maxWidth: 420)
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .glassBackground(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map3D.lineDraft")
    }

    private func round(_ symbol: String, name: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 34, height: 34)
                .background(Theme.textSecondary.opacity(0.16), in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityShowsLargeContentViewer {
            Label(name, systemImage: symbol)
        }
        .accessibilityIdentifier(id)
    }
}

/// Decision 1866: the station master on the 3D map, as in the 2D map's
/// corner. ``GameSession/world`` tells nobody of its changes under this map,
/// so a small view beside it watches for a command and the game's hours, the
/// two that can change what it says.
struct Map3DStationMaster: View {
    let session: GameSession
    let launcher: GameLauncher
    let maxBubbleWidth: CGFloat
    /// Out of sight, but kept: it remembers what it has said.
    let isCovered: Bool
    @State private var told: Moment?

    /// What the station master's words can have changed with.
    struct Moment: Equatable {
        let command: Int
        let hour: Int64
    }

    var body: some View {
        let _ = told
        StationMasterCorner(
            session: session,
            maxBubbleWidth: maxBubbleWidth,
            isCovered: isCovered,
            // Decision 508, as on the 2D map.
            tutorialCompleted: launcher.preferences.tutorialCompleted || !launcher.showsFirstLineOffer,
            firstLineGuide: launcher.preferences.firstLineGuide,
            answerFirstLineGuide: { launcher.chooseFirstLineGuide($0) },
            moment: told
        )
        .environment(\.onMap3D, true)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .background {
            Map3DStationMasterWatch(session: session) { told = $0 }
        }
    }
}

/// Reads the world at each tick, so that the station master is worked out
/// again only at an hour or a command.
private struct Map3DStationMasterWatch: View {
    let session: GameSession
    let changed: (Map3DStationMaster.Moment) -> Void

    var body: some View {
        let hour = session.map3DWorld.clock.now.seconds / GameTime.secondsPerHour
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: Map3DStationMaster.Moment(command: session.commandRevision, hour: hour), initial: true) { _, moment in
                session.refreshAdviceOverMap3D()
                changed(moment)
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

/// Decision 1946: the transit pins' sizes as drawn, so that of close pins,
/// whose touch areas overlap, a tap chooses the nearest
/// (``Map3DStationPinHitTest``) and not the one drawn last.
@MainActor
private final class Map3DPinSizes {
    /// By their anchors' IDs.
    var drawn: [String: CGSize] = [:]

    /// The pin a tap at `point`, on the button of `pressed`, means.
    func pin(
        at point: CGPoint, pressing pressed: Map3DTransitMarks.Placed, among marks: [Map3DTransitMarks.Placed]
    ) -> Map3DTransitMarks.Anchor {
        let bodies = marks.map { mark in
            let size = drawn[mark.id] ?? CGSize(
                width: Map3DStationPinHitTest.leastDrawnWidth(named: mark.named), height: Map3DStationPinHitTest.drawnHeight
            )
            return Map3DStationPinHitTest.Body(
                id: mark.id, footX: Double(mark.x), footY: Double(mark.y), width: size.width, height: size.height
            )
        }
        let id = Map3DStationPinHitTest.pin(atX: point.x, y: point.y, among: bodies)
        return (marks.first { $0.id == id } ?? pressed).anchor
    }
}

/// Playable 3D (Step 2): unified tappable 3D transit stop pins covering railway
/// stations (bird's-eye), bus stops, ferry piers, and cableway stations under a
/// strict on-screen performance cap (≤ 16 simultaneous pins).
struct Map3DTransitMarksView: View {
    let state: Map3DTransitMarkState
    let session: GameSession
    let language: DisplayLanguage
    let onSelect: (Map3DTransitMarks.Anchor) -> Void
    /// Not read in the body, so a pin measured redraws nothing.
    @State private var sizes = Map3DPinSizes()
    /// The points the pins are laid out in.
    private static let space = "map3D.transitPins"

    var body: some View {
        let lines = serviceLines()
        ZStack {
            Map3DTrainLabelsLayout {
                ForEach(state.marks) { placed in
                    let tint = tintColor(for: placed.anchor, lines: lines)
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
                    // Decision 1946: a pin without its name is drawn 24
                    // by 24, so the style is told that, not more, or its
                    // touch area stays under 44.
                    .buttonStyle(TouchTargetButtonStyle(size: CGSize(
                        width: Map3DStationPinHitTest.leastDrawnWidth(named: placed.named),
                        height: Map3DStationPinHitTest.drawnHeight
                    )))
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { sizes.drawn[placed.id] = $0 }
                    // Decision 1946: a tap knows where it was, and so which
                    // pin it means; VoiceOver, a keyboard and a long press
                    // act through the button, on its own pin. Not a gesture
                    // beside the button's: its action comes before that
                    // gesture tells where the finger is.
                    .highPriorityGesture(
                        SpatialTapGesture(coordinateSpace: .named(Self.space)).onEnded { tap in
                            onSelect(sizes.pin(at: tap.location, pressing: placed, among: state.marks))
                        }
                    )
                    .accessibilityLabel(Text(verbatim: accessibilityTitle(for: placed.anchor)))
                    .accessibilityHint(Text(verbatim: language.text("Inspects this stop in 3D.", "在 3D 查看此站點。")))
                    .accessibilityIdentifier("map3D.transit.\(placed.anchor.id)")
                    .layoutValue(key: Map3DTrainLabelFoot.self, value: CGPoint(x: CGFloat(placed.x), y: CGFloat(placed.y)))
                }
            }
            .coordinateSpace(.named(Self.space))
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

    /// Decision 2466: read only the service lines so `GameWorld` stays off
    /// the overlay stack's and view body's stack frames.
    @inline(never) private func serviceLines() -> [ServiceLine] {
        session.map3DWorld.lines
    }

    private func tintColor(for anchor: Map3DTransitMarks.Anchor, lines: [ServiceLine]) -> Color {
        switch anchor.target {
        case .railStation:
            if let lineID = anchor.lineID {
                return Palette.lineColor(lineID, custom: lines.first { $0.id == lineID }?.color, among: lines)
            }
            return Theme.primary
        case .busStop:
            if let lineID = anchor.lineID {
                return Palette.lineColor(lineID, custom: lines.first { $0.id == lineID }?.color, among: lines)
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
