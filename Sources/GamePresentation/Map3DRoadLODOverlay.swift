// Decision 1787: optional 3D ribbon overlay for Taiwan multi-tier road LOD
// polylines (`roads-lod.twx`, L5 of `mappack-taiwan-plus`).
//
// When the pack is absent, disabled, lacks `roads-lod.twx`, or the scene is
// outside Taiwan, this pass exits immediately with zero allocations and zero
// geometry changes. When active on Taiwan, segments are styled in
// ``Map3DPalette``'s navy-slate road scale, transversely leveled so hillside
// cross-slopes never tilt carriageways, longitudinally smoothed with
// bidirectional grade capping (`Map3DRoadLODProfile`, inspired by
// `Map3DRoadGrade` so 64 m terrain corners never create roller-coaster zigzags
// while guaranteeing zero terrain burial), deduplicated against already-drawn
// near-scene `addBaseMap` roads (`BaseMapOverlapGrid`), checked against
// same-level railway structure-gauge clearance, bounded by a strict triangle
// budget, and ranked into ``Map3DFarDetail`` so coarse island backbones stay
// visible from afar while fine urban/local tiers thin out smoothly.

import Foundation
import GameCore

/// Decision 1787: reusable transverse-leveling and bidirectional grade-capped
/// longitudinal elevation profile solver for multi-tier 3D road overlays.
/// Designed to be shared across Taiwan and future overseas LOD road layers.
public struct Map3DRoadLODProfile: Equatable, Sendable {
    /// One sampled point along a continuous road polyline.
    public struct Sample: Equatable, Sendable {
        public let x: Double
        public let z: Double
        /// Cumulative distance from the start of the continuous run (metres).
        public let along: Double
        /// Transversely leveled raw terrain floor `max(center, left, right)` (metres).
        public let rawFloor: Float
        /// Grade-capped longitudinal base elevation (includes `elevatedRiseMetres`
        /// when elevated, excludes carriageway `groundLiftMetres`), guaranteed
        /// `>= rawFloor + baseOffset`.
        public let elevation: Float

        public init(x: Double, z: Double, along: Double, rawFloor: Float, elevation: Float) {
            self.x = x
            self.z = z
            self.along = along
            self.rawFloor = rawFloor
            self.elevation = elevation
        }
    }

    /// Maximum sampling interval along a clipped polyline run (metres).
    public static let maxSampleSpacing: Double = 24.0
    /// Vertical collinear simplification tolerance on uniform-grade spans (metres).
    public static let verticalBendTolerance: Float = 0.02

    /// Maximum permitted longitudinal grade (rise / run) by road class and
    /// elevation flag:
    /// - Elevated viaducts (`isElevated == true`): `4%` (`0.04`).
    /// - Freeways and expressways (`0...1`): `5%` (`0.05`, aligned with ``Map3DRoadGrade``).
    /// - Provincial, county, and urban arterials (`2...6`): `8%` (`0.08`).
    /// - Secondary and local streets (`7...11`): `12%` (`0.12`).
    public static func maxGrade(for roadClass: TaiwanOverlayRoadClass, isElevated: Bool) -> Float {
        if isElevated { return 0.04 }
        switch roadClass {
        case .freeway, .expressway:
            return 0.05
        case .provincialHighway, .countyHighway, .urbanMajor, .urbanArterial, .urbanCollector:
            return 0.08
        case .secondaryMajor, .secondaryStreet, .localStreet, .lane, .alley:
            return 0.12
        }
    }

    /// Computes a smooth, never-buried longitudinal elevation profile from
    /// cumulative `along` distances (metres) and transversely leveled `rawFloors`
    /// (metres) using bidirectional `slop-taipei` grade-cap propagation.
    ///
    /// Guarantees for every sample `i`:
    /// 1. `result[i] >= rawFloors[i] + baseOffset` (never cuts into or buries below terrain).
    /// 2. `|result[i] - result[i - 1]| <= maxGrade * (along[i] - along[i - 1])`
    ///    whenever `along[i] > along[i - 1]` (zero 64 m sawtooth zigzags).
    public static func smoothProfile(
        along: [Double],
        rawFloors: [Float],
        maxGrade: Float,
        baseOffset: Float = 0
    ) -> [Float] {
        guard along.count == rawFloors.count, !rawFloors.isEmpty else { return [] }
        let grade = max(0, maxGrade)
        var heights = rawFloors.map { $0 + baseOffset }
        guard heights.count > 1, grade.isFinite else { return heights }
        // Forward pass: cap downhill drop from preceding crests.
        for index in 1..<heights.count {
            let ds = max(0, along[index] - along[index - 1])
            let floorFromPrev = heights[index - 1] - grade * Float(ds)
            if floorFromPrev > heights[index] { heights[index] = floorFromPrev }
        }
        // Backward pass: cap uphill climb toward upcoming crests.
        for index in stride(from: heights.count - 2, through: 0, by: -1) {
            let ds = max(0, along[index + 1] - along[index])
            let floorFromNext = heights[index + 1] - grade * Float(ds)
            if floorFromNext > heights[index] { heights[index] = floorFromNext }
        }
        return heights
    }
}

/// Decision 1787: styling, far-detail rank mapping, base-map overlap
/// deduplication, and low-poly ribbon mesh generation for L5 Taiwan road LOD
/// polylines.
public enum Map3DRoadLODOverlay {
    /// Visual and elevation parameters for one ``TaiwanOverlayRoadClass``.
    public struct Style: Equatable, Sendable {
        /// Carriageway width in metres.
        public let widthMetres: Float
        /// Optional wider shoulder/edge casing width in metres (classes 0...2).
        public let edgeWidthMetres: Float?
        /// Carriageway vertex colour (ABGR8 via ``Map3DColor/rgb(_:)``).
        public let carriagewayColour: UInt32
        /// Optional light edge casing colour.
        public let edgeColour: UInt32?
        /// Height above smoothed road floor for ground-level carriageway (metres).
        public let groundLiftMetres: Float
        /// Height above smoothed road floor for optional edge casing (metres).
        public let edgeLiftMetres: Float
        /// Additional deck rise above ground when `segment.isElevated` is `true` (metres).
        public let elevatedRiseMetres: Float

        public init(widthMetres: Float, edgeWidthMetres: Float?, carriagewayColour: UInt32,
                    edgeColour: UInt32?, groundLiftMetres: Float, edgeLiftMetres: Float,
                    elevatedRiseMetres: Float) {
            self.widthMetres = widthMetres
            self.edgeWidthMetres = edgeWidthMetres
            self.carriagewayColour = carriagewayColour
            self.edgeColour = edgeColour
            self.groundLiftMetres = groundLiftMetres
            self.edgeLiftMetres = edgeLiftMetres
            self.elevatedRiseMetres = elevatedRiseMetres
        }
    }

