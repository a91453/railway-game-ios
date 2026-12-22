import Foundation
import GameCore

// The whole map, small, in a corner of the game screen (ARCHITECTURE
// decision 116): the track and the lines over a plain ground, with a frame
// round what the map view shows; a tap moves the map there. OpenTTD has a "map of the world"
// window; the references have none (the web maps zoom out instead). What it
// draws is read from the world when the network or the lines change, and
// the frame from the camera; nothing is stored.

/// What the small map draws: straight lines between the ends of each
/// stretch of track (curves are lost at that size), each line as straight
/// lines through its stops in order (a ring back to its first), and the
/// stations.
public struct MiniMap: Equatable, Sendable {
    /// One straight line, in world units.
    public struct Segment: Equatable, Sendable {
        public let from: WorldPoint
        public let to: WorldPoint

        public init(from: WorldPoint, to: WorldPoint) {
            self.from = from
            self.to = to
        }
    }

    /// A service line through its stops.
    public struct Line: Equatable, Sendable {
        public let id: LineID
        /// The player's colour, `nil` for the line's own (``LineColor``).
        public let color: LineColor?
        public let stops: [WorldPoint]

        public init(id: LineID, color: LineColor?, stops: [WorldPoint]) {
            self.id = id
            self.color = color
            self.stops = stops
        }
    }

    /// A point in world units, x east and y south.
    public struct WorldPoint: Hashable, Sendable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// Decision 1847: a station with what a tap on it, or a list of the
    /// stations, needs to name it.
    public struct StationMark: Identifiable, Equatable, Sendable {
        public let id: StationID
        public let name: String
        public let point: WorldPoint
        /// Whether it is a depot, which is drawn but is no place to pick.
        public let isDepot: Bool

        public init(id: StationID, name: String, point: WorldPoint, isDepot: Bool = false) {
            self.id = id
            self.name = name
            self.point = point
            self.isDepot = isDepot
        }
    }

    /// The part of the world the small map shows: the whole map.
    public let region: WorldRegion
    /// Every stretch of track, by edge ID.
    public let track: [Segment]
    /// The lines with two stops or more, by ID.
    public let lines: [Line]
    /// Decision 1847: the stations with their IDs and names, by ID. No
    /// train is ever here: this map is worked out again only when the
    /// network changes, and what moves is ``NetworkOverviewTrains``.
    public let stationMarks: [StationMark]
    /// Where the stations stand, by ID.
    public let stations: [WorldPoint]
    /// Decision 1751: every line's own colour (the player's, or the app's
    /// pick from its ID), those with fewer than two stops too, so the
    /// colour-blind-safe palette gives each line the colour the big map does
    /// (``lineColours(palette:)``).
    public let ownColours: [LineID: Int]
    /// Decision 1775: the name of each line drawn on the small map (those
    /// with two stops or more), for VoiceOver jump actions.
    public let lineNames: [LineID: String]

    public init(
        region: WorldRegion, track: [Segment] = [], lines: [Line] = [], stationMarks: [StationMark] = [], ownColours: [LineID: Int]? = nil, lineNames: [LineID: String] = [:]
    ) {
        self.region = region
        self.track = track
        self.lines = lines
        self.stationMarks = stationMarks
        stations = stationMarks.map(\.point)
        self.ownColours = ownColours ?? Dictionary(
            lines.map { ($0.id, $0.color?.rgb ?? LineBadge.automaticColor(of: $0.id)) }, uniquingKeysWith: { first, _ in first }
        )
        self.lineNames = lineNames
    }

    /// Decision 1751: the colour each line is drawn in with `palette`, as
    /// on the big map: in the colour-blind-safe one no two lines in one
    /// safe colour while eight are free (``LinePalette/distinctSafeColors(byLine:)``);
    /// none in the standard one, whose lines keep their own.
    public func lineColours(palette: LinePalette) -> [LineID: Int] {
        palette == .colourBlindSafe ? palette.distinctSafeColors(byLine: ownColours) : [:]
    }

    /// Each of `world`'s lines' own colour, by line.
    static func ownColours(of world: GameWorld) -> [LineID: Int] {
        Dictionary(world.lines.map { ($0.id, $0.color?.rgb ?? LineBadge.automaticColor(of: $0.id)) }, uniquingKeysWith: { first, _ in first })
    }

