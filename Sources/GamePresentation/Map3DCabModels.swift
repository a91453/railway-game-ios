import Foundation
import GameCore
import Map3DMeshData

/// Decision 1186 (`TRAIN-SIM-3D-CAB`): namespace holding the six pure-palette
/// converted interior cab meshes emitted into `Map3DCabMeshData.swift` by
/// `tools/train-models/glb_to_swift.py`.
public enum Map3DCabMeshData {}

/// Decision 1186 (`TRAIN-SIM-3D-CAB`): the six 3D driver cab variants available
/// in cab view (`.cab`), matched semantically to player trains and real trains.
public enum Map3DCabVariant: String, CaseIterable, Codable, Sendable {
    /// Standard mainline electric/diesel locomotive & intercity two-pane cab (`cab.glb`).
    case standard = "cab"
    /// Compact urban metro, LRT and commuter EMU wide-pane cab (`cab_slim.glb`).
    case slim = "cab_slim"
    /// Curved-brow airport express and automated transit cab (`cab_airport.glb`).
    case airport = "cab_airport"
    /// Panoramic aerodynamic high-speed, Shinkansen and maglev cab (`cab_maglev.glb`).
    case maglev = "cab_maglev"
    /// Vintage wood-and-brass tram and heritage scenic cab (`cab_meiji.glb`).
    case meiji = "cab_meiji"
    /// Steam locomotive cab with left spectacle window and boiler ahead (`cab_steam.glb`).
    case steam = "cab_steam"

    /// Anchor geometry for rendering one cab variant in cab-local metres
    /// (`+X` forward along track, `+Y` left, `+Z` up).
    public struct Spec: Equatable, Sendable {
        public let eyeOffset: Map3DPoint
        public let windshield: WindshieldFrame
        public let wipers: [WiperPivot]

        public init(eyeOffset: Map3DPoint, windshield: WindshieldFrame, wipers: [WiperPivot]) {
            self.eyeOffset = eyeOffset
            self.windshield = windshield
            self.wipers = wipers
        }
    }

    /// Planar sloped quad spanning the front windshield aperture in cab-local coordinates.
    public struct WindshieldFrame: Equatable, Sendable {
        public let bottomX: Float
        public let topX: Float
        public let leftY: Float
        public let rightY: Float
        public let bottomZ: Float
        public let topZ: Float

        public init(bottomX: Float, topX: Float, leftY: Float, rightY: Float, bottomZ: Float, topZ: Float) {
            self.bottomX = bottomX
            self.topX = topX
            self.leftY = leftY
            self.rightY = rightY
            self.bottomZ = bottomZ
            self.topZ = topZ
        }

        /// Width across the windshield in metres.
        public var width: Float { abs(leftY - rightY) }

        /// Sloped plane length from bottom sill to top header in metres.
        public var heightAlongGlass: Float {
            let dx = topX - bottomX
            let dz = topZ - bottomZ
            return sqrtf(dx * dx + dz * dz)
        }

        /// Maps normalized UV (`u`: 0 right -> 1 left, `v`: 0 bottom -> 1 top)
        /// onto cab-local coordinates (`X` forward, `Y` left, `Z` up), shifted by
        /// `forwardOffset` along `X`.
        public func point(u: Float, v: Float, forwardOffset: Float = 0) -> Map3DPoint {
            Map3DPoint(
                bottomX + (topX - bottomX) * v + forwardOffset,
                rightY + (leftY - rightY) * u,
                bottomZ + (topZ - bottomZ) * v
            )
        }

        /// Unit normal vector facing inward toward the driver (`-X` on upright glass).
        public var inwardNormal: Map3DPoint {
            let upGlass = Map3DPoint(topX - bottomX, 0, topZ - bottomZ)
            let rightAxis = Map3DPoint(0, -1, 0)
            return rightAxis.cross(upGlass).normalized ?? Map3DPoint(-1, 0, 0)
        }
    }

    /// Pivot and arm length for one animated windshield wiper mounted on the glass.
    public struct WiperPivot: Equatable, Sendable {
        public let pivotY: Float
        public let pivotZ: Float?
        public let bladeLength: Float
        public let topHung: Bool
        public let maxSweepRadians: Float

        public init(pivotY: Float, pivotZ: Float? = nil, bladeLength: Float, topHung: Bool = false, maxSweepRadians: Float = 0.56) {
            self.pivotY = pivotY
            self.pivotZ = pivotZ
            self.bladeLength = bladeLength
            self.topHung = topHung
            self.maxSweepRadians = maxSweepRadians
        }
    }

