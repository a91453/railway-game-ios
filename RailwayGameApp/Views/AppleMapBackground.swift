import GameCore
import GamePresentation
import MapKit
import SwiftUI

/// The look of the map under a real-world game (Stage E2): the references'
/// choice of a light street map, satellite imagery or both (`Ci/`'s
/// `positron` / `satellite` styles), from Apple, or OpenStreetMap's own
/// (decision 97, ``OSMMapBackground``). A view preference, kept with the
/// app's settings rather than the game.
enum AppleMapStyle: String, CaseIterable, Identifiable {
    case standard
    case hybrid
    case satellite
    case openStreetMap

    var id: Self { self }

    var title: String {
        switch self {
        case .standard: String(localized: "Apple Maps")
        case .hybrid: String(localized: "Satellite with Labels")
        case .satellite: String(localized: "Satellite")
        case .openStreetMap: String(localized: "OpenStreetMap")
        }
    }

    /// Flat, so the map is the plan the railway is drawn on; the street map
    /// muted, so the railway stands out (as `Ci/`'s light `positron`).
    /// Without Apple's points of interest (decision 123): shops, cafés and
    /// car parks crowded the game's stations and lines, and the stations
    /// that matter are the game's own.
    var configuration: MKMapConfiguration {
        switch self {
        case .standard, .openStreetMap:
            let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            configuration.pointOfInterestFilter = .excludingAll
            return configuration
        case .hybrid:
            let configuration = MKHybridMapConfiguration(elevationStyle: .flat)
            configuration.pointOfInterestFilter = .excludingAll
            return configuration
        case .satellite:
            return MKImageryMapConfiguration(elevationStyle: .flat)
        }
    }
}

/// Apple's map under a real-world game's railway (Stage E2, ARCHITECTURE
/// decision 50). It follows the game's camera: the player pans and zooms
/// the game's map as on a blank one, and this map shows the same piece of
/// the Earth, top-down and north up, so the railway drawn over it lines up.
///
/// The world lies over the Earth as ``RealWorldFrame`` says: a world metre
/// is a metre at the anchor's latitude, in MapKit's own map points, at the
/// game's scale (``RealWorldFrame/mapPoint(worldX:worldY:)``, decision 463),
/// so the drawing and the map agree all over the map, the whole island too.
///
/// The map takes no gestures of its own, but its view stays interactive:
/// Apple's logo and legal link sit in a band at its bottom
/// (``attributionHeight``); the game draws nothing over them, and the link
/// can be tapped (Attachment 6 §2.1 of the Apple Developer Program License
/// Agreement: no Apple logo or legal notice may be obscured; decision 120:
/// the game's map goes round them to the bottom edge).
///
/// Taiwan's real railways (the `Railway/` site's lines and stations) are
/// drawn on it as the site draws them on its map: over the roads, under the
/// labels, in the colours of the player's track display. The site's credit
/// for them sits in the middle of the band, between Apple's logo and link.
struct AppleMapBackground: UIViewRepresentable {
    let realWorld: RealWorldFrame
    /// The game's camera, whose view is this one.
    let camera: PlanCamera
    let style: AppleMapStyle
    /// Taiwan's railways, `nil` if the app's copy cannot be read.
    let railways: RealRailways?
    let trackStyle: RealRailways.TrackStyle
    /// Decision 468: the stretches of real line the player's track covers,
    /// left out.
    var yield = RealRailwayYield.none
    let language: DisplayLanguage
    /// The screen's safe area (decision 120): the map reaches the screen's
    /// edges, and the logo and legal link keep inside this.
    let safeArea: EdgeInsets
    /// Told where the logo, the legal link and the credit are, in the
    /// view's coordinates, whenever that changes: the game draws nothing
    /// there and leaves the touches there to them (decision 120).
    let onAttributionFrames: @MainActor ([CGRect]) -> Void
    /// Tapping the credit opens the data sources page (decision 191).
    let onCredit: @MainActor () -> Void
    /// UI tests only (``FollowingMapView/followingText``): whether MapKit
    /// shows what the game's camera shows.
    var onFollowing: (@MainActor (String) -> Void)?
    /// Told how close the game's camera may come, in points per
    /// ``MapScale/referenceLength``, when MapKit would not come as close
    /// (``BaseMapFollowing/refusal``): the map then stops zooming there,
    /// so the railway drawn over it still lines up.
    var onZoomLimit: (@MainActor (Double) -> Void)?
    /// Whether the map may be tilted or turned. Not while the game is
    /// played (decision 50: the plan is drawn top-down, north up, so
    /// MapKit's camera is set back level and north up whenever it is
    /// not); a later close-up 3D mode may allow it.
    var allowsTilt = false

