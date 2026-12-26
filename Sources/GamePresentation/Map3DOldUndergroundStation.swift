import Foundation
import GameCore
import Map3DMeshData

/// Decision 1241: the generic underground station kit
/// (`old-port-station-underground-2026-11/revision-4`), decoded from
/// ``Map3DOldUndergroundStationMesh`` with zero dropped faces, palette-strict
/// ``Map3DPalette`` materials, `shadedGlass` marked as glass (`trainGlass`),
/// glowing `tunnelLamp` luminaires, modular arbitrary-depth street entrances,
/// B2 vaulted domes with B1 mezzanine avoidance (`dome-side-seal`), concourses
/// (`hall-s` / `hall-l`), and modular 20 m island platform units (`platform-wide`).
///
/// Model space is right-handed metres (`+x` along track/stair descent, `+y` left,
/// `+z` up; vertex coordinates encoded in centimetres with `perMetre = 100`).
public enum Map3DOldUndergroundStation {
    /// Every node key stored in ``Map3DOldUndergroundStationMesh/encoded``.
    public enum Node: String, CaseIterable, Sendable {
        case entranceTop = "entrance-top"
        case entranceMid = "entrance-mid"
        case entranceBottom = "entrance-bottom"
        case entranceFarTop = "entrance-far-top"
        case entranceFarMid = "entrance-far-mid"
        case entranceFarBottom = "entrance-far-bottom"

        case hallSBody = "hall-s-body"
        case hallSRoof = "hall-s-roof"
        case hallSFarBody = "hall-s-far-body"
        case hallSFarRoof = "hall-s-far-roof"

        case hallLBody = "hall-l-body"
        case hallLRoof = "hall-l-roof"
        case hallLFarBody = "hall-l-far-body"
        case hallLFarRoof = "hall-l-far-roof"

        case domeB1Body = "dome-b1-body"
        case domeB1Roof = "dome-b1-roof"
        case domeB1FarBody = "dome-b1-far-body"
        case domeB1FarRoof = "dome-b1-far-roof"

        case domeB2Body = "dome-b2-body"
        case domeB2Roof = "dome-b2-roof"
        case domeB2EscalatorBottom = "dome-b2-escalator-bottom"
        case domeB2EscalatorMid = "dome-b2-escalator-mid"
        case domeB2EscalatorTop = "dome-b2-escalator-top"

        case domeB2FarBody = "dome-b2-far-body"
        case domeB2FarRoof = "dome-b2-far-roof"
        case domeB2FarEscalatorBottom = "dome-b2-far-escalator-bottom"
        case domeB2FarEscalatorMid = "dome-b2-far-escalator-mid"
        case domeB2FarEscalatorTop = "dome-b2-far-escalator-top"

        case domeB2ExtBody = "dome-b2-ext-body"
        case domeB2ExtRoof = "dome-b2-ext-roof"

        case domeSideSealMinusY = "dome-side-seal-minus-y"
        case domeSideSealPlusY = "dome-side-seal-plus-y"
        case domeSideSealFarMinusY = "dome-side-seal-far-minus-y"
        case domeSideSealFarPlusY = "dome-side-seal-far-plus-y"

        case platformWide = "platform-wide"
    }

    public enum HallSize: Sendable {
        case small
        case large
    }

    /// Palette indices matching `report.json` (`materials` 0...15), every colour
    /// taken directly from ``Map3DPalette``.
    public static let meshPalette: [UInt32] = [
        Map3DPalette.tunnelWall,          // 0: tunnelWall
        Map3DPalette.tunnelLining,        // 1: tunnelLining
        Map3DPalette.platformEdge,        // 2: platformEdge
        Map3DPalette.tunnelLamp,          // 3: tunnelLamp (glows)
        Map3DPalette.timber,              // 4: timber
        Map3DPalette.trainRed,            // 5: trainRed
        Map3DPalette.steel,               // 6: steel
        Map3DPalette.concrete,            // 7: concrete
        Map3DPalette.dark,                // 8: dark
        Map3DPalette.playerRim,           // 9: playerRim
        Map3DPalette.tileWhite,           // 10: tileWhite
        Map3DPalette.glazing,             // 11: glazing
        Map3DPalette.stone,               // 12: stone
        Map3DPalette.cityRoofs[3].color,  // 13: signGreen (#3C8A5A)
        Map3DPalette.tankSteel,           // 14: tankSteel
        Map3DPalette.shadedGlass,         // 15: shadedGlass (extras.glass == true)
    ]

