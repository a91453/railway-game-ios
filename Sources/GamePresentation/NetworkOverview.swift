import Foundation
import GameCore

// The whole network opened from the 3D map's corner (ARCHITECTURE decision
// 1847): what the small map draws (``MiniMap``), large enough to move about
// in, with the trains, a tap that knows a station from a train from open
// ground, and three of the 2D map's layers over it. Everything here is
// read from the world and kept nowhere.

// MARK: - The view

/// Where the world lies in the overview: seen from above, moved and zoomed
/// by the player, never past the map's edge nor closer than
/// ``closestMetresPerPoint``. A ``MapProjection``, so the 2D map's own
/// layers are drawn with it.
public struct NetworkOverviewProjection: MapProjection, Equatable, Sendable {
    /// Free points round what is framed, so no station is on the edge.
    public static let padding = 16.0
    /// The closest it goes on a large map: 1 m to a point, where a train's
    /// length fills a phone's width.
    public static let closestMetresPerPoint = 1.0
    /// Decision 2238: the closest an area heatmap layer (such as the 230 m
    /// population grid) zooms in on the network overview, so a single census
    /// cell never fills the whole panel without surrounding rivers, avenues
    /// and stations for orientation.
    public static let areaLayerClosestMetresPerPoint = 4.0
    /// The least it frames, in metres a side: a lone station is shown with
    /// what is round it.
    public static let leastFramedMetres = 500.0
    /// How many times closer than the whole map it always goes, on a map
    /// small enough to fit at ``closestMetresPerPoint``.
    public static let minimumMagnification = 4.0
    /// One press of a zoom button.
    public static let zoomStep = 2.0

    /// The whole map.
    public let region: WorldRegion
    public let size: ScreenSize
    /// Closest metres per screen point allowed for this view
    /// (``closestMetresPerPoint`` normally, or
    /// ``areaLayerClosestMetresPerPoint`` while a coarse grid layer shows).
    public let minimumMetresPerPoint: Double
    public private(set) var pointsPerUnit: Double
    /// The world point in the middle of the view.
    public private(set) var centre: MiniMap.WorldPoint
    /// What was asked to be framed, until the player moves or zooms: a new
    /// size (the sheet pulled up, the phone turned) frames it again.
    public private(set) var focus: WorldRegion?

    /// `focus` framed, or the whole map, in a view of `size`.
    public init(
        region: WorldRegion,
        size: ScreenSize,
        showing focus: WorldRegion? = nil,
        minimumMetresPerPoint: Double = NetworkOverviewProjection.closestMetresPerPoint
    ) {
        self.region = region
        self.size = ScreenSize(width: Self.side(size.width), height: Self.side(size.height))
        self.minimumMetresPerPoint = minimumMetresPerPoint.isFinite && minimumMetresPerPoint > 0
            ? minimumMetresPerPoint
            : Self.closestMetresPerPoint
        pointsPerUnit = 1
        centre = MiniMap.WorldPoint(x: (region.minX + region.maxX) / 2, y: (region.minY + region.maxY) / 2)
        frame(focus ?? region)
    }

    private static func side(_ length: Double) -> Double {
        length.isFinite ? max(length, 1) : 1
    }

    /// The scale at which all of `shown` fits inside the padding: the
    /// narrower side decides, so a tall map (Taiwan) and a square one
    /// (Kyushu) both show whole in a wide half sheet and on a full page.
    private func scale(fitting shown: WorldRegion) -> Double {
        let inner = (width: max(size.width - 2 * Self.padding, 1), height: max(size.height - 2 * Self.padding, 1))
        return min(inner.width / max(shown.width, 1), inner.height / max(shown.height, 1))
    }

    /// The farthest out: the whole map.
    public var minimumPointsPerUnit: Double { scale(fitting: region) }

    /// The closest in.
    public var maximumPointsPerUnit: Double {
        max(minimumPointsPerUnit * Self.minimumMagnification,
            1 / (minimumMetresPerPoint * Double(WorldCoordinate.unitsPerMetre)))
    }

    /// Whether it can go closer, or farther out: a button that cannot is
    /// dimmed.
    public var canZoomIn: Bool { pointsPerUnit < maximumPointsPerUnit * 0.999 }
    public var canZoomOut: Bool { pointsPerUnit > minimumPointsPerUnit * 1.001 }

    private mutating func frame(_ shown: WorldRegion) {
        focus = shown
        let least = Self.leastFramedMetres * Double(WorldCoordinate.unitsPerMetre) / 2
        let middle = (x: (shown.minX + shown.maxX) / 2, y: (shown.minY + shown.maxY) / 2)
        let framed = WorldRegion(minX: min(shown.minX, middle.x - least), minY: min(shown.minY, middle.y - least),
                                 maxX: max(shown.maxX, middle.x + least), maxY: max(shown.maxY, middle.y + least))
        pointsPerUnit = min(max(scale(fitting: framed), minimumPointsPerUnit), maximumPointsPerUnit)
        centre = MiniMap.WorldPoint(x: middle.x, y: middle.y)
        clampCentre()
    }