    /// The band along the bottom of the map view, above the home
    /// indicator, where Apple's logo and legal link and the credit are:
    /// the map's buttons stay above it.
    static let attributionHeight = CGFloat(MapCreditLayout.band)

    func makeUIView(context: Context) -> FollowingMapView {
        let map = FollowingMapView()
        map.isZoomEnabled = false
        map.isScrollEnabled = false
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        // As close as MapKit will draw: its imagery is enlarged past its
        // last level rather than the map stopping short of the game's
        // closest zoom (4 points a metre, about MapKit's level 19).
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 1)
        map.showsCompass = false
        map.showsScale = false
        // The logo and legal link go in the band at the bottom, and only
        // there: the margins say where (``updateUIView(_:context:)``), not
        // UIKit's safe area.
        map.insetsLayoutMarginsFromSafeArea = false
        map.preferredConfiguration = style.configuration
        map.appliedStyle = style
        map.delegate = map
        return map
    }

    func updateUIView(_ map: FollowingMapView, context: Context) {
        let margins = UIEdgeInsets(
            top: 0, left: HUDMargins.edge + safeArea.leading, bottom: 6 + safeArea.bottom, right: HUDMargins.edge + safeArea.trailing
        )
        if map.layoutMargins != margins {
            map.layoutMargins = margins
        }
        map.onAttributionFrames = onAttributionFrames
        map.onFollowing = onFollowing
        map.onZoomLimit = onZoomLimit
        map.allowsTilt = allowsTilt
        map.credit.onTap = onCredit
        if map.appliedStyle != style {
            map.appliedStyle = style
            map.preferredConfiguration = style.configuration
        }
        let theme: RealRailways.MapTheme = switch style {
        case .standard, .openStreetMap: context.environment.colorScheme == .dark ? .dark : .light
        case .hybrid, .satellite: .satellite
        }
        // Decision 969: round the middle of the map, which a map that grew
        // has away from the anchor.
        let middle = realWorld.place(atMiddleOf: camera.mapRegion)
        map.showRailways(
            railways,
            near: middle,
            look: FollowingMapView.RailwayLook(
                anchor: middle, reach: FollowingMapView.railwayReach(of: camera.mapRegion), style: trackStyle, theme: theme,
                yield: yield
            ),
            credit: DataSourceCredits.mapCorner(baseMap: false, railways: true, at: realWorld.anchor, in: language)
        )
        map.follow(realWorld, camera: camera)
    }
}

/// An `MKMapView` that shows what the game's camera shows: set again
/// whenever the camera or its own size changes, before its first layout
/// too.
final class FollowingMapView: MKMapView, MKMapViewDelegate {
    /// The style last set, so a redraw of the game does not set it again.
    var appliedStyle: AppleMapStyle?
    private var placement: (realWorld: RealWorldFrame, camera: PlanCamera)?
    /// Whether the map may be tilted or turned (``AppleMapBackground/allowsTilt``).
    var allowsTilt = false
    /// Whether to ask MapKit again for the game's view when it moved on its
    /// own, and how close it would not come.
    private var following = BaseMapFollowing()
    /// Told how close the camera may come (``AppleMapBackground/onZoomLimit``).
    var onZoomLimit: (@MainActor (Double) -> Void)?
    private var reportedZoomLimit: Double?
    /// While the view is being set: MapKit may say the region changed
    /// from inside `setVisibleMapRect`.
    private var isApplying = false
    /// Told ``followingText`` when it changes (UI tests only).
    var onFollowing: (@MainActor (String) -> Void)?
    private var reportedFollowing: String?
    /// Told where the attribution is (``AppleMapBackground/onAttributionFrames``).
    var onAttributionFrames: (@MainActor ([CGRect]) -> Void)?
    private var reportedAttribution: [CGRect]?

    /// How the real railways are drawn: set again only when it changes.
    struct RailwayLook: Equatable {
        /// Where they are drawn round: the middle of the map (decision 969).
        let anchor: GeoAnchor
        /// How far from the anchor real railways are drawn, in metres.
        let reach: Double
        let style: RealRailways.TrackStyle
        let theme: RealRailways.MapTheme
        /// Decision 468: what of the real lines makes way for the player's
        /// track.
        var yield = RealRailwayYield.none
    }