    public static let lampIndex = 3
    public static let shadedGlassIndex = 15

    // MARK: - Geometric Contracts (`report.json` alongtheline.station_connectors.v1)

    /// Ground cutout rectangle `(minX, maxX, minY, maxY)` in entrance model space (metres).
    public static let entranceGroundCutout: (minX: Float, maxX: Float, minY: Float, maxY: Float) = (-3.75, 0.0, -0.80, 0.80)
    /// Above-ground pavilion envelope `(minX, maxX, minY, maxY)` in entrance model space (metres).
    public static let entrancePavilionBounds: (minX: Float, maxX: Float, minY: Float, maxY: Float) = (-5.0, 0.0, -1.0, 1.0)
    /// Minimum vertical headroom preserved across sheared/modular entrance stairways.
    public static let entranceMinHeadroom: Float = 2.18
    public static let entranceStandardMidDrop: Float = 2.50
    public static let entranceStandardMidDX: Float = 3.75
    public static let entranceTopDrop: Float = 2.50
    public static let entranceBottomDX: Float = 2.25
    public static let entranceThresholdLift: Float = 0.06
    public static let entranceApronEndX: Float = -3.75

    /// Standard vaulted B2 unit dimensions (metres).
    public static let domeBayLength: Float = 20.0
    public static let domeOuterWidth: Float = 17.84
    public static let domeRailLocalZ: Float = 0.80
    public static let domePlatformLocalZ: Float = 2.00
    public static let domeRoofBaseZ: Float = 7.00
    public static let domeRoofCrownZ: Float = 11.80
    public static let domeWallTopZ: Float = 7.12
    public static let domeB1WidthSpan: Float = 50.0
    public static let domeB1RoofTopZ: Float = 13.42

    /// Standard island platform-wide unit dimensions (metres).
    public static let platformWideLength: Float = 20.0
    public static let platformWideWidth: Float = 7.8
    public static let platformWideHeight: Float = 4.85

    /// Inner vault arch profile `(y, z)` at bay ends for sealing above flat `ceiling` head wall.
    static let domeArchProfile: [(y: Float, z: Float)] = [
        (-8.56, 7.00), (-8.04, 8.58), (-6.56, 9.97), (-4.28, 11.00), (-2.22, 11.46),
        (2.22, 11.46), (4.28, 11.00), (6.56, 9.97), (8.04, 8.58), (8.56, 7.00),
    ]

    // MARK: - Decoded Node Cache

    private static let decodedNodes: [Node: Map3DModelPack.Model] = {
        var result: [Node: Map3DModelPack.Model] = [:]
        for node in Node.allCases {
            guard let text = Map3DOldUndergroundStationMesh.encoded[node.rawValue],
                  let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
                  let model = Map3DRedCommuter.decodedMesh([UInt8](data), named: node.rawValue, palette: meshPalette,
                                                           glass: shadedGlassIndex, lamps: [lampIndex], perMetre: 100,
                                                           smooth: false) else { continue }
            // Preserve glass tagging even on underside edges of the thin glass panes when desired,
            // while Map3DRedCommuter already marks all non-downward (`nz >= -0.3`) shadedGlass faces.
            result[node] = model
        }
        return result
    }()

    /// Decoded model for `node`, cached across calls; `nil` only if missing.
    public static func model(_ node: Node) -> Map3DModelPack.Model? {
        decodedNodes[node]
    }

    // MARK: - Modular Entrance Plan & Shear (`report.json`)

    /// Modular assembly plan for an entrance descending `depth` metres from street `z = 0`.
    public struct EntranceDepthPlan: Equatable, Sendable {
        public let depth: Float
        public let fullMidCount: Int
        public let remainder: Float
        public let shearFactor: Float
        public let bottomOffset: Map3DPoint
        public let exitX: Float