    /// Keeps the map in the view: in the middle along a side it does not
    /// fill, and no farther than its padded edge along one it does.
    private mutating func clampCentre() {
        func clamped(_ value: Double, _ lower: Double, _ upper: Double, _ points: Double) -> Double {
            let half = points / pointsPerUnit / 2, margin = Self.padding / pointsPerUnit
            let low = lower - margin + half, high = upper + margin - half
            guard value.isFinite, low < high else { return (lower + upper) / 2 }
            return min(max(value, low), high)
        }
        centre = MiniMap.WorldPoint(
            x: clamped(centre.x, region.minX, region.maxX, size.width),
            y: clamped(centre.y, region.minY, region.maxY, size.height)
        )
    }

    /// `shown` framed.
    public func showing(_ shown: WorldRegion) -> Self {
        var next = self
        next.frame(shown)
        return next
    }

    /// The same view in another size.
    public func resized(to size: ScreenSize) -> Self {
        var next = Self(region: region, size: size, showing: focus, minimumMetresPerPoint: minimumMetresPerPoint)
        guard focus == nil else { return next }
        next.focus = nil
        next.pointsPerUnit = min(max(pointsPerUnit, next.minimumPointsPerUnit), next.maximumPointsPerUnit)
        next.centre = centre
        next.clampCentre()
        return next
    }

    /// Decision 2238: updates the maximum-zoom floor when toggling a coarse
    /// grid layer (such as Population), pulling back smoothly if the current
    /// view was zoomed closer than the new floor allows.
    public func withMinimumMetresPerPoint(_ metres: Double) -> Self {
        let clamped = metres.isFinite && metres > 0 ? metres : Self.closestMetresPerPoint
        guard abs(clamped - minimumMetresPerPoint) > 1e-9 else { return self }
        var next = Self(region: region, size: size, showing: focus, minimumMetresPerPoint: clamped)
        guard focus == nil else { return next }
        next.focus = nil
        next.pointsPerUnit = min(max(pointsPerUnit, next.minimumPointsPerUnit), next.maximumPointsPerUnit)
        next.centre = centre
        next.clampCentre()
        return next
    }

    /// The map dragged by (`dx`, `dy`) points.
    public func panned(byX dx: Double, y dy: Double) -> Self {
        guard dx.isFinite, dy.isFinite else { return self }
        var next = self
        next.focus = nil
        next.centre = MiniMap.WorldPoint(x: centre.x - dx / pointsPerUnit, y: centre.y - dy / pointsPerUnit)
        next.clampCentre()
        return next
    }

    /// `factor` times closer, what is under `anchor` staying there (the
    /// middle of the view when `nil`).
    public func zoomed(by factor: Double, about anchor: ScreenPoint? = nil) -> Self {
        guard factor.isFinite, factor > 0 else { return self }
        let anchor = anchor ?? ScreenPoint(x: size.width / 2, y: size.height / 2)
        guard anchor.x.isFinite, anchor.y.isFinite else { return self }
        let held = worldPosition(at: anchor)
        var next = self
        next.focus = nil
        next.pointsPerUnit = min(max(pointsPerUnit * factor, minimumPointsPerUnit), maximumPointsPerUnit)
        next.centre = MiniMap.WorldPoint(
            x: held.x - (anchor.x - size.width / 2) / next.pointsPerUnit,
            y: held.y - (anchor.y - size.height / 2) / next.pointsPerUnit
        )
        next.clampCentre()
        return next
    }

    // MARK: MapProjection

    public func screenPoint(worldX x: Double, worldY y: Double) -> ScreenPoint {
        ScreenPoint(x: size.width / 2 + (x - centre.x) * pointsPerUnit, y: size.height / 2 + (y - centre.y) * pointsPerUnit)
    }

    public func screenPoint(of point: MiniMap.WorldPoint) -> ScreenPoint {
        screenPoint(worldX: point.x, worldY: point.y)
    }

    public func worldPosition(at point: ScreenPoint) -> (x: Double, y: Double) {
        (centre.x + (point.x - size.width / 2) / pointsPerUnit, centre.y + (point.y - size.height / 2) / pointsPerUnit)
    }

    public var visibleRegion: WorldRegion {
        let half = (width: size.width / pointsPerUnit / 2, height: size.height / pointsPerUnit / 2)
        return WorldRegion(minX: centre.x - half.width, minY: centre.y - half.height,
                           maxX: centre.x + half.width, maxY: centre.y + half.height)
    }
}

