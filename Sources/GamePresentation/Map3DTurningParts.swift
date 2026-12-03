import Foundation

// Decision 1110: the parts of a registered landmark that turn: a
// carousel's platform, a ride's arms, the teacups on their turntable, a
// big wheel's rotor. The landmark's own meshes (``Map3DLandmarkRegistration``)
// hold everything that stands still and leave these out; each part is a
// model of the pack (``Map3DModelPack``), near and far, drawn every frame
// as the reindeer are (``Map3DReindeerHerd``), turned about its axle by
// the time of day. Where each stands is worked out as the scene is built,
// with its landmark (``Map3DScene/Builder/addHongKongLandmarks(frame:snapshot:)``):
// at its landmark's placed foot, so a part turns where its landmark stands
// and nowhere its landmark was left out.
//
// Phase 4a (docs/research/MAP3D_TRAIN_FIRST_TIERING_PERF_ANIM_SPEC_2026-12-03.md §3):
// backward-compatible extension of the rigid-body transform core (zero skeletal
// skinning) to support `.spin`, `.swing`, `.bob`, and `.slide`, deterministic
// per-placement `phaseOffset`, importance `Category`, and ``Map3DMicroAnim``
// quality/thermal/Reduce-Motion guardrails.
//
// The references have nothing that turns a landmark's part (the owner's
// `Railway/` scenes animate trains and people, not rides); the layer is
// this project's own.

/// Decision 1110 + Phase 4a: one rigid-body animated part of a registered
/// landmark or along-line structure (zero skeletal skinning).
public struct Map3DTurningPart: Sendable {
    /// Which way a rotational axle runs.
    public enum Axis: Sendable, Equatable {
        /// Upright: it turns round seen from above (a carousel, a tower crane jib).
        case vertical
        /// Level, pointing `facing` degrees from east towards north: it
        /// turns in the upright plane across it (a big wheel, a wind turbine,
        /// a crossing boom).
        case horizontal(facing: Float)

        /// Unit vector in the part's (east, north, up) space.
        public var unitVector: (Float, Float, Float) {
            switch self {
            case .vertical: return (0, 0, 1)
            case let .horizontal(facing):
                let radians = facing * .pi / 180
                return (cosf(radians), sinf(radians), 0)
            }
        }
    }

    /// A direction vector in the part's (east, north, up) space for `.slide`.
    public struct Direction: Equatable, Sendable {
        public let east: Float
        public let north: Float
        public let up: Float

        public init(east: Float, north: Float, up: Float) {
            self.east = east
            self.north = north
            self.up = up
        }

        public static let east = Direction(east: 1, north: 0, up: 0)
        public static let north = Direction(east: 0, north: 1, up: 0)
        public static let up = Direction(east: 0, north: 0, up: 1)

        /// Unit vector, or `(0, 0, 1)` when zero-length or non-finite.
        public var normalized: (Float, Float, Float) {
            let length = (east * east + north * north + up * up).squareRoot()
            guard length.isFinite, length > 1e-6 else { return (0, 0, 1) }
            return (east / length, north / length, up / length)
        }
    }

    /// Waveform for reciprocating `.swing` motions.
    public enum Easing: Equatable, Sendable {
        /// Smooth harmonic sine wave (pendulum ride, moored boat).
        case sine
        /// Smoothstep ramp between extremes with dwell fraction (0...0.45) at each end
        /// (tower crane jib, port crane boom).
        case smoothDwell(dwellFraction: Float)
    }

    /// Rigid-body motion pattern (pure rotation + translation, zero bone skinning).
    public enum Motion: Equatable, Sendable {
        /// Continuous rotation about `axis`. `secondsPerTurn < 0` turns the opposite way.
        case spin(axis: Axis, secondsPerTurn: Float)
        /// Reciprocating oscillation about `axis`: `centerRadians ± amplitudeRadians`.
        case swing(axis: Axis, amplitudeRadians: Float, centerRadians: Float = 0,
                   periodSeconds: Float, easing: Easing = .sine)
        /// Vertical sinusoidal heave (`±amplitudeMetres`) with optional 90°-shifted tilt
        /// (moored boat, hot-air balloon, fountain crown).
        case bob(amplitudeMetres: Float, periodSeconds: Float,
                 tiltAxis: Axis? = nil, tiltRadians: Float = 0)
        /// Bounded linear reciprocation along `direction` by `travelMetres` with smoothstep
        /// ease-in/out and endpoint dwell (`dwellFraction` clamped to `0...0.45`).
        case slide(direction: Direction, travelMetres: Float, periodSeconds: Float,
                   dwellFraction: Float = 0.2)
    }