        public init(depth: Float) {
            let clamped = max(2.60, depth)
            self.depth = clamped
            let midDrop = max(0, clamped - Map3DOldUndergroundStation.entranceTopDrop)
            var count = Int(floor((midDrop + 1e-4) / Map3DOldUndergroundStation.entranceStandardMidDrop))
            var rem = midDrop - Float(count) * Map3DOldUndergroundStation.entranceStandardMidDrop
            if rem < 1e-3 { rem = 0 }
            if rem > Map3DOldUndergroundStation.entranceStandardMidDrop - 1e-3 {
                count += 1
                rem = 0
            }
            self.fullMidCount = count
            self.remainder = rem
            let f = rem / Map3DOldUndergroundStation.entranceStandardMidDrop
            self.shearFactor = f
            let steps = Float(count - 1) + (rem > 0 ? f : 0)
            let dx = steps * Map3DOldUndergroundStation.entranceStandardMidDX
            let dz = -steps * Map3DOldUndergroundStation.entranceStandardMidDrop
            self.bottomOffset = Map3DPoint(dx, 0, dz)
            self.exitX = dx + 6.00
        }
    }

    /// Headroom-preserving vertical shear for `-mid` remainder `r in (0, 2.50)`:
    /// `anchor = (0, 0, -2.50)`, `x' = f * x`, `y' = y`, `z' = z + (1 - f) * (2/3) * x`.
    public static func shearEntranceMid(_ p: Map3DPoint, factor f: Float) -> Map3DPoint {
        let zRel = p.z + entranceTopDrop
        return Map3DPoint(f * p.x, p.y, -entranceTopDrop + zRel + (1 - f) * (2.0 / 3.0) * p.x)
    }

    /// Computes vertical skirt & front approach parameters on 64 m sloped ground across
    /// the entrance street-level footprint (`ground_cutout_xy` + concrete rim + apron).
    public static func streetFooting(around samples: [Float], atEntry entryGround: Float) -> (
        streetGround: Float,
        skirtDrop: Float,
        entryDrop: Float
    ) {
        guard let high = samples.max(), let low = samples.min() else { return (0, 0, 0) }
        let skirtDrop = max(0, high - (low - LandmarkMesh.plinthTuck))
        let entryDrop = max(0, high - entryGround)
        return (high, skirtDrop, entryDrop)
    }

    // MARK: - Modular Escalator, B1 Avoidance & Side-Seal Plans (`report.json`)

    /// Modular assembly plan for the B2-to-B1 escalator and `dome-side-seal`.
    public struct EscalatorDepthPlan: Equatable, Sendable {
        public static let standardMidDrop: Float = 1.92
        public static let standardMidDX: Float = 2.00
        public static let fixedEndDrops: Float = 3.84 // bottom (1.92) + top (1.92)
        public static let standardB1OriginX: Float = 13.50
        public static let b1SpanLength: Float = 22.00
        public static let b1SlabThickness: Float = 0.24
        public static let standardB1FloorTopZ: Float = 7.76
        public static let sideSealBaseZ: Float = 6.94

        public let drop: Float
        public let fullMidCount: Int
        public let remainder: Float
        public let shearFactor: Float
        public let extraSteps: Float
        public let b1MinX: Float
        public let b1MaxX: Float
        public let b1FloorTopZ: Float
        public let b1FloorBottomZ: Float
        public let sealScaleX: Float
        public let sealScaleZ: Float

        public init(drop: Float = 5.76) {
            let clamped = max(Self.fixedEndDrops, drop)
            self.drop = clamped
            let midDrop = max(0, clamped - Self.fixedEndDrops)
            var count = Int(floor((midDrop + 1e-4) / Self.standardMidDrop))
            var rem = midDrop - Float(count) * Self.standardMidDrop
            if rem < 1e-3 { rem = 0 }
            if rem > Self.standardMidDrop - 1e-3 {
                count += 1
                rem = 0
            }
            self.fullMidCount = count
            self.remainder = rem
            let f = rem / Self.standardMidDrop
            self.shearFactor = f
            let extra = Float(count - 1) + (rem > 0 ? f : 0)
            self.extraSteps = extra
            let xMin = Self.standardB1OriginX + extra * Self.standardMidDX
            self.b1MinX = xMin
            self.b1MaxX = xMin + Self.b1SpanLength
            let zTop = Self.standardB1FloorTopZ + extra * Self.standardMidDrop
            self.b1FloorTopZ = zTop
            let zBot = zTop - Self.b1SlabThickness
            self.b1FloorBottomZ = zBot
            self.sealScaleX = (self.b1MaxX - self.b1MinX) / Self.b1SpanLength
            self.sealScaleZ = max(0.01, (zBot + 0.10 - Self.sideSealBaseZ) / 2.0)
        }
    }