    /// Summary of one road LOD overlay pass (for tests and diagnostics).
    public struct Report: Equatable, Sendable {
        public var segmentsConsidered: Int = 0
        public var segmentsDrawn: Int = 0
        public var trianglesEmitted: Int = 0
        public var skippedByTrackClearance: Int = 0
        public var skippedByBaseMapOverlap: Int = 0
        public var truncatedByBudget: Bool = false
        public var trianglesByTier: [TaiwanOverlayRoadLODTier: Int] = [:]

        public init(segmentsConsidered: Int = 0, segmentsDrawn: Int = 0, trianglesEmitted: Int = 0,
                    skippedByTrackClearance: Int = 0, skippedByBaseMapOverlap: Int = 0,
                    truncatedByBudget: Bool = false,
                    trianglesByTier: [TaiwanOverlayRoadLODTier: Int] = [:]) {
            self.segmentsConsidered = segmentsConsidered
            self.segmentsDrawn = segmentsDrawn
            self.trianglesEmitted = trianglesEmitted
            self.skippedByTrackClearance = skippedByTrackClearance
            self.skippedByBaseMapOverlap = skippedByBaseMapOverlap
            self.truncatedByBudget = truncatedByBudget
            self.trianglesByTier = trianglesByTier
        }
    }

    /// Decision 1787: lightweight 32 m spatial hash of existing `addBaseMap`
    /// roads so near-scene L5 road LOD ribbons yield cleanly where base-map
    /// roads/bridges are already drawn (eliminating double-layered road ghosting)
    /// while still filling missing alleys and far/coarse areas.
    public struct BaseMapOverlapGrid: Sendable {
        /// One straight leg of an already-drawn base-map road (scene metres).
        public struct Segment: Sendable {
            public let ax: Double
            public let az: Double
            public let bx: Double
            public let bz: Double
            public let dirX: Double
            public let dirZ: Double
            public let halfWidth: Double
            public let isElevated: Bool
        }

        /// Spatial hash cell width (metres).
        public static let cellSize: Double = 32.0
        /// Extra lateral deduplication margin beyond `existingHalf + roadHalf` (metres).
        public static let lateralMargin: Double = 4.0
        /// Minimum `|cos(angle)|` (~45°) to treat an L5 road as running along
        /// the same corridor as an existing base-map road rather than crossing it.
        public static let parallelCosineThreshold: Double = 0.70

        public let segments: [Segment]
        private let cells: [Int64: [Int]]

        public var isEmpty: Bool { segments.isEmpty }

        /// Builds a spatial index from `Map3DScene.Builder`'s recorded base-map
        /// roads (`state.baseMap.roadLines` and `state.baseMap.roadDecks`).
        public init(roadLines: [(points: [Map3DPoint], half: Float)], roadDecks: [Bool] = []) {
            var segments: [Segment] = []
            var cells: [Int64: [Int]] = [:]
            for (lineIndex, line) in roadLines.enumerated() where line.points.count >= 2 {
                let half = max(0.0, Double(line.half))
                let isElevated = lineIndex < roadDecks.count ? roadDecks[lineIndex] : false
                let indexPad = half + Self.lateralMargin
                for i in 1..<line.points.count {
                    let p0 = line.points[i - 1], p1 = line.points[i]
                    let ax = Double(p0.x), az = Double(p0.z)
                    let bx = Double(p1.x), bz = Double(p1.z)
                    let dx = bx - ax, dz = bz - az
                    let len = (dx * dx + dz * dz).squareRoot()
                    guard len > 0.05 else { continue }
                    let segIndex = segments.count
                    segments.append(Segment(
                        ax: ax, az: az, bx: bx, bz: bz,
                        dirX: dx / len, dirZ: dz / len,
                        halfWidth: half, isElevated: isElevated
                    ))
                    let minCol = Self.cellCoord(min(ax, bx) - indexPad)
                    let maxCol = Self.cellCoord(max(ax, bx) + indexPad)
                    let minRow = Self.cellCoord(min(az, bz) - indexPad)
                    let maxRow = Self.cellCoord(max(az, bz) + indexPad)
                    guard maxCol - minCol < 256, maxRow - minRow < 256 else { continue }
                    for row in minRow...maxRow {
                        for col in minCol...maxCol {
                            cells[Self.key(col, row), default: []].append(segIndex)
                        }
                    }
                }
            }
            self.segments = segments
            self.cells = cells
        }

        /// Whether point `(x, z)` along unit direction `along` lies within the
        /// deduplication band of an existing base-map road:
        /// - Either within `existingHalf + roadHalf + 4 m` of a roughly aligned
        ///   road (`|dot| >= 0.70`), OR
        /// - Directly inside an already-drawn elevated/same-level deck footprint
        ///   (`distance <= existingHalf`).
        public func coversPoint(
            x: Double,
            z: Double,
            along: (x: Double, z: Double)?,
            roadHalf: Double,
            isElevated: Bool
        ) -> Bool {
            guard !segments.isEmpty else { return false }
            let queryPad = max(0, roadHalf)
            let minCol = Self.cellCoord(x - queryPad), maxCol = Self.cellCoord(x + queryPad)
            let minRow = Self.cellCoord(z - queryPad), maxRow = Self.cellCoord(z + queryPad)
            for row in minRow...maxRow {
                for col in minCol...maxCol {
                    guard let list = cells[Self.key(col, row)] else { continue }
                    for idx in list {
                        let seg = segments[idx]
                        let distSq = Self.pointToSegmentSq(px: x, pz: z, seg: seg)
                        let aligned: Bool
                        if let along {
                            aligned = abs(along.x * seg.dirX + along.z * seg.dirZ) >= Self.parallelCosineThreshold
                        } else {
                            aligned = true
                        }
                        if aligned {
                            let reach = seg.halfWidth + roadHalf + Self.lateralMargin
                            if distSq <= reach * reach { return true }
                        } else if seg.isElevated == isElevated {
                            let coreReach = seg.halfWidth
                            if distSq <= coreReach * coreReach { return true }
                        }
                    }
                }
            }
            return false
        }

        /// Evaluates how span `(a, b)` overlaps existing base-map roads:
        /// returns `(midpointCovered, startCovered, endCovered)` so callers can
        /// skip fully covered spans immediately or subdivide partially covered
        /// transitions cleanly.
        func spanCoverage(
            a: Map3DBaseMap.Point,
            b: Map3DBaseMap.Point,
            along: (x: Double, z: Double),
            roadHalf: Double,
            isElevated: Bool
        ) -> (mid: Bool, start: Bool, end: Bool) {
            let midX = (a.x + b.x) * 0.5, midZ = (a.z + b.z) * 0.5
            let mid = coversPoint(x: midX, z: midZ, along: along, roadHalf: roadHalf, isElevated: isElevated)
            let start = coversPoint(x: a.x, z: a.z, along: along, roadHalf: roadHalf, isElevated: isElevated)
            let end = coversPoint(x: b.x, z: b.z, along: along, roadHalf: roadHalf, isElevated: isElevated)
            return (mid, start, end)
        }

