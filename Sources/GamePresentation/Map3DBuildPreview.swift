import Foundation
import GameCore

// Playable 3D (Step 2): 3D construction preview geometry for track-laying
// ghost ribbons (including elevation piers and tunnels) and terrain-draped
// station catchment radius rings. Pure presentation: produces Map3DVertex
// triangle-list and line-list buffers drawn by Map3DMetalView's existing
// alpha-blended shader without modifying GameCore or Metal shaders.

/// Builds 3D translucent ghost geometry for in-3D track laying, station
/// placement, and selected-station catchment coverage visualization.
public enum Map3DBuildPreview {
    /// Visual style of a 3D station catchment radius ring.
    public enum CatchmentStyle: Hashable, Sendable {
        /// Active station placement preview (bright emerald-teal disc + crisp outer ring).
        case placementValid
        /// Active station placement preview when invalid or unaffordable (warning coral-red).
        case placementInvalid
        /// Soft sky-cyan coverage ring shown when inspecting an existing station in 3D.
        case selectedStation
    }

    /// Ready-to-draw Metal triangle & line vertex arrays for 3D build overlays.
    public struct Mesh: Equatable, Sendable {
        public let visibleTriangles: [Map3DVertex]
        public let occludedTriangles: [Map3DVertex]
        public let visibleLines: [Map3DVertex]
        public let occludedLines: [Map3DVertex]

        public init(
            visibleTriangles: [Map3DVertex] = [],
            occludedTriangles: [Map3DVertex] = [],
            visibleLines: [Map3DVertex] = [],
            occludedLines: [Map3DVertex] = []
        ) {
            self.visibleTriangles = visibleTriangles
            self.occludedTriangles = occludedTriangles
            self.visibleLines = visibleLines
            self.occludedLines = occludedLines
        }

        public static let empty = Mesh()

        public var isEmpty: Bool {
            visibleTriangles.isEmpty && occludedTriangles.isEmpty && visibleLines.isEmpty && occludedLines.isEmpty
        }

        public static func merging(_ meshes: [Mesh]) -> Mesh {
            var visTri: [Map3DVertex] = []
            var occTri: [Map3DVertex] = []
            var visLine: [Map3DVertex] = []
            var occLine: [Map3DVertex] = []
            for mesh in meshes where !mesh.isEmpty {
                visTri.append(contentsOf: mesh.visibleTriangles)
                occTri.append(contentsOf: mesh.occludedTriangles)
                visLine.append(contentsOf: mesh.visibleLines)
                occLine.append(contentsOf: mesh.occludedLines)
            }
            return Mesh(
                visibleTriangles: visTri,
                occludedTriangles: occTri,
                visibleLines: visLine,
                occludedLines: occLine
            )
        }
    }

    /// Number of radial segments used to approximate the catchment circle smoothly.
    public static let catchmentSegments = 64
    /// Single-track ghost ribbon total width in metres.
    public static let singleTrackWidth: Float = 4.4
    /// Double-track ghost ribbon total width in metres.
    public static let doubleTrackWidth: Float = 8.6
    /// Spacing between cross-tie sleeper ticks along a ghost track, metres.
    public static let sleeperSpacingMetres: Float = 10
    /// Spacing between elevated viaduct support pier lines, metres.
    public static let pierSpacingMetres: Float = 28

    // MARK: - Colour helpers

    private static func rgba(_ hex: UInt32, alpha: UInt32) -> UInt32 {
        (Map3DColor.rgb(hex) & 0x00FF_FFFF) | (min(alpha, 255) << 24)
    }

    private static let upNormal = Map3DPoint(0, 1, 0)

    private static func vertex(_ point: Map3DPoint, color: UInt32) -> Map3DVertex {
        Map3DVertex(point, normal: upNormal, color: color)
    }

    private static func appendLine(_ a: Map3DPoint, _ b: Map3DPoint, color: UInt32, into out: inout [Map3DVertex]) {
        out.append(vertex(a, color: color))
        out.append(vertex(b, color: color))
    }

    private static func appendQuad(
        _ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint,
        color: UInt32, into out: inout [Map3DVertex]
    ) {
        out.append(vertex(a, color: color))
        out.append(vertex(b, color: color))
        out.append(vertex(c, color: color))
        out.append(vertex(a, color: color))
        out.append(vertex(c, color: color))
        out.append(vertex(d, color: color))
    }

    // MARK: - Station catchment radius ring (terrain-draped)