    /// Priority class for distance culling and ``Map3DMicroAnim`` quality degradation.
    public enum Category: Int, Comparable, CaseIterable, Sendable {
        /// Railway functional parts (crossing booms): kept in Battery Saver; still only when paused or Reduce Motion.
        case railwayFunctional = 0
        /// Large corridor landmarks (> 25 m silhouette, e.g. Ferris wheels, observation towers).
        case landmark = 1
        /// Everyday corridor & building scenery (cranes, turbines, moored boats, fountains).
        case scenery = 2

        public static func < (a: Category, b: Category) -> Bool { a.rawValue < b.rawValue }

        /// Distance within which the near model is chosen (metres, at `reach = 1`).
        public var nearReach: Float {
            switch self {
            case .railwayFunctional: return 450
            case .landmark: return 600
            case .scenery: return 350
            }
        }

        /// Distance within which the part actively animates (metres, at `reach = 1`).
        public var animReach: Float {
            switch self {
            case .railwayFunctional: return 700
            case .landmark: return 2_400
            case .scenery: return 600
            }
        }

        /// Distance beyond which the part is culled completely (metres).
        /// Between `animReach` and `farReach`, the part holds its static rest pose.
        public var farReach: Float {
            switch self {
            case .railwayFunctional: return 700
            case .landmark: return 6_000
            case .scenery: return 1_200
            }
        }
    }

    /// Its near model's name in the pack (its far one's is `<name>-far`);
    /// parts of one shape and colour (a big wheel's cabins) share it.
    public let name: String
    /// The colour of each of its materials, as its landmark's palette.
    let palette: [UInt32]
    /// Its near and far models in the pack's encoding
    /// (``Map3DRedCommuter/decodedMesh(_:named:palette:glass:lamps:perMetre:)``),
    /// metres east, north and up of its axle's point as it stands at the
    /// start of a turn.
    let encoded: [String: String]
    /// The encoding's units a metre.
    let perMetre: Float
    /// Its axle's point, metres east, north and up of its landmark's
    /// middle and foot.
    public let pivot: (east: Float, north: Float, up: Float)
    /// Rigid-body motion pattern.
    public let motion: Motion
    /// The index among its landmark's parts of the part that carries it
    /// round, which comes before it (a teacup on its turntable, a big
    /// wheel's gondola on its rotor, a gantry trolley on a sliding bridge);
    /// `nil` for one on the landmark itself.
    public let carrier: Int?
    /// Priority class for distance culling and ``Map3DMicroAnim`` budgeting.
    public let category: Category
    /// Whether instances at different map coordinates stagger their cycle phase
    /// deterministically (``Map3DMicroAnim/phaseOffset(foot:partIndex:)``).
    public let staggerPhase: Bool
    /// Optional explicit phase override in `[0, 1)`; `nil` uses `staggerPhase`.
    public let phaseOffset: Float?

    /// Primary rotational axis (for backward compatibility with `.spin` callers).
    public var axis: Axis {
        switch motion {
        case let .spin(axis, _), let .swing(axis, _, _, _, _): return axis
        case let .bob(_, _, tiltAxis, _): return tiltAxis ?? .vertical
        case .slide: return .vertical
        }
    }

    /// Cycle period in seconds (signed for `.spin`, positive for `.swing`/`.bob`/`.slide`).
    public var secondsPerTurn: Float {
        switch motion {
        case let .spin(_, secondsPerTurn): return secondsPerTurn
        case let .swing(_, _, _, periodSeconds, _): return periodSeconds
        case let .bob(_, periodSeconds, _, _): return periodSeconds
        case let .slide(_, _, periodSeconds, _): return periodSeconds
        }
    }