    /// How far from the anchor real railways are drawn on a map reaching
    /// as far as `region`: past its corners, at least 16 km (a 16 km map's
    /// are 8,192 m each way, Stage E1), so the whole of Taiwan (decision
    /// 88) draws all of them.
    static func railwayReach(of region: WorldRegion) -> Double {
        let unitsPerMetre = Double(WorldCoordinate.unitsPerMetre)
        return max(16_000, (region.width * region.width + region.height * region.height).squareRoot() / 2 / unitsPerMetre + 2_000)
    }

    private var railwayLook: RailwayLook?
    private var railwayOverlays: [any MKOverlay] = []
    /// The colour and width of each line overlay, by the overlay.
    private var strokes: [ObjectIdentifier: (color: UIColor, width: CGFloat)] = [:]
    /// The overlay the stations are drawn in, and their circles.
    private var stations: (overlay: MKPolygon, renderer: StationDotsRenderer)?
    /// The railways' credit (decision 191), which opens the data sources
    /// page.
    private(set) lazy var credit: MapCreditButton = {
        let credit = MapCreditButton(alignment: .center)
        credit.isHidden = true
        self.addSubview(credit)
        return credit
    }()

    func follow(_ realWorld: RealWorldFrame, camera: PlanCamera) {
        placement = (realWorld, camera)
        apply()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        apply()
        placeCredit()
        reportAttribution()
    }

    // MARK: - Attribution

    /// Tells the game where the logo, the legal link and the credit are,
    /// when that has changed: after this layout, not during SwiftUI's.
    private func reportAttribution() {
        let frames = attributionFrames()
        guard frames != reportedAttribution, let report = onAttributionFrames else { return }
        reportedAttribution = frames
        Task { @MainActor in report(frames) }
    }

    /// The small views MapKit puts in the band along the bottom margin
    /// (its logo and legal link; MapKit says nothing of how it nests
    /// them, so they are looked for a few levels down), and the credit.
    /// Where none is found, the corners where they go.
    private func attributionFrames() -> [CGRect] {
        markFrames() + (credit.isHidden ? [] : [credit.frame])
    }

    /// MapKit's own two, without the credit.
    private func markFrames() -> [CGRect] {
        let bandTop = bounds.height - layoutMargins.bottom - 40
        var frames: [CGRect] = []
        func look(in view: UIView, depth: Int) {
            for subview in view.subviews where subview !== credit && !subview.isHidden && subview.alpha > 0.01 {
                let frame = subview.convert(subview.bounds, to: self)
                if frame.minY >= bandTop, frame.width > 0, frame.height > 0, frame.width < bounds.width / 2, frame.height < 60 {
                    frames.append(frame)
                } else if depth < 3 {
                    look(in: subview, depth: depth + 1)
                }
            }
        }
        look(in: self, depth: 0)
        if frames.isEmpty {
            let height: CGFloat = 24
            let top = bounds.height - layoutMargins.bottom - height
            frames = [
                CGRect(x: layoutMargins.left - 4, y: top, width: 80, height: height),
                CGRect(x: bounds.width - layoutMargins.right - 96, y: top, width: 100, height: height),
            ]
        }
        return frames
    }

