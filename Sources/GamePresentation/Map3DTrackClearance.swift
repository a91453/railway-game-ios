import Foundation
import GameCore

/// Decision 1210: spatial-grid railway structure-gauge clearance index and
/// placement filters keeping vegetation, roadside non-station buildings,
/// platform waiting crowds, and non-level-crossing pedestrians clear of every
/// active same-level track centreline.
public enum Map3DTrackClearance {
    /// Spatial hash cell width (metres).
    public static let cellSize: Float = 16
    /// Vertical clearance below rail top (metres) for structure-gauge checks.
    public static let belowRail: Float = 0.5
    /// Vertical clearance above rail top (metres) for structure-gauge checks
    /// (covering car bodies, pantographs and overhead contact wire).
    public static let aboveRail: Float = 5.5
    /// Minimum horizontal clearance (metres) from track centreline for trees
    /// and shrubs in the automated clearance audit.
    public static let treeRadius: Float = 2.5
    /// Placement-filter horizontal margin (metres) for trees and shrubs.
    public static let treeFilterRadius: Float = 2.6
    /// Minimum horizontal clearance (metres) from track centreline for
    /// roadside non-station buildings in the automated clearance audit.
    public static let buildingRadius: Float = 2.5
    /// Minimum horizontal clearance (metres) from track centreline for
    /// waiting passengers on platforms (train half-width 1.45 m, platform
    /// edge 1.60 m, passenger shoulder clearance 0.25 m).
    public static let platformPersonRadius: Float = 1.85
    /// Placement-filter horizontal margin (metres) for platform crowds.
    public static let platformPersonFilterRadius: Float = 1.90
    /// Minimum horizontal clearance (metres) from track centreline for
    /// station-front, shopfront, temple and non-level-crossing sidewalk crowds.
    public static let streetPersonRadius: Float = 2.20
    /// Placement-filter horizontal margin (metres) for street-level crowds.
    public static let streetPersonFilterRadius: Float = 2.25
    /// Pedestrian vertical height (metres) for same-level envelope overlap.
    public static let personHeight: Float = 1.85

    /// One straight piece of a track centreline in scene metres.
    public struct Segment: Sendable {
        public let a: Map3DPoint
        public let b: Map3DPoint
        public let isTunnel: Bool

        public init(a: Map3DPoint, b: Map3DPoint, isTunnel: Bool = false) {
            self.a = a
            self.b = b
            self.isTunnel = isTunnel
        }
    }

    /// A level-crossing zone where a road's sidewalk intentionally crosses
    /// surface tracks on the crossing deck.
    public struct CrossingZone: Sendable {
        public let point: Map3DPoint
        public let along: Map3DPoint
        public let halfLength: Float
        public let halfWidth: Float

        public init(point: Map3DPoint, along: Map3DPoint, halfLength: Float, halfWidth: Float) {
            self.point = point
            self.along = Map3DPoint(along.x, 0, along.z).normalized ?? Map3DPoint(1, 0, 0)
            self.halfLength = halfLength
            self.halfWidth = halfWidth
        }

        /// Whether `p` lies on the level-crossing deck.
        public func contains(_ p: Map3DPoint) -> Bool {
            guard abs(p.y - point.y) <= 2.5 else { return false }
            let dx = p.x - point.x, dz = p.z - point.z
            let alongDist = abs(dx * along.x + dz * along.z)
            guard alongDist <= halfLength else { return false }
            let acrossDist = abs(dx * -along.z + dz * along.x)
            return acrossDist <= halfWidth
        }
    }

    /// Uniform spatial hash grid of track centreline segments for fast
    /// structure-gauge intrusion queries.
    public struct Grid: Sendable {
        public let segments: [Segment]
        private let cells: [Int64: [Int]]

        public init(tracks: [(points: [Map3DPoint], isTunnel: Bool)]) {
            var segments: [Segment] = []
            var cells: [Int64: [Int]] = [:]
            for track in tracks where track.points.count >= 2 {
                for (a, b) in zip(track.points, track.points.dropFirst()) {
                    let dx = b.x - a.x, dz = b.z - a.z
                    guard dx * dx + dz * dz > 1e-6 else { continue }
                    let index = segments.count
                    segments.append(Segment(a: a, b: b, isTunnel: track.isTunnel))
                    let minCol = Self.cellCoord(min(a.x, b.x))
                    let maxCol = Self.cellCoord(max(a.x, b.x))
                    let minRow = Self.cellCoord(min(a.z, b.z))
                    let maxRow = Self.cellCoord(max(a.z, b.z))
                    for row in minRow...maxRow {
                        for col in minCol...maxCol {
                            cells[Self.key(col, row), default: []].append(index)
                        }
                    }
                }
            }
            self.segments = segments
            self.cells = cells
        }

