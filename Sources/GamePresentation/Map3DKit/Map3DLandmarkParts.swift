import Foundation

// Decision 2501: the plain data a ``Map3DLandmarkRegistration`` is given
// besides its models: its terraces, its rail deck and its turning parts,
// moved here as they were. Nothing here knows the scene, the track or the
// other landmarks, so the registration does not either; what is built from
// each stays in `Map3DLandmarkTerraces.swift`, `Map3DLandmarkRailDecks.swift`
// and `Map3DTurningParts.swift`.

/// Decision 1987: one level or evenly sloping paved piece of a landmark's
/// own ground: a terrace, or a flight of its stairs.
package struct Map3DLandmarkTerrace: Sendable {
    /// Its corners (convex, either turn), metres east and north of the
    /// landmark's middle and over its foot, all on one plane.
    package let ring: [(x: Float, y: Float, z: Float)]
    /// The sides (from corner `n` to the next) where a road or a street
    /// comes onto it: no parapet there, only a kerb up to the ground.
    package let open: Set<Int>
    /// What is laid on it, at its own height: something the landmark's model
    /// has no paving for (decision 2041), or natural ground cut away with no
    /// retaining wall round it (decision 2061); `nil` for paving of the
    /// landmark's own between walls.
    package let surface: Surface?

    /// Decisions 2041 and 2061: a terrace's surface.
    package enum Surface: Sendable {
        /// A pond lying lower than the ground round it, its walls the
        /// stone banks: the base map's lake there is cut away with
        /// the ground (``Map3DBaseMap/sinkingLakes(in:)``).
        case water
        /// Stone paving: a path down from the ground to the model's.
        case stone
        /// Decision 2122: the turf of an islet in such a pond, laid over
        /// its water as low as the real one, not as high as the ground
        /// round the pond.
        case islet
        /// A wooded slope, the ground of the base map's woods.
        case bank
        /// Decision 2158: a park's lawn, sloping down to a pond.
        case lawn
        /// A temple's gravel court, the pale ground of a town.
        case gravel
        /// A stream over the bed of a ravine, which its banks cut.
        case stream

        /// Decision 2061: whether it is the ground of a natural cut, up to
        /// where the drawn ground meets it, with no walls.
        package var isNatural: Bool {
            switch self {
            case .bank, .lawn, .gravel, .stream: true
            case .water, .stone, .islet: false
            }
        }
    }

    package init(_ ring: [(x: Float, y: Float, z: Float)], open: Set<Int> = [], surface: Surface? = nil) {
        self.ring = ring
        self.open = open
        self.surface = surface
    }

    /// Decision 2171: whether it covers any ground at all: a ring of fewer
    /// than three corners is no terrace, and is left out of everything.
    package var isArea: Bool { ring.count >= 3 }

    /// Whether the point `x` east and `y` north of the landmark's middle is
    /// on it.
    package func holds(x: Float, y: Float) -> Bool {
        guard isArea else { return false }
        var left = false, right = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
            let turn = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)
            if turn > 1e-3 { left = true } else if turn < -1e-3 { right = true }
        }
        return !(left && right)
    }

    /// Its paving over the landmark's foot at `x` east and `y` north.
    package func floor(x: Float, y: Float) -> Float {
        guard isArea, let a = ring.first else { return ring.first?.z ?? 0 }
        for index in 1..<(ring.count - 1) {
            let b = ring[index], c = ring[index + 1]
            let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            guard abs(area) > 0.01 else { continue }
            let toB = ((x - a.x) * (c.y - a.y) - (y - a.y) * (c.x - a.x)) / area
            let toC = ((b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)) / area
            return a.z + (b.z - a.z) * toB + (c.z - a.z) * toC
        }
        return a.z
    }
}

/// Decision 2162: a bridge landmark a real line's track runs on
/// (Ounaskosken silta's upper deck, the road inside its truss). The game's
/// bridges stand ``TrackRise/carriedHeight`` over the water; such a bridge
/// has its rails where they really are, and everything under them is the
/// model's:
///
/// 1. the real line's bridge of that OpenStreetMap way is laid level at the
///    landmark's rails (``RealRailStructures/Structure/rail``), when it is
///    bought and where it is scenery; every other bridge as before;
/// 2. on the deck the game draws the rails, their sleepers, the masts and the
///    wires, not its own viaduct or truss
///    (``Map3DScene/Builder/addTrackPiece``);
/// 3. the real map's own road bridge under it is left out, as under a road
///    bridge's landmark (``Map3DLandmarkRegistration/deck``);
/// 4. where the company's track runs over it at another height (a line
///    bought before this) or beside its deck, it does not stand, and the
///    track and the map's road are drawn as they were.
package struct Map3DLandmarkRailDeck: Sendable {
    /// The OpenStreetMap way of the track on it, as `rail_structures.json`
    /// names it.
    package let way: Int
    /// Where that way begins and ends.
    package let from: (latitude: Double, longitude: Double)
    package let to: (latitude: Double, longitude: Double)
    /// The top of its rails over the model's foot (metres).
    package let rail: Float
    /// The model's foot over the map's datum (metres).
    package let foot: Float

    package init(way: Int, from: (latitude: Double, longitude: Double), to: (latitude: Double, longitude: Double), rail: Float, foot: Float) {
        self.way = way
        self.from = from
        self.to = to
        self.rail = rail
        self.foot = foot
    }
}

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
    package let palette: [UInt32]
    /// Its near and far models in the pack's encoding
    /// (``Map3DRedCommuter/decodedMesh(_:named:palette:glass:lamps:perMetre:)``),
    /// metres east, north and up of its axle's point as it stands at the
    /// start of a turn.
    package let encoded: [String: String]
    /// The encoding's units a metre.
    package let perMetre: Float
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
}