    /// MapKit may put its logo and legal link in place after its last
    /// layout, once the map has drawn.
    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        placeCredit()
        reportAttribution()
        // Settled: MapKit may have moved more times while it loaded a new
        // style than it is asked again for one view.
        if fullyRendered {
            following.renewRetries()
            apply()
        }
        reportFollowing()
    }

    /// MapKit moves its map on its own too: when it has loaded, when a
    /// new style comes (OpenStreetMap to satellite, TestFlight 56.1), or
    /// to show less close than asked. Each time it is set back on the
    /// game's view, unless that is where it went when last asked.
    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        apply()
        reportFollowing()
    }

    func mapViewDidFinishLoadingMap(_ mapView: MKMapView) {
        apply()
    }

    // MARK: - Following, for the UI tests

    /// Whether MapKit shows what the game's camera shows: "follows" when
    /// every edge of its view is within a point of the game's; "wider"
    /// when it shows more round the same middle (it would not come as
    /// close); "off" when it shows somewhere else. Not "follows", each
    /// edge's offset in points follows (left, top, right, bottom), and
    /// " tilted" when its camera is not straight down and north up.
    /// TestFlight 56.1's "the route runs off when the map changes to
    /// satellite".
    var followingText: String? {
        guard let placement, bounds.width > 0, bounds.height > 0 else { return nil }
        let wanted = Self.mapRect(placement.realWorld, camera: placement.camera, size: bounds.size)
        guard wanted.size.width > 0 else { return nil }
        let shown = drawnMapRect
        let scale = Double(bounds.width) / wanted.size.width
        let edges = [shown.minX - wanted.minX, shown.minY - wanted.minY, shown.maxX - wanted.maxX, shown.maxY - wanted.maxY]
            .map { Int(($0 * scale).rounded()) }
        var text: String
        if edges.allSatisfy({ abs($0) <= 1 }) {
            text = "follows"
        } else {
            let wider = shown.size.width > wanted.size.width * 1.02
                && abs(shown.midX - wanted.midX) <= shown.size.width / 100 && abs(shown.midY - wanted.midY) <= shown.size.width / 100
            text = (wider ? "wider" : "off") + " " + edges.map { $0 >= 0 ? "+\($0)" : "\($0)" }.joined(separator: " ")
        }
        if camera.pitch != 0 || camera.heading != 0 {
            text += " tilted"
        }
        return text
    }

    private func reportFollowing() {
        guard let report = onFollowing, let text = followingText, text != reportedFollowing else { return }
        reportedFollowing = text
        Task { @MainActor in report(text) }
    }

    private func apply() {
        guard !isApplying, let placement, bounds.width > 0, bounds.height > 0 else { return }
        isApplying = true
        defer {
            isApplying = false
            reportFollowing()
        }
        if !allowsTilt {
            level()
        }
        let rect = Self.mapRect(placement.realWorld, camera: placement.camera, size: bounds.size)
        guard following.shouldAsk(for: Self.piece(rect), shown: Self.piece(drawnMapRect)) else { return }
        // MapKit fits the rect it is given inside the view's layout
        // margins (the band for its logo and legal link, and the safe
        // area: decision 120), not the whole view: given the whole view's
        // rect it drew the map a fifth smaller and lower (run 38356653482,
        // "off -86 -24 +86 +55" on an iPhone on its side). So it is given
        // what the game shows inside the margins.
        let margins = layoutMargins
        let inner = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height).inset(by: margins)
        if inner.width > 0, inner.height > 0 {
            setVisibleMapRect(Self.mapRect(placement.realWorld, camera: placement.camera, from: inner.origin, to: CGPoint(x: inner.maxX, y: inner.maxY)), animated: false)
        } else {
            setVisibleMapRect(rect, animated: false)
        }
        following.answered(Self.piece(drawnMapRect))
        reportZoomLimit(camera: placement.camera)
    }

    /// MapKit's camera straight down and north up, if it is not (decision
    /// 50): the game's drawing is a plan, and over a tilted or turned map
    /// it would not lie where it should.
    private func level() {
        guard camera.pitch != 0 || camera.heading != 0 else { return }
        setCamera(MKMapCamera(
            lookingAtCenter: camera.centerCoordinate, fromDistance: camera.centerCoordinateDistance, pitch: 0, heading: 0
        ), animated: false)
    }

    /// Tells the game how close its camera may come when MapKit showed
    /// more than it was asked round the same middle: the size at which
    /// what it shows is what the camera shows.
    private func reportZoomLimit(camera: PlanCamera) {
        guard let refusal = following.refusal, let report = onZoomLimit else { return }
        let limit = camera.referenceSize / refusal
        guard reportedZoomLimit.map({ abs($0 - limit) > limit / 100 }) ?? true else { return }
        reportedZoomLimit = limit
        Task { @MainActor in report(limit) }
    }

    /// The part of the Earth drawn from the view's top left corner to its
    /// bottom right one, as MapKit converts those points: where the game's
    /// drawing has to lie. Not `visibleMapRect`, which in the Simulator
    /// (run 38354841112) did not say where the map was drawn.
    private var drawnMapRect: MKMapRect {
        let topLeft = MKMapPoint(convert(CGPoint(x: 0, y: 0), toCoordinateFrom: self))
        let bottomRight = MKMapPoint(convert(CGPoint(x: bounds.width, y: bounds.height), toCoordinateFrom: self))
        return MKMapRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
    }

    private static func piece(_ rect: MKMapRect) -> BaseMapFollowing.Piece {
        BaseMapFollowing.Piece(x: rect.origin.x, y: rect.origin.y, width: rect.size.width, height: rect.size.height)
    }

    // MARK: - Taiwan's real railways

    /// Draws `railways` near `anchor` as `look` says, replacing what was
    /// drawn for another look.
    func showRailways(_ railways: RealRailways?, near anchor: GeoAnchor, look: RailwayLook, credit text: String) {
        if credit.text != text {
            credit.text = text
            setNeedsLayout()
        }
        guard look != railwayLook else { return }
        railwayLook = look
        removeOverlays(railwayOverlays)
        railwayOverlays = []
        strokes = [:]
        stations = nil
        if let railways {
            railwayOverlays = lineStrokes(railways.lines(near: anchor, within: look.reach), look: look)
            let marks = railways.stationMarks(near: anchor, within: look.reach)
            if !marks.isEmpty {
                let stations = stationDots(marks, near: anchor, look: look)
                self.stations = stations
                railwayOverlays.append(stations.overlay)
            }
        }
        // Over the roads and under the labels, as the site puts them
        // under its map's labels.
        addOverlays(railwayOverlays, level: .aboveRoads)
        credit.isHidden = railwayOverlays.isEmpty
        setNeedsLayout()
    }

    /// The site's drawing order (`glTracksInstall`): for each `sortKey`
    /// from the lowest, the casing of every line, then the lines in their
    /// colours.
    private func lineStrokes(_ lines: [RealRailways.Line], look: RailwayLook) -> [any MKOverlay] {
        var overlays: [any MKOverlay] = []
        let casing = UIColor(look.theme.casing)
        for sortKey in Set(lines.map(\.sortKey)).sorted() {
            // Decision 468: a line in the pieces the player's track leaves.
            let rank = lines.filter { $0.sortKey == sortKey }.flatMap { line in look.yield.drawnPieces(of: line).map { (line, $0) } }
            let polylines = rank.map { _, points in
                let coordinates = points.map { CLLocationCoordinate2D($0) }
                return MKPolyline(coordinates: coordinates, count: coordinates.count)
            }
            overlays.append(stroke(MKMultiPolyline(polylines), casing, RealRailways.Widths.casing))
            var colors: [RealRailways.RGB] = []
            var byColor: [RealRailways.RGB: [MKPolyline]] = [:]
            for ((line, _), polyline) in zip(rank, polylines) {
                let color = line.palette.color(look.style, on: look.theme)
                if byColor[color] == nil { colors.append(color) }
                byColor[color, default: []].append(polyline)
            }
            for color in colors {
                overlays.append(stroke(MKMultiPolyline(byColor[color] ?? []), UIColor(color), RealRailways.Widths.line))
            }
        }
        return overlays
    }

    private func stroke(_ overlay: MKMultiPolyline, _ color: UIColor, _ width: Double) -> MKMultiPolyline {
        strokes[ObjectIdentifier(overlay)] = (color, CGFloat(width))
        return overlay
    }

    /// The stations near `anchor`, drawn over the square they are in.
    private func stationDots(
        _ marks: [RealRailways.StationMark],
        near anchor: GeoAnchor,
        look: RailwayLook
    ) -> (overlay: MKPolygon, renderer: StationDotsRenderer) {
        let middle = MKMapPoint(CLLocationCoordinate2D(latitude: anchor.latitudeDegrees, longitude: anchor.longitudeDegrees))
        let reach = look.reach * RealWorldFrame.mapPointsPerMetre(atLatitude: anchor.latitudeDegrees)
        let corners = [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { MKMapPoint(x: middle.x + $0.0 * reach, y: middle.y + $0.1 * reach) }
        let square = MKPolygon(points: corners, count: corners.count)
        let dots = marks.map { mark in
            let point = MKMapPoint(CLLocationCoordinate2D(mark.coordinate))
            return StationDotsRenderer.Dot(x: point.x, y: point.y, ring: mark.palette.color(look.style, on: look.theme))
        }
        return (square, StationDotsRenderer(overlay: square, dots: dots, middle: look.theme.casing))
    }

    /// The credit in the middle of the room between Apple's logo on the
    /// left and legal link on the right (decision 2572: wherever a phone's
    /// tools column has moved them); it can be
    /// tapped anywhere up the band.
    private func placeCredit() {
        guard !credit.isHidden else { return }
        let lane = MapCreditLayout.lane(
            width: Double(bounds.width), leading: Double(layoutMargins.left), trailing: Double(layoutMargins.right),
            marks: markFrames().map { Double($0.minX)...Double($0.maxX) }
        )
        let size = credit.textSize(width: CGFloat(lane.upperBound - lane.lowerBound) - 8)
        let width = size.width + 8
        let height = size.height + 2
        let bottom = bounds.height - layoutMargins.bottom
        credit.place(
            text: CGRect(x: CGFloat(lane.lowerBound + lane.upperBound) / 2 - width / 2, y: bottom - height, width: width, height: height),
            bandTop: bottom - AppleMapBackground.attributionHeight + 6,
            bandBottom: bottom + 6
        )
        bringSubviewToFront(credit)
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
        if let stations, overlay === stations.overlay {
            return stations.renderer
        }
        guard let lines = overlay as? MKMultiPolyline, let stroke = strokes[ObjectIdentifier(lines)] else {
            return MKOverlayRenderer(overlay: overlay)
        }
        let renderer = MKMultiPolylineRenderer(multiPolyline: lines)
        renderer.strokeColor = stroke.color
        renderer.lineWidth = stroke.width
        renderer.lineCap = .round
        renderer.lineJoin = .round
        return renderer
    }

    /// The part of the Earth a view of `size` shows when its top is the
    /// game's map view under `camera`, in MapKit's map points.
    static func mapRect(_ realWorld: RealWorldFrame, camera: PlanCamera, size: CGSize) -> MKMapRect {
        mapRect(realWorld, camera: camera, from: .zero, to: CGPoint(x: size.width, y: size.height))
    }

    /// The part of the Earth from `from` to `to` on the game's map view
    /// under `camera`, in MapKit's map points.
    static func mapRect(_ realWorld: RealWorldFrame, camera: PlanCamera, from start: CGPoint, to end: CGPoint) -> MKMapRect {
        let topLeft = camera.worldPosition(at: ScreenPoint(x: start.x, y: start.y))
        let bottomRight = camera.worldPosition(at: ScreenPoint(x: end.x, y: end.y))
        // The game's own scale, not MapKit's MKMapPointsPerMeterAtLatitude
        // (decision 463): on a world as large as the island that put
        // Taipei's stops about a kilometre off the map.
        let from = realWorld.mapPoint(worldX: topLeft.x, worldY: topLeft.y)
        let to = realWorld.mapPoint(worldX: bottomRight.x, worldY: bottomRight.y)
        return MKMapRect(x: from.x, y: from.y, width: to.x - from.x, height: to.y - from.y)
    }
}

