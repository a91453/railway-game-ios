import Foundation

/// Presentation-layer line era style (`FUSE-LINE-ERA`): switches trackside
/// accessories between modern and vintage appearances without touching
/// ``GameCore`` rules or save data.
public enum Map3DLineEra: String, CaseIterable, Hashable, Sendable {
    case modern
    case vintage
}

/// Vintage line-era trackside accessories (`FUSE-LINE-ERA`, #821): the local
/// studio's five palette-coloured models (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/line-era-vintage-2026-11/revision-2`; lessons in
/// `docs/studio/lessons/line-era-vintage.md`), each with a near and a far LOD:
/// - ``Unit/catenaryWood``: tapered octagonal wooden single-track catenary mast
///   with concrete collar, steel cantilever arm, brace and ceramic insulators;
/// - ``Unit/catenaryLattice``: four-leg tapered steel-lattice catenary mast
///   with concrete footing, cantilever arm, brace and ceramic insulators;
/// - ``Unit/semaphoreGo``: single-arm semaphore signal showing clear (45° down),
///   red/white front face (`-x`) and white/black back face (`+x`);
/// - ``Unit/semaphoreStop``: single-arm semaphore signal showing stop (0° level);
/// - ``Unit/woodFence``: 10.0 m seamless trackside timber fence (5 posts at
///   2.0 m spacing with concrete footings and two continuous horizontal rails).
///
/// Written into ``Map3DVintageLineAccessoriesMesh`` by
/// `tools/train-models/glb_to_swift.py` (metres, `+x` along track, `+y`
/// transverse — toward the track centre at `y = +2.45 m` for catenary masts,
/// arm side for semaphores, rail face for fences — `+z` up, ground at `z = 0`).
/// None uses glowing faces, glass, or text/signage.
public enum Map3DVintageLineAccessories {
    /// The five vintage accessories, named by their GLB stems.
    public enum Unit: String, CaseIterable, Sendable {
        case catenaryLattice = "vintage-catenary-lattice"
        case catenaryWood = "vintage-catenary-wood"
        case semaphoreGo = "vintage-semaphore-go"
        case semaphoreStop = "vintage-semaphore-stop"
        case woodFence = "vintage-wood-fence"
    }

    /// Vintage overhead-line mast style for a track line.
    public enum MastStyle: String, CaseIterable, Hashable, Sendable {
        /// Tapered octagonal wooden pole (single-track / rural branch lines).
        case wood
        /// Four-leg steel-lattice mast (mainlines / double-track corridors).
        case lattice

        /// The corresponding accessory unit.
        public var unit: Unit {
            switch self {
            case .wood: .catenaryWood
            case .lattice: .catenaryLattice
            }
        }

        /// Concrete foundation width (metres) matching the model's base collar.
        var foundationWidth: Float {
            switch self {
            case .wood: 0.44
            case .lattice: 0.62
            }
        }

        /// Mast tip height above rail level (metres), from the studio geometry.
        var mastTop: Float {
            switch self {
            case .wood: 6.68
            case .lattice: 6.65
            }
        }
    }

    /// The 10 palette colours in `glb_to_swift.py --materials` order:
    /// `trainRed`, `sidewalk`, `signalGreen`, `mastSteel`, `steel`, `concrete`,
    /// `trunk`, `timber`, `trackInsulator`, `dark`.
    static let meshPalette: [UInt32] = [
        Map3DPalette.trainRed,
        Map3DPalette.sidewalk,
        Map3DContainerWagon.green,
        Map3DPalette.mastSteel,
        Map3DPalette.steel,
        Map3DPalette.concrete,
        Map3DPalette.trunk,
        Map3DPalette.timber,
        Map3DPalette.trackInsulator,
        Map3DPalette.dark,
    ]

    /// Seamless length of one ``Unit/woodFence`` module along `+x`, metres.
    public static let fenceSegmentLength: Float = 10

    /// Horizontal reach of both catenary masts' lower registration arm from
    /// the mast origin toward the track centre (`y = 2.45 m`), metres.
    static let catenaryRegistrationReach: Float = 2.55

    /// The GLB / encoded table key for `unit` (near or far).
    public static func modelName(_ unit: Unit, far: Bool = false) -> String {
        unit.rawValue + (far ? "-far" : "")
    }