    /// Generates a terrain-draped translucent ground disc and crisp outer/inner
    /// perimeter rings showing a station's walking catchment radius (`Land.catchmentRadius`).
    public static func catchmentRing(
        around centre: PlanPoint,
        radiusMetres: Float = Float(Double(Land.catchmentRadius) / Double(WorldCoordinate.unitsPerMetre)),
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        style: CatchmentStyle,
        segments: Int = catchmentSegments
    ) -> Mesh {
        guard radiusMetres.isFinite, radiusMetres > 1, segments >= 12 else { return .empty }
        let base = space.point(WorldCoordinate(x: centre.x, y: centre.y))
        let discLift: Float = 0.55
        let ringLift: Float = 0.85

        let (fillVis, fillOcc, outerVis, outerOcc, innerVis, innerOcc): (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32) = switch style {
        case .placementValid:
            (
                rgba(0x28E0A8, alpha: 46),
                rgba(0x28E0A8, alpha: 18),
                rgba(0x32F5B8, alpha: 245),
                rgba(0x32F5B8, alpha: 110),
                rgba(0x74F8D2, alpha: 145),
                rgba(0x74F8D2, alpha: 52)
            )
        case .placementInvalid:
            (
                rgba(0xFF4D3D, alpha: 52),
                rgba(0xFF4D3D, alpha: 22),
                rgba(0xFF5A47, alpha: 245),
                rgba(0xFF5A47, alpha: 115),
                rgba(0xFF8A7A, alpha: 145),
                rgba(0xFF8A7A, alpha: 52)
            )
        case .selectedStation:
            (
                rgba(0x4FD1FF, alpha: 28),
                rgba(0x4FD1FF, alpha: 10),
                rgba(0x5EE0FF, alpha: 215),
                rgba(0x5EE0FF, alpha: 78),
                rgba(0x8BE9FF, alpha: 96),
                rgba(0x8BE9FF, alpha: 36)
            )
        }

        let centerGround = ground(base.x, base.z)
        let centerDisc = Map3DPoint(base.x, centerGround + discLift, base.z)
        let midRadius = radiusMetres * 0.5
        let innerBandRadius = max(radiusMetres - 4.0, radiusMetres * 0.94)

        var midDiscPts: [Map3DPoint] = []
        var innerBandPts: [Map3DPoint] = []
        var outerDiscPts: [Map3DPoint] = []
        var outerRingPts: [Map3DPoint] = []
        var midRingPts: [Map3DPoint] = []
        midDiscPts.reserveCapacity(segments)
        innerBandPts.reserveCapacity(segments)
        outerDiscPts.reserveCapacity(segments)
        outerRingPts.reserveCapacity(segments)
        midRingPts.reserveCapacity(segments)

        let step = Float.pi * 2 / Float(segments)
        for i in 0..<segments {
            let angle = Float(i) * step
            let cs = cosf(angle)
            let sn = sinf(angle)

            let mx = base.x + cs * midRadius
            let mz = base.z + sn * midRadius
            let my = ground(mx, mz)
            midDiscPts.append(Map3DPoint(mx, my + discLift, mz))
            midRingPts.append(Map3DPoint(mx, my + ringLift, mz))

            let bx = base.x + cs * innerBandRadius
            let bz = base.z + sn * innerBandRadius
            let by = ground(bx, bz)
            innerBandPts.append(Map3DPoint(bx, by + ringLift, bz))

            let ox = base.x + cs * radiusMetres
            let oz = base.z + sn * radiusMetres
            let oy = ground(ox, oz)
            outerDiscPts.append(Map3DPoint(ox, oy + discLift, oz))
            outerRingPts.append(Map3DPoint(ox, oy + ringLift, oz))
        }

        var visTri: [Map3DVertex] = []
        var occTri: [Map3DVertex] = []
        var visLine: [Map3DVertex] = []
        var occLine: [Map3DVertex] = []

        // Concentric translucent disc (inner fan + outer ring quads + bright rim ribbon).
        let rimVis = rgba(style == .placementInvalid ? 0xFF5A47 : (style == .placementValid ? 0x32F5B8 : 0x5EE0FF),
                          alpha: style == .selectedStation ? 108 : 152)
        let rimOcc = rgba(style == .placementInvalid ? 0xFF5A47 : (style == .placementValid ? 0x32F5B8 : 0x5EE0FF),
                          alpha: style == .selectedStation ? 36 : 56)

        for i in 0..<segments {
            let j = (i + 1) % segments
            // Center -> mid fan
            visTri.append(vertex(centerDisc, color: fillVis))
            visTri.append(vertex(midDiscPts[i], color: fillVis))
            visTri.append(vertex(midDiscPts[j], color: fillVis))
            occTri.append(vertex(centerDisc, color: fillOcc))
            occTri.append(vertex(midDiscPts[i], color: fillOcc))
            occTri.append(vertex(midDiscPts[j], color: fillOcc))

            // Mid -> outer quad
            appendQuad(midDiscPts[i], outerDiscPts[i], outerDiscPts[j], midDiscPts[j], color: fillVis, into: &visTri)
            appendQuad(midDiscPts[i], outerDiscPts[i], outerDiscPts[j], midDiscPts[j], color: fillOcc, into: &occTri)

            // Crisp outer border ribbon (makes the radius ring clearly readable from high altitude)
            appendQuad(innerBandPts[i], outerRingPts[i], outerRingPts[j], innerBandPts[j], color: rimVis, into: &visTri)
            appendQuad(innerBandPts[i], outerRingPts[i], outerRingPts[j], innerBandPts[j], color: rimOcc, into: &occTri)

            // Crisp outer perimeter line
            appendLine(outerRingPts[i], outerRingPts[j], color: outerVis, into: &visLine)
            appendLine(outerRingPts[i], outerRingPts[j], color: outerOcc, into: &occLine)

            // Subtle dashed half-radius reference ring (every other segment)
            if i % 2 == 0 {
                appendLine(midRingPts[i], midRingPts[j], color: innerVis, into: &visLine)
                appendLine(midRingPts[i], midRingPts[j], color: innerOcc, into: &occLine)
            }
        }

        return Mesh(
            visibleTriangles: visTri,
            occludedTriangles: occTri,
            visibleLines: visLine,
            occludedLines: occLine
        )
    }

    // MARK: - 3D station platform ghost + catchment ring