    /// Headroom-preserving shear for `-escalator-mid` remainder `r in (0, 1.92)`:
    /// `anchor = (9.0, 0, 3.92)`, `x_rel' = f * x_rel`, `z_rel' = z_rel - (1 - f) * 0.96 * x_rel`.
    public static func shearEscalatorMid(_ p: Map3DPoint, factor f: Float) -> Map3DPoint {
        let xRel = p.x - 9.0
        let zRel = p.z - 3.92
        return Map3DPoint(9.0 + f * xRel, p.y, 3.92 + zRel - (1.0 - f) * 0.96 * xRel)
    }

    /// Linear X remap of a `dome-b2-roof` or `dome-b2-ext-roof` `[0, 20]` span onto `[toStart, toEnd]`.
    public static func scaleRoofX(_ p: Map3DPoint, fromStart: Float = 0, fromEnd: Float = 20, toStart: Float, toEnd: Float) -> Map3DPoint {
        let t = (p.x - fromStart) / max(fromEnd - fromStart, 1e-5)
        return Map3DPoint(toStart + t * (toEnd - toStart), p.y, p.z)
    }

    // MARK: - Mesh Emission Helpers

    /// Transforms `model` triangles from model space `(+x forward, +y left, +z up)` into scene space,
    /// recomputing outward flat normals after affine transforms so stretched/sheared meshes stay cleanly lit.
    public static func append(_ model: Map3DModelPack.Model, to mesh: inout Map3DMesh, at origin: Map3DPoint,
                              forward: Map3DPoint, left: Map3DPoint, transform: (Map3DPoint) -> Map3DPoint = { $0 }) {
        let count = model.vertices.count
        guard count >= 3 else { return }
        func scene(_ p: Map3DPoint) -> Map3DPoint {
            origin + forward * p.x + left * p.y + Map3DPoint.up * p.z
        }
        var outVertices: [Map3DVertex] = []
        var outIndices: [UInt32] = []
        outVertices.reserveCapacity(count)
        outIndices.reserveCapacity(count)
        var index = 0
        while index + 2 < count {
            let va = model.vertices[index]
            let vb = model.vertices[index + 1]
            let vc = model.vertices[index + 2]
            index += 3
            let pa = scene(transform(Map3DPoint(va.x, va.y, va.z)))
            let pb = scene(transform(Map3DPoint(vb.x, vb.y, vb.z)))
            let pc = scene(transform(Map3DPoint(vc.x, vc.y, vc.z)))
            guard let normal = (pb - pa).cross(pc - pa).normalized else { continue }
            let start = UInt32(outVertices.count)
            outVertices.append(Map3DVertex(pa, normal: normal, color: va.color, u: va.u, v: va.v, layer: va.layer))
            outVertices.append(Map3DVertex(pb, normal: normal, color: vb.color, u: vb.u, v: vb.v, layer: vb.layer))
            outVertices.append(Map3DVertex(pc, normal: normal, color: vc.color, u: vc.u, v: vc.v, layer: vc.layer))
            outIndices += [start, start + 1, start + 2]
        }
        mesh.append(Map3DMesh(vertices: outVertices, indices: outIndices))
    }

    private static func append(_ node: Node, to mesh: inout Map3DMesh, at origin: Map3DPoint,
                               forward: Map3DPoint, left: Map3DPoint, transform: (Map3DPoint) -> Map3DPoint = { $0 }) {
        guard let model = model(node) else { return }
        append(model, to: &mesh, at: origin, forward: forward, left: left, transform: transform)
    }

    // MARK: - Complete Assemblies