        private static func pointToSegmentSq(px: Double, pz: Double, seg: Segment) -> Double {
            let abx = seg.bx - seg.ax, abz = seg.bz - seg.az
            let lenSq = abx * abx + abz * abz
            let t = lenSq > 0 ? min(max(((px - seg.ax) * abx + (pz - seg.az) * abz) / lenSq, 0), 1) : 0
            let dx = px - (seg.ax + abx * t), dz = pz - (seg.az + abz * t)
            return dx * dx + dz * dz
        }

        private static func cellCoord(_ value: Double) -> Int {
            Int((value / cellSize).rounded(.down))
        }

        private static func key(_ col: Int, _ row: Int) -> Int64 {
            Int64(col) << 32 | Int64(UInt32(truncatingIfNeeded: row))
        }
    }

    /// Deeper navy-slate asphalt tones taken directly from ``Map3DPalette``
    /// so freeways and expressways stand out cleanly from afar with zero
    /// custom palette hex literals.
    public static let freewayColour: UInt32 = Map3DPalette.tunnelLining
    public static let expresswayColour: UInt32 = Map3DPalette.steel
    public static let edgeCasingColour: UInt32 = Map3DPalette.sidewalk

    /// All colours used by this overlay that ``Map3DLook/restyle(_:keeping:strength:)``
    /// should keep un-paled when the overlay is active.
    public static let paletteColours: Set<UInt32> = [
        freewayColour,
        expresswayColour,
        edgeCasingColour,
        Map3DPalette.road(.motorway),
        Map3DPalette.road(.primary),
        Map3DPalette.road(.tertiary),
        Map3DPalette.road(.minor),
    ]

    /// Horizontal clearance radius from same-level railway centrelines (metres).
    public static let trackClearanceRadius: Float = 2.0

    /// Vertical margin below rail top (`railLift + belowRail`) matching ``Map3DFieldEdges/belowRail``.
    public static let belowRail: Float = Map3DScene.railLift + Map3DTrackClearance.belowRail

    /// Minimum clipped sub-segment length in metres.
    static let minimumSegmentLength: Double = 0.05

    /// Cosine threshold below which an outer bevel triangle closes a bend (~10°).
    static let bevelCosineThreshold: Double = 0.9848

    /// Adaptive subdivision limits when a sub-segment intrudes on a same-level
    /// railway track or transitions cleanly into/out of a base-map overlap zone.
    private static let adaptiveSubdivideMinLength: Double = 8.0
    private static let adaptiveSubdivideMaxDepth = 3

    /// Styling rule for each of the 12 ``TaiwanOverlayRoadClass`` tiers (`0...11`).
    /// Ground lifts sit in `[0.283 m, 0.324 m]`: strictly above land cover
    /// (`<= 0.245 m`) and base roads (`<= 0.280 m`) to avoid z-fighting, and
    /// strictly below ground shadows (`0.40 m`) and rail ballast (`0.50 m`).
    public static func style(for roadClass: TaiwanOverlayRoadClass) -> Style {
        switch roadClass {
        case .freeway:
            Style(widthMetres: 16.0, edgeWidthMetres: 19.0, carriagewayColour: freewayColour,
                  edgeColour: edgeCasingColour, groundLiftMetres: 0.324, edgeLiftMetres: 0.320, elevatedRiseMetres: 9.0)
        case .expressway:
            Style(widthMetres: 13.5, edgeWidthMetres: 16.0, carriagewayColour: expresswayColour,
                  edgeColour: edgeCasingColour, groundLiftMetres: 0.316, edgeLiftMetres: 0.312, elevatedRiseMetres: 9.0)
        case .provincialHighway:
            Style(widthMetres: 11.0, edgeWidthMetres: 13.0, carriagewayColour: Map3DPalette.road(.motorway),
                  edgeColour: edgeCasingColour, groundLiftMetres: 0.308, edgeLiftMetres: 0.304, elevatedRiseMetres: 7.5)
        case .countyHighway:
            Style(widthMetres: 9.5, edgeWidthMetres: nil, carriagewayColour: Map3DPalette.road(.primary),
                  edgeColour: nil, groundLiftMetres: 0.304, edgeLiftMetres: 0.304, elevatedRiseMetres: 7.0)
        case .urbanMajor:
            Style(widthMetres: 9.0, edgeWidthMetres: nil, carriagewayColour: Map3DPalette.road(.primary),
                  edgeColour: nil, groundLiftMetres: 0.300, edgeLiftMetres: 0.300, elevatedRiseMetres: 7.0)
        case .urbanArterial:
            Style(widthMetres: 8.0, edgeWidthMetres: nil, carriagewayColour: Map3DPalette.road(.primary),
                  edgeColour: nil, groundLiftMetres: 0.298, edgeLiftMetres: 0.298, elevatedRiseMetres: 7.0)
        case .urbanCollector:
            Style(widthMetres: 7.0, edgeWidthMetres: nil, carriagewayColour: Map3DPalette.road(.tertiary),
                  edgeColour: nil, groundLiftMetres: 0.296, edgeLiftMetres: 0.296, elevatedRiseMetres: 7.0)
        case .secondaryMajor:
            Style(widthMetres: 6.5, edgeWidthMetres: nil, carriagewayColour: Map3DPalette.road(.tertiary),
                  edgeColour: nil, groundLiftMetres: 0.292, edgeLiftMetres: 0.292, elevatedRiseMetres: 6.5)
        case .secondaryStreet:
            Style(widthMetres: 5.5, edgeWidthMetres: nil, carriagewayColour: Map3DPalette.road(.tertiary),
                  edgeColour: nil, groundLiftMetres: 0.290, edgeLiftMetres: 0.290, elevatedRiseMetres: 6.5)
        case .localStreet:
            Style(widthMetres: 4.8, edgeWidthMetres: nil, carriagewayColour: Map3DPalette.road(.minor),
                  edgeColour: nil, groundLiftMetres: 0.287, edgeLiftMetres: 0.287, elevatedRiseMetres: 6.5)
        case .lane:
            Style(widthMetres: 4.0, edgeWidthMetres: nil, carriagewayColour: Map3DPalette.road(.minor),
                  edgeColour: nil, groundLiftMetres: 0.285, edgeLiftMetres: 0.285, elevatedRiseMetres: 6.5)
        case .alley:
            Style(widthMetres: 3.2, edgeWidthMetres: nil, carriagewayColour: Map3DPalette.road(.minor),
                  edgeColour: nil, groundLiftMetres: 0.283, edgeLiftMetres: 0.283, elevatedRiseMetres: 6.5)
        }
    }

