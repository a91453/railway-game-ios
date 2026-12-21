// Decision 1787: optional 3D ribbon overlay for Taiwan multi-tier road LOD
// polylines (`roads-lod.twx`, L5 of `mappack-taiwan-plus`).
//
// When the pack is absent, disabled, lacks `roads-lod.twx`, or the scene is
// outside Taiwan, this pass exits immediately with zero allocations and zero
// geometry changes. When active on Taiwan, segments are styled in
// ``Map3DPalette``'s navy-slate road scale, lifted slightly over the drawn
// ground (or raised to deck height when flagged elevated), checked against
// same-level railway structure-gauge clearance, bounded by a strict triangle
// budget, and ranked into ``Map3DFarDetail`` so coarse island backbones stay
// visible from afar while fine urban/local tiers thin out smoothly.

import Foundation
import GameCore

/// Decision 1787: styling, far-detail rank mapping, and low-poly ribbon mesh
/// generation for L5 Taiwan road LOD polylines.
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
        /// Height above drawn ground for ground-level carriageway (metres).
        public let groundLiftMetres: Float
        /// Height above drawn ground for optional edge casing (metres).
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
        public var truncatedByBudget: Bool = false
        public var trianglesByTier: [TaiwanOverlayRoadLODTier: Int] = [:]

        public init(segmentsConsidered: Int = 0, segmentsDrawn: Int = 0, trianglesEmitted: Int = 0,
                    skippedByTrackClearance: Int = 0, truncatedByBudget: Bool = false,
                    trianglesByTier: [TaiwanOverlayRoadLODTier: Int] = [:]) {
            self.segmentsConsidered = segmentsConsidered
            self.segmentsDrawn = segmentsDrawn
            self.trianglesEmitted = trianglesEmitted
            self.skippedByTrackClearance = skippedByTrackClearance
            self.truncatedByBudget = truncatedByBudget
            self.trianglesByTier = trianglesByTier
        }
    }

    /// Deeper navy-slate asphalt tones anchored to ``Map3DPalette/road(_:)``'s
    /// `#262C57` navy hue so freeways and expressways stand out cleanly from afar.
    public static let freewayColour: UInt32 = Map3DColor.rgb(0x808294)
    public static let expresswayColour: UInt32 = Map3DColor.rgb(0x8A8B9A)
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
    /// railway track: splits only crossing spans down to ~8 m so roads approach
    /// the track clearance envelope cleanly without leaving 64 m gaps.
    private static let clearanceSubdivideMinLength: Double = 8.0
    private static let clearanceSubdivideMaxDepth = 3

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

    /// Builds a standalone ribbon mesh for `segments` inside `region`, respecting
    /// terrain height (`ground`), railway structure-gauge `clearance`, and
    /// `triangleBudget`. Useful for direct verification and offline inspection.
    public static func buildMesh(
        segments: [TaiwanOverlayRoadSegment],
        frame: RealWorldFrame,
        originX: Double,
        originY: Double,
        region: WorldRegion,
        ground: (Float, Float) -> Float,
        clearance: Map3DTrackClearance.Grid? = nil,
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

            let rise: Float = segment.isElevated ? style.elevatedRiseMetres : 0
            let roadLift = style.groundLiftMetres + rise
            let edgeLift = style.edgeLiftMetres + rise
            let roadHalf = Double(style.widthMetres) / 2
            let edgeHalf = style.edgeWidthMetres.map { Double($0) / 2 }
            let clearanceHalf = edgeHalf ?? roadHalf

            var drewAnyPartOfSegment = false
            var previousDirection: (x: Double, z: Double)?
            var previousJoint: Map3DBaseMap.Point?
            var previousWasDrawn = false

            for index in 1..<projected.count {
                guard let (start, end) = Map3DScene.Builder.clipSegment(projected[index - 1], projected[index], to: bounds) else {
                    previousWasDrawn = false
                    continue
                }
                let dx = end.x - start.x, dz = end.z - start.z
                let length = (dx * dx + dz * dz).squareRoot()
                guard length >= minimumSegmentLength else {
                    previousWasDrawn = false
                    continue
                }
                let along = (x: dx / length, z: dz / length)
                let leftX = along.z, leftZ = -along.x

                // Check whether a bevel triangle should bridge the outer bend from the prior leg.
                let startMatchesPrevious = previousWasDrawn && previousJoint.map {
                    abs($0.x - start.x) < 1e-4 && abs($0.z - start.z) < 1e-4
                } ?? false
                if startMatchesPrevious, let prevDir = previousDirection {
                    let dot = prevDir.x * along.x + prevDir.z * along.z
                    if dot < bevelCosineThreshold, dot > -0.99 {
                        let bevelCost = hasEdge ? 2 : 1
                        if report.trianglesEmitted + bevelCost <= triangleBudget {
                            let jointMid = Map3DPoint(Float(start.x), 0, Float(start.z))
                            if !sink.shouldSkip(tier: segment.lodTier, at: jointMid) {
                                let added = emitBevel(
                                    at: start, before: prevDir, after: along,
                                    roadHalf: roadHalf, edgeHalf: edgeHalf,
                                    roadLift: roadLift, edgeLift: edgeLift,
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

                let cuts = gridSplits(from: start, to: end, originX: originX, originY: originY)
                var legEndedDrawn = false
                for step in 1..<cuts.count {
                    guard report.trianglesEmitted + trianglesPerQuad <= triangleBudget else {
                        report.truncatedByBudget = true
                        break
                    }
                    let t0 = cuts[step - 1], t1 = cuts[step]
                    guard t1 - t0 > 1e-6 else { continue }
                    let a = Map3DBaseMap.Point(x: start.x + dx * t0, z: start.z + dz * t0)
                    let b = Map3DBaseMap.Point(x: start.x + dx * t1, z: start.z + dz * t1)
                    let drewEnd = emitSpan(
                        a: a, b: b, leftX: leftX, leftZ: leftZ,
                        roadHalf: roadHalf, edgeHalf: edgeHalf, clearanceHalf: clearanceHalf,
                        roadLift: roadLift, edgeLift: edgeLift,
                        style: style, trianglesPerQuad: trianglesPerQuad,
                        tier: segment.lodTier, clearance: clearance, triangleBudget: triangleBudget,
                        depth: 0, drewAny: &drewAnyPartOfSegment, report: &report, sink: &sink
                    )
                    if report.truncatedByBudget { break }
                    legEndedDrawn = (step == cuts.count - 1) && drewEnd
                }
                if report.truncatedByBudget { break }
                previousDirection = along
                previousJoint = end
                previousWasDrawn = legEndedDrawn
            }

            if drewAnyPartOfSegment {
                report.segmentsDrawn += 1
            }
            if report.truncatedByBudget { break }
        }
        return report
    }

    /// Emits one straight ribbon span `(a, b)`, adaptively subdividing spans
    /// that touch a same-level railway track so only the intruding slice is omitted.
    private static func emitSpan<Sink: RoadLODSink>(
        a: Map3DBaseMap.Point,
        b: Map3DBaseMap.Point,
        leftX: Double,
        leftZ: Double,
        roadHalf: Double,
        edgeHalf: Double?,
        clearanceHalf: Double,
        roadLift: Float,
        edgeLift: Float,
        style: Style,
        trianglesPerQuad: Int,
        tier: TaiwanOverlayRoadLODTier,
        clearance: Map3DTrackClearance.Grid?,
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
        let middle = Map3DPoint(Float((a.x + b.x) / 2), 0, Float((a.z + b.z) / 2))
        if sink.shouldSkip(tier: tier, at: middle) { return false }

        let checkCorners = ribbonCorners(a: a, b: b, leftX: leftX, leftZ: leftZ,
                                         half: clearanceHalf, lift: roadLift, sink: &sink)
        guard checkCorners.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return false }
        if let clearance {
            let yMin = min(checkCorners[0].y, checkCorners[1].y, checkCorners[2].y, checkCorners[3].y)
            let yMax = max(checkCorners[0].y, checkCorners[1].y, checkCorners[2].y, checkCorners[3].y)
            if clearance.intrudesPolygon(
                checkCorners, yMin: yMin, yMax: yMax,
                radius: trackClearanceRadius, belowRail: belowRail
            ) {
                let spanLength = ((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)).squareRoot()
                if depth < clearanceSubdivideMaxDepth, spanLength >= clearanceSubdivideMinLength * 2 {
                    let mid = Map3DBaseMap.Point(x: (a.x + b.x) / 2, z: (a.z + b.z) / 2)
                    _ = emitSpan(
                        a: a, b: mid, leftX: leftX, leftZ: leftZ,
                        roadHalf: roadHalf, edgeHalf: edgeHalf, clearanceHalf: clearanceHalf,
                        roadLift: roadLift, edgeLift: edgeLift,
                        style: style, trianglesPerQuad: trianglesPerQuad,
                        tier: tier, clearance: clearance, triangleBudget: triangleBudget,
                        depth: depth + 1, drewAny: &drewAny, report: &report, sink: &sink
                    )
                    if report.truncatedByBudget { return false }
                    return emitSpan(
                        a: mid, b: b, leftX: leftX, leftZ: leftZ,
                        roadHalf: roadHalf, edgeHalf: edgeHalf, clearanceHalf: clearanceHalf,
                        roadLift: roadLift, edgeLift: edgeLift,
                        style: style, trianglesPerQuad: trianglesPerQuad,
                        tier: tier, clearance: clearance, triangleBudget: triangleBudget,
                        depth: depth + 1, drewAny: &drewAny, report: &report, sink: &sink
                    )
                }
                report.skippedByTrackClearance += 1
                return false
            }
        }

        let roadCorners = edgeHalf == nil
            ? checkCorners
            : ribbonCorners(a: a, b: b, leftX: leftX, leftZ: leftZ,
                            half: roadHalf, lift: roadLift, sink: &sink)
        let edgeCorners = edgeHalf.map { half in
            ribbonCorners(a: a, b: b, leftX: leftX, leftZ: leftZ,
                          half: half, lift: edgeLift, sink: &sink)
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

    private static func ribbonCorners<Sink: RoadLODSink>(
        a: Map3DBaseMap.Point,
        b: Map3DBaseMap.Point,
        leftX: Double,
        leftZ: Double,
        half: Double,
        lift: Float,
        sink: inout Sink
    ) -> [Map3DPoint] {
        func lifted(_ x: Double, _ z: Double) -> Map3DPoint {
            let fx = Float(x), fz = Float(z)
            return Map3DPoint(fx, sink.ground(x: fx, z: fz) + lift, fz)
        }
        return [
            lifted(a.x + leftX * half, a.z + leftZ * half),
            lifted(a.x - leftX * half, a.z - leftZ * half),
            lifted(b.x - leftX * half, b.z - leftZ * half),
            lifted(b.x + leftX * half, b.z + leftZ * half),
        ]
    }

    private static func emitBevel<Sink: RoadLODSink>(
        at joint: Map3DBaseMap.Point,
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
        func triangle(half: Double, lift: Float) -> [Map3DPoint] {
            let o1x = joint.x + left1.x * sign * half, o1z = joint.z + left1.z * sign * half
            let o2x = joint.x + left2.x * sign * half, o2z = joint.z + left2.z * sign * half
            let jx = Float(joint.x), jz = Float(joint.z)
            let p1x = Float(o1x), p1z = Float(o1z)
            let p2x = Float(o2x), p2z = Float(o2z)
            return [
                Map3DPoint(jx, sink.ground(x: jx, z: jz) + lift, jz),
                Map3DPoint(p1x, sink.ground(x: p1x, z: p1z) + lift, p1z),
                Map3DPoint(p2x, sink.ground(x: p2x, z: p2z) + lift, p2z),
            ]
        }
        let checkTri = triangle(half: edgeHalf ?? roadHalf, lift: roadLift)
        guard checkTri.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return 0 }
        if let clearance {
            let yMin = min(checkTri[0].y, checkTri[1].y, checkTri[2].y)
            let yMax = max(checkTri[0].y, checkTri[1].y, checkTri[2].y)
            if clearance.intrudesPolygon(checkTri, yMin: yMin, yMax: yMax,
                                         radius: trackClearanceRadius, belowRail: belowRail) {
                return 0
            }
        }
        let roadTri = edgeHalf == nil ? checkTri : triangle(half: roadHalf, lift: roadLift)
        let edgeTri = edgeHalf.map { triangle(half: $0, lift: edgeLift) }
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
    /// `.base` chunk meshes with per-tier ``Map3DFarDetail`` ranking, railway
    /// structure-gauge clearance, and a strict triangle budget.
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
            triangleBudget: triangleBudget,
            sink: &self
        )
        if report.trianglesEmitted > 0 {
            keptColours.formUnion(Map3DRoadLODOverlay.paletteColours)
        }
        return report
    }
}