extension NetworkOverviewProjection {
    /// Decision 1947: where the 3D camera is and which way it looks, as the
    /// corner map draws it (``MiniMapProjection/cameraCone(for:arcSegments:)``)
    /// but over the part of the map in view. `nil` with the camera out of
    /// view: a dot held at the edge would say it is somewhere it is not.
    public func cameraCone(for pose: MiniMapCameraPose) -> MiniMapCameraCone? {
        MiniMapProjection(region: visibleRegion, size: size).cameraCone(for: pose).flatMap { $0.isApexClamped ? nil : $0 }
    }
}

extension MiniMap {
    /// What the overview opens on: all the stops of `line`, or everything
    /// built (a depot apart), or the whole map while nothing is.
    public func overviewFocus(line id: LineID? = nil) -> WorldRegion {
        overviewFocus(line: id, including: nil)
    }

    /// Decision 2238: what the overview opens on, optionally expanding the
    /// general focus to include `cameraPoint` so the player immediately sees
    /// where their 3D camera currently stands on the map. When a specific
    /// `line` is requested, that line stays framed on its own.
    public func overviewFocus(line id: LineID?, including cameraPoint: WorldPoint?) -> WorldRegion {
        var points: [WorldPoint] = []
        if let id, let line = lines.first(where: { $0.id == id }) {
            points = line.stops
        }
        if points.isEmpty {
            points = track.flatMap { [$0.from, $0.to] } + stationMarks.lazy.filter { !$0.isDepot }.map(\.point)
        }
        guard let first = points.first else { return region }
        var shown = WorldRegion(minX: first.x, minY: first.y, maxX: first.x, maxY: first.y)
        for point in points.dropFirst() {
            shown.minX = min(shown.minX, point.x)
            shown.minY = min(shown.minY, point.y)
            shown.maxX = max(shown.maxX, point.x)
            shown.maxY = max(shown.maxY, point.y)
        }
        if id == nil, let cameraPoint, cameraPoint.x.isFinite, cameraPoint.y.isFinite {
            let clampedX = min(max(cameraPoint.x, region.minX), region.maxX)
            let clampedY = min(max(cameraPoint.y, region.minY), region.maxY)
            shown.minX = min(shown.minX, clampedX)
            shown.minY = min(shown.minY, clampedY)
            shown.maxX = max(shown.maxX, clampedX)
            shown.maxY = max(shown.maxY, clampedY)
        }
        return shown
    }
}

// MARK: - The track

/// The track with its curves, which ``MiniMap/track`` leaves straight for
/// its size: zoomed in, a train on a curve would run beside its track.
/// Worked out when the overview opens, and again as the network changes.
public struct NetworkOverviewTrack: Equatable, Sendable {
    /// How many straight lines a curve is drawn with.
    static let curvePieces = 12

    public let segments: [MiniMap.Segment]

    public init(world: GameWorld) {
        segments = world.network.edges.flatMap { edge -> [MiniMap.Segment] in
            let line = Self.line(of: edge, in: world.network)
            return zip(line, line.dropFirst()).map { MiniMap.Segment(from: $0, to: $1) }
        }
    }

    @concurrent public static func build(world: GameWorld) async -> NetworkOverviewTrack? {
        guard !Task.isCancelled else { return nil }
        let track = NetworkOverviewTrack(world: world)
        return Task.isCancelled ? nil : track
    }

    /// The points `edge` is drawn through: its ends, and along its Bézier
    /// curve when it is one.
    static func line(of edge: TrackEdge, in network: RailwayNetwork) -> [MiniMap.WorldPoint] {
        guard let from = network.node(edge.from)?.position, let to = network.node(edge.to)?.position else { return [] }
        let start = MiniMap.WorldPoint(x: Double(from.x), y: Double(from.y)), end = MiniMap.WorldPoint(x: Double(to.x), y: Double(to.y))
        guard case .cubic(let first, let second) = edge.curve else { return [start, end] }
        return (0...curvePieces).map { index in
            let t = Double(index) / Double(curvePieces), u = 1 - t
            func along(_ a: Double, _ b: Int64, _ c: Int64, _ d: Double) -> Double {
                u * u * u * a + 3 * u * u * t * Double(b) + 3 * u * t * t * Double(c) + t * t * t * d
            }
            return MiniMap.WorldPoint(x: along(start.x, first.x, second.x, end.x), y: along(start.y, first.y, second.y, end.y))
        }
    }
}

// MARK: - The trains

/// Where the player's trains are now. Not part of ``MiniMap``, which is
/// worked out again only when the network changes: the overview takes a new
/// one each ``refreshInterval`` while its map shows, and none otherwise.
public struct NetworkOverviewTrains: Equatable, Sendable {
    public struct Mark: Identifiable, Equatable, Sendable {
        public let id: TrainID
        /// The line it runs on, `nil` for a train on none.
        public let line: LineID?
        public let point: MiniMap.WorldPoint