    /// Legacy Decision 1110 initializer (continuous `.spin`, `.landmark` category, zero phase stagger).
    public init(name: String, palette: [UInt32], encoded: [String: String], perMetre: Float = 1000,
                pivot: (east: Float, north: Float, up: Float), axis: Axis = .vertical, secondsPerTurn: Float, carrier: Int? = nil) {
        self.init(name: name, palette: palette, encoded: encoded, perMetre: perMetre, pivot: pivot,
                  motion: .spin(axis: axis, secondsPerTurn: secondsPerTurn), carrier: carrier,
                  category: .landmark, staggerPhase: false, phaseOffset: nil)
    }

    /// Generalized Phase 4a initializer supporting `.spin`, `.swing`, `.bob`, and `.slide`.
    public init(name: String, palette: [UInt32], encoded: [String: String], perMetre: Float = 1000,
                pivot: (east: Float, north: Float, up: Float), motion: Motion, carrier: Int? = nil,
                category: Category = .scenery, staggerPhase: Bool = true, phaseOffset: Float? = nil) {
        self.name = name
        self.palette = palette
        self.encoded = encoded
        self.perMetre = perMetre
        self.pivot = pivot
        self.motion = motion
        self.carrier = carrier
        self.category = category
        self.staggerPhase = staggerPhase
        self.phaseOffset = phaseOffset
    }