    /// Camera eye, windshield quad bounds, and wiper mount geometry for each variant.
    public var spec: Spec {
        switch self {
        case .standard:
            Spec(
                eyeOffset: Map3DPoint(8.72, 0.68, 2.58),
                windshield: WindshieldFrame(bottomX: 9.86, topX: 9.72, leftY: 1.22, rightY: -1.22, bottomZ: 2.20, topZ: 3.24),
                wipers: [
                    WiperPivot(pivotY: 0.74, bladeLength: 0.64),
                    WiperPivot(pivotY: -0.45, bladeLength: 0.64),
                ]
            )
        case .slim:
            Spec(
                eyeOffset: Map3DPoint(8.72, 0.54, 2.52),
                windshield: WindshieldFrame(bottomX: 9.88, topX: 9.52, leftY: 1.15, rightY: -1.15, bottomZ: 2.22, topZ: 2.94),
                wipers: [
                    WiperPivot(pivotY: 0.56, bladeLength: 0.52),
                    WiperPivot(pivotY: -0.42, bladeLength: 0.52),
                ]
            )
        case .airport:
            Spec(
                eyeOffset: Map3DPoint(8.62, 0.00, 2.50),
                windshield: WindshieldFrame(bottomX: 9.86, topX: 9.39, leftY: 1.18, rightY: -1.18, bottomZ: 2.22, topZ: 2.73),
                wipers: [
                    WiperPivot(pivotY: 0.34, bladeLength: 0.45),
                    WiperPivot(pivotY: -0.34, bladeLength: 0.45),
                ]
            )
        case .maglev:
            Spec(
                eyeOffset: Map3DPoint(8.65, 0.00, 2.48),
                windshield: WindshieldFrame(bottomX: 9.75, topX: 9.25, leftY: 1.22, rightY: -1.22, bottomZ: 2.22, topZ: 2.88),
                wipers: [
                    WiperPivot(pivotY: 0.28, bladeLength: 0.54),
                    WiperPivot(pivotY: -0.28, bladeLength: 0.54),
                ]
            )
        case .meiji:
            Spec(
                eyeOffset: Map3DPoint(8.70, 0.00, 2.46),
                windshield: WindshieldFrame(bottomX: 9.66, topX: 9.66, leftY: 1.10, rightY: -1.10, bottomZ: 2.22, topZ: 2.88),
                wipers: [
                    WiperPivot(pivotY: 0.00, pivotZ: 2.69, bladeLength: 0.36, topHung: true, maxSweepRadians: 0.52),
                ]
            )
        case .steam:
            Spec(
                eyeOffset: Map3DPoint(-0.46, 0.95, 3.12),
                windshield: WindshieldFrame(bottomX: 0.21, topX: 0.21, leftY: 1.32, rightY: 0.58, bottomZ: 2.68, topZ: 3.56),
                wipers: []
            )
        }
    }
}

/// Decision 1186: loader and train-to-cab variant mapping for the 6 local GLB cab models.
public enum Map3DCabModels {
    /// Exact compacted 25-entry `Map3DPalette` order emitted by
    /// `tools/train-models/glb_to_swift.py --color0` for `cab*.glb`.
    public static let meshPalette: [UInt32] = [
        Map3DPalette.ground,
        Map3DPalette.paved,
        Map3DPalette.cityRoof,
        Map3DPalette.ballast,
        Map3DPalette.rail,
        Map3DPalette.railTop,
        Map3DPalette.concrete,
        Map3DPalette.crossingHatch,
        Map3DPalette.bridge,
        Map3DPalette.portal,
        Map3DPalette.tunnelWall,
        Map3DPalette.tunnelLamp,
        Map3DPalette.platform,
        Map3DPalette.platformEdge,
        Map3DPalette.trainRed,
        Map3DPalette.dark,
        Map3DPalette.arcade,
        Map3DPalette.patinaGreen,
        Map3DPalette.slateRoofTile,
        Map3DPalette.terracottaTile,
        Map3DPalette.tankSteel,
        Map3DPalette.trunk,
        Map3DPalette.crown,
        Map3DPalette.playerRim,
        Map3DPalette.sidewalk,
    ]