        public init(id: TrainID, line: LineID?, point: MiniMap.WorldPoint) {
            self.id = id
            self.line = line
            self.point = point
        }
    }

    public static let refreshInterval = Duration.seconds(1)

    public let marks: [Mark]

    public init(marks: [Mark] = []) {
        self.marks = marks
    }

    /// The trains on the track, the ones a follow can hold.
    public init(world: GameWorld) {
        var lines: [TrainID: LineID] = [:]
        for line in world.lines {
            for train in line.trains { lines[train] = line.id }
            for pattern in line.patterns {
                for train in pattern.trains { lines[train] = line.id }
            }
        }
        marks = PhotoSpots.trains(in: world).map { train in
            Mark(id: train.id, line: lines[train.id], point: MiniMap.WorldPoint(x: train.x, y: train.y))
        }
    }
}

// MARK: - A tap

/// What a tap on the overview's map means.
public enum NetworkOverviewHit: Equatable, Sendable {
    case station(StationID)
    case train(TrainID)
    case ground(PlanPoint)

    /// How far a finger reaches round a mark, in points: 44 across.
    public static let radius = MapStageHUD.minimumTouchTarget / 2

    /// The nearest station within ``radius`` of `point`; with none, the
    /// nearest train; with none, the ground there, kept on the map. As on
    /// the 2D map, a station wins over a train standing in it. A depot is
    /// no place to pick.
    public static func pick(
        point: ScreenPoint, projection: NetworkOverviewProjection,
        stations: [MiniMap.StationMark], trains: [NetworkOverviewTrains.Mark]
    ) -> NetworkOverviewHit? {
        guard point.x.isFinite, point.y.isFinite else { return nil }
        if let station = nearest(stations.lazy.filter { !$0.isDepot }, to: point, at: { projection.screenPoint(of: $0.point) }) {
            return .station(station.id)
        }
        if let train = nearest(trains, to: point, at: { projection.screenPoint(of: $0.point) }) {
            return .train(train.id)
        }
        let place = projection.worldPosition(at: point), region = projection.region
        return .ground(PlanPoint(
            x: Int64(min(max(place.x, region.minX), region.maxX).rounded()),
            y: Int64(min(max(place.y, region.minY), region.maxY).rounded())
        ))
    }

    private static func nearest<Marks: Sequence>(
        _ marks: Marks, to point: ScreenPoint, at place: (Marks.Element) -> ScreenPoint
    ) -> Marks.Element? {
        var best: (mark: Marks.Element, distance: Double)?
        for mark in marks {
            let at = place(mark), dx = at.x - point.x, dy = at.y - point.y
            let distance = dx * dx + dy * dy
            guard distance <= radius * radius, distance < best?.distance ?? .infinity else { continue }
            best = (mark, distance)
        }
        return best?.mark
    }
}

// MARK: - The pages

/// The overview's pages: the map, and the two lists that say the same in
/// words for VoiceOver and the largest text.
public enum NetworkOverviewPage: String, CaseIterable, Identifiable, Sendable {
    case map
    case lines
    case stations

    public var id: Self { self }

    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .map: language.text("Map", "地圖")
        case .lines: language.text("Lines", "路線")
        case .stations: language.text("Stations", "車站")
        }
    }
}

/// The two lists' rows.
public enum NetworkOverviewList {
    public struct LineRow: Identifiable, Equatable, Sendable {
        public let id: LineID
        public let name: String
        public let stopCount: Int
    }

    /// The stations whose name `search` keeps, by ID, without the depots.
    public static func stations(of map: MiniMap, matching search: ListSearch = ListSearch()) -> [MiniMap.StationMark] {
        map.stationMarks.filter { !$0.isDepot && search.matches([$0.name]) }
    }

    /// The lines with somewhere to show whose name `search` keeps, by ID.
    public static func lines(of map: MiniMap, matching search: ListSearch = ListSearch()) -> [LineRow] {
        map.lines.compactMap { line in
            let name = map.lineNames[line.id] ?? ""
            guard search.matches([name]) else { return nil }
            // A ring's first stop is drawn again at its end.
            let isRing = line.stops.count > 2 && line.stops.first == line.stops.last
            return LineRow(id: line.id, name: name, stopCount: line.stops.count - (isRing ? 1 : 0))
        }
    }
}

// MARK: - To a line's page and back

/// Decision 1947: the way from a line shown alone on the overview to its
/// page in the lines panel, and from that page to the overview.
public enum NetworkOverviewLineLink {
    /// Whether the overview, drawing `map`, has `line` to show: not one with
    /// fewer than two stops, nor before the map is worked out.
    public static func shows(_ line: LineID, on map: MiniMap?) -> Bool {
        map?.lineNames[line] != nil
    }