    /// ``Map3DFarDetail`` size class (metres) for a road LOD tier so the GPU
    /// automatically thins fine tiers as the camera pulls out without rebuilding:
    /// - `L4` (`island`): `nil` (``Map3DFarDetail/always``, drawn out to 12 km).
    /// - `L3` (`regional`): `12.0 m` (rank 7, culled past ~6,000 m).
    /// - `L2` (`urban`): `2.0 m` (rank 2, culled past ~2,625 m).
    /// - `L1` (`detail`): `1.0 m` (rank 0, drawn only at closest detail level 0).
    public static func farDetailSize(for tier: TaiwanOverlayRoadLODTier) -> Float? {
        switch tier {
        case .island: nil
        case .regional: 12.0
        case .urban: 2.0
        case .detail: 1.0
        }
    }

    /// Builds a standalone ribbon mesh for `segments` inside `region`, applying
    /// transverse leveling, bidirectional longitudinal grade smoothing,
    /// near-scene `baseMapOverlap` deduplication, railway structure-gauge
    /// `clearance`, and `triangleBudget`.
    public static func buildMesh(
        segments: [TaiwanOverlayRoadSegment],
        frame: RealWorldFrame,
        originX: Double,
        originY: Double,
        region: WorldRegion,
        ground: (Float, Float) -> Float,
        clearance: Map3DTrackClearance.Grid? = nil,
        baseMapOverlap: BaseMapOverlapGrid? = nil,
        triangleBudget: Int = TaiwanOverlayPackStore.maximumRoadLODTrianglesPerScene
    ) -> (mesh: Map3DMesh, report: Report) {
        withoutActuallyEscaping(ground) { escapingGround in
            var sink = StandaloneSink(groundAt: escapingGround)
            let report = emit(
                segments: segments,
                frame: frame,
                originX: originX,
                originY: originY,
                region: region,
                clearance: clearance,
                baseMapOverlap: baseMapOverlap,
                triangleBudget: triangleBudget,
                sink: &sink
            )
            return (sink.mesh, report)
        }
    }

    /// Core emitter shared by standalone ``buildMesh`` and
    /// ``Map3DScene/Builder/addTaiwanRoadLODOverlay(frame:cameraHeightMetres:triangleBudget:)``.
    fileprivate static func emit<Sink: RoadLODSink>(
        segments: [TaiwanOverlayRoadSegment],
        frame: RealWorldFrame,
        originX: Double,
        originY: Double,
        region: WorldRegion,
        clearance: Map3DTrackClearance.Grid?,
        baseMapOverlap: BaseMapOverlapGrid?,
        triangleBudget: Int,
        sink: inout Sink
    ) -> Report {
        var report = Report()
        guard !segments.isEmpty, triangleBudget > 0 else { return report }
        let metre = Map3DScene.Builder.metre
        let bounds = Map3DBaseMap.Bounds(
            minX: (region.minX - originX) / metre,
            minZ: (region.minY - originY) / metre,
            maxX: (region.maxX - originX) / metre,
            maxZ: (region.maxY - originY) / metre
        )
        guard bounds.minX < bounds.maxX, bounds.minZ < bounds.maxZ else { return report }
        let activeBaseMap = baseMapOverlap?.isEmpty == false ? baseMapOverlap : nil

        for segment in segments {
            guard segment.points.count >= TaiwanOverlaySpec.minimumRoadVertices else { continue }
            report.segmentsConsidered += 1
            let style = Self.style(for: segment.roadClass)
            let hasEdge = style.edgeWidthMetres != nil && style.edgeColour != nil
            let trianglesPerQuad = hasEdge ? 4 : 2
            guard report.trianglesEmitted + trianglesPerQuad <= triangleBudget else {
                report.truncatedByBudget = true
                break
            }

            // Project geographic vertices into scene metres (x east, z south).
            var projected: [Map3DBaseMap.Point] = []
            projected.reserveCapacity(segment.points.count)
            for point in segment.points {
                let world = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                projected.append(Map3DBaseMap.Point(x: (world.x - originX) / metre, z: (world.y - originY) / metre))
            }

            let runs = clippedRuns(of: projected, to: bounds)
            guard !runs.isEmpty else { continue }

            let roadHalf = Double(style.widthMetres) / 2
            let edgeHalf = style.edgeWidthMetres.map { Double($0) / 2 }
            let clearanceHalf = edgeHalf ?? roadHalf
            let maxGrade = Map3DRoadLODProfile.maxGrade(for: segment.roadClass, isElevated: segment.isElevated)
            let baseOffset: Float = segment.isElevated ? style.elevatedRiseMetres : 0

            var drewAnyPartOfSegment = false

            for run in runs {
                let sampledRun = sampleAndSmoothRun(
                    run,
                    clearanceHalf: clearanceHalf,
                    maxGrade: maxGrade,
                    baseOffset: baseOffset,
                    originX: originX,
                    originY: originY,
                    sink: &sink
                )
                guard !sampledRun.legs.isEmpty else { continue }

                var previousDirection: (x: Double, z: Double)?
                var previousWasDrawn = false

                for leg in sampledRun.legs {
                    let along = leg.direction
                    let leftX = along.z, leftZ = -along.x

                    // Close outer bend with a flat horizontal bevel triangle sharing the exact joint height.
                    if previousWasDrawn, let prevDir = previousDirection, let firstPoint = leg.points.first {
                        let dot = prevDir.x * along.x + prevDir.z * along.z
                        if dot < bevelCosineThreshold, dot > -0.99 {
                            let bevelCost = hasEdge ? 2 : 1
                            if report.trianglesEmitted + bevelCost <= triangleBudget {
                                let jointMid = Map3DPoint(Float(firstPoint.x), 0, Float(firstPoint.z))
                                let blockedByBaseMap = activeBaseMap?.coversPoint(
                                    x: firstPoint.x, z: firstPoint.z, along: along,
                                    roadHalf: clearanceHalf, isElevated: segment.isElevated
                                ) ?? false
                                if !blockedByBaseMap, !sink.shouldSkip(tier: segment.lodTier, at: jointMid) {
                                    let added = emitBevel(
                                        at: Map3DBaseMap.Point(x: firstPoint.x, z: firstPoint.z),
                                        baseElevation: firstPoint.elevation,
                                        before: prevDir, after: along,
                                        roadHalf: roadHalf, edgeHalf: edgeHalf,
                                        roadLift: style.groundLiftMetres, edgeLift: style.edgeLiftMetres,
                                        roadColour: style.carriagewayColour, edgeColour: style.edgeColour,
                                        tier: segment.lodTier, clearance: clearance,
                                        sink: &sink
                                    )
                                    if added > 0 {
                                        report.trianglesEmitted += added
                                        report.trianglesByTier[segment.lodTier, default: 0] += added
                                    }
                                }
                            }
                        }
                    }

                    var legEndedDrawn = false
                    for step in 1..<leg.points.count {
                        guard report.trianglesEmitted + trianglesPerQuad <= triangleBudget else {
                            report.truncatedByBudget = true
                            break
                        }
                        let pA = leg.points[step - 1], pB = leg.points[step]
                        let a = Map3DBaseMap.Point(x: pA.x, z: pA.z)
                        let b = Map3DBaseMap.Point(x: pB.x, z: pB.z)
                        let drewEnd = emitSpan(
                            a: a, b: b, yA: pA.elevation, yB: pB.elevation,
                            along: along, leftX: leftX, leftZ: leftZ,
                            roadHalf: roadHalf, edgeHalf: edgeHalf, clearanceHalf: clearanceHalf,
                            style: style, isElevated: segment.isElevated,
                            trianglesPerQuad: trianglesPerQuad,
                            tier: segment.lodTier,
                            clearance: clearance,
                            baseMapOverlap: activeBaseMap,
                            triangleBudget: triangleBudget,
                            depth: 0, drewAny: &drewAnyPartOfSegment, report: &report, sink: &sink
                        )
                        if report.truncatedByBudget { break }
                        legEndedDrawn = (step == leg.points.count - 1) && drewEnd
                    }
                    if report.truncatedByBudget { break }
                    previousDirection = along
                    previousWasDrawn = legEndedDrawn
                }
                if report.truncatedByBudget { break }
            }

            if drewAnyPartOfSegment {
                report.segmentsDrawn += 1
            }
            if report.truncatedByBudget { break }
        }
        return report
    }