    /// Appends a complete street-to-concourse entrance (`entrance` or `entrance-far`) descending
    /// `depth` metres from `origin`, with optional sloped-terrain foundation skirt and front entry steps
    /// that keep `ground_cutout_xy` completely open inside the stairwell.
    public static func appendEntrance(depth: Float = 5.0, far: Bool = false, yScale: Float = 1.0,
                                      skirtDrop: Float = 0, entryDrop: Float = 0,
                                      to mesh: inout Map3DMesh, at origin: Map3DPoint,
                                      forward: Map3DPoint, left: Map3DPoint) {
        let plan = EntranceDepthPlan(depth: depth)
        let topNode: Node = far ? .entranceFarTop : .entranceTop
        let midNode: Node = far ? .entranceFarMid : .entranceMid
        let bottomNode: Node = far ? .entranceFarBottom : .entranceBottom

        append(topNode, to: &mesh, at: origin, forward: forward, left: left) {
            Map3DPoint($0.x, $0.y * yScale, $0.z)
        }
        if skirtDrop > 0.01 || entryDrop > 0.15 {
            appendEntranceSlopeFooting(skirtDrop: skirtDrop, entryDrop: entryDrop, yScale: yScale,
                                       to: &mesh, at: origin, forward: forward, left: left)
        }
        for step in 0..<plan.fullMidCount {
            let shift = Map3DPoint(Float(step) * entranceStandardMidDX, 0, -Float(step) * entranceStandardMidDrop)
            append(midNode, to: &mesh, at: origin, forward: forward, left: left) {
                Map3DPoint($0.x + shift.x, $0.y * yScale, $0.z + shift.z)
            }
        }
        if plan.remainder > 0 {
            let shift = Map3DPoint(Float(plan.fullMidCount) * entranceStandardMidDX, 0,
                                   -Float(plan.fullMidCount) * entranceStandardMidDrop)
            append(midNode, to: &mesh, at: origin, forward: forward, left: left) {
                let sheared = shearEntranceMid($0, factor: plan.shearFactor)
                return Map3DPoint(sheared.x + shift.x, sheared.y * yScale, sheared.z + shift.z)
            }
        }
        append(bottomNode, to: &mesh, at: origin, forward: forward, left: left) {
            Map3DPoint($0.x + plan.bottomOffset.x, $0.y * yScale, $0.z + plan.bottomOffset.z)
        }
    }

    /// Foundation skirt around the entrance cutout perimeter on sloped ground (`-5.0..0.0`), plus
    /// concrete approach steps at `-5.0` when terrain drops steeply away from the doorway.
    private static func appendEntranceSlopeFooting(skirtDrop: Float, entryDrop: Float, yScale: Float,
                                                   to mesh: inout Map3DMesh, at origin: Map3DPoint,
                                                   forward: Map3DPoint, left: Map3DPoint) {
        func addLocalBox(x0: Float, x1: Float, y0: Float, y1: Float, z0: Float, z1: Float, color: UInt32) {
            guard x1 > x0 + 1e-4, y1 > y0 + 1e-4, z1 > z0 + 1e-4 else { return }
            let base = origin + forward * ((x0 + x1) * 0.5) + left * ((y0 + y1) * 0.5 * yScale) + Map3DPoint(0, z0, 0)
            mesh.addBox(base: base, forward: forward, length: x1 - x0, width: (y1 - y0) * yScale, height: z1 - z0,
                        top: color, side: color)
        }
        if skirtDrop > 0.01 {
            // Solid skirt beneath threshold apron [-5.00, -3.75] and perimeter cutout walls,
            // leaving [-3.75, 0.00] × [-0.80, +0.80] open for stairs. Keep z1 slightly below 0
            // to avoid seam/Z-fighting with the apron top, and cap X = [-0.20, +0.50] so the
            // downhill entrance-mid tunnel cap (-0.04 m) stays tucked inside concrete.
            addLocalBox(x0: -5.00, x1: -3.75, y0: -1.00, y1: 1.00, z0: -skirtDrop, z1: -0.005, color: Map3DPalette.concrete)
            addLocalBox(x0: -3.75, x1: 0.00, y0: -1.00, y1: -0.80, z0: -skirtDrop, z1: -0.005, color: Map3DPalette.concrete)
            addLocalBox(x0: -3.75, x1: 0.00, y0: 0.80, y1: 1.00, z0: -skirtDrop, z1: -0.005, color: Map3DPalette.concrete)
            addLocalBox(x0: -0.20, x1: 0.00, y0: -0.80, y1: 0.80, z0: -skirtDrop, z1: -0.005, color: Map3DPalette.concrete)
            // Compact stepped curb closing entrance-mid's -0.04..-0.25 m top flange when downhill
            // terrain drops behind X = 0, without jutting out on level ground.
            if skirtDrop > 0.05 {
                addLocalBox(x0: 0.00, x1: 0.22, y0: -1.00, y1: 1.00, z0: -skirtDrop, z1: -0.03, color: Map3DPalette.concrete)
                addLocalBox(x0: 0.22, x1: 0.42, y0: -1.00, y1: 1.00, z0: -skirtDrop, z1: -0.13, color: Map3DPalette.concrete)
            }
        }
        if entryDrop > 0.15 {
            let steps = min(8, max(1, Int((entryDrop / 0.18).rounded(.up))))
            let stepDrop = entryDrop / Float(steps)
            for s in 0..<steps {
                let xEnd = -5.00 - Float(s) * 0.35
                let xStart = xEnd - 0.35
                let zTop = max(-entryDrop, -Float(s) * stepDrop)
                addLocalBox(x0: xStart, x1: xEnd, y0: -1.00, y1: 1.00, z0: -entryDrop - 0.30, z1: zTop, color: Map3DPalette.stone)
            }
        }
    }