        /// Nearest horizontal distance (metres) from `(x, z)` to any track
        /// segment within `maxRadius` whose vertical envelope
        /// `[railY - belowRail, railY + aboveRail]` overlaps `[yMin, yMax]`.
        public func nearestTrackDistance(
            x: Float,
            z: Float,
            yMin: Float,
            yMax: Float,
            within maxRadius: Float,
            belowRail: Float = Map3DTrackClearance.belowRail,
            aboveRail: Float = Map3DTrackClearance.aboveRail
        ) -> Float? {
            guard !segments.isEmpty, maxRadius > 0 else { return nil }
            let minCol = Self.cellCoord(x - maxRadius), maxCol = Self.cellCoord(x + maxRadius)
            let minRow = Self.cellCoord(z - maxRadius), maxRow = Self.cellCoord(z + maxRadius)
            let maxSq = maxRadius * maxRadius
            var bestSq = Float.infinity
            for row in minRow...maxRow {
                for col in minCol...maxCol {
                    guard let list = cells[Self.key(col, row)] else { continue }
                    for idx in list {
                        let seg = segments[idx]
                        let abx = seg.b.x - seg.a.x, abz = seg.b.z - seg.a.z
                        let lenSq = abx * abx + abz * abz
                        let t: Float = lenSq > 0 ? min(max(((x - seg.a.x) * abx + (z - seg.a.z) * abz) / lenSq, 0), 1) : 0
                        let cx = seg.a.x + abx * t, cz = seg.a.z + abz * t
                        let dx = x - cx, dz = z - cz
                        let distSq = dx * dx + dz * dz
                        guard distSq < maxSq, distSq < bestSq else { continue }
                        let railY = seg.a.y + (seg.b.y - seg.a.y) * t
                        if yMax >= railY - belowRail && yMin <= railY + aboveRail {
                            bestSq = distSq
                        }
                    }
                }
            }
            return bestSq.isFinite ? bestSq.squareRoot() : nil
        }

        /// Whether a vertical column at `(x, z)` spanning `[yMin, yMax]`
        /// intrudes within `radius` metres of any same-level track centreline.
        public func intrudes(
            x: Float,
            z: Float,
            yMin: Float,
            yMax: Float,
            radius: Float,
            belowRail: Float = Map3DTrackClearance.belowRail,
            aboveRail: Float = Map3DTrackClearance.aboveRail
        ) -> Bool {
            nearestTrackDistance(x: x, z: z, yMin: yMin, yMax: yMax, within: radius, belowRail: belowRail, aboveRail: aboveRail) != nil
        }

        /// Whether a closed horizontal footprint polygon `ring` spanning
        /// `[yMin, yMax]` intrudes within `radius` metres of any non-tunnel
        /// same-level track centreline.
        public func intrudesPolygon(
            _ ring: [Map3DPoint],
            yMin: Float,
            yMax: Float,
            radius: Float,
            belowRail: Float = Map3DTrackClearance.belowRail,
            aboveRail: Float = Map3DTrackClearance.aboveRail
        ) -> Bool {
            guard !segments.isEmpty, ring.count >= 3, radius > 0 else { return false }
            var minX = Float.infinity, maxX = -Float.infinity
            var minZ = Float.infinity, maxZ = -Float.infinity
            for p in ring {
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minZ = min(minZ, p.z); maxZ = max(maxZ, p.z)
            }
            let minCol = Self.cellCoord(minX - radius), maxCol = Self.cellCoord(maxX + radius)
            let minRow = Self.cellCoord(minZ - radius), maxRow = Self.cellCoord(maxZ + radius)
            let radiusSq = radius * radius
            for row in minRow...maxRow {
                for col in minCol...maxCol {
                    guard let list = cells[Self.key(col, row)] else { continue }
                    for idx in list {
                        let seg = segments[idx]
                        let segMinY = min(seg.a.y, seg.b.y), segMaxY = max(seg.a.y, seg.b.y)
                        guard yMax >= segMinY - belowRail && yMin <= segMaxY + aboveRail else { continue }
                        if Self.pointInPolygon(seg.a.x, seg.a.z, ring) || Self.pointInPolygon(seg.b.x, seg.b.z, ring) {
                            return true
                        }
                        for i in ring.indices {
                            let c = ring[i], d = ring[(i + 1) % ring.count]
                            if Self.segmentDistanceSq2D(seg.a, seg.b, c, d) < radiusSq {
                                return true
                            }
                        }
                    }
                }
            }
            return false
        }

        private static func cellCoord(_ value: Float) -> Int {
            Int((value / Map3DTrackClearance.cellSize).rounded(.down))
        }