    public static func detailsTitle(in language: DisplayLanguage) -> String {
        language.text("Details", "詳情")
    }

    /// What VoiceOver says for it.
    public static func detailsLabel(line name: String, in language: DisplayLanguage) -> String {
        language.text("Details of \(name)", "\(name) 的詳情")
    }

    public static func overviewTitle(in language: DisplayLanguage) -> String {
        language.text("Show on Network Overview", "在路網全覽看這條線")
    }

    /// What VoiceOver says for it.
    public static func overviewLabel(line name: String, in language: DisplayLanguage) -> String {
        language.text("Show \(name) on the network overview", "在路網全覽看 \(name)")
    }
}

extension GameSession {
    /// Whether a line opens on its own page: not while a new line is picked
    /// or the tutorial leads, when the lines panel is one form
    /// (``linesPanelListsLinesFirst``). Reads none of the world, so the
    /// overview's map can ask it and not be drawn again every tick.
    public var opensLinePages: Bool {
        !isPickingLineStops && lineDraft.isEmpty && tutorial == nil
    }

    /// Opens `line`'s page from the overview; `false`, with nothing changed,
    /// when it has none to open.
    public func openLineFromOverview(_ line: LineID) -> Bool {
        guard opensLinePages, world.line(id: line) != nil else { return false }
        openLine(line)
        return true
    }
}

// MARK: - The stations' names

/// Which stations are named on the overview's map: as many as fit with no
/// name over another or over a station's dot.
public enum NetworkOverviewNames {
    public struct Label: Equatable, Sendable {
        public let id: StationID
        public let name: String
        /// The middle of its leading edge.
        public let point: ScreenPoint
    }

    /// With more stations in view than this none is named: the map is too
    /// far out to read them.
    public static let maximumStations = 80
    public static let fontSize = 11.0
    private static let gap = 6.0

    public static func labels(of stations: [MiniMap.StationMark], projection: NetworkOverviewProjection) -> [Label] {
        let view = projection.visibleRegion
        let shown = stations.filter {
            !$0.isDepot && (view.minX...view.maxX).contains($0.point.x) && (view.minY...view.maxY).contains($0.point.y)
        }
        guard shown.count <= maximumStations else { return [] }
        let dots = shown.map { projection.screenPoint(of: $0.point) }
        var taken: [WorldRegion] = []
        var labels: [Label] = []
        for (index, station) in shown.enumerated() {
            let at = ScreenPoint(x: dots[index].x + gap, y: dots[index].y)
            let box = WorldRegion(minX: at.x, minY: at.y - fontSize * 0.7, maxX: at.x + width(of: station.name), maxY: at.y + fontSize * 0.7)
            guard box.maxX <= projection.size.width, !taken.contains(where: { $0.intersects(box) }),
                  !dots.enumerated().contains(where: { other, dot in
                      other != index && (box.minX...box.maxX).contains(dot.x) && (box.minY...box.maxY).contains(dot.y)
                  })
            else { continue }
            taken.append(box)
            labels.append(Label(id: station.id, name: station.name, point: at))
        }
        return labels
    }

    /// About how wide `name` is drawn: a Han or kana character is a square,
    /// a Latin one some 0.6 of it.
    static func width(of name: String) -> Double {
        name.unicodeScalars.reduce(0) { $0 + ($1.value < 0x2E80 ? 0.62 : 1) * fontSize }
    }
}

// MARK: - The layers

/// The three of the 2D map's layers the overview shows, one at a time
/// (``MapLayerPreferences/setShows(_:_:)``). Its choice is its own, so
/// looking something up here changes nothing on the 2D map.
public enum NetworkOverviewLayers {
    /// Where the choice is kept.
    public static let storageKey = "networkOverviewLayer"
    public static let offered: [PopTravelMode] = [.population, .sectionFlow, .coverage]

    /// The layer of a stored choice, `nil` for none.
    public static func mode(stored: String) -> PopTravelMode? {
        PopTravelMode(rawValue: stored).flatMap { offered.contains($0) ? $0 : nil }
    }

    /// What to store after a press on `mode`'s button: it in place of
    /// another, or none when it was the one shown.
    public static func pressing(_ mode: PopTravelMode, stored: String) -> String {
        var layers = MapLayerPreferences(popTravelMode: self.mode(stored: stored))
        layers.setShows(mode, !layers.shows(mode))
        return layers.popTravelMode?.rawValue ?? ""
    }

    /// A button's short name.
    public static func title(of mode: PopTravelMode, in language: DisplayLanguage) -> String {
        switch mode {
        case .population: language.text("Population", "人口")
        case .sectionFlow: language.text("Ridership", "客流")
        case .coverage: language.text("Coverage", "服務範圍")
        default: mode.title(in: language)
        }
    }