    /// Appends a single `dome-b2` or `dome-b2-ext` bay covering `[bayStartX, bayEndX]` along `forward`,
    /// automatically splitting or omitting `-roof` along `[b1Span.minX, b1Span.maxX]` per `b1_avoidance_rule`.
    public static func appendDomeBay(bayStartX: Float, bayEndX: Float, isEscalatorBay: Bool,
                                     b1Span: (minX: Float, maxX: Float)? = nil,
                                     escalatorPlan: EscalatorDepthPlan? = nil,
                                     yScale: Float = 1.0, includeRoof: Bool = true, far: Bool = false,
                                     to mesh: inout Map3DMesh, at origin: Map3DPoint,
                                     forward: Map3DPoint, left: Map3DPoint) {
        let bodyNode: Node = isEscalatorBay ? (far ? .domeB2FarBody : .domeB2Body) : (far ? .domeB2FarBody : .domeB2ExtBody)
        let roofNode: Node = isEscalatorBay ? (far ? .domeB2FarRoof : .domeB2Roof) : (far ? .domeB2FarRoof : .domeB2ExtRoof)

        append(bodyNode, to: &mesh, at: origin, forward: forward, left: left) {
            let mapped = scaleRoofX($0, toStart: bayStartX, toEnd: bayEndX)
            return Map3DPoint(mapped.x, mapped.y * yScale, mapped.z)
        }

        if includeRoof {
            let roofIntervals = roofSegments(bayStart: bayStartX, bayEnd: bayEndX, avoiding: b1Span)
            for interval in roofIntervals {
                append(roofNode, to: &mesh, at: origin, forward: forward, left: left) {
                    let mapped = scaleRoofX($0, toStart: interval.start, toEnd: interval.end)
                    return Map3DPoint(mapped.x, mapped.y * yScale, mapped.z)
                }
            }
        }

        if isEscalatorBay, let plan = escalatorPlan {
            let escBottom: Node = far ? .domeB2FarEscalatorBottom : .domeB2EscalatorBottom
            let escMid: Node = far ? .domeB2FarEscalatorMid : .domeB2EscalatorMid
            let escTop: Node = far ? .domeB2FarEscalatorTop : .domeB2EscalatorTop
            append(escBottom, to: &mesh, at: origin, forward: forward, left: left) {
                Map3DPoint($0.x + bayStartX, $0.y, $0.z)
            }
            for step in 0..<plan.fullMidCount {
                let shiftX = Float(step) * EscalatorDepthPlan.standardMidDX
                let shiftZ = Float(step) * EscalatorDepthPlan.standardMidDrop
                append(escMid, to: &mesh, at: origin, forward: forward, left: left) {
                    Map3DPoint($0.x + bayStartX + shiftX, $0.y, $0.z + shiftZ)
                }
            }
            if plan.remainder > 0 {
                let shiftX = Float(plan.fullMidCount) * EscalatorDepthPlan.standardMidDX
                let shiftZ = Float(plan.fullMidCount) * EscalatorDepthPlan.standardMidDrop
                append(escMid, to: &mesh, at: origin, forward: forward, left: left) {
                    let sheared = shearEscalatorMid($0, factor: plan.shearFactor)
                    return Map3DPoint(sheared.x + bayStartX + shiftX, sheared.y, sheared.z + shiftZ)
                }
            }
            let topShiftX = plan.extraSteps * EscalatorDepthPlan.standardMidDX
            let topShiftZ = plan.extraSteps * EscalatorDepthPlan.standardMidDrop
            append(escTop, to: &mesh, at: origin, forward: forward, left: left) {
                Map3DPoint($0.x + bayStartX + topShiftX, $0.y, $0.z + topShiftZ)
            }
        }
    }