    /// Subtle gauge / indicator swatch indices lit via `Map3DVertex.glowing` at night or in tunnels.
    static let consoleLampIndices: Set<Int> = [7, 11, 13, 23]

    /// Decision 2361: each variant's model, by its place among the cases,
    /// decoded the first time that one is asked for.
    private static let cache = Map3DEvictableCache<Map3DModelPack.Model?, Void>(
        count: Map3DCabVariant.allCases.count, make: { decodeModel(Map3DCabVariant.allCases[$0]) }, facts: { _ in }
    )

    /// All six decoded cab interior models keyed by variant. Decodes those
    /// not held: for one, ask ``model(for:)``.
    public static var all: [Map3DCabVariant: Map3DModelPack.Model] {
        var result: [Map3DCabVariant: Map3DModelPack.Model] = [:]
        for variant in Map3DCabVariant.allCases { result[variant] = model(for: variant) }
        return result
    }

    /// Returns the decoded interior mesh for `variant`, decoding it alone
    /// if it is not held.
    public static func model(for variant: Map3DCabVariant) -> Map3DModelPack.Model? {
        Map3DCabVariant.allCases.firstIndex(of: variant).flatMap { cache.value($0) }
    }

    /// Decision 2361: lets go of the models held, when memory runs short;
    /// the next asked for is decoded again, the same.
    public static func evictCachedModels() { cache.evict() }

    /// The variants held now (for the tests).
    static var cachedVariants: Set<Map3DCabVariant> { Set(cache.held.map { Map3DCabVariant.allCases[$0] }) }