    public static func symbolName(of mode: PopTravelMode) -> String {
        switch mode {
        case .population: "person.3.fill"
        case .sectionFlow: "arrow.left.arrow.right"
        case .coverage: "scope"
        default: "square.3.layers.3d"
        }
    }

    /// Decision 2238: gentler default opacity on the network overview so
    /// translucent area heatmaps never obliterate rivers, roads and towns
    /// underneath, while keeping the player's opacity slider up to 100 %.
    public static func defaultOpacity(for mode: PopTravelMode, compactWidth: Bool) -> Double {
        switch mode {
        case .population: 0.46
        case .coverage: 0.52
        case .sectionFlow: 1.0
        default: PopTravel.baseOpacity(for: mode, compactWidth: compactWidth)
        }
    }

    /// Decision 2238: whether `mode` fills ground cells and benefits from
    /// crisp waterways, arterial roads and backed place names drawn over it.
    public static func isAreaLayer(_ mode: PopTravelMode?) -> Bool {
        mode == .population || mode == .coverage
    }

    /// Decision 2238: closest metres per point allowed while `mode` shows.
    public static func closestMetresPerPoint(for mode: PopTravelMode?) -> Double {
        mode == .population
            ? NetworkOverviewProjection.areaLayerClosestMetresPerPoint
            : NetworkOverviewProjection.closestMetresPerPoint
    }
}

/// When a layer is worked out again: when the network changes, once a game
/// day as people move in, and for the passengers every six hours, as on the
/// 2D map. Not every tick. On a real-world map, the census population grid is
/// static, so clock ticks never rebuild it (decision 2238).
public struct NetworkOverviewLayerKey: Equatable, Sendable {
    public let mode: PopTravelMode?
    let map: MiniMapWorldKey?
    let window: Int64
    public let isReady: Bool

    /// Whether `mode` changes with the simulation clock on a map with or
    /// without a real-world `geoAnchor`.
    public static func refreshesWithClock(mode: PopTravelMode?, hasGeoAnchor: Bool) -> Bool {
        guard let mode else { return false }
        if mode == .population && hasGeoAnchor { return false }
        return true
    }

    public init(mode: PopTravelMode?, world: GameWorld, commandRevision: Int, hasPopulation: Bool) {
        self.mode = mode
        guard let mode else {
            map = nil
            window = 0
            isReady = false
            return
        }
        map = MiniMapWorldKey(world: world, commandRevision: commandRevision)
        let hours: Int64 = mode == .sectionFlow ? 6 : 24
        window = Self.refreshesWithClock(mode: mode, hasGeoAnchor: world.geoAnchor != nil)
            ? world.clock.now.seconds / (hours * GameTime.secondsPerHour)
            : 0
        isReady = mode == .sectionFlow ? world.keepsPassengerPlan : hasPopulation
    }
}

/// A layer's data, made by the types the 2D map's layers are.
public enum NetworkOverviewLayerData: Sendable {
    /// A real map's people.
    case population(PopulationHeatmap)
    /// A blank map's: its land's.
    case land([TravelDemandMap.Tile])
    case coverage(CityMap)
    case flow(NetworkOverviewFlow)

    /// `mode`'s data in `world`, off the main actor; `nil` when there is
    /// none or a newer build has taken over.
    @concurrent public static func build(
        mode: PopTravelMode, world: GameWorld, population: PopulationGrid?
    ) async -> NetworkOverviewLayerData? {
        guard !Task.isCancelled else { return nil }
        let data: NetworkOverviewLayerData?
        switch mode {
        case .population:
            if world.geoAnchor == nil {
                data = .land(LandMap.tiles(of: world.land))
            } else if let population, let frame = RealWorldFrame(world: world) {
                data = .population(PopulationHeatmap(grid: population, frame: frame))
            } else {
                data = nil
            }
        case .coverage:
            data = .coverage(CityMap(world: world))
        case .sectionFlow:
            data = .flow(NetworkOverviewFlow(flow: SectionFlow(world: world), world: world))
        default:
            data = nil
        }
        return Task.isCancelled ? nil : data
    }
}

/// The passenger load layer (``SectionFlow``) on the overview's track: each
/// section's stretches along its edges as ``NetworkOverviewTrack`` draws
/// them.
public struct NetworkOverviewFlow: Equatable, Sendable {
    /// One stretch to draw, moved to the left of the way it is ridden, so
    /// the two ways of a track lie side by side.
    public struct Stroke: Equatable, Sendable {
        public let from: ScreenPoint
        public let to: ScreenPoint
        public let color: PopTravel.RGB
        public let width: Double
    }

    public let flow: SectionFlow
    /// Of each of the flow's sections, the way it is ridden.
    let segments: [[MiniMap.Segment]]