    /// Decodes `unit` (near or far) into a model in the studio coordinate space
    /// (`+x` along track, `+y` transverse, `+z` up, ground at `z = 0`).
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = modelName(unit, far: far)
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette)
    }

    /// Cached decoded meshes for all 10 near/far variants so chunk building
    /// avoids repeated base64 decoding.
    private static let cached: [String: Map3DModelPack.Model] = {
        var table: [String: Map3DModelPack.Model] = [:]
        for unit in Unit.allCases {
            for far in [false, true] {
                if let decoded = model(unit, far: far) {
                    table[modelName(unit, far: far)] = decoded
                }
            }
        }
        return table
    }()

    /// Stamps `unit` (near or far) into `mesh` with its origin at `foot`.
    /// `along` maps model `+x` (horizontal) and `side` maps model `+y`
    /// (horizontal); if `along × side` points downward, `along` is negated so
    /// the transform stays a proper right-handed rotation (determinant `+1`,
    /// outward triangle winding preserved). Returns `false` if the model is
    /// unavailable or the basis is degenerate.
    @discardableResult
    static func add(_ unit: Unit, far: Bool = false, to mesh: inout Map3DMesh,
                    at foot: Map3DPoint, along: Map3DPoint, side: Map3DPoint) -> Bool {
        guard let decoded = cached[modelName(unit, far: far)],
              let transverse = Map3DPoint(side.x, 0, side.z).normalized,
              var forward = Map3DPoint(along.x, 0, along.z).normalized else { return false }
        let up = Map3DPoint(0, 1, 0)
        if forward.cross(transverse).y < 0 { forward = forward * -1 }
        let vertices = decoded.vertices
        for start in stride(from: 0, to: vertices.count, by: 3) {
            mesh.appendTriangle(vertices[start..<start + 3].map { v in
                Map3DVertex(foot + forward * v.x + transverse * v.y + up * v.z,
                            normal: forward * v.nx + transverse * v.ny + up * v.nz,
                            color: v.color, layer: v.layer)
            })
        }
        return true
    }

    /// Stamps a vintage catenary mast (`wood` or `lattice`) at `foot`, with
    /// its cantilever arm reaching along `inward` toward the track centre.
    @discardableResult
    static func addCatenaryMast(_ style: MastStyle, far: Bool = false, to mesh: inout Map3DMesh,
                                at foot: Map3DPoint, along: Map3DPoint, towardTrack inward: Map3DPoint) -> Bool {
        add(style.unit, far: far, to: &mesh, at: foot, along: along, side: inward)
    }

    /// Stamps a single-arm vintage semaphore (`go` or `stop`) at `foot` beside
    /// a track whose oncoming trains travel along `along` (the red/white front
    /// face points toward `-along`, and the arm extends outward to the left).
    @discardableResult
    static func addSemaphore(go: Bool, far: Bool = false, to mesh: inout Map3DMesh,
                             at foot: Map3DPoint, facingOncoming along: Map3DPoint) -> Bool {
        guard let forward = Map3DPoint(along.x, 0, along.z).normalized else { return false }
        let left = Map3DPoint(forward.z, 0, -forward.x)
        return add(go ? .semaphoreGo : .semaphoreStop, far: far, to: &mesh, at: foot, along: forward, side: left)
    }

    /// Stamps one 10.0 m seamless wooden fence segment centred at `centre`,
    /// running along `along` with its horizontal rail face toward `outward`.
    @discardableResult
    static func addWoodFence(far: Bool = false, to mesh: inout Map3DMesh,
                             at centre: Map3DPoint, along: Map3DPoint, outward: Map3DPoint) -> Bool {
        add(.woodFence, far: far, to: &mesh, at: centre, along: along, side: outward)
    }

    /// Stamps seamless 10.0 m ``Unit/woodFence`` segments along `path` at
    /// `offset` metres to `side` (`+1` right, `-1` left), seated on `ground`.
    /// Returns the number of segments placed.
    @discardableResult
    static func addWoodFenceRun(along path: Map3DStreetLife.Path, side: Float, offset: Float,
                                ground: (Float, Float) -> Float, far: Bool = false,
                                into mesh: inout Map3DMesh) -> Int {
        let half = fenceSegmentLength / 2
        guard path.length >= fenceSegmentLength else { return 0 }
        var placed = 0
        var distance = half
        while distance + half <= path.length + 0.01 {
            let sample = path.at(min(distance, path.length))
            let outward = sample.right * (side >= 0 ? 1 : -1)
            let baseXZ = sample.point + outward * offset
            let foot = Map3DPoint(baseXZ.x, ground(baseXZ.x, baseXZ.z), baseXZ.z)
            if addWoodFence(far: far, to: &mesh, at: foot, along: sample.along, outward: outward) {
                placed += 1
            }
            distance += fenceSegmentLength
        }
        return placed
    }
}