    static func decodeModel(_ variant: Map3DCabVariant) -> Map3DModelPack.Model? {
        guard let encoded = Map3DCabMeshData.encoded[variant.rawValue],
              let data = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters),
              let base = Map3DRedCommuter.decodedMesh([UInt8](data), named: variant.rawValue, palette: meshPalette, lamps: consoleLampIndices)
        else { return nil }
        let enclosure = enclosureVertices(for: variant)
        guard !enclosure.isEmpty else { return base }
        var vertices = base.vertices
        vertices.reserveCapacity(vertices.count + enclosure.count)
        var low = base.minimum
        var high = base.maximum
        for v in enclosure {
            vertices.append(v)
            low = Map3DPoint(min(low.x, v.x), min(low.y, v.y), min(low.z, v.z))
            high = Map3DPoint(max(high.x, v.x), max(high.y, v.y), max(high.z, v.z))
        }
        return Map3DModelPack.Model(name: base.name, vertices: vertices, minimum: low, maximum: high)
    }

    /// Decision 1186 addendum: procedural interior enclosure, nose apron, side-wall, and
    /// brow-backing panels appended to each decoded cab mesh so wide FOV (`68°–75°`) and
    /// ultra-wide/portrait viewports show zero accidental holes below sills, at A-pillar
    /// roots, behind curved brows, or outside left/right cab frames, while keeping every
    /// front windshield aperture and interior console completely unobstructed.
    public static func enclosureVertices(for variant: Map3DCabVariant) -> [Map3DVertex] {
        var out: [Map3DVertex] = []

        func addTriangle(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, color: UInt32) {
            guard let normal = (b - a).cross(c - a).normalized else { return }
            out.append(Map3DVertex(a, normal: normal, color: color, layer: Map3DVertex.plain))
            out.append(Map3DVertex(b, normal: normal, color: color, layer: Map3DVertex.plain))
            out.append(Map3DVertex(c, normal: normal, color: color, layer: Map3DVertex.plain))
        }

        func addQuad(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint, color: UInt32) {
            addTriangle(a, b, c, color: color)
            addTriangle(a, c, d, color: color)
        }

        // Emits a cab outer side wall split cleanly in X around `splitX` (just ahead of the
        // driver's eye plane) with inward-facing winding toward the cabin interior.
        func addSideWall(
            y: Float,
            backX: Float,
            splitX: Float,
            frontBottomX: Float,
            frontTopX: Float,
            bottomZ: Float,
            sillZ: Float,
            topZ: Float,
            color: UInt32,
            isLeft: Bool
        ) {
            func panel(_ x0: Float, _ x1Bottom: Float, _ x1Top: Float, _ z0: Float, _ z1: Float) {
                let p0 = Map3DPoint(x0, y, z0)
                let p1 = Map3DPoint(x1Bottom, y, z0)
                let p2 = Map3DPoint(x1Top, y, z1)
                let p3 = Map3DPoint(x0, y, z1)
                if isLeft {
                    // Normal points -Y (inward from left wall).
                    addQuad(p0, p1, p2, p3, color: color)
                } else {
                    // Normal points +Y (inward from right wall).
                    addQuad(p0, p3, p2, p1, color: color)
                }
            }
            panel(backX, splitX, splitX, bottomZ, topZ)
            panel(splitX, frontBottomX, frontBottomX, bottomZ, sillZ)
            panel(splitX, frontBottomX, frontTopX, sillZ, topZ)
        }

        let dark = Map3DPalette.dark
        let slate = Map3DPalette.slateRoofTile
        let red = Map3DPalette.trainRed

        switch variant {
        case .standard:
            // Lower front nose apron below front sill (Z = 1.16...2.24, normal -X).
            addQuad(
                Map3DPoint(9.92, -1.43, 1.16),
                Map3DPoint(9.92, -1.43, 2.24),
                Map3DPoint(9.92, 1.43, 2.24),
                Map3DPoint(9.92, 1.43, 1.16),
                color: dark
            )
            // Upper front header above windshield (Z = 3.24...3.63, normal -X).
            addQuad(
                Map3DPoint(9.81, -1.43, 3.24),
                Map3DPoint(9.81, -1.43, 3.63),
                Map3DPoint(9.81, 1.43, 3.63),
                Map3DPoint(9.81, 1.43, 3.24),
                color: slate
            )
            // Ceiling cap (normal -Z) and floor cap (normal +Z).
            addQuad(
                Map3DPoint(7.18, -1.43, 3.63),
                Map3DPoint(7.18, 1.43, 3.63),
                Map3DPoint(9.81, 1.43, 3.63),
                Map3DPoint(9.81, -1.43, 3.63),
                color: slate
            )
            addQuad(
                Map3DPoint(7.18, -1.43, 1.16),
                Map3DPoint(9.92, -1.43, 1.16),
                Map3DPoint(9.92, 1.43, 1.16),
                Map3DPoint(7.18, 1.43, 1.16),
                color: dark
            )
            // Outer left & right side cab bulkheads sealing openings outside the A-pillars.
            addSideWall(y: 1.43, backX: 7.18, splitX: 8.82, frontBottomX: 9.92, frontTopX: 9.81, bottomZ: 1.16, sillZ: 2.24, topZ: 3.63, color: dark, isLeft: true)
            addSideWall(y: -1.43, backX: 7.18, splitX: 8.82, frontBottomX: 9.92, frontTopX: 9.81, bottomZ: 1.16, sillZ: 2.24, topZ: 3.63, color: dark, isLeft: false)

        case .slim:
            // Lower front nose apron below front sill (Z = 1.16...2.25, normal -X).
            addQuad(
                Map3DPoint(9.92, -1.31, 1.16),
                Map3DPoint(9.92, -1.31, 2.25),
                Map3DPoint(9.92, 1.31, 2.25),
                Map3DPoint(9.92, 1.31, 1.16),
                color: dark
            )
            // Upper front header above windshield (Z = 2.94...3.41, normal -X).
            addQuad(
                Map3DPoint(9.56, -1.31, 2.94),
                Map3DPoint(9.56, -1.31, 3.41),
                Map3DPoint(9.56, 1.31, 3.41),
                Map3DPoint(9.56, 1.31, 2.94),
                color: slate
            )
            // Ceiling cap (normal -Z) and floor cap (normal +Z).
            addQuad(
                Map3DPoint(7.18, -1.31, 3.41),
                Map3DPoint(7.18, 1.31, 3.41),
                Map3DPoint(9.56, 1.31, 3.41),
                Map3DPoint(9.56, -1.31, 3.41),
                color: slate
            )
            addQuad(
                Map3DPoint(7.18, -1.31, 1.16),
                Map3DPoint(9.92, -1.31, 1.16),
                Map3DPoint(9.92, 1.31, 1.16),
                Map3DPoint(7.18, 1.31, 1.16),
                color: dark
            )
            // Outer left & right side cab bulkheads sealing openings outside the A-pillars.
            addSideWall(y: 1.31, backX: 7.18, splitX: 8.82, frontBottomX: 9.92, frontTopX: 9.56, bottomZ: 1.16, sillZ: 2.25, topZ: 3.41, color: dark, isLeft: true)
            addSideWall(y: -1.31, backX: 7.18, splitX: 8.82, frontBottomX: 9.92, frontTopX: 9.56, bottomZ: 1.16, sillZ: 2.25, topZ: 3.41, color: dark, isLeft: false)

        case .airport:
            // Curved brow backing skirt & ceiling fan sealing brow-to-frame corner gaps
            // strictly above Z = 2.78 so the wraparound panoramic windshield stays wide open.
            let browArc: [(x: Float, y: Float)] = [
                (8.30, -1.48), (8.68, -1.35), (8.98, -1.08), (9.22, -0.72),
                (9.37, -0.32), (9.42, 0.00), (9.37, 0.32), (9.22, 0.72),
                (8.98, 1.08), (8.68, 1.35), (8.30, 1.48),
            ]
            let ceilingHub = Map3DPoint(8.20, 0.00, 3.25)
            for i in 0..<(browArc.count - 1) {
                let p0 = browArc[i]
                let p1 = browArc[i + 1]
                // Inward-facing brow skirt from Z = 2.78 to Z = 3.25.
                addQuad(
                    Map3DPoint(p0.x, p0.y, 2.78),
                    Map3DPoint(p0.x, p0.y, 3.25),
                    Map3DPoint(p1.x, p1.y, 3.25),
                    Map3DPoint(p1.x, p1.y, 2.78),
                    color: slate
                )
                // Downward-facing ceiling fan triangle (normal -Z).
                addTriangle(
                    ceilingHub,
                    Map3DPoint(p1.x, p1.y, 3.25),
                    Map3DPoint(p0.x, p0.y, 3.25),
                    color: slate
                )
            }
            // Lower curved nose apron strictly beneath the dashboard sill (Z = 1.13...2.18).
            let lowerArc: [(x: Float, y: Float)] = [
                (8.30, -1.48), (8.80, -1.35), (9.30, -1.08), (9.65, -0.72),
                (9.86, -0.32), (9.92, 0.00), (9.86, 0.32), (9.65, 0.72),
                (9.30, 1.08), (8.80, 1.35), (8.30, 1.48),
            ]
            for i in 0..<(lowerArc.count - 1) {
                let p0 = lowerArc[i]
                let p1 = lowerArc[i + 1]
                addQuad(
                    Map3DPoint(p0.x, p0.y, 1.13),
                    Map3DPoint(p0.x, p0.y, 2.18),
                    Map3DPoint(p1.x, p1.y, 2.18),
                    Map3DPoint(p1.x, p1.y, 1.13),
                    color: dark
                )
            }

        case .maglev:
            // Lower front apron below windshield sill (Z = 1.11...2.20, normal -X).
            addQuad(
                Map3DPoint(9.97, -1.33, 1.11),
                Map3DPoint(9.97, -1.33, 2.20),
                Map3DPoint(9.97, 1.33, 2.20),
                Map3DPoint(9.97, 1.33, 1.11),
                color: dark
            )
            // Left & right A-pillar root gusset decks sealing bottom corner gaps (normal +Z).
            addQuad(
                Map3DPoint(8.55, 1.14, 2.13),
                Map3DPoint(9.97, 1.14, 2.13),
                Map3DPoint(9.97, 1.33, 2.13),
                Map3DPoint(8.55, 1.33, 2.13),
                color: dark
            )
            addQuad(
                Map3DPoint(8.55, -1.33, 2.13),
                Map3DPoint(9.97, -1.33, 2.13),
                Map3DPoint(9.97, -1.14, 2.13),
                Map3DPoint(8.55, -1.14, 2.13),
                color: dark
            )
            // Upper front header & ceiling cap.
            addQuad(
                Map3DPoint(9.66, -1.33, 2.89),
                Map3DPoint(9.66, -1.33, 3.23),
                Map3DPoint(9.66, 1.33, 3.23),
                Map3DPoint(9.66, 1.33, 2.89),
                color: slate
            )
            addQuad(
                Map3DPoint(7.25, -1.33, 3.23),
                Map3DPoint(7.25, 1.33, 3.23),
                Map3DPoint(9.66, 1.33, 3.23),
                Map3DPoint(9.66, -1.33, 3.23),
                color: slate
            )
            // Outer side cab bulkheads sealing wide-FOV slits outside the angled A-pillars.
            addSideWall(y: 1.33, backX: 7.25, splitX: 8.75, frontBottomX: 9.97, frontTopX: 9.66, bottomZ: 1.11, sillZ: 2.20, topZ: 3.23, color: dark, isLeft: true)
            addSideWall(y: -1.33, backX: 7.25, splitX: 8.75, frontBottomX: 9.97, frontTopX: 9.66, bottomZ: 1.11, sillZ: 2.20, topZ: 3.23, color: dark, isLeft: false)

        case .meiji:
            // Protective lower wainscoting apron, floor, and ceiling caps strictly outside
            // the three authentic front bay windows.
            addQuad(
                Map3DPoint(9.68, -1.30, 1.10),
                Map3DPoint(9.68, -1.30, 2.20),
                Map3DPoint(9.68, 1.30, 2.20),
                Map3DPoint(9.68, 1.30, 1.10),
                color: red
            )
            addQuad(
                Map3DPoint(7.38, -1.30, 1.10),
                Map3DPoint(9.68, -1.30, 1.10),
                Map3DPoint(9.68, 1.30, 1.10),
                Map3DPoint(7.38, 1.30, 1.10),
                color: dark
            )
            addQuad(
                Map3DPoint(7.38, -1.30, 3.33),
                Map3DPoint(7.38, 1.30, 3.33),
                Map3DPoint(9.68, 1.30, 3.33),
                Map3DPoint(9.68, -1.30, 3.33),
                color: red
            )

        case .steam:
            // Outer left cab side wall sealing the open side edge outside the left spectacle
            // window frame (split at X = -0.35 ahead of the engineer's eye), leaving the front
            // spectacle window (X = 0.21, Y = 0.58...1.32, Z = 2.68...3.56) completely open.
            addQuad(
                Map3DPoint(-1.20, 1.38, 1.52),
                Map3DPoint(-0.35, 1.38, 1.52),
                Map3DPoint(-0.35, 1.38, 3.86),
                Map3DPoint(-1.20, 1.38, 3.86),
                color: dark
            )
            addQuad(
                Map3DPoint(-0.35, 1.38, 1.52),
                Map3DPoint(0.23, 1.38, 1.52),
                Map3DPoint(0.23, 1.38, 3.86),
                Map3DPoint(-0.35, 1.38, 3.86),
                color: dark
            )
            // Left cab roof cap (normal -Z) and floor cap (normal +Z).
            addQuad(
                Map3DPoint(-1.20, 0.20, 3.86),
                Map3DPoint(-1.20, 1.38, 3.86),
                Map3DPoint(0.23, 1.38, 3.86),
                Map3DPoint(0.23, 0.20, 3.86),
                color: dark
            )
            addQuad(
                Map3DPoint(-1.20, 0.20, 1.52),
                Map3DPoint(0.23, 0.20, 1.52),
                Map3DPoint(0.23, 1.38, 1.52),
                Map3DPoint(-1.20, 1.38, 1.52),
                color: dark
            )
        }

        return out
    }

    /// Chooses the appropriate cab variant for a resolved 3D train model/set key
    /// (stripping any `"Far"` suffix automatically) and optional fallback `TrainType`.
    public static func variant(forTrainKey key: String?, type: TrainType? = nil, performance: TrainPerformance? = nil) -> Map3DCabVariant {
        if let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            return variant(forModelKey: key)
        }
        if let type {
            let derived = Map3DTrainSet.key(type: type, performance: performance ?? type.performance ?? .standard)
            if !derived.isEmpty {
                return variant(forModelKey: derived)
            }
            return variant(forTrainType: type)
        }
        return .standard
    }

    /// Maps any model/formation key (including real trains and registered fleets) to a cab variant.
    public static func variant(forModelKey rawKey: String) -> Map3DCabVariant {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let nearKey = trimmed.hasSuffix("Far") ? String(trimmed.dropLast(3)) : trimmed
        let normalized = nearKey.lowercased()

        // Exact matches for canonical keys across player fleets, real lines, and registered train packs.
        switch normalized {
        case "steam", "summer", "midsummerformosa":
            return .steam
        case "maglev", "hsr", "highspeed", "n700s", "n700a", "n700sg", "n700st", "n700skamome",
             "series700", "kyushun700", "kyushu800", "kyushu885",
             "taroko", "puyuma", "emu3000", "haifeng", "shanlan":
            return .maglev
        case "apm", "skyrail", "monorail",
             "taoyuanairport1000", "taoyuanairport2000", "meitetsu2000",
             "mtrairportexpress", "mtrsouthislandline", "mtrdisneylandline",
             "wenhu", "wenhuval256", "wenhu370", "sanying":
            return .airport
        case "blue", "emu100", "alishan", "forestrailway", "hkpeaktram",
             "kumamototram", "kumamototram1200", "nagasakitram", "nagasakitram300",
             "kagoshimatram", "kagoshimatram9500",
             "kyushuasoboy", "kyushuyufuinomori", "kyushutamatebako", "kyushukawasemiyamasemi":
            return .meiji
        case "a", "b", "l", "c381", "metroc341", "metroc371", "metroc381", "metro",
             "circular610", "taichunggreen", "danhailrt", "ankenglrt", "kaohsiung",
             "klrtcaf", "klrtcitadis", "redcommuter",
             "emu500", "emu700", "emu800", "emu900", "keikyunew1000", "kyushu815", "kyushu305",
             "jrcentral313", "jrcentral315", "jrwest223", "hankyu2300", "osakametro30000",
             "jrwest225", "keihan8000", "keihan3000", "keihan13000", "hanshin1000", "jrwest323", "jrwest321", "jrwest207", "hankyu1000",
             "hankyu8000", "hankyu9000", "hankyu1300",
             "kyotosubway20", "kitaosaka9000", "kitaosaka8000", "hanshin5700", "hanshin8000", "nankai8300", "nankai12000",
             "kintetsu5200", "kintetsu5820", "kintetsu8a", "kintetsu9020", "kintetsu2610", "meitetsu3500", "aonami1000", "nagoyan1000", "nagoya2000", "nagoya5050", "meitetsu2200",
             "jreaste235", "jreaste233_1000", "jreaste233_0", "jreaste233_3000", "tokyometro1000", "tokyometro2000", "keio5000", "keikyu2100", "odakyu5000", "tokyu2020",
             "osakametro20", "osakametro22", "osakametro23", "osakametro25", "osakametro30000a",
             "mtrurbanline", "mtrtuenmaline", "mtreastrailline", "mtrtungchung",
             "fukuokaairportline", "fukuokakaizukaline", "fukuokananakumaline":
            return .slim
        case "c", "d", "e200ck", "e500ck", "r100ck", "r200ck",
             "e200chukuang", "e500chukuang", "r100chukuang", "r200chukuang",
             "mingri", "star", "formosastar",
             "pushpull", "pushpulle1000", "dr3100", "dr1000",
             "dieselloco", "dieselelectricset", "dieselexpress", "dieselrailcar",
             "freight", "bulk", "cement", "empty",
             "kyushu783", "kyushu787", "kyushu883", "kyushukiha185", "kyushukiha200", "kyushukiha220",
             "finlandintercity", "finlandintercitysr3", "finlandnight",
             "alishanevi": // Decision 2450.
            return .standard
        default:
            break
        }

        // Prefix / family fallbacks (e.g., Tram sub-units, Kyushu/Shinkansen additions).
        if normalized.contains("steam") { return .steam }
        if normalized.contains("tram") { return .meiji }
        if normalized.contains("airport") || normalized.contains("monorail") || normalized.contains("skyrail") || normalized.contains("apm") {
            return .airport
        }
        if normalized.contains("n700") || normalized.contains("shinkansen") || normalized.contains("maglev") {
            return .maglev
        }
        if normalized.contains("lrt") || normalized.contains("metro") || normalized.contains("mtr") || normalized.contains("emu") || normalized.contains("fukuoka") {
            return .slim
        }
        return .standard
    }

    /// Maps every `TrainType` directly when no rendered model set key is available.
    public static func variant(forTrainType type: TrainType) -> Map3DCabVariant {
        switch type {
        case .steam, .midsummerFormosa:
            .steam
        case .maglev, .highSpeed, .emu3000, .taroko, .puyuma, .haiFeng, .shanLan:
            .maglev
        case .apm, .skyRail, .monorail:
            .airport
        case .blueTrain, .emu100, .alishan:
            .meiji
        case .a, .b, .l, .emu800, .c381, .keikyuNew1000, .jrEastCommuter:
            .slim
        case .c, .d, .e200ChuKuang, .e500ChuKuang, .r100ChuKuang, .r200ChuKuang,
             .mingRi, .formosaStar, .pushPull, .dr3100, .dr1000:
            .standard
        default:
            variant(forModelKey: type.rawValue)
        }
    }
}