    /// Builds a combined 3D station placement preview: terrain-draped catchment
    /// radius ring plus a glowing ghost platform deck & canopy wireframe along `stretch`.
    public static func stationPlacement(
        stretch: (edge: TrackEdgeID, start: Int64, end: Int64),
        site: PlanPoint,
        in world: GameWorld,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        canBuild: Bool = true
    ) -> Mesh {
        let ring = catchmentRing(
            around: site,
            space: space,
            ground: ground,
            style: canBuild ? .placementValid : .placementInvalid
        )
        guard let geometry = world.trackGeometry(of: stretch.edge) else {
            return ring
        }
        let samples = max(4, min(16, Int((stretch.end - stretch.start) / (12 * WorldCoordinate.unitsPerMetre)) + 2))
        var pts: [Map3DPoint] = []
        pts.reserveCapacity(samples)
        let metre = Float(WorldCoordinate.unitsPerMetre)
        for i in 0..<samples {
            let frac = Double(i) / Double(samples - 1)
            let dist = stretch.start + Int64((Double(stretch.end - stretch.start) * frac).rounded())
            let loc = geometry.location(at: dist).position
            let flat = space.point(WorldCoordinate(x: loc.x, y: loc.y))
            let y = Float(loc.z) / metre + Map3DScene.railLift + 0.35
            pts.append(Map3DPoint(flat.x, y, flat.z))
        }
        let deckColor = canBuild ? rgba(0x2CF0B5, alpha: 132) : rgba(0xFF4D3D, alpha: 132)
        let deckOcc = canBuild ? rgba(0x2CF0B5, alpha: 52) : rgba(0xFF4D3D, alpha: 52)
        let lineVis = canBuild ? rgba(0x88FFE0, alpha: 250) : rgba(0xFF8A7A, alpha: 250)
        let lineOcc = canBuild ? rgba(0x88FFE0, alpha: 110) : rgba(0xFF8A7A, alpha: 110)

        var visTri: [Map3DVertex] = []
        var occTri: [Map3DVertex] = []
        var visLine: [Map3DVertex] = []
        var occLine: [Map3DVertex] = []

        let halfW: Float = 4.6
        let canopyH: Float = 3.8
        let (leftPts, rightPts) = offsetPolyline(pts, halfWidth: halfW)
        for i in 0..<(pts.count - 1) {
            let l0 = leftPts[i], l1 = leftPts[i + 1]
            let r0 = rightPts[i], r1 = rightPts[i + 1]
            appendQuad(l0, r0, r1, l1, color: deckColor, into: &visTri)
            appendQuad(l0, r0, r1, l1, color: deckOcc, into: &occTri)

            // Platform deck edges & raised canopy outline
            let lt0 = Map3DPoint(l0.x, l0.y + canopyH, l0.z)
            let lt1 = Map3DPoint(l1.x, l1.y + canopyH, l1.z)
            let rt0 = Map3DPoint(r0.x, r0.y + canopyH, r0.z)
            let rt1 = Map3DPoint(r1.x, r1.y + canopyH, r1.z)

            appendLine(l0, l1, color: lineVis, into: &visLine)
            appendLine(r0, r1, color: lineVis, into: &visLine)
            appendLine(lt0, lt1, color: lineVis, into: &visLine)
            appendLine(rt0, rt1, color: lineVis, into: &visLine)

            appendLine(l0, l1, color: lineOcc, into: &occLine)
            appendLine(r0, r1, color: lineOcc, into: &occLine)
            appendLine(lt0, lt1, color: lineOcc, into: &occLine)
            appendLine(rt0, rt1, color: lineOcc, into: &occLine)
        }
        if let lFirst = leftPts.first, let rFirst = rightPts.first,
           let lLast = leftPts.last, let rLast = rightPts.last {
            for (l, r) in [(lFirst, rFirst), (lLast, rLast)] {
                let lt = Map3DPoint(l.x, l.y + canopyH, l.z)
                let rt = Map3DPoint(r.x, r.y + canopyH, r.z)
                appendLine(l, r, color: lineVis, into: &visLine)
                appendLine(lt, rt, color: lineVis, into: &visLine)
                appendLine(l, lt, color: lineVis, into: &visLine)
                appendLine(r, rt, color: lineVis, into: &visLine)
                appendLine(l, r, color: lineOcc, into: &occLine)
                appendLine(lt, rt, color: lineOcc, into: &occLine)
            }
        }

        let platformMesh = Mesh(
            visibleTriangles: visTri,
            occludedTriangles: occTri,
            visibleLines: visLine,
            occludedLines: occLine
        )
        return .merging([ring, platformMesh])
    }

    // MARK: - Instant 0ms bridge for newly built tracks & platforms