    /// Groups clipped polyline legs into maximal continuous runs inside `bounds`.
    private static func clippedRuns(
        of projected: [Map3DBaseMap.Point],
        to bounds: Map3DBaseMap.Bounds
    ) -> [[Map3DBaseMap.Point]] {
        var runs: [[Map3DBaseMap.Point]] = []
        var current: [Map3DBaseMap.Point] = []
        for index in 1..<projected.count {
            guard let (start, end) = Map3DScene.Builder.clipSegment(projected[index - 1], projected[index], to: bounds) else {
                if current.count >= 2 { runs.append(current) }
                current.removeAll(keepingCapacity: true)
                continue
            }
            let dx = end.x - start.x, dz = end.z - start.z
            guard (dx * dx + dz * dz).squareRoot() >= minimumSegmentLength else {
                if current.count >= 2 { runs.append(current) }
                current.removeAll(keepingCapacity: true)
                continue
            }
            if let last = current.last, abs(last.x - start.x) < 1e-4, abs(last.z - start.z) < 1e-4 {
                current.append(end)
            } else {
                if current.count >= 2 { runs.append(current) }
                current = [start, end]
            }
        }
        if current.count >= 2 { runs.append(current) }
        return runs
    }

    private struct SampledLeg {
        let direction: (x: Double, z: Double)
        let points: [Map3DRoadLODProfile.Sample]
    }

    /// Samples a continuous clipped run at original vertices, 64 m ground-grid
    /// crossings, and `<= 24 m` sub-intervals, levels each sample transversely
    /// (`max(center, left, right)`), applies bidirectional `slop-taipei` grade
    /// capping, and drops strictly redundant collinear sub-samples on flat legs
    /// without ever dipping below the raw terrain floor.
    private static func sampleAndSmoothRun<Sink: RoadLODSink>(
        _ run: [Map3DBaseMap.Point],
        clearanceHalf: Double,
        maxGrade: Float,
        baseOffset: Float,
        originX: Double,
        originY: Double,
        sink: inout Sink
    ) -> (legs: [SampledLeg], samples: [Map3DRoadLODProfile.Sample]) {
        guard run.count >= 2 else { return ([], []) }

        // Precompute unit directions for each leg of the continuous run.
        var legDirs: [(x: Double, z: Double)] = []
        var legLengths: [Double] = []
        legDirs.reserveCapacity(run.count - 1)
        legLengths.reserveCapacity(run.count - 1)
        for index in 1..<run.count {
            let a = run[index - 1], b = run[index]
            let dx = b.x - a.x, dz = b.z - a.z
            let len = (dx * dx + dz * dz).squareRoot()
            if len > 1e-9 {
                legDirs.append((dx / len, dz / len))
                legLengths.append(len)
            } else {
                legDirs.append((1, 0))
                legLengths.append(0)
            }
        }

        func transverseFloor(at p: Map3DBaseMap.Point, dirs: [(x: Double, z: Double)]) -> Float {
            var highest = sink.ground(x: Float(p.x), z: Float(p.z))
            for dir in dirs {
                let lx = dir.z, lz = -dir.x
                let leftG = sink.ground(x: Float(p.x + lx * clearanceHalf), z: Float(p.z + lz * clearanceHalf))
                let rightG = sink.ground(x: Float(p.x - lx * clearanceHalf), z: Float(p.z - lz * clearanceHalf))
                if leftG > highest { highest = leftG }
                if rightG > highest { highest = rightG }
            }
            return highest
        }

        var rawPoints: [Map3DBaseMap.Point] = []
        var alongs: [Double] = []
        var rawFloors: [Float] = []
        var vertexSampleIndices: [Int] = []
        vertexSampleIndices.reserveCapacity(run.count)

        var cumulativeAlong = 0.0
        let firstPoint = run[0]
        rawPoints.append(firstPoint)
        alongs.append(0)
        rawFloors.append(transverseFloor(at: firstPoint, dirs: [legDirs[0]]))
        vertexSampleIndices.append(0)

        for legIndex in 0..<(run.count - 1) {
            let a = run[legIndex], b = run[legIndex + 1]
            let len = legLengths[legIndex]
            let dir = legDirs[legIndex]
            guard len >= minimumSegmentLength else {
                vertexSampleIndices.append(rawPoints.count - 1)
                continue
            }
            let cuts = denseSampleCuts(from: a, to: b, length: len, originX: originX, originY: originY)
            // Interior samples strictly between 0 and 1.
            for t in cuts.dropFirst().dropLast() {
                let p = Map3DBaseMap.Point(x: a.x + (b.x - a.x) * t, z: a.z + (b.z - a.z) * t)
                rawPoints.append(p)
                alongs.append(cumulativeAlong + len * t)
                rawFloors.append(transverseFloor(at: p, dirs: [dir]))
            }
            cumulativeAlong += len
            let nextDir = legIndex + 1 < legDirs.count ? legDirs[legIndex + 1] : nil
            let jointDirs = nextDir.map { [dir, $0] } ?? [dir]
            rawPoints.append(b)
            alongs.append(cumulativeAlong)
            rawFloors.append(transverseFloor(at: b, dirs: jointDirs))
            vertexSampleIndices.append(rawPoints.count - 1)
        }

        let smoothed = Map3DRoadLODProfile.smoothProfile(
            along: alongs,
            rawFloors: rawFloors,
            maxGrade: maxGrade,
            baseOffset: baseOffset
        )
        var allSamples: [Map3DRoadLODProfile.Sample] = []
        allSamples.reserveCapacity(rawPoints.count)
        for index in rawPoints.indices {
            allSamples.append(Map3DRoadLODProfile.Sample(
                x: rawPoints[index].x,
                z: rawPoints[index].z,
                along: alongs[index],
                rawFloor: rawFloors[index],
                elevation: smoothed[index]
            ))
        }

        var legs: [SampledLeg] = []
        legs.reserveCapacity(run.count - 1)
        for legIndex in 0..<(run.count - 1) {
            let first = vertexSampleIndices[legIndex]
            let last = vertexSampleIndices[legIndex + 1]
            guard last > first else { continue }
            let simplified = simplifyLegSamples(
                allSamples,
                first: first,
                last: last,
                baseOffset: baseOffset
            )
            legs.append(SampledLeg(direction: legDirs[legIndex], points: simplified))
        }
        return (legs, allSamples)
    }