/// Decision 1186: UI toggle settings and reversed-Z cab/world depth partitioning.
public enum Map3DCabViewMode {
    /// `@AppStorage` key persisted on device for **"顯示駕駛台／純淨視野"** (`Show Cab / Clean View`).
    public static let storageKey = "map.showsCabInterior"

    /// Default visibility when no user preference has been saved yet.
    public static let defaultShowsCabInterior = true

    /// Shared world depth ceiling (reversed-Z `[0.0, 0.990]`) when the 3D cab interior is active,
    /// leaving `[0.991, 1.0]` strictly in front for the cab interior, wipers and windshield glass.
    public static let worldDepthScale: Float = 0.990
    public static let cabDepthBias: Float = 0.991
    public static let cabDepthScale: Float = 0.009
    public static let cabNear: Float = 0.08
    public static let cabFar: Float = 25.0

    /// Full control caption used in menus, settings, and accessibility labels.
    public static func toggleTitle(in language: DisplayLanguage) -> String {
        language.text("Show Cab / Clean View", "顯示駕駛台／純淨視野")
    }

    /// State-specific short status action label reflecting whether the cab is currently shown.
    public static func statusText(showsCab: Bool, in language: DisplayLanguage) -> String {
        showsCab
            ? language.text("Clean View", "純淨視野")
            : language.text("Show Cab", "顯示駕駛台")
    }