    /// Playable 3D (Step 2): immediately draws any newly built track edges or
    /// platforms in `world` that are not yet baked into `renderedWorld`, so
    /// confirming track/station construction in 3D gives 0 ms visual feedback
    /// while `Map3DSceneCache` incrementally rebuilds the full 3D chunks.
    public static func pendingBuilt(
        in world: GameWorld,
        comparedTo renderedWorld: GameWorld,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground
    ) -> Mesh {
        let renderedEdges = Set(renderedWorld.network.edges.map(\.id))
        let renderedPlatforms = Set(renderedWorld.network.platforms)
        let newEdges = world.network.edges.filter { !renderedEdges.contains($0.id) }
        let newPlatforms = world.network.platforms.filter { !renderedPlatforms.contains($0) }
        guard !newEdges.isEmpty || !newPlatforms.isEmpty else { return .empty }

        var meshes: [Mesh] = []
        meshes.reserveCapacity(newEdges.count + newPlatforms.count)

        for edge in newEdges {
            guard let coords = world.trackGeometry(of: edge.id)?.points, coords.count >= 2 else { continue }
            meshes.append(trackRibbon(
                coordinates: coords,
                width: singleTrackWidth,
                isValid: true,
                space: space,
                ground: ground,
                drawsPiers: true,
                style: .justBuilt
            ))
        }

        let metre = Float(WorldCoordinate.unitsPerMetre)
        for platform in newPlatforms {
            guard let geometry = world.trackGeometry(of: platform.edge) else { continue }
            let samples = max(4, min(16, Int((platform.end - platform.start) / (12 * WorldCoordinate.unitsPerMetre)) + 2))
            var pts: [Map3DPoint] = []
            pts.reserveCapacity(samples)
            for i in 0..<samples {
                let frac = Double(i) / Double(samples - 1)
                let dist = platform.start + Int64((Double(platform.end - platform.start) * frac).rounded())
                let loc = geometry.location(at: dist).position
                let flat = space.point(WorldCoordinate(x: loc.x, y: loc.y))
                let y = Float(loc.z) / metre + Map3DScene.railLift + 0.35
                pts.append(Map3DPoint(flat.x, y, flat.z))
            }
            let (leftPts, rightPts) = offsetPolyline(pts, halfWidth: 4.6)
            var visTri: [Map3DVertex] = []
            var occTri: [Map3DVertex] = []
            var visLine: [Map3DVertex] = []
            var occLine: [Map3DVertex] = []
            let deckVis = rgba(0x78C8DC, alpha: 185)
            let deckOcc = rgba(0x78C8DC, alpha: 60)
            let lineVis = rgba(0xD8F8FF, alpha: 245)
            let lineOcc = rgba(0xD8F8FF, alpha: 96)
            let canopyH: Float = 3.8
            for i in 0..<(pts.count - 1) {
                let l0 = leftPts[i], l1 = leftPts[i + 1]
                let r0 = rightPts[i], r1 = rightPts[i + 1]
                appendQuad(l0, r0, r1, l1, color: deckVis, into: &visTri)
                appendQuad(l0, r0, r1, l1, color: deckOcc, into: &occTri)
                let lt0 = Map3DPoint(l0.x, l0.y + canopyH, l0.z)
                let lt1 = Map3DPoint(l1.x, l1.y + canopyH, l1.z)
                let rt0 = Map3DPoint(r0.x, r0.y + canopyH, r0.z)
                let rt1 = Map3DPoint(r1.x, r1.y + canopyH, r1.z)
                appendLine(l0, l1, color: lineVis, into: &visLine)
                appendLine(r0, r1, color: lineVis, into: &visLine)
                appendLine(lt0, lt1, color: lineVis, into: &visLine)
                appendLine(rt0, rt1, color: lineVis, into: &visLine)
                appendLine(l0, l1, color: lineOcc, into: &occLine)
                appendLine(r0, r1, color: lineOcc, into: &occLine)
            }
            meshes.append(Mesh(
                visibleTriangles: visTri,
                occludedTriangles: occTri,
                visibleLines: visLine,
                occludedLines: occLine
            ))
        }

        return .merging(meshes)
    }

    /// Lightweight connecting guide shown during the single frame while
    /// `GameSession.networkPreview` finishes planning a newly picked pair of ends.
    public static func pendingGuide(
        from start: WorldCoordinate,
        to end: WorldCoordinate,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground
    ) -> Mesh {
        let a = trackBeacon(at: start, space: space, ground: ground, isValid: true)
        let b = trackBeacon(at: end, space: space, ground: ground, isValid: true)
        let ribbon = trackRibbon(
            coordinates: [start, end],
            width: singleTrackWidth * 0.75,
            isValid: true,
            space: space,
            ground: ground,
            drawsPiers: false
        )
        return .merging([ribbon, a, b])
    }

    // MARK: - 3D track start beacon & ghost track ribbon

    /// Glowing 3D ground halo and vertical beacon marking the first tapped end
    /// of a track stretch before the second end is chosen.
    public static func trackBeacon(
        at coordinate: WorldCoordinate,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        isValid: Bool = true
    ) -> Mesh {
        let flat = space.point(WorldCoordinate(x: coordinate.x, y: coordinate.y))
        let metre = Float(WorldCoordinate.unitsPerMetre)
        let groundY = ground(flat.x, flat.z)
        let railY = max(Float(coordinate.z) / metre + Map3DScene.railLift, groundY + 0.45)

        let visColor = isValid ? rgba(0x36E8FF, alpha: 245) : rgba(0xFF5A47, alpha: 245)
        let occColor = isValid ? rgba(0x36E8FF, alpha: 115) : rgba(0xFF5A47, alpha: 115)
        let fillVis = isValid ? rgba(0x36E8FF, alpha: 96) : rgba(0xFF5A47, alpha: 96)
        let fillOcc = isValid ? rgba(0x36E8FF, alpha: 40) : rgba(0xFF5A47, alpha: 40)

        var visTri: [Map3DVertex] = []
        var occTri: [Map3DVertex] = []
        var visLine: [Map3DVertex] = []
        var occLine: [Map3DVertex] = []

        // Vertical beacon pole from ground up to 14 m above rail height.
        let basePt = Map3DPoint(flat.x, min(groundY, railY), flat.z)
        let topPt = Map3DPoint(flat.x, railY + 14, flat.z)
        appendLine(basePt, topPt, color: visColor, into: &visLine)
        appendLine(basePt, topPt, color: occColor, into: &occLine)

        // Concentric halo rings around the anchor point.
        let segs = 24
        let innerR: Float = 4.5
        let outerR: Float = 9.0
        let step = Float.pi * 2 / Float(segs)
        let centerPt = Map3DPoint(flat.x, railY + 0.25, flat.z)
        var innerPts: [Map3DPoint] = []
        var outerPts: [Map3DPoint] = []
        for i in 0..<segs {
            let a = Float(i) * step
            let c = cosf(a), s = sinf(a)
            innerPts.append(Map3DPoint(flat.x + c * innerR, railY + 0.25, flat.z + s * innerR))
            outerPts.append(Map3DPoint(flat.x + c * outerR, railY + 0.25, flat.z + s * outerR))
        }
        for i in 0..<segs {
            let j = (i + 1) % segs
            visTri.append(vertex(centerPt, color: fillVis))
            visTri.append(vertex(innerPts[i], color: fillVis))
            visTri.append(vertex(innerPts[j], color: fillVis))
            occTri.append(vertex(centerPt, color: fillOcc))
            occTri.append(vertex(innerPts[i], color: fillOcc))
            occTri.append(vertex(innerPts[j], color: fillOcc))

            appendLine(innerPts[i], innerPts[j], color: visColor, into: &visLine)
            appendLine(outerPts[i], outerPts[j], color: visColor, into: &visLine)
            appendLine(innerPts[i], innerPts[j], color: occColor, into: &occLine)
            appendLine(outerPts[i], outerPts[j], color: occColor, into: &occLine)
        }

        return Mesh(
            visibleTriangles: visTri,
            occludedTriangles: occTri,
            visibleLines: visLine,
            occludedLines: occLine
        )
    }