    public init(flow: SectionFlow, world: GameWorld) {
        self.flow = flow
        var lines: [TrackEdgeID: [MiniMap.WorldPoint]] = [:]
        segments = flow.sections.map { section in
            section.pieces.flatMap { piece -> [MiniMap.Segment] in
                if lines[piece.edge] == nil {
                    lines[piece.edge] = world.network.edge(piece.edge).map { NetworkOverviewTrack.line(of: $0, in: world.network) } ?? []
                }
                let part = Self.part(of: lines[piece.edge] ?? [], from: Double(piece.start), to: Double(piece.end))
                let ridden = zip(part, part.dropFirst()).map { MiniMap.Segment(from: $0, to: $1) }
                return piece.forward ? ridden : ridden.reversed().map { MiniMap.Segment(from: $0.to, to: $0.from) }
            }
        }
    }

    /// `line` from `start` to `end`, in world units along it.
    static func part(of line: [MiniMap.WorldPoint], from start: Double, to end: Double) -> [MiniMap.WorldPoint] {
        var part: [MiniMap.WorldPoint] = []
        var gone = 0.0
        for (a, b) in zip(line, line.dropFirst()) {
            let length = hypot(b.x - a.x, b.y - a.y)
            let first = max(start, gone), last = min(end, gone + length)
            if length > 0, first < last {
                func point(_ distance: Double) -> MiniMap.WorldPoint {
                    let share = (distance - gone) / length
                    return MiniMap.WorldPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
                }
                if part.isEmpty { part.append(point(first)) }
                part.append(point(last))
            }
            gone += length
        }
        return part
    }

    /// The strokes in view in `hour`, the busiest last, on top. As thick as
    /// the 2D map draws them far out.
    public func strokes(at hour: Int, projection: NetworkOverviewProjection) -> [Stroke] {
        let view = projection.visibleRegion
        var strokes: [Stroke] = []
        for stroke in flow.strokes(at: hour) {
            let width = max(1.5, stroke.width * 0.6)
            for segment in segments[stroke.section] {
                let bounds = WorldRegion(minX: min(segment.from.x, segment.to.x), minY: min(segment.from.y, segment.to.y),
                                         maxX: max(segment.from.x, segment.to.x), maxY: max(segment.from.y, segment.to.y))
                guard bounds.intersects(view) else { continue }
                let from = projection.screenPoint(of: segment.from), to = projection.screenPoint(of: segment.to)
                let dx = to.x - from.x, dy = to.y - from.y, length = (dx * dx + dy * dy).squareRoot()
                guard length > 0 else { continue }
                // Left of east is north, and up the screen.
                let left = (x: dy / length * width / 2, y: -dx / length * width / 2)
                strokes.append(Stroke(from: ScreenPoint(x: from.x + left.x, y: from.y + left.y),
                                      to: ScreenPoint(x: to.x + left.x, y: to.y + left.y),
                                      color: stroke.color, width: width))
            }
        }
        return strokes
    }
}

extension Map3DCamera {
    /// How far down the 3D map a place flown to stands while the half sheet
    /// of the overview covers the lower half: clear of the sheet, with room
    /// for a station's tag under it.
    static let overviewShare: Float = 1.0 / 3

    /// This camera moved so that what it looks at stands over the half
    /// sheet instead of behind it; the same tilt, heading and distance.
    /// Itself where the view that far up shows no ground near.
    public func clearOfOverviewSheet() -> Map3DCamera {
        let ray = ray(throughX: viewport.width / 2, y: viewport.height * Self.overviewShare)
        guard ray.direction.y < 0 else { return self }
        let seen = ray.point(at: (target.y - ray.origin.y) / ray.direction.y)
        let shift = seen - target
        guard (shift.x * shift.x + shift.z * shift.z).squareRoot() <= distance * 2 else { return self }
        var moved = self
        moved.target = Map3DPoint(target.x - shift.x, target.y, target.z - shift.z)
        return moved
    }
}

// MARK: - Layout and static-canvas caching invariants (decision 2238)

/// Decision 2238: compact-height layout policy for the network overview panel
/// so iPhone landscape cards keep at least 65–70 % of their height open for
/// the map canvas instead of letting top bars, a two-row legend and a wrapped
/// credit strip squeeze it into a narrow slit.
public enum NetworkOverviewLayout {
    /// Canvas heights below this threshold (e.g. landscape phone side panel or
    /// half-height portrait sheet) switch to single-row compact overlays.
    public static let compactCanvasHeightThreshold = 360.0
    /// Nominal compact navigation bar height in points on landscape phones.
    public static let compactNavigationBarHeight = 44.0
    /// Nominal height of the compact single-row horizontal layer strip
    /// (button visual height 34 pt + 2 pt vertical padding above and below).
    public static let compactLayerRowHeight = 38.0
    /// Nominal height of the single-line bottom attribution strip.
    public static let compactCreditHeight = 18.0
    /// Nominal height of the single-row folded legend pill in compact mode.
    public static let compactFoldedLegendHeight = 36.0