    /// Its near or far model; `nil` if it does not decode
    /// (`Map3DTurningPartsTests` keeps that from happening).
    func model(far: Bool) -> Map3DModelPack.Model? {
        let name = self.name + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: palette, perMetre: perMetre)
    }

    /// Normalized cycle phase in `[0, 1)` for `second`, `period`, and `phase`.
    /// Reduces `second` modulo `period` before adding `phase` to keep precision at large timestamps.
    static func unitPhase(at second: Double, period: Float, phase: Float) -> Float {
        let span = Double(abs(period))
        guard span.isFinite, span > 0, second.isFinite, phase.isFinite else { return 0 }
        let base = second.truncatingRemainder(dividingBy: span) / span
        let combined = (base + Double(phase)).truncatingRemainder(dividingBy: 1)
        return Float(combined < 0 ? combined + 1 : combined)
    }

    /// Cubic smoothstep on `0...1`.
    static func smoothstep(_ t: Float) -> Float {
        guard t.isFinite else { return 0 }
        let x = min(max(t, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Symmetric reciprocating ramp `0 → 1 → 0` over `phase ∈ [0, 1)` with smoothstep
    /// transitions and `dwellFraction` (clamped to `0...0.45`) held at each endpoint.
    static func reciprocate(phase u: Float, dwellFraction: Float) -> Float {
        let d = dwellFraction.isFinite ? min(max(dwellFraction, 0), 0.45) : 0
        let move = (1 - 2 * d) * 0.5
        if u < move {
            return smoothstep(u / move)
        } else if u < move + d {
            return 1
        } else if u < 2 * move + d {
            return 1 - smoothstep((u - move - d) / move)
        } else {
            return 0
        }
    }

    /// How far round it has turned at `second` (radians, the right-hand
    /// way about its axle): 0 (or `centerRadians` for `.swing`) with Reduce
    /// Motion on (`still`).
    func angle(at second: Double, phase: Float = 0, still: Bool) -> Float {
        switch motion {
        case let .spin(_, secondsPerTurn):
            guard !still, secondsPerTurn != 0 else { return 0 }
            let turned = Self.unitPhase(at: second, period: secondsPerTurn, phase: phase)
            return turned * 2 * .pi * (secondsPerTurn < 0 ? -1 : 1)
        case let .swing(_, amplitude, center, period, easing):
            guard !still, period != 0 else { return center }
            let u = Self.unitPhase(at: second, period: period, phase: phase)
            let wave: Float = switch easing {
            case .sine: sinf(u * 2 * .pi)
            case let .smoothDwell(dwell): 2 * Self.reciprocate(phase: u, dwellFraction: dwell) - 1
            }
            return center + amplitude * wave
        case let .bob(_, period, tiltAxis, tiltRadians):
            guard !still, period != 0, tiltAxis != nil, tiltRadians != 0 else { return 0 }
            let u = Self.unitPhase(at: second, period: period, phase: phase)
            return tiltRadians * cosf(u * 2 * .pi)
        case .slide:
            return 0
        }
    }

    /// Local rigid-body rotation and translation `(east, north, up)` relative
    /// to `pivot` at `second` and cycle `phase`.
    func localTransform(at second: Double, phase: Float = 0, still: Bool) -> (turn: Map3DTurn, offset: (Float, Float, Float)) {
        switch motion {
        case let .spin(axis, _), let .swing(axis, _, _, _, _):
            let theta = angle(at: second, phase: phase, still: still)
            let turn = theta == 0 ? Map3DTurn.none : Map3DTurn(axle: axis.unitVector, angle: theta)
            return (turn, (0, 0, 0))
        case let .bob(amplitude, period, tiltAxis, tiltRadians):
            guard !still, period != 0 else { return (.none, (0, 0, 0)) }
            let u = Self.unitPhase(at: second, period: period, phase: phase)
            let rad = u * 2 * .pi
            let heave = amplitude * sinf(rad)
            let turn: Map3DTurn
            if let tiltAxis, tiltRadians != 0 {
                let tilt = tiltRadians * cosf(rad)
                turn = tilt == 0 ? .none : Map3DTurn(axle: tiltAxis.unitVector, angle: tilt)
            } else {
                turn = .none
            }
            return (turn, (0, 0, heave))
        case let .slide(direction, travel, period, dwell):
            guard !still, period != 0, travel != 0 else { return (.none, (0, 0, 0)) }
            let u = Self.unitPhase(at: second, period: period, phase: phase)
            let p = Self.reciprocate(phase: u, dwellFraction: dwell)
            let unit = direction.normalized
            let dist = travel * p
            return (.none, (unit.0 * dist, unit.1 * dist, unit.2 * dist))
        }
    }

    /// Its axle as a unit vector, east, north and up.
    var axle: (Float, Float, Float) { axis.unitVector }
}

/// Decision 1110: a turn about an axle, east, north and up, as three
/// columns.
struct Map3DTurn: Equatable, Sendable {
    var columns: [(Float, Float, Float)]

    static let none = Map3DTurn(columns: [(1, 0, 0), (0, 1, 0), (0, 0, 1)])

    /// The turn by `angle` radians about unit `axle` (Rodrigues).
    init(axle: (Float, Float, Float), angle: Float) {
        let (x, y, z) = axle, c = cosf(angle), s = sinf(angle), t = 1 - c
        columns = [(t * x * x + c, t * x * y + s * z, t * x * z - s * y),
                   (t * x * y - s * z, t * y * y + c, t * y * z + s * x),
                   (t * x * z + s * y, t * y * z - s * x, t * z * z + c)]
    }

    init(columns: [(Float, Float, Float)]) {
        self.columns = columns
    }

    static func == (a: Map3DTurn, b: Map3DTurn) -> Bool {
        zip(a.columns, b.columns).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2 }
    }

    func applied(to v: (Float, Float, Float)) -> (Float, Float, Float) {
        let (a, b, c) = (columns[0], columns[1], columns[2])
        return (a.0 * v.0 + b.0 * v.1 + c.0 * v.2, a.1 * v.0 + b.1 * v.1 + c.1 * v.2, a.2 * v.0 + b.2 * v.1 + c.2 * v.2)
    }

    /// This turn after `first`.
    func after(_ first: Map3DTurn) -> Map3DTurn {
        Map3DTurn(columns: first.columns.map(applied))
    }
}

/// Decision 1110: the turning parts of the landmarks a scene stands, drawn
/// each frame (``add(to:pack:eye:second:still:reach:)``).
public struct Map3DTurningRides: Equatable, Sendable {
    /// One landmark with parts that turn, as it stands in the scene: its
    /// id and where its middle's foot is.
    public struct Placement: Equatable, Sendable {
        public let landmark: String
        public let foot: Map3DPoint

        public init(landmark: String, foot: Map3DPoint) {
            self.landmark = landmark
            self.foot = foot
        }
    }

    public let placements: [Placement]

    public init(placements: [Placement]) {
        self.placements = placements
    }

    public var isEmpty: Bool { placements.isEmpty }

    /// The registered landmarks that have parts that turn, by id.
    static let landmarks: [String: Map3DLandmarkRegistration] = Dictionary(
        Map3DLandmarkRegistry.landmarks.filter { !$0.turning.isEmpty }.map { ($0.id, $0) }) { first, _ in first }

    /// Every registered part's models, near then far, in the registry's
    /// order, once a name (a big wheel's cabins of one colour share
    /// theirs): the pack's group after the others and before the route
    /// bus.
    static var drawn: [Map3DModelPack.Model] {
        var seen = Set<String>()
        return Map3DLandmarkRegistry.landmarks.flatMap(\.turning).filter { seen.insert($0.name).inserted }
            .flatMap { part in [false, true].compactMap { part.model(far: $0) } }
    }

    /// How near the camera a part is drawn near, and at all, metres: a
    /// ride's platform is a few metres across, a big wheel's rotor some
    /// sixty, and the landmark round it stands far past both.
    public static let nearReach: Float = 600
    public static let farReach: Float = 6_000

    /// Resolved cycle phase for `part` at `foot` and `index`.
    static func resolvedPhase(of part: Map3DTurningPart, at foot: Map3DPoint, index: Int) -> Float {
        if let explicit = part.phaseOffset { return explicit }
        return part.staggerPhase ? Map3DMicroAnim.phaseOffset(foot: foot, partIndex: index) : 0
    }

    /// Where part `index` of `landmark` placed with its foot at `foot`
    /// stands at `second`: its axle's point in the scene and its turn
    /// (east, north and up), its carriers' rigid turns and translations
    /// applied before its own.
    static func pose(of index: Int, in landmark: Map3DLandmarkRegistration, foot: Map3DPoint, second: Double, still: Bool)
        -> (point: Map3DPoint, turn: Map3DTurn) {
        let part = landmark.turning[index]
        let ownPhase = resolvedPhase(of: part, at: foot, index: index)
        let own = part.localTransform(at: second, phase: ownPhase, still: still)
        var pivot = (part.pivot.east + own.offset.0, part.pivot.north + own.offset.1, part.pivot.up + own.offset.2)
        var turn = own.turn
        var carrier = part.carrier
        // Each carrier translates and swings the child's pivot round its own and turns it with it.
        var seen = Set<Int>()
        while let at = carrier, landmark.turning.indices.contains(at), at < index, seen.insert(at).inserted {
            let carrying = landmark.turning[at]
            let carrierPhase = resolvedPhase(of: carrying, at: foot, index: at)
            let carried = carrying.localTransform(at: second, phase: carrierPhase, still: still)
            let centre = (carrying.pivot.east, carrying.pivot.north, carrying.pivot.up)
            let moved = carried.turn.applied(to: (pivot.0 - centre.0, pivot.1 - centre.1, pivot.2 - centre.2))
            pivot = (centre.0 + carried.offset.0 + moved.0,
                     centre.1 + carried.offset.1 + moved.1,
                     centre.2 + carried.offset.2 + moved.2)
            turn = carried.turn.after(turn)
            carrier = carrying.carrier
        }
        return (Map3DPoint(foot.x + pivot.0, foot.y + pivot.2, foot.z - pivot.1), turn)
    }

    /// The pack's instance of model `model` turned by `turn` with its
    /// axle's point at `point`: its east, north and up as the scene's x,
    /// -z and y.
    static func instance(_ model: Int, at point: Map3DPoint, turn: Map3DTurn) -> Map3DInstance {
        let c = turn.columns.map { [$0.0, $0.2, -$0.1, 0] }
        return Map3DInstance(model: model, transform: c[0] + c[1] + c[2] + [point.x, point.y, point.z, 1], stripe: (1, 1, 1))
    }

    /// Adds the parts seen from `eye` to `frame` as they stand at `second`
    /// (``Map3DCoaches``'s reach for the far models: `reach`); standing at
    /// the start of their turn with Reduce Motion on (`still`); nothing
    /// for a part the pack lacks.
    public func add(to frame: inout Map3DTrains.Frame, pack: Map3DModelPack, eye: Map3DPoint, second: Double, still: Bool,
                    reach: Float = 1) {
        for placement in placements {
            guard let landmark = Self.landmarks[placement.landmark] else { continue }
            let away = (placement.foot - eye).length
            guard away < Self.farReach else { continue }
            let far = away >= Self.nearReach * reach
            for index in landmark.turning.indices {
                let part = landmark.turning[index]
                guard let model = pack.index(of: part.name + (far ? "-far" : "")) else { continue }
                let pose = Self.pose(of: index, in: landmark, foot: placement.foot, second: second, still: still)
                frame.instances.append(Self.instance(model, at: pose.point, turn: pose.turn))
            }
        }
    }

    /// Phase 4a budget-governed emission: evaluates placements sorted by
    /// `(category, distanceFromEye)`, enforces ``Map3DMicroAnim/Budget``
    /// per-frame active part and triangle caps atomically per placement
    /// (preventing half-frozen assemblies), freezes parts past `animReach`
    /// or over budget at their canonical rest pose, and culls past `farReach`.
    @discardableResult
    public func add(to frame: inout Map3DTrains.Frame, pack: Map3DModelPack, eye: Map3DPoint, second: Double,
                    budget: Map3DMicroAnim.Budget, reach: Float = 1) -> Map3DMicroAnim.FrameUsage {
        add(to: &frame, pack: pack, eye: eye, second: second, budget: budget, reach: reach, registry: Self.landmarks)
    }

    /// Testable internal entrypoint accepting a custom landmark lookup dictionary.
    @discardableResult
    func add(to frame: inout Map3DTrains.Frame, pack: Map3DModelPack, eye: Map3DPoint, second: Double,
             budget: Map3DMicroAnim.Budget, reach: Float = 1,
             registry: [String: Map3DLandmarkRegistration]) -> Map3DMicroAnim.FrameUsage {
        var usage = Map3DMicroAnim.FrameUsage()
        struct Candidate {
            let placementIndex: Int
            let placement: Placement
            let landmark: Map3DLandmarkRegistration
            let category: Map3DTurningPart.Category
            let distance: Float
        }
        var candidates: [Candidate] = []
        candidates.reserveCapacity(placements.count)
        for (placementIndex, placement) in placements.enumerated() {
            guard let landmark = registry[placement.landmark], !landmark.turning.isEmpty else { continue }
            let category = landmark.turning.map(\.category).min() ?? .scenery
            let distance = (placement.foot - eye).length
            if distance >= category.farReach {
                usage.culledParts += landmark.turning.count
                continue
            }
            candidates.append(Candidate(placementIndex: placementIndex, placement: placement, landmark: landmark,
                                        category: category, distance: distance))
        }
        candidates.sort { a, b in
            if a.category != b.category { return a.category < b.category }
            if a.distance != b.distance { return a.distance < b.distance }
            return a.placementIndex < b.placementIndex
        }
        let detailReach = budget.mode == .off ? reach : reach * max(budget.reachScale, 0.5)
        for item in candidates {
            let far = item.distance >= item.category.nearReach * detailReach
            var resolvedModels: [(index: Int, model: Int, triangles: Int)] = []
            resolvedModels.reserveCapacity(item.landmark.turning.count)
            var assemblyTriangles = 0
            for index in item.landmark.turning.indices {
                let part = item.landmark.turning[index]
                guard let model = pack.index(of: part.name + (far ? "-far" : "")) else { continue }
                let tris = pack.models[model].triangleCount
                resolvedModels.append((index, model, tris))
                assemblyTriangles += tris
            }
            guard !resolvedModels.isEmpty else { continue }
            let inAnimRange = item.distance < item.category.animReach * reach * budget.reachScale
            let canAnimate = inAnimRange
                && budget.allowsMotion(of: item.category)
                && usage.activeParts + resolvedModels.count <= budget.maxActiveParts
                && usage.activeTriangles + assemblyTriangles <= budget.maxTriangles
            let still = !canAnimate
            if canAnimate {
                usage.activeParts += resolvedModels.count
                usage.activeTriangles += assemblyTriangles
            } else {
                usage.staticParts += resolvedModels.count
            }
            for resolved in resolvedModels {
                let pose = Self.pose(of: resolved.index, in: item.landmark, foot: item.placement.foot, second: second, still: still)
                frame.instances.append(Self.instance(resolved.model, at: pose.point, turn: pose.turn))
                usage.instancesAdded += 1
            }
        }
        return usage
    }
}

extension Map3DScene.Builder {
    /// Decision 1110: the landmarks stood with parts that turn, kept while
    /// the scene is built (``LayerStates/turning``).
    struct TurningState {
        var placements: [Map3DTurningRides.Placement] = []
    }
}