    /// Builds the full 3D track-laying ghost preview: glowing rail ribbon,
    /// cross-ties, elevated bridge/viaduct ghost piers, underground see-through
    /// pass, crossovers, and start/end beacons.
    public static func trackPreview(
        _ preview: NetworkPreview,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        isDouble: Bool = false
    ) -> Mesh {
        guard preview.points.count >= 2 else { return .empty }
        let isValid = preview.problem == nil && preview.cost != nil
        var meshes: [Mesh] = []

        // Main ghost track ribbon (valid emerald-cyan vs invalid coral-red).
        let mainWidth = (preview.tracedDouble ?? isDouble) ? doubleTrackWidth : singleTrackWidth
        meshes.append(trackRibbon(
            coordinates: preview.points,
            width: mainWidth,
            isValid: isValid,
            space: space,
            ground: ground,
            drawsPiers: true
        ))

        // Crossovers for double-track junctions.
        for crossover in preview.crossovers where crossover.count >= 2 {
            meshes.append(trackRibbon(
                coordinates: crossover,
                width: singleTrackWidth * 0.85,
                isValid: isValid,
                space: space,
                ground: ground,
                drawsPiers: false
            ))
        }

        // Unbuilt traced remainder shown in warning coral-red.
        if preview.unbuilt.count >= 2 {
            meshes.append(trackRibbon(
                coordinates: preview.unbuilt,
                width: singleTrackWidth,
                isValid: false,
                space: space,
                ground: ground,
                drawsPiers: false
            ))
        }

        if let first = preview.points.first {
            meshes.append(trackBeacon(at: first, space: space, ground: ground, isValid: isValid))
        }
        if let last = preview.points.last {
            meshes.append(trackBeacon(at: last, space: space, ground: ground, isValid: isValid))
        }

        return .merging(meshes)
    }

    private enum RibbonStyle {
        case ghost
        case justBuilt
    }

    private static func trackRibbon(
        coordinates: [WorldCoordinate],
        width: Float,
        isValid: Bool,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        drawsPiers: Bool,
        style: RibbonStyle = .ghost
    ) -> Mesh {
        let metre = Float(WorldCoordinate.unitsPerMetre)
        let pts: [Map3DPoint] = coordinates.map { coord in
            let flat = space.point(WorldCoordinate(x: coord.x, y: coord.y))
            let railY = Float(coord.z) / metre + Map3DScene.railLift + 0.25
            return Map3DPoint(flat.x, railY, flat.z)
        }
        guard pts.count >= 2 else { return .empty }

        let (leftPts, rightPts) = offsetPolyline(pts, halfWidth: width * 0.5)
        let segCount = pts.count - 1
        var visTri: [Map3DVertex] = []
        var occTri: [Map3DVertex] = []
        var visLine: [Map3DVertex] = []
        var occLine: [Map3DVertex] = []
        visTri.reserveCapacity(segCount * 6)
        occTri.reserveCapacity(segCount * 6)
        visLine.reserveCapacity(segCount * 8)
        occLine.reserveCapacity(segCount * 8)

        let fillHex: UInt32 = style == .justBuilt ? 0x6BBED0 : (isValid ? 0x2CE6A8 : 0xFF4D3D)
        let lineHex: UInt32 = style == .justBuilt ? 0xE2FAFF : (isValid ? 0x7EFFE0 : 0xFF8A7A)
        let pierHex: UInt32 = style == .justBuilt ? 0xA8C4D0 : (isValid ? 0x4FD1FF : 0xFF6B57)

        var distanceAccum: Float = 0
        var nextSleeper: Float = sleeperSpacingMetres * 0.5
        var nextPier: Float = pierSpacingMetres * 0.5

        for i in 0..<(pts.count - 1) {
            let p0 = pts[i], p1 = pts[i + 1]
            let l0 = leftPts[i], l1 = leftPts[i + 1]
            let r0 = rightPts[i], r1 = rightPts[i + 1]

            let midX = (p0.x + p1.x) * 0.5
            let midZ = (p0.z + p1.z) * 0.5
            let midY = (p0.y + p1.y) * 0.5
            let gY = ground(midX, midZ)
            let isTunnel = midY < gY - 1.5
            let isElevated = midY > gY + 2.5

            // Boost see-through alpha for underground tunnels so their path reads clearly;
            // newly built edges render firmer so they read as solid immediately while 3D chunks bake.
            let baseVisAlpha: UInt32 = style == .justBuilt ? (isTunnel ? 96 : 196) : (isTunnel ? 86 : 124)
            let triVisColor = rgba(fillHex, alpha: baseVisAlpha)
            let triOccColor = rgba(fillHex, alpha: isTunnel ? 96 : 44)
            let lineVisColor = rgba(lineHex, alpha: 245)
            let lineOccColor = rgba(lineHex, alpha: isTunnel ? 168 : 96)

            appendQuad(l0, r0, r1, l1, color: triVisColor, into: &visTri)
            appendQuad(l0, r0, r1, l1, color: triOccColor, into: &occTri)

            // Twin outer rail glow lines + centreline guide
            appendLine(l0, l1, color: lineVisColor, into: &visLine)
            appendLine(r0, r1, color: lineVisColor, into: &visLine)
            appendLine(l0, l1, color: lineOccColor, into: &occLine)
            appendLine(r0, r1, color: lineOccColor, into: &occLine)

            let segDx = p1.x - p0.x
            let segDz = p1.z - p0.z
            let segLen = sqrtf(segDx * segDx + segDz * segDz)
            guard segLen > 0.01 else { continue }

            // Cross-tie sleeper ticks along the ghost ribbon.
            while nextSleeper <= distanceAccum + segLen {
                let t = (nextSleeper - distanceAccum) / segLen
                let lx = l0.x + (l1.x - l0.x) * t
                let ly = l0.y + (l1.y - l0.y) * t
                let lz = l0.z + (l1.z - l0.z) * t
                let rx = r0.x + (r1.x - r0.x) * t
                let ry = r0.y + (r1.y - r0.y) * t
                let rz = r0.z + (r1.z - r0.z) * t
                let a = Map3DPoint(lx, ly + 0.05, lz)
                let b = Map3DPoint(rx, ry + 0.05, rz)
                appendLine(a, b, color: lineVisColor, into: &visLine)
                appendLine(a, b, color: lineOccColor, into: &occLine)
                nextSleeper += sleeperSpacingMetres
            }

            // Elevated viaduct / bridge ghost piers dropping straight down to terrain.
            if drawsPiers && isElevated {
                while nextPier <= distanceAccum + segLen {
                    let t = (nextPier - distanceAccum) / segLen
                    let px = p0.x + (p1.x - p0.x) * t
                    let py = p0.y + (p1.y - p0.y) * t
                    let pz = p0.z + (p1.z - p0.z) * t
                    let pgY = ground(px, pz)
                    if py > pgY + 2.0 {
                        let top = Map3DPoint(px, py, pz)
                        let foot = Map3DPoint(px, pgY, pz)
                        appendLine(top, foot, color: rgba(pierHex, alpha: 220), into: &visLine)
                        appendLine(top, foot, color: rgba(pierHex, alpha: 80), into: &occLine)
                    }
                    nextPier += pierSpacingMetres
                }
            } else {
                while nextPier <= distanceAccum + segLen {
                    nextPier += pierSpacingMetres
                }
            }

            distanceAccum += segLen
        }

        return Mesh(
            visibleTriangles: visTri,
            occludedTriangles: occTri,
            visibleLines: visLine,
            occludedLines: occLine
        )
    }