        private static func key(_ col: Int, _ row: Int) -> Int64 {
            Int64(col) << 32 | Int64(UInt32(truncatingIfNeeded: row))
        }

        private static func pointInPolygon(_ x: Float, _ z: Float, _ ring: [Map3DPoint]) -> Bool {
            var inside = false
            var j = ring.count - 1
            for i in ring.indices {
                let a = ring[i], b = ring[j]
                if (a.z > z) != (b.z > z), x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x {
                    inside.toggle()
                }
                j = i
            }
            return inside
        }

        private static func segmentDistanceSq2D(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint) -> Float {
            if segmentsIntersect2D(a, b, c, d) { return 0 }
            return min(
                pointToSegmentSq2D(a, c, d),
                pointToSegmentSq2D(b, c, d),
                pointToSegmentSq2D(c, a, b),
                pointToSegmentSq2D(d, a, b)
            )
        }

        private static func pointToSegmentSq2D(_ p: Map3DPoint, _ a: Map3DPoint, _ b: Map3DPoint) -> Float {
            let abx = b.x - a.x, abz = b.z - a.z
            let lenSq = abx * abx + abz * abz
            let t: Float = lenSq > 0 ? min(max(((p.x - a.x) * abx + (p.z - a.z) * abz) / lenSq, 0), 1) : 0
            let dx = p.x - (a.x + abx * t), dz = p.z - (a.z + abz * t)
            return dx * dx + dz * dz
        }

        private static func segmentsIntersect2D(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint) -> Bool {
            func cross(_ o: Map3DPoint, _ p: Map3DPoint, _ q: Map3DPoint) -> Float {
                (p.x - o.x) * (q.z - o.z) - (p.z - o.z) * (q.x - o.x)
            }
            let d1 = cross(c, d, a), d2 = cross(c, d, b)
            let d3 = cross(a, b, c), d4 = cross(a, b, d)
            return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
        }
    }

    /// Model indices in ``Map3DModelCatalog/standard`` representing vegetation
    /// (trees, conifers, studio species trees, and shrubs/bushes), mapped to
    /// their unscaled vertical height in metres.
    public static let vegetationModelHeights: [Int: Float] = {
        let catalog = Map3DModelCatalog.standard
        let names = [Map3DProp.tree.modelName]
            + Map3DNatureTrees.Unit.allCases.map(\.modelName)
            + Map3DSceneryProp.conifers.map(\.modelName)
            + Map3DSceneryProp.bushClumps.map(\.modelName)
        var heights: [Int: Float] = [:]
        for name in names {
            guard let idx = catalog.index(of: name) else { continue }
            let h = catalog.maximum[idx].z - catalog.minimum[idx].z
            heights[idx] = max(h, 1.0)
        }
        return heights
    }()