    /// Short compact pill/menu subtitle showing current mode alongside the main toggle title.
    public static func modeLabel(showsCab: Bool, in language: DisplayLanguage) -> String {
        showsCab
            ? language.text("Cab Visible", "顯示駕駛台")
            : language.text("Clean View", "純淨視野")
    }
}

extension Map3DCamera {
    /// View matrix placed at `(0, 0, 0)` looking along the camera's own heading and pitch
    /// so eye-relative cab vertices have sub-millimetre float32 precision anywhere on the map.
    public var eyeOriginView: Map3DMatrix {
        let look = (target - eye).normalized ?? Map3DPoint(0, -1, 0)
        let back = -look
        let side = right
        let up = back.cross(side).normalized ?? forward
        return Map3DMatrix(columns: [
            side.x, up.x, back.x, 0,
            side.y, up.y, back.y, 0,
            side.z, up.z, back.z, 0,
            0, 0, 0, 1,
        ])
    }

    /// Reversed-Z world projection scaled by `depthScale` (`<= 1.0`) so world geometry and
    /// falling rain streaks strictly yield to a closer depth band when a 3D cab is visible.
    public func scaledProjection(depthScale: Float) -> Map3DMatrix {
        let aspect = max(viewport.width, 1) / max(viewport.height, 1)
        let f = 1 / tanf(fieldOfViewTall / 2)
        let (near, far) = depthRange
        return Map3DMatrix(columns: [
            f / aspect, 0, 0, 0,
            0, f, 0, 0,
            -Float(framingShift.x), -Float(framingShift.y), depthScale * (near / (far - near)), -1,
            0, 0, depthScale * (near * far / (far - near)), 0,
        ])
    }

    /// View-projection matrix for the 3D cab interior pass (`eye = 0`, close `near = 0.08 m`,
    /// `far = 25 m`) packed into reversed-Z `[depthBias, depthBias + depthScale]`.
    public func cabViewProjection(
        near: Float = Map3DCabViewMode.cabNear,
        far: Float = Map3DCabViewMode.cabFar,
        depthBias: Float = Map3DCabViewMode.cabDepthBias,
        depthScale: Float = Map3DCabViewMode.cabDepthScale
    ) -> Map3DMatrix {
        let aspect = max(viewport.width, 1) / max(viewport.height, 1)
        let f = 1 / tanf(fieldOfViewTall / 2)
        let proj = Map3DMatrix(columns: [
            f / aspect, 0, 0, 0,
            0, f, 0, 0,
            // Decision 1263: moved aside with the world behind it.
            -Float(framingShift.x), -Float(framingShift.y), depthScale * (near / (far - near)) - depthBias, -1,
            0, 0, depthScale * (near * far / (far - near)), 0,
        ])
        return proj * eyeOriginView
    }
}

extension Map3DCabMeshData {
    static var encoded: [String: String] { Map3DMeshData.Map3DCabMeshData.encoded }
}