    /// Merges 64 m ground-grid/diagonal crossings with `<= 24 m` uniform
    /// subdivisions so both terrain creases and smooth longitudinal curves are
    /// faithfully captured.
    private static func denseSampleCuts(
        from a: Map3DBaseMap.Point,
        to b: Map3DBaseMap.Point,
        length: Double,
        originX: Double,
        originY: Double
    ) -> [Double] {
        let baseCuts = gridSplits(from: a, to: b, originX: originX, originY: originY)
        var dense: [Double] = [0]
        let maxStep = Map3DRoadLODProfile.maxSampleSpacing
        for step in 1..<baseCuts.count {
            let t0 = baseCuts[step - 1], t1 = baseCuts[step]
            let subLen = (t1 - t0) * length
            if subLen > maxStep {
                let divisions = max(2, Int((subLen / maxStep).rounded(.up)))
                for d in 1..<divisions {
                    dense.append(t0 + (t1 - t0) * Double(d) / Double(divisions))
                }
            }
            dense.append(t1)
        }
        return dense
    }

    /// Non-burial-preserving Douglas-Peucker simplification along one straight
    /// leg: drops interior samples only when the linear chord stays within
    /// `verticalBendTolerance` of the smoothed profile AND never dips below
    /// any dropped sample's `rawFloor + baseOffset`.
    private static func simplifyLegSamples(
        _ samples: [Map3DRoadLODProfile.Sample],
        first: Int,
        last: Int,
        baseOffset: Float
    ) -> [Map3DRoadLODProfile.Sample] {
        guard last - first > 1 else {
            return Array(samples[first...last])
        }
        var keptIndices: [Int] = [first, last]
        var stack: [(Int, Int)] = [(first, last)]
        let tolerance = Map3DRoadLODProfile.verticalBendTolerance
        while let (lo, hi) = stack.popLast() {
            guard hi - lo > 1 else { continue }
            let s0 = samples[lo].along, s1 = samples[hi].along
            let span = s1 - s0
            guard span > 1e-9 else { continue }
            let y0 = samples[lo].elevation, y1 = samples[hi].elevation
            var splitAt: Int?
            var worstError: Float = 0
            for idx in (lo + 1)..<hi {
                let share = Float((samples[idx].along - s0) / span)
                let chord = y0 + (y1 - y0) * share
                let requiredFloor = samples[idx].rawFloor + baseOffset
                let burial = requiredFloor - chord
                let profileDev = abs(samples[idx].elevation - chord)
                let error = max(profileDev, burial > 1e-4 ? tolerance + burial : 0)
                if error > tolerance, error > worstError {
                    worstError = error
                    splitAt = idx
                }
            }
            if let mid = splitAt {
                keptIndices.append(mid)
                stack.append((lo, mid))
                stack.append((mid, hi))
            }
        }
        keptIndices.sort()
        return keptIndices.map { samples[$0] }
    }

    /// Emits one straight horizontally-leveled ribbon span `(a, b)`,
    /// deduplicating against `baseMapOverlap` and respecting same-level railway
    /// `clearance`, with adaptive subdivision only at boundary transitions.
    private static func emitSpan<Sink: RoadLODSink>(
        a: Map3DBaseMap.Point,
        b: Map3DBaseMap.Point,
        yA: Float,
        yB: Float,
        along: (x: Double, z: Double),
        leftX: Double,
        leftZ: Double,
        roadHalf: Double,
        edgeHalf: Double?,
        clearanceHalf: Double,
        style: Style,
        isElevated: Bool,
        trianglesPerQuad: Int,
        tier: TaiwanOverlayRoadLODTier,
        clearance: Map3DTrackClearance.Grid?,
        baseMapOverlap: BaseMapOverlapGrid?,
        triangleBudget: Int,
        depth: Int,
        drewAny: inout Bool,
        report: inout Report,
        sink: inout Sink
    ) -> Bool {
        guard report.trianglesEmitted + trianglesPerQuad <= triangleBudget else {
            report.truncatedByBudget = true
            return false
        }
        let middle = Map3DPoint(Float((a.x + b.x) * 0.5), 0, Float((a.z + b.z) * 0.5))
        if sink.shouldSkip(tier: tier, at: middle) { return false }

        let spanLength = ((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)).squareRoot()
        guard spanLength >= minimumSegmentLength else { return false }

        // 1. Deduplicate against existing `addBaseMap` roads in near scenes.
        if let baseMapOverlap {
            let cov = baseMapOverlap.spanCoverage(
                a: a, b: b, along: along, roadHalf: clearanceHalf, isElevated: isElevated
            )
            if cov.mid && cov.start && cov.end {
                report.skippedByBaseMapOverlap += 1
                return false
            }
            if cov.mid || cov.start || cov.end {
                if depth < adaptiveSubdivideMaxDepth, spanLength >= adaptiveSubdivideMinLength * 2 {
                    let mid = Map3DBaseMap.Point(x: (a.x + b.x) * 0.5, z: (a.z + b.z) * 0.5)
                    let yMid = (yA + yB) * 0.5
                    _ = emitSpan(
                        a: a, b: mid, yA: yA, yB: yMid,
                        along: along, leftX: leftX, leftZ: leftZ,
                        roadHalf: roadHalf, edgeHalf: edgeHalf, clearanceHalf: clearanceHalf,
                        style: style, isElevated: isElevated,
                        trianglesPerQuad: trianglesPerQuad, tier: tier,
                        clearance: clearance, baseMapOverlap: baseMapOverlap,
                        triangleBudget: triangleBudget, depth: depth + 1,
                        drewAny: &drewAny, report: &report, sink: &sink
                    )
                    if report.truncatedByBudget { return false }
                    return emitSpan(
                        a: mid, b: b, yA: yMid, yB: yB,
                        along: along, leftX: leftX, leftZ: leftZ,
                        roadHalf: roadHalf, edgeHalf: edgeHalf, clearanceHalf: clearanceHalf,
                        style: style, isElevated: isElevated,
                        trianglesPerQuad: trianglesPerQuad, tier: tier,
                        clearance: clearance, baseMapOverlap: baseMapOverlap,
                        triangleBudget: triangleBudget, depth: depth + 1,
                        drewAny: &drewAny, report: &report, sink: &sink
                    )
                }
                if cov.mid || (cov.start && cov.end) {
                    report.skippedByBaseMapOverlap += 1
                    return false
                }
            }
        }

        // 2. Build horizontally-leveled corners and verify same-level railway clearance.
        let checkCorners = ribbonCorners(
            a: a, b: b, yA: yA + style.groundLiftMetres, yB: yB + style.groundLiftMetres,
            leftX: leftX, leftZ: leftZ, half: clearanceHalf
        )
        guard checkCorners.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return false }
        if let clearance {
            let yMin = min(checkCorners[0].y, checkCorners[2].y)
            let yMax = max(checkCorners[0].y, checkCorners[2].y)
            if clearance.intrudesPolygon(
                checkCorners, yMin: yMin, yMax: yMax,
                radius: trackClearanceRadius, belowRail: belowRail
            ) {
                if depth < adaptiveSubdivideMaxDepth, spanLength >= adaptiveSubdivideMinLength * 2 {
                    let mid = Map3DBaseMap.Point(x: (a.x + b.x) * 0.5, z: (a.z + b.z) * 0.5)
                    let yMid = (yA + yB) * 0.5
                    _ = emitSpan(
                        a: a, b: mid, yA: yA, yB: yMid,
                        along: along, leftX: leftX, leftZ: leftZ,
                        roadHalf: roadHalf, edgeHalf: edgeHalf, clearanceHalf: clearanceHalf,
                        style: style, isElevated: isElevated,
                        trianglesPerQuad: trianglesPerQuad, tier: tier,
                        clearance: clearance, baseMapOverlap: baseMapOverlap,
                        triangleBudget: triangleBudget, depth: depth + 1,
                        drewAny: &drewAny, report: &report, sink: &sink
                    )
                    if report.truncatedByBudget { return false }
                    return emitSpan(
                        a: mid, b: b, yA: yMid, yB: yB,
                        along: along, leftX: leftX, leftZ: leftZ,
                        roadHalf: roadHalf, edgeHalf: edgeHalf, clearanceHalf: clearanceHalf,
                        style: style, isElevated: isElevated,
                        trianglesPerQuad: trianglesPerQuad, tier: tier,
                        clearance: clearance, baseMapOverlap: baseMapOverlap,
                        triangleBudget: triangleBudget, depth: depth + 1,
                        drewAny: &drewAny, report: &report, sink: &sink
                    )
                }
                report.skippedByTrackClearance += 1
                return false
            }
        }