    /// What `world` shows on its small map.
    public init(world: GameWorld) {
        let network = world.network
        var positions: [TrackNodeID: WorldPoint] = [:]
        for node in network.nodes {
            positions[node.id] = WorldPoint(x: Double(node.position.x), y: Double(node.position.y))
        }
        let track = network.edges.compactMap { edge -> Segment? in
            guard let from = positions[edge.from], let to = positions[edge.to] else { return nil }
            return Segment(from: from, to: to)
        }
        var lineNames: [LineID: String] = [:]
        let lines = world.lines.compactMap { line -> Line? in
            var stops = line.stops.compactMap { world.station(id: $0).map(Self.point) }
            guard stops.count > 1 else { return nil }
            // A ring runs on from its last stop to its first (decision 49).
            if line.isRing, let first = stops.first { stops.append(first) }
            lineNames[line.id] = line.name
            return Line(id: line.id, color: line.color, stops: stops)
        }
        self.init(
            // Decision 160: a map bought tile by tile shows the tiles owned.
            region: WorldRegion.owned(in: world) ?? WorldRegion(bounds: world.bounds),
            track: track,
            lines: lines,
            stationMarks: world.stations.map(Self.mark),
            ownColours: Self.ownColours(of: world),
            lineNames: lineNames
        )
    }

    /// Decision 1662: builds a ``MiniMap`` snapshot off the main actor with
    /// structured task cancellation so rapid edits or screen dismissal discard
    /// obsolete builds before overwriting state.
    @concurrent public static func build(world: GameWorld) async -> MiniMap? {
        guard !Task.isCancelled else { return nil }
        let network = world.network
        var positions: [TrackNodeID: WorldPoint] = [:]
        positions.reserveCapacity(network.nodes.count)
        for node in network.nodes {
            if Task.isCancelled { return nil }
            positions[node.id] = WorldPoint(x: Double(node.position.x), y: Double(node.position.y))
        }
        var track: [Segment] = []
        track.reserveCapacity(network.edges.count)
        for edge in network.edges {
            if Task.isCancelled { return nil }
            guard let from = positions[edge.from], let to = positions[edge.to] else { continue }
            track.append(Segment(from: from, to: to))
        }
        var lines: [Line] = []
        lines.reserveCapacity(world.lines.count)
        var lineNames: [LineID: String] = [:]
        lineNames.reserveCapacity(world.lines.count)
        for line in world.lines {
            if Task.isCancelled { return nil }
            var stops = line.stops.compactMap { world.station(id: $0).map(Self.point) }
            guard stops.count > 1 else { continue }
            // A ring runs on from its last stop to its first (decision 49).
            if line.isRing, let first = stops.first { stops.append(first) }
            lineNames[line.id] = line.name
            lines.append(Line(id: line.id, color: line.color, stops: stops))
        }
        guard !Task.isCancelled else { return nil }
        let stationMarks = world.stations.map(Self.mark)
        guard !Task.isCancelled else { return nil }
        return MiniMap(
            region: WorldRegion.owned(in: world) ?? WorldRegion(bounds: world.bounds),
            track: track,
            lines: lines,
            stationMarks: stationMarks,
            ownColours: ownColours(of: world),
            lineNames: lineNames
        )
    }

    private static func mark(_ station: Station) -> StationMark {
        StationMark(id: station.id, name: station.name, point: point(station), isDepot: station.isDepot)
    }

    private static func point(_ station: Station) -> WorldPoint {
        WorldPoint(x: Double(station.location.x), y: Double(station.location.y))
    }

    /// The size the small map takes for `region`: its longer side
    /// `longestSide`, its shorter side in proportion but at least
    /// ``shortestSide`` (a long, thin map, as Taiwan, stays wide enough
    /// to tap).
    public static func size(of region: WorldRegion, longestSide: Double) -> ScreenSize {
        let width = max(region.width, 1), height = max(region.height, 1)
        if width >= height {
            return ScreenSize(width: longestSide, height: max(shortestSide, longestSide * height / width))
        }
        return ScreenSize(width: max(shortestSide, longestSide * width / height), height: longestSide)
    }

