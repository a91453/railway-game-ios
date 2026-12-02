import Foundation

// Decision 1108: the parts of a registered landmark that turn: a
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
// The references have nothing that turns a landmark's part (the owner's
// `Railway/` scenes animate trains and people, not rides); the layer is
// this project's own.

/// Decision 1108: one part of a registered landmark that turns about an
/// axle.
public struct Map3DTurningPart: Sendable {
    /// Which way its axle runs.
    public enum Axis: Sendable, Equatable {
        /// Upright: it turns round seen from above (a carousel).
        case vertical
        /// Level, pointing `facing` degrees from east towards north: it
        /// turns in the upright plane across it (a big wheel).
        case horizontal(facing: Float)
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
    public let axis: Axis
    /// How long one turn takes, seconds; less than 0 to turn the other
    /// way (clockwise, seen from above or from where the axle points).
    public let secondsPerTurn: Float
    /// The index among its landmark's parts of the part that carries it
    /// round, which comes before it (a teacup on its turntable, a big
    /// wheel's gondola on its rotor); `nil` for
    /// one on the landmark itself.
    public let carrier: Int?

    public init(name: String, palette: [UInt32], encoded: [String: String], perMetre: Float = 1000,
                pivot: (east: Float, north: Float, up: Float), axis: Axis = .vertical, secondsPerTurn: Float, carrier: Int? = nil) {
        self.name = name
        self.palette = palette
        self.encoded = encoded
        self.perMetre = perMetre
        self.pivot = pivot
        self.axis = axis
        self.secondsPerTurn = secondsPerTurn
        self.carrier = carrier
    }

    /// Its near or far model; `nil` if it does not decode
    /// (`Map3DTurningPartsTests` keeps that from happening).
    func model(far: Bool) -> Map3DModelPack.Model? {
        let name = self.name + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: palette, perMetre: perMetre)
    }

    /// How far round it has turned at `second` (radians, the right-hand
    /// way about its axle): 0 with Reduce Motion on (`still`).
    func angle(at second: Double, still: Bool) -> Float {
        guard !still, secondsPerTurn != 0 else { return 0 }
        let period = Double(abs(secondsPerTurn))
        let turned = second.truncatingRemainder(dividingBy: period) / period
        return Float(turned * 2 * .pi) * (secondsPerTurn < 0 ? -1 : 1)
    }

    /// Its axle as a unit vector, east, north and up.
    var axle: (Float, Float, Float) {
        switch axis {
        case .vertical: return (0, 0, 1)
        case let .horizontal(facing):
            let radians = facing * .pi / 180
            return (cosf(radians), sinf(radians), 0)
        }
    }
}

/// Decision 1108: a turn about an axle, east, north and up, as three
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

/// Decision 1108: the turning parts of the landmarks a scene stands, drawn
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

    /// Where part `index` of `landmark` placed with its foot at `foot`
    /// stands at `second`: its axle's point in the scene and its turn
    /// (east, north and up), its carriers' turns before its own.
    static func pose(of index: Int, in landmark: Map3DLandmarkRegistration, foot: Map3DPoint, second: Double, still: Bool)
        -> (point: Map3DPoint, turn: Map3DTurn) {
        let part = landmark.turning[index]
        let own = Map3DTurn(axle: part.axle, angle: part.angle(at: second, still: still))
        var pivot = (part.pivot.east, part.pivot.north, part.pivot.up)
        var turn = own
        var carrier = part.carrier
        // Each carrier swings the axle round its own and turns it with it.
        var seen = Set<Int>()
        while let at = carrier, landmark.turning.indices.contains(at), at < index, seen.insert(at).inserted {
            let carrying = landmark.turning[at]
            let swing = Map3DTurn(axle: carrying.axle, angle: carrying.angle(at: second, still: still))
            let centre = (carrying.pivot.east, carrying.pivot.north, carrying.pivot.up)
            let moved = swing.applied(to: (pivot.0 - centre.0, pivot.1 - centre.1, pivot.2 - centre.2))
            pivot = (centre.0 + moved.0, centre.1 + moved.1, centre.2 + moved.2)
            turn = swing.after(turn)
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
}

extension Map3DScene.Builder {
    /// Decision 1108: the landmarks stood with parts that turn, kept while
    /// the scene is built (``LayerStates/turning``).
    struct TurningState {
        var placements: [Map3DTurningRides.Placement] = []
    }
}