    /// Computes non-overlapped `[start, end]` intervals for `dome-b2-roof` or `dome-b2-ext-roof`
    /// after subtracting `[b1.minX + 0.16, b1.maxX - 0.16]` per `b1_avoidance_rule`.
    public static func roofSegments(bayStart: Float, bayEnd: Float, avoiding b1: (minX: Float, maxX: Float)?)
        -> [(start: Float, end: Float)] {
        guard let b1 else { return [(bayStart, bayEnd)] }
        let cutStart = b1.minX + 0.16
        let cutEnd = b1.maxX - 0.16
        if bayEnd <= b1.minX || bayStart >= b1.maxX {
            return [(bayStart, bayEnd)]
        }
        var segments: [(Float, Float)] = []
        if bayStart < cutStart - 0.05 {
            segments.append((bayStart, min(bayEnd, cutStart)))
        }
        if bayEnd > cutEnd + 0.05 {
            segments.append((max(bayStart, cutEnd), bayEnd))
        }
        return segments
    }

    /// Appends `dome-b1` and its linearly scaled `dome-side-seal` (`-minus-y` and `-plus-y`) at
    /// `originOffsetX` along `forward`, sealing both horizontal `±Y` vault openings with 0 gap.
    public static func appendDomeB1AndSideSeals(plan: EscalatorDepthPlan, originOffsetX: Float = 0,
                                                yScale: Float = 1.0, includeRoof: Bool = true, far: Bool = false,
                                                to mesh: inout Map3DMesh, at origin: Map3DPoint,
                                                forward: Map3DPoint, left: Map3DPoint) {
        let b1WorldX = originOffsetX + plan.b1MinX
        let b1OffsetZ = plan.b1FloorTopZ - EscalatorDepthPlan.standardB1FloorTopZ
        let bodyNode: Node = far ? .domeB1FarBody : .domeB1Body
        let roofNode: Node = far ? .domeB1FarRoof : .domeB1Roof
        let sealMinusY: Node = far ? .domeSideSealFarMinusY : .domeSideSealMinusY
        let sealPlusY: Node = far ? .domeSideSealFarPlusY : .domeSideSealPlusY

        append(bodyNode, to: &mesh, at: origin, forward: forward, left: left) {
            Map3DPoint($0.x * plan.sealScaleX + b1WorldX, $0.y * yScale, $0.z + b1OffsetZ)
        }
        if includeRoof {
            append(roofNode, to: &mesh, at: origin, forward: forward, left: left) {
                Map3DPoint($0.x * plan.sealScaleX + b1WorldX, $0.y * yScale, $0.z + b1OffsetZ)
            }
        }
        for sealNode in [sealMinusY, sealPlusY] {
            append(sealNode, to: &mesh, at: origin, forward: forward, left: left) {
                Map3DPoint($0.x * plan.sealScaleX + b1WorldX,
                           $0.y * yScale,
                           $0.z * plan.sealScaleZ + EscalatorDepthPlan.sideSealBaseZ)
            }
        }
    }