    /// The narrowest side of the small map, in points.
    public static let shortestSide = 44.0

    /// Whether the small map has any track or station to draw.
    public var hasContent: Bool {
        !track.isEmpty || !stations.isEmpty
    }

    /// Whether the small map is shown beside a map view showing
    /// `visible`: not while it has nothing to draw (no track and no
    /// station, as a new real-world game), nor while the view already
    /// shows the whole of it, when it was an empty frame with nothing to
    /// jump to (IPHLAND: a frame on the right of a new game at Nan'ao).
    public func isShown(beside visible: WorldRegion) -> Bool {
        guard hasContent else { return false }
        let coversAll = visible.minX <= region.minX && visible.minY <= region.minY
            && visible.maxX >= region.maxX && visible.maxY >= region.maxY
        return !coversAll
    }
}

/// Where the world lies on the small map: the whole of ``MiniMap/region``
/// fitted into `size`, centred along the side it does not fill.
public struct MiniMapProjection: Equatable, Sendable {
    public let region: WorldRegion
    public let size: ScreenSize
    /// Points per world unit.
    public let scale: Double
    /// Where the region's top-left corner lies, in points.
    public let origin: ScreenPoint

    public init(region: WorldRegion, size: ScreenSize) {
        self.region = region
        self.size = size
        let width = max(region.width, 1), height = max(region.height, 1)
        scale = min(size.width / width, size.height / height)
        origin = ScreenPoint(x: (size.width - width * scale) / 2, y: (size.height - height * scale) / 2)
    }

    /// Where `point` lies on the small map.
    public func screenPoint(of point: MiniMap.WorldPoint) -> ScreenPoint {
        ScreenPoint(x: origin.x + (point.x - region.minX) * scale, y: origin.y + (point.y - region.minY) * scale)
    }

    /// The world point under `point` of the small map, kept within the
    /// region: a tap beside the map goes to its nearest edge.
    public func worldPoint(at point: ScreenPoint) -> MiniMap.WorldPoint {
        guard point.x.isFinite, point.y.isFinite, scale.isFinite, scale > 0 else {
            return MiniMap.WorldPoint(
                x: (region.minX + region.maxX) / 2,
                y: (region.minY + region.maxY) / 2
            )
        }
        let x = region.minX + (point.x - origin.x) / scale
        let y = region.minY + (point.y - origin.y) / scale
        return MiniMap.WorldPoint(x: min(max(x, region.minX), region.maxX), y: min(max(y, region.minY), region.maxY))
    }

    /// The frame of `visible` (the map view's ``PlanCamera/visibleRegion``)
    /// on the small map, as its corners, cut to the small map; `nil` when
    /// none of it lies on the map.
    public func frame(of visible: WorldRegion) -> (topLeft: ScreenPoint, bottomRight: ScreenPoint)? {
        let minX = max(visible.minX, region.minX), minY = max(visible.minY, region.minY)
        let maxX = min(visible.maxX, region.maxX), maxY = min(visible.maxY, region.maxY)
        guard minX < maxX, minY < maxY else { return nil }
        return (screenPoint(of: .init(x: minX, y: minY)), screenPoint(of: .init(x: maxX, y: maxY)))
    }