    private static func offsetPolyline(_ points: [Map3DPoint], halfWidth: Float) -> ([Map3DPoint], [Map3DPoint]) {
        var left: [Map3DPoint] = []
        var right: [Map3DPoint] = []
        left.reserveCapacity(points.count)
        right.reserveCapacity(points.count)

        for i in 0..<points.count {
            let prev = points[max(0, i - 1)]
            let next = points[min(points.count - 1, i + 1)]
            let dx = next.x - prev.x
            let dz = next.z - prev.z
            let len = sqrtf(dx * dx + dz * dz)
            let nx: Float
            let nz: Float
            if len > 1e-4 {
                nx = -dz / len
                nz = dx / len
            } else {
                nx = 1
                nz = 0
            }
            let p = points[i]
            left.append(Map3DPoint(p.x + nx * halfWidth, p.y, p.z + nz * halfWidth))
            right.append(Map3DPoint(p.x - nx * halfWidth, p.y, p.z - nz * halfWidth))
        }
        return (left, right)
    }

    // MARK: - 3D inspection cards for ferry piers & cableway stops

    /// Builds a 3D wireframe and info card for a tapped 3D ferry pier pin.
    public static func inspectFerryPier(
        route: FerryRoute,
        at pierPoint: PlanPoint,
        in world: GameWorld,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        language: DisplayLanguage
    ) -> Map3DBuildingCard {
        let pt = space.point(WorldCoordinate(x: pierPoint.x, y: pierPoint.y))
        let y = ground(pt.x, pt.z)
        let footprint = Map3DBuildingWireframe.rectangleFootprint(centerX: pt.x, centerZ: pt.z, width: 10, depth: 10)
        let wireframe = Map3DBuildingWireframe.build(footprint: footprint, ground: y, height: 4.5, style: .selection)
        let routeName = FerryText.name(route.id, in: language)
        let headway = route.service.averageMinutes
        let metrics = language.text(
            "\(route.piers.count) piers · every \(headway) min · \(route.boats) boats",
            "\(route.piers.count) 座碼頭 · 每 \(headway) 分 · \(route.boats) 艘船"
        )
        let linkedStation = route.transfer?.station
        let subtitle: String? = linkedStation.flatMap { world.station(id: $0) }.map {
            language.text("Transfer: \($0.name)", "轉乘：\($0.name)")
        }
        return Map3DBuildingCard(
            id: "ferry-pier-\(route.id.rawValue)-\(pierPoint.x)-\(pierPoint.y)",
            title: routeName,
            category: .transport,
            categoryLabel: language.text("Ferry Pier", "渡輪碼頭"),
            floors: 1,
            floorsEstimated: false,
            heightMetres: 4.5,
            metricsText: metrics,
            subtitle: subtitle,
            demolitionNotice: nil,
            isDemolitionPreview: false,
            anchor: Map3DPoint(pt.x, y + 4.5, pt.z),
            wireframe: wireframe,
            busRouteID: nil,
            linkedStationID: linkedStation
        )
    }