        let roadCorners = edgeHalf == nil
            ? checkCorners
            : ribbonCorners(
                a: a, b: b, yA: yA + style.groundLiftMetres, yB: yB + style.groundLiftMetres,
                leftX: leftX, leftZ: leftZ, half: roadHalf
            )
        let edgeCorners = edgeHalf.map { half in
            ribbonCorners(
                a: a, b: b, yA: yA + style.edgeLiftMetres, yB: yB + style.edgeLiftMetres,
                leftX: leftX, leftZ: leftZ, half: half
            )
        }

        var emittedHere = 0
        sink.appendRibbon(tier: tier, at: middle) { mesh in
            if let edgeCorners, let edgeColour = style.edgeColour {
                let before = mesh.indices.count
                let startVertex = mesh.vertices.count
                mesh.addFlat(edgeCorners, triangles: [0, 1, 2, 0, 2, 3], color: edgeColour)
                mesh.makeRoad(from: startVertex)
                emittedHere += (mesh.indices.count - before) / 3
            }
            let before = mesh.indices.count
            let startVertex = mesh.vertices.count
            mesh.addFlat(roadCorners, triangles: [0, 1, 2, 0, 2, 3], color: style.carriagewayColour)
            mesh.makeRoad(from: startVertex)
            emittedHere += (mesh.indices.count - before) / 3
        }

        if emittedHere > 0 {
            report.trianglesEmitted += emittedHere
            report.trianglesByTier[tier, default: 0] += emittedHere
            drewAny = true
            return true
        }
        return false
    }

    /// Horizontally leveled ribbon quad corners: both edges at `a` share exact
    /// elevation `yA` and both edges at `b` share exact elevation `yB`.
    private static func ribbonCorners(
        a: Map3DBaseMap.Point,
        b: Map3DBaseMap.Point,
        yA: Float,
        yB: Float,
        leftX: Double,
        leftZ: Double,
        half: Double
    ) -> [Map3DPoint] {
        [
            Map3DPoint(Float(a.x + leftX * half), yA, Float(a.z + leftZ * half)),
            Map3DPoint(Float(a.x - leftX * half), yA, Float(a.z - leftZ * half)),
            Map3DPoint(Float(b.x - leftX * half), yB, Float(b.z - leftZ * half)),
            Map3DPoint(Float(b.x + leftX * half), yB, Float(b.z + leftZ * half)),
        ]
    }

    /// Horizontally leveled outer bevel triangle at `joint`, sharing exact
    /// `baseElevation` with both adjoining ribbon quads (zero hillside tilt).
    private static func emitBevel<Sink: RoadLODSink>(
        at joint: Map3DBaseMap.Point,
        baseElevation: Float,
        before: (x: Double, z: Double),
        after: (x: Double, z: Double),
        roadHalf: Double,
        edgeHalf: Double?,
        roadLift: Float,
        edgeLift: Float,
        roadColour: UInt32,
        edgeColour: UInt32?,
        tier: TaiwanOverlayRoadLODTier,
        clearance: Map3DTrackClearance.Grid?,
        sink: inout Sink
    ) -> Int {
        let left1 = (x: before.z, z: -before.x), left2 = (x: after.z, z: -after.x)
        let sign: Double = left1.x * after.x + left1.z * after.z < 0 ? 1.0 : -1.0
        func triangle(half: Double, y: Float) -> [Map3DPoint] {
            let o1x = joint.x + left1.x * sign * half, o1z = joint.z + left1.z * sign * half
            let o2x = joint.x + left2.x * sign * half, o2z = joint.z + left2.z * sign * half
            return [
                Map3DPoint(Float(joint.x), y, Float(joint.z)),
                Map3DPoint(Float(o1x), y, Float(o1z)),
                Map3DPoint(Float(o2x), y, Float(o2z)),
            ]
        }
        let roadY = baseElevation + roadLift
        let checkTri = triangle(half: edgeHalf ?? roadHalf, y: roadY)
        guard checkTri.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return 0 }
        if let clearance {
            if clearance.intrudesPolygon(checkTri, yMin: roadY, yMax: roadY,
                                         radius: trackClearanceRadius, belowRail: belowRail) {
                return 0
            }
        }
        let roadTri = edgeHalf == nil ? checkTri : triangle(half: roadHalf, y: roadY)
        let edgeTri = edgeHalf.map { triangle(half: $0, y: baseElevation + edgeLift) }
        var emitted = 0
        sink.appendRibbon(tier: tier, at: Map3DPoint(Float(joint.x), 0, Float(joint.z))) { mesh in
            if let edgeTri, let edgeColour {
                let beforeIdx = mesh.indices.count
                let startVertex = mesh.vertices.count
                mesh.addFlat(edgeTri, triangles: [0, 1, 2], color: edgeColour)
                mesh.makeRoad(from: startVertex)
                emitted += (mesh.indices.count - beforeIdx) / 3
            }
            let beforeIdx = mesh.indices.count
            let startVertex = mesh.vertices.count
            mesh.addFlat(roadTri, triangles: [0, 1, 2], color: roadColour)
            mesh.makeRoad(from: startVertex)
            emitted += (mesh.indices.count - beforeIdx) / 3
        }
        return emitted
    }

    /// Standalone 64 m ground-grid + diagonal splits matching ``Map3DScene/Builder/splits(from:to:diagonals:)``.
    private static func gridSplits(from a: Map3DBaseMap.Point, to b: Map3DBaseMap.Point,
                                   originX: Double, originY: Double) -> [Double] {
        var cuts: [Double] = [0, 1]
        let metre = Map3DScene.Builder.metre
        let cell = Double(Land.cellLength) / metre
        let ax = originX / metre + a.x, az = originY / metre + a.z
        let bx = originX / metre + b.x, bz = originY / metre + b.z
        func crossings(_ from: Double, _ to: Double) {
            guard from != to else { return }
            let low = (min(from, to) / cell).rounded(.up), high = (max(from, to) / cell).rounded(.down)
            guard low <= high else { return }
            for line in stride(from: low, through: high, by: 1) {
                cuts.append((line * cell - from) / (to - from))
            }
        }
        crossings(ax, bx)
        crossings(az, bz)
        crossings(ax - az, bx - bz)
        var kept: [Double] = []
        for cut in cuts.filter({ $0 >= 0 && $0 <= 1 }).sorted() where kept.last.map({ cut - $0 > 1e-9 }) ?? true {
            kept.append(cut)
        }
        return kept
    }
}