    /// Decision 1648 (`YEO-2`): the 3D camera's position dot and live
    /// field-of-view fan projected onto this small map and clipped cleanly to
    /// the small map's bounds. Returns `nil` for non-finite or degenerate input.
    public func cameraCone(
        at position: MiniMap.WorldPoint,
        heading: Double,
        horizontalFieldOfView: Double,
        viewRadiusWorld: Double,
        arcSegments: Int = MiniMapCameraCone.defaultArcSegments
    ) -> MiniMapCameraCone? {
        guard position.x.isFinite, position.y.isFinite,
              heading.isFinite,
              horizontalFieldOfView.isFinite, horizontalFieldOfView > 0,
              viewRadiusWorld.isFinite, viewRadiusWorld >= 0,
              size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0,
              scale.isFinite, scale > 0
        else { return nil }

        let clampedWorldX = min(max(position.x, region.minX), region.maxX)
        let clampedWorldY = min(max(position.y, region.minY), region.maxY)
        let isApexClamped = clampedWorldX != position.x || clampedWorldY != position.y
        let rawApex = screenPoint(of: MiniMap.WorldPoint(x: clampedWorldX, y: clampedWorldY))
        guard rawApex.x.isFinite, rawApex.y.isFinite else { return nil }
        let apex = ScreenPoint(
            x: min(max(rawApex.x, 0), size.width),
            y: min(max(rawApex.y, 0), size.height)
        )

        let bounds = MiniMapCameraCone.radiusBounds(for: size)
        let rawRadius = viewRadiusWorld * scale
        guard rawRadius.isFinite, bounds.upperBound > 0 else { return nil }
        let radius = min(max(rawRadius, bounds.lowerBound), bounds.upperBound)

        let fov = min(max(horizontalFieldOfView, MiniMapCameraCone.minimumFieldOfView), MiniMapCameraCone.maximumFieldOfView)
        let normalizedHeading = MiniMapCameraCone.normalizeHeading(heading)
        let segments = max(2, arcSegments)
        let halfFov = fov / 2

        var unclippedArc: [ScreenPoint] = []
        var clippedArc: [ScreenPoint] = []
        unclippedArc.reserveCapacity(segments + 1)
        clippedArc.reserveCapacity(segments + 1)

        for index in 0...segments {
            let fraction = Double(index) / Double(segments)
            let angle = normalizedHeading - halfFov + fov * fraction
            // World/minimap coordinates have +x east (right) and +y south (down);
            // heading 0 faces north (0, -1) and increases clockwise (+π/2 = east).
            let dx = sin(angle)
            let dy = -cos(angle)
            unclippedArc.append(ScreenPoint(x: apex.x + radius * dx, y: apex.y + radius * dy))
            let reach = Self.rayDistanceToBounds(from: apex, dx: dx, dy: dy, maxDistance: radius, size: size)
            clippedArc.append(ScreenPoint(
                x: min(max(apex.x + reach * dx, 0), size.width),
                y: min(max(apex.y + reach * dy, 0), size.height)
            ))
        }

        var rawPolygon: [ScreenPoint] = []
        rawPolygon.reserveCapacity(unclippedArc.count + 1)
        rawPolygon.append(apex)
        rawPolygon.append(contentsOf: unclippedArc)
        let polygon = Self.clipPolygon(rawPolygon, to: size)

        return MiniMapCameraCone(
            apex: apex,
            arcPoints: clippedArc,
            polygon: polygon,
            heading: normalizedHeading,
            fieldOfView: fov,
            radius: radius,
            isApexClamped: isApexClamped
        )
    }

    /// Decision 1648 (`YEO-2`): projects a 3D camera pose onto this small map.
    public func cameraCone(
        for pose: MiniMapCameraPose,
        arcSegments: Int = MiniMapCameraCone.defaultArcSegments
    ) -> MiniMapCameraCone? {
        cameraCone(
            at: pose.position,
            heading: pose.heading,
            horizontalFieldOfView: pose.horizontalFieldOfView,
            viewRadiusWorld: pose.viewRadiusWorld,
            arcSegments: arcSegments
        )
    }

    /// Distance from `apex` (inside `0...size.width × 0...size.height`) along unit
    /// ray `(dx, dy)` before hitting the minimap boundary, capped at `maxDistance`.
    private static func rayDistanceToBounds(
        from apex: ScreenPoint,
        dx: Double,
        dy: Double,
        maxDistance: Double,
        size: ScreenSize
    ) -> Double {
        var reach = maxDistance
        if dx > 1e-12 {
            reach = min(reach, (size.width - apex.x) / dx)
        } else if dx < -1e-12 {
            reach = min(reach, -apex.x / dx)
        }
        if dy > 1e-12 {
            reach = min(reach, (size.height - apex.y) / dy)
        } else if dy < -1e-12 {
            reach = min(reach, -apex.y / dy)
        }
        return max(0, reach)
    }