    /// Builds a 3D wireframe and info card for a tapped 3D cableway station pin.
    public static func inspectCablewayStop(
        cableway: Cableway,
        at stopPoint: PlanPoint,
        in world: GameWorld,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        language: DisplayLanguage
    ) -> Map3DBuildingCard {
        let pt = space.point(WorldCoordinate(x: stopPoint.x, y: stopPoint.y))
        let y = ground(pt.x, pt.z)
        let footprint = Map3DBuildingWireframe.rectangleFootprint(centerX: pt.x, centerZ: pt.z, width: 12, depth: 12)
        let wireframe = Map3DBuildingWireframe.build(footprint: footprint, ground: y, height: 6.5, style: .selection)
        let name = CablewayText.name(cableway, in: language)
        let boardingCount = cableway.stops.filter(\.boards).count
        let kindLabel = cableway.kind == .aerial
            ? language.text("Gondola", "空中纜車")
            : language.text("Funicular", "登山纜車")
        let metrics = language.text(
            "\(kindLabel) · \(boardingCount) stations",
            "\(kindLabel) · \(boardingCount) 座車站"
        )
        let linkedStation = cableway.transfer?.station
        let subtitle: String? = linkedStation.flatMap { world.station(id: $0) }.map {
            language.text("Transfer: \($0.name)", "轉乘：\($0.name)")
        }
        return Map3DBuildingCard(
            id: "cableway-stop-\(cableway.id.rawValue)-\(stopPoint.x)-\(stopPoint.y)",
            title: name,
            category: .transport,
            categoryLabel: language.text("Cableway", "纜車站"),
            floors: 2,
            floorsEstimated: false,
            heightMetres: 6.5,
            metricsText: metrics,
            subtitle: subtitle,
            demolitionNotice: nil,
            isDemolitionPreview: false,
            anchor: Map3DPoint(pt.x, y + 6.5, pt.z),
            wireframe: wireframe,
            busRouteID: nil,
            linkedStationID: linkedStation
        )
    }
}

/// Playable 3D (Step 2): unified, performance-budgeted 3D stop pin projection
/// covering railway stations, bus stops, ferry piers, and cableway stations.
/// Keeps SwiftUI overlay work O(1) even on large maps by enforcing distance-tiered
/// LOD (railway stations hide close-up where 3D platforms are unmistakable),
/// a hard total on-screen cap, and hub screen-space deduplication.
public enum Map3DTransitMarks {
    /// What kind of transit stop a 3D pin represents, carrying its tap target.
    public enum Target: Equatable, Sendable {
        case railStation(StationID)
        case busStop(route: BusRouteID, point: PlanPoint)
        case ferryPier(route: FerryRouteID, point: PlanPoint)
        case cablewayStop(cableway: CablewayID, point: PlanPoint)

        /// Display priority when two stops sit on the same screen pixel (lower wins).
        public var priority: Int {
            switch self {
            case .railStation: 0
            case .ferryPier: 1
            case .cablewayStop: 2
            case .busStop: 3
            }
        }
    }

    public struct Anchor: Equatable, Sendable, Identifiable {
        public let id: String
        public let target: Target
        public let label: String
        public let lineID: LineID?
        public let position: Map3DPoint

        public init(id: String, target: Target, label: String, lineID: LineID?, position: Map3DPoint) {
            self.id = id
            self.target = target
            self.label = label
            self.lineID = lineID
            self.position = position
        }
    }

    public struct Placed: Equatable, Sendable, Identifiable {
        public let anchor: Anchor
        public let x: Float
        public let y: Float
        public let named: Bool

        public var id: String { anchor.id }

        public init(anchor: Anchor, x: Float, y: Float, named: Bool) {
            self.anchor = anchor
            self.x = x
            self.y = y
            self.named = named
        }
    }

    /// Hard total cap on simultaneous SwiftUI transit pins on screen to guarantee
    /// smooth frame pacing regardless of how many stops exist across the map.
    public static let maxTotalVisible = 16
    public static let maxRailVisible = 8
    public static let maxBusVisible = 10
    public static let maxFerryVisible = 6
    public static let maxCablewayVisible = 6
    /// Minimum screen separation (points) between any two transit pins.
    public static let minSeparationPoints: Float = 26

    /// Distance thresholds (metres from camera eye) per transit mode:
    /// - Rail stations stay hidden close up (< 550 m) so 3D station buildings
    ///   and platforms remain unobstructed, appearing from bird's-eye height.
    public static let railMinDistance: Float = 550
    public static let railNamedMaxDistance: Float = 2_400
    public static let railMaxDistance: Float = 3_600

    public static let busNamedMaxDistance: Float = 650
    public static let busMaxDistance: Float = 1_800

    public static let ferryNamedMaxDistance: Float = 1_100
    public static let ferryMaxDistance: Float = 2_600

    public static let cablewayNamedMaxDistance: Float = 1_100
    public static let cablewayMaxDistance: Float = 2_600