    /// Clips and filters pedestrian / platform crowd `spots` against `grid`,
    /// preserving any spot that is already completely clear, narrowing platform
    /// bands when only an edge encroaches, and splitting spots around intruding
    /// stretches (while allowing `.sidewalk` walkways across explicit
    /// `crossings`).
    public static func clipSpots(
        _ spots: [Map3DStreetLife.Spot],
        against grid: Grid,
        crossings: [CrossingZone]
    ) -> [Map3DStreetLife.Spot] {
        guard !grid.segments.isEmpty else { return spots }
        var kept: [Map3DStreetLife.Spot] = []
        kept.reserveCapacity(spots.count)
        for spot in spots {
            let radius = spot.kind == .platform ? platformPersonFilterRadius : streetPersonFilterRadius
            let allowCrossings = spot.kind == .sidewalk && !crossings.isEmpty
            let length = spot.path.length
            let stepCount = max(2, Int((length / 1.5).rounded(.up)))
            let samples: [Float] = (0...stepCount).map { length * Float($0) / Float(stepCount) }

            func bandIsClear(at distance: Float, width: Float) -> Bool {
                let place = spot.path.at(distance)
                let lateralSteps = width > 0.05 ? max(2, Int((2 * width / 1.0).rounded(.up))) : 0
                if lateralSteps == 0 {
                    let foot = place.point
                    if allowCrossings && crossings.contains(where: { $0.contains(foot) }) { return true }
                    return !grid.intrudes(x: foot.x, z: foot.z, yMin: foot.y, yMax: foot.y + personHeight, radius: radius)
                }
                for i in 0...lateralSteps {
                    let u = -width + 2 * width * Float(i) / Float(lateralSteps)
                    let foot = place.point + place.right * u
                    if allowCrossings && crossings.contains(where: { $0.contains(foot) }) { continue }
                    if grid.intrudes(x: foot.x, z: foot.z, yMin: foot.y, yMax: foot.y + personHeight, radius: radius) {
                        return false
                    }
                }
                return true
            }

            // Fast path: spot already completely clear.
            if samples.allSatisfy({ bandIsClear(at: $0, width: spot.width) }) {
                kept.append(spot)
                continue
            }

            // On narrow or curved platforms, try keeping waiting passengers
            // closer to the platform centreline before trimming ends.
            var effectiveWidth = spot.width
            if spot.kind == .platform, spot.width > 0.15 {
                let narrowed: Float = 0.15
                if samples.allSatisfy({ bandIsClear(at: $0, width: narrowed) }) {
                    kept.append(Map3DStreetLife.Spot(
                        kind: spot.kind, path: spot.path, width: narrowed,
                        people: spot.people, station: spot.station, seed: spot.seed
                    ))
                    continue
                }
                if samples.contains(where: { bandIsClear(at: $0, width: narrowed) }) {
                    effectiveWidth = narrowed
                }
            }

            // Split into contiguous safe sub-runs along the path.
            var runPoints: [Map3DPoint] = []
            var runIndex: Int32 = 0
            func flushRun() {
                defer { runPoints.removeAll(keepingCapacity: true) }
                guard runPoints.count >= 2, let subPath = Map3DStreetLife.Path(runPoints) else { return }
                let scaledPeople: Int
                if spot.people > 0 && length > 0 {
                    scaledPeople = max(1, Int((Float(spot.people) * (subPath.length / length)).rounded()))
                } else {
                    scaledPeople = spot.people
                }
                let subSeed = (spot.seed.0 &+ runIndex &* 13, spot.seed.1)
                runIndex += 1
                kept.append(Map3DStreetLife.Spot(
                    kind: spot.kind, path: subPath, width: effectiveWidth,
                    people: scaledPeople, station: spot.station, seed: subSeed
                ))
            }

            for distance in samples {
                if bandIsClear(at: distance, width: effectiveWidth) {
                    runPoints.append(spot.path.at(distance).point)
                } else {
                    flushRun()
                }
            }
            flushRun()
        }
        return kept
    }
}

extension Map3DScene.Builder {
    /// Builds a ``Map3DTrackClearance/Grid`` covering all player and real-line
    /// tracks laid in this scene.
    func trackClearanceGrid() -> Map3DTrackClearance.Grid {
        var tracks: [(points: [Map3DPoint], isTunnel: Bool)] = []
        tracks.reserveCapacity(state.track.trackLines.count + state.realTrains.realTrackLines.count)
        for line in state.track.trackLines where line.points.count >= 2 {
            tracks.append((points: line.points, isTunnel: line.kind == .tunnel))
        }
        for line in state.realTrains.realTrackLines where line.count >= 2 {
            tracks.append((points: line, isTunnel: false))
        }
        return Map3DTrackClearance.Grid(tracks: tracks)
    }

    /// Crossing zones for all surface level crossings laid in this scene.
    func trackCrossingZones() -> [Map3DTrackClearance.CrossingZone] {
        state.streets.crossings.map { crossing in
            Map3DTrackClearance.CrossingZone(
                point: crossing.point,
                along: crossing.along,
                halfLength: crossing.spread / 2 + 4.5,
                halfWidth: crossing.kind.width(ramp: false) / 2 + 4.5
            )
        }
    }

    /// Decision 1210: removes any vegetation prop whose trunk intrudes into
    /// the railway structure gauge and clips/trims street-life & platform
    /// crowd spots so no pedestrian stands or walks inside any same-level
    /// track envelope (outside explicit level crossings).
    mutating func clearPropsAndStreetLifeOffTracks() {
        let grid = trackClearanceGrid()
        guard !grid.segments.isEmpty else { return }
        let vegHeights = Map3DTrackClearance.vegetationModelHeights
        for (key, instances) in props {
            let filtered = instances.filter { instance in
                guard let baseHeight = vegHeights[instance.model] else { return true }
                let x = instance.transform[12]
                let y = instance.transform[13]
                let z = instance.transform[14]
                let scale = (instance.transform[0] * instance.transform[0]
                    + instance.transform[1] * instance.transform[1]
                    + instance.transform[2] * instance.transform[2]).squareRoot()
                let height = baseHeight * max(scale, 0.5)
                return !grid.intrudes(
                    x: x, z: z, yMin: y, yMax: y + height,
                    radius: Map3DTrackClearance.treeFilterRadius
                )
            }
            if filtered.count != instances.count {
                props[key] = filtered
            }
        }
        streetLife.spots = Map3DTrackClearance.clipSpots(
            streetLife.spots,
            against: grid,
            crossings: trackCrossingZones()
        )
    }
}