    /// Sutherland-Hodgman polygon clip against `0...size.width × 0...size.height`.
    private static func clipPolygon(_ vertices: [ScreenPoint], to size: ScreenSize) -> [ScreenPoint] {
        func clip(
            _ input: [ScreenPoint],
            isInside: (ScreenPoint) -> Bool,
            intersect: (ScreenPoint, ScreenPoint) -> ScreenPoint
        ) -> [ScreenPoint] {
            guard var previous = input.last else { return [] }
            var output: [ScreenPoint] = []
            output.reserveCapacity(input.count + 2)
            var previousInside = isInside(previous)
            for current in input {
                let currentInside = isInside(current)
                if currentInside {
                    if !previousInside {
                        output.append(intersect(previous, current))
                    }
                    output.append(current)
                } else if previousInside {
                    output.append(intersect(previous, current))
                }
                previous = current
                previousInside = currentInside
            }
            return output
        }

        func intersectX(_ edgeX: Double) -> (ScreenPoint, ScreenPoint) -> ScreenPoint {
            { a, b in
                let denom = b.x - a.x
                guard abs(denom) > 1e-12 else { return ScreenPoint(x: edgeX, y: a.y) }
                let t = min(max((edgeX - a.x) / denom, 0), 1)
                return ScreenPoint(x: edgeX, y: a.y + (b.y - a.y) * t)
            }
        }

        func intersectY(_ edgeY: Double) -> (ScreenPoint, ScreenPoint) -> ScreenPoint {
            { a, b in
                let denom = b.y - a.y
                guard abs(denom) > 1e-12 else { return ScreenPoint(x: a.x, y: edgeY) }
                let t = min(max((edgeY - a.y) / denom, 0), 1)
                return ScreenPoint(x: a.x + (b.x - a.x) * t, y: edgeY)
            }
        }

        var result = vertices
        result = clip(result, isInside: { $0.x >= 0 }, intersect: intersectX(0))
        result = clip(result, isInside: { $0.x <= size.width }, intersect: intersectX(size.width))
        result = clip(result, isInside: { $0.y >= 0 }, intersect: intersectY(0))
        result = clip(result, isInside: { $0.y <= size.height }, intersect: intersectY(size.height))
        return result
    }
}

/// Decision 1648 (`YEO-2`): the 3D camera's world-space pose distilled for the
/// 2D corner minimap's live field-of-view cone.
public struct MiniMapCameraPose: Equatable, Sendable {
    /// The 3D camera's ground focus point, in world units.
    public let position: MiniMap.WorldPoint
    /// Horizontal azimuth in radians clockwise from north (`0` = north, `π/2` = east).
    public let heading: Double
    /// Horizontal field of view in radians.
    public let horizontalFieldOfView: Double
    /// Approximate forward sight span on the ground, in world units.
    public let viewRadiusWorld: Double

    public init(
        position: MiniMap.WorldPoint,
        heading: Double,
        horizontalFieldOfView: Double,
        viewRadiusWorld: Double
    ) {
        self.position = position
        self.heading = heading
        self.horizontalFieldOfView = horizontalFieldOfView
        self.viewRadiusWorld = viewRadiusWorld
    }

    /// Extracts a minimap camera pose from a live ``Map3DCamera`` relative to
    /// scene origin `(originX, originY)`. Returns `nil` when any coordinate,
    /// angle or distance is non-finite or degenerate.
    public init?(camera: Map3DCamera, originX: Double, originY: Double) {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let worldPos = (
            x: originX + Double(camera.target.x) * metre,
            y: originY + Double(camera.target.z) * metre
        )
        let vFov = Double(camera.fieldOfViewTall)
        let distance = Double(camera.distance)
        guard worldPos.x.isFinite, worldPos.y.isFinite,
              camera.heading.isFinite,
              distance.isFinite, distance > 0,
              vFov.isFinite, vFov > 0, vFov < .pi
        else { return nil }

        let width = max(Double(camera.viewport.width.isFinite ? camera.viewport.width : 1), 1)
        let height = max(Double(camera.viewport.height.isFinite ? camera.viewport.height : 1), 1)
        let aspect = width / height
        let hFov = 2 * atan(tan(vFov / 2) * aspect)
        guard hFov.isFinite, hFov > 0 else { return nil }

        let rawTilt = camera.tilt.isFinite ? Double(camera.tilt) : 0
        let effectiveTilt = min(max(rawTilt, 0), 65.0 * .pi / 180.0)
        let halfV = min(max(vFov / 2, 0.05), 60.0 * .pi / 180.0)
        let topAngle = min(effectiveTilt + halfV, 78.0 * .pi / 180.0)
        let groundSpanMetres = 2 * distance * sin(topAngle - effectiveTilt) / cos(topAngle)
        guard groundSpanMetres.isFinite, groundSpanMetres >= 0 else { return nil }

        self.position = MiniMap.WorldPoint(x: worldPos.x, y: worldPos.y)
        self.heading = MiniMapCameraCone.normalizeHeading(Double(camera.heading))
        self.horizontalFieldOfView = hFov
        self.viewRadiusWorld = groundSpanMetres * metre
    }