    /// True when the measured map canvas height is short enough that compact
    /// single-row overlays are needed to protect visible map area.
    public static func isCompactCanvasHeight(_ height: Double) -> Bool {
        height.isFinite && height > 0 && height < compactCanvasHeightThreshold
    }

    /// True when either the environment reports compact vertical size class
    /// (landscape phone) or the measured canvas height falls under
    /// ``compactCanvasHeightThreshold``.
    public static func usesCompactChrome(canvasHeight: Double, isCompactVerticalSizeClass: Bool) -> Bool {
        isCompactVerticalSizeClass || isCompactCanvasHeight(canvasHeight)
    }

    /// Vertical padding around the top layer button strip, in points.
    public static func layerRowVerticalPadding(compact: Bool) -> Double {
        compact ? 2.0 : 6.0
    }

    /// Maximum height allowed for an expanded legend card inside the overview
    /// canvas so it stays clear of the top edge and the single-line credit.
    public static func legendMaxHeight(canvasHeight: Double, showsCredit: Bool, compact: Bool) -> Double {
        let creditReserve = showsCredit ? (compact ? 22.0 : 28.0) : (compact ? 8.0 : 16.0)
        return max(44.0, canvasHeight - creditReserve)
    }

    /// Share of a panel of `panelHeight` points allocated to the map canvas
    /// itself (excluding the top navigation bar and layer row).
    public static func mapCanvasHeightShare(panelHeight: Double, compact: Bool) -> Double {
        guard panelHeight.isFinite, panelHeight > 0 else { return 0 }
        let topChrome = compact
            ? compactNavigationBarHeight + compactLayerRowHeight
            : compactNavigationBarHeight + 56.0
        return max(0, (panelHeight - topChrome) / panelHeight)
    }

    /// Share of a panel of `panelHeight` points whose map canvas stays clear of
    /// the top chrome and the single-line bottom credit strip.
    public static func unobstructedCanvasShare(panelHeight: Double, showsCredit: Bool, compact: Bool) -> Double {
        guard panelHeight.isFinite, panelHeight > 0 else { return 0 }
        let topChrome = compact
            ? compactNavigationBarHeight + compactLayerRowHeight
            : compactNavigationBarHeight + 56.0
        let bottomChrome = showsCredit ? compactCreditHeight : 0
        return max(0, (panelHeight - topChrome - bottomChrome) / panelHeight)
    }
}

/// Decision 2238: O(1) equality key for ``NetworkOverviewCanvas`` (the static
/// ground, backdrop, area heatmap, tracks, lines, stations and names).
/// Deliberately excludes live train positions, simulation clock ticks, 3D
/// camera poses and station selection rings so none of those high-frequency
/// updates can invalidate or redraw the cached map canvas.
public struct NetworkOverviewCanvasKey: Equatable, Sendable {
    public let projection: NetworkOverviewProjection
    public let networkVersion: Int
    public let backdropVersion: Int
    public let layerVersion: Int
    /// Normalized to `-1` unless the section-flow layer is shown, so hourly
    /// playback changes never invalidate static layers.
    public let flowHour: Int
    /// Quantized to whole percent (10…100) to ignore sub-percent float noise.
    public let opacityPercent: Int
    public let focus: LineID?
    public let lineColours: [LineID: Int]
    public let outlinesLines: Bool
    public let quietsBackdrop: Bool
    public let strengthensCoast: Bool
    public let hasAreaOverlay: Bool
    public let language: DisplayLanguage
    public let isDark: Bool

    public init(
        projection: NetworkOverviewProjection,
        networkVersion: Int,
        backdropVersion: Int,
        layerVersion: Int,
        mode: PopTravelMode?,
        hour: Int,
        opacity: Double,
        focus: LineID?,
        lineColours: [LineID: Int],
        outlinesLines: Bool,
        quietsBackdrop: Bool,
        strengthensCoast: Bool,
        hasAreaOverlay: Bool,
        language: DisplayLanguage,
        isDark: Bool
    ) {
        self.projection = projection
        self.networkVersion = networkVersion
        self.backdropVersion = backdropVersion
        self.layerVersion = layerVersion
        self.flowHour = mode == .sectionFlow ? hour : -1
        self.opacityPercent = opacity.isFinite ? Int((opacity * 100).rounded()) : 100
        self.focus = focus
        self.lineColours = lineColours
        self.outlinesLines = outlinesLines
        self.quietsBackdrop = quietsBackdrop
        self.strengthensCoast = strengthensCoast
        self.hasAreaOverlay = hasAreaOverlay
        self.language = language
        self.isDark = isDark
    }
}