private protocol RoadLODSink {
    func shouldSkip(tier: TaiwanOverlayRoadLODTier, at point: Map3DPoint) -> Bool
    mutating func ground(x: Float, z: Float) -> Float
    mutating func appendRibbon(tier: TaiwanOverlayRoadLODTier, at middle: Map3DPoint, _ build: (inout Map3DMesh) -> Void)
}

private struct StandaloneSink: RoadLODSink {
    var mesh = Map3DMesh()
    let groundAt: (Float, Float) -> Float

    func shouldSkip(tier: TaiwanOverlayRoadLODTier, at point: Map3DPoint) -> Bool {
        false
    }

    mutating func ground(x: Float, z: Float) -> Float {
        groundAt(x, z)
    }

    mutating func appendRibbon(tier: TaiwanOverlayRoadLODTier, at middle: Map3DPoint, _ build: (inout Map3DMesh) -> Void) {
        build(&mesh)
    }
}

extension Map3DScene.Builder: RoadLODSink {
    fileprivate func shouldSkip(tier: TaiwanOverlayRoadLODTier, at point: Map3DPoint) -> Bool {
        tier == .detail && isCoarse(key(of: point))
    }

    fileprivate mutating func ground(x: Float, z: Float) -> Float {
        drawnGround(x: x, z: z)
    }

    fileprivate mutating func appendRibbon(tier: TaiwanOverlayRoadLODTier, at middle: Map3DPoint, _ build: (inout Map3DMesh) -> Void) {
        sizing = Map3DRoadLODOverlay.farDetailSize(for: tier)
        mesh(at: middle, build)
    }
}

extension Map3DScene.Builder {
    /// Decision 1787: lays active L5 Taiwan road LOD polylines into the scene's
    /// `.base` chunk meshes with transverse leveling, bidirectional grade
    /// smoothing, near-scene `addBaseMap` overlap deduplication, per-tier
    /// ``Map3DFarDetail`` ranking, railway structure-gauge clearance, and a
    /// strict triangle budget.
    ///
    /// Returns an empty report immediately with zero allocations when outside
    /// Taiwan, when the overlay switch is off, or when the loaded pack carries
    /// no L5 `roadLOD` layer.
    @discardableResult
    mutating func addTaiwanRoadLODOverlay(
        frame: RealWorldFrame,
        cameraHeightMetres: Double? = nil,
        triangleBudget: Int = TaiwanOverlayPackStore.maximumRoadLODTrianglesPerScene
    ) -> Map3DRoadLODOverlay.Report {
        guard RoadsOffer.isTaiwanBaseMap(at: frame.anchor),
              TaiwanOverlayPackStore.hasActiveRoadLOD,
              triangleBudget > 0 else {
            return Map3DRoadLODOverlay.Report()
        }
        let sw = frame.coordinate(worldX: region.minX, worldY: region.maxY)
        let ne = frame.coordinate(worldX: region.maxX, worldY: region.minY)
        let bounds = TaiwanOverlayGeoBounds(
            minLatitude: sw.latitude, maxLatitude: ne.latitude,
            minLongitude: sw.longitude, maxLongitude: ne.longitude
        )
        let segments: [TaiwanOverlayRoadSegment]
        if let cameraHeightMetres {
            segments = TaiwanOverlayPackStore.activeRoadLODSegments(
                in: bounds,
                cameraHeightMetres: cameraHeightMetres,
                triangleBudget: triangleBudget
            )
        } else {
            segments = TaiwanOverlayPackStore.activeRoadLODSegments(
                in: bounds,
                tiers: Set(TaiwanOverlayRoadLODTier.allCases),
                triangleBudget: triangleBudget
            )
        }
        guard !segments.isEmpty else { return Map3DRoadLODOverlay.Report() }

        let grid = trackClearanceGrid()
        let clearance = grid.segments.isEmpty ? nil : grid
        let baseMapOverlap: Map3DRoadLODOverlay.BaseMapOverlapGrid? = state.baseMap.roadLines.isEmpty
            ? nil
            : Map3DRoadLODOverlay.BaseMapOverlapGrid(
                roadLines: state.baseMap.roadLines,
                roadDecks: state.baseMap.roadDecks
            )
        let savedTarget = target
        let savedSizing = sizing
        target = .base
        defer {
            target = savedTarget
            sizing = savedSizing
        }

        let report = Map3DRoadLODOverlay.emit(
            segments: segments,
            frame: frame,
            originX: originX,
            originY: originY,
            region: region,
            clearance: clearance,
            baseMapOverlap: baseMapOverlap,
            triangleBudget: triangleBudget,
            sink: &self
        )
        if report.trianglesEmitted > 0 {
            keptColours.formUnion(Map3DRoadLODOverlay.paletteColours)
        }
        return report
    }
}