    /// Extracts a minimap camera pose from a live ``Map3DCamera`` in `scene`.
    /// Returns `nil` when any camera coordinate, angle or distance is non-finite
    /// or degenerate.
    public init?(camera: Map3DCamera, in scene: Map3DScene) {
        self.init(camera: camera, originX: scene.originX, originY: scene.originY)
    }
}

/// Decision 1662: O(1), allocation-free key capturing world changes that affect
/// ``MiniMap`` without copying or deep-comparing ``RailwayNetwork`` on every
/// simulation tick. Decision 1847: it never reads the clock or a train, or
/// the map would be built again every tick.
public struct MiniMapWorldKey: Equatable, Hashable, Sendable {
    public let commandRevision: Int
    public let bounds: WorldBounds
    public let ownedTileCount: Int
    public let lastOwnedTile: MapTile?
    public let nodeCount: Int
    public let lastNodeID: TrackNodeID?
    public let edgeCount: Int
    public let lastEdgeID: TrackEdgeID?
    public let stationCount: Int
    public let lastStationID: StationID?
    public let lineCount: Int
    public let lastLineID: LineID?

    public init(world: GameWorld, commandRevision: Int) {
        self.commandRevision = commandRevision
        bounds = world.bounds
        ownedTileCount = world.mapExpansion?.owned.count ?? 0
        lastOwnedTile = world.mapExpansion?.owned.last
        nodeCount = world.network.nodes.count
        lastNodeID = world.network.nodes.last?.id
        edgeCount = world.network.edges.count
        lastEdgeID = world.network.edges.last?.id
        stationCount = world.stations.count
        lastStationID = world.stations.last?.id
        lineCount = world.lines.count
        lastLineID = world.lines.last?.id
    }
}

/// Decision 1662: pure-value time-and-delta throttle for mirroring the 3D
/// camera into ``MiniMapCameraPose``. Suppresses updates while the minimap is
/// inactive (hidden or collapsed), records the latest camera/origin without
/// retaining ``Map3DScene``, and immediately syncs the latest pose upon
/// activation.
public struct MiniMapCameraPoseTracker: Sendable {
    /// Minimum time between published poses during continuous camera motion (~30 Hz).
    public static let defaultMinimumIntervalSeconds = 1.0 / 30.0
    /// Minimum horizontal ground movement in metres before publishing a new pose.
    public static let defaultMinimumMoveMetres: Float = 1.0
    /// Minimum camera heading change in radians before publishing a new pose (~0.5°).
    public static let defaultMinimumHeadingDeltaRadians: Float = 0.009
    /// Minimum camera tilt change in radians before publishing a new pose (~0.5°).
    public static let defaultMinimumTiltDeltaRadians: Float = 0.009
    /// Minimum relative camera distance change before publishing a new pose (1%).
    public static let defaultMinimumDistanceRelativeDelta: Float = 0.01
    /// Minimum absolute camera distance change in metres before publishing a new pose.
    public static let defaultMinimumDistanceMetres: Float = 1.0

    /// Lightweight camera snapshot paired with the scene's world origin.
    public struct Sample: Equatable, Sendable {
        public let camera: Map3DCamera
        public let originX: Double
        public let originY: Double

        public init(camera: Map3DCamera, originX: Double, originY: Double) {
            self.camera = camera
            self.originX = originX
            self.originY = originY
        }

        public init(camera: Map3DCamera, in scene: Map3DScene) {
            self.init(camera: camera, originX: scene.originX, originY: scene.originY)
        }
    }

    public let minimumIntervalSeconds: Double
    public let minimumMoveMetres: Float
    public let minimumHeadingDeltaRadians: Float
    public let minimumTiltDeltaRadians: Float
    public let minimumDistanceRelativeDelta: Float
    public let minimumDistanceMetres: Float