/// The short credit in a real-world map's corner (decision 191), always
/// shown and never folded away (OpenMapTiles' licence asks for its credit
/// in the map's corner), on a small capsule as wide as its words. A tap
/// opens the data sources page, where every source and its licence are
/// named in full. A button, so a tap on it is its own and not the map
/// view's; it reaches up the attribution band, so it is easy to hit.
final class MapCreditButton: UIButton {
    private let label = UILabel()
    var onTap: (@MainActor () -> Void)?

    init(alignment: NSTextAlignment) {
        super.init(frame: .zero)
        // On as many lines as its words need, never cut short: the
        // licences ask for the credit whole (98.1, beside the tools column).
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.textAlignment = alignment
        // Decision 2572: the system's grey on a 70 % ground was 2.5:1 over
        // a dark map and 3.4:1 over a white one.
        label.textColor = UIColor(Theme.textSecondary)
        label.backgroundColor = UIColor(Theme.panel).withAlphaComponent(MapSurfaceContrast.veilOpacity)
        label.layer.cornerRadius = 4
        label.layer.masksToBounds = true
        label.isUserInteractionEnabled = false
        addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .link
        accessibilityHint = String(localized: "Shows the data sources and their licences")
        accessibilityIdentifier = "map.credit"
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        // The map view lays it out again at the new size.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (credit: MapCreditButton, _) in
            credit.superview?.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var text: String {
        get { label.text ?? "" }
        set {
            label.text = newValue
            accessibilityLabel = newValue
        }
    }

    /// The words' size at most `width` wide, on more lines where one is too
    /// long: at the player's text size, or smaller where they would not fit
    /// the band kept for them (``MapCreditLayout/fontSize(preferred:height:)``).
    func textSize(width: CGFloat) -> CGSize {
        let room = CGSize(width: max(1, width), height: .greatestFiniteMagnitude)
        let category = min(traitCollection.preferredContentSizeCategory, .extraExtraExtraLarge)
        let font = UIFont.preferredFont(
            forTextStyle: .caption2, compatibleWith: UITraitCollection(preferredContentSizeCategory: category)
        )
        // Measured apart from the label, which only takes the size chosen:
        // this runs inside the map view's layout.
        let words = text as NSString
        let size = MapCreditLayout.fontSize(preferred: Double(font.pointSize)) { size in
            let measured = words.boundingRect(
                with: room, options: .usesLineFragmentOrigin, attributes: [.font: font.withSize(CGFloat(size))], context: nil
            )
            // And the 2 points the map view adds round the words.
            return Double(measured.height.rounded(.up)) + 2
        }
        let chosen = font.withSize(CGFloat(size))
        if label.font != chosen { label.font = chosen }
        return label.sizeThatFits(room)
    }

    /// Puts the words at `text` and makes the button reach from `bandTop`
    /// to `bandBottom` too, all in the map view's coordinates.
    func place(text: CGRect, bandTop: CGFloat, bandBottom: CGFloat) {
        let top = min(text.minY, bandTop)
        let bottom = max(text.maxY, bandBottom)
        frame = CGRect(x: text.minX, y: top, width: text.width, height: bottom - top)
        label.frame = CGRect(x: 0, y: text.minY - top, width: text.width, height: text.height)
    }

    @objc private func tapped() {
        onTap?()
    }
}

/// The site's station circles (`track-stations`): a middle in the casing's
/// colour with a ring in the line's, the same size at every zoom, from the
/// site's zoom level on. Each station is drawn whole, in the site's order,
/// so a later one covers an earlier one where they meet.
///
/// MapKit draws it off the main thread: everything it reads is set when it
/// is made and never changed.
final class StationDotsRenderer: MKOverlayRenderer {
    /// A station: its map point and its line's colour.
    struct Dot: Sendable {
        let x: Double
        let y: Double
        let ring: RealRailways.RGB
    }