    /// Appends a complete multi-bay vaulted station (`N × dome-b2-ext/dome-b2`, centered `dome-b1`,
    /// scaled `dome-side-seal`, and optional B1 `hall-s` / `hall-l`) covering `bays` along `forward`.
    public static func appendDomeStation(bays: [(start: Float, end: Float)], centralBayIndex: Int,
                                         b1Drop: Float = 5.76, yScale: Float = 1.0,
                                         includeB1: Bool = true, hall: HallSize? = nil,
                                         includeRoof: Bool = true, far: Bool = false,
                                         to mesh: inout Map3DMesh, at origin: Map3DPoint,
                                         forward: Map3DPoint, left: Map3DPoint) {
        guard bays.indices.contains(centralBayIndex) else { return }
        let centralOffsetX = bays[centralBayIndex].start
        let plan = includeB1 ? EscalatorDepthPlan(drop: b1Drop) : nil
        let b1Span: (minX: Float, maxX: Float)? = plan.map { (centralOffsetX + $0.b1MinX, centralOffsetX + $0.b1MaxX) }

        for (index, bay) in bays.enumerated() {
            appendDomeBay(bayStartX: bay.start, bayEndX: bay.end, isEscalatorBay: index == centralBayIndex,
                          b1Span: b1Span, escalatorPlan: index == centralBayIndex ? plan : nil,
                          yScale: yScale, includeRoof: includeRoof, far: far,
                          to: &mesh, at: origin, forward: forward, left: left)
        }

        if let plan {
            appendDomeB1AndSideSeals(plan: plan, originOffsetX: centralOffsetX, yScale: yScale,
                                     includeRoof: includeRoof, far: far,
                                     to: &mesh, at: origin, forward: forward, left: left)
            if let hall {
                // Mates hall `-Y` gallery opening (`X=1, Y=-10, Z=2`) flush with `dome-b1` `+Y` port (`16.75, +19.5, 7.76`).
                let b1WorldX = centralOffsetX + plan.b1MinX
                let b1OriginZ = plan.b1FloorTopZ - EscalatorDepthPlan.standardB1FloorTopZ
                let hallOrigin = origin + forward * (b1WorldX + 15.75 * plan.sealScaleX)
                    + left * (29.5 * yScale) + Map3DPoint(0, b1OriginZ + 5.76, 0)
                appendHall(hall, far: far, includeRoof: includeRoof, to: &mesh, at: hallOrigin, forward: forward, left: left)
            }
        }
    }

    /// Appends `hall-s` or `hall-l` (`-body` plus optional `-roof`).
    public static func appendHall(_ size: HallSize, far: Bool = false, includeRoof: Bool = true,
                                  to mesh: inout Map3DMesh, at origin: Map3DPoint,
                                  forward: Map3DPoint, left: Map3DPoint) {
        let bodyNode: Node
        let roofNode: Node
        switch size {
        case .small:
            bodyNode = far ? .hallSFarBody : .hallSBody
            roofNode = far ? .hallSFarRoof : .hallSRoof
        case .large:
            bodyNode = far ? .hallLFarBody : .hallLBody
            roofNode = far ? .hallLFarRoof : .hallLRoof
        }
        append(bodyNode, to: &mesh, at: origin, forward: forward, left: left)
        if includeRoof {
            append(roofNode, to: &mesh, at: origin, forward: forward, left: left)
        }
    }

    /// Appends a modular 20 m island platform canopy/furniture unit (`platform-wide`) scaled laterally
    /// to `width` metres and vertically to `headroom` metres.
    public static func appendPlatformWide(unitLength: Float = 20.0, width: Float = 7.8,
                                          headroom: Float = 4.85, to mesh: inout Map3DMesh,
                                          at origin: Map3DPoint, forward: Map3DPoint, left: Map3DPoint) {
        let xScale = unitLength / platformWideLength
        let yScale = width / platformWideWidth
        let zScale = min(1.0, headroom / platformWideHeight)
        append(.platformWide, to: &mesh, at: origin, forward: forward, left: left) {
            Map3DPoint($0.x * xScale, $0.y * yScale, $0.z * zScale)
        }
    }
}