    /// Most recently published pose (updated only while active and when
    /// throttling permits).
    public private(set) var currentPose: MiniMapCameraPose?
    /// Whether the minimap is currently visible and expanded.
    public private(set) var isActive: Bool

    private var lastPublished: Sample?
    private var lastPublishedTime: Double?
    private var latestSample: Sample?

    public init(
        isActive: Bool = false,
        minimumIntervalSeconds: Double = defaultMinimumIntervalSeconds,
        minimumMoveMetres: Float = defaultMinimumMoveMetres,
        minimumHeadingDeltaRadians: Float = defaultMinimumHeadingDeltaRadians,
        minimumTiltDeltaRadians: Float = defaultMinimumTiltDeltaRadians,
        minimumDistanceRelativeDelta: Float = defaultMinimumDistanceRelativeDelta,
        minimumDistanceMetres: Float = defaultMinimumDistanceMetres
    ) {
        self.isActive = isActive
        self.minimumIntervalSeconds = minimumIntervalSeconds
        self.minimumMoveMetres = minimumMoveMetres
        self.minimumHeadingDeltaRadians = minimumHeadingDeltaRadians
        self.minimumTiltDeltaRadians = minimumTiltDeltaRadians
        self.minimumDistanceRelativeDelta = minimumDistanceRelativeDelta
        self.minimumDistanceMetres = minimumDistanceMetres
    }

    /// Clears cached pose and throttle timestamps while preserving `isActive`.
    public mutating func reset() {
        currentPose = nil
        lastPublished = nil
        lastPublishedTime = nil
        latestSample = nil
    }

    /// Pure-value delta gate determining whether `to` differs enough from
    /// `from` (in origin, viewport/FOV, position, heading, distance, or tilt)
    /// to justify recomputing and redrawing the minimap FOV cone.
    public func hasMeaningfulDelta(from: Sample, to: Sample) -> Bool {
        if from.originX != to.originX || from.originY != to.originY {
            return true
        }
        if from.camera.fieldOfViewTall != to.camera.fieldOfViewTall
            || from.camera.viewport.width != to.camera.viewport.width
            || from.camera.viewport.height != to.camera.viewport.height {
            return true
        }
        let dx = Double(to.camera.target.x) - Double(from.camera.target.x)
        let dz = Double(to.camera.target.z) - Double(from.camera.target.z)
        let moveSq = Double(minimumMoveMetres) * Double(minimumMoveMetres)
        if !dx.isFinite || !dz.isFinite || dx * dx + dz * dz >= moveSq {
            return true
        }
        let rawHeadingDiff = Double(to.camera.heading) - Double(from.camera.heading)
        if !rawHeadingDiff.isFinite
            || abs(MiniMapCameraCone.normalizeHeading(rawHeadingDiff)) >= Double(minimumHeadingDeltaRadians) {
            return true
        }
        let distanceDiff = abs(Double(to.camera.distance) - Double(from.camera.distance))
        let distanceThreshold = max(
            Double(minimumDistanceMetres),
            Double(from.camera.distance) * Double(minimumDistanceRelativeDelta)
        )
        if !distanceDiff.isFinite || !distanceThreshold.isFinite || distanceDiff >= distanceThreshold {
            return true
        }
        let tiltDiff = abs(Double(to.camera.tilt) - Double(from.camera.tilt))
        if !tiltDiff.isFinite || tiltDiff >= Double(minimumTiltDeltaRadians) {
            return true
        }
        return false
    }

    /// Pure-value time-and-delta gate determining whether `sample` at `time`
    /// should publish a new ``MiniMapCameraPose``.
    public func shouldPublish(_ sample: Sample, at time: Double, force: Bool = false) -> Bool {
        guard isActive else { return false }
        if force { return true }
        guard let lastPublished, let lastPublishedTime else { return true }
        guard time.isFinite, time - lastPublishedTime >= minimumIntervalSeconds else { return false }
        return hasMeaningfulDelta(from: lastPublished, to: sample)
    }