    /// Collects 3D world anchors for all player transit stops in `world`.
    public static func anchors(
        in world: GameWorld,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        busRoads: BusRoads? = nil,
        realBuses: RealBusLibrary? = nil,
        language: DisplayLanguage
    ) -> [Anchor] {
        var result: [Anchor] = []
        let frame = RealWorldFrame(world: world)

        // 1. Railway stations (non-depot passenger stations).
        for station in world.stations where !station.isDepot {
            let flat = space.point(WorldCoordinate(x: station.location.x, y: station.location.y))
            let y = ground(flat.x, flat.z) + 18
            let lineID = world.lines(callingAt: station.id).first?.id
            result.append(Anchor(
                id: "rail-\(station.id.rawValue)",
                target: .railStation(station.id),
                label: station.name,
                lineID: lineID,
                position: Map3DPoint(flat.x, y, flat.z)
            ))
        }

        // 2. Player bus route stops (road-snapped when BusRoads is available).
        for route in world.busRoutes {
            let lineID = route.station.flatMap { world.lines(callingAt: $0).first?.id }
            let points = Map3DBuildingInspector.stopPoints(for: route, in: world, busRoads: busRoads)
            let fallbackName = BusRouteText.name(route.id, city: route.station == nil, in: language)
            for (index, stopPoint) in points.enumerated() {
                let flat = space.point(WorldCoordinate(x: stopPoint.x, y: stopPoint.y))
                let y = ground(flat.x, flat.z) + 8
                let realName = frame.flatMap {
                    realBuses?.stops(around: stopPoint, frame: $0, within: 80).nearest(to: stopPoint, within: 80)?.name
                }
                let label = realName ?? "\(fallbackName) #\(index + 1)"
                result.append(Anchor(
                    id: "bus-\(route.id.rawValue)-\(index)",
                    target: .busStop(route: route.id, point: stopPoint),
                    label: label,
                    lineID: lineID,
                    position: Map3DPoint(flat.x, y, flat.z)
                ))
            }
        }

        // 3. Player ferry route piers.
        for route in world.ferryRoutes {
            let name = FerryText.name(route.id, in: language)
            let lineID = route.transfer.flatMap { world.lines(callingAt: $0.station).first?.id }
            for (index, pier) in route.piers.enumerated() {
                let point = pier.middle
                let flat = space.point(WorldCoordinate(x: point.x, y: point.y))
                let y = ground(flat.x, flat.z) + 11
                let label = route.piers.count > 1 ? "\(name) #\(index + 1)" : name
                result.append(Anchor(
                    id: "ferry-\(route.id.rawValue)-\(index)",
                    target: .ferryPier(route: route.id, point: point),
                    label: label,
                    lineID: lineID,
                    position: Map3DPoint(flat.x, y, flat.z)
                ))
            }
        }

        // 4. Player cableway boarding stations (skipping non-boarding angle towers).
        for cableway in world.cableways {
            let name = CablewayText.name(cableway, in: language)
            let lineID = cableway.transfer.flatMap { world.lines(callingAt: $0.station).first?.id }
            var stationIndex = 0
            for stop in cableway.stops where stop.boards {
                stationIndex += 1
                let point = stop.cell.middle
                let flat = space.point(WorldCoordinate(x: point.x, y: point.y))
                let y = ground(flat.x, flat.z) + 14
                let label = "\(name) #\(stationIndex)"
                result.append(Anchor(
                    id: "cable-\(cableway.id.rawValue)-\(stationIndex)",
                    target: .cablewayStop(cableway: cableway.id, point: point),
                    label: label,
                    lineID: lineID,
                    position: Map3DPoint(flat.x, y, flat.z)
                ))
            }
        }

        return result
    }

    /// Projects `anchors` through `camera` with distance-tiered LOD, per-mode
    /// soft caps, a hard total cap (`maxTotalVisible`), and hub deduplication.
    public static func layout(
        anchors: [Anchor],
        camera: Map3DCamera,
        clearTop: Float = 96,
        clearBottom: Float = 76,
        clearLeading: Float = 18,
        clearTrailing: Float = 18,
        totalLimit: Int = maxTotalVisible
    ) -> [Placed] {
        guard !anchors.isEmpty, totalLimit > 0, camera.viewport.width > 0, camera.viewport.height > 0 else {
            return []
        }
        let matrix = camera.viewProjection
        let eye = camera.eye
        let minX = clearLeading
        let maxX = camera.viewport.width - clearTrailing
        let minY = clearTop
        let maxY = camera.viewport.height - clearBottom

        struct Candidate {
            let anchor: Anchor
            let x: Float
            let y: Float
            let dist: Float
            let named: Bool
        }

        var candidates: [Candidate] = []
        for anchor in anchors {
            let dist = (anchor.position - eye).length
            let named: Bool
            switch anchor.target {
            case .railStation:
                guard dist >= railMinDistance, dist <= railMaxDistance else { continue }
                named = dist <= railNamedMaxDistance
            case .busStop:
                guard dist <= busMaxDistance else { continue }
                named = dist <= busNamedMaxDistance
            case .ferryPier:
                guard dist <= ferryMaxDistance else { continue }
                named = dist <= ferryNamedMaxDistance
            case .cablewayStop:
                guard dist <= cablewayMaxDistance else { continue }
                named = dist <= cablewayNamedMaxDistance
            }
            guard let pt = camera.screenPoint(of: anchor.position, through: matrix),
                  pt.x >= minX, pt.x <= maxX, pt.y >= minY, pt.y <= maxY
            else { continue }
            candidates.append(Candidate(
                anchor: anchor,
                x: pt.x.rounded(),
                y: pt.y.rounded(),
                dist: dist,
                named: named
            ))
        }

        // Priority first for hub overlap resolution, then nearest to camera eye.
        candidates.sort {
            if $0.anchor.target.priority != $1.anchor.target.priority {
                return $0.anchor.target.priority < $1.anchor.target.priority
            }
            return $0.dist < $1.dist
        }

        let sepSq = minSeparationPoints * minSeparationPoints
        var railCount = 0, busCount = 0, ferryCount = 0, cableCount = 0
        var placed: [Placed] = []
        placed.reserveCapacity(min(totalLimit, candidates.count))

        for item in candidates {
            guard placed.count < totalLimit else { break }
            switch item.anchor.target {
            case .railStation:
                guard railCount < maxRailVisible else { continue }
            case .busStop:
                guard busCount < maxBusVisible else { continue }
            case .ferryPier:
                guard ferryCount < maxFerryVisible else { continue }
            case .cablewayStop:
                guard cableCount < maxCablewayVisible else { continue }
            }
            let overlaps = placed.contains { existing in
                let dx = existing.x - item.x
                let dy = existing.y - item.y
                return dx * dx + dy * dy < sepSq
            }
            if overlaps { continue }
            placed.append(Placed(anchor: item.anchor, x: item.x, y: item.y, named: item.named))
            switch item.anchor.target {
            case .railStation: railCount += 1
            case .busStop: busCount += 1
            case .ferryPier: ferryCount += 1
            case .cablewayStop: cableCount += 1
            }
        }
        return placed
    }
}