    private let dots: [Dot]
    private let middle: RealRailways.RGB

    init(overlay: any MKOverlay, dots: [Dot], middle: RealRailways.RGB) {
        self.dots = dots
        self.middle = middle
        super.init(overlay: overlay)
    }

    /// MapLibre's zoom z draws the Earth 512 · 2^z points wide and MapKit's
    /// world is 2^28 map points, so the site's zoom z is a zoom scale of
    /// 2^(z − 19).
    static let minimumZoomScale = pow(2, RealRailways.Widths.stationsMinimumZoom - 19)

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard Double(zoomScale) >= Self.minimumZoomScale else { return }
        // Sizes are in screen points; the context is in map points.
        let radius = RealRailways.Widths.stationRadius / Double(zoomScale)
        let ring = RealRailways.Widths.stationRing / Double(zoomScale)
        let outer = radius + ring / 2, inner = radius - ring / 2
        let reach = mapRect.insetBy(dx: -outer, dy: -outer)
        for dot in dots {
            let point = MKMapPoint(x: dot.x, y: dot.y)
            guard reach.contains(point) else { continue }
            let centre = self.point(for: point)
            context.setFillColor(Self.color(dot.ring, alpha: RealRailways.Widths.stationRingOpacity))
            context.fillEllipse(in: CGRect(x: centre.x - outer, y: centre.y - outer, width: 2 * outer, height: 2 * outer))
            context.setFillColor(Self.color(middle, alpha: 1))
            context.fillEllipse(in: CGRect(x: centre.x - inner, y: centre.y - inner, width: 2 * inner, height: 2 * inner))
        }
    }

    private static func color(_ rgb: RealRailways.RGB, alpha: Double) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb.red) / 255, green: CGFloat(rgb.green) / 255, blue: CGFloat(rgb.blue) / 255, alpha: CGFloat(alpha))
    }
}

extension UIColor {
    convenience init(_ rgb: RealRailways.RGB) {
        self.init(red: CGFloat(rgb.red) / 255, green: CGFloat(rgb.green) / 255, blue: CGFloat(rgb.blue) / 255, alpha: 1)
    }
}

extension CLLocationCoordinate2D {
    init(_ coordinate: RealRailways.Coordinate) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}