    /// Records the latest camera sample and, when active and permitted by the
    /// throttle, recomputes ``currentPose``. Returns `true` only when
    /// ``currentPose`` actually changed.
    @discardableResult
    public mutating func update(_ sample: Sample, at time: Double, force: Bool = false) -> Bool {
        latestSample = sample
        guard shouldPublish(sample, at: time, force: force) else { return false }
        let next = MiniMapCameraPose(camera: sample.camera, originX: sample.originX, originY: sample.originY)
        lastPublished = sample
        lastPublishedTime = time
        if currentPose != next {
            currentPose = next
            return true
        }
        return false
    }

    /// Sets whether the minimap is actively observing camera poses (visible
    /// and expanded). Transitioning to active immediately syncs ``currentPose``
    /// from the latest recorded sample, returning `true` if ``currentPose``
    /// changed.
    @discardableResult
    public mutating func setActive(_ active: Bool, at time: Double) -> Bool {
        let wasActive = isActive
        isActive = active
        guard active, let latestSample else { return false }
        if wasActive, currentPose != nil {
            return false
        }
        let next = MiniMapCameraPose(camera: latestSample.camera, originX: latestSample.originX, originY: latestSample.originY)
        lastPublished = latestSample
        lastPublishedTime = time
        if currentPose != next {
            currentPose = next
            return true
        }
        return false
    }
}

/// Decision 1648 (`YEO-2`): projected 3D camera origin point and clipped
/// field-of-view fan polygon in small-map screen points.
public struct MiniMapCameraCone: Equatable, Sendable {
    /// Default number of segments along the fan's outer arc.
    public static let defaultArcSegments = 12
    /// Minimum readable fan radius on the small map, in points.
    public static let minimumRadius = 14.0
    /// Maximum fan radius as a share of the small map's longer side.
    public static let maximumLongestSideShare = 0.42
    /// Maximum fan radius as a share of the small map's shorter side.
    public static let maximumShortestSideShare = 0.65
    /// Minimum horizontal FOV angle rendered for the fan (10°).
    public static let minimumFieldOfView = 10.0 * .pi / 180.0
    /// Maximum horizontal FOV angle rendered for the fan (160°).
    public static let maximumFieldOfView = 160.0 * .pi / 180.0

    /// The camera position dot on the small map, clamped inside bounds.
    public let apex: ScreenPoint
    /// Ordered points along the outer arc from left edge to right edge,
    /// ray-clipped to the small map's bounds.
    public let arcPoints: [ScreenPoint]
    /// Closed fan polygon clipped to the small map's bounds (`0...width × 0...height`).
    public let polygon: [ScreenPoint]
    /// Normalized camera heading in `(-π, π]` (radians clockwise from north).
    public let heading: Double
    /// Effective clamped horizontal field of view in radians.
    public let fieldOfView: Double
    /// Effective clamped fan radius in small-map points.
    public let radius: Double
    /// True when the camera's world position lay outside the small map's region
    /// and ``apex`` was clamped to the nearest edge.
    public let isApexClamped: Bool

    public init(
        apex: ScreenPoint,
        arcPoints: [ScreenPoint],
        polygon: [ScreenPoint],
        heading: Double,
        fieldOfView: Double,
        radius: Double,
        isApexClamped: Bool
    ) {
        self.apex = apex
        self.arcPoints = arcPoints
        self.polygon = polygon
        self.heading = heading
        self.fieldOfView = fieldOfView
        self.radius = radius
        self.isApexClamped = isApexClamped
    }

    /// Normalizes a finite heading in radians to `(-π, π]`.
    public static func normalizeHeading(_ radians: Double) -> Double {
        var angle = radians.truncatingRemainder(dividingBy: 2 * .pi)
        if angle > .pi {
            angle -= 2 * .pi
        } else if angle <= -.pi {
            angle += 2 * .pi
        }
        return angle == 0 ? 0 : angle
    }

    /// Minimum and maximum fan radius in points for a small map of `size`.
    public static func radiusBounds(for size: ScreenSize) -> ClosedRange<Double> {
        let longest = max(size.width, size.height)
        let shortest = min(size.width, size.height)
        let upper = max(0, min(longest * maximumLongestSideShare, shortest * maximumShortestSideShare))
        let lower = min(minimumRadius, upper)
        return lower...upper
    }
}
